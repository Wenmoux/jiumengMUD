/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudUiSettings、MudSessionRuntimeView 与工作区色板。
 * [OUTPUT]: 旧梦原生工作台（桌面端三卷+可拖拽分栏、平板端双卷、手机/竖屏经典游戏视图与功能坞）。
 * [POS]: V2 的非终端默认工作台，完整还原旧梦原有空间结构与交互路径。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _JiumengWorkbench extends StatefulWidget {
  const _JiumengWorkbench({
    required this.snapshot,
    required this.profile,
    required this.phase,
    required this.palette,
    required this.settings,
    required this.runtime,
    required this.actions,
    this.sessions = const [],
    this.stagePanel,
    this.stageExpanded = false,
    this.onCloseStagePanel,
    this.onToggleStageExpand,
    this.onOpenFolio,
    this.onOpenEntity,
    this.onOpenPortraitCommand,
    this.onCommand,
    this.onConnect,
    this.onDisconnect,
    this.onSwitchToTerminal,
    this.onOpenAttributes,
    this.onOpenInventory,
    this.onOpenChat,
    this.onOpenMap,
    this.onOpenProfiles,
    this.onOpenSessions,
    this.onOpenFunctionCenter,
    this.onOpenSettings,
    this.onSettingsChanged,
    this.onClearTerminal,
    this.onClearChat,
    this.onStopRobots,
    this.onGpsStop,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final MudSessionRuntimeView runtime;
  final MudWorkspaceActions actions;
  final List<MudWorkspaceSession> sessions;
  final _StagePanelRequest? stagePanel;
  final bool stageExpanded;
  final VoidCallback? onCloseStagePanel;
  final VoidCallback? onToggleStageExpand;
  final VoidCallback? onOpenFolio;
  final ValueChanged<MudRoomEntity>? onOpenEntity;
  final VoidCallback? onOpenPortraitCommand;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onConnect;
  final VoidCallback? onDisconnect;
  final VoidCallback? onSwitchToTerminal;
  final VoidCallback? onOpenAttributes;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenChat;
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenProfiles;
  final VoidCallback? onOpenSessions;
  final ValueChanged<MudFunctionSection>? onOpenFunctionCenter;
  final VoidCallback? onOpenSettings;
  final ValueChanged<MudUiSettings>? onSettingsChanged;
  final VoidCallback? onClearTerminal;
  final VoidCallback? onClearChat;
  final VoidCallback? onStopRobots;
  final VoidCallback? onGpsStop;

  @override
  State<_JiumengWorkbench> createState() => _JiumengWorkbenchState();
}

class _JiumengWorkbenchState extends State<_JiumengWorkbench> {
  double? _dragLeftWidth;
  double? _dragRightWidth;
  String? _mobileOpenCategory;

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final layout = widget.profile?.layout ?? const MudLayoutDefinition();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final isPortraitMobile =
            width < 680 || (height > width * 1.15 && width < 820);
        if (isPortraitMobile) {
          return _buildMobilePortrait(width, height);
        }
        if (width < 1060) {
          return _buildTabletTwoVolume(width);
        }
        final leftW =
            (_dragLeftWidth ??
                    (settings.leftRailWidth > 0
                        ? settings.leftRailWidth
                        : layout.leftPanelWidth.toDouble()))
                .clamp(200.0, 340.0);
        final rightW =
            (_dragRightWidth ??
                    (settings.rightRailWidth > 0
                        ? settings.rightRailWidth
                        : layout.rightPanelWidth.toDouble()))
                .clamp(244.0, 400.0);
        final gap = settings.panelGap;
        return Padding(
          padding: EdgeInsets.all(gap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (layout.showLeftPanel) ...[
                SizedBox(
                  width: leftW,
                  child: _NativeLeftRail(
                    snapshot: widget.snapshot,
                    profile: widget.profile,
                    phase: widget.phase,
                    palette: widget.palette,
                    settings: settings,
                    runtime: widget.runtime,
                    onCommand: widget.onCommand,
                    onOpenAttributes: widget.onOpenAttributes,
                    onOpenEntity: widget.onOpenEntity,
                    onSettingsChanged: widget.onSettingsChanged,
                  ),
                ),
                _RailDragHandle(
                  palette: widget.palette,
                  width: gap,
                  onDrag: (dx) {
                    setState(() {
                      _dragLeftWidth = (leftW + dx).clamp(200.0, 340.0);
                    });
                  },
                  onDragEnd: () {
                    if (_dragLeftWidth != null) {
                      widget.onSettingsChanged?.call(
                        settings.copyWith(leftRailWidth: _dragLeftWidth),
                      );
                    }
                  },
                ),
              ],
              Expanded(
                child: _NativeCenterColumn(
                  snapshot: widget.snapshot,
                  profile: widget.profile,
                  phase: widget.phase,
                  palette: widget.palette,
                  settings: settings,
                  runtime: widget.runtime,
                  actions: widget.actions,
                  stagePanel: widget.stagePanel,
                  stageExpanded: widget.stageExpanded,
                  onCloseStagePanel: widget.onCloseStagePanel,
                  onToggleStageExpand: widget.onToggleStageExpand,
                  onOpenFolio: widget.onOpenFolio,
                  showBottomInput: !layout.showLeftPanel,
                  onCommand: widget.onCommand,
                  onOpenMap: widget.onOpenMap,
                  onClearTerminal: widget.onClearTerminal,
                  onSettingsChanged: widget.onSettingsChanged,
                  onGpsStop: widget.onGpsStop,
                ),
              ),
              if (layout.showRightPanel && settings.showChat) ...[
                _RailDragHandle(
                  palette: widget.palette,
                  width: gap,
                  onDrag: (dx) {
                    setState(() {
                      _dragRightWidth = (rightW - dx).clamp(244.0, 400.0);
                    });
                  },
                  onDragEnd: () {
                    if (_dragRightWidth != null) {
                      widget.onSettingsChanged?.call(
                        settings.copyWith(rightRailWidth: _dragRightWidth),
                      );
                    }
                  },
                ),
                SizedBox(
                  width: rightW,
                  child: _NativeRightRail(
                    snapshot: widget.snapshot,
                    profile: widget.profile,
                    phase: widget.phase,
                    palette: widget.palette,
                    settings: settings,
                    onCommand: widget.onCommand,
                    onOpenInventory: widget.onOpenInventory,
                    onOpenMap: widget.onOpenMap,
                    onOpenChat: widget.onOpenChat,
                    onOpenSettings: widget.onOpenSettings,
                    onOpenFunctionCenter: widget.onOpenFunctionCenter,
                    onClearChat: widget.onClearChat,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildTabletTwoVolume(double width) {
    final palette = widget.palette;
    final settings = widget.settings;
    final sideWidth = (width * 0.34).clamp(250.0, 340.0);
    return Padding(
      padding: EdgeInsets.all(settings.panelGap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _NativeCenterColumn(
              snapshot: widget.snapshot,
              profile: widget.profile,
              phase: widget.phase,
              palette: palette,
              settings: settings,
              runtime: widget.runtime,
              actions: widget.actions,
              stagePanel: widget.stagePanel,
              stageExpanded: widget.stageExpanded,
              onCloseStagePanel: widget.onCloseStagePanel,
              onToggleStageExpand: widget.onToggleStageExpand,
              onOpenFolio: widget.onOpenFolio,
              showBottomInput: true,
              onCommand: widget.onCommand,
              onOpenMap: widget.onOpenMap,
              onClearTerminal: widget.onClearTerminal,
              onSettingsChanged: widget.onSettingsChanged,
              onGpsStop: widget.onGpsStop,
            ),
          ),
          SizedBox(width: settings.panelGap),
          SizedBox(
            width: sideWidth,
            child: DefaultTabController(
              length: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.panel,
                  border: Border.all(color: palette.line),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Column(
                  children: [
                    Container(
                      height: 34,
                      color: palette.panelHeader,
                      child: TabBar(
                        labelColor: palette.accent,
                        unselectedLabelColor: palette.muted,
                        indicatorColor: palette.accent,
                        labelStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        tabs: const [
                          Tab(text: '传音'),
                          Tab(text: '人物'),
                          Tab(text: '背包'),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _NativeRightRail(
                            snapshot: widget.snapshot,
                            profile: widget.profile,
                            phase: widget.phase,
                            palette: palette,
                            settings: settings,
                            onCommand: widget.onCommand,
                            onOpenInventory: widget.onOpenInventory,
                            onOpenMap: widget.onOpenMap,
                            onOpenChat: widget.onOpenChat,
                            onOpenSettings: widget.onOpenSettings,
                            onOpenFunctionCenter: widget.onOpenFunctionCenter,
                            onClearChat: widget.onClearChat,
                          ),
                          _NativeLeftRail(
                            snapshot: widget.snapshot,
                            profile: widget.profile,
                            phase: widget.phase,
                            palette: palette,
                            settings: settings,
                            runtime: widget.runtime,
                            showComposer: false,
                            onCommand: widget.onCommand,
                            onOpenAttributes: widget.onOpenAttributes,
                            onOpenEntity: widget.onOpenEntity,
                            onSettingsChanged: widget.onSettingsChanged,
                          ),
                          _InventoryView(
                            snapshot: widget.snapshot,
                            config: widget.profile?.panelById('inventory'),
                            palette: palette,
                            onCommand: widget.onCommand,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 1:1 还原旧梦原版竖屏结构：
  /// 顶部滚动传音条（无顶部多 Tab）→ 房间题头 → 左窄列人物与物件 + 右江湖见闻/场景/2×5指令或九宫格 →
  /// 2×3 紧凑人物状态条 → 单排底栏（单个 [>_] 指令输入按钮 + 4字两排分类 + 聊天 + 设置）
  Widget _buildMobilePortrait(double width, double height) {
    final palette = widget.palette;
    final settings = widget.settings;
    final short = height < 620;
    final chats = widget.snapshot.chats;
    final recentChats = chats.length > 3
        ? chats.sublist(chats.length - 3)
        : chats;
    final entities = widget.runtime.entities;
    final sceneActions = widget.runtime.sceneActions;
    final allCommands = _mergedNativeCommands(
      widget.snapshot,
      widget.profile,
      settings,
    );
    final groups = _groupNativeCommands(
      allCommands,
      widget.profile?.commandGroups ?? const [],
      settings.customCommandGroups,
      widget.profile?.defaultCommandGroup ?? '常用指令',
    );
    final groupKeys = groups.keys.toList();
    final connected = widget.phase == MudSessionPhase.connected;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(6, short ? 5 : 8, 6, 5),
        child: Column(
          children: [
            // 1. 顶部纯粹 3 行滚动传音条（无多余图标，点击在阅读舞台内打开江湖传音）
            InkWell(
              onTap: widget.onOpenChat,
              borderRadius: BorderRadius.circular(5),
              child: Container(
                height: short ? 46 : 56,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.panel,
                  border: Border.all(color: palette.line),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: recentChats.isEmpty
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '暂无江湖传音（点击打开传音）',
                          style: TextStyle(color: palette.muted, fontSize: 11),
                        ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: recentChats.length,
                        itemBuilder: (context, index) {
                          final chat = recentChats[index];
                          final ch = _chatChannelLabel(
                            _visibleChannels(widget.profile),
                            chat.channel,
                          );
                          return Text(
                            '[$ch] ${chat.sender == null ? '' : '${chat.sender}：'}${chat.text}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 10.8,
                              height: 1.32,
                            ),
                          );
                        },
                      ),
              ),
            ),
            const SizedBox(height: 4),
            // 2. 房间题头（左 GPS + 居中加粗房间名，无冗余观察按钮）
            _NativeGpsHeader(
              room: widget.snapshot.room,
              profile: widget.profile,
              palette: palette,
              gps: widget.runtime.gps,
              compact: true,
              onCommand: widget.onCommand,
              onOpenMap: widget.onOpenMap,
              onGpsStop: widget.onGpsStop,
            ),
            if (!connected)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: InkWell(
                  onTap: widget.onConnect,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.accentSoft,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      '${_phaseText(widget.phase)} · 点击连接区服',
                      style: TextStyle(
                        color: palette.accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            // 3. 主舞台行：左窄列人物/物件/场景出口（自上而下排布） + 右场景见闻（承载统一约束弹窗）与控制区
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: (width * 0.18).clamp(62.0, 78.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.panel,
                        border: Border.all(color: palette.line),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: entities.isEmpty && sceneActions.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Text(
                                  '此间无人',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ),
                            )
                          : ListView(
                              padding: const EdgeInsets.all(3),
                              children: [
                                for (final entity in entities) ...[
                                  _EntityCompactTile(
                                    entity: entity,
                                    palette: palette,
                                    compact: true,
                                    onCommand: widget.onCommand,
                                    onOpenEntity: widget.onOpenEntity,
                                  ),
                                  const SizedBox(height: 3),
                                ],
                                for (final act in sceneActions) ...[
                                  SizedBox(
                                    height: 30,
                                    width: double.infinity,
                                    child: _NativeCommandButton(
                                      command: act,
                                      palette: palette,
                                      fontSize: 10.5,
                                      onCommand: widget.onCommand,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                ],
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      children: [
                        // 统一场景 + 江湖见闻纸面（兼作全部弹窗的统一约束区域）
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: palette.terminal,
                              border: Border.all(color: palette.line),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: _StagePaperHost(
                                palette: palette,
                                snapshot: widget.snapshot,
                                profile: widget.profile,
                                phase: widget.phase,
                                settings: settings,
                                runtime: widget.runtime,
                                actions: widget.actions,
                                panel: widget.stagePanel,
                                narrow: true,
                                onClose: widget.onCloseStagePanel,
                                onOpenFolio: widget.onOpenFolio,
                                onCommand: widget.onCommand,
                                child: _InkMountainBackdrop(
                                  palette: palette,
                                  opacity: settings.backgroundOpacity,
                                  style: settings.backgroundStyle,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _NativeRoomSummary(
                                        room: widget.snapshot.room,
                                        profile: widget.profile,
                                        palette: palette,
                                        onCommand: widget.onCommand,
                                      ),
                                      Expanded(
                                        child: _NativeStory(
                                          snapshot: widget.snapshot,
                                          profile: widget.profile,
                                          palette: palette,
                                          settings: settings,
                                          embedded: true,
                                          compact: true,
                                          onClear: widget.onClearTerminal,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        // 右列控制区：未选分类显示 3×3 九宫格+自定/观察；点分类替换为 2×5 两排紧凑指令+关闭/自定
                        SizedBox(
                          height: short ? 98 : 112,
                          child: _mobileOpenCategory != null
                              ? _PortraitCommandMatrix(
                                  commands:
                                      groups[_mobileOpenCategory] ??
                                      allCommands,
                                  palette: palette,
                                  onCommand: widget.onCommand,
                                  onClose: () {
                                    widget.onCloseStagePanel?.call();
                                    setState(() => _mobileOpenCategory = null);
                                  },
                                  onCustom: () => _addPortraitCustom(context),
                                )
                              : _PortraitCompassStrip(
                                  room: widget.snapshot.room,
                                  profile: widget.profile,
                                  palette: palette,
                                  gps: widget.runtime.gps,
                                  onCommand: widget.onCommand,
                                  onOpenMap: widget.onOpenMap,
                                  onCustom: () => _addPortraitCustom(context),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            // 4. 紧凑人物状态条（圆形头像+多号加号 + 2×3 气血内力精神精力修为潜能，固定不变）
            _MobileCompactStatusStrip(
              attributes: widget.snapshot.attributes,
              profile: widget.profile,
              palette: palette,
              inCombat: widget.runtime.inCombat,
              onTap: widget.onOpenAttributes ?? () {},
              onOpenSessions: widget.onOpenSessions,
            ),
            const SizedBox(height: 4),
            // 5. 原版单排底栏（永远固定不变）：单个 [>_] + 横滑 2×2 紧凑分类 + '+' + 聊天 + 设置
            SizedBox(
              height: short ? 40 : 44,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 单个 [>_] 弹出舞台内指令输入卡（底栏本身不变形）
                  Tooltip(
                    message: '输入行走或江湖指令',
                    child: InkWell(
                      onTap:
                          widget.onOpenPortraitCommand ??
                          () => _openPortraitCommandSheet(context),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: short ? 40 : 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color:
                              widget.stagePanel?.kind == _StagePanelKind.command
                              ? palette.accentSoft
                              : palette.panel,
                          border: Border.all(
                            color:
                                widget.stagePanel?.kind ==
                                    _StagePanelKind.command
                                ? palette.accent
                                : palette.lineStrong,
                          ),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Icon(
                          Icons.terminal,
                          size: 18,
                          color:
                              widget.stagePanel?.kind == _StagePanelKind.command
                              ? palette.accent
                              : palette.ink,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  // 中间横滑分类（4字拆两排紧凑）+ 末尾 '+' 按钮（与原版图三一致）
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: groupKeys.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 4),
                      itemBuilder: (context, index) {
                        if (index == groupKeys.length) {
                          return Tooltip(
                            message: '新增自定义指令',
                            child: InkWell(
                              onTap: () => _addPortraitCustom(context),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                width: 32,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: palette.panel,
                                  border: Border.all(color: palette.line),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Icon(
                                  Icons.add,
                                  size: 16,
                                  color: palette.muted,
                                ),
                              ),
                            ),
                          );
                        }
                        final key = groupKeys[index];
                        final active = _mobileOpenCategory == key;
                        return InkWell(
                          onTap: () {
                            widget.onCloseStagePanel?.call();
                            setState(() {
                              _mobileOpenCategory = active ? null : key;
                            });
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 46),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: active
                                  ? palette.accentSoft
                                  : palette.panel,
                              border: Border.all(
                                color: active ? palette.accent : palette.line,
                                width: active ? 1.2 : 1,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              _compactTwoLineLabel(key),
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: active ? palette.accent : palette.ink,
                                fontSize: 11,
                                height: 1.1,
                                fontWeight: active
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  // 固定右侧：聊天 + 设置
                  _PortraitBottomFixedBtn(
                    label: '聊天',
                    palette: palette,
                    onTap: widget.onOpenChat,
                  ),
                  const SizedBox(width: 4),
                  _PortraitBottomFixedBtn(
                    label: '设置',
                    palette: palette,
                    onTap: () => _openPortraitQuickMenu(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addPortraitCustom(BuildContext context) async {
    final created = await showMudCommandEditorDialog(
      context,
      palette: widget.palette,
      title: '新增自定义指令',
      defaultGroup: _mobileOpenCategory ?? '自定',
    );
    if (created == null) return;
    final next = [...widget.settings.customCommands, created];
    widget.onSettingsChanged?.call(
      widget.settings.copyWith(customCommands: next),
    );
    setState(() => _mobileOpenCategory = created.group);
  }

  Future<void> _openPortraitCommandSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.palette.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.terminal,
                      size: 16,
                      color: widget.palette.accent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '输入江湖指令',
                      style: TextStyle(
                        color: widget.palette.accent,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(
                        Icons.close,
                        size: 17,
                        color: widget.palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              _CommandInput(
                palette: widget.palette,
                settings: widget.settings,
                history: widget.runtime.commandHistory,
                sendError: widget.runtime.lastSendError,
                placeholder: '输入行走或江湖指令',
                onCommand: (cmd) {
                  widget.onCommand?.call(cmd);
                  Navigator.of(ctx).pop();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openPortraitQuickMenu(BuildContext context) async {
    final palette = widget.palette;
    final connected = widget.phase == MudSessionPhase.connected;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '旧梦机枢 · ${widget.profile?.name ?? '未选区服'}',
                    style: TextStyle(
                      color: palette.accent,
                      fontFamilyFallback: MudChromePalette.serifFallback,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  _tagChip(
                    _phaseText(widget.phase),
                    connected ? palette.secondary : palette.muted,
                    connected ? palette.secondarySoft : palette.sunken,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 2.35,
                children: [
                  _sheetNavTile(palette, Icons.settings_outlined, '机枢设置', () {
                    Navigator.of(ctx).pop();
                    widget.onOpenSettings?.call();
                  }),
                  _sheetNavTile(
                    palette,
                    Icons.dashboard_customize_outlined,
                    '功能中心',
                    () {
                      Navigator.of(ctx).pop();
                      widget.onOpenFunctionCenter?.call(
                        MudFunctionSection.plugins,
                      );
                    },
                  ),
                  _sheetNavTile(palette, Icons.terminal, '终端模式', () {
                    Navigator.of(ctx).pop();
                    widget.onSwitchToTerminal?.call();
                  }),
                  _sheetNavTile(
                    palette,
                    Icons.inventory_2_outlined,
                    '行囊背包',
                    () {
                      Navigator.of(ctx).pop();
                      widget.onOpenInventory?.call();
                    },
                  ),
                  _sheetNavTile(palette, Icons.map_outlined, '舆图 GPS', () {
                    Navigator.of(ctx).pop();
                    widget.onOpenMap?.call();
                  }),
                  _sheetNavTile(palette, Icons.dns_outlined, '切换区服', () {
                    Navigator.of(ctx).pop();
                    widget.onOpenProfiles?.call();
                  }),
                  _sheetNavTile(palette, Icons.layers_outlined, '多号会话', () {
                    Navigator.of(ctx).pop();
                    widget.onOpenSessions?.call();
                  }),
                  _sheetNavTile(palette, Icons.person_outline, '人物属性', () {
                    Navigator.of(ctx).pop();
                    widget.onOpenAttributes?.call();
                  }),
                  _sheetNavTile(
                    palette,
                    connected ? Icons.link_off : Icons.link,
                    connected ? '断开连接' : '连接区服',
                    () {
                      Navigator.of(ctx).pop();
                      if (connected) {
                        widget.onDisconnect?.call();
                      } else {
                        widget.onConnect?.call();
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetNavTile(
    MudChromePalette palette,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        decoration: BoxDecoration(
          color: palette.terminal,
          border: Border.all(color: palette.line),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: palette.accent),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(color: palette.ink, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _PortraitBottomFixedBtn extends StatelessWidget {
  const _PortraitBottomFixedBtn({
    required this.label,
    required this.palette,
    this.onTap,
  });

  final String label;
  final MudChromePalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        width: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.panel,
          border: Border.all(color: palette.line),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: palette.ink,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// 竖屏展开的 2×5 两排紧凑指令网格 + 右侧「关闭 / 自定」竖排
class _PortraitCommandMatrix extends StatelessWidget {
  const _PortraitCommandMatrix({
    required this.commands,
    required this.palette,
    required this.onClose,
    required this.onCustom,
    this.onCommand,
  });

  final List<MudCommand> commands;
  final MudChromePalette palette;
  final VoidCallback onClose;
  final VoidCallback onCustom;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final slots = List<MudCommand?>.generate(
      10,
      (i) => i < commands.length ? commands[i] : null,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                children: [
                  for (var row = 0; row < 2; row++) ...[
                    if (row > 0) const SizedBox(height: 3),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var col = 0; col < 5; col++) ...[
                            if (col > 0) const SizedBox(width: 3),
                            Expanded(
                              child: slots[row * 5 + col] != null
                                  ? _NativeCommandButton(
                                      command: slots[row * 5 + col]!,
                                      palette: palette,
                                      stackFourChars: true,
                                      fontSize: 10.5,
                                      onCommand: onCommand,
                                    )
                                  : Container(
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: palette.sunken.withValues(
                                          alpha: 0.55,
                                        ),
                                        border: Border.all(
                                          color: palette.line.withValues(
                                            alpha: 0.6,
                                          ),
                                        ),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                      child: Text(
                                        '·',
                                        style: TextStyle(
                                          color: palette.faint,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 3),
            SizedBox(
              width: 44,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _PortraitSideActionTile(
                      label: '关闭',
                      palette: palette,
                      onTap: onClose,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Expanded(
                    child: _PortraitSideActionTile(
                      label: '自定',
                      palette: palette,
                      onTap: onCustom,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 竖屏默认九宫方向格 + 右侧「自定 / 观察」竖排
class _PortraitCompassStrip extends StatelessWidget {
  const _PortraitCompassStrip({
    required this.room,
    required this.profile,
    required this.palette,
    required this.gps,
    required this.onCustom,
    this.onCommand,
    this.onOpenMap,
  });

  final MudRoomSnapshot? room;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final MudGpsState gps;
  final VoidCallback onCustom;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenMap;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _NativeMiniMap(
            room: room,
            profile: profile,
            palette: palette,
            gps: gps,
            compact: true,
            showHeader: false,
            onCommand: onCommand,
            onOpenMap: onOpenMap,
          ),
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 44,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _PortraitSideActionTile(
                  label: '自定',
                  palette: palette,
                  onTap: onCustom,
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: _PortraitSideActionTile(
                  label: '观察',
                  palette: palette,
                  onTap: () => onCommand?.call(
                    profile?.workbench.command('look', 'look') ?? 'look',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PortraitSideActionTile extends StatelessWidget {
  const _PortraitSideActionTile({
    required this.label,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final MudChromePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.panel,
          border: Border.all(color: palette.line),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: palette.ink,
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _RailDragHandle extends StatelessWidget {
  const _RailDragHandle({
    required this.palette,
    required this.width,
    required this.onDrag,
    required this.onDragEnd,
  });

  final MudChromePalette palette;
  final double width;
  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (d) => onDrag(d.delta.dx),
        onHorizontalDragEnd: (_) => onDragEnd(),
        child: SizedBox(
          width: width.clamp(6.0, 12.0),
          child: Center(
            child: Container(
              width: 1.5,
              height: 36,
              decoration: BoxDecoration(
                color: palette.line.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NativeLeftRail extends StatelessWidget {
  const _NativeLeftRail({
    required this.snapshot,
    required this.profile,
    required this.phase,
    required this.palette,
    required this.settings,
    required this.runtime,
    this.showComposer = true,
    this.onCommand,
    this.onOpenAttributes,
    this.onOpenEntity,
    this.onSettingsChanged,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final MudSessionRuntimeView runtime;
  final bool showComposer;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenAttributes;
  final ValueChanged<MudRoomEntity>? onOpenEntity;
  final ValueChanged<MudUiSettings>? onSettingsChanged;

  @override
  Widget build(BuildContext context) {
    final gap = settings.panelGap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 此处人物与物件 + 此处可执行（严格还原旧梦左卷上部）
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.panel,
              border: Border.all(color: palette.line),
              borderRadius: BorderRadius.circular(4),
            ),
            child: ListView(
              padding: EdgeInsets.all(settings.cellPadding),
              children: [
                _SectionHeaderLine(
                  icon: Icons.groups_2_outlined,
                  title: _workbenchLabel(profile, 'peopleTitle', '此处人物与物件'),
                  palette: palette,
                  trailing: runtime.entities.isNotEmpty
                      ? Text(
                          '${runtime.entities.length}',
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 10.5,
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: 6),
                if (runtime.entities.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      _workbenchLabel(profile, 'peopleEmpty', '此处无人'),
                      style: TextStyle(color: palette.muted, fontSize: 11.5),
                    ),
                  )
                else
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final entity in runtime.entities)
                        _EntityCompactTile(
                          entity: entity,
                          palette: palette,
                          onCommand: onCommand,
                          onOpenEntity: onOpenEntity,
                        ),
                    ],
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Divider(height: 1, color: palette.line),
                ),
                _SectionHeaderLine(
                  icon: Icons.place_outlined,
                  title: '此处可执行',
                  palette: palette,
                ),
                const SizedBox(height: 6),
                if (runtime.sceneActions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      '暂无可执行动作',
                      style: TextStyle(color: palette.muted, fontSize: 11.5),
                    ),
                  )
                else
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                    childAspectRatio: 2.8,
                    children: [
                      for (final action in runtime.sceneActions)
                        _NativeCommandButton(
                          command: action,
                          palette: palette,
                          onCommand: onCommand,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        SizedBox(height: gap),
        // 2. 快捷操作（带铅笔编辑入口）
        _NativeQuickOpsCard(
          palette: palette,
          settings: settings,
          onCommand: onCommand,
          onSettingsChanged: onSettingsChanged,
        ),
        if (settings.showCharacterCard) ...[
          SizedBox(height: gap),
          // 3. 左下人物卡（头像+名+等级 + 2×3 紧凑属性条）
          _NativeCharacterCard(
            attributes: snapshot.attributes,
            profile: profile,
            palette: palette,
            inCombat: runtime.inCombat,
            onOpenAttributes: onOpenAttributes,
            onCommand: onCommand,
          ),
        ],
        if (showComposer) ...[
          SizedBox(height: gap),
          // 4. 左下命令输入（与旧梦原版截图一致）
          _CommandInput(
            palette: palette,
            settings: settings,
            history: runtime.commandHistory,
            sendError: runtime.lastSendError,
            placeholder: '输入行走或江湖指令',
            framed: true,
            onCommand: onCommand,
          ),
        ],
      ],
    );
  }
}

class _EntityCompactTile extends StatelessWidget {
  const _EntityCompactTile({
    required this.entity,
    required this.palette,
    this.compact = false,
    this.onCommand,
    this.onOpenEntity,
  });

  final MudRoomEntity entity;
  final MudChromePalette palette;
  final bool compact;
  final ValueChanged<String>? onCommand;
  final ValueChanged<MudRoomEntity>? onOpenEntity;

  Future<void> _openMenu(BuildContext context) async {
    if (onOpenEntity != null) {
      onOpenEntity!(entity);
      return;
    }
    final actions = entity.actions.isNotEmpty
        ? entity.actions
        : <MudCommand>[
            MudCommand(
              id: 'look_${entity.id}',
              label: '观察',
              command: 'look ${entity.id}',
              group: '交互',
            ),
            if (entity.hostile) ...[
              MudCommand(
                id: 'check_${entity.id}',
                label: '查探',
                command: 'check ${entity.id}',
                group: '交互',
              ),
              MudCommand(
                id: 'fight_${entity.id}',
                label: '切磋',
                command: 'fight ${entity.id}',
                group: '交互',
              ),
              MudCommand(
                id: 'kill_${entity.id}',
                label: '击杀',
                command: 'kill ${entity.id}',
                group: '交互',
                confirm: true,
              ),
            ] else if (entity.kind == '物件') ...[
              MudCommand(
                id: 'get_${entity.id}',
                label: '拾取',
                command: 'get ${entity.id}',
                group: '交互',
              ),
              MudCommand(
                id: 'open_${entity.id}',
                label: '打开',
                command: 'open ${entity.id}',
                group: '交互',
              ),
            ] else ...[
              MudCommand(
                id: 'ask_${entity.id}',
                label: '打听',
                command: 'ask ${entity.id} about here',
                group: '交互',
              ),
              MudCommand(
                id: 'follow_${entity.id}',
                label: '跟随',
                command: 'follow ${entity.id}',
                group: '交互',
              ),
            ],
          ];
    final chosen = await showDialog<MudCommand>(
      context: context,
      builder: (ctx) => MudDialogShell(
        palette: palette,
        title: entity.name,
        subtitle:
            '${entity.kind}${entity.status.isEmpty ? '' : ' · ${entity.status}'}',
        icon: entity.hostile
            ? Icons.warning_amber_outlined
            : Icons.person_outline,
        danger: entity.hostile,
        maxWidth: 360,
        content: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final action in actions)
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: action.confirm
                      ? palette.danger
                      : palette.ink,
                  side: BorderSide(
                    color: action.confirm ? palette.danger : palette.line,
                  ),
                ),
                onPressed: () => Navigator.of(ctx).pop(action),
                child: Text(action.label),
              ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('返回'),
          ),
        ],
      ),
    );
    if (chosen == null || !context.mounted) return;
    if (chosen.confirm) {
      final ok = await showMudConfirmDialog(
        context,
        palette: palette,
        title: '确认${chosen.label}',
        message: '将对「${entity.name}」执行：${chosen.command}',
        confirmLabel: '确认${chosen.label}',
        danger: true,
      );
      if (!ok) return;
    }
    onCommand?.call(chosen.command);
  }

  @override
  Widget build(BuildContext context) {
    final markerColor = entity.hostile
        ? palette.danger
        : entity.isSelf
        ? palette.secondary
        : palette.gold;
    if (compact) {
      return InkWell(
        onTap: () => _openMenu(context),
        borderRadius: BorderRadius.circular(3),
        child: Container(
          constraints: const BoxConstraints(minHeight: 30),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          decoration: BoxDecoration(
            color: palette.terminal,
            border: Border.all(
              color: entity.hostile
                  ? palette.danger.withValues(alpha: 0.65)
                  : palette.line,
            ),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            entity.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: entity.hostile ? palette.danger : palette.ink,
              fontSize: 10.5,
              height: 1.15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      );
    }
    return InkWell(
      onTap: () => _openMenu(context),
      borderRadius: BorderRadius.circular(3),
      child: Container(
        constraints: const BoxConstraints(minHeight: 30, minWidth: 84),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: palette.terminal,
          border: Border.all(
            color: entity.hostile
                ? palette.danger.withValues(alpha: 0.65)
                : palette.line,
          ),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: markerColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                entity.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: entity.hostile ? palette.danger : palette.ink,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NativeQuickOpsCard extends StatelessWidget {
  const _NativeQuickOpsCard({
    required this.palette,
    required this.settings,
    this.onCommand,
    this.onSettingsChanged,
  });

  final MudChromePalette palette;
  final MudUiSettings settings;
  final ValueChanged<String>? onCommand;
  final ValueChanged<MudUiSettings>? onSettingsChanged;

  Future<void> _editQuickOps(BuildContext context) async {
    final list = List<MudCommand>.from(settings.customShortcuts);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => MudDialogShell(
          palette: palette,
          title: '编辑快捷操作',
          subtitle: '用于左卷快速发送的高频指令，不随服务端刷新清空。',
          icon: Icons.bolt_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    '暂无快捷操作，点击下方新增。',
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                ),
              for (var i = 0; i < list.length; i++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    list[i].label,
                    style: TextStyle(color: palette.ink, fontSize: 13),
                  ),
                  subtitle: Text(
                    list[i].command,
                    style: TextStyle(
                      color: palette.muted,
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: '删除快捷操作',
                    icon: Icon(
                      Icons.delete_outline,
                      size: 17,
                      color: palette.danger,
                    ),
                    onPressed: () {
                      setState(() => list.removeAt(i));
                      onSettingsChanged?.call(
                        settings.copyWith(customShortcuts: List.of(list)),
                      );
                    },
                  ),
                ),
            ],
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: () async {
                final created = await showMudCommandEditorDialog(
                  ctx,
                  palette: palette,
                  title: '添加快捷操作',
                  defaultGroup: '快捷',
                );
                if (created != null) {
                  setState(() => list.add(created));
                  onSettingsChanged?.call(
                    settings.copyWith(customShortcuts: List.of(list)),
                  );
                }
              },
              icon: const Icon(Icons.add, size: 15),
              label: const Text('添加快捷操作'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.toolbar,
              ),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shortcuts = settings.customShortcuts;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          settings.cellPadding,
          6,
          settings.cellPadding,
          settings.cellPadding,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _SectionHeaderLine(
                    icon: Icons.bolt_outlined,
                    title: '快捷操作',
                    palette: palette,
                  ),
                ),
                Tooltip(
                  message: '编辑快捷操作',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(3),
                    onTap: () => _editQuickOps(context),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.edit_outlined,
                        size: 14,
                        color: palette.gold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            if (shortcuts.isEmpty)
              OutlinedButton.icon(
                onPressed: () => _editQuickOps(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.muted,
                  side: BorderSide(color: palette.line),
                  minimumSize: const Size(0, 30),
                ),
                icon: const Icon(Icons.add, size: 14),
                label: const Text('添加快捷操作', style: TextStyle(fontSize: 11.5)),
              )
            else
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                mainAxisSpacing: 4,
                crossAxisSpacing: 5,
                childAspectRatio: 3.1,
                children: [
                  for (final cmd in shortcuts.take(6))
                    _NativeCommandButton(
                      command: cmd,
                      palette: palette,
                      onCommand: onCommand,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _NativeCenterColumn extends StatelessWidget {
  const _NativeCenterColumn({
    required this.snapshot,
    required this.profile,
    required this.phase,
    required this.palette,
    required this.settings,
    required this.runtime,
    required this.actions,
    required this.showBottomInput,
    this.stagePanel,
    this.stageExpanded = false,
    this.onCloseStagePanel,
    this.onToggleStageExpand,
    this.onOpenFolio,
    this.onCommand,
    this.onOpenMap,
    this.onClearTerminal,
    this.onSettingsChanged,
    this.onGpsStop,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final MudSessionRuntimeView runtime;
  final MudWorkspaceActions actions;
  final bool showBottomInput;
  final _StagePanelRequest? stagePanel;
  final bool stageExpanded;
  final VoidCallback? onCloseStagePanel;
  final VoidCallback? onToggleStageExpand;
  final VoidCallback? onOpenFolio;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenMap;
  final VoidCallback? onClearTerminal;
  final ValueChanged<MudUiSettings>? onSettingsChanged;
  final VoidCallback? onGpsStop;

  @override
  Widget build(BuildContext context) {
    final gap = settings.panelGap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (settings.showGps) ...[
          _NativeGpsHeader(
            room: snapshot.room,
            profile: profile,
            palette: palette,
            gps: runtime.gps,
            onCommand: onCommand,
            onOpenMap: onOpenMap,
            onGpsStop: onGpsStop,
          ),
          SizedBox(height: gap),
        ],
        // 中央主阅览卷轴（场景摘要 + 江湖见闻整合于同一纸面，兼作全部弹窗的统一约束区域）
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.terminal,
              border: Border.all(color: palette.line),
              borderRadius: BorderRadius.circular(4),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: _StagePaperHost(
                palette: palette,
                snapshot: snapshot,
                profile: profile,
                phase: phase,
                settings: settings,
                runtime: runtime,
                actions: actions,
                panel: stagePanel,
                narrow: false,
                expanded: stageExpanded,
                onToggleExpand: onToggleStageExpand,
                onClose: onCloseStagePanel,
                onOpenFolio: onOpenFolio,
                onCommand: onCommand,
                child: _InkMountainBackdrop(
                  palette: palette,
                  opacity: settings.backgroundOpacity,
                  style: settings.backgroundStyle,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _NativeRoomSummary(
                        room: snapshot.room,
                        profile: profile,
                        palette: palette,
                        onCommand: onCommand,
                      ),
                      Expanded(
                        child: _NativeStory(
                          snapshot: snapshot,
                          profile: profile,
                          palette: palette,
                          settings: settings,
                          embedded: true,
                          onClear: onClearTerminal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: gap),
        // 底部 3:2 行事指令 + 移动地图
        LayoutBuilder(
          builder: (context, bounds) {
            final deckHeight = settings.density == MudPanelDensity.compact
                ? 158.0
                : 172.0;
            if (bounds.maxWidth < 460) {
              return SizedBox(
                height: deckHeight,
                child: _NativeCommandDeck(
                  snapshot: snapshot,
                  profile: profile,
                  palette: palette,
                  settings: settings,
                  onCommand: onCommand,
                  onSettingsChanged: onSettingsChanged,
                ),
              );
            }
            return SizedBox(
              height: deckHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 3,
                    child: _NativeCommandDeck(
                      snapshot: snapshot,
                      profile: profile,
                      palette: palette,
                      settings: settings,
                      onCommand: onCommand,
                      onSettingsChanged: onSettingsChanged,
                    ),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    flex: 2,
                    child: _NativeMiniMap(
                      room: snapshot.room,
                      profile: profile,
                      palette: palette,
                      gps: runtime.gps,
                      onCommand: onCommand,
                      onOpenMap: onOpenMap,
                      onGpsStop: onGpsStop,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (showBottomInput) ...[
          SizedBox(height: gap),
          _CommandInput(
            palette: palette,
            settings: settings,
            history: runtime.commandHistory,
            sendError: runtime.lastSendError,
            framed: true,
            onCommand: onCommand,
          ),
        ],
      ],
    );
  }
}

class _NativeRightRail extends StatelessWidget {
  const _NativeRightRail({
    required this.snapshot,
    required this.profile,
    required this.phase,
    required this.palette,
    required this.settings,
    this.onCommand,
    this.onOpenInventory,
    this.onOpenMap,
    this.onOpenChat,
    this.onOpenSettings,
    this.onOpenFunctionCenter,
    this.onClearChat,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenChat;
  final VoidCallback? onOpenSettings;
  final ValueChanged<MudFunctionSection>? onOpenFunctionCenter;
  final VoidCallback? onClearChat;

  @override
  Widget build(BuildContext context) {
    final gap = settings.panelGap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NativeTopActions(
          profile: profile,
          palette: palette,
          onCommand: onCommand,
          onOpenInventory: onOpenInventory,
          onOpenMap: onOpenMap,
          onOpenSettings: onOpenSettings,
          onOpenFunctionCenter: onOpenFunctionCenter,
        ),
        SizedBox(height: gap),
        Expanded(
          child: _NativeChatPanel(
            snapshot: snapshot,
            profile: profile,
            phase: phase,
            palette: palette,
            settings: settings,
            onCommand: onCommand,
            onOpenChat: onOpenChat,
            onClearChat: onClearChat,
          ),
        ),
      ],
    );
  }
}

class _SectionHeaderLine extends StatelessWidget {
  const _SectionHeaderLine({
    required this.icon,
    required this.title,
    required this.palette,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final MudChromePalette palette;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: palette.gold),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.ink,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _NativePanel extends StatelessWidget {
  const _NativePanel({
    required this.palette,
    required this.title,
    required this.child,
    this.icon,
    this.trailing,
    this.compactHeader = false,
  });

  final MudChromePalette palette;
  final String title;
  final Widget child;
  final IconData? icon;
  final Widget? trailing;
  final bool compactHeader;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: compactHeader ? 28 : 32,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: palette.panelHeader,
              border: Border(bottom: BorderSide(color: palette.line)),
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 14, color: palette.gold),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _NativeEmptyText extends StatelessWidget {
  const _NativeEmptyText({required this.text, this.actionLabel, this.onAction});

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(
              text,
              style: TextStyle(
                color: Theme.of(context).colorScheme.outline,
                fontSize: 12,
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  actionLabel!,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
