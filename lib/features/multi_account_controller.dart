// [INPUT]: ClientSessions、单会话快照缓存、区服档案与多账号偏好。
// [OUTPUT]: 会话与名册分层通知、顺序快照、告警统计、群令与编队调度。
// [POS]: 桌面与手机共享的多账号协调器，按会话合并脏数据。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../core/automation.dart';
import '../core/client_sessions.dart';
import '../core/models.dart';
import '../core/protocol/ansi_profile.dart';
import '../core/protocol/game_protocol.dart' show primaryStatusValues;
import '../core/session.dart';
import '../preferences/multi_account_preferences.dart';
import '../preferences/preferences.dart';

part 'multi_account_snapshot.dart';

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
    _lastSelected = sessions.selected;
    _lastEntered = sessions.entered;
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

  static const _refreshInterval = Duration(milliseconds: 16);
  final _accounts = <GameSession, _AccountState>{};
  final _order = <GameSession>[];
  late List<GameSession> _members;
  late List<GameSession> _orderedSessions;
  final _entered = <GameSession>{};
  final _pinned = <GameSession>{};
  final _dirty = <GameSession>{};
  final _changed = <GameSession>{};
  Timer? _refreshTimer;
  bool _overviewChanged = false;
  ({int online, int alerts})? _cachedCounts;
  List<MultiAccountSnapshot>? _snapshots;
  List<MultiAccountSnapshot>? _secondarySnapshots;
  final _realmLabelByHost = <String, String>{};
  List<SavedConnectionProfile> _savedProfiles = const [];
  bool _workspaceOverlayActive = false;
  String _playerAvatar = 'default';

  String get playerAvatar => _playerAvatar;

  void setPlayerAvatar(String avatar) {
    final cleaned = avatar.trim().isEmpty ? 'default' : avatar.trim();
    if (_playerAvatar == cleaned) return;
    _playerAvatar = cleaned;
    _dirty.addAll(_order);
    _flush();
  }

  bool _broadcastRunning = false;
  bool _disposed = false;
  final _settingsOpeners = <GameSession, VoidCallback>{};
  final _structure = _AccountSignal();
  final _overview = _AccountSignal();
  ChangeNotifier get structure => _structure;
  Listenable get overview => _overview;
  Listenable? changesFor(GameSession session) => _accounts[session];
  bool hasSession(GameSession session) => _accounts.containsKey(session);

  late GameSession _lastSelected;
  late bool _lastEntered;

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

  List<GameSession> get orderedSessions => _orderedSessions;

  bool isEntered(GameSession s) =>
      _entered.contains(s) ||
      (identical(s, sessions.selected) && sessions.entered);

  List<GameSession> get enteredSessions => [
    for (final s in orderedSessions)
      if (isEntered(s)) s,
  ];

  ({int online, int alerts}) get _counts {
    _refreshDirty();
    return _cachedCounts ??= (
      online: snapshots.where((s) => s.online).length,
      alerts: snapshots.where((s) => s.isAlert).length,
    );
  }

  int get onlineCount => _counts.online;
  int get alertCount => _counts.alerts;
  bool get hasMultiple => sessions.all.length > 1;

  List<MultiAccountSnapshot> get snapshots {
    _refreshDirty();
    return _snapshots ??= List.unmodifiable(_order.map(snapshotFor));
  }

  /// 置顶优先，同组内告警优先，同优先级保持玉签顺序。
  List<MultiAccountSnapshot> get secondarySnapshots {
    _refreshDirty();
    if (_secondarySnapshots != null) return _secondarySnapshots!;
    final groups = List.generate(4, (_) => <MultiAccountSnapshot>[]);
    for (final snap in snapshots) {
      if (snap.selected) continue;
      groups[(snap.pinned ? 0 : 2) + (snap.isAlert ? 0 : 1)].add(snap);
    }
    return _secondarySnapshots = List.unmodifiable(groups.expand((g) => g));
  }

  Future<void> _loadSavedData() async {
    final loaded = await MultiAccountStorage.instance.load();
    if (_disposed) return;
    _applyConfig(loaded);
    await refreshSavedProfiles();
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
      for (final s in _order) {
        final cached = _accounts[s]!.snapshot;
        if (cached != null && cached.realmName != _resolveRealmName(s)) {
          _dirty.add(s);
        }
      }
      _notifyOverview();
    } on Object {
      /* 忽略读取失败，保留已有展示名。 */
    }
  }

  void setWorkspaceOverlayActive(bool active) {
    if (_workspaceOverlayActive == active) return;
    _workspaceOverlayActive = active;
    _notifyOverview();
  }

  void _onSessionsChanged() {
    final next = sessions.selected;
    final previous = _lastSelected;
    final membersChanged = !identical(_members, sessions.all);
    final selectionChanged = !identical(previous, next);
    final enteredChanged = _lastEntered != sessions.entered;
    if (!membersChanged && !selectionChanged && !enteredChanged) return;
    _lastSelected = next;
    _lastEntered = sessions.entered;
    if (membersChanged) _syncSessionListeners();
    if (sessions.entered) {
      _entered.add(next);
    } else {
      _entered.remove(next);
    }
    _accounts[next]!.markRead();
    if (selectionChanged && hasSession(previous)) {
      _dirty.add(previous);
    }
    if (selectionChanged || enteredChanged) _dirty.add(next);
    _notifyOverview();
    _structure.emit();
  }

  void _syncSessionListeners() {
    _members = sessions.all;
    _cachedCounts = null;
    final current = _members.toSet();
    _order.removeWhere((s) => !current.contains(s));
    for (final s in _accounts.keys.toSet().difference(current)) {
      final account = _accounts.remove(s)!;
      _entered.remove(s);
      _pinned.remove(s);
      _dirty.remove(s);
      _changed.remove(s);
      _settingsOpeners.remove(s);
      account.emit();
      account.dispose();
    }
    for (final s in _members) {
      if (_accounts.containsKey(s)) continue;
      _order.add(s);
      if (s.canSend || (identical(s, sessions.selected) && sessions.entered)) {
        _entered.add(s);
      }
      _accounts[s] = _AccountState(s, () => _onSessionUpdate(s));
    }
    _invalidateOrder();
  }

  void _invalidateOrder() {
    _orderedSessions = List.unmodifiable(_order);
    _snapshots = null;
    _secondarySnapshots = null;
  }

  void _onSessionUpdate(GameSession s) {
    if (_disposed) return;
    if (identical(s, sessions.selected)) _accounts[s]!.markRead();
    _dirty.add(s);
    _refreshTimer ??= Timer(_refreshInterval, _flush);
    if (s.canSend && _entered.add(s)) _structure.emit();
  }

  MultiAccountSnapshot snapshotFor(GameSession s) {
    final account = _accounts[s]!;
    final previous = account.snapshot;
    final dirty = _dirty.remove(s);
    if (!dirty && previous != null) return previous;
    final next = account.refresh(
      selected: identical(s, sessions.selected),
      entered: isEntered(s),
      pinned: _pinned.contains(s),
      realmName: _resolveRealmName(s),
      playerAvatar: _playerAvatar,
      lowHpThreshold: _config.lowHpThreshold,
    );
    if (dirty && !identical(previous, next)) {
      // 同步读取可以提前消费脏标记，通知仍由本批次统一发出。
      _changed.add(s);
      _snapshots = null;
      _secondarySnapshots = null;
      if (previous == null ||
          previous.online != next.online ||
          previous.isAlert != next.isAlert) {
        _cachedCounts = null;
        _overviewChanged = true;
      } else if (previous.selected != next.selected ||
          previous.pinned != next.pinned ||
          previous.displayName != next.displayName ||
          previous.realmName != next.realmName ||
          previous.protocolTag != next.protocolTag) {
        _overviewChanged = true;
      }
    }
    return next;
  }

  void _refreshDirty() {
    if (_dirty.isEmpty) return;
    for (final session in _dirty.toList()) {
      snapshotFor(session);
    }
  }

  void _notifyOverview() {
    _overviewChanged = true;
    _flush();
  }

  void _flush() {
    if (_disposed) return;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _refreshDirty();
    if (_changed.isEmpty && !_overviewChanged) return;
    final changed = _changed.toList();
    _changed.clear();
    final overviewChanged = _overviewChanged;
    _overviewChanged = false;
    for (final s in changed) {
      _accounts[s]?.emit();
    }
    if (overviewChanged) _overview.emit();
    notifyListeners();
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

  void selectSession(GameSession target) {
    if (!hasSession(target)) return;
    final restoreChrome =
        _workspaceOverlayActive && identical(target, sessions.selected);
    _workspaceOverlayActive = false;
    sessions.select(target);
    if (restoreChrome) _notifyOverview();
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
    if (oldIndex < 0 || oldIndex >= _order.length) return;
    var target = newIndex;
    if (oldIndex < target) target -= 1;
    target = target.clamp(0, _order.length - 1);
    if (oldIndex == target) return;
    final moved = _order.removeAt(oldIndex);
    _order.insert(target, moved);
    _invalidateOrder();
    _structure.emit();
    _notifyOverview();
  }

  void togglePinMonitor(GameSession target) {
    if (!hasSession(target)) return;
    _dirty.add(target);
    if (_pinned.contains(target)) {
      _pinned.remove(target);
    } else {
      _pinned.add(target);
    }
    _notifyOverview();
  }

  void closeSession(GameSession target) {
    if (!hasSession(target)) return;
    sessions.close(target);
  }

  void leaveSession(GameSession target) {
    if (!hasSession(target)) return;
    _dirty.add(target);
    if (identical(target, sessions.selected)) {
      _entered.remove(target);
      sessions.leave();
    } else {
      target.disconnect();
      _entered.remove(target);
      _structure.emit();
      _notifyOverview();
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
      _flush();
      return true;
    }
    return sendDirectCommand(target, 'halt');
  }

  Future<bool> reconnectSession(GameSession target) async {
    if (target.canReconnect) {
      await target.reconnect();
      _flush();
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
        if (hasSession(s) && s.canSend) s,
    ];
    if (runnable.isEmpty) return 0;
    _broadcastRunning = true;
    _notifyOverview();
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
      _notifyOverview();
    }
    return sentCount;
  }

  void _applyConfig(MultiAccountConfig next) {
    if (_config.lowHpThreshold != next.lowHpThreshold) {
      for (final s in _order) {
        final snap = _accounts[s]!.snapshot;
        if (snap != null &&
            snap.online &&
            snap.hpRatio != null &&
            snap.lowHp != (snap.hpRatio! <= next.lowHpThreshold)) {
          _dirty.add(s);
        }
      }
    }
    _config = next;
    _notifyOverview();
  }

  Future<void> _updateConfig(MultiAccountConfig next) async {
    _applyConfig(next);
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
    _refreshTimer?.cancel();
    for (final account in _accounts.values) {
      account.dispose();
    }
    _accounts.clear();
    _settingsOpeners.clear();
    _overview.dispose();
    _structure.dispose();
    super.dispose();
  }
}
