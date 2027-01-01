// [INPUT]: ClientSessions、会话状态、档案线路作用域、区服名册及多账号偏好。
// [OUTPUT]: 多账号快照聚合、排序、告警判定、同心群令错峰群发与编队批量上号调度。
// [POS]: UI 层多账号协调器；通过只读监听同步后台角色状态，不修改 lib/core/。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/client_sessions.dart';
import '../core/models.dart';
import '../core/protocol/ansi_profile.dart';
import '../core/session.dart';
import '../preferences/multi_account_preferences.dart';
import '../preferences/preferences.dart';

enum AccountRunTone { active, calm, combat, warning, offline }

class MultiAccountSnapshot {
  const MultiAccountSnapshot({
    required this.session,
    required this.selected,
    required this.entered,
    required this.displayName,
    required this.realmName,
    required this.realmShort,
    required this.protocolTag,
    required this.room,
    required this.phase,
    required this.online,
    required this.reconnecting,
    required this.hpRatio,
    required this.hpText,
    required this.mpRatio,
    required this.mpText,
    required this.statusShort,
    required this.statusLabel,
    required this.tone,
    required this.isAlert,
    required this.lowHp,
    required this.robotRunning,
    required this.unreadChat,
    required this.recentLogs,
    required this.portraitAsset,
    this.playerAvatar = 'default',
    required this.pinned,
  });

  final GameSession session;
  final bool selected;
  final bool entered;
  final String displayName;
  final String realmName;
  final String realmShort;
  final String protocolTag;
  final String room;
  final SessionPhase phase;
  final bool online;
  final bool reconnecting;
  final double? hpRatio;
  final String hpText;
  final double? mpRatio;
  final String mpText;
  final String statusShort;
  final String statusLabel;
  final AccountRunTone tone;
  final bool isAlert;
  final bool lowHp;
  final bool robotRunning;
  final int unreadChat;
  final List<String> recentLogs;
  final String portraitAsset;
  final String playerAvatar;
  final bool pinned;

  String get realmGroupKey => '$protocolTag|$realmName';
}

final _fallbackPortraits = <String>[
  for (final id in playerAvatarIds)
    if (id != 'default') 'assets/portraits/player/$id.webp',
];

class MultiAccountController extends ChangeNotifier {
  MultiAccountController({
    required this.sessions,
    this.openAccountsPicker,
    this.connectProfileKeys,
    MultiAccountConfig? initialConfig,
  }) : _config = initialConfig ?? const MultiAccountConfig() {
    sessions.addListener(_onSessionsChanged);
    _syncSessionListeners();
    if (initialConfig == null) {
      unawaited(_loadSavedData());
    } else {
      unawaited(refreshSavedProfiles());
    }
  }

  final ClientSessions sessions;
  final VoidCallback? openAccountsPicker;
  final Future<void> Function(List<String> keys)? connectProfileKeys;

  MultiAccountConfig _config;
  MultiAccountConfig get config => _config;

  final _sessionListeners = <GameSession, VoidCallback>{};
  final _order = <GameSession>[];
  final _entered = <GameSession>{};
  final _pinned = <GameSession>{};
  final _seenChatCount = <GameSession, int>{};
  final _unreadChat = <GameSession, int>{};
  final _lastCombatRevision = <GameSession, int>{};
  final _combatRecentAt = <GameSession, DateTime>{};
  final _combatExpiryTimers = <GameSession, Timer>{};
  final _snapshotCache =
      <GameSession, ({String key, MultiAccountSnapshot snapshot})>{};
  final _realmLabelByHost = <String, String>{};
  List<SavedConnectionProfile> _savedProfiles = const [];
  bool _workspaceOverlayActive = false;
  String _playerAvatar = 'default';

  String get playerAvatar => _playerAvatar;

  void setPlayerAvatar(String avatar) {
    final cleaned = avatar.trim().isEmpty ? 'default' : avatar.trim();
    if (_playerAvatar == cleaned) return;
    _playerAvatar = cleaned;
    notifyListeners();
  }

  bool _broadcastRunning = false;
  bool _disposed = false;
  bool _notifyScheduled = false;
  final _settingsOpeners = <GameSession, VoidCallback>{};
  final structure = ChangeNotifier();
  GameSession? _lastSelected;
  bool _lastEntered = false;

  List<SavedConnectionProfile> get savedProfiles => _savedProfiles;
  bool get workspaceOverlayActive => _workspaceOverlayActive;
  bool get broadcastRunning => _broadcastRunning;

  void registerSettingsOpener(GameSession session, VoidCallback opener) {
    _settingsOpeners[session] = opener;
  }

  void unregisterSettingsOpener(GameSession session, VoidCallback opener) {
    if (identical(_settingsOpeners[session], opener)) {
      _settingsOpeners.remove(session);
    }
  }

  bool get canOpenActiveSettings =>
      _settingsOpeners.containsKey(sessions.selected);

  void openActiveSettings() {
    _settingsOpeners[sessions.selected]?.call();
  }

  List<GameSession> get orderedSessions {
    _reconcileOrder();
    return List.unmodifiable(_order);
  }

  bool isEntered(GameSession s) =>
      _entered.contains(s) ||
      (identical(s, sessions.selected) && sessions.entered);

  List<GameSession> get enteredSessions => [
    for (final s in orderedSessions)
      if (isEntered(s)) s,
  ];

  int get onlineCount => sessions.all
      .where(
        (s) => s.phase == SessionPhase.playing || s.phase == SessionPhase.demo,
      )
      .length;

  int get alertCount => snapshots.where((s) => s.isAlert).length;

  bool get hasMultiple => sessions.all.length > 1;

  List<MultiAccountSnapshot> get snapshots {
    _reconcileOrder();
    return [for (final s in _order) snapshotFor(s)];
  }

  /// 副号监看列表：排除当前主号，置顶副号优先，其余按玉签顺序排列。
  List<MultiAccountSnapshot> get secondarySnapshots {
    final active = sessions.selected;
    final list = [
      for (final snap in snapshots)
        if (!identical(snap.session, active)) snap,
    ];
    list.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (a.isAlert != b.isAlert) return a.isAlert ? -1 : 1;
      return 0;
    });
    return list;
  }

  Future<void> _loadSavedData() async {
    final loaded = await MultiAccountStorage.instance.load();
    if (_disposed) return;
    _config = loaded;
    await refreshSavedProfiles();
    _notifySafe();
  }

  Future<void> refreshSavedProfiles() async {
    try {
      final list = await ClientPreferences.instance.savedConnectionProfiles();
      if (_disposed) return;
      _savedProfiles = list;
      _realmLabelByHost.clear();
      for (final p in list) {
        final scope = AnsiProfile.scopeFor(p.mode, p.profile);
        final hostKey = '$scope|${p.host.toLowerCase()}:${p.port}';
        final label = defaultConnectionDisplayName(p.name, p.profile, p.host);
        if (label.isNotEmpty) {
          _realmLabelByHost[hostKey] = label;
        }
        final acctKey = '$hostKey|${p.account.toLowerCase()}';
        if (label.isNotEmpty) {
          _realmLabelByHost[acctKey] = label;
        }
      }
      _notifySafe();
    } on Object {
      /* 忽略读取失败，保留已有展示名。 */
    }
  }

  void setWorkspaceOverlayActive(bool active) {
    if (_workspaceOverlayActive == active) return;
    _workspaceOverlayActive = active;
    _notifySafe();
  }

  void _onSessionsChanged() {
    final next = sessions.selected;
    final entered = sessions.entered;
    if (identical(_lastSelected, next) &&
        _lastEntered == entered &&
        _sessionListeners.length == sessions.all.length)
      return;
    _lastSelected = next;
    _lastEntered = entered;
    _syncSessionListeners();
    if (entered) {
      _entered.add(next);
    } else {
      _entered.remove(next);
    }
    _unreadChat[sessions.selected] = 0;
    _seenChatCount[sessions.selected] = sessions.selected.chat.length;
    _notifySafe();
    structure.notifyListeners();
  }

  void _syncSessionListeners() {
    final current = sessions.all.toSet();
    final stale = [
      for (final s in _sessionListeners.keys)
        if (!current.contains(s)) s,
    ];
    for (final s in stale) {
      final listener = _sessionListeners.remove(s);
      if (listener != null) s.removeListener(listener);
      _order.remove(s);
      _entered.remove(s);
      _pinned.remove(s);
      _seenChatCount.remove(s);
      _unreadChat.remove(s);
      _lastCombatRevision.remove(s);
      _combatRecentAt.remove(s);
      _combatExpiryTimers.remove(s)?.cancel();
      _snapshotCache.remove(s);
      _settingsOpeners.remove(s);
    }
    for (final s in sessions.all) {
      if (_sessionListeners.containsKey(s)) continue;
      _order.add(s);
      if (s.canSend || (identical(s, sessions.selected) && sessions.entered)) {
        _entered.add(s);
      }
      _seenChatCount[s] = s.chat.length;
      _unreadChat[s] = 0;
      _lastCombatRevision[s] = s.combatRevision;
      void onSessionUpdate() {
        final wasEntered = _entered.contains(s);
        if (s.canSend) _entered.add(s);
        if (!wasEntered && _entered.contains(s)) {
          structure.notifyListeners();
        }
        final prevCombat = _lastCombatRevision[s] ?? 0;
        if (s.combatRevision > prevCombat) {
          _lastCombatRevision[s] = s.combatRevision;
          _combatRecentAt[s] = DateTime.now();
          _scheduleCombatExpiry(s);
        }
        final chatLen = s.chat.length;
        final seen = _seenChatCount[s] ?? chatLen;
        if (identical(s, sessions.selected)) {
          _seenChatCount[s] = chatLen;
          _unreadChat[s] = 0;
        } else if (chatLen > seen) {
          _unreadChat[s] = (_unreadChat[s] ?? 0) + (chatLen - seen);
          _seenChatCount[s] = chatLen;
        } else if (chatLen < seen) {
          _seenChatCount[s] = chatLen;
        }
        _scheduleCoalescedNotify();
      }

      _sessionListeners[s] = onSessionUpdate;
      s.addListener(onSessionUpdate);
    }
    _reconcileOrder();
  }

  void _reconcileOrder() {
    final all = sessions.all;
    _order.removeWhere((s) => !all.contains(s));
    for (final s in all) {
      if (!_order.contains(s)) _order.add(s);
    }
  }

  void _scheduleCoalescedNotify() {
    if (_disposed || _notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  void _scheduleCombatExpiry(GameSession session) {
    _combatExpiryTimers.remove(session)?.cancel();
    final started = _combatRecentAt[session];
    if (started == null) return;
    final remaining =
        const Duration(seconds: 20) - DateTime.now().difference(started);
    if (remaining <= Duration.zero) {
      _combatRecentAt.remove(session);
      _snapshotCache.remove(session);
      _notifySafe();
      return;
    }
    _combatExpiryTimers[session] = Timer(remaining, () {
      _combatExpiryTimers.remove(session);
      if (_disposed || !_combatRecentAt.containsKey(session)) return;
      _combatRecentAt.remove(session);
      _snapshotCache.remove(session);
      _notifySafe();
    });
  }

  void _notifySafe() {
    if (!_disposed) notifyListeners();
  }

  MultiAccountSnapshot snapshotFor(GameSession s) {
    final cacheKey = _snapshotCacheKey(s);
    final cached = _snapshotCache[s];
    if (cached?.key == cacheKey) return cached!.snapshot;
    final selected = identical(s, sessions.selected);
    final entered = isEntered(s);
    final displayName = _resolveCharacterName(s);
    final realmName = _resolveRealmName(s);
    final realmShort = _shortenRealm(realmName);
    final protocolTag = s.isAnsi ? 'ANSI' : 'ZJ';
    final online =
        s.phase == SessionPhase.playing || s.phase == SessionPhase.demo;
    final reconnecting =
        s.phase == SessionPhase.connecting ||
        s.phase == SessionPhase.signingIn ||
        s.reconnectPending;
    final vitals = _extractVitals(s);
    final lowHp =
        online &&
        vitals.hpRatio != null &&
        vitals.hpRatio! <= _config.lowHpThreshold;
    final unexpectedOffline =
        entered && !online && !reconnecting && s.phase == SessionPhase.closed;
    final isAlert = lowHp || unexpectedOffline;
    final robotRunning = s.automation.running;
    final recentCombat = _isRecentCombat(s);

    final (statusShort, statusLabel, tone) = switch ((
      lowHp,
      unexpectedOffline,
      reconnecting,
      online,
      robotRunning,
      recentCombat,
    )) {
      (true, _, _, _, _, _) => (
        '危',
        '血危 ${((vitals.hpRatio ?? 0) * 100).round()}%',
        AccountRunTone.warning,
      ),
      (_, true, _, _, _, _) => ('断线', '已断线', AccountRunTone.offline),
      (_, _, true, _, _, _) => ('连', '连接中', AccountRunTone.combat),
      (_, _, _, false, _, _) => ('待', '待入境', AccountRunTone.offline),
      (_, _, _, true, true, _) => ('挂', '挂机中', AccountRunTone.active),
      (_, _, _, true, false, true) => ('战', '战斗中', AccountRunTone.combat),
      _ => ('稳', '在线', AccountRunTone.calm),
    };

    final logs = <String>[];
    for (var i = s.log.length - 1; i >= 0 && logs.length < 5; i--) {
      final cleaned = visibleText(s.log[i].text)
          .replaceAll(r'$br#', ' ')
          .trim();
      if (cleaned.isNotEmpty) {
        logs.add(cleaned);
      }
    }
    final recentLogs = logs.reversed.toList(growable: false);

    final seed =
        (displayName.hashCode ^ realmName.hashCode ^ s.hashCode).abs() %
        _fallbackPortraits.length;

    final snapshot = MultiAccountSnapshot(
      session: s,
      selected: selected,
      entered: entered,
      displayName: displayName,
      realmName: realmName,
      realmShort: realmShort,
      protocolTag: protocolTag,
      room: visibleText(s.room).trim().isEmpty
          ? (online ? '江湖游历中' : '尚未入境')
          : visibleText(s.room).trim(),
      phase: s.phase,
      online: online,
      reconnecting: reconnecting,
      hpRatio: vitals.hpRatio,
      hpText: vitals.hpText,
      mpRatio: vitals.mpRatio,
      mpText: vitals.mpText,
      statusShort: statusShort,
      statusLabel: statusLabel,
      tone: tone,
      isAlert: isAlert,
      lowHp: lowHp,
      robotRunning: robotRunning,
      unreadChat: _unreadChat[s] ?? 0,
      recentLogs: recentLogs,
      portraitAsset: _fallbackPortraits.isEmpty
          ? ''
          : _fallbackPortraits[seed % _fallbackPortraits.length],
      playerAvatar: _playerAvatar,
      pinned: _pinned.contains(s),
    );
    _snapshotCache[s] = (key: cacheKey, snapshot: snapshot);
    return snapshot;
  }

  String _snapshotCacheKey(GameSession s) => [
    s.phase.name,
    s.terminalRevision,
    s.roomRevision,
    s.combatRevision,
    s.log.length,
    s.chat.length,
    s.connectionAddress,
    s.connectionPort,
    s.connectionAccount,
    s.reconnectPending,
    s.automation.running,
    _unreadChat[s] ?? 0,
    identical(s, sessions.selected),
    _pinned.contains(s),
    _config.lowHpThreshold,
    _playerAvatar,
    _isRecentCombat(s),
  ].join('|');

  bool _isRecentCombat(GameSession session) {
    final started = _combatRecentAt[session];
    return started != null &&
        DateTime.now().difference(started) < const Duration(seconds: 20);
  }

  String _resolveCharacterName(GameSession s) {
    for (final v in s.statusValues) {
      final label = v.name.split(RegExp(r'[.：:]')).first.trim();
      if (const {'姓名', '名字', '角色名'}.contains(label)) {
        final cleaned = visibleText(v.value).trim();
        if (cleaned.isNotEmpty) return cleaned;
      }
    }
    final acct = s.connectionAccount.trim();
    if (acct.isNotEmpty) return acct;
    if (s.phase == SessionPhase.demo) return '青衫客';
    return '待入境';
  }

  String _resolveRealmName(GameSession s) {
    if (s.realm != null && s.realm!.name.trim().isNotEmpty) {
      return visibleText(s.realm!.name).trim();
    }
    if (s.phase == SessionPhase.demo) return '离线江湖';
    final addr = s.connectionAddress.trim().toLowerCase();
    final mode = s.isAnsi ? s.ansiProfile.scope : 'zj';
    if (addr.isNotEmpty) {
      final acct = s.connectionAccount.trim().toLowerCase();
      for (final entry in _realmLabelByHost.entries) {
        if (entry.key.startsWith('$mode|$addr:') &&
            (acct.isEmpty || entry.key.endsWith('|$acct'))) {
          return entry.value;
        }
      }
      for (final entry in _realmLabelByHost.entries) {
        if (entry.key.startsWith('$mode|$addr:')) {
          return entry.value;
        }
      }
    }
    if (s.isAnsi) {
      final adapterName = s.activeAnsiAdapter?.name.trim() ?? '';
      if (adapterName.isNotEmpty) return adapterName;
      return addr.isNotEmpty ? addr : 'ANSI 区服';
    }
    return addr.isNotEmpty ? addr : '江湖区服';
  }

  String _shortenRealm(String full) {
    final text = full.trim();
    if (text.isEmpty) return '江湖';
    if (text.contains('离线')) return '离线';
    final chars = text.characters;
    return chars.length <= 2 ? text : chars.take(2).toString();
  }

  ({double? hpRatio, String hpText, double? mpRatio, String mpText})
  _extractVitals(GameSession s) {
    double? hpRatio;
    String hpText = '';
    double? mpRatio;
    String mpText = '';
    for (final v in s.primaryPlayerStatus) {
      final name = v.name.trim();
      final ratio = (v.current != null && v.maximum != null && v.maximum! > 0)
          ? (v.current! / v.maximum!).clamp(0.0, 1.0)
          : null;
      final label = visibleText(v.value).trim();
      if (hpRatio == null && (name == '气血' || name == '体力' || name == '生命')) {
        hpRatio = ratio;
        hpText = label;
      } else if (mpRatio == null &&
          (name == '内力' || name == '法力' || name == '精神')) {
        mpRatio = ratio;
        mpText = label;
      }
    }
    return (hpRatio: hpRatio, hpText: hpText, mpRatio: mpRatio, mpText: mpText);
  }

  void selectSession(GameSession target) {
    if (!sessions.all.contains(target)) return;
    _workspaceOverlayActive = false;
    _unreadChat[target] = 0;
    _seenChatCount[target] = target.chat.length;
    sessions.select(target);
  }

  void selectByIndex(int index) {
    final list = orderedSessions;
    if (index < 0 || index >= list.length) return;
    selectSession(list[index]);
  }

  void cycleSession({bool reverse = false}) {
    final list = orderedSessions;
    if (list.length <= 1) return;
    final current = list.indexOf(sessions.selected);
    final next = current < 0
        ? 0
        : (current + (reverse ? -1 : 1) + list.length) % list.length;
    selectSession(list[next]);
  }

  void reorderSession(int oldIndex, int newIndex) {
    _reconcileOrder();
    if (oldIndex < 0 || oldIndex >= _order.length) return;
    var target = newIndex;
    if (oldIndex < target) target -= 1;
    target = target.clamp(0, _order.length - 1);
    final moved = _order.removeAt(oldIndex);
    _order.insert(target, moved);
    structure.notifyListeners();
    _notifySafe();
  }

  void togglePinMonitor(GameSession target) {
    if (_pinned.contains(target)) {
      _pinned.remove(target);
    } else {
      _pinned.add(target);
    }
    _notifySafe();
  }

  void closeSession(GameSession target) {
    if (!sessions.all.contains(target)) return;
    sessions.close(target);
  }

  void leaveSession(GameSession target) {
    if (!sessions.all.contains(target)) return;
    _entered.remove(target);
    if (identical(target, sessions.selected)) {
      sessions.leave();
    } else {
      target.disconnect();
      structure.notifyListeners();
      _notifySafe();
    }
  }

  bool sendDirectCommand(GameSession target, String command) {
    final text = command.trim();
    if (text.isEmpty || !target.canSend) return false;
    final parts = text
        .split(';')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    var ok = false;
    for (final part in parts) {
      if (target.send(part)) ok = true;
    }
    return ok;
  }

  bool quickHeal(GameSession target) =>
      sendDirectCommand(target, _config.healCommand);

  bool togglePauseBot(GameSession target) {
    if (target.automation.running) {
      target.automation.stopRobot('多号面板已暂停挂机');
      _notifySafe();
      return true;
    }
    return sendDirectCommand(target, 'halt');
  }

  Future<bool> reconnectSession(GameSession target) async {
    if (target.canReconnect) {
      await target.reconnect();
      _notifySafe();
      return true;
    }
    return false;
  }

  Future<int> broadcastCommand(
    String rawCommand,
    List<GameSession> targets,
  ) async {
    final text = rawCommand.trim();
    if (text.isEmpty || targets.isEmpty) return 0;
    final runnable = [
      for (final s in targets)
        if (sessions.all.contains(s) && s.canSend) s,
    ];
    if (runnable.isEmpty) return 0;
    _broadcastRunning = true;
    _notifySafe();
    var sentCount = 0;
    try {
      for (var i = 0; i < runnable.length; i++) {
        if (_disposed) break;
        final target = runnable[i];
        if (sendDirectCommand(target, text)) {
          sentCount++;
        }
        if (i + 1 < runnable.length && _config.staggerMs > 0) {
          await Future<void>.delayed(Duration(milliseconds: _config.staggerMs));
        }
      }
    } finally {
      _broadcastRunning = false;
      _notifySafe();
    }
    return sentCount;
  }

  Future<void> _updateConfig(MultiAccountConfig next) async {
    _config = next;
    _notifySafe();
    try {
      await MultiAccountStorage.instance.save(next);
    } on Object {
      /* 测试环境或只读目录忽略落盘异常。 */
    }
  }

  Future<void> setPcStyle(PcMultiAccountStyle style) =>
      _updateConfig(_config.copyWith(pcStyle: style));

  Future<void> setStaggerMs(int ms) =>
      _updateConfig(_config.copyWith(staggerMs: ms));

  Future<void> setSameRealmOnly(bool value) =>
      _updateConfig(_config.copyWith(sameRealmOnly: value));

  Future<void> setBroadcastExpanded(bool value) =>
      _updateConfig(_config.copyWith(broadcastExpanded: value));

  Future<void> setHealCommand(String command) =>
      _updateConfig(_config.copyWith(healCommand: command.trim()));

  Future<void> setLowHpThreshold(double threshold) =>
      _updateConfig(_config.copyWith(lowHpThreshold: threshold));

  Future<void> saveSquad(String name, List<String> profileKeys) async {
    final cleanName = name.trim();
    final cleanKeys = profileKeys
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toSet()
        .toList();
    if (cleanName.isEmpty || cleanKeys.isEmpty) return;
    final next = [
      ..._config.squads,
      MultiAccountSquad(
        id: 'sq_${DateTime.now().microsecondsSinceEpoch}',
        name: cleanName,
        profileKeys: cleanKeys,
      ),
    ];
    await _updateConfig(_config.copyWith(squads: next));
  }

  Future<void> deleteSquad(String id) async {
    final next = _config.squads.where((s) => s.id != id).toList();
    await _updateConfig(_config.copyWith(squads: next));
  }

  Future<void> launchSquad(MultiAccountSquad squad) async {
    final launcher = connectProfileKeys;
    if (launcher == null || squad.profileKeys.isEmpty) return;
    await launcher(squad.profileKeys);
  }

  @override
  void dispose() {
    _disposed = true;
    sessions.removeListener(_onSessionsChanged);
    for (final entry in _sessionListeners.entries) {
      entry.key.removeListener(entry.value);
    }
    _sessionListeners.clear();
    _settingsOpeners.clear();
    for (final timer in _combatExpiryTimers.values) {
      timer.cancel();
    }
    _combatExpiryTimers.clear();
    structure.dispose();
    super.dispose();
  }
}
