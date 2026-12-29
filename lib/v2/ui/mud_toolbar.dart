/*
 * [INPUT]: 当前区服、多账号会话列表、连接阶段、显示模式、主题、远程与错误状态。
 * [OUTPUT]: 旧梦顶部品牌栏与多账号玉签条，宽屏展开完整工具按钮，窄屏自动折叠不溢出。
 * [POS]: 工作区顶部全局导航与会话控制层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _WorkspaceToolbar extends StatelessWidget {
  const _WorkspaceToolbar({
    required this.profile,
    required this.phase,
    required this.mode,
    required this.theme,
    required this.sessions,
    required this.palette,
    required this.runtime,
    required this.remoteRunning,
    required this.splitView,
    this.error,
    this.onConnect,
    this.onDisconnect,
    this.onModeChanged,
    this.onThemeChanged,
    this.onToggleSplit,
    this.onSelectSession,
    this.onCloseSession,
    this.onNewSession,
    this.onOpenFunctionCenter,
    this.onOpenProfiles,
    this.onOpenSessions,
    this.onOpenRemote,
    this.onOpenSettings,
    this.onShowError,
  });

  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudViewMode mode;
  final MudTerminalTheme theme;
  final List<MudWorkspaceSession> sessions;
  final MudChromePalette palette;
  final MudSessionRuntimeView runtime;
  final bool remoteRunning;
  final bool splitView;
  final String? error;
  final VoidCallback? onConnect;
  final VoidCallback? onDisconnect;
  final ValueChanged<MudViewMode>? onModeChanged;
  final ValueChanged<MudTerminalTheme>? onThemeChanged;
  final VoidCallback? onToggleSplit;
  final ValueChanged<String>? onSelectSession;
  final ValueChanged<String>? onCloseSession;
  final VoidCallback? onNewSession;
  final ValueChanged<MudFunctionSection>? onOpenFunctionCenter;
  final VoidCallback? onOpenProfiles;
  final VoidCallback? onOpenSessions;
  final VoidCallback? onOpenRemote;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onShowError;

  @override
  Widget build(BuildContext context) {
    final connected = phase == MudSessionPhase.connected;
    final busy =
        phase == MudSessionPhase.connecting || phase == MudSessionPhase.closing;
    final activeSession = sessions.cast<MudWorkspaceSession?>().firstWhere(
      (s) => s?.active == true,
      orElse: () => sessions.isEmpty ? null : sessions.first,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isMobile = width < 680;
        final isCompact = width < 960;

        return Material(
          color: palette.toolbar,
          child: Container(
            height: isMobile ? 44 : 42,
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 6 : 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: palette.line)),
            ),
            child: Row(
              children: [
                // 品牌方印
                Tooltip(
                  message: '旧梦 MUD V2',
                  child: Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.accentSoft,
                      border: Border.all(color: palette.accent, width: 1.2),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      '旧梦',
                      style: TextStyle(
                        color: palette.accent,
                        fontFamilyFallback: MudChromePalette.serifFallback,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                // 桌面端：多账号玉签条；窄屏：区服+角色紧凑摘要
                if (!isMobile && sessions.isNotEmpty)
                  Expanded(
                    child: Row(
                      children: [
                        if (!isCompact) ...[
                          Text(
                            '旧梦 MUD',
                            style: TextStyle(
                              color: palette.accent,
                              fontFamilyFallback:
                                  MudChromePalette.serifFallback,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final session in sessions)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: _AccountJadeTab(
                                      session: session,
                                      palette: palette,
                                      canClose: sessions.length > 1,
                                      onTap: () =>
                                          onSelectSession?.call(session.id),
                                      onClose: () =>
                                          onCloseSession?.call(session.id),
                                    ),
                                  ),
                                if (onNewSession != null ||
                                    onOpenProfiles != null)
                                  Tooltip(
                                    message: '新建会话 / 切换区服',
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(3),
                                      onTap: onNewSession ?? onOpenProfiles,
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: palette.sunken,
                                          border: Border.all(
                                            color: palette.line,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.add,
                                          size: 15,
                                          color: palette.muted,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Expanded(
                    child: InkWell(
                      onTap: onOpenProfiles,
                      borderRadius: BorderRadius.circular(3),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 3,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              profile?.name ?? '选择区服',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              activeSession != null &&
                                      activeSession.characterName.isNotEmpty
                                  ? activeSession.characterName
                                  : _phaseText(phase),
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
                    ),
                  ),
                const SizedBox(width: 6),
                // 连接状态（颜色 + 文字 + 图标三重语义）
                _ConnectionBadge(
                  phase: phase,
                  latencyMs: runtime.latencyMs,
                  busyLabel: runtime.busyLabel,
                  palette: palette,
                  compact: isMobile,
                ),
                if (error != null && error!.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: error!,
                    child: InkWell(
                      onTap: onShowError,
                      borderRadius: BorderRadius.circular(3),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.error_outline,
                          size: 17,
                          color: palette.danger,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                // 宽屏：模式切换分段按钮（玉签/工作台 <-> 终端）
                if (!isCompact && onModeChanged != null) ...[
                  _ModeSegmentedChip(
                    mode: mode,
                    palette: palette,
                    onChanged: onModeChanged!,
                  ),
                  const SizedBox(width: 4),
                ],
                if (!isCompact &&
                    sessions.length > 1 &&
                    onToggleSplit != null) ...[
                  _ToolbarPillButton(
                    icon: Icons.vertical_split_outlined,
                    label: '分屏',
                    active: splitView,
                    palette: palette,
                    tooltip: '主副号 7:3 分屏监看',
                    onTap: onToggleSplit!,
                  ),
                  const SizedBox(width: 4),
                ],
                if (!isMobile) ...[
                  if (onOpenFunctionCenter != null)
                    _ToolbarIconBtn(
                      tooltip: '功能中心（插件/触发器/机器人/GPS/战报）',
                      icon: Icons.dashboard_customize_outlined,
                      badgeCount:
                          runtime.activeRobotCount + runtime.activePluginCount,
                      palette: palette,
                      onPressed: () =>
                          onOpenFunctionCenter!(MudFunctionSection.plugins),
                    ),
                  if (onOpenProfiles != null)
                    _ToolbarIconBtn(
                      tooltip: '切换区服',
                      icon: Icons.dns_outlined,
                      palette: palette,
                      onPressed: onOpenProfiles!,
                    ),
                  if (onOpenSessions != null)
                    _ToolbarIconBtn(
                      tooltip: '切换会话',
                      icon: Icons.layers_outlined,
                      badgeCount: sessions.length > 1 ? sessions.length : 0,
                      palette: palette,
                      onPressed: onOpenSessions!,
                    ),
                  if (onOpenRemote != null)
                    _ToolbarIconBtn(
                      tooltip: remoteRunning ? '远程访问运行中' : '开启远程',
                      icon: Icons.public,
                      active: remoteRunning,
                      palette: palette,
                      onPressed: onOpenRemote!,
                    ),
                  if (onThemeChanged != null)
                    PopupMenuButton<MudTerminalTheme>(
                      tooltip: '终端外观',
                      initialValue: theme,
                      onSelected: onThemeChanged,
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: MudTerminalTheme.jiumeng,
                          child: Text('旧梦宣纸'),
                        ),
                        PopupMenuItem(
                          value: MudTerminalTheme.jiumengDark,
                          child: Text('旧梦黑金'),
                        ),
                        PopupMenuItem(
                          value: MudTerminalTheme.classic,
                          child: Text('经典终端'),
                        ),
                        PopupMenuItem(
                          value: MudTerminalTheme.clean,
                          child: Text('简洁终端'),
                        ),
                        PopupMenuItem(
                          value: MudTerminalTheme.compact,
                          child: Text('紧凑终端'),
                        ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.palette_outlined,
                          size: 18,
                          color: palette.muted,
                        ),
                      ),
                    ),
                  if (isCompact && onModeChanged != null)
                    PopupMenuButton<MudViewMode>(
                      tooltip: '显示模式',
                      initialValue: mode,
                      onSelected: onModeChanged,
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: MudViewMode.jiumeng,
                          child: Text('旧梦原生工作台'),
                        ),
                        PopupMenuItem(
                          value: MudViewMode.terminal,
                          child: Text('LS/ZMUD 终端模式'),
                        ),
                        PopupMenuItem(
                          value: MudViewMode.workbench,
                          child: Text('通用三栏工作台'),
                        ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.view_quilt_outlined,
                          size: 18,
                          color: palette.muted,
                        ),
                      ),
                    ),
                  // 旧梦原生工作台右卷已内置「机枢」即设置入口，避免顶栏重复出现设置齿轮；终端/通用模式保留
                  if (onOpenSettings != null && mode != MudViewMode.jiumeng)
                    _ToolbarIconBtn(
                      tooltip: '设置中心（机枢）',
                      icon: Icons.settings_outlined,
                      palette: palette,
                      onPressed: onOpenSettings!,
                    ),
                ] else ...[
                  // 手机端：模式快切 + 溢出菜单
                  if (onModeChanged != null)
                    _ToolbarIconBtn(
                      tooltip: mode == MudViewMode.terminal
                          ? '切换到旧梦工作台'
                          : '切换到终端模式',
                      icon: mode == MudViewMode.terminal
                          ? Icons.view_quilt_outlined
                          : Icons.terminal_outlined,
                      palette: palette,
                      onPressed: () => onModeChanged!(
                        mode == MudViewMode.terminal
                            ? MudViewMode.jiumeng
                            : MudViewMode.terminal,
                      ),
                    ),
                  PopupMenuButton<String>(
                    tooltip: '更多操作',
                    padding: EdgeInsets.zero,
                    onSelected: (value) {
                      switch (value) {
                        case 'profiles':
                          onOpenProfiles?.call();
                        case 'sessions':
                          onOpenSessions?.call();
                        case 'center':
                          onOpenFunctionCenter?.call(
                            MudFunctionSection.plugins,
                          );
                        case 'remote':
                          onOpenRemote?.call();
                        case 'settings':
                          onOpenSettings?.call();
                        case 'theme_jiumeng':
                          onThemeChanged?.call(MudTerminalTheme.jiumeng);
                        case 'theme_dark':
                          onThemeChanged?.call(MudTerminalTheme.jiumengDark);
                        case 'theme_classic':
                          onThemeChanged?.call(MudTerminalTheme.classic);
                        case 'mode_workbench':
                          onModeChanged?.call(MudViewMode.workbench);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'profiles',
                        child: Text('切换区服'),
                      ),
                      PopupMenuItem(
                        value: 'sessions',
                        child: Text('会话管理 (${sessions.length})'),
                      ),
                      const PopupMenuItem(
                        value: 'center',
                        child: Text('功能中心（插件/触发器/机器人）'),
                      ),
                      PopupMenuItem(
                        value: 'remote',
                        child: Text(remoteRunning ? '远程访问（运行中）' : '开启远程'),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'theme_jiumeng',
                        child: Text('主题：旧梦宣纸'),
                      ),
                      const PopupMenuItem(
                        value: 'theme_dark',
                        child: Text('主题：旧梦黑金'),
                      ),
                      const PopupMenuItem(
                        value: 'theme_classic',
                        child: Text('主题：经典终端'),
                      ),
                      const PopupMenuItem(
                        value: 'mode_workbench',
                        child: Text('显示：通用工作台'),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'settings',
                        child: Text('设置中心'),
                      ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.more_horiz,
                        size: 20,
                        color: palette.ink,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                // 主连接按钮
                if (connected)
                  OutlinedButton(
                    onPressed: busy ? null : onDisconnect,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.ink,
                      side: BorderSide(color: palette.lineStrong),
                      minimumSize: Size(isMobile ? 48 : 66, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    child: Text(
                      phase == MudSessionPhase.closing ? '断开中' : '断开',
                      style: const TextStyle(fontSize: 12),
                    ),
                  )
                else
                  FilledButton(
                    onPressed: busy || profile == null ? null : onConnect,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.accent,
                      foregroundColor: palette.toolbar,
                      minimumSize: Size(isMobile ? 52 : 68, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    child: Text(switch (phase) {
                      MudSessionPhase.connecting => '连接中',
                      MudSessionPhase.closing => '断开中',
                      _ => profile == null ? '选择区服' : '连接',
                    }, style: const TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AccountJadeTab extends StatelessWidget {
  const _AccountJadeTab({
    required this.session,
    required this.palette,
    required this.canClose,
    required this.onTap,
    required this.onClose,
  });

  final MudWorkspaceSession session;
  final MudChromePalette palette;
  final bool canClose;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final connected = session.phase == MudSessionPhase.connected;
    final dotColor = session.inCombat
        ? palette.danger
        : connected
        ? palette.secondary
        : palette.faint;
    return Tooltip(
      message:
          '${session.tabTitle} · ${_phaseText(session.phase)}'
          '${session.roomName.isNotEmpty ? ' · ${session.roomName}' : ''}'
          '${session.hpSummary.isNotEmpty ? ' · 气血 ${session.hpSummary}' : ''}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: session.active ? palette.terminal : palette.sunken,
            border: Border.all(
              color: session.active ? palette.accent : palette.line,
              width: session.active ? 1.2 : 1,
            ),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 118),
                child: Text(
                  session.tabTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: session.active ? palette.ink : palette.muted,
                    fontSize: 11.5,
                    fontWeight: session.active
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
              if (session.robotStatus == MudRobotStatus.running) ...[
                const SizedBox(width: 4),
                Icon(Icons.smart_toy_outlined, size: 12, color: palette.gold),
              ],
              if (canClose && session.active) ...[
                const SizedBox(width: 4),
                InkWell(
                  onTap: onClose,
                  child: Icon(Icons.close, size: 13, color: palette.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({
    required this.phase,
    required this.palette,
    required this.compact,
    this.latencyMs,
    this.busyLabel = '',
  });

  final MudSessionPhase phase;
  final MudChromePalette palette;
  final bool compact;
  final int? latencyMs;
  final String busyLabel;

  @override
  Widget build(BuildContext context) {
    final connected = phase == MudSessionPhase.connected;
    final failed = phase == MudSessionPhase.failed;
    final color = connected
        ? palette.secondary
        : failed
        ? palette.danger
        : palette.muted;
    final label = busyLabel.isNotEmpty && !compact
        ? busyLabel
        : _phaseText(phase);
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: connected
            ? palette.secondarySoft
            : failed
            ? palette.accentSoft
            : palette.sunken,
        border: Border.all(color: color.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            connected
                ? Icons.check_circle
                : failed
                ? Icons.error_outline
                : Icons.radio_button_unchecked,
            size: 11,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (!compact && connected && latencyMs != null) ...[
            const SizedBox(width: 4),
            Text(
              '${latencyMs}ms',
              style: TextStyle(
                color: palette.muted,
                fontFamily: 'monospace',
                fontSize: 10,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeSegmentedChip extends StatelessWidget {
  const _ModeSegmentedChip({
    required this.mode,
    required this.palette,
    required this.onChanged,
  });

  final MudViewMode mode;
  final MudChromePalette palette;
  final ValueChanged<MudViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget item(MudViewMode value, String label, IconData icon) {
      final active = mode == value;
      return Tooltip(
        message: '切换为$label（不断线、不清空终端）',
        child: InkWell(
          onTap: () => onChanged(value),
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: active ? palette.accentSoft : Colors.transparent,
              border: active
                  ? Border.all(color: palette.accent.withValues(alpha: 0.7))
                  : null,
              borderRadius: BorderRadius.circular(2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 13,
                  color: active ? palette.accent : palette.muted,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? palette.accent : palette.muted,
                    fontSize: 11,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        color: palette.sunken,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(MudViewMode.jiumeng, '工作台', Icons.view_column_outlined),
          item(MudViewMode.terminal, '终端', Icons.terminal_outlined),
          item(MudViewMode.workbench, '通用', Icons.view_sidebar_outlined),
        ],
      ),
    );
  }
}

class _ToolbarPillButton extends StatelessWidget {
  const _ToolbarPillButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.palette,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final MudChromePalette palette;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: active ? palette.accentSoft : palette.sunken,
            border: Border.all(color: active ? palette.accent : palette.line),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13,
                color: active ? palette.accent : palette.muted,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: active ? palette.accent : palette.ink,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarIconBtn extends StatelessWidget {
  const _ToolbarIconBtn({
    required this.tooltip,
    required this.icon,
    required this.palette,
    required this.onPressed,
    this.active = false,
    this.badgeCount = 0,
  });

  final String tooltip;
  final IconData icon;
  final MudChromePalette palette;
  final VoidCallback onPressed;
  final bool active;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    Widget iconWidget = Icon(
      icon,
      size: 18,
      color: active ? palette.secondary : palette.muted,
    );
    if (badgeCount > 0) {
      iconWidget = Badge(
        backgroundColor: palette.accent,
        label: Text('$badgeCount', style: const TextStyle(fontSize: 9)),
        child: iconWidget,
      );
    }
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(4),
        child: Padding(padding: const EdgeInsets.all(6), child: iconWidget),
      ),
    );
  }
}

String _phaseText(MudSessionPhase phase) => switch (phase) {
  MudSessionPhase.connected => '已连接',
  MudSessionPhase.connecting => '连接中',
  MudSessionPhase.closing => '断开中',
  MudSessionPhase.failed => '连接失败',
  MudSessionPhase.closed => '已断开',
  MudSessionPhase.idle => '未连接',
};
