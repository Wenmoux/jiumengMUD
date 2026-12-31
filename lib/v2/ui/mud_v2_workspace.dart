/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudUiSettings、MudSessionRuntimeView 与 MudWorkspaceActions。
 * [OUTPUT]: 旧梦 V2 统一工作区入口（旧梦原生三卷/竖屏工作台、LS/ZMUD 终端模式、通用工作台、功能中心与设置中心）。
 * [POS]: V2 界面框架组合根；主题、工作台、终端、子页面与设置中心均共享同一套快照与设计令牌。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';

import '../diagnostics.dart';
import '../account_store.dart';
import '../events.dart';
import '../protocol.dart';
import '../profile_json.dart';
import '../replay.dart';
import '../session.dart';
import '../update.dart';
import 'mud_ansi_text.dart';
import 'mud_dialogs.dart';
import 'mud_runtime_tracker.dart';
import 'mud_ui_models.dart';
import 'mud_v2_actions.dart';

export 'mud_ansi_text.dart';
export 'mud_dialogs.dart';
export 'mud_preferences.dart';
export 'mud_runtime_tracker.dart';
export 'mud_ui_models.dart';
export 'mud_v2_actions.dart';

part 'mud_chrome.dart';
part 'mud_toolbar.dart';
part 'mud_left_panels.dart';
part 'mud_terminal.dart';
part 'mud_panels.dart';
part 'mud_jiumeng_workbench.dart';
part 'mud_jiumeng_character.dart';
part 'mud_jiumeng_commands.dart';
part 'mud_xianlv_tools.dart';
part 'mud_jiumeng_chat.dart';
part 'mud_character_folio.dart';
part 'mud_stage_overlay.dart';
part 'mud_subpages.dart';
part 'mud_function_center.dart';
part 'mud_settings_center.dart';
part 'mud_realm_portal.dart';
part 'mud_character_entry.dart';
part 'mud_entry_visuals.dart';

class MudV2Workspace extends StatefulWidget {
  const MudV2Workspace({
    super.key,
    required this.snapshot,
    this.profile,
    this.profiles = const [],
    this.phase = MudSessionPhase.idle,
    this.mode = MudViewMode.jiumeng,
    this.theme = MudTerminalTheme.jiumeng,
    this.settings = const MudUiSettings(),
    this.runtime = const MudSessionRuntimeView(),
    this.diagnostics = const [],
    this.remote = const MudRemoteUiSnapshot(),
    this.update,
    this.actions = const MudWorkspaceActions(),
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
  final List<MudServerProfile> profiles;
  final MudSessionPhase phase;
  final MudViewMode mode;
  final MudTerminalTheme theme;
  final MudUiSettings settings;
  final MudSessionRuntimeView runtime;
  final List<MudProtocolDiagnostic> diagnostics;
  final MudRemoteUiSnapshot remote;
  final MudUpdateInfo? update;
  final MudWorkspaceActions actions;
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
  State<MudV2Workspace> createState() => _MudV2WorkspaceState();
}

class _MudV2WorkspaceState extends State<MudV2Workspace> {
  bool _splitView = false;
  _StagePanelRequest? _stagePanel;
  bool _stageExpanded = false;
  bool _folioOpen = false;
  final _functionCenterRevision = ValueNotifier<int>(0);
  final _xianlvTools = MudXianlvToolsController();
  Timer? _functionCenterRefreshTimer;

  @override
  void dispose() {
    _functionCenterRefreshTimer?.cancel();
    _xianlvTools.dispose();
    _functionCenterRevision.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MudV2Workspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_functionCenterInputsChanged(oldWidget, widget)) {
      _scheduleFunctionCenterRefresh();
    }
    if (oldWidget.mode != widget.mode && _stagePanel != null) {
      _stagePanel = null;
      _stageExpanded = false;
    }
  }

  bool _functionCenterInputsChanged(
    MudV2Workspace oldWidget,
    MudV2Workspace nextWidget,
  ) {
    if (oldWidget.sessions.length != nextWidget.sessions.length ||
        oldWidget.diagnostics.length != nextWidget.diagnostics.length) {
      return true;
    }
    return _functionCenterRuntimeSignature(oldWidget.runtime) !=
        _functionCenterRuntimeSignature(nextWidget.runtime);
  }

  String _functionCenterRuntimeSignature(MudSessionRuntimeView? runtime) {
    if (runtime == null) return '';
    final robots = runtime.robots
        .map(
          (robot) =>
              '${robot.id}:${robot.status.name}:${robot.currentStageIndex}:${robot.runCount}:${robot.lastCommand}:${robot.lastError ?? ''}',
        )
        .join('|');
    final plugins = runtime.plugins
        .map(
          (plugin) =>
              '${plugin.definition.id}:${plugin.status.name}:${plugin.lastError ?? ''}',
        )
        .join('|');
    final variables = runtime.variables
        .map((variable) => '${variable.key}:${variable.value}:${variable.type}')
        .join('|');
    final lastLog = runtime.logs.isEmpty ? '' : runtime.logs.last.id;
    return '$robots\u0000$plugins\u0000$variables\u0000${runtime.logs.length}\u0000$lastLog';
  }

  void _scheduleFunctionCenterRefresh() {
    if (_functionCenterRefreshTimer != null) return;
    _functionCenterRefreshTimer = Timer(const Duration(milliseconds: 350), () {
      _functionCenterRefreshTimer = null;
      if (mounted) _functionCenterRevision.value++;
    });
  }

  void _openFolio() {
    setState(() {
      _stagePanel = null;
      _folioOpen = true;
    });
  }

  void _closeFolio() {
    if (!_folioOpen) return;
    setState(() => _folioOpen = false);
  }

  void _openStagePanel(_StagePanelRequest req) {
    setState(() {
      if (_stagePanel?.kind == req.kind &&
          _stagePanel?.title == req.title &&
          req.kind != _StagePanelKind.attributes &&
          req.kind != _StagePanelKind.entity) {
        _stagePanel = null;
        _stageExpanded = false;
      } else {
        _stagePanel = req;
        _stageExpanded = false;
      }
    });
  }

  void _closeStagePanel() {
    if (_stagePanel == null) return;
    setState(() {
      _stagePanel = null;
      _stageExpanded = false;
    });
  }

  void _dispatchCommand(String raw) {
    unawaited(_dispatchCommandAsync(raw));
  }

  Future<void> _dispatchCommandAsync(String raw) async {
    final configured = _configuredCommand(raw);
    final action = _commandAction(raw);
    if (action != null && action.startsWith('xianlv_')) {
      await _xianlvTools.handle(
        context: context,
        palette: MudChromePalette.from(context, widget.theme),
        action: action,
        snapshot: widget.snapshot,
        profile: widget.profile,
        onCommand: _dispatchCommand,
      );
      return;
    }
    if (configured?.opensInteraction == true) {
      final commands = await showMudCommandInteractionDialog(
        context,
        palette: MudChromePalette.from(context, widget.theme),
        command: configured!,
        snapshot: widget.snapshot,
      );
      for (final item in commands) {
        if (item.command.trim().isNotEmpty) _dispatchCommand(item.command);
      }
      return;
    }
    if (configured?.localOnly != true) widget.onCommand?.call(raw);
    switch (action) {
      case 'open_attributes':
        _openAttributes();
      case 'open_inventory':
        _openInventory();
      case 'open_chat':
        _openChatPage();
      case 'open_map':
        _openMapPage();
      case 'clear_terminal':
        widget.actions.onClearTerminal?.call();
      case 'open_plugins':
        _openFunctionCenter(
          context,
          MudChromePalette.from(context, widget.theme),
          MudFunctionSection.plugins,
        );
      case 'open_triggers':
        _openFunctionCenter(
          context,
          MudChromePalette.from(context, widget.theme),
          MudFunctionSection.triggers,
        );
      case 'open_aliases':
        _openFunctionCenter(
          context,
          MudChromePalette.from(context, widget.theme),
          MudFunctionSection.aliases,
        );
      case 'open_timers':
        _openFunctionCenter(
          context,
          MudChromePalette.from(context, widget.theme),
          MudFunctionSection.timers,
        );
      case 'open_robots':
        _openFunctionCenter(
          context,
          MudChromePalette.from(context, widget.theme),
          MudFunctionSection.robots,
        );
      case 'open_report':
        _openFunctionCenter(
          context,
          MudChromePalette.from(context, widget.theme),
          MudFunctionSection.report,
        );
      case _:
        return;
    }
  }

  MudCommand? _configuredCommand(String raw) {
    final command = raw.trim();
    if (command.isEmpty) return null;
    final configured = <MudCommand>[
      ...?widget.profile?.commands,
      ...?widget.profile?.workbench.topActions,
      ...widget.snapshot.quickCommands,
      for (final popup in widget.snapshot.popups) ...popup.actions,
      ...widget.settings.customCommands,
    ];
    for (final item in configured) {
      if (item.command.trim() == command) return item;
    }
    return null;
  }

  String? _commandAction(String raw) {
    final command = raw.trim();
    if (command.isEmpty) return null;
    final configured = <MudCommand>[
      ...?widget.profile?.commands,
      ...?widget.profile?.workbench.topActions,
      ...widget.snapshot.quickCommands,
      for (final popup in widget.snapshot.popups) ...popup.actions,
      ...widget.settings.customCommands,
    ];
    for (final item in configured) {
      if (item.command.trim() != command) continue;
      if (item.action != null) return item.action;
      break;
    }
    return switch (command.toLowerCase()) {
      'hp' || 'score' || 'score1' || 'equip' || 'eq' => 'open_attributes',
      'inventory' || 'i' || 'inv' => 'open_inventory',
      'map' => 'open_map',
      _ => null,
    };
  }

  void _openFunctionCenter(
    BuildContext context,
    MudChromePalette palette,
    MudFunctionSection initialSection,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => ValueListenableBuilder<int>(
          valueListenable: _functionCenterRevision,
          builder: (ctx, _, _) => _MudFunctionCenterPage(
            initialSection: initialSection,
            palette: palette,
            snapshot: widget.snapshot,
            profile: widget.profile,
            profiles: widget.profiles,
            sessions: widget.sessions,
            runtime: widget.runtime,
            diagnostics: widget.diagnostics,
            actions: widget.actions,
            onCommand: widget.onCommand,
          ),
        ),
      ),
    );
  }

  void _openSettings(BuildContext context, MudChromePalette palette) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => _MudSettingsCenterPage(
          settings: widget.settings,
          theme: widget.theme,
          mode: widget.mode,
          palette: palette,
          remote: widget.remote,
          update: widget.update,
          actions: widget.actions,
          onThemeChanged: widget.onThemeChanged,
          onModeChanged: widget.onModeChanged,
        ),
      ),
    );
  }

  void _openProfiles(BuildContext context, MudChromePalette palette) {
    if (widget.profiles.isEmpty && widget.onOpenProfiles != null) {
      widget.onOpenProfiles!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => _ModalPageScaffold(
          palette: palette,
          title: '区服选择与配置',
          subtitle: '所有区服通过 JSON 配置包进入统一会话模型',
          icon: Icons.dns_outlined,
          body: _MudProfilesView(
            profiles: widget.profiles,
            activeProfileId: widget.profile?.id,
            palette: palette,
            actions: widget.actions,
            onClose: () => Navigator.of(ctx).pop(),
          ),
        ),
      ),
    );
  }

  void _openSessions(BuildContext context, MudChromePalette palette) {
    if (widget.actions.onSelectSession == null &&
        widget.onOpenSessions != null) {
      widget.onOpenSessions!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => _ModalPageScaffold(
          palette: palette,
          title: '多账号会话管理',
          subtitle: '切换、重连、观察副号状态，各会话独立运行不互相阻塞',
          icon: Icons.layers_outlined,
          body: _MudSessionsView(
            sessions: widget.sessions,
            palette: palette,
            actions: widget.actions,
            onOpenProfiles: () {
              Navigator.of(ctx).pop();
              _openProfiles(context, palette);
            },
            onClose: () => Navigator.of(ctx).pop(),
          ),
        ),
      ),
    );
  }

  void _openRemote(BuildContext context, MudChromePalette palette) {
    if (widget.actions.onStartRemote == null && widget.onOpenRemote != null) {
      widget.onOpenRemote!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => _ModalPageScaffold(
          palette: palette,
          title: '远程网页访问',
          subtitle: '随机端口与令牌鉴权，支持终端与宽屏旧梦工作台',
          icon: Icons.public,
          body: _MudRemoteAccessView(
            remote: widget.remote,
            palette: palette,
            actions: widget.actions,
          ),
        ),
      ),
    );
  }

  void _openAttributes({String? initialTab}) {
    final wb = widget.profile?.workbench ?? const MudWorkbenchDefinition();
    final name =
        widget.snapshot.attributes[wb.playerNameKey] ??
        widget.snapshot.attributes['姓名'] ??
        '行者';
    _openStagePanel(
      _StagePanelRequest(
        kind: _StagePanelKind.attributes,
        title: '人物属性 · $name',
        initialTab: initialTab,
        preferredWidth: 660,
      ),
    );
  }

  void _openInventory() {
    _openStagePanel(
      const _StagePanelRequest(
        kind: _StagePanelKind.inventory,
        title: '行囊背包',
        preferredWidth: 720,
      ),
    );
  }

  void _openChatPage() {
    _openStagePanel(
      const _StagePanelRequest(
        kind: _StagePanelKind.chat,
        title: '江湖传音',
        preferredWidth: 600,
      ),
    );
  }

  void _openMapPage() {
    _openStagePanel(
      const _StagePanelRequest(
        kind: _StagePanelKind.map,
        title: '舆图与 GPS 导航',
        preferredWidth: 760,
      ),
    );
  }

  void _openEntity(MudRoomEntity entity) {
    _openStagePanel(
      _StagePanelRequest(
        kind: _StagePanelKind.entity,
        title: entity.name,
        entity: entity,
        preferredWidth: 380,
        compactForm: true,
      ),
    );
  }

  void _openPortraitCommand() {
    _openStagePanel(
      const _StagePanelRequest(
        kind: _StagePanelKind.command,
        title: '输入江湖指令',
        preferredWidth: 420,
        compactForm: true,
      ),
    );
  }

  void _stopAllRobots() {
    for (final robot in widget.runtime.robots) {
      if (robot.status == MudRobotStatus.running ||
          robot.status == MudRobotStatus.paused) {
        widget.actions.onStopRobot?.call(robot.id);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.profile?.layout ?? const MudLayoutDefinition();
    final palette = MudChromePalette.from(context, widget.theme);
    return ColoredBox(
      color: palette.shell,
      child: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, outerBounds) {
              final isMobilePortraitJiumeng =
                  widget.mode == MudViewMode.jiumeng &&
                  (outerBounds.maxWidth < 680 ||
                      (outerBounds.maxHeight > outerBounds.maxWidth * 1.15 &&
                          outerBounds.maxWidth < 820));
              return Column(
                children: [
                  // 手机竖屏旧梦工作台直接采用原版顶部传音条+底栏「设置」，不叠额外顶栏占用阅读高度
                  if (!isMobilePortraitJiumeng)
                    _WorkspaceToolbar(
                      profile: widget.profile,
                      phase: widget.phase,
                      mode: widget.mode,
                      theme: widget.theme,
                      error: widget.error,
                      sessions: widget.sessions,
                      palette: palette,
                      runtime: widget.runtime,
                      remoteRunning: widget.remote.running,
                      splitView: _splitView && widget.sessions.length > 1,
                      onConnect: widget.onConnect,
                      onDisconnect: widget.onDisconnect,
                      onModeChanged: widget.onModeChanged,
                      onThemeChanged: widget.onThemeChanged,
                      onToggleSplit: () =>
                          setState(() => _splitView = !_splitView),
                      onSelectSession: widget.actions.onSelectSession,
                      onCloseSession: widget.actions.onCloseSession,
                      onNewSession: () => _openProfiles(context, palette),
                      onOpenFunctionCenter: (sec) =>
                          _openFunctionCenter(context, palette, sec),
                      onOpenProfiles: () => _openProfiles(context, palette),
                      onOpenSessions: () => _openSessions(context, palette),
                      onOpenRemote: () => _openRemote(context, palette),
                      onOpenSettings: () => _openSettings(context, palette),
                      onShowError: widget.error == null
                          ? null
                          : () => showMudErrorDialog(
                              context,
                              palette: palette,
                              title: '会话错误提示',
                              message: widget.error!,
                              onRetry: widget.onConnect,
                              onOpenConfig: () =>
                                  _openProfiles(context, palette),
                              onStopTask: widget.runtime.activeRobotCount > 0
                                  ? _stopAllRobots
                                  : null,
                            ),
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final mainContent = _buildWorkspaceBody(
                          context,
                          constraints,
                          layout,
                          palette,
                        );
                        final showSplit =
                            _splitView &&
                            widget.sessions.length > 1 &&
                            constraints.maxWidth >= 980;
                        if (!showSplit) return mainContent;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 7, child: mainContent),
                            Expanded(
                              flex: 3,
                              child: _SecondaryWatchRail(
                                sessions: widget.sessions,
                                palette: palette,
                                actions: widget.actions,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
          if (_folioOpen)
            _CharacterFolioOverlay(
              snapshot: widget.snapshot,
              profile: widget.profile,
              palette: palette,
              inCombat: widget.runtime.inCombat,
              onClose: _closeFolio,
              onCommand: widget.onCommand,
            ),
        ],
      ),
    );
  }

  Widget _buildWorkspaceBody(
    BuildContext context,
    BoxConstraints constraints,
    MudLayoutDefinition layout,
    MudChromePalette palette,
  ) {
    if (widget.mode == MudViewMode.jiumeng) {
      return _JiumengWorkbench(
        snapshot: widget.snapshot,
        profile: widget.profile,
        phase: widget.phase,
        palette: palette,
        settings: widget.settings,
        runtime: widget.runtime,
        actions: widget.actions,
        sessions: widget.sessions,
        stagePanel: _stagePanel,
        stageExpanded: _stageExpanded,
        onCloseStagePanel: _closeStagePanel,
        onToggleStageExpand: () =>
            setState(() => _stageExpanded = !_stageExpanded),
        onOpenFolio: _openFolio,
        onOpenEntity: _openEntity,
        onOpenPortraitCommand: _openPortraitCommand,
        onCommand: _dispatchCommand,
        onConnect: widget.onConnect,
        onDisconnect: widget.onDisconnect,
        onSwitchToTerminal: widget.onModeChanged == null
            ? null
            : () => widget.onModeChanged!(MudViewMode.terminal),
        onOpenAttributes: _openFolio,
        onOpenInventory: _openInventory,
        onOpenChat: _openChatPage,
        onOpenMap: _openMapPage,
        onOpenProfiles: () => _openProfiles(context, palette),
        onOpenSessions: () => _openSessions(context, palette),
        onOpenFunctionCenter: (sec) =>
            _openFunctionCenter(context, palette, sec),
        onOpenSettings: () => _openSettings(context, palette),
        onSettingsChanged: widget.actions.onSettingsChanged,
        onClearTerminal: widget.actions.onClearTerminal,
        onClearChat: widget.actions.onClearChat,
        onStopRobots: _stopAllRobots,
        onGpsStop: widget.actions.onGpsStop,
      );
    }

    final terminalWidget = _TerminalColumn(
      snapshot: widget.snapshot,
      profile: widget.profile,
      phase: widget.phase,
      theme: widget.theme,
      palette: palette,
      settings: widget.settings,
      runtime: widget.runtime,
      actions: widget.actions,
      stagePanel: _stagePanel,
      stageExpanded: _stageExpanded,
      onCloseStagePanel: _closeStagePanel,
      onToggleStageExpand: () =>
          setState(() => _stageExpanded = !_stageExpanded),
      onOpenFolio: _openFolio,
      showQuickCommands:
          layout.showQuickCommands && widget.settings.showQuickCommands,
      onCommand: _dispatchCommand,
      onClearTerminal: widget.actions.onClearTerminal,
      onOpenFunctionCenter: (sec) => _openFunctionCenter(context, palette, sec),
      onOpenMap: _openMapPage,
      onOpenInventory: _openInventory,
      onOpenAttributes: () => _openAttributes(),
      onStopRobots: _stopAllRobots,
    );

    return _P3WorkbenchFrame(
      snapshot: widget.snapshot,
      profile: widget.profile,
      layout: layout,
      palette: palette,
      settings: widget.settings,
      runtime: widget.runtime,
      onCommand: widget.onCommand,
      onOpenMap: _openMapPage,
      onGpsStop: widget.actions.onGpsStop,
      child: terminalWidget,
    );
  }
}

/// 终端模式与通用模式共用的 P3 工作台外壳。
///
/// 中央内容由模式决定，外围栏位始终保持同一套结构。这样 ANSI、GBK、UTF-8、
/// ZJ 和 GMCP 只需要向 MudSnapshot 提供统一数据，界面不会再因协议类型改变尺寸。
class _P3WorkbenchFrame extends StatelessWidget {
  const _P3WorkbenchFrame({
    required this.snapshot,
    required this.profile,
    required this.layout,
    required this.palette,
    required this.settings,
    required this.runtime,
    required this.child,
    this.onCommand,
    this.onOpenMap,
    this.onGpsStop,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudLayoutDefinition layout;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final MudSessionRuntimeView runtime;
  final Widget child;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenMap;
  final VoidCallback? onGpsStop;

  double _leftWidth() {
    final configured = settings.leftRailWidth > 0
        ? settings.leftRailWidth
        : layout.leftPanelWidth.toDouble();
    return configured.clamp(200.0, 340.0);
  }

  double _rightWidth() {
    final configured = settings.rightRailWidth > 0
        ? settings.rightRailWidth
        : layout.rightPanelWidth.toDouble();
    return configured.clamp(244.0, 400.0);
  }

  @override
  Widget build(BuildContext context) {
    final gap = settings.panelGap;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 780) {
          return _buildPortrait(gap);
        }
        final showLeft = layout.showLeftPanel && constraints.maxWidth >= 1060;
        final rightWidth = _rightWidth();
        return Padding(
          padding: EdgeInsets.all(gap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showLeft) ...[
                SizedBox(
                  width: _leftWidth(),
                  child: _LeftPanels(
                    snapshot: snapshot,
                    profile: profile,
                    palette: palette,
                    onCommand: onCommand,
                  ),
                ),
                SizedBox(width: gap),
              ],
              Expanded(child: child),
              if (layout.showRightPanel) ...[
                SizedBox(width: gap),
                SizedBox(
                  width: rightWidth,
                  child: _P3RightRail(
                    snapshot: snapshot,
                    profile: profile,
                    layout: layout,
                    palette: palette,
                    settings: settings,
                    runtime: runtime,
                    onCommand: onCommand,
                    onOpenMap: onOpenMap,
                    onGpsStop: onGpsStop,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildPortrait(double gap) {
    return Padding(
      padding: EdgeInsets.all(gap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: child),
          if (layout.showRightPanel) ...[
            SizedBox(height: gap),
            SizedBox(
              height: 300,
              child: _P3RightRail(
                snapshot: snapshot,
                profile: profile,
                layout: layout,
                palette: palette,
                settings: settings,
                runtime: runtime,
                onCommand: onCommand,
                onOpenMap: onOpenMap,
                onGpsStop: onGpsStop,
                compact: true,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _P3RightRail extends StatelessWidget {
  const _P3RightRail({
    required this.snapshot,
    required this.profile,
    required this.layout,
    required this.palette,
    required this.settings,
    required this.runtime,
    this.onCommand,
    this.onOpenMap,
    this.onGpsStop,
    this.compact = false,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudLayoutDefinition layout;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final MudSessionRuntimeView runtime;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenMap;
  final VoidCallback? onGpsStop;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final gap = settings.panelGap;
    final mapHeight = compact ? 132.0 : 178.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _SidePanels(
            snapshot: snapshot,
            profile: profile,
            layout: layout,
            palette: palette,
            onCommand: onCommand,
          ),
        ),
        SizedBox(height: gap),
        SizedBox(
          height: mapHeight,
          child: _NativeMiniMap(
            room: snapshot.room,
            profile: profile,
            palette: palette,
            gps: runtime.gps,
            compact: compact,
            onCommand: onCommand,
            onOpenMap: onOpenMap,
            onGpsStop: onGpsStop,
          ),
        ),
      ],
    );
  }
}
