/*
 * [INPUT]: MudSnapshot、区服列表、会话摘要、GPS 路网与远程服务状态。
 * [OUTPUT]: 区服选择、会话管理、独立背包/属性/聊天页、交互式 GPS 地图、远程访问页与 7:3 副号分屏微窗。
 * [POS]: V2 二级页面与功能中心共用子页面实现，桌面弹窗/侧栏与手机全屏自适应。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _ModalPageScaffold extends StatelessWidget {
  const _ModalPageScaffold({
    required this.palette,
    required this.title,
    required this.body,
    this.subtitle,
    this.icon,
  });

  final MudChromePalette palette;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: palette.shell,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: palette.toolbar,
                border: Border(bottom: BorderSide(color: palette.line)),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回工作台',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.arrow_back, size: 19, color: palette.ink),
                  ),
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: palette.accent),
                    const SizedBox(width: 7),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.accent,
                            fontFamilyFallback: MudChromePalette.serifFallback,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 10.5,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// 7.1 区服选择页
class _MudProfilesView extends StatefulWidget {
  const _MudProfilesView({
    required this.profiles,
    required this.activeProfileId,
    required this.palette,
    required this.actions,
    this.onClose,
  });

  final List<MudServerProfile> profiles;
  final String? activeProfileId;
  final MudChromePalette palette;
  final MudWorkspaceActions actions;
  final VoidCallback? onClose;

  @override
  State<_MudProfilesView> createState() => _MudProfilesViewState();
}

class _MudProfilesViewState extends State<_MudProfilesView> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _importJsonText(String json) async {
    if (json.trim().isEmpty || !mounted) return;
    final err = await widget.actions.onImportProfileJson?.call(json);
    if (!mounted) return;
    if (err != null) {
      await showMudErrorDialog(
        context,
        palette: widget.palette,
        title: '区服配置无效',
        message: err,
      );
    }
  }

  Future<void> _importJson() async {
    final json = await showMudInputDialog(
      context,
      palette: widget.palette,
      title: '导入区服配置 JSON',
      fieldLabel: '粘贴完整区服 JSON 配置',
      hintText: '{"id":"my-mud","name":"示例区服","host":"127.0.0.1","port":4000}',
      confirmLabel: '导入配置',
      maxLines: 10,
    );
    if (json != null) await _importJsonText(json);
  }

  Future<void> _importJsonFile() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: '区服 JSON 配置', extensions: ['json']),
      ],
    );
    if (file == null) return;
    try {
      await _importJsonText(await file.readAsString());
    } catch (error) {
      if (!mounted) return;
      await showMudErrorDialog(
        context,
        palette: widget.palette,
        title: '读取区服配置失败',
        message: '$error',
      );
    }
  }

  Future<void> _editProfile([MudServerProfile? existing]) async {
    final idCtrl = TextEditingController(
      text: existing?.id ?? 'custom_${DateTime.now().millisecondsSinceEpoch}',
    );
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final hostCtrl = TextEditingController(text: existing?.endpoint.host ?? '');
    final portCtrl = TextEditingController(
      text: '${existing?.endpoint.port ?? 4000}',
    );
    var protocol = existing?.protocol ?? MudProtocol.ansi;
    var transport = existing?.transport ?? MudTransportKind.tcp;
    var encoding = existing?.encoding ?? MudEncoding.auto;
    var lineEnding = existing?.lineEnding ?? MudLineEnding.crlf;
    try {
      final saved = await showDialog<MudServerProfile>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => MudDialogShell(
            palette: widget.palette,
            title: existing == null ? '新建本地配置' : '编辑区服配置',
            icon: Icons.dns_outlined,
            maxWidth: 500,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _labeledField(
                  '区服名称',
                  nameCtrl,
                  widget.palette,
                  hint: '例如：风云2026',
                ),
                const SizedBox(height: 8),
                _labeledField('配置编号 (id)', idCtrl, widget.palette, mono: true),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _labeledField(
                        '服务器地址',
                        hostCtrl,
                        widget.palette,
                        mono: true,
                        hint: '127.0.0.1',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _labeledField(
                        '端口',
                        portCtrl,
                        widget.palette,
                        mono: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _enumPicker<MudProtocol>(
                      label: '协议',
                      value: protocol,
                      values: MudProtocol.values,
                      palette: widget.palette,
                      onChanged: (v) => setModalState(() => protocol = v),
                    ),
                    _enumPicker<MudTransportKind>(
                      label: '传输',
                      value: transport,
                      values: MudTransportKind.values,
                      palette: widget.palette,
                      onChanged: (v) => setModalState(() => transport = v),
                    ),
                    _enumPicker<MudEncoding>(
                      label: '编码',
                      value: encoding,
                      values: MudEncoding.values,
                      palette: widget.palette,
                      onChanged: (v) => setModalState(() => encoding = v),
                    ),
                    _enumPicker<MudLineEnding>(
                      label: '行尾',
                      value: lineEnding,
                      values: MudLineEnding.values,
                      palette: widget.palette,
                      onChanged: (v) => setModalState(() => lineEnding = v),
                    ),
                  ],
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
                  final id = idCtrl.text.trim();
                  if (name.isEmpty || id.isEmpty) return;
                  Navigator.of(ctx).pop(
                    MudServerProfile(
                      id: id,
                      name: name,
                      protocol: protocol,
                      encoding: encoding,
                      transport: transport,
                      lineEnding: lineEnding,
                      endpoint: MudEndpoint(
                        host: hostCtrl.text.trim(),
                        port: int.tryParse(portCtrl.text.trim()) ?? 4000,
                        tls: existing?.endpoint.tls ?? false,
                        path: existing?.endpoint.path ?? '',
                      ),
                      commands: existing?.commands ?? const [],
                      commandGroups: existing?.commandGroups ?? const [],
                      defaultCommandGroup:
                          existing?.defaultCommandGroup ?? '常用指令',
                      parsers: existing?.parsers ?? const [],
                      panels: existing?.panels ?? const [],
                      automations: existing?.automations ?? const [],
                      plugins: existing?.plugins ?? const [],
                      connectCommands: existing?.connectCommands ?? const [],
                      zjMappings: existing?.zjMappings ?? const {},
                      metadata: existing?.metadata ?? const {},
                      workbench:
                          existing?.workbench ?? const MudWorkbenchDefinition(),
                      layout: existing?.layout ?? const MudLayoutDefinition(),
                      viewMode: existing?.viewMode ?? MudViewMode.jiumeng,
                      terminalTheme:
                          existing?.terminalTheme ?? MudTerminalTheme.jiumeng,
                    ),
                  );
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
      if (saved != null) widget.actions.onSaveProfile?.call(saved);
    } finally {
      idCtrl.dispose();
      nameCtrl.dispose();
      hostCtrl.dispose();
      portCtrl.dispose();
    }
  }

  Future<void> _enterProfile(
    MudServerProfile profile, {
    bool register = false,
  }) async {
    final auth = '${profile.metadata['auth'] ?? ''}'.toLowerCase();
    final needsZjCredentials =
        auth == 'zj' || profile.protocol == MudProtocol.zj;
    final accountCtrl = TextEditingController();
    final passcodeCtrl = TextEditingController();
    final verifyCtrl = TextEditingController(
      text: '${profile.metadata['verify'] ?? ''}',
    );
    try {
      final credentials = await showDialog<MudRealmCredentials>(
        context: context,
        builder: (ctx) => MudDialogShell(
          palette: widget.palette,
          title: register
              ? '注册并进入 · ${profile.name}'
              : '登录并进入 · ${profile.name}',
          icon: register
              ? Icons.person_add_alt_1_outlined
              : Icons.login_outlined,
          maxWidth: 480,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${profile.endpoint.host}:${profile.endpoint.port} · '
                '${profile.encoding.name.toUpperCase()} · '
                '${needsZjCredentials ? 'ZJ 登录' : '按服务端提示'}',
                style: TextStyle(color: widget.palette.muted, fontSize: 11.5),
              ),
              const SizedBox(height: 10),
              _labeledField(
                '角色账号',
                accountCtrl,
                widget.palette,
                mono: true,
                hint: needsZjCredentials ? 'ZJ 账号' : '可留空，连接后按提示填写',
              ),
              const SizedBox(height: 8),
              _labeledField(
                '角色口令',
                passcodeCtrl,
                widget.palette,
                mono: true,
                obscure: true,
                hint: '只在本次连接中使用',
              ),
              if (needsZjCredentials) ...[
                const SizedBox(height: 8),
                _labeledField(
                  'ZJ 校验串（可选）',
                  verifyCtrl,
                  widget.palette,
                  mono: true,
                  hint: '填写后优先发送校验串',
                ),
              ],
              const SizedBox(height: 8),
              Text(
                register
                    ? '注册流程由区服协议决定。连接后会发送注册入口，后续提示在终端中完成。'
                    : '账号口令不会写入区服 JSON，也不会写入本地配置。',
                style: TextStyle(color: widget.palette.muted, fontSize: 11.5),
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
                if (needsZjCredentials &&
                    verifyCtrl.text.trim().isEmpty &&
                    (accountCtrl.text.trim().isEmpty ||
                        passcodeCtrl.text.isEmpty)) {
                  return;
                }
                Navigator.of(ctx).pop(
                  MudRealmCredentials(
                    account: accountCtrl.text.trim(),
                    passcode: passcodeCtrl.text,
                    verify: verifyCtrl.text.trim(),
                    register: register,
                  ),
                );
              },
              child: Text(register ? '注册并连接' : '连接区服'),
            ),
          ],
        ),
      );
      if (credentials != null) {
        await widget.actions.onEnterProfile?.call(profile, credentials);
      }
    } finally {
      accountCtrl.dispose();
      passcodeCtrl.dispose();
      verifyCtrl.dispose();
    }
  }

  void _exportProfile(MudServerProfile profile) {
    final json = const JsonEncoder.withIndent('  ')
        .convert(encodeMudServerProfile(profile));
    Clipboard.setData(ClipboardData(text: json));
    showMudResultDialog(
      context,
      palette: widget.palette,
      title: '已导出并复制配置 · ${profile.name}',
      body: json,
    );
  }

  Future<void> _editProfileJson(MudServerProfile profile) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ')
          .convert(encodeMudServerProfile(profile)),
    );
    try {
      final result = await showDialog<MudServerProfile>(
        context: context,
        builder: (ctx) => MudDialogShell(
          palette: widget.palette,
          title: '编辑完整区服 JSON · ${profile.name}',
          icon: Icons.data_object_outlined,
          maxWidth: 860,
          content: SizedBox(
            height: 520,
            child: TextField(
              controller: controller,
              expands: true,
              maxLines: null,
              minLines: null,
              style: TextStyle(
                color: widget.palette.ink,
                fontFamily: 'monospace',
                fontSize: 12,
                height: 1.45,
              ),
              decoration: InputDecoration(
                hintText: '{\n  "id": "my-mud"\n}',
                filled: true,
                fillColor: widget.palette.terminal,
                border: OutlineInputBorder(
                  borderSide: BorderSide(color: widget.palette.line),
                ),
              ),
            ),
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
                  if (decoded is! Map) {
                    throw const FormatException('区服配置根节点必须是 JSON 对象');
                  }
                  final next = MudServerProfile.fromJson(
                    Map<String, dynamic>.from(decoded),
                  );
                  if (next.id.trim().isEmpty || next.name.trim().isEmpty) {
                    throw const FormatException('区服 id 和 name 不能为空');
                  }
                  Navigator.of(ctx).pop(next);
                } on Object catch (error) {
                  showMudErrorDialog(
                    ctx,
                    palette: widget.palette,
                    title: '配置 JSON 无效',
                    message: '$error',
                  );
                }
              },
              child: const Text('校验并保存'),
            ),
          ],
        ),
      );
      if (result != null) widget.actions.onSaveProfile?.call(result);
    } finally {
      controller.dispose();
    }
  }

  Future<MudChatChannelDefinition?> _editChatChannel(
    BuildContext context,
    MudChatChannelDefinition? initial,
  ) async {
    final idCtrl = TextEditingController(text: initial?.id ?? 'channel');
    final labelCtrl = TextEditingController(text: initial?.label ?? '频道');
    final matchesCtrl = TextEditingController(
      text: initial?.matches.join(', ') ?? '',
    );
    final commandCtrl = TextEditingController(text: initial?.sendCommand ?? '');
    var includeAll = initial?.includeAll ?? false;
    var visible = initial?.visible ?? true;
    try {
      return await showDialog<MudChatChannelDefinition>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => MudDialogShell(
            palette: widget.palette,
            title: initial == null ? '新增聊天频道' : '编辑聊天频道',
            icon: Icons.forum_outlined,
            maxWidth: 520,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _labeledField('频道编号', idCtrl, widget.palette, mono: true),
                const SizedBox(height: 8),
                _labeledField('显示名称', labelCtrl, widget.palette),
                const SizedBox(height: 8),
                _labeledField(
                  '匹配词',
                  matchesCtrl,
                  widget.palette,
                  hint: '例如：公聊, 世界, chat',
                ),
                const SizedBox(height: 8),
                _labeledField(
                  '发送命令模板（可选）',
                  commandCtrl,
                  widget.palette,
                  mono: true,
                  hint: '例如：say {text} 或 tell {channel} {text}',
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '接收所有未分类消息',
                    style: TextStyle(color: widget.palette.ink, fontSize: 12.5),
                  ),
                  value: includeAll,
                  onChanged: (value) =>
                      setModalState(() => includeAll = value),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '在聊天面板显示',
                    style: TextStyle(color: widget.palette.ink, fontSize: 12.5),
                  ),
                  value: visible,
                  onChanged: (value) => setModalState(() => visible = value),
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
                  final id = idCtrl.text.trim();
                  final label = labelCtrl.text.trim();
                  if (id.isEmpty || label.isEmpty) return;
                  final matches = [
                    for (final item in matchesCtrl.text.split(','))
                      if (item.trim().isNotEmpty) item.trim(),
                  ];
                  Navigator.of(ctx).pop(
                    MudChatChannelDefinition(
                      id: id,
                      label: label,
                      matches: matches,
                      sendCommand: commandCtrl.text.trim().isEmpty
                          ? null
                          : commandCtrl.text.trim(),
                      includeAll: includeAll,
                      visible: visible,
                    ),
                  );
                },
                child: const Text('保存频道'),
              ),
            ],
          ),
        ),
      );
    } finally {
      idCtrl.dispose();
      labelCtrl.dispose();
      matchesCtrl.dispose();
      commandCtrl.dispose();
    }
  }

  Future<void> _editChatChannels(MudServerProfile profile) async {
    final channels = List<MudChatChannelDefinition>.from(
      profile.workbench.chatChannels,
    );
    final result = await showDialog<List<MudChatChannelDefinition>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => MudDialogShell(
          palette: widget.palette,
          title: '聊天频道规则 · ${profile.name}',
          subtitle: '规则由当前区服独立保存，匹配词支持多个别名。',
          icon: Icons.forum_outlined,
          maxWidth: 700,
          content: SizedBox(
            height: 420,
            child: channels.isEmpty
                ? Center(
                    child: Text(
                      '尚未配置聊天频道',
                      style: TextStyle(color: widget.palette.muted),
                    ),
                  )
                : ListView.separated(
                    itemCount: channels.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: widget.palette.line),
                    itemBuilder: (context, index) {
                      final channel = channels[index];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${channel.label}  ·  ${channel.id}',
                          style: TextStyle(
                            color: widget.palette.ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          (() {
                            final detail = [
                              if (channel.matches.isNotEmpty)
                                '匹配：${channel.matches.join('、')}',
                              if (channel.sendCommand != null)
                                '发送：${channel.sendCommand}',
                              if (channel.includeAll) '接收未分类消息',
                              if (!channel.visible) '隐藏显示',
                            ].join(' · ');
                            return detail.isEmpty ? '无匹配词' : detail;
                          })(),
                          style: TextStyle(
                            color: widget.palette.muted,
                            fontSize: 11,
                          ),
                        ),
                        trailing: Wrap(
                          spacing: 2,
                          children: [
                            IconButton(
                              tooltip: '编辑频道',
                              onPressed: () async {
                                final next = await _editChatChannel(
                                  context,
                                  channel,
                                );
                                if (next == null) return;
                                setModalState(() => channels[index] = next);
                              },
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 17,
                                color: widget.palette.muted,
                              ),
                            ),
                            IconButton(
                              tooltip: '删除频道',
                              onPressed: () => setModalState(
                                () => channels.removeAt(index),
                              ),
                              icon: Icon(
                                Icons.delete_outline,
                                size: 17,
                                color: widget.palette.danger,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: () async {
                final next = await _editChatChannel(context, null);
                if (next == null) return;
                setModalState(() => channels.add(next));
              },
              icon: const Icon(Icons.add, size: 16),
              label: const Text('新增频道'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: widget.palette.accent,
                foregroundColor: widget.palette.toolbar,
              ),
              onPressed: () => Navigator.of(ctx).pop(List.unmodifiable(channels)),
              child: const Text('保存全部频道'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final workbench = MudWorkbenchDefinition(
      labels: profile.workbench.labels,
      commands: profile.workbench.commands,
      topActions: profile.workbench.topActions,
      chatChannels: result,
      directions: profile.workbench.directions,
      statusPanelId: profile.workbench.statusPanelId,
      playerNameKey: profile.workbench.playerNameKey,
      playerLevelKey: profile.workbench.playerLevelKey,
      playerTitleKey: profile.workbench.playerTitleKey,
    );
    widget.actions.onSaveProfile?.call(
      MudServerProfile(
        id: profile.id,
        name: profile.name,
        protocol: profile.protocol,
        encoding: profile.encoding,
        endpoint: profile.endpoint,
        transport: profile.transport,
        lineEnding: profile.lineEnding,
        commands: profile.commands,
        commandGroups: profile.commandGroups,
        defaultCommandGroup: profile.defaultCommandGroup,
        parsers: profile.parsers,
        panels: profile.panels,
        automations: profile.automations,
        plugins: profile.plugins,
        viewMode: profile.viewMode,
        terminalTheme: profile.terminalTheme,
        layout: profile.layout,
        workbench: workbench,
        connectCommands: profile.connectCommands,
        zjMappings: profile.zjMappings,
        metadata: profile.metadata,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final filtered = [
      for (final p in widget.profiles)
        if (_query.isEmpty ||
            p.name.toLowerCase().contains(_query.toLowerCase()) ||
            p.id.toLowerCase().contains(_query.toLowerCase()) ||
            p.endpoint.host.toLowerCase().contains(_query.toLowerCase()))
          p,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 260,
                height: 34,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  style: TextStyle(color: palette.ink, fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: '搜索区服名称、编号或地址...',
                    prefixIcon: Icon(
                      Icons.search,
                      size: 16,
                      color: palette.muted,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: palette.terminal,
                    border: OutlineInputBorder(
                      borderSide: BorderSide(color: palette.line),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _importJson,
                icon: const Icon(Icons.upload_file_outlined, size: 15),
                label: const Text('导入配置'),
              ),
              OutlinedButton.icon(
                onPressed: _importJsonFile,
                icon: const Icon(Icons.folder_open_outlined, size: 15),
                label: const Text('读取文件'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.toolbar,
                ),
                onPressed: () => _editProfile(),
                icon: const Icon(Icons.add, size: 15),
                label: const Text('新建本地配置'),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const _EmptyPanel(text: '没有匹配的区服配置')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final profile = filtered[index];
                    final isCurrent = profile.id == widget.activeProfileId;
                    final addr = profile.endpoint.host.isEmpty
                        ? '待配置地址 (${profile.transport.name})'
                        : '${profile.endpoint.host}:${profile.endpoint.port}';
                    return Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: palette.panel,
                        border: Border.all(
                          color: isCurrent ? palette.accent : palette.line,
                          width: isCurrent ? 1.3 : 1,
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
                                  profile.name,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontFamilyFallback:
                                        MudChromePalette.serifFallback,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (isCurrent)
                                _tagChip(
                                  '当前区服',
                                  palette.accent,
                                  palette.accentSoft,
                                ),
                              const SizedBox(width: 4),
                              _tagChip(
                                profile.protocol.name.toUpperCase(),
                                palette.secondary,
                                palette.secondarySoft,
                              ),
                              const SizedBox(width: 4),
                              _tagChip(
                                profile.encoding.name.toUpperCase(),
                                palette.muted,
                                palette.sunken,
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '$addr · 传输 ${profile.transport.name} · 标识 ${profile.id}',
                            style: TextStyle(
                              color: palette.muted,
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: palette.accent,
                                  foregroundColor: palette.toolbar,
                                  minimumSize: const Size(64, 32),
                                ),
                                onPressed: () async {
                                  await _enterProfile(profile);
                                  if (mounted) widget.onClose?.call();
                                },
                                child: const Text('连接'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(86, 32),
                                ),
                                onPressed: () async {
                                  await _enterProfile(profile, register: true);
                                  if (mounted) widget.onClose?.call();
                                },
                                child: const Text('注册并连接'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(74, 32),
                                ),
                                onPressed: () => _editProfile(profile),
                                child: const Text('编辑配置'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(92, 32),
                                ),
                                onPressed: () => _editProfileJson(profile),
                                child: const Text('编辑完整 JSON'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(92, 32),
                                ),
                                onPressed: () => _editChatChannels(profile),
                                child: const Text('编辑聊天频道'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(74, 32),
                                ),
                                onPressed: () async {
                                  final msg =
                                      await widget.actions.onTestProfile?.call(
                                        profile,
                                      ) ??
                                      '配置结构有效：$addr';
                                  if (context.mounted) {
                                    await showMudResultDialog(
                                      context,
                                      palette: palette,
                                      title: '连接测试 · ${profile.name}',
                                      body: msg,
                                    );
                                  }
                                },
                                child: const Text('测试连接'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(74, 32),
                                ),
                                onPressed: () => _exportProfile(profile),
                                child: const Text('导出配置'),
                              ),
                              if (widget.profiles.length > 1)
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: palette.danger,
                                    side: BorderSide(color: palette.danger),
                                    minimumSize: const Size(74, 32),
                                  ),
                                  onPressed: () async {
                                    final ok = await showMudConfirmDialog(
                                      context,
                                      palette: palette,
                                      title: '删除本地配置',
                                      message:
                                          '确定要从当前列表中移除区服配置「${profile.name}」吗？',
                                      confirmLabel: '删除配置',
                                      danger: true,
                                    );
                                    if (ok) {
                                      widget.actions.onDeleteProfile?.call(
                                        profile.id,
                                      );
                                    }
                                  },
                                  child: const Text('删除配置'),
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
}

/// 7.2 会话管理页 & 多账号轻量摘要
class _MudSessionsView extends StatelessWidget {
  const _MudSessionsView({
    required this.sessions,
    required this.palette,
    required this.actions,
    this.onOpenProfiles,
    this.onClose,
  });

  final List<MudWorkspaceSession> sessions;
  final MudChromePalette palette;
  final MudWorkspaceActions actions;
  final VoidCallback? onOpenProfiles;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '共 ${sessions.length} 个会话 · 单账号变化仅局部刷新摘要',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.toolbar,
                ),
                onPressed: onOpenProfiles,
                icon: const Icon(Icons.add, size: 15),
                label: const Text('新建会话'),
              ),
            ],
          ),
        ),
        Expanded(
          child: sessions.isEmpty
              ? const _EmptyPanel(text: '当前没有活动会话')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                  itemCount: sessions.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final s = sessions[index];
                    return Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: palette.panel,
                        border: Border.all(
                          color: s.active ? palette.accent : palette.line,
                          width: s.active ? 1.3 : 1,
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
                                  s.tabTitle,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              _tagChip(
                                _phaseText(s.phase),
                                s.phase == MudSessionPhase.connected
                                    ? palette.secondary
                                    : palette.muted,
                                s.phase == MudSessionPhase.connected
                                    ? palette.secondarySoft
                                    : palette.sunken,
                              ),
                              if (s.busyLabel.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                _tagChip(
                                  s.busyLabel,
                                  palette.warning,
                                  palette.accentSoft,
                                ),
                              ],
                              if (s.inCombat) ...[
                                const SizedBox(width: 4),
                                _tagChip(
                                  '战斗中',
                                  palette.danger,
                                  palette.accentSoft,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Text(
                                '房间：${s.roomName.isEmpty ? '未定位' : s.roomName}',
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 11.5,
                                ),
                              ),
                              Text(
                                '气血：${s.hpSummary.isEmpty ? '等待数据' : s.hpSummary}',
                                style: TextStyle(
                                  color: palette.muted,
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                ),
                              ),
                              Text(
                                '机器人：${robotStatusLabel(s.robotStatus)}',
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                          if (s.hpRatio != null) ...[
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                minHeight: 4.5,
                                value: s.hpRatio,
                                backgroundColor: palette.line.withValues(
                                  alpha: 0.4,
                                ),
                                valueColor: AlwaysStoppedAnimation(
                                  palette.hpBar,
                                ),
                              ),
                            ),
                          ],
                          if (s.lastMessage.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Text(
                              s.lastMessage,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.ink.withValues(alpha: 0.8),
                                fontFamily: 'monospace',
                                fontSize: 11,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: palette.accent,
                                  foregroundColor: palette.toolbar,
                                  minimumSize: const Size(68, 30),
                                ),
                                onPressed: () {
                                  actions.onSelectSession?.call(s.id);
                                  onClose?.call();
                                },
                                child: Text(s.active ? '当前窗口' : '切入此号'),
                              ),
                              if (s.phase == MudSessionPhase.connected)
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(64, 30),
                                  ),
                                  onPressed: () =>
                                      actions.onDisconnectSession?.call(s.id),
                                  child: const Text('断开'),
                                )
                              else
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(64, 30),
                                  ),
                                  onPressed: () =>
                                      actions.onReconnectSession?.call(s.id),
                                  child: const Text('重连'),
                                ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.danger,
                                  side: BorderSide(color: palette.danger),
                                  minimumSize: const Size(74, 30),
                                ),
                                onPressed: () async {
                                  final ok = await showMudConfirmDialog(
                                    context,
                                    palette: palette,
                                    title: '关闭会话',
                                    message:
                                        '关闭「${s.tabTitle}」将断开该会话并释放其自动化与插件实例。',
                                    confirmLabel: '关闭会话',
                                    danger: true,
                                  );
                                  if (ok) actions.onCloseSession?.call(s.id);
                                },
                                child: const Text('关闭会话'),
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
}

/// 桌面端 7:3 副号实时监看分屏栏
class _SecondaryWatchRail extends StatelessWidget {
  const _SecondaryWatchRail({
    required this.sessions,
    required this.palette,
    required this.actions,
  });

  final List<MudWorkspaceSession> sessions;
  final MudChromePalette palette;
  final MudWorkspaceActions actions;

  @override
  Widget build(BuildContext context) {
    final secondary = sessions.where((s) => !s.active).toList();
    return Container(
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border(left: BorderSide(color: palette.lineStrong)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: palette.panelHeader,
              border: Border(bottom: BorderSide(color: palette.line)),
            ),
            child: Row(
              children: [
                Icon(Icons.groups_outlined, size: 15, color: palette.accent),
                const SizedBox(width: 6),
                Text(
                  '副号分屏监看 (${secondary.length})',
                  style: TextStyle(
                    color: palette.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: secondary.isEmpty
                ? const _EmptyPanel(text: '当前无其他副号会话')
                : ListView.separated(
                    padding: const EdgeInsets.all(8),
                    itemCount: secondary.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final s = secondary[index];
                      return InkWell(
                        onTap: () => actions.onSelectSession?.call(s.id),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: palette.terminal,
                            border: Border.all(
                              color: s.inCombat ? palette.danger : palette.line,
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
                                      s.tabTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.ink,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _phaseText(s.phase),
                                    style: TextStyle(
                                      color:
                                          s.phase == MudSessionPhase.connected
                                          ? palette.secondary
                                          : palette.muted,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${s.roomName.isEmpty ? '未定位' : s.roomName} · ${s.hpSummary.isEmpty ? '等待气血' : s.hpSummary}',
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 11,
                                ),
                              ),
                              if (s.hpRatio != null) ...[
                                const SizedBox(height: 4),
                                LinearProgressIndicator(
                                  minHeight: 4,
                                  value: s.hpRatio,
                                  backgroundColor: palette.line.withValues(
                                    alpha: 0.4,
                                  ),
                                  valueColor: AlwaysStoppedAnimation(
                                    palette.hpBar,
                                  ),
                                ),
                              ],
                              if (s.lastMessage.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  s.lastMessage,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.ink.withValues(alpha: 0.8),
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 舆图与 GPS 交互视图：复用旧梦原版「宋刻线装 · 舆地志」（明色）与「青绿金线 · 绘卷脉络」（暗色）
class _MudGpsMapView extends StatefulWidget {
  const _MudGpsMapView({
    required this.gps,
    required this.room,
    required this.palette,
    required this.actions,
    this.onCommand,
  });

  final MudGpsState gps;
  final MudRoomSnapshot? room;
  final MudChromePalette palette;
  final MudWorkspaceActions actions;
  final ValueChanged<String>? onCommand;

  @override
  State<_MudGpsMapView> createState() => _MudGpsMapViewState();
}

class _MudGpsMapViewState extends State<_MudGpsMapView> {
  final _searchCtrl = TextEditingController();
  final _transformCtrl = TransformationController();
  String _query = '';
  double _zoom = 1.0;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _transformCtrl.dispose();
    super.dispose();
  }

  void _setZoom(double next) {
    final clamped = next.clamp(0.55, 2.0);
    setState(() => _zoom = clamped);
    _transformCtrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
  }

  Future<void> _importMap() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'GPS V4 地图', extensions: ['json', 'map']),
      ],
    );
    if (file == null || !mounted) return;
    final error = await widget.actions.onImportGpsMap?.call(
      await file.readAsString(),
    );
    if (!mounted || error == null) return;
    await showMudErrorDialog(
      context,
      palette: widget.palette,
      title: '导入 GPS 地图失败',
      message: error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.palette.isDark;
    final mp = _V2SongMapPalette.of(dark);
    final nodes = widget.gps.nodes.values.toList();
    final areaName = nodes.isNotEmpty && nodes.first.area.isNotEmpty
        ? nodes.first.area
        : (widget.room?.name.isNotEmpty == true ? widget.room!.name : '江湖舆图');
    final filtered = [
      for (final n in nodes)
        if (_query.isEmpty ||
            n.name.toLowerCase().contains(_query.toLowerCase()) ||
            n.area.toLowerCase().contains(_query.toLowerCase()))
          n,
    ];
    return ColoredBox(
      color: mp.paper,
      child: Column(
        children: [
          // 原版宋刻线装顶栏：舆地志 · 区域名 + 检索 + 定位 + 缩放
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            decoration: BoxDecoration(
              color: mp.panelBg,
              border: Border(
                bottom: BorderSide(
                  color: mp.frameOuter.withValues(alpha: dark ? 0.5 : 0.45),
                ),
              ),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: mp.vermilion,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: const Text(
                        '舆',
                        style: TextStyle(
                          color: Color(0xfffbf8f0),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '舆地志 · $areaName',
                      style: TextStyle(
                        color: mp.ink,
                        fontFamilyFallback: MudChromePalette.serifFallback,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  width: 158,
                  height: 28,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v.trim()),
                    style: TextStyle(color: mp.ink, fontSize: 11.5),
                    decoration: InputDecoration(
                      hintText: '检索房间或区域...',
                      hintStyle: TextStyle(color: mp.muted, fontSize: 10.5),
                      prefixIcon: Icon(Icons.search, size: 14, color: mp.muted),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      filled: true,
                      fillColor: mp.surface,
                      border: OutlineInputBorder(
                        borderSide: BorderSide(color: mp.line),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
                _songToolBtn(mp, Icons.my_location, '定位', () {
                  widget.actions.onGpsLocate?.call();
                  widget.onCommand?.call('look');
                }),
                _songToolBtn(mp, Icons.file_open, '导入地图', _importMap),
                if (widget.gps.navigating)
                  _songToolBtn(
                    mp,
                    Icons.stop,
                    '停航',
                    widget.actions.onGpsStop ?? () {},
                    danger: true,
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _songIconBtn(mp, Icons.remove, () => _setZoom(_zoom - 0.2)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '${(_zoom * 100).round()}%',
                        style: TextStyle(
                          color: mp.muted,
                          fontFamily: 'monospace',
                          fontSize: 10,
                        ),
                      ),
                    ),
                    _songIconBtn(mp, Icons.add, () => _setZoom(_zoom + 0.2)),
                  ],
                ),
                _tagChip(
                  '${widget.gps.statusText} · ${nodes.length} 房',
                  mp.jade,
                  mp.jadeSoft,
                ),
              ],
            ),
          ),
          Expanded(
            child: nodes.isEmpty
                ? const _EmptyPanel(text: '当前区服没有地图数据，行路或点击「定位」后将自动采集路网')
                : LayoutBuilder(
                    builder: (context, bounds) {
                      final wide = bounds.maxWidth >= 500;
                      // 方案三「宋刻线装」朱丝栏双线外框 + 方案四「青绿金线」金线外框
                      final canvasWidget = Container(
                        margin: EdgeInsets.fromLTRB(8, 8, wide ? 0 : 8, 8),
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          color: mp.paper,
                          border: Border.all(color: mp.frameOuter, width: 1.2),
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: mp.frameInner.withValues(alpha: 0.72),
                              width: 0.7,
                            ),
                          ),
                          child: ClipRect(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                CustomPaint(
                                  painter: _SongMapBackdropPainter(mp),
                                ),
                                InteractiveViewer(
                                  transformationController: _transformCtrl,
                                  minScale: 0.45,
                                  maxScale: 2.5,
                                  boundaryMargin: const EdgeInsets.all(180),
                                  child: CustomPaint(
                                    size: Size(
                                      wide ? 420 : 320,
                                      wide ? 300 : 200,
                                    ),
                                    painter: _GpsGraphPainter(
                                      nodes: widget.gps.nodes,
                                      currentRoomId: widget.gps.currentRoomId,
                                      targetRoomId: widget.gps.targetRoomId,
                                      mp: mp,
                                      fontFamily: DefaultTextStyle.of(context)
                                          .style
                                          .fontFamily,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                      final listWidget = Container(
                        margin: EdgeInsets.fromLTRB(
                          wide ? 0 : 8,
                          wide ? 8 : 0,
                          8,
                          8,
                        ),
                        decoration: BoxDecoration(
                          color: mp.surface,
                          border: Border.all(color: mp.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              height: 24,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              alignment: Alignment.centerLeft,
                              decoration: BoxDecoration(
                                color: mp.panelBg,
                                border: Border(
                                  bottom: BorderSide(color: mp.line),
                                ),
                              ),
                              child: Text(
                                '◆ 地点名录（${filtered.length}）',
                                style: TextStyle(
                                  color: mp.gold,
                                  fontFamilyFallback:
                                      MudChromePalette.serifFallback,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              child: ListView.separated(
                                padding: const EdgeInsets.all(3),
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    Divider(height: 1, color: mp.line),
                                itemBuilder: (context, index) {
                                  final node = filtered[index];
                                  final isHere =
                                      node.id == widget.gps.currentRoomId;
                                  return InkWell(
                                    onTap: isHere
                                        ? null
                                        : () => widget.actions.onGpsNavigate
                                              ?.call(node.id),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 5,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  node.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: isHere
                                                        ? mp.vermilion
                                                        : mp.ink,
                                                    fontSize: 11.5,
                                                    fontWeight: isHere
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                  ),
                                                ),
                                                Text(
                                                  '${node.area} · ${node.exits.keys.join('/')}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: mp.muted,
                                                    fontSize: 9.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (isHere)
                                            _tagChip(
                                              '身在',
                                              mp.vermilion,
                                              mp.goldSoft,
                                            )
                                          else
                                            Text(
                                              '前往',
                                              style: TextStyle(
                                                color: mp.jade,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      );
                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 3, child: canvasWidget),
                            // 古籍装订线脊分隔地图与右侧目录
                            SizedBox(
                              width: 14,
                              child: CustomPaint(
                                painter: _SongMiniSpinePainter(mp),
                              ),
                            ),
                            SizedBox(width: 190, child: listWidget),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          Expanded(flex: 3, child: canvasWidget),
                          Expanded(flex: 2, child: listWidget),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _songToolBtn(
    _V2SongMapPalette mp,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: danger ? mp.vermilion : mp.surface,
          border: Border.all(color: danger ? mp.vermilion : mp.line),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: danger ? const Color(0xfffbf8f0) : mp.vermilion,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: danger ? const Color(0xfffbf8f0) : mp.ink,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _songIconBtn(_V2SongMapPalette mp, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: mp.surface,
          border: Border.all(color: mp.line),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Icon(icon, size: 13, color: mp.ink),
      ),
    );
  }
}

/// 复用 V1 GpsMapPalette：明色「宋刻线装 · 舆地志」/ 暗色「青绿金线 · 绘卷脉络」
class _V2SongMapPalette {
  const _V2SongMapPalette({
    required this.dark,
    required this.paper,
    required this.surface,
    required this.panelBg,
    required this.frameOuter,
    required this.frameInner,
    required this.ink,
    required this.muted,
    required this.line,
    required this.road,
    required this.jade,
    required this.jadeSoft,
    required this.gold,
    required this.goldSoft,
    required this.indigo,
    required this.vermilion,
  });

  final bool dark;
  final Color paper;
  final Color surface;
  final Color panelBg;
  final Color frameOuter;
  final Color frameInner;
  final Color ink;
  final Color muted;
  final Color line;
  final Color road;
  final Color jade;
  final Color jadeSoft;
  final Color gold;
  final Color goldSoft;
  final Color indigo;
  final Color vermilion;

  factory _V2SongMapPalette.of(bool dark) {
    if (dark) {
      return const _V2SongMapPalette(
        dark: true,
        paper: Color(0xff112124),
        surface: Color(0xff172c30),
        panelBg: Color(0xff0d1a1d),
        frameOuter: Color(0xffc9a86a),
        frameInner: Color(0xff335357),
        ink: Color(0xffefe8d8),
        muted: Color(0xff8fa8a4),
        line: Color(0xff254146),
        road: Color(0xffc9a86a),
        jade: Color(0xff66bfa8),
        jadeSoft: Color(0xff193935),
        gold: Color(0xffd7b46e),
        goldSoft: Color(0xff2c291b),
        indigo: Color(0xff62a9ce),
        vermilion: Color(0xffe06452),
      );
    }
    return const _V2SongMapPalette(
      dark: false,
      paper: Color(0xfff6f1e6),
      surface: Color(0xfffbf8f0),
      panelBg: Color(0xfff1eadb),
      frameOuter: Color(0xffb64538),
      frameInner: Color(0xffc96d5e),
      ink: Color(0xff26221e),
      muted: Color(0xff6d6458),
      line: Color(0xffd5cab6),
      road: Color(0xff3b352f),
      jade: Color(0xff3b6e5e),
      jadeSoft: Color(0xffe2eee9),
      gold: Color(0xff9a7230),
      goldSoft: Color(0xfff3ead6),
      indigo: Color(0xff3a6482),
      vermilion: Color(0xffb64538),
    );
  }
}

class _SongMapBackdropPainter extends CustomPainter {
  const _SongMapBackdropPainter(this.mp);
  final _V2SongMapPalette mp;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = mp.line.withValues(alpha: mp.dark ? 0.16 : 0.36)
      ..strokeWidth = 0.6;
    const step = 32.0;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    if (!mp.dark) {
      final inkLine = Paint()
        ..color = mp.ink.withValues(alpha: 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      final cloud = Path()
        ..moveTo(14, 24)
        ..quadraticBezierTo(24, 14, 34, 22)
        ..quadraticBezierTo(44, 16, 52, 24)
        ..quadraticBezierTo(34, 29, 14, 24);
      canvas.drawPath(cloud, inkLine);
      final wave = Path()
        ..moveTo(size.width - 68, size.height - 16)
        ..quadraticBezierTo(
          size.width - 52,
          size.height - 24,
          size.width - 36,
          size.height - 16,
        )
        ..quadraticBezierTo(
          size.width - 22,
          size.height - 10,
          size.width - 10,
          size.height - 18,
        );
      canvas.drawPath(wave, inkLine);
    } else {
      final mountain = Paint()
        ..color = mp.jade.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      final ridge = Path()
        ..moveTo(0, size.height - 14)
        ..quadraticBezierTo(
          size.width * 0.25,
          size.height - 42,
          size.width * 0.5,
          size.height - 18,
        )
        ..quadraticBezierTo(
          size.width * 0.8,
          size.height - 38,
          size.width,
          size.height - 18,
        );
      canvas.drawPath(ridge, mountain);
    }
  }

  @override
  bool shouldRepaint(covariant _SongMapBackdropPainter oldDelegate) =>
      oldDelegate.mp.dark != mp.dark;
}

class _SongMiniSpinePainter extends CustomPainter {
  const _SongMiniSpinePainter(this.mp);
  final _V2SongMapPalette mp;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    canvas.drawLine(
      Offset(cx, 8),
      Offset(cx, size.height - 8),
      Paint()
        ..color = mp.line
        ..strokeWidth = 1.0,
    );
    final cord = Paint()
      ..color = mp.gold.withValues(alpha: 0.72)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final ratio in const [0.18, 0.42, 0.66, 0.86]) {
      final y = size.height * ratio;
      canvas.drawLine(Offset(cx - 3.5, y), Offset(cx + 3.5, y), cord);
    }
  }

  @override
  bool shouldRepaint(covariant _SongMiniSpinePainter oldDelegate) =>
      oldDelegate.mp.dark != mp.dark;
}

class _GpsGraphPainter extends CustomPainter {
  const _GpsGraphPainter({
    required this.nodes,
    required this.currentRoomId,
    required this.targetRoomId,
    required this.mp,
    this.fontFamily,
  });

  final Map<String, MudGpsNode> nodes;
  final String? currentRoomId;
  final String? targetRoomId;
  final _V2SongMapPalette mp;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    if (nodes.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final current = currentRoomId != null ? nodes[currentRoomId] : null;
    final originX = current?.x ?? 0;
    final originY = current?.y ?? 0;
    const stepX = 114.0;
    const stepY = 66.0;

    Offset posOf(MudGpsNode node) => Offset(
      center.dx + (node.x - originX) * stepX,
      center.dy + (node.y - originY) * stepY,
    );

    final edgePaint = Paint()
      ..color = mp.road
      ..strokeWidth = 1.3;
    final dotPaint = Paint()..color = mp.road;
    for (final node in nodes.values) {
      final p1 = posOf(node);
      for (final targetId in node.exits.values) {
        final target = nodes[targetId];
        if (target == null) continue;
        final p2 = posOf(target);
        canvas.drawLine(p1, p2, edgePaint);
        canvas.drawCircle(
          Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2),
          1.6,
          dotPaint,
        );
      }
    }

    for (final node in nodes.values) {
      final p = posOf(node);
      final isHere = node.id == currentRoomId;
      final isTarget = node.id == targetRoomId;
      final outerRect = Rect.fromCenter(center: p, width: 90, height: 32);
      final innerRect = outerRect.deflate(2.5);
      final fill = Paint()
        ..color = isHere
            ? (mp.dark ? mp.goldSoft : const Color(0xfffdf6ea))
            : isTarget
            ? mp.jadeSoft
            : mp.surface;
      final outerStroke = Paint()
        ..color = isHere
            ? mp.vermilion
            : isTarget
            ? mp.jade
            : mp.road.withValues(alpha: 0.78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHere || isTarget ? 1.5 : 1.0;
      final innerStroke = Paint()
        ..color = (isHere ? mp.vermilion : mp.line).withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65;

      // 宋刻双线方框
      canvas.drawRect(outerRect, fill);
      canvas.drawRect(outerRect, outerStroke);
      canvas.drawRect(innerRect, innerStroke);

      // 13px 宋刻方形角标小印
      final tag = isHere
          ? ('身', mp.vermilion)
          : node.name.contains('兵')
          ? ('兵', mp.indigo)
          : node.name.contains('哨')
          ? ('哨', mp.jade)
          : null;
      if (tag != null) {
        final badge = Rect.fromLTWH(
          outerRect.right - 12,
          outerRect.top - 5,
          13,
          13,
        );
        canvas.drawRect(badge, Paint()..color = tag.$2);
        final btp = TextPainter(
          text: TextSpan(
            text: tag.$1,
            style: TextStyle(
              color: const Color(0xfffbf8f0),
              fontFamily: fontFamily,
              fontFamilyFallback: const ['SimHei', 'Microsoft YaHei'],
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        btp.paint(
          canvas,
          Offset(
            badge.center.dx - btp.width / 2,
            badge.center.dy - btp.height / 2,
          ),
        );
      }

      final tp = TextPainter(
        text: TextSpan(
          text: node.name,
          style: TextStyle(
            color: isHere ? mp.vermilion : mp.ink,
            fontFamily: fontFamily,
            fontFamilyFallback: const [
              'SimHei',
              'Microsoft YaHei',
              'PingFang SC',
              'Noto Sans SC',
            ],
            fontSize: 11,
            fontWeight: isHere ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 78);
      tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _GpsGraphPainter oldDelegate) =>
      oldDelegate.nodes != nodes ||
      oldDelegate.currentRoomId != currentRoomId ||
      oldDelegate.targetRoomId != targetRoomId ||
      oldDelegate.mp.dark != mp.dark ||
      oldDelegate.fontFamily != fontFamily;
}

/// 7.9 远程网页端控制面板
class _MudRemoteAccessView extends StatelessWidget {
  const _MudRemoteAccessView({
    required this.remote,
    required this.palette,
    required this.actions,
  });

  final MudRemoteUiSnapshot remote;
  final MudChromePalette palette;
  final MudWorkspaceActions actions;

  @override
  Widget build(BuildContext context) {
    final info = remote.info;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.panel,
            border: Border.all(
              color: remote.running ? palette.secondary : palette.line,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.public,
                    size: 18,
                    color: remote.running ? palette.secondary : palette.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      remote.running ? '远程网页端运行中' : '远程访问未开启',
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _tagChip(
                    remote.running ? '随机端口 ${info?.localPort ?? '-'}' : '已停止',
                    remote.running ? palette.secondary : palette.muted,
                    remote.running ? palette.secondarySoft : palette.sunken,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '网页端默认提供 LS/ZMUD 终端模式；宽屏浏览器可一键切换旧梦三卷原生工作台。',
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              if (remote.lastError != null && remote.lastError!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  remote.lastError!,
                  style: TextStyle(color: palette.danger, fontSize: 12),
                ),
              ],
              if (info != null) ...[
                const SizedBox(height: 10),
                _kvLine('本地访问地址', info.localUrl, palette, mono: true),
                const SizedBox(height: 4),
                _kvLine(
                  'Cloudflare 隧道地址',
                  info.publicUrl ?? '未检测到 cloudflared 或等待分配',
                  palette,
                  mono: true,
                ),
                if (info.tunnelError != null) ...[
                  const SizedBox(height: 4),
                  _kvLine('隧道状态', info.tunnelError!, palette),
                ],
                const SizedBox(height: 4),
                _kvLine('访问令牌状态', '有效（${info.token.length} 位随机令牌）', palette),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!remote.running)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: palette.toolbar,
                      ),
                      onPressed: () => actions.onStartRemote?.call(),
                      icon: const Icon(Icons.play_arrow, size: 16),
                      label: const Text('开启远程'),
                    )
                  else ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.danger,
                        side: BorderSide(color: palette.danger),
                      ),
                      onPressed: () => actions.onStopRemote?.call(),
                      icon: const Icon(Icons.stop, size: 16),
                      label: const Text('停止远程'),
                    ),
                    if (info != null)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.accent,
                          foregroundColor: palette.toolbar,
                        ),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: info.url));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已复制远程访问地址')),
                          );
                        },
                        icon: const Icon(Icons.copy_outlined, size: 15),
                        label: const Text('复制访问地址'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => actions.onRefreshRemoteToken?.call(),
                      icon: const Icon(Icons.refresh, size: 15),
                      label: const Text('刷新令牌'),
                    ),
                    OutlinedButton.icon(
                      onPressed: remote.clients.isEmpty
                          ? null
                          : () => actions.onDisconnectRemoteClients?.call(),
                      icon: const Icon(Icons.link_off, size: 15),
                      label: const Text('断开全部设备'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '已连接远程设备 (${remote.clients.length})',
          style: TextStyle(
            color: palette.accent,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        if (remote.clients.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.panel,
              border: Border.all(color: palette.line),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              '当前暂无浏览器设备接入。',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          )
        else
          for (final client in remote.clients)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.panel,
                border: Border.all(color: palette.line),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  Icon(Icons.devices, size: 16, color: palette.secondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${client.address} · #${client.id}',
                      style: TextStyle(
                        color: palette.ink,
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Text(
                    _formatChatTime(client.connectedAt),
                    style: TextStyle(color: palette.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

Widget _tagChip(String label, Color fg, Color bg) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      border: Border.all(color: fg.withValues(alpha: 0.4)),
      borderRadius: BorderRadius.circular(2),
    ),
    child: Text(
      label,
      style: TextStyle(color: fg, fontSize: 10.5, fontWeight: FontWeight.w600),
    ),
  );
}

Widget _kvLine(
  String k,
  String v,
  MudChromePalette palette, {
  bool mono = false,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(k, style: TextStyle(color: palette.muted, fontSize: 11)),
      const SizedBox(height: 2),
      SelectableText(
        v,
        style: TextStyle(
          color: palette.ink,
          fontFamily: mono ? 'monospace' : null,
          fontSize: 12,
        ),
      ),
    ],
  );
}

Widget _labeledField(
  String label,
  TextEditingController ctrl,
  MudChromePalette palette, {
  String? hint,
  bool mono = false,
  bool obscure = false,
  int maxLines = 1,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(color: palette.muted, fontSize: 11.5)),
      const SizedBox(height: 4),
      TextField(
        controller: ctrl,
        obscureText: obscure,
        minLines: maxLines,
        maxLines: maxLines,
        style: TextStyle(
          color: palette.ink,
          fontFamily: mono ? 'monospace' : null,
          fontSize: 12.5,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: palette.faint, fontSize: 11.5),
          isDense: true,
          filled: true,
          fillColor: palette.terminal,
          border: OutlineInputBorder(
            borderSide: BorderSide(color: palette.line),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    ],
  );
}

Widget _enumPicker<T extends Enum>({
  required String label,
  required T value,
  required List<T> values,
  required MudChromePalette palette,
  required ValueChanged<T> onChanged,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(color: palette.muted, fontSize: 11)),
      const SizedBox(height: 3),
      DropdownButton<T>(
        value: value,
        isDense: true,
        dropdownColor: palette.panel,
        style: TextStyle(color: palette.ink, fontSize: 12),
        items: [
          for (final item in values)
            DropdownMenuItem(value: item, child: Text(item.name.toUpperCase())),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    ],
  );
}
