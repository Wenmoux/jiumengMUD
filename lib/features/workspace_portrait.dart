// [INPUT]: 会话场景、状态、消息、分类回调与共享控制区。
// [OUTPUT]: 共用房间页、单行自适应题头、可滚动传音、GPS 入口、状态条、多出口方向格及底部分类坞。
// [POS]: 手机保留原两行状态格；同方位坡道出口并列保留原命令。顶部传音保持原高度，消息槽位按视口锚定。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspacePortrait on _WorkspaceState {
  // 参考朝天阙 590×1220 竖屏画布按视口宽度同比换算（W/590）。
  double _portraitScale(double width) => (width / 590.0).clamp(0.56, 0.84);

  Widget _portraitLayout({required bool canSwitch}) => LayoutBuilder(
    key: const ValueKey('portrait-layout'),
    builder: (context, bounds) {
      final short = bounds.maxHeight < 570;
      final session = widget.session;
      final lowViewport = bounds.maxHeight < 400;
      final colors = Theme.of(context).colorScheme;
      final bulletinHeight = _bulletinHeight(context, short);
      final width = bounds.maxWidth;
      final scale = _portraitScale(width);
      return ColoredBox(
        color: Jianghu.paper(context),
        child: Column(
          spacing: short ? 3 : 4,
          children: [
            if (!lowViewport)
              Padding(
                padding: EdgeInsets.fromLTRB(6, short ? 7 : 12, 6, 0),
                child: SizedBox(
                  key: const ValueKey('portrait-bulletin'),
                  height: bulletinHeight,
                  child: _portraitBulletin(canSwitch, scale: scale),
                ),
              ),
            if (!lowViewport)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: KeyedSubtree(
                  key: const ValueKey('portrait-title'),
                  child: _portraitTitle(scale: scale, short: short),
                ),
              ),
            if (!lowViewport && !session.canSend)
              Text(
                _statusLabel(widget.session),
                style: TextStyle(color: colors.error),
              ),
            Expanded(
              key: const ValueKey('portrait-stage-row'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  spacing: 4,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!lowViewport)
                      SizedBox(
                        width: (width * .148).clamp(52.0, 68.0),
                        child: _portraitPeople(short: short, scale: scale),
                      ),
                    Expanded(
                      key: const ValueKey('portrait-stage-column'),
                      child: _portraitScene(short, scale: scale),
                    ),
                  ],
                ),
              ),
            ),
            if (!lowViewport)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _playerStatus(modern: false),
              ),
            _portraitQuickBar(short: short, scale: scale),
          ],
        ),
      );
    },
  );

  double _bulletinHeight(BuildContext context, bool short) => short
      ? math.min(
          widget.chatPreviewHeight,
          math.max(42.0, MediaQuery.textScalerOf(context).scale(13) * 2.4),
        )
      : widget.chatPreviewHeight;

  Widget _portraitWindowGrip({required bool resize, Widget? child}) {
    const channel = _WorkspaceState._windowChannel;
    return MouseRegion(
      cursor: resize
          ? SystemMouseCursors.resizeDownRight
          : SystemMouseCursors.move,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if ((event.buttons & kPrimaryButton) != 0) {
            channel.invokeMethod<void>('startPortraitDrag', resize);
          }
        },
        child:
            child ??
            Tooltip(
              message: '拖动调整窗口大小',
              child: const Padding(
                padding: EdgeInsets.all(5),
                child: Icon(Icons.south_east, size: 16),
              ),
            ),
      ),
    );
  }

  void _scrollBulletinToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _bulletinScroll.positions.length != 1) return;
      if (_followBulletin &&
          _bulletinScroll.position.maxScrollExtent - _bulletinScroll.offset >
              1) {
        _bulletinScroll.jumpTo(_bulletinScroll.position.maxScrollExtent);
      }
    });
  }

  Widget _portraitBulletin(bool canSwitch, {double scale = 0.661}) {
    final messages = widget.session.chat;
    final latest = messages.lastOrNull;
    if (!identical(_followedBulletin, latest)) {
      _scrollBulletinToLatest();
      _followedBulletin = latest;
    }
    final drag = canSwitch && defaultTargetPlatform == TargetPlatform.windows;
    final textSize = (15.8 * scale).clamp(10.0, 11.6);
    final bulletin = messages.isEmpty
        ? Align(
            alignment: Alignment.centerLeft,
            child: _portraitText(
              widget.session.roomNotice.isEmpty
                  ? '暂无消息'
                  : widget.session.roomNotice,
              size: textSize,
              color: Jianghu.muted(context),
            ),
          )
        : NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.depth == 0 &&
                  _bulletinScroll.positions.length == 1 &&
                  (notification is UserScrollNotification ||
                      _bulletinScroll.position.userScrollDirection !=
                          ScrollDirection.idle)) {
                _followBulletin = notification.metrics.extentAfter <= 2;
              }
              return false;
            },
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (_) {
                // 长消息首次进入视口后，列表会修正预估高度。
                _scrollBulletinToLatest();
                return false;
              },
              child: ListView.builder(
                key: const ValueKey('portrait-bulletin-history'),
                controller: _bulletinScroll,
                primary: false,
                padding: const EdgeInsets.symmetric(vertical: 4.5),
                itemCount: messages.length,
                itemBuilder: (_, index) => _portraitText(
                  messages[index].text,
                  size: textSize,
                  height: 1.28,
                  lines: null,
                ),
              ),
            ),
          );
    return DecoratedBox(
      decoration: Jianghu.panelDecoration(context, radius: 7),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 2, 5, 2),
        child: Row(
          children: [
            if (drag)
              _portraitWindowGrip(
                resize: false,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(Icons.drag_indicator, size: 15),
                ),
              ),
            Expanded(
              child: GestureDetector(
                key: const ValueKey('portrait-bulletin-tap'),
                behavior: HitTestBehavior.opaque,
                onTap: _openChat,
                child: bulletin,
              ),
            ),
            if (drag)
              IconButton(
                tooltip: '宽屏',
                icon: const Icon(Icons.desktop_windows_outlined, size: 16),
                onPressed: () => _setPortraitPreview(false),
              ),
          ],
        ),
      ),
    );
  }

  Widget _portraitTitle({double scale = 0.661, bool short = false}) {
    final session = widget.session;
    final actions = session.titleActions;
    final split = actions.length ~/ 2;
    final title = session.room.isEmpty ? '江湖见闻' : session.room;
    final sceneAction = session.shortcuts
        .where((action) => action.key == 'bs')
        .firstOrNull;
    final gold = Jianghu.gold(context);
    final btnFontSize = (15.0 * scale).clamp(9.5, 11.0);
    final titleFontSize = (21.5 * scale).clamp(13.0, 15.5);
    const barHeight = 28.0;
    Widget button(GameAction action) => Expanded(
      child: _portraitAction(
        action,
        height: barHeight,
        fontSize: btnFontSize,
        lines: 1,
      ),
    );

    return DecoratedBox(
      decoration: Jianghu.plaqueHeaderDecoration(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final gap = math.min(
              4.0,
              bounds.maxWidth / ((actions.length + 2) * 8),
            );
            return SizedBox(
              height: barHeight,
              child: Row(
                spacing: gap,
                children: [
                  for (final action in actions.take(split)) button(action),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _gpsButton(),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: InkWell(
                      onTap: sceneAction == null
                          ? null
                          : () => _sendCommand(sceneAction.command),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _portraitText(
                            title.replaceAll(RegExp(r'\s+'), ' '),
                            align: TextAlign.center,
                            size: titleFontSize,
                            bold: true,
                            color: gold,
                          ),
                        ),
                      ),
                    ),
                  ),
                  for (final action in actions.skip(split)) button(action),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _portraitPeople({bool short = false, double scale = 0.661}) {
    final actions = [
      ...widget.session.objects,
      ...widget.session.exits.where(
        (action) => compassDirection(action.key) == null,
      ),
    ];
    final fontSize = (15.0 * scale).clamp(9.5, 11.0);
    return _portraitFrame(
      actions.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: _portraitText(
                  '此间无人',
                  align: TextAlign.center,
                  lines: 2,
                  size: fontSize,
                  color: Jianghu.muted(context),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(2),
              itemCount: actions.length,
              separatorBuilder: (_, _) => const SizedBox(height: 2),
              itemBuilder: (_, index) => _portraitAction(
                actions[index],
                height: short ? 31 : 34,
                fontSize: fontSize,
                textHeight: 1.16,
              ),
            ),
    );
  }

  bool get _selectingBattle => const {
    'taolu reset',
    'mycmds reset',
  }.contains(widget.session.shortcutMenu);

  Widget _portraitScene(bool short, {double scale = 0.661}) => LayoutBuilder(
    builder: (context, scene) {
      final roomy = scene.maxHeight >= 420;
      final showDescription =
          scene.maxHeight >= 200 &&
          (widget.session.description.isNotEmpty ||
              (_observation != null && _observation?.command != 'look'));
      final separateControls = roomy;
      return Column(
        spacing: 3,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _roomPaperSlot(
            narrow: true,
            description: showDescription
                ? _sceneDescription(short || !roomy)
                : null,
            roomControls: !separateControls && scene.maxHeight >= 146
                ? _portraitControls(short, scale: scale)
                : null,
          ),
          if (separateControls) _portraitControls(short, scale: scale),
        ],
      );
    },
  );

  Widget _portraitControls(bool short, {double scale = 0.661}) {
    final session = widget.session;
    final dirHeight = short ? 24.0 : 28.0;
    // 三行方向与两行指令占同样高度，分类切换只替换控制区内容。
    final controlsHeight = dirHeight * 3 + 6;
    final cmdHeight = (controlsHeight - 3) / 2;
    final sideBtnHeight = (dirHeight * 3 + 3) / 2;
    final sideWidth = (64.0 * scale).clamp(38.0, 48.0);
    final sideFontSize = (15.2 * scale).clamp(9.5, 11.0);
    Widget deck(Widget child, {Key? key}) => DecoratedBox(
      key: key,
      decoration: Jianghu.panelDecoration(context, radius: 6),
      child: Padding(padding: const EdgeInsets.all(3), child: child),
    );
    if (commandOpen || _selectingBattle) {
      return deck(
        SizedBox(
          height: controlsHeight,
          child: _roomCommandGrid(cmdHeight, portrait: true, scale: scale),
        ),
        key: const ValueKey('portrait-command-region'),
      );
    }
    return deck(
      Row(
        spacing: 3,
        children: [
          Expanded(
            child: _roomDirections(height: dirHeight, spacing: 3, scale: scale),
          ),
          SizedBox(
            width: sideWidth,
            child: Column(
              spacing: 3,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _portraitTile(
                  '自定',
                  _showCustom,
                  height: sideBtnHeight,
                  fontSize: sideFontSize,
                ),
                if (session.panel != null)
                  _portraitTile(
                    '关闭',
                    _closeRoomControls,
                    height: sideBtnHeight,
                    fontSize: sideFontSize,
                  )
                else
                  _portraitTile(
                    '观察',
                    () => _sendCommand('look'),
                    height: sideBtnHeight,
                    fontSize: sideFontSize,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // b11 属于当前分类。未下发分类前，旧服也用它承载场景动作。
  GameAction? get _observation =>
      widget.session.shortcutMenu == null ? _slotEleven : null;

  GameAction? get _slotEleven => widget.session.shortcuts
      .where(
        (action) =>
            action.key == 'b11' &&
            (action.command.isNotEmpty || action.menu.isNotEmpty),
      )
      .firstOrNull;

  void _closeRoomControls() {
    widget.session.closePanel();
    _refresh(() {
      commandOpen = false;
      portraitGroup = null;
      editingCustomShortcut = null;
    });
  }

  Widget _emptySlotCell(double height) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ExcludeSemantics(
      child: Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Jianghu.well(context).withValues(alpha: dark ? .72 : .65),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: Jianghu.line(context).withValues(alpha: dark ? .36 : .48),
          ),
        ),
        child: Container(
          width: 4,
          height: 4,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Jianghu.muted(context).withValues(alpha: .28),
          ),
        ),
      ),
    );
  }

  Widget _roomDirections({
    required double height,
    double spacing = 3,
    double? scale,
  }) {
    final session = widget.session;
    final directions = <String, List<GameAction>>{};
    for (final action in session.exits) {
      final direction = compassDirection(action.key);
      if (direction != null) {
        directions.putIfAbsent(direction, () => []).add(action);
      }
    }
    for (final actions in directions.values) {
      actions.sort(
        (a, b) => _directionActionOrder(a).compareTo(_directionActionOrder(b)),
      );
    }
    final current = session.room.isEmpty ? '当前房间' : session.room;
    final fontSize = scale != null
        ? (14.8 * scale).clamp(9.2, 10.8)
        : height <= 25
        ? 9.5
        : height <= 33
        ? 10.5
        : 11.5;
    final roomFontSize = scale != null
        ? (17.2 * scale).clamp(10.0, 12.0)
        : fontSize;
    final lineHeight = scale != null ? 1.24 : 1.32;
    return Column(
      spacing: spacing,
      children: [
        for (final row in _WorkspaceState.compassRows)
          Row(
            spacing: spacing,
            children: [
              for (final key in row)
                Expanded(
                  child: key.isEmpty
                      ? _portraitTile(
                          current,
                          () => widget.terminalMode
                              ? _terminalOrder('look')
                              : _sendCommand('look'),
                          height: height,
                          fontSize: roomFontSize,
                          textHeight: lineHeight,
                          lines: 1,
                          selected: true,
                        )
                      : _directionCell(
                          directions[key] ?? const [],
                          height: height,
                          spacing: spacing,
                          fontSize: fontSize,
                          textHeight: lineHeight,
                        ),
                ),
            ],
          ),
      ],
    );
  }

  int _directionActionOrder(GameAction action) {
    final key = action.key.toLowerCase();
    if (key.endsWith('up')) return 1;
    if (key.endsWith('down')) return 2;
    return 0;
  }

  Widget _directionCell(
    List<GameAction> actions, {
    required double height,
    required double spacing,
    required double fontSize,
    required double textHeight,
  }) {
    if (actions.isEmpty) return _emptySlotCell(height);
    if (actions.length == 1) {
      return _portraitAction(
        actions.single,
        height: height,
        fontSize: fontSize,
        textHeight: textHeight,
      );
    }
    return Row(
      spacing: spacing,
      children: [
        for (final action in actions)
          Expanded(
            child: _portraitAction(
              action,
              height: height,
              fontSize: fontSize,
              textHeight: textHeight,
              lines: 1,
            ),
          ),
      ],
    );
  }

  String _dockLabel(String raw) {
    final label = visibleText(raw).trim();
    final characters = label.characters;
    return !label.contains('\n') && characters.length == 4
        ? '${characters.take(2)}\n${characters.skip(2)}'
        : label;
  }

  Widget _portraitQuickBar({bool short = false, double scale = 0.661}) {
    final navigation = _navigationActions;
    final btnHeight = short ? 34.0 : 40.0;
    final tabFontSize = short
        ? (16.5 * scale).clamp(10.0, 11.2)
        : (17.5 * scale).clamp(10.5, 12.0);
    final controls = <(String, VoidCallback, bool)>[
      for (final action in navigation)
        (
          _dockLabel(action.label),
          action.select,
          commandOpen && !_showingCustom && action.active,
        ),
      ('聊天', _openChat, false),
      ('设置', () => _sendCommand('_settings'), false),
    ];
    Widget button(int index) {
      final (label, onPressed, selected) = controls[index];
      final gold = Jianghu.gold(context);
      final dark = Theme.of(context).brightness == Brightness.dark;
      return SizedBox(
        height: btnHeight,
        child: TextButton(
          key: index < navigation.length
              ? ValueKey(navigation[index].key)
              : null,
          style: TextButton.styleFrom(
            minimumSize: Size.zero,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: selected
                ? gold
                : Jianghu.ink(context).withValues(alpha: .88),
            backgroundColor: selected
                ? Theme.of(context).colorScheme.secondaryContainer
                : Jianghu.well(context).withValues(alpha: dark ? .45 : .42),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
              side: BorderSide(
                color: selected
                    ? gold.withValues(alpha: .82)
                    : Jianghu.line(context).withValues(alpha: .35),
                width: selected ? 1.15 : 0.8,
              ),
            ),
          ),
          onPressed: onPressed,
          onLongPress: navigation.elementAtOrNull(index)?.edit,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontSize: tabFontSize,
                height: 1.10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    final input = IconButton(
      tooltip: '输入指令',
      icon: Icon(Icons.terminal_rounded, size: short ? 16 : 18),
      onPressed: _openCommandInput,
      style: IconButton.styleFrom(
        minimumSize: Size(0, btnHeight),
        padding: EdgeInsets.zero,
        backgroundColor: Jianghu.well(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
          side: BorderSide(color: Jianghu.gold(context).withValues(alpha: .48)),
        ),
        foregroundColor: Jianghu.gold(context),
      ),
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Jianghu.raised(context),
        border: Border(
          top: BorderSide(color: Jianghu.gold(context).withValues(alpha: .36)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .28 : .06),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
        child: _categoryBar(
          height: btnHeight,
          scrollKey: const ValueKey('portrait-ansi-categories'),
          leading: input,
          categories: List.generate(navigation.length, button),
          trailing: [button(navigation.length), button(navigation.length + 1)],
        ),
      ),
    );
  }

  Widget _portraitAction(
    GameAction action, {
    ValueChanged<String>? send,
    VoidCallback? edit,
    bool dock = false,
    double height = 36,
    double fontSize = 12,
    double textHeight = 1.24,
    int lines = 2,
  }) {
    final vitals = dock ? null : widget.session.vitalsFor(action.key);
    if (vitals != null) {
      return Tooltip(
        message: '${vitals.current} / ${vitals.limit}',
        child: InkWell(
          onTap: () => _activateServerAction(action.command),
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  LinearProgressIndicator(
                    value: (vitals.current / vitals.limit)
                        .clamp(0, 1)
                        .toDouble(),
                    minHeight: 5,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 3),
                  _portraitText(
                    '${visibleText(action.label)}  ${vitals.current.toStringAsFixed(0)} / ${vitals.limit.toStringAsFixed(0)}',
                    align: TextAlign.center,
                    lines: 1,
                    size: 11,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (action.menu.isEmpty) {
      final tile = _portraitTile(
        dock ? _dockLabel(action.label) : action.label,
        action.command.isEmpty
            ? null
            : () => (send ?? _activateServerAction)(action.command),
        edit: edit,
        height: height,
        fontSize: fontSize,
        textHeight: textHeight,
        lines: lines,
      );
      return edit == null
          ? tile
          : Tooltip(message: '${action.command} · 长按编辑', child: tile);
    }
    return PopupMenuButton<GameAction>(
      onSelected: (item) => _activateServerAction(item.command),
      itemBuilder: (_) => [
        for (final item in action.menu)
          PopupMenuItem(value: item, child: Text(visibleText(item.label))),
      ],
      child: _portraitTile(
        action.label,
        null,
        height: height,
        passive: true,
        fontSize: fontSize,
        textHeight: textHeight,
        lines: lines,
      ),
    );
  }

  Widget _portraitTile(
    String title,
    VoidCallback? tap, {
    required double height,
    bool selected = false,
    bool passive = false,
    double fontSize = 12,
    double textHeight = 1.24,
    int lines = 2,
    VoidCallback? edit,
  }) {
    final rawText = title.replaceAll(r'$br#', '\n').trim();
    final text = lines == 1 ? rawText.replaceAll(RegExp(r'\s+'), ' ') : rawText;
    final gold = Jianghu.gold(context);
    final label = _portraitText(
      text,
      align: TextAlign.center,
      lines: lines,
      size: fontSize,
      height: textHeight,
      bold: selected,
      color: selected ? gold : null,
    );
    return SizedBox(
      height: height,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(5),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: Jianghu.tileDecoration(context, selected: selected),
          child: InkWell(
            onTap: tap,
            onLongPress: edit,
            onSecondaryTap: edit,
            hoverColor: gold.withValues(alpha: .10),
            splashColor: gold.withValues(alpha: .16),
            child: Center(
              child: Opacity(
                opacity: tap != null || passive ? 1 : .45,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: fontSize <= 11 ? 1.5 : 3,
                  ),
                  child: lines == 1
                      ? FittedBox(fit: BoxFit.scaleDown, child: label)
                      : label,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _portraitLink(
    String title,
    VoidCallback onTap, {
    bool compact = false,
  }) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: Size(compact ? 26 : 30, compact ? 18 : 20),
      padding: EdgeInsets.symmetric(horizontal: compact ? 3.5 : 4, vertical: 1),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onPressed: onTap,
    child: _portraitText(
      title.replaceAll(r'$br#', '\n'),
      size: compact ? 10.5 : 11.5,
      lines: 2,
      height: 1.12,
      color: Theme.of(context).colorScheme.primary,
    ),
  );

  Widget _portraitFrame(Widget child) {
    return DecoratedBox(
      decoration: Jianghu.panelDecoration(context),
      child: child,
    );
  }

  Widget _portraitText(
    String text, {
    TextAlign? align,
    int? lines = 1,
    double size = 13,
    double height = 1.24,
    bool bold = false,
    Color? color,
  }) => Text.rich(
    gameTextSpan(text, Theme.of(context).brightness),
    textAlign: align,
    maxLines: lines,
    overflow: lines == null ? TextOverflow.visible : TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      height: height,
      leadingDistribution: TextLeadingDistribution.even,
      color: color ?? Theme.of(context).colorScheme.onSurface,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    ),
  );
}
