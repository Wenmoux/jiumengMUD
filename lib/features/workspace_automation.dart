// [INPUT]: 会话自动化、Lua 插件状态流、账号方案库与脚本文件。
// [OUTPUT]: 机器人与触发器编辑、独立 Lua 插件导入、离线预检、启停和移除。
// [POS]: 横竖屏共用机枢；复用会话插件实例，按账号恢复缺失插件与方案。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceAutomation on _WorkspaceState {
  Widget _automationSettingsPage() {
    final session = widget.session;
    final key = ValueKey((session, session.automationScope));
    final aliases = session.automationAliases;
    // 会话原文变化时复用子树，脚本状态和插件列表由各自的监听器更新。
    if (_automationPage?.key != key || !identical(aliases, _pageAliases)) {
      _pageAliases = aliases;
      _automationPage = _AutomationSettings(
        key: key,
        session: session,
        openBuiltin: (order) {
          _closeSettings();
          session.send(order);
        },
      );
    }
    return _settingsPage(title: '触发器与机器人', lead: _automationPage);
  }
}

String _automationError(Object error) => switch (error) {
  FormatException(:final message) => message,
  PlatformException(:final message) => message ?? '系统未能完成操作',
  _ => '未能完成操作，请重试',
};

class _AutomationSettings extends StatefulWidget {
  const _AutomationSettings({
    super.key,
    required this.session,
    this.openBuiltin,
    this.quick = false,
    this.importFile = false,
  });
  final GameSession session;
  final bool quick, importFile;
  final ValueChanged<String>? openBuiltin;
  @override
  State<_AutomationSettings> createState() => _AutomationSettingsState();
}

class _AutomationSettingsState extends State<_AutomationSettings>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late final scope = widget.session.automationScope;
  late final storage = AutomationStorage(scope ?? 'demo');
  late final luaStorage = LuaPluginStorage(scope ?? 'demo');
  late final runtime = widget.session.automation;
  StreamSubscription<LuaPluginBundle>? _luaFileSubscription;
  LuaPluginHost? _luaHost;
  StreamSubscription<Object?>? _luaHostSubscription;
  bool _savingFiles = false, _filesDirty = false;
  var library = AutomationStorage.empty;
  List<LuaPluginRecord> luaPlugins = const [];
  Map<String, String> icons = const {};
  final restoredFlows = <String, List<AutomationTrigger>>{};
  final linkedLabels = <String, String>{};
  void _applyIcons(Map<String, String> saved) => setState(() => icons = saved);
  bool loading = true, writable = false, bots = false;
  String? error;

  @override
  void initState() {
    super.initState();
    bots = widget.quick;
    _luaFileSubscription = widget.session.luaPluginFileChanges.listen((bundle) {
      unawaited(_persistLuaPluginFiles(bundle));
    });
    _luaHost = widget.session.luaPlugins;
    _luaHostSubscription = _luaHost!.pluginChanges.listen((_) {
      if (!mounted) return;
      final current = _luaHost!.pluginInfos;
      final byId = {for (final plugin in current) plugin.id: plugin};
      final next = [
        for (final record in luaPlugins)
          if (byId[record.bundle.id] case final info?)
            LuaPluginRecord(
              record.bundle,
              enabled: info.enabled,
              validated: record.validated,
            )
          else
            record,
      ];
      if (next.length != luaPlugins.length ||
          next.asMap().entries.any(
            (entry) => entry.value.enabled != luaPlugins[entry.key].enabled,
          )) {
        setState(() => luaPlugins = List.unmodifiable(next));
      }
    });
    _load();
  }

  Future<void> _persistLuaPluginFiles(LuaPluginBundle bundle) async {
    if (scope == null || scope != widget.session.automationScope || !writable) {
      return;
    }
    if (!luaPlugins.any((record) => identical(record.bundle, bundle))) return;
    _filesDirty = true;
    if (_savingFiles) return;
    _savingFiles = true;
    try {
      do {
        _filesDirty = false;
        await luaStorage.save(luaPlugins);
      } while (_filesDirty);
    } catch (failure) {
      if (mounted) setState(() => error = _automationError(failure));
    } finally {
      _savingFiles = false;
    }
  }

  @override
  void dispose() {
    _luaFileSubscription?.cancel();
    _luaHostSubscription?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (scope == null) return;
      final host = _luaHost = widget.session.luaPlugins;
      final (data, savedIcons, savedLua, _) = await (
        storage.read(),
        storage.readIcons(),
        luaStorage.read(),
        widget.session.loadAutomationAliases(),
      ).wait;
      bool currentHost() =>
          mounted &&
          scope == widget.session.automationScope &&
          identical(host, widget.session.luaPlugins);
      if (!currentHost()) return;
      final failed = <String>[];
      final restored = <LuaPluginRecord>[];
      for (final record in savedLua) {
        final id = record.bundle.id;
        if (host.installed(id) == null) {
          final installed = await widget.session.installLuaPlugin(
            record.bundle,
            enabled: record.enabled,
          );
          if (!currentHost()) return;
          if (!installed) failed.add(record.bundle.name);
        }
        final current = host.installed(id);
        if (current == null) {
          restored.add(record);
          continue;
        }
        restored.add(
          LuaPluginRecord(
            current.bundle,
            enabled: current.enabled,
            validated: record.validated,
          ),
        );
      }
      if (mounted) {
        setState(() {
          library = data;
          luaPlugins = restored;
          if (failed.isNotEmpty) {
            error = 'Lua 插件启动失败：${failed.join('、')}，详情见日志';
          }
          icons = savedIcons;
          bots =
              widget.quick ||
              data.rules.any((rule) => rule.taskKey.isNotEmpty) ||
              data.robots.isNotEmpty;
          writable = scope != null;
        });
      }
    } catch (e) {
      if (mounted && scope == widget.session.automationScope) {
        setState(() => error = '无法读取本机方案，原文件已保留：${_automationError(e)}');
      }
    } finally {
      if (mounted) setState(() => loading = false);
      if (mounted && writable && widget.importFile) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _transfer(bundle: true);
        });
      }
    }
  }

  Future<void> _save(
    AutomationLibrary next, {
    List<AutomationAlias>? aliases,
  }) async {
    if (scope != widget.session.automationScope || !writable) {
      throw const FormatException('连接身份已变化，请重新打开机枢');
    }
    await storage.save(next, aliases: aliases);
    if (scope != widget.session.automationScope) return;
    runtime.updateTriggers(next.rules, library: true);
    if (aliases != null) widget.session.updateAutomationAliases(aliases);
    _refreshLibrary(next);
  }

  void _refreshLibrary(AutomationLibrary next) {
    if (!mounted) return;
    setState(() {
      library = next;
      restoredFlows.clear();
      linkedLabels.clear();
    });
  }

  String _decodePluginText(List<int> bytes, {String? fileName}) {
    if (fileName?.toLowerCase() == 'gps_map.tsv') {
      const utf8Columns = {2, 4, 13};
      return latin1
          .decode(bytes)
          .split('\n')
          .map((line) {
            final fields = line.split('\t');
            return [
              for (var index = 0; index < fields.length; index++)
                utf8Columns.contains(index)
                    ? fields[index]
                    : gbk.decode(
                        latin1.encode(fields[index]),
                        allowInvalid: true,
                      ),
            ].join('\t');
          })
          .join('\n');
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return gbk.decode(bytes, allowInvalid: true);
    }
  }

  Future<void> _importLuaPlugin() async {
    await _action(() async {
      final selected = await openFiles(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Lua 插件与数据文件',
            extensions: ['lua', 'tsv', 'txt', 'zip'],
          ),
        ],
      );
      if (selected.isEmpty) return;
      final expanded = expandLuaPluginFiles([
        for (final file in selected)
          LuaPluginImportFile(file.name, await file.readAsBytes()),
      ]);
      final scripts = expanded
          .where((file) => file.name.toLowerCase().endsWith('.lua'))
          .toList();
      if (scripts.isEmpty) throw const FormatException('请至少选择一个 .lua 文件');
      final sources = <String, String>{};
      final files = <String, String>{};
      String moduleName(String name) =>
          name.replaceFirst(RegExp(r'\.lua$', caseSensitive: false), '');
      for (final file in expanded) {
        final text = _decodePluginText(file.bytes, fileName: file.name);
        if (file.name.toLowerCase().endsWith('.lua')) {
          final module = moduleName(file.name);
          if (sources.keys.any(
            (known) => known.toLowerCase() == module.toLowerCase(),
          )) {
            throw FormatException('Lua模块名重复：$module');
          }
          sources[module] = text;
        } else {
          files[file.name] = text;
        }
      }
      final bundles = LuaPluginBundleFactory.split(
        sources: sources,
        files: files,
      );
      for (final bundle in bundles) {
        final previous = luaPlugins
            .where((record) => record.bundle.id == bundle.id)
            .firstOrNull;
        if (previous != null) await luaStorage.backup(previous);
      }
      for (final bundle in bundles) {
        if (!await widget.session.installLuaPlugin(bundle, enabled: false)) {
          throw FormatException('${bundle.name} 插件导入失败，详情见会话提示');
        }
      }
      final ids = bundles.map((bundle) => bundle.id).toSet();
      final next = [
        ...luaPlugins.where((record) => !ids.contains(record.bundle.id)),
        for (final bundle in bundles) LuaPluginRecord(bundle, enabled: false),
      ];
      await luaStorage.save(next);
      if (mounted) setState(() => luaPlugins = next);
    });
  }

  Future<void> _testLuaPlugin(LuaPluginRecord record) async {
    await _action(() async {
      final preview = await LuaPluginHost.preview(
        record.bundle,
        sampleCommand: const {'songhua', 'dashui'}.contains(record.bundle.id)
            ? record.bundle.id
            : 'look',
        gpsAtlas: () => widget.session.gps.atlas,
        gpsRevision: () => widget.session.gps.atlasRevision,
        sessionData: widget.session.luaPlugins.sessionData,
        roomData: widget.session.luaPlugins.roomData,
        companions: [
          for (final installed in luaPlugins)
            if (installed.bundle.id != record.bundle.id) installed.bundle,
        ],
      );
      if (scope != widget.session.automationScope || !writable) {
        throw const FormatException('连接身份已变化，请重新打开机枢');
      }
      final tested = LuaPluginRecord(
        record.bundle,
        // 离线预检使用独立宿主，不应停用正式运行中的插件。
        enabled: record.enabled,
        validated: true,
      );
      final next = [
        for (final item in luaPlugins)
          if (item.bundle.id == record.bundle.id) tested else item,
      ];
      await luaStorage.save(next);
      if (mounted) setState(() => luaPlugins = next);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${record.bundle.name} · 离线预检'),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  '启动钩子已执行；示例指令 look ${preview.intercepted ? '会被拦截' : '会继续发送'}。',
                ),
                const SizedBox(height: 12),
                if (preview.notices.isEmpty && preview.commands.isEmpty)
                  const Text('未产生提示或发送指令。'),
                for (final line in preview.notices)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.info_outline),
                    title: Text(line),
                  ),
                for (final command in preview.commands)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.terminal),
                    title: SelectableText(command),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> _editLuaPluginParameters(LuaPluginRecord record) async {
    final parameters = widget.session.luaPluginParameters(record.bundle.id);
    if (parameters.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('这个 Lua 入口没有可识别的 CFG 参数表')),
        );
      }
      return;
    }
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => _LuaParameterDialog(
        pluginName: record.bundle.name,
        parameters: parameters,
      ),
    );
    if (values == null || !mounted) return;
    await _action(() async {
      await luaStorage.backup(record);
      final updatedBundle = widget.session.updateLuaPluginParameters(
        record.bundle.id,
        values,
      );
      final next = [
        for (final item in luaPlugins)
          if (item.bundle.id == record.bundle.id)
            LuaPluginRecord(
              updatedBundle,
              enabled: item.enabled,
              validated: false,
            )
          else
            item,
      ];
      await luaStorage.save(next);
      if (mounted) setState(() => luaPlugins = next);
    });
  }

  Future<void> _setLuaPlugin(LuaPluginRecord record, bool enabled) async {
    await _action(() async {
      if (enabled && !record.validated) {
        throw const FormatException('请先运行离线预检，通过后再合并启用');
      }
      if (!await widget.session.setLuaPluginEnabled(
        record.bundle.id,
        enabled,
      )) {
        throw const FormatException('Lua 插件状态切换失败');
      }
      final next = [
        for (final item in luaPlugins)
          if (item.bundle.id == record.bundle.id)
            LuaPluginRecord(
              item.bundle,
              enabled: enabled,
              validated: item.validated,
            )
          else
            item,
      ];
      await luaStorage.save(next);
      if (mounted) setState(() => luaPlugins = next);
    });
  }

  Future<void> _removeLuaPlugin(LuaPluginRecord record) async {
    await _action(() async {
      await widget.session.removeLuaPlugin(record.bundle.id);
      final next = luaPlugins
          .where((item) => item.bundle.id != record.bundle.id)
          .toList();
      await luaStorage.save(next);
      if (mounted) setState(() => luaPlugins = next);
    });
  }

  Future<void> _action(Future<void> Function() fn) async {
    if (error != null) setState(() => error = null);
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => error = _automationError(e));
    }
  }

  Future<void> _mergeImported({
    Iterable<AutomationTrigger> rules = const [],
    Iterable<AutomationRobot> robots = const [],
    Iterable<AutomationAlias> aliases = const [],
  }) async {
    if (scope != widget.session.automationScope || !writable) {
      throw const FormatException('连接身份已变化，请重新打开机枢');
    }
    final next = await storage.mergeImported(
      rules: rules,
      robots: robots,
      aliases: aliases,
    );
    final savedAliases = await storage.readAliases();
    if (scope != widget.session.automationScope) return;
    runtime.updateTriggers(next.rules, library: true);
    widget.session.updateAutomationAliases(savedAliases);
    _refreshLibrary(next);
  }

  void _editRule([AutomationTrigger? rule]) => _automationSheet<void>(
    context,
    rule == null ? '新建触发器' : '编辑触发器',
    (context) => _TriggerEditor(
      rule: rule,
      runtime: runtime,
      save: (next) => _save((
        rules: [...library.rules.where((item) => item.id != next.id), next],
        robots: library.robots,
      )),
      remove: rule == null
          ? null
          : () => _save((
              rules: library.rules.where((item) => item.id != rule.id).toList(),
              robots: library.robots,
            )),
    ),
  );

  Future<void> _transfer({
    String? initial,
    bool? robots,
    bool bundle = false,
  }) async {
    final isRobot = robots ?? bots;
    await _automationSheet<void>(
      context,
      bundle
          ? '导入方案'
          : isRobot
          ? '机器人 · 导入与导出'
          : '触发器 · 导入与导出',
      (context) => _AutomationTransfer(
        robots: isRobot,
        openBundle: bundle,
        existingRuleIds: library.rules.map((rule) => rule.id).toSet(),
        existingAliasIds: widget.session.automationAliases
            .map((alias) => alias.id)
            .toSet(),
        existingJobIds: library.robots.map((job) => job.id).toSet(),
        availableRules: maxAutomationTriggers - library.rules.length,
        availableAliases:
            maxAutomationAliases - widget.session.automationAliases.length,
        saveBundle: (rules, aliases, jobs) async {
          await _mergeImported(rules: rules, aliases: aliases, robots: jobs);
          if (mounted) setState(() => bots = true);
        },
        saveLegacy: (text, importedAliases) {
          return _mergeImported(
            rules: decodeAutomationTriggers(
              text,
              allowEmpty: true,
            ).map((rule) => rule.edited(enabled: false)),
            aliases: importedAliases,
          );
        },
        initial:
            initial ??
            (isRobot
                ? encodeAutomationRobots(library.robots)
                : encodeAutomationTriggers(library.rules)),
        save: (text) {
          if (isRobot) {
            return _mergeImported(robots: decodeAutomationRobots(text));
          }
          final imported = decodeAutomationTriggers(text)
              .map((rule) => rule.edited(enabled: false))
              .toList();
          return _mergeImported(rules: imported).then((_) {
            if (mounted && imported.any((rule) => rule.taskKey.isNotEmpty)) {
              setState(() => bots = true);
            }
          });
        },
      ),
    );
  }

  Future<void> _plan(AutomationRobot plan) => _robotSheet<void>(
    context,
    plan.name,
    (context) => _RobotDetails(
      plan: plan,
      runtime: runtime,
      flowEditor: () => _editRobot(plan),
      edit: () =>
          _transfer(initial: encodeAutomationRobots([plan]), robots: true),
      remove: () => _removePlan(plan),
    ),
  );

  Future<void> _enableRules() async {
    final original = library.rules;
    final rules = original.where((rule) => rule.taskKey.isEmpty).toList();
    final prompts = <String, String>{
      for (final rule in rules.where((rule) => rule.enabled))
        ...rule.scriptPrompts,
    };
    final inputs = AutomationTrigger.scriptInputs(
      rules.where((rule) => rule.enabled),
    );
    final values = <String, String>{};
    if (inputs.isNotEmpty) {
      final confirmed = await _confirmAutomationAction(
        context,
        '脚本初值',
        '开启监听',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('只在本次连接使用。列表用 | 分隔。留空的变量须由回包赋值后才能使用。'),
            for (final name in inputs)
              TextFormField(
                decoration: InputDecoration(labelText: prompts[name] ?? name),
                maxLength: 256,
                onChanged: (text) {
                  if (text.trim().isEmpty) {
                    values.remove(name);
                  } else {
                    values[name] = text.trim();
                  }
                },
              ),
          ],
        ),
      );
      if (!mounted ||
          !confirmed ||
          scope != widget.session.automationScope ||
          !identical(original, library.rules)) {
        return;
      }
    }
    runtime.enableTriggers(rules, inputs: values);
  }

  Future<void> _setGroupRules(String group, bool enabled) async {
    final changed = library.rules
        .where(
          (rule) =>
              rule.taskKey.isEmpty &&
              rule.group == group &&
              rule.enabled != enabled,
        )
        .toList();
    if (!writable || changed.isEmpty) return;
    if (enabled) {
      final confirmed = await _confirmAutomationAction(
        context,
        '启用「${group.isEmpty ? '未分组' : group}」的 ${changed.length} 条规则？',
        '确认启用',
        content: Text(
          [
            if (!runtime.isTriggerGroupEnabled(group))
              '本组已暂停，恢复运行后生效。'
            else if (!runtime.enabled)
              '保存后，点击「启用触发器」开始监听。'
            else
              '正在监听，保存后立即生效。',
            for (final rule in changed) '${rule.name} · ${_triggerMode(rule)}',
          ].join('\n'),
        ),
      );
      if (!confirmed || !mounted) return;
    }
    if (scope != widget.session.automationScope || !writable) {
      throw const FormatException('连接身份已变化，请重新打开机枢');
    }
    setState(() => writable = false);
    try {
      final next = await storage.mergeImported(
        rules: changed.map((rule) => rule.edited(enabled: enabled)),
      );
      if (scope != widget.session.automationScope) return;
      runtime.updateTriggers(next.rules, library: true);
      _refreshLibrary(next);
    } finally {
      if (mounted) {
        setState(() => writable = scope == widget.session.automationScope);
      }
    }
  }

  Widget _groupControls(String group, List<AutomationTrigger> rules) {
    final count = rules.where((rule) => rule.enabled).length;
    final active = runtime.isTriggerGroupEnabled(group);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (group.isNotEmpty)
          SwitchListTile(
            title: Text(group),
            subtitle: Text(active ? '本次会话 · 允许运行' : '本次会话 · 已暂停'),
            value: active,
            onChanged: writable
                ? (enabled) => runtime.setTriggerGroupEnabled(group, enabled)
                : null,
          )
        else
          const ListTile(title: Text('未分组')),
        if (rules.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('触发器已启用 $count/${rules.length}'),
                if (count < rules.length)
                  TextButton(
                    onPressed: writable
                        ? () => _action(() => _setGroupRules(group, true))
                        : null,
                    child: const Text('全部启用'),
                  ),
                if (count > 0)
                  TextButton(
                    onPressed: writable
                        ? () => _action(() => _setGroupRules(group, false))
                        : null,
                    child: const Text('全部停用'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final groups = <String, List<AutomationTrigger>>{};
    final packages = <String, List<AutomationTrigger>>{};
    final shortcuts = <String, List<AutomationAlias>>{};
    final ordinary = <AutomationTrigger>[];
    final studyOnly = library.rules.every(
      (r) => r.taskKey.isEmpty || r.group == '逐门请教',
    );
    for (final rule in library.rules) {
      if (rule.taskKey.isNotEmpty) {
        final study =
            rule.group == '逐门请教' && (rule.scriptTitle == '逐门请教' || studyOnly);
        final key =
            rule.scriptScope.isEmpty && rule.scriptTitle.isEmpty && !study
            ? 'existing'
            : rule.taskKey;
        (packages[key] ??= []).add(rule);
        continue;
      }
      ordinary.add(rule);
      (groups[rule.group] ??= []).add(rule);
    }
    for (final alias in widget.session.automationAliases) {
      if (alias.scriptScope.isNotEmpty || alias.id.startsWith('lsu-')) {
        final key = alias.scriptScope.isEmpty ? 'existing' : alias.scriptScope;
        (shortcuts[key] ??= []).add(alias);
        packages[key] ??= [];
        continue;
      }
      if (alias.group.isNotEmpty) groups[alias.group] ??= [];
    }
    return ListenableBuilder(
      listenable: runtime,
      builder: (context, _) => widget.quick
          ? ListView(
              padding: const EdgeInsets.all(10),
              children: [
                if (loading) const LinearProgressIndicator(),
                if (error case final message?) Text(message),
                _robotGrid(packages, shortcuts),
              ],
            )
          : Column(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SettingsGroup('运行状态', [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Column(
                      spacing: 6,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('触发器'),
                              selected: !bots,
                              onSelected: (_) => setState(() => bots = false),
                            ),
                            ChoiceChip(
                              label: const Text('机器人'),
                              selected: bots,
                              onSelected: (_) => setState(() => bots = true),
                            ),
                            ActionChip(
                              label: const Text('指令别名'),
                              onPressed: writable
                                  ? () => _automationSheet<void>(
                                      context,
                                      '指令别名',
                                      (_) => _AliasSettings(
                                        session: widget.session,
                                      ),
                                    )
                                  : null,
                            ),
                            ActionChip(
                              label: const Text('录制与回放'),
                              onPressed: () => _automationSheet<void>(
                                context,
                                '录制与回放',
                                (_) => _AutomationReplayView(
                                  session: widget.session,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${runtime.enabled ? '触发器监听中' : '触发器已停止'} · ${runtime.robotStatus}${runtime.running && runtime.completed > 0 ? ' · 已完成 ${runtime.completed} 次' : ''}',
                        ),
                        if (runtime.activeScriptTitle case final task?)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('运行中 · $task'),
                            trailing: TextButton(
                              onPressed: runtime.stopScriptTask,
                              child: const Text('停止任务'),
                            ),
                          ),
                        _Hint(
                          bots
                              ? '点任务填写参数，长按更换图标。'
                              : '触发器收到指定消息后执行。导入的脚本包在「机器人」里按任务运行。',
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 3,
                          children: [
                            if (!bots) ...[
                              FilledButton.tonal(
                                onPressed: writable ? () => _editRule() : null,
                                child: const Text('新建触发器'),
                              ),
                              TextButton(
                                onPressed: writable
                                    ? () => _action(() async {
                                        if (runtime.enabled) {
                                          runtime.pauseTriggers();
                                        } else {
                                          await _enableRules();
                                        }
                                      })
                                    : null,
                                child: Text(
                                  runtime.enabled ? '停止触发器' : '启用触发器',
                                ),
                              ),
                            ] else ...[
                              FilledButton.tonalIcon(
                                onPressed: writable
                                    ? () => _transfer(bundle: true)
                                    : null,
                                icon: const Icon(Icons.folder_open_outlined),
                                label: const Text('导入脚本包'),
                              ),
                              FilledButton.tonal(
                                onPressed: writable ? _newFlow : null,
                                child: const Text('新建方案'),
                              ),
                              if (!widget.session.isAnsi ||
                                  widget.session.allowsXianlvTools)
                                TextButton(
                                  onPressed: writable
                                      ? () => _action(() async {
                                          final sample = await rootBundle
                                              .loadString(
                                                'assets/ng-taixuan.json',
                                              );
                                          if (mounted) {
                                            await _transfer(
                                              initial: sample,
                                              robots: true,
                                            );
                                          }
                                        })
                                      : null,
                                  child: const Text('内置太玄方案'),
                                ),
                            ],
                            TextButton(
                              onPressed: writable ? () => _transfer() : null,
                              child: const Text('导入与导出'),
                            ),
                            if (runtime.running ||
                                runtime.enabled ||
                                runtime.activeScriptTitle != null)
                              TextButton(
                                onPressed: () => runtime.stop('已手动停止'),
                                child: const Text('全部停止'),
                              ),
                          ],
                        ),
                        if (loading) const LinearProgressIndicator(),
                        if (error case final message?)
                          Text(
                            message,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                ]),
                _SettingsGroup('Lua 插件', [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('兼容 LordStar Lua 收发钩子、计时器和 TSV 数据文件。'),
                        const SizedBox(height: 8),
                        FilledButton.tonalIcon(
                          onPressed: writable ? _importLuaPlugin : null,
                          icon: const Icon(Icons.file_open_outlined),
                          label: const Text('导入 Lua 与配套文件'),
                        ),
                        if (luaPlugins.isEmpty)
                          const ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('尚未导入 Lua 插件'),
                            subtitle: Text('可同时选择一个或多个 .lua、.tsv、.txt 文件。'),
                          ),
                        for (final record in luaPlugins)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(record.bundle.name),
                            leading: Switch(
                              value: record.enabled,
                              onChanged:
                                  writable &&
                                      (record.validated || record.enabled)
                                  ? (value) => _setLuaPlugin(record, value)
                                  : null,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: '编辑脚本参数',
                                  onPressed: writable
                                      ? () => _editLuaPluginParameters(record)
                                      : null,
                                  icon: const Icon(Icons.tune_outlined),
                                ),
                                IconButton(
                                  tooltip: '离线预检',
                                  onPressed: writable
                                      ? () => _testLuaPlugin(record)
                                      : null,
                                  icon: const Icon(Icons.science_outlined),
                                ),
                                IconButton(
                                  tooltip: '移除插件',
                                  onPressed: writable
                                      ? () => _removeLuaPlugin(record)
                                      : null,
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                            isThreeLine: true,
                            subtitle: Text(
                              '${record.bundle.sources.length} 个 Lua 模块 · ${record.bundle.files.length} 个数据文件\n${record.enabled
                                  ? '运行中'
                                  : record.validated
                                  ? '预检通过 · 可合并启用'
                                  : '隔离草稿 · 待预检'}',
                            ),
                          ),
                      ],
                    ),
                  ),
                ]),
                if (!bots && groups.isNotEmpty)
                  _SettingsGroup('分组', [
                    for (final entry in groups.entries)
                      _groupControls(entry.key, entry.value),
                  ]),
                if (packages.isNotEmpty && !bots)
                  ListTile(
                    title: Text('已导入 ${packages.length} 个脚本包'),
                    trailing: TextButton(
                      onPressed: () => setState(() => bots = true),
                      child: const Text('查看任务'),
                    ),
                  ),
                if (bots)
                  _robotGrid(packages, shortcuts)
                else
                  _SettingsGroup('触发规则', [
                    for (final rule in ordinary)
                      ListTile(
                        leading: rule.manual
                            ? IconButton(
                                tooltip: '运行一次',
                                icon: const Icon(Icons.play_arrow),
                                onPressed:
                                    writable &&
                                        runtime.hasActiveTrigger(rule.id)
                                    ? () => _action(() async {
                                        if (!runtime.invokeTrigger(rule.id)) {
                                          throw const FormatException(
                                            '暂时无法执行，请检查连接、冷却和次数上限',
                                          );
                                        }
                                      })
                                    : null,
                              )
                            : null,
                        title: Text(rule.name),
                        subtitle: Text(
                          '${rule.enabled ? '启用' : '停用'} · ${_triggerMode(rule)} · 命中 ${runtime.countFor(rule.id)} 次',
                        ),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: writable ? () => _editRule(rule) : null,
                      ),
                    if (!loading && ordinary.isEmpty && packages.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 14),
                        child: _Hint('暂无规则，可新建规则或导入分享。'),
                      ),
                  ]),
                if (!bots)
                  _SettingsGroup('最近执行', [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                      child: runtime.logs.isEmpty
                          ? const Text('尚无记录')
                          : Text(
                              runtime.logs.join('\n'),
                              style: const TextStyle(height: 1.6),
                            ),
                    ),
                  ]),
              ],
            ),
    );
  }
}

String _triggerMode(AutomationTrigger rule) => rule.manual
    ? '手动'
    : rule.scriptDormant
    ? '等待脚本启动 · 每 ${rule.intervalMs / 1000} 秒'
    : rule.intervalMs > 0
    ? '每 ${rule.intervalMs / 1000} 秒'
    : _sourceLabel(rule.source);

String _sourceLabel(AutomationSource source) => switch (source) {
  AutomationSource.text => '正文',
  AutomationSource.channel => '频道',
  AutomationSource.scene => '场景',
  AutomationSource.all => '全部文字',
  AutomationSource.structured => '结构化事件',
};

Future<T?> _automationSheet<T>(
  BuildContext context,
  String title,
  WidgetBuilder body,
) => showDialog<T>(
  context: context,
  builder: (context) => Dialog.fullscreen(
    backgroundColor: Jianghu.paper(context),
    child: Scaffold(
      backgroundColor: Jianghu.paper(context),
      appBar: AppBar(title: Text(title), leading: const CloseButton()),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: body(context),
          ),
        ),
      ),
    ),
  ),
);

Future<T?> _robotSheet<T>(
  BuildContext context,
  String title,
  WidgetBuilder body,
) => showDialog<T>(
  context: context,
  barrierColor: Colors.black54,
  builder: (context) {
    final narrow = MediaQuery.sizeOf(context).width < 640;
    final content = Scaffold(
      backgroundColor: Jianghu.paper(context),
      appBar: AppBar(title: Text(title), leading: const CloseButton()),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: body(context),
          ),
        ),
      ),
    );
    if (narrow) return Dialog.fullscreen(child: content);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 32),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 900,
          maxHeight: MediaQuery.sizeOf(context).height - 64,
        ),
        child: content,
      ),
    );
  },
);

Future<bool> _confirmAutomationDelete(BuildContext context, String title) =>
    _confirmAutomationAction(context, title, '删除');

Future<bool> _confirmAutomationAction(
  BuildContext context,
  String title,
  String action, {
  Widget? content,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        scrollable: content != null,
        content: content,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class _LuaParameterDialog extends StatefulWidget {
  const _LuaParameterDialog({
    required this.pluginName,
    required this.parameters,
  });

  final String pluginName;
  final List<LuaPluginParameter> parameters;

  @override
  State<_LuaParameterDialog> createState() => _LuaParameterDialogState();
}

class _LuaParameterDialogState extends State<_LuaParameterDialog> {
  late final Map<String, TextEditingController> _text = {
    for (final parameter in widget.parameters)
      if (parameter.type != LuaPluginParameterType.boolean)
        parameter.key: TextEditingController(text: parameter.value),
  };
  late final Map<String, bool> _bool = {
    for (final parameter in widget.parameters)
      if (parameter.type == LuaPluginParameterType.boolean)
        parameter.key: parameter.value.toLowerCase() == 'true',
  };
  String error = '';

  @override
  void dispose() {
    for (final controller in _text.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    try {
      final values = <String, String>{
        for (final entry in _text.entries) entry.key: entry.value.text.trim(),
        for (final entry in _bool.entries) entry.key: '${entry.value}',
      };
      for (final parameter in widget.parameters) {
        if (parameter.type == LuaPluginParameterType.number &&
            num.tryParse(values[parameter.key] ?? '') == null) {
          throw FormatException('参数 ${parameter.key} 必须是数字');
        }
      }
      Navigator.of(context).pop(values);
    } on FormatException catch (failure) {
      setState(() => error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.pluginName} · 脚本参数'),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('修改后会保留在这个 Lua 插件源码中。保存后请重新离线预检。'),
            ),
            const SizedBox(height: 12),
            for (final parameter in widget.parameters)
              if (parameter.type == LuaPluginParameterType.boolean)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(parameter.key),
                  subtitle: parameter.comment.isEmpty
                      ? null
                      : Text(parameter.comment),
                  value: _bool[parameter.key] ?? false,
                  onChanged: (value) =>
                      setState(() => _bool[parameter.key] = value),
                )
              else ...[
                TextField(
                  controller: _text[parameter.key],
                  keyboardType: parameter.type == LuaPluginParameterType.number
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  decoration: InputDecoration(
                    labelText: parameter.key,
                    helperText: parameter.comment.isEmpty
                        ? null
                        : parameter.comment,
                  ),
                ),
                const SizedBox(height: 10),
              ],
            if (error.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存参数')),
    ],
  );
}
