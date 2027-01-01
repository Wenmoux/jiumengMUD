// [INPUT]: 共享互动区段、手输指令、发送结果与会话通知。
// [OUTPUT]: 面板事务、分号指令整批发送、独立关闭指令和成功手输历史。
// [POS]: GameSession 的共享交互入口；单条 ANSI 保留面板分流，分号批次使用原文回包。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionTypedInput on GameSession {
  bool sendTyped(String input) {
    if (ansiLoginPending) return sendAnsiInput(input, sensitive: true);
    cancelTypedCommands();
    final command = input.trim();
    if (input.contains(';')) {
      if (!canSend) return false;
      if (!_validLine(input) || RegExp(r'[\x00-\x1f\x7f]').hasMatch(input)) {
        notice = '整批指令未发送：总长须不超过 8192 字，且不能含换行或控制字。';
        _notify();
        return false;
      }
      final orders = command
          .split(';')
          .map((order) => order.trim())
          .where((order) => order.isNotEmpty)
          .toList();
      if (orders.isEmpty || orders.any((order) => order.startsWith('_'))) {
        notice = '整批指令未发送：请填写游戏命令，本地操作请从对应按钮执行。';
        _notify();
        return false;
      }
      if (phase == SessionPhase.demo) {
        if (!orders.every((order) => send(order))) return false;
      } else if (!_writeCommands(orders)) {
        return false;
      }
      _rememberCommand(command);
      if (isAnsi) _cancelAnsiRepeat();
      if (commandEcho && phase != SessionPhase.demo) {
        if (isAnsi) {
          _commitAnsiLine(_ansiTerminal?.current ?? '');
          _ansiTerminal?.finishInput();
        }
        _apply(GameEvent(EventKind.text, '› $command'));
      }
      _notify();
    } else {
      if (isAnsi) return sendAnsiInput(input);
      if (!send(command)) return false;
    }
    _recordHistory(command);
    return true;
  }

  List<GameAction> get scrollActions =>
      !isAnsi && panel?.panelPart == PanelPart.scroll
      ? ZjProtocol.scrollActions
      : const [];

  bool turnPage(GameEvent expected, String direction) {
    if (!scrollActions.any((action) => action.command == direction))
      return false;
    return submitPanel(expected, [direction], keepOpen: true);
  }

  void _recordHistory(String command) {
    commandHistory.remove(command);
    _append(commandHistory, command, 30);
  }

  bool submitTerminalReply(
    GameEvent expected,
    List<String> orders, {
    required bool sensitive,
  }) {
    if (ansiLoginPending || !submitPanel(expected, orders, echo: !sensitive)) {
      return false;
    }
    if (!sensitive &&
        orders.length == 1 &&
        !orders.first.trimLeft().startsWith('_')) {
      _recordHistory(orders.first);
    }
    return true;
  }
}

abstract class _SessionPanelStore extends ChangeNotifier {
  GameEvent? panel;
  List<GameEvent> panelOutput = [];
  List<InventoryItem> _inventory = const [];
  List<InventoryItem> get inventoryItems => _inventory;
  String? panelCommand;
  String? _lastCommand;
  int get roomRevision;
  set roomRevision(int value);
  int mapRoomRevision = 0;
  bool get _alive;

  bool get canSend;
  bool send(String command, {bool echo = true, bool manual = true});
  bool _validLine(String command);
  void onPanelClosed() {}
  String? get cancelPanelCommand => null;

  void _mergePanel(GameEvent event) {
    if (event.inventory case final items?) {
      _inventory = List.unmodifiable(items);
    }
    final part = event.panelPart;
    if (part == PanelPart.body) panelCommand = _lastCommand;
    if (part == PanelPart.map) mapRoomRevision = roomRevision;
    bool primary(PanelPart? part) =>
        part == PanelPart.primaryActions ||
        part == PanelPart.inventoryCategories;
    final secondary = part == PanelPart.secondaryActions;
    if (primary(part) || secondary) {
      panelOutput = [
        for (final previous in panelOutput)
          if (previous.panelPart == PanelPart.body ||
              (secondary
                  ? primary(previous.panelPart)
                  : previous.panelPart == PanelPart.secondaryActions))
            previous,
        event,
      ];
    } else {
      panelOutput = [event];
    }
    panel = event;
  }

  void openPanel(GameEvent event) {
    if (!_alive) return;
    _mergePanel(event);
    notifyListeners();
  }

  bool submitPanel(
    GameEvent expected,
    List<String> orders, {
    bool keepOpen = false,
    bool echo = true,
  }) {
    if (!identical(panel, expected) ||
        !canSend ||
        orders.isEmpty ||
        !orders.every(_validLine)) {
      return false;
    }
    for (var index = 0; index < orders.length; index++) {
      if (!send(orders[index], echo: echo)) {
        // 若前序命令已提交，旧面板不可再整批重试。
        if (index > 0 && identical(panel, expected)) closePanel();
        return false;
      }
    }
    if (!keepOpen && identical(panel, expected)) closePanel();
    return true;
  }

  void dismissPanel() {
    final active = panel;
    if (active == null) return;
    final order =
        cancelPanelCommand ??
        (active.panelPart == PanelPart.scroll
            ? 'q'
            : active.confirmation?.cancel);
    if (order != null && order.isNotEmpty) send(order, manual: false);
    if (identical(panel, active)) closePanel();
  }

  void closePanel() {
    if (!_alive) return;
    onPanelClosed();
    panel = null;
    panelOutput = [];
    panelCommand = null;
    notifyListeners();
  }

  void _rememberCommand(String command) => _lastCommand = command.trim();
}
