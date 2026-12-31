// [INPUT]: AutomationQuery 查询租约、AutomationData 来源索引及异步计时。
// [OUTPUT]: 基础运行租约、取消与等待，以及输入阻断的私有异常类型。
// [POS]: automation 的运行基础分部。机器人、触发器和发送批次共用租约。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

class _AutomationInputBlocked implements Exception {
  const _AutomationInputBlocked();
}

class _Run {
  _Run({this.planId, this.limit = 1, this.retryTimeout = false});
  final String? planId;
  final int limit;
  final bool retryTimeout;
  int restarts = 0;
  bool cancelled = false;
  int? catalogScene;
  final cleanup = <void Function()>{};
  final _queries =
      <String, ({bool Function() current, void Function() release})>{};
  int _newQueries = 0;

  void retainQuery(String command, AutomationQuery query) {
    if (!_queries.containsKey(command)) _newQueries++;
    _queries[command] = (current: query.current, release: query.cancel);
  }

  void releaseUnused(AutomationData data, Iterable<AutomationSources> items) {
    if (_newQueries < 64) return;
    _newQueries = 0;
    final live = data.sources..addAll(items.expand((origin) => origin.checks));
    _queries.removeWhere((_, lease) {
      if (live.contains(lease.current)) return false;
      lease.release();
      return true;
    });
  }

  void check() {
    if (cancelled) throw const FormatException('行事已停止');
  }

  void resetRound() {
    for (final lease in _queries.values) {
      lease.release();
    }
    _queries.clear();
    _newQueries = 0;
    catalogScene = null;
  }

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    final callbacks = [
      ...cleanup,
      for (final lease in _queries.values) lease.release,
    ];
    _queries.clear();
    cleanup.clear();
    for (final cancel in callbacks) {
      cancel();
    }
  }

  Future<void> wait(int milliseconds) async {
    check();
    final done = Completer<void>();
    final timer = Timer(Duration(milliseconds: milliseconds), done.complete);
    void abort() {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    }

    cleanup.add(abort);
    try {
      await done.future;
      check();
    } finally {
      cleanup.remove(abort);
    }
  }
}
