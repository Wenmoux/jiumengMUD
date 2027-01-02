// [INPUT]: 已提交日志、区服备注名册、GameSession 状态变更、CultivationController 运行态及用户输入/聊天动作。
// [OUTPUT]: ChronicleLedger 共享日统计，ChronicleTracker 按会话采集。
// [POS]: 每份名册持有一本行迹录，角色独立跟踪日志游标和在线时长。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ChangeNotifier, visibleForTesting;

import '../core/models.dart';
import '../core/session.dart';
import '../preferences/chronicle_realms.dart';
import '../preferences/chronicle_storage.dart';
import '../preferences/preferences.dart';
import 'cultivation_wheel.dart';

class ChronicleLedger {
  ChronicleData _data = ChronicleData();
  bool _dirty = false;
  Future<void>? _writing;
  List<RegExp> _killRegexes = const [], _deathRegexes = const [];
  late final Future<List<SavedConnectionProfile>> _ready = _open();

  Future<List<SavedConnectionProfile>> _open() async {
    final profiles = ClientPreferences.instance
        .savedConnectionProfiles()
        .catchError((Object _) => <SavedConnectionProfile>[]);
    _data = await ChronicleStorage.instance.load();
    _compilePatterns();
    return profiles;
  }

  void _compilePatterns() {
    List<RegExp> compile(List<String> patterns) => [
      for (final p in patterns)
        if (p.trim().isNotEmpty && ChronicleTracker.patternError(p) == null)
          RegExp(p.trim()),
    ];
    _killRegexes = compile(_data.killPatterns);
    _deathRegexes = compile(_data.deathPatterns);
  }

  Future<void> _save() async {
    try {
      do {
        _dirty = false;
        await ChronicleStorage.instance.save(_data);
      } while (_dirty);
    } on Object {
      _dirty = true;
    } finally {
      _writing = null;
    }
  }

  Future<void> flush() {
    if (_writing case final writing?) return writing;
    if (!_dirty) return Future.value();
    return _writing = _save();
  }
}

class ChronicleTracker extends ChangeNotifier {
  ChronicleTracker({
    required this.session,
    this.cultivation,
    ChronicleLedger? ledger,
  }) : _ledger = ledger ?? ChronicleLedger(),
       _lastRoomRevision = session.roomRevision,
       _lastCombatRevision = session.combatRevision,
       _lastLogEvent = _committedLast(session),
       _lastActivity = session.automation.activityCount {
    session.addListener(_onSessionChanged);
    _syncPlayingTimer();
  }

  final GameSession session;
  final CultivationController? cultivation;

  final ChronicleLedger _ledger;
  ChronicleData get _data => _ledger._data;
  bool _loaded = false;
  bool _sessionCounted = false;
  int _activeSessionMinutes = 0;
  int _lastRoomRevision;
  int _lastCombatRevision;
  GameEvent? _lastLogEvent;
  int _lastActivity;
  int _ticksSinceSave = 0;
  Timer? _minuteTimer;
  ChronicleRealms _realms = ChronicleRealms(const [], '');
  bool _disposed = false;
  static GameEvent? _committedLast(GameSession session) {
    final log = session.log;
    if (log.isEmpty) return null;
    if (!identical(log.last, session.pendingLogLine)) return log.last;
    return log.length > 1 ? log[log.length - 2] : null;
  }

  List<String> get deathPatterns => List.unmodifiable(_data.deathPatterns);

  ChronicleData get data => _data;
  bool get loaded => _loaded;
  List<String> get killPatterns => List.unmodifiable(_data.killPatterns);

  Future<void> load() async {
    final profiles = await _ledger._ready;
    if (_disposed || _loaded) return;
    _realms = ChronicleRealms(profiles, session.connectionAccount);
    _loaded = true;
    _onSessionChanged();
    notifyListeners();
  }

  @visibleForTesting
  void replaceData(ChronicleData next) {
    _ledger._data = next;
    _loaded = true;
    _ledger._compilePatterns();
    notifyListeners();
  }

  ChronicleSummary summarize({
    DateTime? now,
    ChroniclePeriod period = ChroniclePeriod.year,
    String? characterFilter,
    bool mergeCommandArgs = true,
    bool hideMovement = true,
    ChronicleCommandSource commandSource = ChronicleCommandSource.all,
  }) => _data.summarize(
    now: now,
    realmNames: _realms,
    period: period,
    characterFilter: characterFilter,
    mergeCommandArgs: mergeCommandArgs,
    hideMovement: hideMovement,
    commandSource: commandSource,
  );

  static String? patternError(String? text) {
    for (final (i, raw) in const LineSplitter().convert(text ?? '').indexed) {
      final pattern = raw.trim();
      if (pattern.isEmpty) continue;
      try {
        if (RegExp(pattern).hasMatch('')) return '第 ${i + 1} 行：不能匹配空文本';
      } on FormatException {
        return '第 ${i + 1} 行：表达式无效';
      }
    }
    return null;
  }

  ({String key, String name, String protocol}) _currentRealmInfo() {
    final protocol = session.protocolId;
    final realm = session.realm;
    final host = realm?.host ?? session.connectionAddress;
    final key = _realms.register(
      session.connectionScope,
      host,
      realm?.port ?? session.connectionPort,
    );
    final name =
        _realms.nameOf(key) ??
        ChronicleRealms.safeName(realm?.displayName ?? '') ??
        '未备注区服';
    return (key: key, name: name, protocol: protocol);
  }

  String get resolvedCharacterName {
    final statusName = session.statusValues
        .where((value) {
          final label = value.name.split(RegExp(r'[.：:]')).first.trim();
          return const {'姓名', '名字', '角色名'}.contains(label);
        })
        .firstOrNull
        ?.value
        .trim();
    if (statusName != null && statusName.isNotEmpty) return statusName;
    final acc = session.connectionAccount.trim();
    return acc.isNotEmpty ? acc : '江湖侠客';
  }

  String _currentCharacterName() => resolvedCharacterName;

  void _touchCharacterAndRealm(
    ChronicleDayBucket bucket, {
    bool incSession = false,
  }) {
    final charName = _currentCharacterName();
    if (charName.isNotEmpty) bucket.characters.add(charName);
    final info = _currentRealmInfo();
    final realm = bucket.realms.putIfAbsent(
      info.key,
      () => ChronicleRealmDay(name: info.name, protocol: info.protocol),
    );
    realm.character = charName;
    if (incSession) realm.sessions += 1;
  }

  void _recordSessionStart() {
    _sessionCounted = true;
    _activeSessionMinutes = 0;
    final bucket = _data.bucketFor(DateTime.now());
    bucket.sessions += 1;
    _touchCharacterAndRealm(bucket, incSession: true);
    _ledger._dirty = true;
  }

  void _onSessionChanged() {
    _syncPlayingTimer();
    if (!_loaded) return;
    if (session.phase == SessionPhase.playing) {
      if (!_sessionCounted) {
        _recordSessionStart();
        notifyListeners();
      }
      final bucket = _data.bucketFor(DateTime.now());
      var changed = false;

      if (session.roomRevision != _lastRoomRevision) {
        _lastRoomRevision = session.roomRevision;
        final roomName = session.room.trim();
        if (roomName.isNotEmpty && bucket.rooms.length < 500) {
          bucket.rooms.add(roomName);
          changed = true;
        }
      }

      if (session.combatRevision != _lastCombatRevision) {
        _lastCombatRevision = session.combatRevision;
        bucket.combats += 1;
        changed = true;
      }

      // 尾行随分包替换，不能当作下一次扫描的锚点。
      final last = _committedLast(session);
      if (!identical(last, _lastLogEvent)) {
        for (final event in session.log.reversed) {
          if (identical(event, _lastLogEvent)) break;
          if (identical(event, session.pendingLogLine)) continue;
          for (final raw in const LineSplitter().convert(
            visibleText(event.text),
          )) {
            final line = raw.trim().replaceFirst(_prompts, '');
            if (line.isEmpty || line.startsWith('›')) continue;
            if (_ledger._deathRegexes.any((re) => re.hasMatch(line))) {
              bucket.deaths++;
            } else if (_ledger._killRegexes.any((re) => re.hasMatch(line))) {
              bucket.kills++;
            } else {
              continue;
            }
            changed = true;
          }
        }
        _lastLogEvent = last;
      }

      final activity = session.automation.activityCount;
      if (activity > _lastActivity) {
        bucket.automationHits += activity - _lastActivity;
        changed = true;
      }
      _lastActivity = activity;

      if (changed) {
        _touchCharacterAndRealm(bucket);
        _ledger._dirty = true;
        notifyListeners();
      }
    } else {
      _lastRoomRevision = session.roomRevision;
      _lastCombatRevision = session.combatRevision;
      _lastLogEvent = _committedLast(session);
      _lastActivity = session.automation.activityCount;
      if (_sessionCounted) {
        _sessionCounted = false;
        _activeSessionMinutes = 0;
        flush();
      }
    }
  }

  static final _prompts = RegExp(r'^(?:>\s*)+');

  void _syncPlayingTimer() {
    if (session.phase == SessionPhase.playing) {
      _minuteTimer ??= Timer.periodic(
        const Duration(minutes: 1),
        (_) => _onMinuteTick(),
      );
    } else {
      _minuteTimer?.cancel();
      _minuteTimer = null;
    }
  }

  void _onMinuteTick() {
    if (session.phase != SessionPhase.playing) return;
    final now = DateTime.now();
    final bucket = _data.bucketFor(now);
    bucket.onlineMinutes += 1;
    bucket.hourMinutes[now.hour] += 1;
    _activeSessionMinutes += 1;
    if (_activeSessionMinutes > bucket.maxSessionMinutes) {
      bucket.maxSessionMinutes = _activeSessionMinutes;
    }
    final info = _currentRealmInfo();
    final realm = bucket.realms.putIfAbsent(
      info.key,
      () => ChronicleRealmDay(name: info.name, protocol: info.protocol),
    );
    realm.minutes += 1;
    if (cultivation?.runningIndex != null) {
      bucket.cultivationMinutes += 1;
    }
    _touchCharacterAndRealm(bucket);
    _ledger._dirty = true;
    _ticksSinceSave += 1;
    if (_ticksSinceSave >= 5) {
      _ticksSinceSave = 0;
      flush();
    }
    notifyListeners();
  }

  void recordCommand(String raw, {required bool manual}) {
    if (session.phase != SessionPhase.playing) return;
    if (!_loaded) {
      unawaited(
        load().then((_) {
          if (!_disposed) recordCommand(raw, manual: manual);
        }),
      );
      return;
    }
    final bucket = _data.bucketFor(DateTime.now());
    var recorded = false;
    for (final piece in raw.split(';')) {
      final clean = piece.trim();
      if (clean.isEmpty || clean.startsWith('_')) continue;
      final cmdKey = clean.toLowerCase();
      final entry = bucket.commands.putIfAbsent(
        cmdKey,
        () => ChronicleCommandDay(),
      );
      if (manual) {
        entry.manual += 1;
        bucket.manualCommands += 1;
      } else {
        entry.auto += 1;
        bucket.autoCommands += 1;
      }
      recorded = true;
    }
    if (!recorded) return;
    _touchCharacterAndRealm(bucket);
    _ledger._dirty = true;
    notifyListeners();
  }

  void recordChatSent() {
    if (session.phase != SessionPhase.playing) return;
    if (!_loaded) {
      unawaited(
        load().then((_) {
          if (!_disposed) recordChatSent();
        }),
      );
      return;
    }
    final bucket = _data.bucketFor(DateTime.now());
    bucket.chatSent += 1;
    _ledger._dirty = true;
    notifyListeners();
  }

  Future<void> updatePatterns({
    required List<String> kills,
    required List<String> deaths,
  }) async {
    List<String> checked(List<String> lines, List<String> defaults) {
      final error = patternError(lines.join('\n'));
      if (error != null) throw FormatException(error);
      final values = lines
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      return values.isEmpty ? List.of(defaults) : values;
    }

    if (!_loaded) await load();
    if (_disposed) return;
    final killPatterns = checked(kills, defaultChronicleKillPatterns);
    final deathPatterns = checked(deaths, defaultChronicleDeathPatterns);
    _data.killPatterns = killPatterns;
    _data.deathPatterns = deathPatterns;
    _ledger._compilePatterns();
    _ledger._dirty = true;
    await flush();
    if (!_disposed) notifyListeners();
  }

  Future<void> resetAll() async {
    if (!_loaded) await load();
    if (_disposed) return;
    _ledger._data = ChronicleData(
      killPatterns: _data.killPatterns,
      deathPatterns: _data.deathPatterns,
    );
    _ledger._dirty = true;
    await flush();
    if (!_disposed) notifyListeners();
  }

  Future<void> flush() => _ledger.flush();

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSessionChanged);
    _minuteTimer?.cancel();
    _minuteTimer = null;
    unawaited(flush());
    super.dispose();
  }
}
