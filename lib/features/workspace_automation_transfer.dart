// [INPUT]: 规则、机器人、别名、JavaScript ZIP、脚本包和账号库保存回调。
// [OUTPUT]: 原包入口优先导入，可切换预设，按原按钮归组选项和预检参数。
// [POS]: Workspace 自动化的导入导出分部；预检只转换本地数据。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

Future<
  (
    LegacyAutomation,
    Set<String>,
    List<AutomationRobot>,
    List<AutomationTrigger>,
    List<AutomationFlow>,
    Map<String, List<List<String>>>,
  )
>
_readBundle(List<int> bytes) => Isolate.run(() {
  final (converted, records) = importLsuBundle(bytes, 5000, 5000);
  return (
    converted,
    identifyLsuJobs(records),
    lsuRouteJobs(records),
    converted.rules.isNotEmpty && hasDaliFlow(records)
        ? daliFlowRules(records, converted.rules.first.scriptScope)
        : const <AutomationTrigger>[],
    AutomationFlow.discover(converted.rules),
    lsuApproaches(records),
  );
});

class _AutomationTransfer extends StatefulWidget {
  const _AutomationTransfer({
    required this.robots,
    required this.initial,
    required this.save,
    required this.availableRules,
    this.aliases = false,
    this.availableAliases = 50,
    this.saveLegacy,
    this.saveBundle,
    this.openBundle = false,
    this.existingRuleIds = const {},
    this.existingAliasIds = const {},
    this.existingJobIds = const {},
  });
  final bool robots;
  final bool openBundle;
  final bool aliases;
  final String initial;
  final int availableRules;
  final int availableAliases;
  final Set<String> existingRuleIds, existingAliasIds, existingJobIds;
  final Future<void> Function(String, List<AutomationAlias>)? saveLegacy;
  final Future<void> Function(
    List<AutomationTrigger>,
    List<AutomationAlias>,
    List<AutomationRobot>,
  )?
  saveBundle;
  final Future<void> Function(String) save;
  @override
  State<_AutomationTransfer> createState() => _AutomationTransferState();
}

class _AutomationTransferState extends State<_AutomationTransfer> {
  late final raw = TextEditingController(text: widget.initial);
  String? checked;
  String message = '';
  String? legacyReport;
  List<AutomationAlias> legacyAliases = const [];
  LegacyAutomation? archive;
  String archiveTitle = '';
  List<AutomationRobot> jobs = const [];
  List<AutomationTrigger> studyChain = const [];
  bool includeStudy = false;
  List<AutomationTrigger> dali = const [];
  List<AutomationFlow> flows = const [];
  final selectedFlows = <String>{};
  bool _original = true;
  bool get _hasPresets =>
      jobs.isNotEmpty || studyChain.isNotEmpty || dali.isNotEmpty;
  bool get _mixed => flows.isNotEmpty && _hasPresets;
  void _selectSource(bool original) {
    _original = original;
    selected.clear();
    selectedFlows.clear();
    selectedJobs.clear();
    includeStudy = !original && studyChain.isNotEmpty;
    includeDali = !original && dali.isNotEmpty;
    if (original) {
      selectedFlows.addAll(flows.map((flow) => flow.entry.id));
    } else {
      selectedJobs.addAll(jobs.map((job) => job.id));
    }
  }

  bool includeDali = false;
  bool get hasPlans => _hasPresets || flows.isNotEmpty;
  final selectedJobs = <String>{};
  final selected = <String>{};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.openBundle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _act(_readRules);
      });
    }
  }

  List<String> _validate() => widget.aliases
      ? decodeAutomationAliases(raw.text).map((alias) => alias.name).toList()
      : widget.robots
      ? decodeAutomationRobots(raw.text).map((p) => p.name).toList()
      : [
          ...decodeAutomationTriggers(
            raw.text,
            allowEmpty: legacyAliases.isNotEmpty,
          ).map((r) => r.name),
          ...legacyAliases.map((alias) => alias.name),
        ];
  Future<void> _act(Future<void> Function() fn) async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => message = _automationError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _invalidate() => setState(() {
    checked = null;
    legacyReport = null;
    legacyAliases = const [];
    message = '';
  });

  Future<void> _readRules() async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: widget.robots ? '机器人方案' : '触发规则',
          extensions: widget.robots
              ? const ['lsu', 'lsp', 'json', 'js', 'txt', 'zip']
              : const [
                  'lsu',
                  'lsp',
                  'mud',
                  'txt',
                  'js',
                  'json',
                  'mcl',
                  'xml',
                  'zip',
                ],
          mimeTypes: [
            'application/zip',
            'application/javascript',
            if (widget.robots) 'application/json',
            if (!widget.robots) ...[
              'text/plain',
              'text/xml',
              'application/xml',
            ],
            'application/octet-stream',
          ],
        ),
      ],
    );
    if (!mounted) return;
    if (file == null) {
      if (widget.openBundle) Navigator.of(context).pop();
      return;
    }
    _invalidate();
    if (!widget.robots) raw.clear();
    final archiveJs = file.name.toLowerCase().endsWith('.zip');
    final maxSize = widget.robots ? 3200000 : automationTriggerLimit;
    if (await file.length() > maxSize) {
      throw const FormatException('文件过大，请拆分方案');
    }
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    final grouped = isLsuArchive(bytes);
    final suffix = RegExp(r'\.ls[up]$', caseSensitive: false);
    final fileName = file.name.split(RegExp(r'[/\\]')).last;
    final packageFile = suffix.hasMatch(fileName);
    if (!grouped && !packageFile) {
      final scriptFile = RegExp(
        r'\.(?:js|txt)$',
        caseSensitive: false,
      ).hasMatch(fileName);
      final definitionFile =
          fileName.toLowerCase().endsWith('.json') &&
          JavaScriptProgram.tryRead(utf8.decode(bytes)) != null;
      if (scriptFile || definitionFile || archiveJs) {
        final javascript = importLegacyAutomation(
          bytes,
          availableRules: widget.availableRules,
          availableAliases: widget.availableAliases,
          sourceName: fileName,
        );
        if (javascript.rules.any((rule) => rule.javascript != null)) {
          final found = AutomationFlow.discover(javascript.rules);
          if (!mounted) return;
          setState(() {
            flows = found;
            selectedFlows
              ..clear()
              ..addAll(found.map((flow) => flow.entry.id));
            archiveTitle = javascript.rules.first.scriptTitle;
            selected.clear();
            jobs = const [];
            archive = javascript;
          });
          return;
        }
      }
    }
    if (widget.robots && !grouped && !packageFile) {
      final text = utf8.decode(bytes);
      final decoded = jsonDecode(text);
      final isScript =
          decoded is List ||
          decoded is Map && decoded['format'] == 'mudclient-ng-triggers';
      final plans = isScript
          ? const <AutomationRobot>[]
          : decodeAutomationRobots(text);
      final scripts = isScript
          ? decodeAutomationTriggers(text)
          : const <AutomationTrigger>[];
      final isStudy =
          scripts.isNotEmpty &&
          scripts.every((r) => r.group == '逐门请教') &&
          scripts.any((r) => r.manual && r.name == '开始请教');
      final isDali =
          scripts.isNotEmpty &&
          scripts.every(
            (r) =>
                r.group == '大理任务' &&
                r.scriptScope.isNotEmpty &&
                r.scriptScope == scripts.first.scriptScope,
          ) &&
          scripts.where((r) => r.manual).map((r) => r.name).toSet().containsAll(
            {'种茶花', '挖药', '送信'},
          );
      final generic = isScript && !isStudy && !isDali
          ? importScriptFlows(text)
          : const <AutomationTrigger>[];
      final found = AutomationFlow.discover(generic);
      if (generic.isNotEmpty && found.isEmpty) {
        throw const FormatException('没有找到启动入口，请在触发器页导入独立规则。');
      }
      final identified = isStudy || isDali
          ? decodeAutomationTriggers(
              text,
              localIds: List.generate(
                scripts.length,
                (i) => isStudy
                    ? 'study-chain-$i'
                    : 'dali-${scripts.first.scriptScope}-$i',
              ),
            )
          : const <AutomationTrigger>[];
      if (!mounted) return;
      setState(() {
        jobs = plans;
        flows = found;
        selectedFlows
          ..clear()
          ..addAll(found.map((f) => f.entry.id));
        selectedJobs
          ..clear()
          ..addAll(plans.map((job) => job.id));
        archiveTitle = fileName.replaceFirst(
          RegExp(r'\.json$', caseSensitive: false),
          '',
        );
        if (archiveTitle.length > 80) {
          archiveTitle = archiveTitle.substring(0, 80);
        }
        studyChain = isStudy ? identified : const [];
        dali = isDali ? identified : const [];
        includeStudy = isStudy;
        includeDali = isDali;
        selected.clear();
        archive = (
          format: '机器人方案',
          rules: generic,
          aliases: const [],
          skipped: const [],
        );
      });
      return;
    }
    if (bytes.length > 256 * 1024) {
      throw const FormatException('规则文件须在 256 KiB 内');
    }
    if (!grouped && (widget.robots || packageFile)) {
      throw const FormatException('无法识别脚本包，请检查文件。');
    }
    final (result, ids, routes, flow, entries, paths) = grouped
        ? await _readBundle(bytes)
        : (
            importLegacyAutomation(
              bytes,
              availableRules: widget.availableRules,
              availableAliases: widget.availableAliases,
              sourceName: fileName,
            ),
            const <String>{},
            const <AutomationRobot>[],
            const <AutomationTrigger>[],
            const <AutomationFlow>[],
            const <String, List<List<String>>>{},
          );
    if (!mounted) return;
    if (grouped) {
      final plans = <AutomationRobot>[];
      for (final asset in ['lsu-jobs', 'lsu-daily', 'ydzs-jobs']) {
        if (ids.any((id) => id.startsWith('${asset.split('-').first}-'))) {
          final source = await rootBundle.loadString('assets/$asset.json');
          plans.addAll(
            decodeAutomationRobots(source).where((job) => ids.contains(job.id)),
          );
        }
      }
      plans.addAll(routes);
      if (ids.contains('ydzs-study')) {
        final source = await rootBundle.loadString('assets/study-chain.json');
        final count = (jsonDecode(source) as List).length;
        studyChain = decodeAutomationTriggers(
          source,
          localIds: List.generate(count, (index) => 'study-chain-$index'),
        );
      } else {
        studyChain = const [];
      }
      dali = flow;
      if (!mounted) return;
      jobs = [for (final plan in plans) attachApproaches(plan, paths)];
      flows = entries;
      _selectSource(flows.isNotEmpty);
      archiveTitle = fileName.replaceFirst(suffix, '').trim();
      if (archiveTitle.length > 80) {
        archiveTitle = archiveTitle.substring(0, 80);
      }
    }
    setState(() {
      if (grouped) {
        archive = result;
        selected.clear();
        if (!hasPlans) {
          selected
            ..addAll(result.rules.map((rule) => rule.group))
            ..addAll(result.aliases.map((alias) => alias.group));
        }
      } else {
        raw.text = encodeAutomationTriggers(result.rules);
        legacyAliases = result.aliases;
        legacyReport = [
          '已读取 ${result.rules.length} 条规则、${result.aliases.length} 个别名，保存后逐项启用。',
          ...result.skipped.map((reason) => '略过 $reason'),
        ].join('\n');
      }
    });
  }

  Widget _selection(LegacyAutomation source) {
    final counts = <String, int>{};
    for (final group in [
      ...source.rules.map((rule) => rule.group),
      ...source.aliases.map((alias) => alias.group),
    ]) {
      counts.update(group, (count) => count + 1, ifAbsent: () => 1);
    }
    final chosen = flows.where((flow) => selectedFlows.contains(flow.entry.id));
    final linked = chosen.expand((flow) => flow.rules).toSet();
    final bound = {for (final flow in chosen) flow.entry.id: flow.boundEntry};
    final rules = [
      if (includeStudy) ...studyChain,
      if (includeDali) ...dali,
      for (final rule in source.rules)
        if (selected.contains(rule.group) || linked.contains(rule))
          bound[rule.id] ?? rule,
    ];
    final aliases = source.aliases
        .where((alias) => selected.contains(alias.group))
        .toList();
    final over =
        rules
                .where((rule) => !widget.existingRuleIds.contains(rule.id))
                .length >
            widget.availableRules ||
        aliases
                .where((alias) => !widget.existingAliasIds.contains(alias.id))
                .length >
            widget.availableAliases ||
        widget.existingJobIds.union(selectedJobs).length > 20;
    final disabled =
        busy ||
        over ||
        (selected.isEmpty &&
            selectedFlows.isEmpty &&
            selectedJobs.isEmpty &&
            !includeStudy &&
            !includeDali) ||
        widget.saveBundle == null;
    void change(void Function() update) {
      update();
      _invalidate();
    }

    final menus = <String, List<AutomationFlow>>{};
    for (final flow in flows) {
      final entry = flow.entry;
      final key = entry.scriptChoice
          ? entry.id.replaceFirst(RegExp(r'-c\d+$'), '')
          : entry.id;
      (menus[key] ??= []).add(flow);
    }
    Widget option(AutomationFlow flow) => CheckboxListTile(
      title: Text(flow.label),
      subtitle: Text(
        flow.entry.javascript != null
            ? '完整源码与定义 · 启程后沿用原别名和回执'
            : flow.continuation == null
            ? '${flow.inputs.length} 个参数 · ${flow.rules.length - 1} 个关联步骤'
            : '按回执继续 ${flow.continuation} · ${flow.rules.length - 1} 个关联步骤',
      ),
      value: selectedFlows.contains(flow.entry.id),
      onChanged: busy
          ? null
          : (value) => change(() {
              if (value == true) {
                selectedFlows.add(flow.entry.id);
              } else {
                selectedFlows.remove(flow.entry.id);
              }
            }),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(archiveTitle, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('保存后，在任务列表中选择方案，点「启程」开始。'),
        if (_mixed) ...[
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: true, label: Text('原包流程')),
              ButtonSegment(value: false, label: Text('预设方案')),
            ],
            selected: {_original},
            onSelectionChanged: busy
                ? null
                : (value) => change(() => _selectSource(value.single)),
          ),
          _Hint(_original ? '沿用原脚本的入口、步骤和回执。切换会重置勾选。' : '使用内置方案。切换会重置勾选。'),
        ],
        if (_hasPresets && (!_mixed || !_original)) ...[
          const SizedBox(height: 12),
          const Text('可直接启程'),
          if (dali.isNotEmpty)
            CheckboxListTile(
              value: includeDali,
              title: const Text('大理任务'),
              subtitle: const Text('种茶花、挖药、送信。选择起点，按官职回执自动转段。'),
              onChanged: busy
                  ? null
                  : (v) => change(() => includeDali = v == true),
            ),
          if (studyChain.isNotEmpty)
            CheckboxListTile(
              value: includeStudy,
              title: const Text('逐门请教'),
              subtitle: const Text('到师傅面前，填写技能列表和每门次数。收到心得再继续。'),
              onChanged: busy
                  ? null
                  : (value) => change(() => includeStudy = value == true),
            ),
          for (final job in jobs)
            CheckboxListTile(
              value: selectedJobs.contains(job.id),
              title: Text(job.name),
              subtitle: Text(
                [
                  if (job.approaches.isNotEmpty)
                    '启程路线：${approachLabel(job.approaches.first)}',
                  job.description,
                ].join('\n'),
              ),
              onChanged: busy
                  ? null
                  : (value) => change(() {
                      if (value == true) {
                        selectedJobs.add(job.id);
                      } else {
                        selectedJobs.remove(job.id);
                      }
                    }),
            ),
        ],
        if (flows.isNotEmpty && (!_mixed || _original)) ...[
          if (flows.length > 1)
            Row(
              children: [
                const Expanded(child: Text('原包启动入口')),
                Text('${selectedFlows.length}/${flows.length}'),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => change(() {
                          if (selectedFlows.length == flows.length) {
                            selectedFlows.clear();
                          } else {
                            selectedFlows.addAll(
                              flows.map((flow) => flow.entry.id),
                            );
                          }
                        }),
                  child: Text(
                    selectedFlows.length == flows.length ? '全不选' : '全选入口',
                  ),
                ),
              ],
            )
          else
            const Text('原包启动入口'),
          for (final menu in menus.entries)
            if (menu.value.length == 1)
              option(menu.value.single)
            else
              ExpansionTile(
                key: PageStorageKey('choices-${menu.key}'),
                title: Text(menu.value.first.entry.name.split(' · ').first),
                subtitle: Text(
                  '已选 ${menu.value.where((f) => selectedFlows.contains(f.entry.id)).length}/${menu.value.length} 个选项',
                ),
                children: menu.value.map(option).toList(),
              ),
        ],
        const SizedBox(height: 12),
        if (hasPlans && counts.isNotEmpty)
          const _Hint('选中入口自动带上关联步骤。单独选择分组请展开高级选项。'),
        if (over)
          Text(
            '所选项目超出剩余容量，请减少勾选分组。',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (counts.isNotEmpty)
          ExpansionTile(
            initiallyExpanded: !hasPlans,
            title: Text('高级选项 · 脚本分组（已选 ${selected.length}/${counts.length}）'),
            subtitle: Text(
              '${source.rules.where((r) => selected.contains(r.group)).length} 条规则 · ${aliases.length} 个快捷操作',
            ),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: busy ? null : () => change(() => archive = null),
                    child: const Text('返回'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => change(() => selected.addAll(counts.keys)),
                    child: const Text('全选'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => change(selected.clear),
                    child: const Text('清空选择'),
                  ),
                ],
              ),
              for (final entry in counts.entries)
                CheckboxListTile(
                  value: selected.contains(entry.key),
                  title: Text(
                    '${entry.key.isEmpty ? '未分组' : entry.key} · ${entry.value} 项',
                  ),
                  onChanged: busy
                      ? null
                      : (value) => change(() {
                          if (value == true) {
                            selected.add(entry.key);
                          } else {
                            selected.remove(entry.key);
                          }
                        }),
                ),
            ],
          ),
        if (source.skipped.isNotEmpty)
          ExpansionTile(
            title: Text('未转换内容与提示（${source.skipped.length}）'),
            children: [SelectableText(source.skipped.join('\n'))],
          ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: disabled
                  ? null
                  : () => _act(() async {
                      final encoded = encodeAutomationTriggers(rules);
                      decodeAutomationTriggers(
                        encoded,
                        allowEmpty:
                            aliases.isNotEmpty || selectedJobs.isNotEmpty,
                      );
                      final inactive = [
                        for (final alias in aliases)
                          alias.edited(enabled: false),
                      ];
                      if (inactive.isNotEmpty) {
                        encodeAutomationAliases(inactive);
                      }
                      final missing = AutomationTrigger.missingDependencies(
                        rules,
                      );
                      checked = missing.isEmpty ? encoded : null;
                      legacyAliases = inactive;
                      final inputs = {
                        for (final flow in chosen) ...flow.inputs,
                        ...AutomationTrigger.scriptInputs(
                          rules.where(
                            (rule) =>
                                !bound.containsKey(rule.id) &&
                                !linked.contains(rule),
                          ),
                        ),
                      };
                      final unsupported = [
                        for (final rule in rules)
                          if (rule.javascript case final program?)
                            for (final source in program.definitions.values)
                              ...JavaScriptProgram.unsupportedDefinitions(
                                source,
                              ),
                      ];
                      message = [
                        if (selectedJobs.isNotEmpty)
                          '可启程：${jobs.where((job) => selectedJobs.contains(job.id)).map((job) => job.name).join('、')}',
                        if (missing.isNotEmpty)
                          '请补选依赖或取消对应分组：${missing.values.join('、')}',
                        if (inputs.isNotEmpty)
                          '启动任务时可填写 ${inputs.length} 个外部变量',
                        if (includeStudy) '脚本任务：逐门请教',
                        if (includeDali) '脚本任务：大理任务',
                        if (chosen.isNotEmpty)
                          '原包入口：${chosen.map((f) => f.entry.name).join('、')}',
                        if (unsupported.isNotEmpty)
                          '未支持定义已保留：${unsupported.join('、')}',
                        if (selected.isNotEmpty && rules.isNotEmpty)
                          rules.length > 8
                              ? '已选 ${selected.length} 组，${rules.where((rule) => rule.manual).length} 个手动入口，${rules.where((rule) => !rule.manual).length} 条监听与计时'
                              : '触发器：${rules.map((rule) => rule.name).join('、')}',
                        if (aliases.isNotEmpty && aliases.length <= 8)
                          '别名：${aliases.map((alias) => alias.name).join('、')}',
                      ].join('\n');
                    }),
              child: const Text('预检'),
            ),
            FilledButton(
              onPressed: disabled || checked == null
                  ? null
                  : () => _act(() async {
                      await widget.saveBundle!(
                        [
                          for (final rule in rules)
                            rule.edited(
                              enabled: false,
                              scriptTitle: dali.contains(rule)
                                  ? '大理任务'
                                  : studyChain.contains(rule)
                                  ? '逐门请教'
                                  : archiveTitle,
                            ),
                        ],
                        [
                          for (final alias in legacyAliases)
                            alias.edited(
                              enabled: false,
                              scriptTitle: archiveTitle,
                            ),
                        ],
                        [
                          for (final job in jobs)
                            if (selectedJobs.contains(job.id)) job,
                        ],
                      );
                      if (mounted) Navigator.of(context).pop();
                    }),
              child: const Text('确认保存'),
            ),
          ],
        ),
        if (message.isNotEmpty) SelectableText(message),
      ],
    );
  }

  @override
  void dispose() {
    raw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => archive != null
      ? _selection(archive!)
      : widget.openBundle
      ? Center(
          child: busy
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (message.isNotEmpty) Text(message),
                    OutlinedButton(
                      onPressed: () => _act(_readRules),
                      child: const Text('重新选择文件'),
                    ),
                  ],
                ),
        )
      : ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              widget.aliases
                  ? '按别名编号合并，导入后逐项启用。'
                  : widget.robots
                  ? '按方案编号替换。导入后等待手动启程。'
                  : '追加规则。导入后等待手动启用。',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => _act(() async {
                          final file = await openFile(
                            acceptedTypeGroups: const [
                              XTypeGroup(
                                label: 'JSON',
                                extensions: ['json'],
                                mimeTypes: ['application/json'],
                              ),
                            ],
                          );
                          if (file == null || !mounted) return;
                          raw.clear();
                          _invalidate();
                          if (await file.length() > 3200000) {
                            throw const FormatException('文件过大，请拆分方案');
                          }
                          final text = await file.readAsString();
                          if (mounted) {
                            raw.text = text;
                            _invalidate();
                          }
                        }),
                  child: const Text('读取文件'),
                ),
                if (!widget.aliases)
                  OutlinedButton(
                    onPressed: busy ? null : () => _act(_readRules),
                    child: Text(widget.robots ? '读取脚本包' : '读取触发规则'),
                  ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _act(() async {
                          _validate();
                          await Clipboard.setData(
                            ClipboardData(text: raw.text),
                          );
                          if (mounted) setState(() => message = '已复制分享 JSON');
                        }),
                  child: const Text('复制 JSON'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _act(() async {
                          _validate();
                          final name = widget.aliases
                              ? '旧梦泥巴-别名.json'
                              : widget.robots
                              ? '旧梦泥巴-机器人.json'
                              : '旧梦泥巴-触发器.json';
                          if (defaultTargetPlatform == TargetPlatform.android) {
                            final saved =
                                await const MethodChannel('jiumeng/automation')
                                    .invokeMethod<bool>('exportJson', {
                                      'name': name,
                                      'text': raw.text,
                                    });
                            if (saved != true) return;
                          } else {
                            final destination = await getSaveLocation(
                              suggestedName: name,
                              acceptedTypeGroups: const [
                                XTypeGroup(label: 'JSON', extensions: ['json']),
                              ],
                            );
                            if (destination == null) return;
                            await XFile.fromData(
                              utf8.encode(raw.text),
                              mimeType: 'application/json',
                              name: name,
                            ).saveTo(destination.path);
                          }
                          if (mounted) setState(() => message = '已导出 $name');
                        }),
                  child: const Text('导出文件'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: raw,
              enabled: !busy,
              minLines: 6,
              maxLines: 14,
              onChanged: (_) => _invalidate(),
              decoration: const InputDecoration(labelText: '分享 JSON'),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => _act(() async {
                          final names = _validate();
                          setState(() {
                            checked = raw.text;
                            message =
                                '可导入 ${names.length} 项：${names.join('、')}';
                          });
                        }),
                  child: const Text('预检'),
                ),
                FilledButton(
                  onPressed: busy || checked == null
                      ? null
                      : () => _act(() async {
                          if (legacyAliases.isNotEmpty &&
                              widget.saveLegacy != null) {
                            await widget.saveLegacy!(checked!, legacyAliases);
                          } else {
                            await widget.save(checked!);
                          }
                          if (mounted) Navigator.of(this.context).pop();
                        }),
                  child: const Text('确认保存'),
                ),
              ],
            ),
            if (message.isNotEmpty) SelectableText(message),
            if (legacyReport != null) SelectableText(legacyReport!),
          ],
        );
}
