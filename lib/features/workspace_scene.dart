// [INPUT]: 前台消息通知、场景、分类、角色状态、见闻流与终端记录。
// [OUTPUT]: PC 三卷、GPS 入口、等高指令区与连续见闻流。
// [POS]: 中卷承载阅读页与信笺。翻阅历史暂停跟随，回到底部恢复。弹窗开合保留见闻位置。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceScene on _WorkspaceState {
  Widget _desktopLayout() => LayoutBuilder(
    builder: (context, bounds) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Row(
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: (bounds.maxWidth * .20).clamp(192.0, 256.0),
            child: _leftRail(),
          ),
          Expanded(child: _scenePanel(short: bounds.maxHeight < 570)),
          SizedBox(
            width: _rightRailWidth(bounds.maxWidth),
            child: _rightRail(),
          ),
        ],
      ),
    ),
  );

  double _rightRailWidth(double width) => (width * .235).clamp(226.0, 296.0);

  Widget _rightRail() => Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _chatUtilities(),
      Expanded(child: _chatPanel(mobile: false)),
    ],
  );

  Widget _leftRail() {
    final session = widget.session;
    final sideActions = _desktopRoomActions
        .where((action) => !_inRoomHeading(action))
        .toList();
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxHeight < 520;
        return Column(
          spacing: compact ? 6 : 8,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _portraitFrame(
                ListView(
                  primary: false,
                  padding: EdgeInsets.all(compact ? 6 : 8),
                  children: [
                    _sectionHeading('此处人物与物件', Icons.groups_2_outlined),
                    SizedBox(height: compact ? 5 : 7),
                    if (session.objects.isEmpty)
                      const _Hint('此间无人')
                    else
                      _railActions(session.objects, height: compact ? 32 : 36),
                    Divider(height: compact ? 16 : 22),
                    _sectionHeading('此处可执行', Icons.place_outlined),
                    SizedBox(height: compact ? 5 : 7),
                    if (sideActions.isEmpty)
                      const _Hint('暂无场景指令')
                    else
                      _railActions(sideActions, height: compact ? 32 : 36),
                  ],
                ),
              ),
            ),
            _desktopCustomShortcuts(bounds),
            _playerStatus(),
            _commandComposer(),
          ],
        );
      },
    );
  }

  Widget _desktopCustomShortcuts(BoxConstraints rail) {
    final actions = [
      for (final (index, item) in customShortcuts.indexed)
        if (item.$2.isNotEmpty)
          GameAction(key: 'custom-$index', label: item.$1, command: item.$2),
    ];
    final columns = rail.maxWidth >= 160 ? 2 : 1;
    final compact = rail.maxHeight < 540;
    return _surface(
      Padding(
        padding: EdgeInsets.fromLTRB(
          8,
          actions.isEmpty ? 3 : 4,
          6,
          actions.isEmpty ? 3 : 7,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 4,
              children: [
                Expanded(child: _sectionHeading('快捷操作', Icons.bolt_outlined)),
                if (actions.isEmpty)
                  Text(
                    '暂无',
                    style: TextStyle(
                      fontSize: 11,
                      color: Jianghu.muted(context),
                    ),
                  ),
                IconButton(
                  tooltip: '编辑快捷操作',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(26, 26),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _editCustomShortcuts,
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 14,
                    color: Jianghu.gold(context),
                  ),
                ),
              ],
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: compact ? 72 : 5 * 36 - 4,
                ),
                child: SingleChildScrollView(
                  key: const ValueKey('desktop-custom-shortcuts'),
                  primary: false,
                  child: _railActions(actions, columns: columns, height: 32),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _railActions(
    List<GameAction> actions, {
    int columns = 2,
    double height = 36,
  }) => Column(
    spacing: 4,
    children: [
      for (var start = 0; start < actions.length; start += columns)
        Row(
          spacing: 4,
          children: [
            for (var index = start; index < start + columns; index++)
              Expanded(
                child: index < actions.length
                    ? _portraitAction(actions[index], height: height)
                    : const SizedBox.shrink(),
              ),
          ],
        ),
    ],
  );

  List<GameAction> get _desktopRoomActions => {
    for (final action in widget.session.exits)
      if (compassDirection(action.key) == null) action.command: action,
    for (final action in widget.session.titleActions) action.command: action,
  }.values.toList();

  bool _inRoomHeading(GameAction action) => const {
    '回家',
    '附近',
    '邮箱',
    '其他',
    '飞行',
    '停止',
  }.contains(visibleText(action.label).replaceAll(RegExp(r'\s+'), ''));

  Widget _scenePanel({required bool short}) {
    final session = widget.session;
    final headingActions = _desktopRoomActions.where(_inRoomHeading).toList();
    final gold = Jianghu.gold(context);
    return Column(
      spacing: 7,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: Jianghu.plaqueHeaderDecoration(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final roomName = visibleText(
                  session.room.isEmpty ? '江湖见闻' : session.room,
                );
                final titleText = Text(
                  roomName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2.2,
                    color: gold,
                    fontFamilyFallback: Jianghu.serif,
                  ),
                );
                final actions = [
                  _gpsButton(),
                  for (final action in headingActions)
                    SizedBox(
                      width: 46,
                      child: _portraitAction(action, height: 26),
                    ),
                ];
                final observe = _plaqueActionChip(
                  _observation?.label ?? '观察',
                  () => _sendCommand(_observation?.command ?? 'look'),
                );
                if (bounds.maxWidth < 520) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 5,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(child: titleText),
                          observe,
                        ],
                      ),
                      if (actions.isNotEmpty)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(spacing: 5, children: actions),
                        ),
                    ],
                  );
                }
                final ornament = Container(
                  width: 24,
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.transparent, gold.withValues(alpha: .65)],
                    ),
                  ),
                );
                final ornamentRight = Container(
                  width: 24,
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [gold.withValues(alpha: .65), Colors.transparent],
                    ),
                  ),
                );
                return Row(
                  spacing: 8,
                  children: [
                    if (actions.isNotEmpty)
                      Row(spacing: 4, children: actions)
                    else
                      const SizedBox(width: 48),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 10,
                        children: [
                          ornament,
                          Flexible(child: titleText),
                          ornamentRight,
                        ],
                      ),
                    ),
                    observe,
                  ],
                );
              },
            ),
          ),
        ),
        _roomPaperSlot(
          narrow: false,
          description: session.description.isEmpty
              ? null
              : _sceneDescription(short, desktop: true),
        ),
        SizedBox(
          height: 138,
          child: Row(
            spacing: 7,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 3,
                child: KeyedSubtree(
                  key: const ValueKey('desktop-command-section'),
                  child: _desktopControlSection(
                    '行事指令',
                    Icons.bolt_outlined,
                    Column(
                      spacing: 4,
                      children: [
                        _roomCommandGrid(33, portrait: false),
                        _desktopQuickBar(),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: KeyedSubtree(
                  key: const ValueKey('desktop-direction-section'),
                  child: _desktopControlSection(
                    '移动地图',
                    Icons.explore_outlined,
                    _roomDirections(height: 32, spacing: 3),
                    navigation: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _plaqueActionChip(String title, VoidCallback onTap) {
    final gold = Jianghu.gold(context);
    final text = title.replaceAll(r'$br#', '·').replaceAll('\n', '·').trim();
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: gold,
        backgroundColor: Jianghu.well(context).withValues(alpha: .78),
        side: BorderSide(color: gold.withValues(alpha: .48)),
        minimumSize: const Size(44, 28),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      child: _portraitText(text, size: 12, lines: 1, color: gold),
    );
  }

  Widget _desktopQuickBar() => _categoryBar(
    height: 30,
    categories: [
      for (final action in _navigationActions)
        KeyedSubtree(
          key: ValueKey(action.key),
          child: _portraitTile(
            _dockLabel(action.label),
            action.select,
            height: 30,
            fontSize: 11.5,
            selected: !_showingCustom && action.active,
            edit: action.edit,
          ),
        ),
    ],
    trailing: [
      _portraitTile(
        '自定',
        _showCustom,
        height: 30,
        fontSize: 11.5,
        selected: _showingCustom,
      ),
    ],
  );

  Widget _desktopControlSection(
    String title,
    IconData icon,
    Widget content, {
    bool navigation = false,
  }) {
    final accent = navigation
        ? Jianghu.gold(context)
        : Jianghu.cinnabar(context);
    return DecoratedBox(
      decoration: Jianghu.panelDecoration(
        context,
        color: Jianghu.raised(context),
        borderColor: navigation
            ? Jianghu.gold(context).withValues(alpha: .42)
            : Jianghu.line(context),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            SizedBox(
              height: 17,
              child: Row(
                spacing: 5,
                children: [
                  Icon(icon, size: 14, color: accent),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: .6,
                      color: navigation ? accent : Jianghu.gold(context),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Divider(
                      height: 1,
                      color: Jianghu.line(context).withValues(alpha: .65),
                    ),
                  ),
                ],
              ),
            ),
            content,
          ],
        ),
      ),
    );
  }

  Widget _eventLog({bool portrait = false, bool terminal = false}) =>
      ListenableBuilder(
        listenable: _messages,
        builder: (context, _) {
          final events = terminal
              ? widget.session.terminalLog
              : widget.session.isAnsi
              ? _ansiVisible(widget.session.log, (e) => e.text)
              : widget.session.log;
          final firstLine = events is SessionLog ? events.firstLine : 0;
          final latest = events.isEmpty ? null : events.last;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final hasNewEvent = !identical(_followedEvent, latest);
            if (follow && hasNewEvent && scroll.positions.length == 1) {
              final position = scroll.position;
              if ((position.maxScrollExtent - position.pixels).abs() > 1) {
                scroll.jumpTo(position.maxScrollExtent);
              }
            }
            _followedEvent = latest;
          });
          return NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.depth == 0 &&
                  // 横竖布局交接的一帧里，旧、新阅读页可同时绑定；等待交接完毕。
                  scroll.positions.length == 1 &&
                  (notification is UserScrollNotification ||
                      scroll.position.userScrollDirection !=
                          ScrollDirection.idle)) {
                final atBottom = notification.metrics.extentAfter <= 2;
                if (follow != atBottom) _refresh(() => follow = atBottom);
              }
              return false;
            },
            child: ListView.builder(
              key: const ValueKey('room-event-log'),
              controller: scroll,
              padding: EdgeInsets.symmetric(
                horizontal: portrait ? 6 : 12,
                vertical: portrait ? 5 : 8,
              ),
              itemCount: events.length,
              findChildIndexCallback: (key) {
                if (key is! ValueKey<int>) return null;
                final index = key.value - firstLine;
                return index >= 0 && index < events.length ? index : null;
              },
              itemBuilder: (context, index) => _JournalLine(
                this,
                events[index],
                key: ValueKey(firstLine + index),
                portrait: portrait,
                terminal: terminal,
                ansi: widget.session.isAnsi,
              ),
            ),
          );
        },
      );
}

// 滚动时按逻辑行号移动已有行。颜色、字体和窗口尺寸由行自身订阅。
class _JournalLine extends StatefulWidget {
  const _JournalLine(
    this.workspace,
    this.event, {
    required super.key,
    required this.portrait,
    required this.terminal,
    required this.ansi,
  });
  final _WorkspaceState workspace;
  final GameEvent event;
  final bool portrait, terminal, ansi;

  @override
  State<_JournalLine> createState() => _JournalLineState();
}

class _JournalLineState extends State<_JournalLine> {
  late Widget content = Builder(builder: _render);

  @override
  void didUpdateWidget(_JournalLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.event, widget.event) ||
        oldWidget.portrait != widget.portrait ||
        oldWidget.terminal != widget.terminal ||
        oldWidget.ansi != widget.ansi) {
      content = Builder(builder: _render);
    }
  }

  @override
  Widget build(BuildContext context) => content;

  Widget _render(BuildContext context) {
    final event = widget.event;
    final portrait = widget.portrait;
    final workspace = widget.workspace;
    if (widget.terminal) {
      return workspace._terminalLine(event);
    }
    if (event.kind == EventKind.panel ||
        event.kind == EventKind.map ||
        event.kind == EventKind.requestCommand) {
      return const SizedBox.shrink();
    }
    return Container(
      // 连续阅读流：普通见闻不再逐条画线，战斗消息以朱砂边条强调。
      padding: EdgeInsets.symmetric(vertical: portrait ? 1.2 : 2.5),
      child: Align(
        alignment: Alignment.centerLeft,
        child: event.kind == EventKind.combat
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    const Color(0xffb94a3e).withValues(alpha: .12),
                    Jianghu.raised(context),
                  ),
                  borderRadius: BorderRadius.circular(4),
                  border: Border(
                    left: const BorderSide(
                      color: Color(0xffc95b55),
                      width: 2.5,
                    ),
                    top: BorderSide(color: Jianghu.line(context)),
                    right: BorderSide(color: Jianghu.line(context)),
                    bottom: BorderSide(color: Jianghu.line(context)),
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: portrait ? 7 : 9,
                    vertical: portrait ? 3.5 : 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.bolt,
                        size: portrait ? 13.5 : 15,
                        color: const Color(0xffd9736b),
                      ),
                      SizedBox(width: portrait ? 4.5 : 6),
                      Flexible(
                        child: workspace._rich(
                          event.text,
                          portrait: portrait,
                          textContext: context,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : workspace._rich(
                event.text,
                portrait: portrait,
                textContext: context,
              ),
      ),
    );
  }
}
