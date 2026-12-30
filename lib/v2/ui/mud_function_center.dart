/*
 * [INPUT]: MudSessionRuntimeView、区服列表、会话摘要与 MudWorkspaceActions。
 * [OUTPUT]: 一级功能中心（插件/触发器/机器人/别名/定时器/运行日志/GPS/战报/区服/会话）。
 * [POS]: 遵循附录 A.5，避免把所有自动化能力塞进单一弹窗，确保独立日志与页面结构清晰。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _MudFunctionCenterPage extends StatefulWidget {
  const _MudFunctionCenterPage({
    required this.initialSection,
    required this.palette,
    required this.snapshot,
    required this.profile,
    required this.profiles,
    required this.sessions,
    required this.runtime,
    required this.diagnostics,
    required this.actions,
    this.onCommand,
  });

  final MudFunctionSection initialSection;
  final MudChromePalette palette;
  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final List<MudServerProfile> profiles;
  final List<MudWorkspaceSession> sessions;
  final MudSessionRuntimeView runtime;
  final List<MudProtocolDiagnostic> diagnostics;
  final MudWorkspaceActions actions;
  final ValueChanged<String>? onCommand;

  @override
  State<_MudFunctionCenterPage> createState() => _MudFunctionCenterPageState();
}

class _MudFunctionCenterPageState extends State<_MudFunctionCenterPage> {
  late MudFunctionSection _section;
  MudLogCategory? _logFilter;
  String _reportRange = '本次会话';
  late final TextEditingController _replayInput;
  String _replayRobotId = '';
  String _replayOutput = '';
  bool _replayRunning = false;

  static const _navItems = <(MudFunctionSection, IconData, String)>[
    (MudFunctionSection.plugins, Icons.extension_outlined, '插件'),
    (MudFunctionSection.triggers, Icons.bolt_outlined, '触发器'),
    (MudFunctionSection.robots, Icons.smart_toy_outlined, '机器人'),
    (MudFunctionSection.aliases, Icons.shortcut_outlined, '别名'),
    (MudFunctionSection.timers, Icons.timer_outlined, '定时器'),
    (MudFunctionSection.logs, Icons.receipt_long_outlined, '运行日志'),
    (MudFunctionSection.diagnostics, Icons.bug_report_outlined, '协议诊断'),
    (MudFunctionSection.gps, Icons.map_outlined, 'GPS 地图'),
    (MudFunctionSection.report, Icons.bar_chart_outlined, '战报统计'),
    (MudFunctionSection.profiles, Icons.dns_outlined, '区服配置'),
    (MudFunctionSection.sessions, Icons.layers_outlined, '会话管理'),
    (MudFunctionSection.variables, Icons.data_object_outlined, '运行变量'),
    (MudFunctionSection.replay, Icons.replay_outlined, '回放预演'),
  ];

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
    _replayInput = TextEditingController(text: widget.runtime.replay.encode());
  }

  @override
  void dispose() {
    _replayInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return _ModalPageScaffold(
      palette: palette,
      title: '旧梦功能中心',
      subtitle: '插件、触发器、机器人、运行日志、GPS 与战报均与主终端解耦运行',
      icon: Icons.dashboard_customize_outlined,
      body: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 760;
          final body = _buildSection(context);
          if (wide) {
            return Row(
              children: [
                Container(
                  width: 176,
                  decoration: BoxDecoration(
                    color: palette.panel,
                    border: Border(right: BorderSide(color: palette.line)),
                  ),
                  child: ListView(
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final item in _navItems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: InkWell(
                            onTap: () => setState(() => _section = item.$1),
                            borderRadius: BorderRadius.circular(3),
                            child: Container(
                              height: 36,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                color: _section == item.$1
                                    ? palette.accentSoft
                                    : Colors.transparent,
                                border: Border.all(
                                  color: _section == item.$1
                                      ? palette.accent
                                      : Colors.transparent,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    item.$2,
                                    size: 16,
                                    color: _section == item.$1
                                        ? palette.accent
                                        : palette.muted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      item.$3,
                                      style: TextStyle(
                                        color: _section == item.$1
                                            ? palette.accent
                                            : palette.ink,
                                        fontSize: 12.5,
                                        fontWeight: _section == item.$1
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(child: body),
              ],
            );
          }
          // 手机端采用两排网格分类栏（避免截断半截标签）
          return Column(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: palette.panel,
                  border: Border(bottom: BorderSide(color: palette.line)),
                ),
                child: GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 5,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  childAspectRatio: 2.3,
                  children: [
                    for (final item in _navItems)
                      InkWell(
                        onTap: () => setState(() => _section = item.$1),
                        borderRadius: BorderRadius.circular(3),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _section == item.$1
                                ? palette.accentSoft
                                : palette.sunken,
                            border: Border.all(
                              color: _section == item.$1
                                  ? palette.accent
                                  : palette.line,
                            ),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            item.$3,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _section == item.$1
                                  ? palette.accent
                                  : palette.ink,
                              fontSize: 11,
                              fontWeight: _section == item.$1
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(child: body),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSection(BuildContext context) {
    return switch (_section) {
      MudFunctionSection.plugins => _buildPluginsSection(context),
      MudFunctionSection.triggers => _buildAutomationSection(
        context,
        MudAutomationKind.trigger,
      ),
      MudFunctionSection.aliases => _buildAutomationSection(
        context,
        MudAutomationKind.alias,
      ),
      MudFunctionSection.timers => _buildAutomationSection(
        context,
        MudAutomationKind.timer,
      ),
      MudFunctionSection.robots => _buildRobotsSection(context),
      MudFunctionSection.logs => _buildLogsSection(context),
      MudFunctionSection.diagnostics => _buildDiagnosticsSection(context),
      MudFunctionSection.gps => _MudGpsMapView(
        gps: widget.runtime.gps,
        room: widget.snapshot.room,
        palette: widget.palette,
        actions: widget.actions,
        onCommand: widget.onCommand,
      ),
      MudFunctionSection.report => _buildReportSection(context),
      MudFunctionSection.profiles => _MudProfilesView(
        profiles: widget.profiles,
        activeProfileId: widget.profile?.id,
        palette: widget.palette,
        actions: widget.actions,
        onClose: () => Navigator.of(context).pop(),
      ),
      MudFunctionSection.sessions => _MudSessionsView(
        sessions: widget.sessions,
        palette: widget.palette,
        actions: widget.actions,
        onOpenProfiles: () =>
            setState(() => _section = MudFunctionSection.profiles),
        onClose: () => Navigator.of(context).pop(),
      ),
      MudFunctionSection.variables => _buildVariablesSection(context),
      MudFunctionSection.replay => _buildReplaySection(context),
    };
  }

  Widget _buildReplaySection(BuildContext context) {
    final palette = widget.palette;
    final replay = widget.runtime.replay;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              onPressed: _replayRunning
                  ? null
                  : () => setState(() {
                      _replayInput.text = replay.encode();
                      _replayOutput = '';
                    }),
              icon: const Icon(Icons.sync, size: 15),
              label: const Text('读取当前录制'),
            ),
            OutlinedButton.icon(
              onPressed: _replayRunning ? null : _readReplayFile,
              icon: const Icon(Icons.folder_open_outlined, size: 15),
              label: const Text('读取文件'),
            ),
            OutlinedButton.icon(
              onPressed: _replayRunning ? null : _exportReplay,
              icon: const Icon(Icons.save_alt_outlined, size: 15),
              label: const Text('导出回放'),
            ),
            TextButton(
              onPressed: _replayRunning
                  ? null
                  : () {
                      widget.actions.onClearReplay?.call();
                      setState(() {
                        _replayInput.text = const MudReplaySnapshot().encode();
                        _replayOutput = '已清空当前录制';
                      });
                    },
              child: const Text('清空录制'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '当前录制 ${replay.events.length} 条事件 · ${replay.durationMs}ms。回放只预演规则和机器人动作，不向区服发送命令。',
          style: TextStyle(color: palette.muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _replayInput,
          enabled: !_replayRunning,
          minLines: 8,
          maxLines: 16,
          style: TextStyle(color: palette.ink, fontFamily: 'monospace'),
          decoration: InputDecoration(
            labelText: '回放 JSON',
            filled: true,
            fillColor: palette.terminal,
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _replayRobotId,
          decoration: const InputDecoration(labelText: '机器人预演'),
          items: [
            const DropdownMenuItem(value: '', child: Text('仅预演触发器')),
            for (final robot in widget.runtime.robots)
              DropdownMenuItem(value: robot.id, child: Text(robot.name)),
          ],
          onChanged: _replayRunning
              ? null
              : (value) => setState(() => _replayRobotId = value ?? ''),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _replayRunning ? null : _previewReplay,
          icon: const Icon(Icons.play_arrow_outlined),
          label: Text(_replayRunning ? '正在预演…' : '开始预演'),
        ),
        if (_replayRunning) const LinearProgressIndicator(),
        if (_replayOutput.isNotEmpty) ...[
          const SizedBox(height: 10),
          SelectableText(
            _replayOutput,
            style: TextStyle(color: palette.ink, height: 1.5),
          ),
        ],
      ],
    );
  }

  Future<void> _readReplayFile() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: '回放 JSON', extensions: ['json']),
        ],
      );
      if (file == null || !mounted) return;
      final content = await file.readAsString();
      MudReplaySnapshot.decode(content);
      setState(() {
        _replayInput.text = content;
        _replayOutput = '';
      });
    } catch (error) {
      if (mounted) setState(() => _replayOutput = '读取回放失败：$error');
    }
  }

  Future<void> _exportReplay() async {
    try {
      final replay = MudReplaySnapshot.decode(_replayInput.text);
      final destination = await getSaveLocation(
        suggestedName: 'jiumeng-replay.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON', extensions: ['json']),
        ],
      );
      if (destination == null || !mounted) return;
      await XFile.fromData(
        utf8.encode(replay.encode()),
        mimeType: 'application/json',
        name: 'jiumeng-replay.json',
      ).saveTo(destination.path);
      setState(() => _replayOutput = '已导出 jiumeng-replay.json');
    } catch (error) {
      if (mounted) setState(() => _replayOutput = '导出回放失败：$error');
    }
  }

  Future<void> _previewReplay() async {
    setState(() {
      _replayRunning = true;
      _replayOutput = '';
    });
    try {
      final replay = MudReplaySnapshot.decode(_replayInput.text);
      final robot = widget.runtime.robots
          .where((item) => item.id == _replayRobotId)
          .firstOrNull;
      final output = await replay.preview(widget.runtime.rules, robot: robot);
      if (mounted) setState(() => _replayOutput = output.join('\n'));
    } catch (error) {
      if (mounted) setState(() => _replayOutput = '回放预演失败：$error');
    } finally {
      if (mounted) setState(() => _replayRunning = false);
    }
  }

  Widget _buildVariablesSection(BuildContext context) {
    final palette = widget.palette;
    final variables = widget.runtime.variables;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '当前会话变量 ${variables.length} 个，可由 Lua、JavaScript、触发器和机器人共享',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _editVariable(context),
                icon: const Icon(Icons.add, size: 15),
                label: const Text('新增变量'),
              ),
            ],
          ),
        ),
        Expanded(
          child: variables.isEmpty
              ? const _EmptyPanel(text: '暂无运行变量')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
                  itemCount: variables.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final item = variables[index];
                    return ListTile(
                      dense: true,
                      tileColor: palette.panel,
                      title: Text(
                        item.key,
                        style: TextStyle(
                          color: palette.ink,
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                        ),
                      ),
                      subtitle: Text(
                        '${item.value} · ${item.type} · ${item.scope}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.muted, fontSize: 11.5),
                      ),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            tooltip: '编辑变量',
                            onPressed: () => _editVariable(context, item),
                            icon: const Icon(Icons.edit_outlined, size: 17),
                          ),
                          IconButton(
                            tooltip: '删除变量',
                            onPressed: () =>
                                widget.actions.onDeleteVariable?.call(item.key),
                            icon: Icon(
                              Icons.delete_outline,
                              size: 17,
                              color: palette.danger,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _editVariable(
    BuildContext context, [
    MudRuntimeVariable? existing,
  ]) async {
    final key = TextEditingController(text: existing?.key ?? '');
    final value = TextEditingController(text: existing?.value ?? '');
    try {
      final result = await showDialog<MudRuntimeVariable>(
        context: context,
        builder: (ctx) => MudDialogShell(
          palette: widget.palette,
          title: existing == null ? '新增运行变量' : '编辑运行变量',
          icon: Icons.data_object_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: key,
                enabled: existing == null,
                decoration: const InputDecoration(labelText: '变量名'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: value,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '变量值'),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final name = key.text.trim();
                if (name.isEmpty) return;
                Navigator.of(ctx).pop(
                  MudRuntimeVariable(
                    key: name,
                    value: value.text,
                    type: existing?.type ?? 'text',
                    scope: existing?.scope ?? 'session',
                    updatedAt: DateTime.now(),
                  ),
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (result != null) widget.actions.onSaveVariable?.call(result);
    } finally {
      key.dispose();
      value.dispose();
    }
  }

  /// 7.8 插件页（Lua / JavaScript 列表、状态、权限与独立日志入口）
  Widget _buildPluginsSection(BuildContext context) {
    final palette = widget.palette;
    final plugins = widget.runtime.plugins;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '已安装插件 ${plugins.length} 个 · 支持 Lua 与 JavaScript 生命周期钩子',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.toolbar,
                ),
                onPressed: () => _importPluginDialog(context),
                icon: const Icon(Icons.add, size: 15),
                label: const Text('导入插件'),
              ),
            ],
          ),
        ),
        Expanded(
          child: plugins.isEmpty
              ? const _EmptyPanel(text: '暂无插件，点击「导入插件」添加 Lua 或 JavaScript 脚本')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
                  itemCount: plugins.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final rec = plugins[index];
                    final statusColor = switch (rec.status) {
                      MudPluginStatus.enabled => palette.secondary,
                      MudPluginStatus.error => palette.danger,
                      MudPluginStatus.pendingPermission => palette.warning,
                      _ => palette.muted,
                    };
                    return Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: palette.panel,
                        border: Border.all(
                          color: rec.status == MudPluginStatus.error
                              ? palette.danger
                              : palette.line,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  rec.definition.name,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              _tagChip(
                                rec.definition.language.name.toUpperCase(),
                                palette.gold,
                                palette.sunken,
                              ),
                              const SizedBox(width: 6),
                              _tagChip(
                                pluginStatusLabel(rec.status),
                                statusColor,
                                statusColor.withValues(alpha: 0.14),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '入口函数：${rec.definition.entry} · cfg ${rec.definition.cfg.length} 项 · 权限：${rec.permissions.join(' / ')}',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 11.5,
                            ),
                          ),
                          if (rec.definition.cfg.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              rec.definition.cfg.entries
                                  .map((entry) => '${entry.key}=${entry.value}')
                                  .join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.muted,
                                fontFamily: 'monospace',
                                fontSize: 11,
                              ),
                            ),
                          ],
                          if (rec.lastError != null &&
                              rec.lastError!.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Text(
                              '最近错误：${rec.lastError}',
                              style: TextStyle(
                                color: palette.danger,
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              OutlinedButton(
                                onPressed: () =>
                                    widget.actions.onTogglePlugin?.call(
                                      rec.definition.id,
                                      rec.status != MudPluginStatus.enabled,
                                    ),
                                child: Text(
                                  rec.status == MudPluginStatus.enabled
                                      ? '停用'
                                      : '启用',
                                ),
                              ),
                              OutlinedButton(
                                onPressed: () =>
                                    _editPluginConfigDialog(context, rec),
                                child: const Text('编辑 cfg'),
                              ),
                              OutlinedButton(
                                onPressed: () => setState(() {
                                  _logFilter = MudLogCategory.plugin;
                                  _section = MudFunctionSection.logs;
                                }),
                                child: const Text('打开日志'),
                              ),
                              OutlinedButton(
                                onPressed: () => showMudPermissionDialog(
                                  context,
                                  palette: palette,
                                  pluginName: rec.definition.name,
                                  permissions: rec.permissions,
                                ),
                                child: const Text('查看权限'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.danger,
                                  side: BorderSide(color: palette.danger),
                                ),
                                onPressed: () async {
                                  final ok = await showMudConfirmDialog(
                                    context,
                                    palette: palette,
                                    title: '删除插件',
                                    message:
                                        '确定要卸载并删除插件「${rec.definition.name}」吗？',
                                    confirmLabel: '删除插件',
                                    danger: true,
                                  );
                                  if (ok) {
                                    widget.actions.onDeletePlugin?.call(
                                      rec.definition.id,
                                    );
                                  }
                                },
                                child: const Text('删除插件'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _importPluginDialog(BuildContext context) async {
    const luaTemplate =
        'function on_load()\n  mud_log("插件已加载")\nend\n\n'
        'function on_frame(text)\n  -- 处理服务端正文\nend\n';
    const javascriptTemplate =
        'function on_load() {\n  mud.log("插件已加载");\n}\n\n'
        'function on_frame(text) {\n  // 处理服务端正文\n}\n';
    final nameCtrl = TextEditingController();
    final sourceCtrl = TextEditingController(text: luaTemplate);
    var sourceTemplate = luaTemplate;
    var lang = MudScriptLanguage.lua;
    try {
      final res = await showDialog<(String, MudScriptLanguage, String)>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => MudDialogShell(
            palette: widget.palette,
            title: '导入脚本插件',
            icon: Icons.extension_outlined,
            maxWidth: 560,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _labeledField(
                        '插件名称',
                        nameCtrl,
                        widget.palette,
                        hint: '例如：自动回血脚本',
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final file = await openFile(
                          acceptedTypeGroups: [
                            const XTypeGroup(
                              label: 'Lua / JavaScript 插件',
                              extensions: ['lua', 'js', 'mjs'],
                            ),
                          ],
                        );
                        if (file == null) return;
                        final name = file.name.trim();
                        final extension = name.contains('.')
                            ? name.split('.').last.toLowerCase()
                            : '';
                        final nextLanguage = extension == 'lua'
                            ? MudScriptLanguage.lua
                            : MudScriptLanguage.javascript;
                        try {
                          final source = await file.readAsString();
                          setModalState(() {
                            if (nameCtrl.text.trim().isEmpty) {
                              nameCtrl.text = name.replaceFirst(
                                RegExp(r'\.[^.]+$'),
                                '',
                              );
                            }
                            lang = nextLanguage;
                            sourceTemplate = source;
                            sourceCtrl.text = source;
                          });
                        } catch (error) {
                          if (!ctx.mounted) return;
                          await showMudErrorDialog(
                            ctx,
                            palette: widget.palette,
                            title: '读取插件文件失败',
                            message: '$error',
                          );
                        }
                      },
                      icon: const Icon(Icons.folder_open_outlined, size: 15),
                      label: const Text('选择文件'),
                    ),
                    const SizedBox(width: 10),
                    _enumPicker<MudScriptLanguage>(
                      label: '脚本语言',
                      value: lang,
                      values: MudScriptLanguage.values,
                      palette: widget.palette,
                      onChanged: (v) => setModalState(() {
                        if (sourceCtrl.text == sourceTemplate) {
                          sourceTemplate = v == MudScriptLanguage.lua
                              ? luaTemplate
                              : javascriptTemplate;
                          sourceCtrl.text = sourceTemplate;
                        } else {
                          sourceTemplate = v == MudScriptLanguage.lua
                              ? luaTemplate
                              : javascriptTemplate;
                        }
                        lang = v;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _labeledField(
                  '源码内容（${lang == MudScriptLanguage.lua ? 'Lua' : 'JavaScript'}）',
                  sourceCtrl,
                  widget.palette,
                  mono: true,
                  maxLines: 9,
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: widget.palette.accent,
                  foregroundColor: widget.palette.toolbar,
                ),
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty || sourceCtrl.text.trim().isEmpty) return;
                  Navigator.of(ctx).pop((name, lang, sourceCtrl.text));
                },
                child: const Text('导入插件'),
              ),
            ],
          ),
        ),
      );
      if (res == null || !context.mounted) return;
      final def = MudPluginDefinition(
        id: 'plugin_${DateTime.now().millisecondsSinceEpoch}',
        name: res.$1,
        language: res.$2,
        source: res.$3,
      );
      final err = await widget.actions.onImportPlugin?.call(def, res.$3);
      if (err != null && context.mounted) {
        await showMudErrorDialog(
          context,
          palette: widget.palette,
          title: '插件加载失败',
          message: err,
        );
      }
    } finally {
      nameCtrl.dispose();
      sourceCtrl.dispose();
    }
  }

  Future<void> _editPluginConfigDialog(
    BuildContext context,
    MudPluginRecord record,
  ) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(record.definition.cfg),
    );
    try {
      final result = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (ctx) => MudDialogShell(
          palette: widget.palette,
          title: '编辑插件 cfg · ${record.definition.name}',
          icon: Icons.tune_outlined,
          maxWidth: 620,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '变量会写入当前区服配置，并在保存后重新加载插件。字符串、数字、布尔值和数组均可使用。',
                style: TextStyle(color: widget.palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              _labeledField(
                'cfg JSON',
                controller,
                widget.palette,
                mono: true,
                maxLines: 16,
                hint: '{\n  "key": "value"\n}',
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: widget.palette.accent,
                foregroundColor: widget.palette.toolbar,
              ),
              onPressed: () {
                try {
                  final decoded = jsonDecode(controller.text);
                  if (decoded is! Map) return;
                  Navigator.of(ctx).pop(Map<String, Object?>.from(decoded));
                } on FormatException {
                  return;
                }
              },
              child: const Text('保存并重载'),
            ),
          ],
        ),
      );
      if (result == null || !context.mounted) return;
      final error = await widget.actions.onSavePluginConfig?.call(
        record.definition.id,
        result,
      );
      if (error != null && context.mounted) {
        await showMudErrorDialog(
          context,
          palette: widget.palette,
          title: 'cfg 保存失败',
          message: error,
        );
      }
    } finally {
      controller.dispose();
    }
  }

  /// 7.6 触发器 / 别名 / 定时器页（含正则实时匹配测试）
  Widget _buildAutomationSection(BuildContext context, MudAutomationKind kind) {
    final palette = widget.palette;
    final kindTitle = switch (kind) {
      MudAutomationKind.trigger => '触发器',
      MudAutomationKind.alias => '别名',
      MudAutomationKind.timer => '定时器',
    };
    final items = widget.runtime.rules.where((r) => r.kind == kind).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$kindTitle共 ${items.length} 条（启用 ${items.where((r) => r.enabled).length} 条）',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.toolbar,
                ),
                onPressed: () => _editRuleDialog(context, kind),
                icon: const Icon(Icons.add, size: 15),
                label: Text('新建$kindTitle'),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? _EmptyPanel(text: '暂无$kindTitle')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final rule = items[index];
                    final hits = widget.runtime.triggerHitCounts[rule.id] ?? 0;
                    final cmds = [
                      if (rule.command != null) rule.command!,
                      ...rule.commands,
                    ].join(' ; ');
                    return Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: palette.panel,
                        border: Border.all(
                          color: rule.enabled
                              ? palette.lineStrong
                              : palette.line,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  rule.name,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (kind == MudAutomationKind.trigger)
                                _tagChip(
                                  '命中 $hits 次',
                                  palette.gold,
                                  palette.sunken,
                                ),
                              const SizedBox(width: 6),
                              _tagChip(
                                rule.enabled ? '已启用' : '已停用',
                                rule.enabled
                                    ? palette.secondary
                                    : palette.muted,
                                rule.enabled
                                    ? palette.secondarySoft
                                    : palette.sunken,
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          if (rule.pattern != null && rule.pattern!.isNotEmpty)
                            Text(
                              '匹配：${rule.pattern}',
                              style: TextStyle(
                                color: palette.muted,
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                              ),
                            ),
                          Text(
                            '动作：$cmds'
                            '${rule.cooldownMs > 0 ? ' · 冷却 ${rule.cooldownMs}ms' : ''}'
                            '${rule.intervalMs > 0 ? ' · 周期 ${rule.intervalMs}ms' : ''}',
                            style: TextStyle(
                              color: palette.ink.withValues(alpha: 0.85),
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              OutlinedButton(
                                onPressed: () => widget.actions.onToggleRule
                                    ?.call(rule.id, !rule.enabled),
                                child: Text(rule.enabled ? '停用' : '启用'),
                              ),
                              OutlinedButton(
                                onPressed: () =>
                                    _editRuleDialog(context, kind, rule),
                                child: const Text('编辑'),
                              ),
                              OutlinedButton(
                                onPressed: () =>
                                    _testMatchDialog(context, rule),
                                child: const Text('测试匹配'),
                              ),
                              OutlinedButton(
                                onPressed: () {
                                  final copy = MudAutomationRule(
                                    id: 'rule_${DateTime.now().microsecondsSinceEpoch}',
                                    name: '${rule.name} 副本',
                                    kind: rule.kind,
                                    pattern: rule.pattern,
                                    command: rule.command,
                                    commands: rule.commands,
                                    enabled: false,
                                    cooldownMs: rule.cooldownMs,
                                    intervalMs: rule.intervalMs,
                                  );
                                  widget.actions.onSaveRule?.call(copy);
                                },
                                child: const Text('复制'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.danger,
                                  side: BorderSide(color: palette.danger),
                                ),
                                onPressed: () async {
                                  final ok = await showMudConfirmDialog(
                                    context,
                                    palette: palette,
                                    title: '删除$kindTitle',
                                    message: '确定要删除「${rule.name}」吗？',
                                    confirmLabel: '删除',
                                    danger: true,
                                  );
                                  if (ok) {
                                    widget.actions.onDeleteRule?.call(rule.id);
                                  }
                                },
                                child: const Text('删除'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _editRuleDialog(
    BuildContext context,
    MudAutomationKind kind, [
    MudAutomationRule? existing,
  ]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final patCtrl = TextEditingController(text: existing?.pattern ?? '');
    final cmdCtrl = TextEditingController(
      text: [
        if (existing?.command != null) existing!.command!,
        ...?existing?.commands,
      ].join('\n'),
    );
    final cdCtrl = TextEditingController(text: '${existing?.cooldownMs ?? 0}');
    final intCtrl = TextEditingController(
      text:
          '${existing?.intervalMs ?? (kind == MudAutomationKind.timer ? 5000 : 0)}',
    );
    var enabled = existing?.enabled ?? true;
    try {
      final saved = await showDialog<MudAutomationRule>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => MudDialogShell(
            palette: widget.palette,
            title: existing == null ? '新建规则' : '编辑规则',
            icon: Icons.bolt_outlined,
            maxWidth: 500,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _labeledField('规则名称', nameCtrl, widget.palette),
                if (kind != MudAutomationKind.timer) ...[
                  const SizedBox(height: 8),
                  _labeledField(
                    '匹配文本 / 正则表达式',
                    patCtrl,
                    widget.palette,
                    mono: true,
                    hint: '例如：气血不足|你感到头晕目眩',
                  ),
                ],
                const SizedBox(height: 8),
                _labeledField(
                  '执行命令（每行一条）',
                  cmdCtrl,
                  widget.palette,
                  mono: true,
                  maxLines: 3,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _labeledField(
                        '冷却时间 (ms)',
                        cdCtrl,
                        widget.palette,
                        mono: true,
                      ),
                    ),
                    if (kind == MudAutomationKind.timer) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: _labeledField(
                          '定时间隔 (ms)',
                          intCtrl,
                          widget.palette,
                          mono: true,
                        ),
                      ),
                    ],
                  ],
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '保存后立即启用',
                    style: TextStyle(color: widget.palette.ink, fontSize: 12.5),
                  ),
                  value: enabled,
                  onChanged: (v) => setModalState(() => enabled = v),
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: widget.palette.accent,
                  foregroundColor: widget.palette.toolbar,
                ),
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final lines = cmdCtrl.text
                      .split('\n')
                      .map((l) => l.trim())
                      .where((l) => l.isNotEmpty)
                      .toList();
                  if (name.isEmpty || lines.isEmpty) return;
                  Navigator.of(ctx).pop(
                    MudAutomationRule(
                      id:
                          existing?.id ??
                          'rule_${DateTime.now().microsecondsSinceEpoch}',
                      name: name,
                      kind: kind,
                      pattern: patCtrl.text.trim().isEmpty
                          ? null
                          : patCtrl.text.trim(),
                      command: lines.first,
                      commands: lines.skip(1).toList(),
                      enabled: enabled,
                      cooldownMs: int.tryParse(cdCtrl.text.trim()) ?? 0,
                      intervalMs: int.tryParse(intCtrl.text.trim()) ?? 0,
                    ),
                  );
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
      if (saved != null) widget.actions.onSaveRule?.call(saved);
    } finally {
      nameCtrl.dispose();
      patCtrl.dispose();
      cmdCtrl.dispose();
      cdCtrl.dispose();
      intCtrl.dispose();
    }
  }

  Future<void> _testMatchDialog(
    BuildContext context,
    MudAutomationRule rule,
  ) async {
    final sampleCtrl = TextEditingController();
    String result = '输入测试文本后自动计算匹配结果。';
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            void evaluate(String input) {
              final pat = rule.pattern ?? '';
              if (pat.isEmpty) {
                result = '该规则未配置正则模式。';
              } else {
                try {
                  final m = RegExp(pat, multiLine: true).firstMatch(input);
                  if (m == null) {
                    result = '未命中。';
                  } else {
                    result = '命中：「${m.group(0)}」';
                  }
                } on FormatException catch (e) {
                  result = '正则语法错误：${e.message}';
                }
              }
              setModalState(() {});
            }

            return MudDialogShell(
              palette: widget.palette,
              title: '测试匹配 · ${rule.name}',
              subtitle: '模式：${rule.pattern ?? '无'}',
              icon: Icons.science_outlined,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: sampleCtrl,
                    minLines: 3,
                    maxLines: 5,
                    onChanged: evaluate,
                    style: TextStyle(
                      color: widget.palette.ink,
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                    decoration: InputDecoration(
                      hintText: '粘贴服务端回执示例文本...',
                      filled: true,
                      fillColor: widget.palette.terminal,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: widget.palette.sunken,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      result,
                      style: TextStyle(
                        color: widget.palette.ink,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: widget.palette.accent,
                    foregroundColor: widget.palette.toolbar,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('确定'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      sampleCtrl.dispose();
    }
  }

  /// 7.7 机器人页
  Widget _buildRobotsSection(BuildContext context) {
    final palette = widget.palette;
    final robots = widget.runtime.robots;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '机器人方案 ${robots.length} 个 · 列表仅保留轻量状态，详情与日志独立展示',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.toolbar,
                ),
                onPressed: () => _editRobotDialog(context),
                icon: const Icon(Icons.add, size: 15),
                label: const Text('新建机器人'),
              ),
            ],
          ),
        ),
        Expanded(
          child: robots.isEmpty
              ? const _EmptyPanel(text: '暂无机器人')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
                  itemCount: robots.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final r = robots[index];
                    final statusColor = switch (r.status) {
                      MudRobotStatus.running => palette.secondary,
                      MudRobotStatus.paused => palette.warning,
                      MudRobotStatus.error => palette.danger,
                      MudRobotStatus.idle => palette.muted,
                    };
                    return Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: palette.panel,
                        border: Border.all(
                          color: r.status == MudRobotStatus.running
                              ? palette.secondary
                              : palette.line,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  r.name,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              _tagChip(
                                robotStatusLabel(r.status),
                                statusColor,
                                statusColor.withValues(alpha: 0.14),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '当前阶段：${r.currentStageName} · 已完成 ${r.runCount} 轮'
                            '${r.lastCommand.isEmpty ? '' : ' · 最近命令：${r.lastCommand}'}',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 11.5,
                            ),
                          ),
                          if (r.lastError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '错误：${r.lastError}',
                                style: TextStyle(
                                  color: palette.danger,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (r.status != MudRobotStatus.running)
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: palette.secondary,
                                    foregroundColor: palette.toolbar,
                                    minimumSize: const Size(64, 30),
                                  ),
                                  onPressed: () =>
                                      widget.actions.onStartRobot?.call(r.id),
                                  child: const Text('启动'),
                                )
                              else
                                OutlinedButton(
                                  onPressed: () =>
                                      widget.actions.onPauseRobot?.call(r.id),
                                  child: const Text('暂停'),
                                ),
                              OutlinedButton(
                                onPressed: r.status == MudRobotStatus.idle
                                    ? null
                                    : () => widget.actions.onStopRobot?.call(
                                        r.id,
                                      ),
                                child: const Text('停止'),
                              ),
                              OutlinedButton(
                                onPressed: () => _showRobotDetail(context, r),
                                child: const Text('查看详情'),
                              ),
                              OutlinedButton(
                                onPressed: () {
                                  widget.actions.onSaveRobot?.call(
                                    r.copyWith(
                                      id: 'robot_${DateTime.now().microsecondsSinceEpoch}',
                                      name: '${r.name} 副本',
                                      status: MudRobotStatus.idle,
                                      runCount: 0,
                                    ),
                                  );
                                },
                                child: const Text('复制计划'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showRobotDetail(BuildContext context, MudRobotPlan plan) async {
    final robotLogs = widget.runtime.logs
        .where((l) => l.category == MudLogCategory.robot)
        .toList();
    await showDialog<void>(
      context: context,
      builder: (ctx) => MudDialogShell(
        palette: widget.palette,
        title: '机器人详情 · ${plan.name}',
        subtitle: plan.description.isEmpty ? '按顺序执行阶段步骤' : plan.description,
        icon: Icons.smart_toy_outlined,
        maxWidth: 540,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '执行步骤 (${plan.stages.length})',
              style: TextStyle(
                color: widget.palette.accent,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < plan.stages.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color:
                      i == plan.currentStageIndex &&
                          plan.status == MudRobotStatus.running
                      ? widget.palette.accentSoft
                      : widget.palette.terminal,
                  border: Border.all(color: widget.palette.line),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  '${i + 1}. ${plan.stages[i].name}  →  ${plan.stages[i].command}'
                  '${plan.stages[i].waitPattern.isEmpty ? '（延时 ${plan.stages[i].delayMs}ms）' : '（等待回执：${plan.stages[i].waitPattern}）'}',
                  style: TextStyle(
                    color: widget.palette.ink,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Text(
              '最近机器人日志 (${robotLogs.length})',
              style: TextStyle(
                color: widget.palette.accent,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            if (robotLogs.isEmpty)
              Text(
                '暂无运行日志',
                style: TextStyle(color: widget.palette.muted, fontSize: 12),
              )
            else
              for (final log in robotLogs.reversed.take(8))
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '[${_formatChatTime(log.timestamp)}] ${log.source}: ${log.message}',
                    style: TextStyle(
                      color: log.isError
                          ? widget.palette.danger
                          : widget.palette.ink,
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                    ),
                  ),
                ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _editRobotDialog(context, plan);
            },
            child: const Text('编辑计划'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: widget.palette.accent,
              foregroundColor: widget.palette.toolbar,
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('返回'),
          ),
        ],
      ),
    );
  }

  Future<void> _editRobotDialog(
    BuildContext context, [
    MudRobotPlan? existing,
  ]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final stepsCtrl = TextEditingController(
      text: existing == null
          ? 'look\nscore'
          : existing.stages.map((s) => s.command).join('\n'),
    );
    final runsCtrl = TextEditingController(text: '${existing?.maxRuns ?? 1}');
    try {
      final saved = await showDialog<MudRobotPlan>(
        context: context,
        builder: (ctx) => MudDialogShell(
          palette: widget.palette,
          title: existing == null ? '新建机器人方案' : '编辑机器人方案',
          icon: Icons.smart_toy_outlined,
          maxWidth: 480,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _labeledField('方案名称', nameCtrl, widget.palette),
              const SizedBox(height: 8),
              _labeledField('说明', descCtrl, widget.palette),
              const SizedBox(height: 8),
              _labeledField(
                '命令序列（每行一步）',
                stepsCtrl,
                widget.palette,
                mono: true,
                maxLines: 5,
              ),
              const SizedBox(height: 8),
              _labeledField(
                '运行次数（0 表示持续循环）',
                runsCtrl,
                widget.palette,
                mono: true,
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: widget.palette.accent,
                foregroundColor: widget.palette.toolbar,
              ),
              onPressed: () {
                final name = nameCtrl.text.trim();
                final lines = stepsCtrl.text
                    .split('\n')
                    .map((l) => l.trim())
                    .where((l) => l.isNotEmpty)
                    .toList();
                if (name.isEmpty || lines.isEmpty) return;
                Navigator.of(ctx).pop(
                  MudRobotPlan(
                    id:
                        existing?.id ??
                        'robot_${DateTime.now().millisecondsSinceEpoch}',
                    name: name,
                    description: descCtrl.text.trim(),
                    maxRuns: int.tryParse(runsCtrl.text.trim()) ?? 1,
                    stages: [
                      for (var i = 0; i < lines.length; i++)
                        MudRobotStage(
                          name: '步骤 ${i + 1}',
                          command: lines[i],
                          delayMs: 800,
                        ),
                    ],
                  ),
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (saved != null) widget.actions.onSaveRobot?.call(saved);
    } finally {
      nameCtrl.dispose();
      descCtrl.dispose();
      stepsCtrl.dispose();
      runsCtrl.dispose();
    }
  }

  /// 独立运行日志页（与终端、聊天完全隔离）
  Widget _buildLogsSection(BuildContext context) {
    final palette = widget.palette;
    final logs = widget.runtime.logs
        .where((l) => _logFilter == null || l.category == _logFilter)
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('全部', style: TextStyle(fontSize: 11.5)),
                selected: _logFilter == null,
                onSelected: (_) => setState(() => _logFilter = null),
              ),
              for (final cat in MudLogCategory.values)
                ChoiceChip(
                  label: Text(
                    logCategoryLabel(cat),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  selected: _logFilter == cat,
                  onSelected: (_) => setState(() => _logFilter = cat),
                ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: widget.actions.onClearLogs,
                child: const Text('清空日志'),
              ),
            ],
          ),
        ),
        Expanded(
          child: logs.isEmpty
              ? const _EmptyPanel(text: '当前分类暂无运行日志')
              : ListView.separated(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: logs.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: palette.line),
                  itemBuilder: (context, index) {
                    final entry = logs[logs.length - index - 1];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _tagChip(
                            logCategoryLabel(entry.category),
                            entry.isError ? palette.danger : palette.secondary,
                            entry.isError
                                ? palette.accentSoft
                                : palette.secondarySoft,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${entry.source} · ${entry.message}',
                              style: TextStyle(
                                color: entry.isError
                                    ? palette.danger
                                    : palette.ink,
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Text(
                            _formatChatTime(entry.timestamp),
                            style: TextStyle(
                              color: palette.muted,
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildDiagnosticsSection(BuildContext context) {
    final palette = widget.palette;
    final diagnostics = widget.diagnostics;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '记录最近 ${diagnostics.length} 个协议帧，辅助校准区服 JSON 与正则规则',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ),
              OutlinedButton(
                onPressed: diagnostics.isEmpty
                    ? null
                    : () {
                        Clipboard.setData(
                          ClipboardData(
                            text: const JsonEncoder.withIndent('  ').convert([
                              for (final item in diagnostics) item.toJson(),
                            ]),
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制协议诊断记录')),
                        );
                      },
                child: const Text('复制记录'),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                onPressed: diagnostics.isEmpty
                    ? null
                    : widget.actions.onClearDiagnostics,
                child: const Text('清空'),
              ),
            ],
          ),
        ),
        Expanded(
          child: diagnostics.isEmpty
              ? const _EmptyPanel(text: '暂无协议帧，连接区服后这里会显示解码与规则命中过程')
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                  itemCount: diagnostics.length,
                  itemBuilder: (context, index) {
                    final item = diagnostics[diagnostics.length - index - 1];
                    final title = item.source.trim().isEmpty
                        ? item.frameKind.toUpperCase()
                        : item.source;
                    final status = item.hasFailures
                        ? '规则未命中 ${item.failedRules.length} 条'
                        : item.hasEvents
                        ? '已生成 ${item.eventKinds.join('、')} 事件'
                        : '未生成统一事件';
                    return Card(
                      margin: const EdgeInsets.only(bottom: 7),
                      color: palette.panel,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                        side: BorderSide(color: palette.line),
                      ),
                      child: ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          10,
                          0,
                          10,
                          10,
                        ),
                        iconColor: palette.accent,
                        collapsedIconColor: palette.muted,
                        title: Row(
                          children: [
                            _tagChip(
                              item.frameKind.toUpperCase(),
                              palette.secondary,
                              palette.secondarySoft,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.ink,
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          '${item.inputBytes} 字节 · ${_formatChatTime(item.receivedAt)} · $status',
                          style: TextStyle(
                            color: item.hasFailures
                                ? palette.danger
                                : palette.muted,
                            fontSize: 11,
                          ),
                        ),
                        children: [
                          _diagnosticBlock('原始字节', item.inputHex, palette),
                          _diagnosticBlock('解码文本预览', item.decodedText, palette),
                          _diagnosticBlock(
                            'ANSI 清理文本预览',
                            item.cleanText,
                            palette,
                          ),
                          _diagnosticBlock(
                            '命中规则',
                            item.matchedRules.isEmpty
                                ? '无'
                                : item.matchedRules.join('\n'),
                            palette,
                          ),
                          if (item.failedRules.isNotEmpty)
                            _diagnosticBlock(
                              '失败规则',
                              item.failedRules.join('\n'),
                              palette,
                              danger: true,
                            ),
                          if (item.fields.isNotEmpty)
                            _diagnosticBlock(
                              '写入字段',
                              item.fields.entries
                                  .map(
                                    (entry) => '${entry.key} = ${entry.value}',
                                  )
                                  .join('\n'),
                              palette,
                            ),
                          _diagnosticBlock(
                            '快照版本',
                            '${item.snapshotRevision}',
                            palette,
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _diagnosticBlock(
    String label,
    String value,
    MudChromePalette palette, {
    bool danger = false,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 5),
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: palette.terminal,
        border: Border.all(
          color: danger ? palette.danger.withValues(alpha: 0.55) : palette.line,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: danger ? palette.danger : palette.muted,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          SelectableText(
            value.isEmpty ? '（空）' : value,
            style: TextStyle(
              color: danger ? palette.danger : palette.ink,
              fontFamily: 'monospace',
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  /// 年度报告 / 战报页（满足 A.5 空状态与指标展示要求）
  Widget _buildReportSection(BuildContext context) {
    final palette = widget.palette;
    final session = widget.runtime.metrics;
    final stored = _reportRange == '本次会话'
        ? null
        : widget.runtime.chronicle.forLabel(_reportRange);
    final commandCount = stored?.commands ?? session.commandCount;
    final triggerHits = stored?.triggerHits ?? session.triggerHits;
    final robotRuns = stored?.robotRuns ?? session.robotRuns;
    final combatEvents = stored?.combatEvents ?? session.combatEvents;
    final errorCount = stored?.errorCount ?? session.errorCount;
    final kills = stored?.kills ?? 0;
    final deaths = stored?.deaths ?? 0;
    final chatSent = stored?.chatSent ?? 0;
    final roomCount = stored?.rooms.length ?? 0;
    final connectedSeconds =
        stored?.connectedSeconds ?? session.connectedSeconds;
    final topCommands = stored?.topCommands ?? session.topCommands;
    final topEntries = topCommands.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final durationLabel = connectedSeconds < 60
        ? '$connectedSeconds 秒'
        : '${(connectedSeconds / 60).toStringAsFixed(1)} 分钟';
    final empty =
        commandCount == 0 &&
        triggerHits == 0 &&
        robotRuns == 0 &&
        combatEvents == 0 &&
        errorCount == 0 &&
        connectedSeconds == 0 &&
        kills == 0 &&
        deaths == 0 &&
        chatSent == 0;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Wrap(
              spacing: 6,
              children: [
                for (final r in const ['本次会话', '今日', '本周', '年度'])
                  ChoiceChip(
                    label: Text(r, style: const TextStyle(fontSize: 11.5)),
                    selected: _reportRange == r,
                    onSelected: (_) => setState(() => _reportRange = r),
                  ),
              ],
            ),
            const Spacer(),
            if (!empty)
              OutlinedButton.icon(
                onPressed: () {
                  final text =
                      '【旧梦 V2 战报 · $_reportRange】\n'
                      '发令数：$commandCount · 触发命中：$triggerHits · '
                      '机器人轮次：$robotRuns · 战斗记录：$combatEvents · '
                      '击杀：$kills · 死亡：$deaths · 传音：$chatSent · '
                      '房间：$roomCount · 在线时长：$durationLabel · 异常：$errorCount';
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('已复制战报摘要')));
                },
                icon: const Icon(Icons.copy_outlined, size: 15),
                label: const Text('复制战报'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (empty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: palette.panel,
              border: Border.all(color: palette.line),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              children: [
                Icon(Icons.bar_chart_outlined, size: 32, color: palette.muted),
                const SizedBox(height: 8),
                Text(
                  '暂无报告数据',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '连接区服、发送命令或运行自动化后将自动累计行迹战报。',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ],
            ),
          )
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _kpiCard('累计命令', '$commandCount', palette),
              _kpiCard('触发命中', '$triggerHits', palette),
              _kpiCard('机器人轮次', '$robotRuns', palette),
              _kpiCard('战斗事件', '$combatEvents', palette),
              _kpiCard('击杀 / 死亡', '$kills / $deaths', palette),
              _kpiCard('传音 / 房间', '$chatSent / $roomCount', palette),
              _kpiCard('在线时长', durationLabel, palette),
              _kpiCard('异常记录', '$errorCount', palette, danger: errorCount > 0),
            ],
          ),
          if (topEntries.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              '高频指令排行',
              style: TextStyle(
                color: palette.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.panel,
                border: Border.all(color: palette.line),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Column(
                children: [
                  for (final entry in topEntries.take(8))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 88,
                            child: Text(
                              entry.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.ink,
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Expanded(
                            child: LinearProgressIndicator(
                              minHeight: 7,
                              value:
                                  entry.value /
                                  topEntries.first.value.clamp(1, 999999),
                              backgroundColor: palette.sunken,
                              valueColor: AlwaysStoppedAnimation(
                                palette.accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${entry.value}',
                            style: TextStyle(
                              color: palette.muted,
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _kpiCard(
    String label,
    String value,
    MudChromePalette palette, {
    bool danger = false,
  }) {
    return Container(
      width: 150,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: danger ? palette.danger : palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: palette.muted, fontSize: 11)),
          const SizedBox(height: 5),
          Text(
            value,
            style: TextStyle(
              color: danger ? palette.danger : palette.accent,
              fontFamily: 'monospace',
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
