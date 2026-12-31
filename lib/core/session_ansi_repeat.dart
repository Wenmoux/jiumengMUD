// [INPUT]: 手动次数、已提交回包、原生确认窗与目录代次。
// [OUTPUT]: 有限逐次查询、成功计数、手动问询和取消回执排空。
// [POS]: 复用共享查询和 TCP 出口，不创建后台任务或自动回答问询。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAnsiRepeat on GameSession {
  void _closeAnsiPanelQuery() {
    if (!isAnsi || _ansiRefresh.backgroundSkillQuery) return;
    _cancelAnsiConfirmation();
    if (ansiPanels.paging && canSend && _writeAnsiCommand('q')) {
      _beginAnsiDrain();
    }
    _ansiRefresh.queuedPanel = null;
    _ansiRefresh.queuedReadOnly = false;
    _cancelAnsiRepeat();
    _cancelAnsiPanel();
  }

  bool _cancelAnsiConfirmation() {
    if (!ansiPanels.canAnswerConfirmation || !canSend) return false;
    _ansiRefresh.queryDispatch = true;
    try {
      if (!_writeAnsiCommand('n')) return false;
      _beginAnsiDrain();
      return true;
    } finally {
      _ansiRefresh.queryDispatch = false;
    }
  }

  void _cancelAnsiRepeat() {
    if (_ansiRefresh.repeat == null) return;
    _ansiRefresh.repeat?.next?.cancel();
    _ansiRefresh.repeat = null;
    ansiPanels.relatedActions = ansiPanels.relatedActions
        .where((a) => a.key != 'repeat_stop')
        .toList();
  }

  bool _requestAnsiRepeatedPanel(
    String order,
    int count, {
    required String title,
    required String success,
    required List<GameAction> relatedActions,
    CatalogRequest? origin,
    String? objectId,
  }) {
    if (count < 1 || count > 80) return false;
    _cancelAnsiRepeat();
    if (!requestAnsiPanel(
      order,
      title: '$title · 0/$count',
      relatedActions: relatedActions,
      origin: origin,
      objectId: objectId,
    )) {
      return false;
    }
    final repeat = _ansiRefresh.repeat = _AnsiPanelRepeat(
      order,
      title,
      count,
      success,
      _generation,
      roomRevision,
      ansiPanels.revision,
    );
    ansiPanels.relatedActions = [
      ...relatedActions,
      GameAction(
        key: 'repeat_stop',
        label: '停止本次',
        command: '_ansi_repeat_stop ${repeat.id}',
      ),
    ];
    _publishAnsiPanel();
    return true;
  }

  void _updateAnsiRepeat() {
    final repeat = _ansiRefresh.repeat;
    if (repeat == null || ansiPanels.waiting) return;
    final request = _ansiRefresh.catalogRequest;
    if (ansiPanels.failure != null ||
        request == null ||
        !catalogLedger.current(request) ||
        repeat.query != ansiPanels.revision ||
        repeat.room != roomRevision ||
        repeat.generation != _generation) {
      _cancelAnsiRepeat();
      return;
    }
    if (ansiPanels.confirmationPrompt != null || repeat.handled) return;
    repeat.handled = true;
    unawaited(
      _completeAnsiRepeat(repeat, request, visibleText(ansiPanels.source)),
    );
  }

  Future<void> _completeAnsiRepeat(
    _AnsiPanelRepeat repeat,
    CatalogRequest request,
    String source,
  ) async {
    var success = false;
    try {
      success =
          await matchMessageRegex(repeat.success, source, multiline: true) !=
          null;
    } on TimeoutException {
      notice = '成功回执匹配超时，已停止本次后续发令。';
    } on Object catch (error) {
      notice = '成功回执匹配失败（${error.runtimeType}），已停止本次后续发令。';
    }
    if (!identical(_ansiRefresh.repeat, repeat) ||
        repeat.query != ansiPanels.revision ||
        repeat.room != roomRevision ||
        repeat.generation != _generation) {
      return;
    }
    if (!catalogLedger.current(request)) {
      _cancelAnsiRepeat();
      return;
    }
    if (success) repeat.completed++;
    ansiPanels.title =
        '${repeat.title} · '
        '${success && repeat.completed == repeat.total
            ? '完成 '
            : success
            ? ''
            : '已停止 '}'
        '${repeat.completed}/${repeat.total}';
    if (!success || repeat.completed >= repeat.total) {
      if (!success) notice = '未收到成功回执，已停止本次后续发令。';
      _cancelAnsiRepeat();
      _publishAnsiPanel();
      return;
    }
    repeat.next = Timer(const Duration(milliseconds: 500), () {
      if (!identical(_ansiRefresh.repeat, repeat)) return;
      if (_disposed ||
          !canSend ||
          repeat.generation != _generation ||
          repeat.room != roomRevision ||
          repeat.query != ansiPanels.revision ||
          !identical(panel, _ansiRefresh.anchor)) {
        _cancelAnsiRepeat();
        return;
      }
      if (!requestAnsiPanel(
        repeat.command,
        title: '${repeat.title} · ${repeat.completed}/${repeat.total}',
        relatedActions: ansiPanels.relatedActions,
        origin: _ansiRefresh.catalogRequest,
      )) {
        _cancelAnsiRepeat();
        return;
      }
      repeat.query = ansiPanels.revision;
      repeat.handled = false;
    });
    _publishAnsiPanel();
  }

  bool _isAnsiQueryInput(String order) =>
      order.startsWith('_ansi_confirm ') ||
      order.startsWith('_ansi_repeat_stop ') ||
      ansiPanels.confirmationPrompt != null;

  bool _handleAnsiQueryInput(String order) {
    final stopping = RegExp(r'^_ansi_repeat_stop ([0-9]+)$').firstMatch(order);
    if (stopping != null) {
      final repeat = _ansiRefresh.repeat;
      if (repeat == null || stopping[1] != '${repeat.id}') return false;
      if (ansiPanels.confirmationPrompt != null) {
        return _handleAnsiQueryInput('_ansi_confirm ${ansiPanels.revision} n');
      }
      ansiPanels.title =
          '${repeat.title} · 已停止 ${repeat.completed}/${repeat.total}';
      _cancelAnsiRepeat();
      _publishAnsiPanel();
      _notify();
      return true;
    }
    final reply = RegExp(r'^_ansi_confirm ([0-9]+) ([yn])$').firstMatch(order);
    final answer = reply?[2] ?? (order == 'y' || order == 'n' ? order : null);
    if (ansiPanels.confirmationPrompt == null ||
        ansiPanels.sourceRoomRevision != roomRevision ||
        (reply != null && reply[1] != '${ansiPanels.revision}')) {
      return false;
    }
    if (!ansiPanels.canAnswerConfirmation) {
      notice = '服务端正在更新问询，请等完整问题后再确认。';
      _notify();
      return false;
    }
    if (answer == null) {
      notice = '请先确认或取消当前问询。';
      _notify();
      return false;
    }
    if (answer == 'n') {
      if (!_cancelAnsiConfirmation()) return false;
      _cancelAnsiRepeat();
      ansiPanels.clear();
      closePanel();
      return true;
    }
    final repeat = _ansiRefresh.repeat;
    final sent = requestAnsiPanel(
      ansiPanels.command!,
      title: ansiPanels.title,
      relatedActions: ansiPanels.relatedActions,
      origin: _ansiRefresh.catalogRequest,
      dispatch: (_) => _writeAnsiCommand('y'),
    );
    if (sent && repeat != null && identical(_ansiRefresh.repeat, repeat)) {
      repeat.query = ansiPanels.revision;
      repeat.handled = false;
    }
    return sent;
  }
}

class _AnsiPanelRepeat {
  _AnsiPanelRepeat(
    this.command,
    this.title,
    this.total,
    this.success,
    this.generation,
    this.room,
    this.query,
  ) : id = query;
  final String command, title;
  final int total, generation, room, id;
  final String success;
  int query, completed = 0;
  bool handled = false;
  Timer? next;
}
