// [INPUT]: 独立 GameSession 的账号、端点与连接状态。
// [OUTPUT]: 角色会话选择、重复连接拦截及保活连接数。
// [POS]: 应用持有全部连接，切换工作台只改变当前选择。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'package:flutter/foundation.dart';

import 'session.dart';

class ClientSessions extends ChangeNotifier {
  ClientSessions() {
    add();
  }
  final _sessions = <GameSession>[];
  final _listeners = <GameSession, VoidCallback>{};
  final _entered = <GameSession>{};
  late GameSession selected;
  List<GameSession> _snapshot = const [];
  List<GameSession> get all => _snapshot;
  final liveCount = ValueNotifier<int>(0);
  bool get entered => _entered.contains(selected);

  GameSession add() {
    late final GameSession next;
    next = GameSession(
      accountInUse: (id) => _sessions.any(
        (s) => s != next && s.maintainsConnection && s.connectionIdentity == id,
      ),
    );
    var live = false;
    void changed() {
      if (next.canSend) _entered.add(next);
      if (live != next.maintainsConnection) {
        live = next.maintainsConnection;
        liveCount.value += live ? 1 : -1;
      }
      if (identical(selected, next)) notifyListeners();
    }

    _sessions.add(next);
    _snapshot = List.unmodifiable(_sessions);
    _listeners[next] = changed;
    next.addListener(changed);
    select(next);
    return next;
  }

  void select(GameSession session) {
    if (!_listeners.containsKey(session)) throw StateError('角色会话已经关闭');
    selected = session;
    notifyListeners();
  }

  void leave() {
    _entered.remove(selected);
    selected.disconnect();
  }

  void close(GameSession session) {
    final listener = _listeners.remove(session);
    if (listener == null) return;
    session.removeListener(listener);
    _sessions.remove(session);
    _snapshot = List.unmodifiable(_sessions);
    _entered.remove(session);
    session.dispose();
    liveCount.value = _sessions.where((s) => s.maintainsConnection).length;
    if (_sessions.isEmpty) {
      add();
      return;
    }
    select(identical(selected, session) ? _sessions.last : selected);
  }

  @override
  void dispose() {
    for (final entry in _listeners.entries) {
      entry.key.removeListener(entry.value);
      entry.key.dispose();
    }
    liveCount.dispose();
    super.dispose();
  }
}
