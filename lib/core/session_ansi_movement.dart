// [INPUT]: 已写入的 ANSI 指令、端点与适配包、场景出口和 GPS 方向词。
// [OUTPUT]: 移动后合并观察请求，显式观察取消待发请求，查询期间延后刷新。
// [POS]: 会话环境刷新策略。自动观察沿用当前连接，保留 GPS 在途状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension _AnsiMovement on GameSession {
  bool get _refreshAfterMove =>
      _effectiveAnsiAdapter?.lines.refreshAfterMove ??
      (_effectiveAnsiAdapter?.id == 'ydzs-ansi' ||
          connectionAddress.trim() == '115.29.226.27' &&
              connectionPort == 5555);

  bool _isAnsiMovement(String order) =>
      GpsEdge.isDirection(order) || exits.any((exit) => exit.command == order);

  void _trackAnsiMovement(List<String> orders) {
    if (ansiRawMode || ansiPanels.paging || _ansiRefresh.queryDispatch) return;
    for (final line in orders.reversed) {
      final order = line.trim();
      if (order == 'look' || order == 'l') {
        _ansiRefresh.look?.cancel();
        return;
      }
      if (_isAnsiMovement(order) ||
          RegExp(r'^(?:fly|enter|out)\s+\S+$').hasMatch(order)) {
        _scheduleAnsiLook(afterMove: true);
        return;
      }
    }
  }

  void _scheduleAnsiLook({bool afterMove = false}) {
    if (ansiRawMode) return;
    final generation = _generation;
    _ansiRefresh.look?.cancel();
    _ansiRefresh.look = Timer.periodic(const Duration(milliseconds: 250), (
      timer,
    ) {
      if (_disposed ||
          generation != _generation ||
          !isAnsi ||
          !canSend ||
          ansiRawMode ||
          afterMove && !_refreshAfterMove) {
        timer.cancel();
        return;
      }
      if (_ansiQueryBusy) {
        if (timer.tick >= 60) timer.cancel();
        return;
      }
      timer.cancel();
      _writeAnsiCommand('look', sceneRefresh: true);
    });
  }
}
