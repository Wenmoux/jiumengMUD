// [INPUT]: GameSession、自动化实例、选中状态、区服名与多账号偏好。
// [OUTPUT]: 角色快照、未读计数、战斗到期及标签与详情分路通知。
// [POS]: MultiAccountController 的私有会话状态，随账号移除释放监听与计时器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'multi_account_controller.dart';

class _AccountSignal extends ChangeNotifier {
  void emit() => notifyListeners();
}

class _AccountState extends _AccountSignal {
  _AccountState(this.session, this.onChanged)
    : _lastCombat = session.combatRevision,
      _lastMessage = session.chat.lastOrNull {
    session.logChanges.addListener(_onSessionChanged);
  }

  final GameSession session;
  final tabChanges = _AccountSignal();
  bool _tabChanged = false;
  final VoidCallback onChanged;
  SessionAutomation? _automation;
  bool _running = false;
  int _lastCombat;
  Timer? _combatExpiry;
  ChatMessage? _lastMessage;
  int unread = 0;
  MultiAccountSnapshot? snapshot;
  Record? _inputs;
  String? _status;
  String _characterName = '';
  late ({double? hpRatio, String hpText, double? mpRatio, String mpText})
  _vitals;
  GameEvent? _lastLog;
  int _logLength = 0;
  List<String> _logs = const [];

  void _onSessionChanged() {
    if (session.combatRevision != _lastCombat) {
      _lastCombat = session.combatRevision;
      _combatExpiry?.cancel();
      _combatExpiry = Timer(const Duration(seconds: 20), () {
        _combatExpiry = null;
        onChanged();
      });
    }
    final chat = session.chat;
    final last = chat.lastOrNull;
    if (!identical(_lastMessage, last)) {
      // 聊天队列满后长度固定，从尾部找上次读到的消息。
      final previous = _lastMessage;
      final index = previous == null ? -1 : chat.lastIndexOf(previous);
      unread = last == null ? 0 : unread + chat.length - index - 1;
      _lastMessage = last;
    }
    onChanged();
  }

  void markRead() {
    unread = 0;
    _lastMessage = session.chat.lastOrNull;
  }

  void _onAutomationChanged() {
    if (_automation!.running == _running) return;
    _running = _automation!.running;
    onChanged();
  }

  void _readStatus() {
    // ZJ 状态由原文完整决定。ANSI 和 GMCP 可独立更新数值。
    if (!session.isAnsi && _status == session.status) return;
    final values = session.statusValues;
    _status = session.isAnsi ? null : session.status;
    _characterName = _readCharacterName(values);
    _vitals = _extractVitals(
      session.isAnsi
          ? session.primaryPlayerStatus
          : primaryStatusValues(values),
    );
  }

  void _readLogs() {
    final log = session.log;
    if (_logLength == log.length && identical(_lastLog, log.lastOrNull)) return;
    _logLength = log.length;
    _lastLog = log.lastOrNull;
    final logs = <String>[];
    for (var i = log.length - 1; i >= 0 && logs.length < 5; i--) {
      final cleaned = visibleText(log[i].text).replaceAll(r'$br#', ' ').trim();
      if (cleaned.isNotEmpty) {
        logs.add(cleaned);
      }
    }
    final recent = logs.reversed.toList(growable: false);
    if (!listEquals(_logs, recent)) _logs = List.unmodifiable(recent);
  }

  MultiAccountSnapshot refresh({
    required bool selected,
    required bool entered,
    required bool pinned,
    required String realmName,
    required String playerAvatar,
    required double lowHpThreshold,
  }) {
    final s = session;
    final automation = s.automation;
    if (!identical(automation, _automation)) {
      _automation?.removeListener(_onAutomationChanged);
      _automation = automation;
      automation.addListener(_onAutomationChanged);
    }
    _running = automation.running;
    _readStatus();
    _readLogs();
    final displayName = _resolveCharacterName(s);
    final online = s.canSend;
    final vitals = _vitals;
    final lowHp =
        online && vitals.hpRatio != null && vitals.hpRatio! <= lowHpThreshold;
    final recentCombat = _combatExpiry != null;
    final robotRunning = _running;
    final inputs = (
      selected,
      entered,
      pinned,
      displayName,
      realmName,
      playerAvatar,
      s.isAnsi,
      s.phase,
      s.room,
      s.reconnectPending,
      s.canReconnect,
      vitals,
      lowHp,
      robotRunning,
      recentCombat,
      unread,
      _logs,
    );
    if (_inputs == inputs) return snapshot!;

    final room = visibleText(s.room).trim();
    final realmShort = _shortenRealm(realmName);
    final protocolTag = s.isAnsi ? 'ANSI' : 'ZJ';
    final reconnecting =
        s.phase == SessionPhase.connecting ||
        s.phase == SessionPhase.signingIn ||
        s.reconnectPending;
    final unexpectedOffline =
        entered && !online && !reconnecting && s.phase == SessionPhase.closed;
    final isAlert = lowHp || unexpectedOffline;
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

    final seed = (displayName.hashCode ^ realmName.hashCode ^ s.hashCode).abs();
    final next = MultiAccountSnapshot(
      session: s,
      selected: selected,
      entered: entered,
      displayName: displayName,
      realmName: realmName,
      realmShort: realmShort,
      protocolTag: protocolTag,
      room: room.isEmpty ? (online ? '江湖游历中' : '尚未入境') : room,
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
      unreadChat: unread,
      recentLogs: _logs,
      portraitAsset: _fallbackPortraits.isEmpty
          ? ''
          : _fallbackPortraits[seed % _fallbackPortraits.length],
      playerAvatar: playerAvatar,
      pinned: pinned,
    );
    final previous = snapshot;
    if (previous != null) {
      _tabChanged =
          _tabChanged ||
          previous.selected != next.selected ||
          previous.isAlert != next.isAlert ||
          previous.tone != next.tone ||
          previous.displayName != next.displayName ||
          previous.realmName != next.realmName ||
          previous.unreadChat != next.unreadChat;
    }
    _inputs = inputs;
    snapshot = next;
    return next;
  }

  String _readCharacterName(List<CharacterValue> values) {
    for (final v in values) {
      final label = v.name.split(RegExp(r'[.：:]')).first.trim();
      if (const {'姓名', '名字', '角色名'}.contains(label)) {
        final cleaned = visibleText(v.value).trim();
        if (cleaned.isNotEmpty) return cleaned;
      }
    }
    return '';
  }

  String _resolveCharacterName(GameSession s) {
    if (_characterName.isNotEmpty) return _characterName;
    final acct = s.connectionAccount.trim();
    if (acct.isNotEmpty) return acct;
    if (s.phase == SessionPhase.demo) return '青衫客';
    return '待入境';
  }

  String _shortenRealm(String full) {
    final text = full.trim();
    if (text.isEmpty) return '江湖';
    if (text.contains('离线')) return '离线';
    final chars = text.characters;
    return chars.length <= 2 ? text : chars.take(2).toString();
  }

  ({double? hpRatio, String hpText, double? mpRatio, String mpText})
  _extractVitals(List<CharacterValue> values) {
    double? hpRatio;
    String hpText = '';
    double? mpRatio;
    String mpText = '';
    for (final v in values) {
      final name = v.name.trim();
      final ratio = (v.current != null && v.maximum != null && v.maximum! > 0)
          ? (v.current! / v.maximum!).clamp(0.0, 1.0)
          : null;
      if (hpRatio == null && (name == '气血' || name == '体力' || name == '生命')) {
        hpRatio = ratio;
        hpText = visibleText(v.value).trim();
      } else if (mpRatio == null &&
          (name == '内力' || name == '法力' || name == '精神')) {
        mpRatio = ratio;
        mpText = visibleText(v.value).trim();
      }
      if (hpRatio != null && mpRatio != null) break;
    }
    return (hpRatio: hpRatio, hpText: hpText, mpRatio: mpRatio, mpText: mpText);
  }

  @override
  void emit() {
    if (_tabChanged) {
      _tabChanged = false;
      tabChanges.emit();
    }
    super.emit();
  }

  @override
  void dispose() {
    tabChanges.dispose();
    session.logChanges.removeListener(_onSessionChanged);
    _automation?.removeListener(_onAutomationChanged);
    _combatExpiry?.cancel();
    super.dispose();
  }
}
