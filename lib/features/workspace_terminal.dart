// [INPUT]: 旧梦会话、终端记录、服务器指令、区服菜单、方向和 GPS 图集。
// [OUTPUT]: 彩色正文、整项折行、地图横向滚动、快捷键、非阻塞问答与状态栏。
// [POS]: 工作台显示样式，共用原会话、发令队列及解析状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceTerminal on _WorkspaceState {
  Widget _terminalLine(GameEvent event) {
    const style = TextStyle(
      fontFamily: 'Consolas',
      fontFamilyFallback: Jianghu.reading,
      fontSize: 14,
      height: 1.4,
    );
    Widget line(String text) =>
        GameRichText(text, ansiOnly: true, style: style);
    if (widget.session.isAnsi) return line(event.text);
    if (event.kind == EventKind.map) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: line(event.text),
      );
    }
    if (!event.text.contains('│')) return line(event.text);
    return LayoutBuilder(
      builder: (context, bounds) {
        final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
        final columns = (bounds.maxWidth / (size * .57)).floor();
        return line(wrapTerminalColumns(event.text, columns));
      },
    );
  }

  Widget _terminalLayout() => LayoutBuilder(
    builder: (context, bounds) {
      final compact = bounds.maxWidth < 730;
      final short = bounds.maxHeight < 300;
      final side = compact && _terminalSideVisible && !short;
      return Padding(
        padding: EdgeInsets.all(compact ? 4 : 8),
        child: Column(
          spacing: 4,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (bounds.maxHeight > 145) _terminalBar(compact),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (!side) Expanded(child: _terminalMain(bounds.maxHeight)),
                  if (side) Expanded(child: _terminalSide()),
                  if (!compact && !short)
                    SizedBox(
                      width: (bounds.maxWidth * .29).clamp(260, 340),
                      child: _terminalSide(),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  void _terminalSettings(int index) => _refresh(() {
    _settingsIndexOnOpen = index;
    settingsOpen = true;
  });

  Widget _terminalBar(bool compact) {
    final s = widget.session;
    return Row(
      children: [
        Expanded(
          child: Text(
            _statusLabel(s),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (s.canReconnect)
          TextButton(onPressed: s.reconnect, child: const Text('重连')),
        if (compact)
          TextButton(
            onPressed: () =>
                _refresh(() => _terminalSideVisible = !_terminalSideVisible),
            child: Text(_terminalSideVisible ? '终端' : '地图与聊天'),
          ),
        if (!compact)
          TextButton.icon(
            onPressed: () => _terminalSettings(4),
            icon: const Icon(Icons.bolt, size: 16),
            label: const Text('触发器'),
          ),
        IconButton(
          tooltip: '机枢设置',
          icon: const Icon(Icons.settings_outlined, size: 18),
          onPressed: () => _terminalSettings(0),
        ),
        IconButton(
          tooltip: '切回工作台',
          icon: const Icon(Icons.dashboard_outlined, size: 18),
          onPressed: () => widget.setTerminalMode(false),
        ),
      ],
    );
  }

  Widget _terminalMain(double height) {
    final s = widget.session;
    final panel = s.panel;
    final prompt = _terminalPrompt;
    final interaction = prompt != null || panel?.catalogOperation != null;
    final showCommands =
        height > 300 &&
        _terminalCommandsVisible &&
        !interaction &&
        !s.ansiLoginPending;
    return Column(
      spacing: 4,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _terminalSurface(child: _eventLog(terminal: true))),
        if (panel != null && height > 180) _terminalReply(panel, height),
        if (panel == null &&
            _terminalMenu != null &&
            _terminalMenuPanel == null &&
            height > 240)
          _terminalRow([
            _terminalButton('返回', () => _refresh(() => _terminalMenu = null)),
            for (final item in _terminalMenu!) _terminalAction(item),
          ]),
        if (showCommands) ...[
          _terminalRow([
            for (final category in _navigationActions)
              _terminalButton(
                category.label,
                category.select,
                selected: category.active,
              ),
          ]),
          _terminalRow([
            for (final item in _commandSlots.items.whereType<GameAction>())
              _terminalAction(item),
            if (_commandSlots.extra case final extra?) _terminalAction(extra),
            for (final (label, order) in customShortcuts)
              if (order.isNotEmpty)
                _terminalButton(label, () => _terminalOrder(order)),
          ]),
        ],
        _commandComposer(terminal: true),
      ],
    );
  }

  Widget _terminalSurface({required Widget child}) => DecoratedBox(
    decoration: Jianghu.panelDecoration(
      context,
      color: Jianghu.raised(context),
      borderColor: Jianghu.line(context),
    ),
    child: child,
  );

  Widget _terminalSide() {
    final s = widget.session;
    final gps = s.canSend ? s.gps : s.activeGps;
    return LayoutBuilder(
      builder: (context, box) {
        final upper = _terminalSurface(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    for (final value in s.primaryPlayerStatus)
                      Text(
                        '${visibleText(value.name)} ${visibleText(value.value)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
                _terminalRow([
                  _terminalButton(
                    _terminalMapVisible ? '收起移动地图' : '显示移动地图',
                    () => _refresh(
                      () => _terminalMapVisible = !_terminalMapVisible,
                    ),
                  ),
                  for (final exit in _desktopRoomActions) _terminalAction(exit),
                ]),
                if (_terminalMapVisible) ...[
                  _roomDirections(height: 30),
                  if (gps != null)
                    ListenableBuilder(
                      listenable: gps,
                      builder: (context, _) {
                        if (gps.atlas.rooms.isEmpty)
                          return const SizedBox.shrink();
                        return Column(
                          children: [
                            SizedBox(
                              height: _terminalGpsExpanded ? 300 : 176,
                              child: GpsPanel.mapOnly(
                                key: ObjectKey(gps),
                                gps: gps,
                              ),
                            ),
                            _terminalButton(
                              _terminalGpsExpanded ? '缩小舆图' : '展开舆图',
                              () => _refresh(
                                () => _terminalGpsExpanded =
                                    !_terminalGpsExpanded,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                ],
                if (s.objects.isNotEmpty)
                  _terminalRow([
                    for (final item in s.objects) _terminalAction(item),
                  ]),
              ],
            ),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(64, box.maxHeight - 180),
              ),
              child: upper,
            ),
            Expanded(child: _terminalSurface(child: _chatPanel(mobile: false))),
          ],
        );
      },
    );
  }

  Widget _terminalRow(List<Widget> children) => children.isEmpty
      ? const SizedBox.shrink()
      : SizedBox(
          height: 32,
          child: ListView.separated(
            primary: false,
            scrollDirection: Axis.horizontal,
            itemCount: children.length,
            separatorBuilder: (_, _) => const SizedBox(width: 4),
            itemBuilder: (_, i) => children[i],
          ),
        );

  Widget _terminalButton(
    String label,
    VoidCallback press, {
    bool selected = false,
  }) => OutlinedButton(
    onPressed: press,
    style: OutlinedButton.styleFrom(
      backgroundColor: selected
          ? Theme.of(context).colorScheme.secondaryContainer
          : Jianghu.tile(context),
      foregroundColor: selected ? Jianghu.gold(context) : Jianghu.ink(context),
      side: BorderSide(color: Jianghu.line(context)),
      minimumSize: const Size(40, 30),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    child: _terminalCaption(label),
  );

  Widget _terminalCaption(String label) {
    const style = TextStyle(fontSize: 12);
    final text =
        (widget.session.isAnsi ? visibleText(label) : zjTerminalLabel(label))
            .replaceAll('\n', ' ');
    if (!text.contains('\x1b')) return Text(text, maxLines: 1, style: style);
    return GameRichText(
      text,
      ansiOnly: true,
      selectable: false,
      maxLines: 1,
      style: style,
    );
  }

  void _syncTerminalMenu() {
    final session = widget.session;
    if (_terminalMenu == null) return;
    if (!session.canSend ||
        !identical(_terminalMenuPanel, session.panel) ||
        _terminalMenuSource != null &&
            !identical(_terminalMenuSource, session.shortcuts) ||
        _terminalMenuRoom != session.roomRevision ||
        _terminalMenuGeneration != session.ansiAdapterContext.generation) {
      _terminalMenu = null;
      _terminalMenuPanel = null;
    }
  }

  Widget _terminalAction(GameAction item) =>
      _terminalButton(item.label, () => _selectTerminalAction(item));

  void _selectTerminalAction(GameAction item) {
    if (item.menu.isNotEmpty) {
      _refresh(() {
        _terminalMenu = item.menu;
        _terminalMenuSource = widget.session.shortcuts.contains(item)
            ? widget.session.shortcuts
            : null;
        _terminalMenuPanel = widget.session.panel;
        _terminalMenuRoom = widget.session.roomRevision;
        _terminalMenuGeneration = widget.session.ansiAdapterContext.generation;
      });
    } else {
      _terminalOrder(item.command);
    }
  }

  void _terminalOrder(String order) {
    final s = widget.session;
    if (order.isEmpty || s.ansiLoginPending || _terminalPrompt != null) return;
    if (_terminalMenu != null) _refresh(() => _terminalMenu = null);
    if (isRobotMenuCommand(order)) {
      _terminalSettings(4);
    } else if (order == '_ansi_settings' || order == '_settings') {
      _terminalSettings(3);
    } else if (order.contains(r'$txt#')) {
      s.openPanel(
        GameEvent(
          EventKind.panel,
          r'请输入内容$zj#' + order,
          panelPart: PanelPart.inputTemplate,
        ),
      );
    } else if (s.isAnsi && ansiListTarget(order) != null) {
      _sendCommand(order);
    } else if (order.startsWith('_')) {
      _tryCommand(() => s.send(order));
    } else {
      unawaited(_submitTyped(order));
    }
  }

  GameEvent? get _terminalPrompt {
    final panel = widget.session.panel;
    if (panel == null || panel.catalogOperation != null) return null;
    return panel.confirmation != null ||
            panel.panelPart == PanelPart.inputTemplate
        ? panel
        : null;
  }

  bool get _terminalSensitive {
    final prompt = _terminalPrompt;
    if (prompt == null) return false;
    final confirmation = prompt.confirmation;
    return _sensitivePrompt(prompt.text) ||
        (confirmation != null &&
            (_sensitivePrompt(confirmation.prompt) ||
                confirmation.orders.any(_sensitivePrompt)));
  }

  String get _terminalHint {
    final confirmation = _terminalPrompt?.confirmation;
    if (confirmation != null)
      return confirmation.quantity ? '输入数量，按回车确认' : '输入 y 确认或 n 取消';
    return _terminalSensitive ? '输入口令' : '输入回复，按回车发送';
  }

  Widget _terminalReply(GameEvent panel, double height) {
    final s = widget.session;
    final prompt = _terminalPrompt;
    final menu = identical(panel, _terminalMenuPanel) ? _terminalMenu : null;
    final question =
        prompt?.confirmation?.prompt ??
        (prompt == null ? '' : _inputParts(prompt.text).$1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (panel.catalogOperation != null && height > 320)
          SizedBox(
            height: math.min(240, height * .42),
            child: _CatalogForm(s, panel, key: ObjectKey(panel)),
          ),
        _terminalRow([
          if (menu != null)
            _terminalButton('返回', () => _refresh(() => _terminalMenu = null)),
          _terminalButton('取消', s.dismissPanel),
          if (prompt != null) ...[
            Center(child: _terminalCaption(question)),
            if (prompt.confirmation != null && !prompt.confirmation!.quantity)
              _terminalButton('确认', () => _answerTerminalPrompt('y')),
          ] else if (menu != null)
            for (final item in menu) _terminalAction(item)
          else ...[
            for (final fragment in s.panelOutput) ...[
              for (final item in fragment.actions) _terminalAction(item),
              for (final item in fragment.inventory ?? const <InventoryItem>[])
                if (item.actions.isNotEmpty)
                  _terminalAction(
                    GameAction(
                      key: item.id,
                      label: item.name,
                      command: '',
                      menu: item.actions,
                    ),
                  ),
            ],
            for (final page in s.scrollActions)
              _terminalButton(
                page.label,
                () => _tryCommand(() => s.turnPage(panel, page.command)),
              ),
            if (s.isAnsi)
              for (final item in s.ansiPanels.navigation) _terminalAction(item),
            if (s.isAnsi && s.ansiPanels.paging)
              _terminalButton('下一页', () => _terminalOrder('_ansi_next_page')),
          ],
        ]),
      ],
    );
  }

  void _answerTerminalPrompt(String value) {
    final panel = _terminalPrompt;
    if (panel == null || !identical(_lastTerminalPrompt, panel)) return;
    final confirmation = panel.confirmation;
    final answer = value.trim();
    if (answer.isEmpty) return;
    final List<String> orders;
    if (confirmation != null) {
      if (answer.toLowerCase() == 'n') {
        widget.session.dismissPanel();
        return;
      }
      if (confirmation.quantity
          ? !RegExp(r'^[1-9][0-9]*$').hasMatch(answer) ||
                int.tryParse(answer) == null
          : answer.toLowerCase() != 'y') {
        _commandRejected(_terminalHint);
        return;
      }
      orders = [
        for (final order in confirmation.orders)
          order.replaceAll(
            r'$N',
            confirmation.quantity ? answer : confirmation.initial,
          ),
      ];
    } else {
      final template = _inputParts(panel.text).$2;
      orders = [_resolveInputTemplate(template, value)];
    }
    if (_tryCommand(
      () => widget.session.submitTerminalReply(
        panel,
        orders,
        sensitive: _terminalSensitive,
      ),
    )) {
      _terminalAnswer.clear();
      _restoreCommandFocus(dialog: false);
    }
  }

  bool _terminalKey(KeyEvent event) {
    final s = widget.session;
    if (event is! KeyDownEvent ||
        !s.canSend ||
        s.ansiLoginPending ||
        _terminalPrompt != null ||
        !commandFocus.hasFocus ||
        command.text.isNotEmpty ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isShiftPressed ||
        HardwareKeyboard.instance.isMetaPressed)
      return false;
    final directions = {
      LogicalKeyboardKey.numpad7: 'northwest',
      LogicalKeyboardKey.numpad8: 'north',
      LogicalKeyboardKey.numpad9: 'northeast',
      LogicalKeyboardKey.numpad4: 'west',
      LogicalKeyboardKey.numpad5: 'look',
      LogicalKeyboardKey.numpad6: 'east',
      LogicalKeyboardKey.numpad1: 'southwest',
      LogicalKeyboardKey.numpad2: 'south',
      LogicalKeyboardKey.numpad3: 'southeast',
      LogicalKeyboardKey.numpadAdd: 'up',
      LogicalKeyboardKey.numpadSubtract: 'down',
    };
    final direction = directions[event.logicalKey];
    if (direction == null) return false;
    final exit = s.exits
        .where(
          (e) => e.key == direction || compassDirection(e.key) == direction,
        )
        .firstOrNull;
    _terminalOrder(exit?.command ?? direction);
    return true;
  }
}
