/*
 * [INPUT]: MudUiSettings、当前主题/显示模式、MudRemoteUiSnapshot 与 MudWorkspaceActions。
 * [OUTPUT]: 页面栈式设置中心（画面设置 / 工作台设置 / 操作设置 / 自动化设置 / 网络与远程设置），支持即时预览。
 * [POS]: 遵循附录 A.6，使用清晰分组而非多层布尔浮层，设置写入 V2 独立本地偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _MudSettingsCenterPage extends StatefulWidget {
  const _MudSettingsCenterPage({
    required this.settings,
    required this.theme,
    required this.mode,
    required this.palette,
    required this.remote,
    this.update,
    required this.actions,
    this.onThemeChanged,
    this.onModeChanged,
  });

  final MudUiSettings settings;
  final MudTerminalTheme theme;
  final MudViewMode mode;
  final MudChromePalette palette;
  final MudRemoteUiSnapshot remote;
  final MudUpdateInfo? update;
  final MudWorkspaceActions actions;
  final ValueChanged<MudTerminalTheme>? onThemeChanged;
  final ValueChanged<MudViewMode>? onModeChanged;

  @override
  State<_MudSettingsCenterPage> createState() => _MudSettingsCenterPageState();
}

class _MudSettingsCenterPageState extends State<_MudSettingsCenterPage> {
  late MudUiSettings _draft;
  late MudTerminalTheme _theme;
  late MudViewMode _mode;
  MudUpdateInfo? _updateInfo;
  bool _checkingUpdate = false;
  bool _downloadingUpdate = false;
  MudUpdateDownload? _downloadedUpdate;
  MudSettingsSection _section = MudSettingsSection.visual;

  static const _sections = <(MudSettingsSection, IconData, String)>[
    (MudSettingsSection.visual, Icons.palette_outlined, '画面设置'),
    (MudSettingsSection.workbench, Icons.view_quilt_outlined, '工作台设置'),
    (MudSettingsSection.controls, Icons.keyboard_outlined, '操作设置'),
    (MudSettingsSection.automation, Icons.smart_toy_outlined, '自动化设置'),
    (MudSettingsSection.network, Icons.public_outlined, '网络与远程'),
  ];

  @override
  void initState() {
    super.initState();
    _draft = widget.settings;
    _theme = widget.theme;
    _mode = widget.mode;
    _updateInfo = widget.update;
  }

  void _update(MudUiSettings next) {
    setState(() => _draft = next);
    widget.actions.onSettingsChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final palette = MudChromePalette.from(context, _theme);
    return _ModalPageScaffold(
      palette: palette,
      title: '旧梦设置中心',
      subtitle: '画面与字体变更即时生效，保存至独立 V2 偏好目录',
      icon: Icons.settings_outlined,
      body: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 720;
          final content = _buildContent(palette);
          if (wide) {
            return Row(
              children: [
                Container(
                  width: 180,
                  decoration: BoxDecoration(
                    color: palette.panel,
                    border: Border(right: BorderSide(color: palette.line)),
                  ),
                  child: ListView(
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final item in _sections)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: InkWell(
                            onTap: () => setState(() => _section = item.$1),
                            borderRadius: BorderRadius.circular(3),
                            child: Container(
                              height: 38,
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
                Expanded(child: content),
              ],
            );
          }
          // 手机端：清晰 2~3 列分类格（不截断标签）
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
                  crossAxisCount: 3,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  childAspectRatio: 3.0,
                  children: [
                    for (final item in _sections)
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
                              fontSize: 11.5,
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
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }

  Widget _buildContent(MudChromePalette palette) {
    return switch (_section) {
      MudSettingsSection.visual => _visualSection(palette),
      MudSettingsSection.workbench => _workbenchSection(palette),
      MudSettingsSection.controls => _controlsSection(palette),
      MudSettingsSection.automation => _automationSection(palette),
      MudSettingsSection.network => _networkSection(palette),
    };
  }

  Widget _visualSection(MudChromePalette palette) {
    const themeOptions = <(MudTerminalTheme, String, String, Color, Color)>[
      (
        MudTerminalTheme.jiumeng,
        '旧梦宣纸',
        '温润宣纸底 · 棕红印章 · 青绿辅色',
        Color(0xfff1ebe0),
        Color(0xffb33a2b),
      ),
      (
        MudTerminalTheme.jiumengDark,
        '旧梦黑金',
        '玄墨深底 · 金铜强调 · 高对比正文',
        Color(0xff121311),
        Color(0xffcfa85d),
      ),
      (
        MudTerminalTheme.classic,
        '经典终端',
        '深色终端 · ANSI 原色优先 · 极简边框',
        Color(0xff090d0c),
        Color(0xff74c4ab),
      ),
      (
        MudTerminalTheme.clean,
        '简洁终端',
        '系统色板 · 清晰层级 · 办公友好',
        Color(0xfff3f4f6),
        Color(0xff315f58),
      ),
      (
        MudTerminalTheme.compact,
        '紧凑终端',
        '高信息密度 · 适合多账号与小窗',
        Color(0xff0d0f11),
        Color(0xff82c3b0),
      ),
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 实时视觉预览条
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.terminal,
            border: Border.all(color: palette.lineStrong),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '即时预览 · 青石长街',
                style: TextStyle(
                  color: palette.accent,
                  fontFamilyFallback: MudChromePalette.serifFallback,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '你向东走去，只见青石板路蜿蜒向前，远处茶肆灯火微明。气血 1480/1500 · 内力 920/1000',
                style: TextStyle(
                  color: palette.ink,
                  fontFamily: _draft.fontFamily,
                  fontFamilyFallback: MudChromePalette.monoFallback,
                  fontSize: _draft.fontSize,
                  height: _draft.lineHeight,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _groupTitle('主题方案', palette),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final opt in themeOptions)
              InkWell(
                onTap: () {
                  setState(() => _theme = opt.$1);
                  widget.onThemeChanged?.call(opt.$1);
                  _update(_draft.copyWith(defaultTheme: opt.$1));
                },
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  width: 186,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: palette.panel,
                    border: Border.all(
                      color: _theme == opt.$1 ? palette.accent : palette.line,
                      width: _theme == opt.$1 ? 1.5 : 1,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: opt.$4,
                          border: Border.all(color: opt.$5, width: 2),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              opt.$2,
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              opt.$3,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        _groupTitle('字体与排版', palette),
        _sliderRow(
          label: '正文字号 (${_draft.fontSize.toStringAsFixed(1)}px)',
          value: _draft.fontSize,
          min: 12,
          max: 24,
          divisions: 24,
          palette: palette,
          onChanged: (v) => _update(_draft.copyWith(fontSize: v)),
        ),
        _sliderRow(
          label: '正文行距 (${_draft.lineHeight.toStringAsFixed(2)})',
          value: _draft.lineHeight,
          min: 1.15,
          max: 2.0,
          divisions: 17,
          palette: palette,
          onChanged: (v) => _update(_draft.copyWith(lineHeight: v)),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final d in const [
              (MudPanelDensity.compact, '紧凑密度'),
              (MudPanelDensity.standard, '标准密度'),
              (MudPanelDensity.comfortable, '舒展密度'),
            ])
              ChoiceChip(
                label: Text(d.$2),
                selected: _draft.density == d.$1,
                onSelected: (_) => _update(_draft.copyWith(density: d.$1)),
              ),
          ],
        ),
        const SizedBox(height: 14),
        _groupTitle('背景底纹与对比度保护', palette),
        Wrap(
          spacing: 8,
          children: [
            for (final bg in const [
              ('ink_mountain', '水墨远山'),
              ('grid', '宣纸细格'),
              ('none', '纯净无纹'),
            ])
              ChoiceChip(
                label: Text(bg.$2),
                selected: _draft.backgroundStyle == bg.$1,
                onSelected: (_) =>
                    _update(_draft.copyWith(backgroundStyle: bg.$1)),
              ),
          ],
        ),
        _sliderRow(
          label:
              '底纹透明度 (${(_draft.backgroundOpacity * 100).toStringAsFixed(0)}%，上限受对比度保护)',
          value: _draft.backgroundOpacity,
          min: 0,
          max: 0.14,
          divisions: 14,
          palette: palette,
          onChanged: (v) => _update(_draft.copyWith(backgroundOpacity: v)),
        ),
        SwitchListTile(
          title: Text(
            'ANSI 浅底高对比增强',
            style: TextStyle(color: palette.ink, fontSize: 13),
          ),
          subtitle: Text(
            '宣纸浅色模式下自动压深亮黄/青色 ANSI 文字，保持清晰易读',
            style: TextStyle(color: palette.muted, fontSize: 11.5),
          ),
          value: _draft.ansiContrastBoost,
          onChanged: (v) => _update(_draft.copyWith(ansiContrastBoost: v)),
        ),
        SwitchListTile(
          title: Text(
            '减弱动效',
            style: TextStyle(color: palette.ink, fontSize: 13),
          ),
          value: _draft.reduceMotion,
          onChanged: (v) => _update(_draft.copyWith(reduceMotion: v)),
        ),
      ],
    );
  }

  Widget _workbenchSection(MudChromePalette palette) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _groupTitle('默认显示模式', palette),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in const [
              (MudViewMode.jiumeng, '旧梦原生工作台'),
              (MudViewMode.terminal, 'LS/ZMUD 终端模式'),
              (MudViewMode.workbench, '通用三栏工作台'),
            ])
              ChoiceChip(
                label: Text(m.$2),
                selected: _mode == m.$1,
                onSelected: (_) {
                  setState(() => _mode = m.$1);
                  widget.onModeChanged?.call(m.$1);
                  _update(_draft.copyWith(defaultMode: m.$1));
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
        _groupTitle('桌面三卷宽度', palette),
        _sliderRow(
          label: '左卷宽度 (${_draft.leftRailWidth.toInt()}px)',
          value: _draft.leftRailWidth,
          min: 200,
          max: 340,
          divisions: 14,
          palette: palette,
          onChanged: (v) => _update(_draft.copyWith(leftRailWidth: v)),
        ),
        _sliderRow(
          label: '右卷宽度 (${_draft.rightRailWidth.toInt()}px)',
          value: _draft.rightRailWidth,
          min: 244,
          max: 400,
          divisions: 15,
          palette: palette,
          onChanged: (v) => _update(_draft.copyWith(rightRailWidth: v)),
        ),
        _sliderRow(
          label: '底部命令输入行数 (${_draft.inputLines} 行)',
          value: _draft.inputLines.toDouble(),
          min: 1,
          max: 4,
          divisions: 3,
          palette: palette,
          onChanged: (v) => _update(_draft.copyWith(inputLines: v.round())),
        ),
        const SizedBox(height: 8),
        _groupTitle('模块显隐', palette),
        SwitchListTile(
          title: Text('显示 GPS 标题栏', style: TextStyle(color: palette.ink)),
          value: _draft.showGps,
          onChanged: (v) => _update(_draft.copyWith(showGps: v)),
        ),
        SwitchListTile(
          title: Text('显示左下人物卡', style: TextStyle(color: palette.ink)),
          value: _draft.showCharacterCard,
          onChanged: (v) => _update(_draft.copyWith(showCharacterCard: v)),
        ),
        SwitchListTile(
          title: Text('显示右侧江湖传音', style: TextStyle(color: palette.ink)),
          value: _draft.showChat,
          onChanged: (v) => _update(_draft.copyWith(showChat: v)),
        ),
        SwitchListTile(
          title: Text('合并显示服务端菜单', style: TextStyle(color: palette.ink)),
          value: _draft.showServerMenu,
          onChanged: (v) => _update(_draft.copyWith(showServerMenu: v)),
        ),
      ],
    );
  }

  Widget _controlsSection(MudChromePalette palette) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _groupTitle('命令输入与历史', palette),
        _sliderRow(
          label: '命令历史保留条数 (${_draft.commandHistoryLimit} 条)',
          value: _draft.commandHistoryLimit.toDouble(),
          min: 20,
          max: 300,
          divisions: 14,
          palette: palette,
          onChanged: (v) =>
              _update(_draft.copyWith(commandHistoryLimit: v.round())),
        ),
        SwitchListTile(
          title: Text('按 Enter 直接发送命令', style: TextStyle(color: palette.ink)),
          value: _draft.enterToSend,
          onChanged: (v) => _update(_draft.copyWith(enterToSend: v)),
        ),
        SwitchListTile(
          title: Text('小键盘 / 方向键快捷行路映射', style: TextStyle(color: palette.ink)),
          value: _draft.arrowKeyMove,
          onChanged: (v) => _update(_draft.copyWith(arrowKeyMove: v)),
        ),
        const SizedBox(height: 12),
        _groupTitle('常用快捷键参考', palette),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: palette.panel,
            border: Border.all(color: palette.line),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            children: const [
              _ShortcutHintRow('↑ / ↓', '在命令输入框内切换历史命令'),
              _ShortcutHintRow('Enter', '单行模式下立即发送命令'),
              _ShortcutHintRow('Esc', '关闭当前弹窗并返回触发位置'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _automationSection(MudChromePalette palette) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _groupTitle('插件与触发器边界', palette),
        Wrap(
          spacing: 8,
          children: [
            for (final scope in const [
              ('session', '仅当前会话隔离'),
              ('readonly', '只读快照模式'),
              ('restricted', '严禁自动发令'),
            ])
              ChoiceChip(
                label: Text(scope.$2),
                selected: _draft.pluginPermissionScope == scope.$1,
                onSelected: (_) =>
                    _update(_draft.copyWith(pluginPermissionScope: scope.$1)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SwitchListTile(
          title: Text('新建触发器默认启用', style: TextStyle(color: palette.ink)),
          value: _draft.triggersEnabledByDefault,
          onChanged: (v) =>
              _update(_draft.copyWith(triggersEnabledByDefault: v)),
        ),
        SwitchListTile(
          title: Text('机器人遇异常立即停止任务', style: TextStyle(color: palette.ink)),
          value: _draft.stopRobotOnError,
          onChanged: (v) => _update(_draft.copyWith(stopRobotOnError: v)),
        ),
        _sliderRow(
          label: '独立运行日志上限 (${_draft.logRetentionLimit} 条)',
          value: _draft.logRetentionLimit.toDouble(),
          min: 100,
          max: 2000,
          divisions: 19,
          palette: palette,
          onChanged: (v) =>
              _update(_draft.copyWith(logRetentionLimit: v.round())),
        ),
        _sliderRow(
          label: '单次自动触发命令上限 (${_draft.maxCommandsPerRun} 条)',
          value: _draft.maxCommandsPerRun.toDouble(),
          min: 4,
          max: 64,
          divisions: 15,
          palette: palette,
          onChanged: (v) =>
              _update(_draft.copyWith(maxCommandsPerRun: v.round())),
        ),
        _sliderRow(
          label: '多账号摘要刷新节流 (${_draft.multiAccountRefreshMs}ms)',
          value: _draft.multiAccountRefreshMs.toDouble(),
          min: 100,
          max: 1500,
          divisions: 14,
          palette: palette,
          onChanged: (v) =>
              _update(_draft.copyWith(multiAccountRefreshMs: v.round())),
        ),
      ],
    );
  }

  Widget _networkSection(MudChromePalette palette) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _groupTitle('默认连接与重连策略', palette),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('断线后自动重连', style: TextStyle(color: palette.ink)),
                value: _draft.autoReconnect,
                onChanged: (v) => _update(_draft.copyWith(autoReconnect: v)),
              ),
              _sliderRow(
                label: '自动重连间隔 (${_draft.reconnectDelaySec} 秒)',
                value: _draft.reconnectDelaySec.toDouble(),
                min: 2,
                max: 30,
                divisions: 14,
                palette: palette,
                onChanged: (v) =>
                    _update(_draft.copyWith(reconnectDelaySec: v.round())),
              ),
              const SizedBox(height: 6),
              _updateCard(palette),
              const SizedBox(height: 12),
              _groupTitle('随机端口远程网页访问', palette),
            ],
          ),
        ),
        Expanded(
          child: _MudRemoteAccessView(
            remote: widget.remote,
            palette: palette,
            actions: widget.actions,
          ),
        ),
      ],
    );
  }

  Widget _updateCard(MudChromePalette palette) {
    final info = _updateInfo;
    final status = info == null
        ? '尚未检查更新'
        : info.hasError
        ? '检查失败：${info.error}'
        : info.available
        ? '发现新版本 ${info.latestVersion}'
        : '当前版本 ${info.currentVersion} 已是最新版本';
    final updateSha256 = info?.sha256ForPlatform(
      android: defaultTargetPlatform == TargetPlatform.android,
    );
    final updateUrl = info?.urlForPlatform(
      android: defaultTargetPlatform == TargetPlatform.android,
    );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.sunken,
        border: Border.all(
          color: info?.available == true ? palette.secondary : palette.line,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            info?.available == true
                ? Icons.system_update_alt_outlined
                : Icons.cloud_download_outlined,
            size: 18,
            color: info?.available == true ? palette.secondary : palette.muted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '远程更新',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  status,
                  style: TextStyle(color: palette.muted, fontSize: 11.5),
                ),
                if (updateSha256 != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    'SHA-256：$updateSha256',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.muted,
                      fontFamily: 'monospace',
                      fontSize: 10,
                    ),
                  ),
                ],
                if (_downloadedUpdate != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    '已下载并校验：${_downloadedUpdate!.filePath}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.secondary,
                      fontFamily: 'monospace',
                      fontSize: 10,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Wrap(
            spacing: 5,
            children: [
              OutlinedButton(
                onPressed: _checkingUpdate ? null : _checkUpdate,
                child: Text(_checkingUpdate ? '检查中' : '检查更新'),
              ),
              if (info?.available == true &&
                  widget.actions.onDownloadUpdate != null)
                OutlinedButton(
                  onPressed: _downloadingUpdate ? null : _downloadUpdate,
                  child: Text(_downloadingUpdate ? '下载中' : '下载更新'),
                ),
              if (updateUrl != null)
                OutlinedButton(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: updateUrl.toString()),
                    );
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('已复制更新下载地址')));
                  },
                  child: const Text('复制下载地址'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _checkUpdate() async {
    final check = widget.actions.onCheckUpdate;
    if (check == null || _checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final result = await check();
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _updateInfo = result;
    });
  }

  Future<void> _downloadUpdate() async {
    final info = _updateInfo;
    final download = widget.actions.onDownloadUpdate;
    if (info == null ||
        !info.available ||
        download == null ||
        _downloadingUpdate) {
      return;
    }
    setState(() {
      _downloadingUpdate = true;
      _downloadedUpdate = null;
    });
    final result = await download(info);
    if (!mounted) return;
    setState(() {
      _downloadingUpdate = false;
      _downloadedUpdate = result;
    });
    if (result == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('更新文件下载失败，请查看远程更新状态')));
      return;
    }
    await Clipboard.setData(ClipboardData(text: result.filePath));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('更新文件已下载并校验，路径已复制：${result.filePath}')),
    );
  }

  Widget _groupTitle(String text, MudChromePalette palette) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: palette.accent,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required MudChromePalette palette,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: palette.ink, fontSize: 12.5)),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: palette.accent,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _ShortcutHintRow extends StatelessWidget {
  const _ShortcutHintRow(this.keys, this.desc);

  final String keys;
  final String desc;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(
              keys,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(child: Text(desc, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }
}
