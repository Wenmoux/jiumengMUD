// [INPUT]: 账号方案、脚本包、运行快照与本地图标偏好。
// [OUTPUT]: 任务宫格、按运行状态更新的卡片、流程编辑与图标选择。
// [POS]: 机枢与快捷指令共用的机器人入口，详情复用同一会话运行器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _RobotLaunchers on _WorkspaceState {
  bool _openRobotList({bool importFile = false}) {
    final session = widget.session;
    _refresh(() {
      settingsOpen = false;
      subPanel = null;
      commandOpen = false;
      localPanel = (
        title: '机器人任务',
        width: 780.0,
        form: false,
        content: _AutomationSettings(
          key: UniqueKey(),
          session: session,
          quick: true,
          importFile: importFile,
          openBuiltin: (order) {
            _closeLocal();
            session.send(order);
          },
        ),
      );
    });
    return true;
  }
}

const _taskIcons = <String, IconData>{
  '任务': Icons.assignment_outlined,
  '读书': Icons.menu_book_outlined,
  '抄写': Icons.history_edu_outlined,
  '修习': Icons.self_improvement_outlined,
  '草药': Icons.spa_outlined,
  '行路': Icons.explore_outlined,
  '镖车': Icons.local_shipping_outlined,
  '派送': Icons.inventory_2_outlined,
  '缝制': Icons.content_cut_outlined,
  '打工': Icons.handyman_outlined,
  '飞鸟': Icons.flutter_dash_outlined,
  '状态': Icons.monitor_heart_outlined,
  '茶花': Icons.local_florist_outlined,
  '信件': Icons.mail_outline,
  '练功': Icons.sports_martial_arts_outlined,
  '游戏': Icons.sports_esports_outlined,
  '星标': Icons.star_outline,
  '脚本': Icons.folder_open_outlined,
};

String _taskIcon(String title) {
  for (final entry in const {
    '大理': '茶花',
    '请教': '读书',
    '分药': '草药',
    '抄书': '抄写',
    '打坐': '修习',
    '镖车': '镖车',
    '派送': '派送',
    '裁缝': '缝制',
    '打工': '打工',
    '打鸟': '飞鸟',
    '状态': '状态',
    '技能': '练功',
    '太玄': '练功',
    '游戏': '游戏',
    '脚本': '脚本',
  }.entries) {
    if (title.contains(entry.key)) return entry.value;
  }
  return '任务';
}

typedef _TaskTile = ({
  String id,
  String name,
  ({String status, bool active}) Function() state,
  VoidCallback open,
  Future<void> Function()? run,
  VoidCallback? edit,
  Future<void> Function()? remove,
});

extension _RobotLibrary on _AutomationSettingsState {
  Future<void> _removePlan(AutomationRobot plan) async {
    if (runtime.robotReport(plan.id).running) {
      throw const FormatException('请先停止当前任务');
    }
    await _save((
      rules: library.rules,
      robots: library.robots.where((p) => p.id != plan.id).toList(),
    ));
  }

  Future<void> _pickIcon(_TaskTile item) async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('更换图标 · ${item.name}'),
        scrollable: true,
        content: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final pair in _taskIcons.entries)
              IconButton(
                tooltip: pair.key,
                icon: Icon(pair.value),
                isSelected:
                    (icons[item.id] ?? _taskIcon(item.name)) == pair.key,
                onPressed: () => Navigator.pop(ctx, pair.key),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('恢复默认'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted || scope != widget.session.automationScope) {
      return;
    }
    await storage.setIcon(item.id, chosen.isEmpty ? null : chosen);
    final saved = await storage.readIcons();
    if (mounted) _applyIcons(saved);
  }

  Widget _robotGrid(
    Map<String, List<AutomationTrigger>> packages,
    Map<String, List<AutomationAlias>> shortcuts,
  ) {
    final items = <_TaskTile>[];
    for (final plan in library.robots) {
      items.add((
        id: plan.id,
        name: plan.name,
        state: () {
          final report = runtime.robotReport(plan.id);
          return (status: report.status, active: report.running);
        },
        open: () => _plan(plan),
        run: () async {
          if (runtime.robotReport(plan.id).running) {
            runtime.stopRobot('已手动停止');
            return;
          }
          if (plan.inputLabels.isNotEmpty) {
            _plan(plan);
            return;
          }
          await runtime.startRobot(plan, 1);
        },
        edit: () => _editRobot(plan),
        remove: () => _removePlan(plan),
      ));
    }
    for (final entry in packages.entries) {
      final rules = entry.value;
      final aliases = shortcuts[entry.key] ?? const <AutomationAlias>[];
      final flow = restoredFlows.putIfAbsent(
        entry.key,
        () => restoreDaliFlow(rules),
      );
      final singleGroup =
          rules.isNotEmpty &&
          aliases.isEmpty &&
          rules.first.group.isNotEmpty &&
          rules.every((r) => r.group == rules.first.group);
      final singleEntry = rules.where((r) => r.manual).singleOrNull;
      final entryName = singleEntry?.name;
      final linkedLabel =
          entryName != null && AutomationFlow.isStartLabel(entryName)
          ? linkedLabels.putIfAbsent(
              entry.key,
              () => AutomationFlow.discover(rules).singleOrNull?.label ?? '',
            )
          : '';
      final title = flow.isNotEmpty
          ? '大理任务'
          : linkedLabel.isNotEmpty && linkedLabel != entryName
          ? linkedLabel
          : entryName != null &&
                (singleEntry!.scriptChoice ||
                    !singleGroup ||
                    rules.first.group == '任务') &&
                !const {'开始', '运行', '启动'}.contains(entryName)
          ? entryName
          : singleGroup
          ? rules.first.group
          : [
                  for (final rule in rules) rule.scriptTitle,
                  for (final alias in aliases) alias.scriptTitle,
                ].where((n) => n.isNotEmpty).firstOrNull ??
                '已导入脚本';
      final key = 'script:${entry.key}';
      bool active() =>
          runtime.scriptTaskKey == key && runtime.activeScriptTitle != null;
      Future<void> remove() async {
        if (runtime.scriptTaskKey == key && runtime.activeScriptTitle != null) {
          throw const FormatException('请先停止当前任务');
        }
        final ids = rules.map((r) => r.id).toSet();
        final aliasIds = aliases.map((a) => a.id).toSet();
        await _save(
          (
            rules: library.rules.where((r) => !ids.contains(r.id)).toList(),
            robots: library.robots,
          ),
          aliases: widget.session.automationAliases
              .where((a) => !aliasIds.contains(a.id))
              .toList(),
        );
      }

      void itemOpen() => _automationSheet<void>(
        context,
        title,
        (sheet) => _ScriptTasks(
          rules: rules,
          aliases: aliases,
          runtime: runtime,
          title: title,
          flow: flow,
          taskKey: key,
          remove: remove,
          editFlow: rules.isEmpty
              ? null
              : () {
                  Navigator.of(sheet).pop();
                  _editScripts(rules);
                },
          edit: (rule) {
            Navigator.of(sheet).pop();
            _editRule(rule);
          },
        ),
      );
      Future<void> runScript() async {
        final candidate = AutomationFlow.discover(rules).singleOrNull;
        if (candidate == null || candidate.requiredInputs.isNotEmpty) {
          itemOpen();
          return;
        }
        // 导入脚本按 LordStar 习惯持续监听；脚本自行完成或用户点击停止。
        runtime.startFlow(
          title,
          candidate,
          taskKey: key,
          inputs: {},
          limit: 0,
          retryOnTimeout: true,
        );
      }

      items.add((
        id: key,
        name: title,
        state: () => (
          status: active()
              ? '运行中'
              : runtime.scriptTaskKey == key
              ? '已停止'
              : '未运行',
          active: active(),
        ),
        run: () async {
          if (active()) {
            runtime.stopScriptTask();
          } else {
            await runScript();
          }
        },
        remove: remove,
        edit: rules.isEmpty ? null : () => _editScripts(rules),
        open: itemOpen,
      ));
    }
    if (widget.session.ansiCapability('advancedAnsiTools')) {
      items.add((
        id: 'builtin:shooter',
        name: '自动小游戏',
        state: () => (status: '内置', active: false),
        run: null,
        open: () => widget.openBuiltin?.call('_ansi_shooter'),
        edit: null,
        remove: null,
      ));
    }
    return SliverMainAxisGroup(
      slivers: [
        if (widget.quick)
          SliverToBoxAdapter(
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: writable ? () => _transfer(bundle: true) : null,
                  icon: const Icon(Icons.file_open_outlined, size: 18),
                  label: const Text('导入方案'),
                ),
                OutlinedButton.icon(
                  onPressed: writable ? _newFlow : null,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新建方案'),
                ),
                _watchRuntime(
                  () => runtime.running || runtime.activeScriptTitle != null,
                  () => runtime.running || runtime.activeScriptTitle != null
                      ? TextButton(
                          onPressed: () {
                            if (runtime.running) runtime.stopRobot('已手动停止');
                            runtime.stopScriptTask();
                          },
                          child: const Text('停止任务'),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        if (items.isEmpty && !loading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: _Hint('暂无机器人，导入方案后在这里启程。'),
            ),
          ),
        if (items.isNotEmpty)
          SliverLayoutBuilder(
            builder: (context, bounds) {
              final width = bounds.crossAxisExtent;
              final columns = width < 232
                  ? 1
                  : (width / 162).floor().clamp(2, 6);
              final tileWidth = (width - 8 * (columns - 1)) / columns;
              return SliverList.builder(
                itemCount: (items.length + columns - 1) ~/ columns,
                itemBuilder: (context, row) {
                  final start = row * columns;
                  final end = math.min(start + columns, items.length);
                  return Padding(
                    padding: EdgeInsets.only(top: row == 0 ? 6 : 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        for (final item in items.getRange(start, end))
                          SizedBox(
                            width: tileWidth,
                            child: _watchRuntime(
                              item.state,
                              () => _robotTile(item),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
      ],
    );
  }

  Widget _robotTile(_TaskTile item) {
    final (:status, :active) = item.state();
    final accent = active ? Jianghu.cinnabar(context) : Jianghu.gold(context);
    return Material(
      key: ValueKey('robot-${item.id}'),
      color: active ? Jianghu.bronzeTint(context) : Jianghu.raised(context),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: active ? accent : Jianghu.line(context)),
        borderRadius: BorderRadius.circular(7),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: writable ? item.open : null,
        onLongPress: writable ? () => _action(() => _pickIcon(item)) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _taskIcons[icons[item.id]] ??
                        _taskIcons[_taskIcon(item.name)],
                    size: 25,
                    color: accent,
                  ),
                  const Spacer(),
                  if (item.run != null)
                    IconButton(
                      key: ValueKey('robot-run-${item.id}'),
                      tooltip: active ? '停止${item.name}' : '运行${item.name}',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      onPressed: !writable ? null : () => _action(item.run!),
                      icon: Icon(
                        active
                            ? Icons.stop_circle_outlined
                            : Icons.play_circle_outline,
                        size: 21,
                        color: accent,
                      ),
                    ),
                  PopupMenuButton<String>(
                    enabled: writable,
                    tooltip: '管理${item.name}',
                    icon: Icon(Icons.more_horiz, color: Jianghu.muted(context)),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 122),
                    onSelected: (choice) => _action(() async {
                      if (choice == 'icon') return _pickIcon(item);
                      if (choice == 'edit') item.edit?.call();
                      if (choice == 'remove' &&
                          await _confirmAutomationDelete(
                            context,
                            '删除「${item.name}」？',
                          )) {
                        await item.remove!();
                      }
                    }),
                    itemBuilder: (_) => [
                      if (item.edit != null)
                        PopupMenuItem(
                          value: 'edit',
                          enabled: !active,
                          child: const Text('编辑流程'),
                        ),
                      const PopupMenuItem(value: 'icon', child: Text('更换图标')),
                      if (item.remove != null)
                        PopupMenuItem(
                          value: 'remove',
                          enabled: !active,
                          child: const Text('删除方案'),
                        ),
                    ],
                  ),
                ],
              ),
              Tooltip(
                message: item.name,
                triggerMode: TooltipTriggerMode.manual,
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontFamilyFallback: Jianghu.serif,
                    color: Jianghu.ink(context),
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                active && status != '运行中' ? '运行中 · $status' : status,
                style: TextStyle(
                  color: active ? accent : Jianghu.muted(context),
                  fontSize: 12,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
