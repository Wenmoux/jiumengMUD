/*
 * [INPUT]: MudSnapshot、MudServerProfile 与当前会话状态。
 * [OUTPUT]: 统一 MUD 工作区，提供终端、快捷命令、右侧面板和底部输入。
 * [POS]: V2 应用的工作区入口。主题、终端和面板实现位于同一 Dart library 的 part 文件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'package:flutter/material.dart';

import '../events.dart';
import '../protocol.dart';
import '../session.dart';

part 'mud_chrome.dart';
part 'mud_left_panels.dart';
part 'mud_terminal.dart';
part 'mud_panels.dart';
part 'mud_jiumeng_workbench.dart';
part 'mud_jiumeng_character.dart';
part 'mud_jiumeng_commands.dart';
part 'mud_jiumeng_chat.dart';

class MudV2Workspace extends StatelessWidget {
  const MudV2Workspace({
    super.key,
    required this.snapshot,
    this.profile,
    this.phase = MudSessionPhase.idle,
    this.mode = MudViewMode.workbench,
    this.theme = MudTerminalTheme.jiumeng,
    this.error,
    this.sessions = const [],
    this.onCommand,
    this.onConnect,
    this.onDisconnect,
    this.onModeChanged,
    this.onThemeChanged,
    this.onOpenPlugins,
    this.onOpenProfiles,
    this.onOpenSessions,
    this.onOpenRemote,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudViewMode mode;
  final MudTerminalTheme theme;
  final String? error;
  final List<MudWorkspaceSession> sessions;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onConnect;
  final VoidCallback? onDisconnect;
  final ValueChanged<MudViewMode>? onModeChanged;
  final ValueChanged<MudTerminalTheme>? onThemeChanged;
  final VoidCallback? onOpenPlugins;
  final VoidCallback? onOpenProfiles;
  final VoidCallback? onOpenSessions;
  final VoidCallback? onOpenRemote;

  @override
  Widget build(BuildContext context) {
    final layout = profile?.layout ?? const MudLayoutDefinition();
    final palette = _MudChromePalette.from(context, theme);
    return ColoredBox(
      color: palette.shell,
      child: Column(
        children: [
          _WorkspaceToolbar(
            profile: profile,
            phase: phase,
            mode: mode,
            theme: theme,
            error: error,
            sessions: sessions,
            palette: palette,
            onConnect: onConnect,
            onDisconnect: onDisconnect,
            onModeChanged: onModeChanged,
            onThemeChanged: onThemeChanged,
            onOpenPlugins: onOpenPlugins,
            onOpenProfiles: onOpenProfiles,
            onOpenSessions: onOpenSessions,
            onOpenRemote: onOpenRemote,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (mode == MudViewMode.jiumeng) {
                  return _JiumengWorkbench(
                    snapshot: snapshot,
                    profile: profile,
                    palette: palette,
                    onCommand: onCommand,
                  );
                }
                final showPanels = mode == MudViewMode.workbench;
                if (!showPanels) {
                  return _TerminalColumn(
                    snapshot: snapshot,
                    profile: profile,
                    theme: theme,
                    palette: palette,
                    showQuickCommands: layout.showQuickCommands,
                    onCommand: onCommand,
                  );
                }
                final wideWorkbench =
                    constraints.maxWidth >=
                    1040 +
                        (layout.showLeftPanel ? layout.leftPanelWidth : 0) +
                        (layout.showRightPanel ? layout.rightPanelWidth : 0);
                if (!wideWorkbench && constraints.maxWidth < 820) {
                  return Column(
                    children: [
                      Expanded(
                        child: _TerminalColumn(
                          snapshot: snapshot,
                          profile: profile,
                          theme: theme,
                          palette: palette,
                          showQuickCommands: layout.showQuickCommands,
                          onCommand: onCommand,
                        ),
                      ),
                      SizedBox(
                        height: 270,
                        child: _SidePanels(
                          snapshot: snapshot,
                          profile: profile,
                          layout: layout,
                          palette: palette,
                          onCommand: onCommand,
                        ),
                      ),
                    ],
                  );
                }
                if (!wideWorkbench) {
                  return Row(
                    children: [
                      Expanded(
                        child: _TerminalColumn(
                          snapshot: snapshot,
                          profile: profile,
                          theme: theme,
                          palette: palette,
                          showQuickCommands: layout.showQuickCommands,
                          onCommand: onCommand,
                        ),
                      ),
                      if (layout.showRightPanel)
                        SizedBox(
                          width: layout.rightPanelWidth.toDouble(),
                          child: _SidePanels(
                            snapshot: snapshot,
                            profile: profile,
                            layout: layout,
                            palette: palette,
                            onCommand: onCommand,
                          ),
                        ),
                    ],
                  );
                }
                return Row(
                  children: [
                    if (layout.showLeftPanel)
                      SizedBox(
                        width: layout.leftPanelWidth.toDouble(),
                        child: _LeftPanels(
                          snapshot: snapshot,
                          profile: profile,
                          palette: palette,
                          onCommand: onCommand,
                        ),
                      ),
                    Expanded(
                      child: _TerminalColumn(
                        snapshot: snapshot,
                        profile: profile,
                        theme: theme,
                        palette: palette,
                        showQuickCommands: layout.showQuickCommands,
                        onCommand: onCommand,
                      ),
                    ),
                    if (layout.showRightPanel)
                      SizedBox(
                        width: layout.rightPanelWidth.toDouble(),
                        child: _SidePanels(
                          snapshot: snapshot,
                          profile: profile,
                          layout: layout,
                          palette: palette,
                          onCommand: onCommand,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class MudWorkspaceSession {
  const MudWorkspaceSession({
    required this.id,
    required this.name,
    required this.phase,
    this.active = false,
  });

  final String id;
  final String name;
  final MudSessionPhase phase;
  final bool active;
}

class _WorkspaceToolbar extends StatelessWidget {
  const _WorkspaceToolbar({
    required this.profile,
    required this.phase,
    required this.mode,
    required this.theme,
    required this.sessions,
    required this.palette,
    this.error,
    this.onConnect,
    this.onDisconnect,
    this.onModeChanged,
    this.onThemeChanged,
    this.onOpenPlugins,
    this.onOpenProfiles,
    this.onOpenSessions,
    this.onOpenRemote,
  });

  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudViewMode mode;
  final MudTerminalTheme theme;
  final List<MudWorkspaceSession> sessions;
  final _MudChromePalette palette;
  final String? error;
  final VoidCallback? onConnect;
  final VoidCallback? onDisconnect;
  final ValueChanged<MudViewMode>? onModeChanged;
  final ValueChanged<MudTerminalTheme>? onThemeChanged;
  final VoidCallback? onOpenPlugins;
  final VoidCallback? onOpenProfiles;
  final VoidCallback? onOpenSessions;
  final VoidCallback? onOpenRemote;

  @override
  Widget build(BuildContext context) {
    final connected = phase == MudSessionPhase.connected;
    final busy =
        phase == MudSessionPhase.connecting || phase == MudSessionPhase.closing;
    return Material(
      color: palette.toolbar,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 5),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.accent,
                border: Border.all(color: palette.accent),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Text(
                '旧梦',
                style: TextStyle(
                  color: palette.toolbar,
                  fontFamily: 'serif',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '旧梦 MUD',
                    style: TextStyle(
                      color: palette.accent,
                      fontFamily: 'serif',
                      fontSize: 16,
                      letterSpacing: 1,
                    ),
                  ),
                  Text(
                    profile?.name ?? '选择区服',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            Icon(
              connected ? Icons.circle : Icons.circle_outlined,
              size: 11,
              color: connected ? palette.secondary : palette.muted,
            ),
            const SizedBox(width: 5),
            Text(
              connected
                  ? '已连接'
                  : phase == MudSessionPhase.connecting
                  ? '连接中'
                  : '未连接',
              style: TextStyle(color: palette.muted, fontSize: 11),
            ),
            if (error != null)
              Tooltip(
                message: error!,
                child: Semantics(
                  label: '查看连接错误',
                  child: Icon(Icons.error_outline, color: palette.accent),
                ),
              ),
            if (onOpenProfiles != null)
              IconButton(
                tooltip: '切换区服',
                onPressed: onOpenProfiles,
                icon: const Icon(Icons.storage_outlined),
              ),
            if (onOpenSessions != null)
              IconButton(
                tooltip: '切换会话',
                onPressed: onOpenSessions,
                icon: Badge(
                  isLabelVisible: sessions.length > 1,
                  label: Text('${sessions.length}'),
                  child: const Icon(Icons.layers_outlined),
                ),
              ),
            if (onOpenRemote != null)
              IconButton(
                tooltip: '开启远程',
                onPressed: onOpenRemote,
                icon: const Icon(Icons.public),
              ),
            if (onOpenPlugins != null)
              IconButton(
                tooltip: '打开自动化',
                onPressed: onOpenPlugins,
                icon: const Icon(Icons.extension_outlined),
              ),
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
              icon: const Icon(Icons.palette_outlined),
            ),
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
                  value: MudViewMode.workbench,
                  child: Text('通用工作台'),
                ),
                PopupMenuItem(
                  value: MudViewMode.terminal,
                  child: Text('纯终端模式'),
                ),
              ],
              icon: const Icon(Icons.view_quilt_outlined),
            ),
            const SizedBox(width: 4),
            if (connected)
              OutlinedButton.icon(
                onPressed: busy ? null : onDisconnect,
                icon: const Icon(Icons.link_off, size: 18),
                label: Text(phase == MudSessionPhase.closing ? '断开中' : '断开'),
              )
            else
              FilledButton.icon(
                onPressed: busy || profile == null ? null : onConnect,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link, size: 18),
                label: Text(switch (phase) {
                  MudSessionPhase.connecting => '连接中',
                  MudSessionPhase.closing => '断开中',
                  _ => profile == null ? '选择区服' : '连接',
                }),
              ),
          ],
        ),
      ),
    );
  }
}
