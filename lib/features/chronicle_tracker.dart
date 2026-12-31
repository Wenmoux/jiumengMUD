// [INPUT]: 已提交日志、区服备注名册、GameSession 状态变更、CultivationController 运行态及用户输入/聊天动作。
// [OUTPUT]: 按日汇总斩敌与死亡，按档案线路区分端点身份与显示备注。
// [POS]: 挂载于 WorkspaceState；向仪表盘提供行迹汇总。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ChangeNotifier, visibleForTesting;

import '../core/models.dart';
import '../core/session.dart';
import '../preferences/chronicle_realms.dart';
import '../preferences/chronicle_storage.dart';
import '../preferences/preferences.dart';
import 'cultivation_wheel.dart';

class ChronicleTracker extends ChangeNotifier {
  ChronicleTracker({required this.session, this.cultivation})
    : _lastRoomRevision = session.roomRevision,
      _lastCombatRevision = session.combatRevision,
      _lastLogEvent = _committedLast(session),
      _lastAutoLogLength = session.automation.logs.length {
    _compilePatterns();
    session.addListener(_onSessionChanged);
    _syncPlayingTimer();
  }

  final GameSession session;
  final CultivationController? cultivation;

  ChronicleData _data = ChronicleData();
  bool _loaded = false;
  bool _dirty = false;
  bool _sessionCounted = false;
  int _activeSessionMinutes = 0;
  int _lastRoomRevision;
  int _lastCombatRevision;
  GameEvent? _lastLogEvent;
  int _lastAutoLogLength;
  int _ticksSinceSave = 0;
  Timer? _minuteTimer;
  List<RegExp> _killRegexes = const [], _deathRegexes = const [];
  ChronicleRealms _realms = ChronicleRealms(const [], '');
  bool _disposed = false;
  static GameEvent? _committedLast(GameSession session) => session.log.reversed
      .where((e) => !identical(e, session.pendingLogLine))
      .firstOrNull;
  List<String> get deathPatterns => List.unmodifiable(_data.deathPatterns);

  ChronicleData get data => _data;
  bool get loaded => _loaded;
  List<String> get killPatterns => List.unmodifiable(_data.killPatterns);

  Future<void> load() async {
    final profiles = ClientPreferences.instance
        .savedConnectionProfiles()
        .catchError((Object _) => <SavedConnectionProfile>[]);
    final data = await ChronicleStorage.instance.load();
    final names = ChronicleRealms(await profiles, session.connectionAccount);
    if (_disposed) return;
    _realms = names;
    _data = data;
    _loaded = true;
    _compilePatterns();
    _onSessionChanged();
    notifyListeners();
  }

  @visibleForTesting
  void replaceData(ChronicleData next) {
    _data = next;
    _loaded = true;
    _compilePatterns();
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

  void _compilePatterns() {
    List<RegExp> compile(List<String> patterns) => [
      for (final p in patterns)
        if (p.trim().isNotEmpty && patternError(p) == null) RegExp(p.trim()),
    ];
    _killRegexes = compile(_data.killPatterns);
    _deathRegexes = compile(_data.deathPatterns);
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
    _dirty = true;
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
            if (_deathRegexes.any((re) => re.hasMatch(line))) {
              bucket.deaths++;
            } else if (_killRegexes.any((re) => re.hasMatch(line))) {
              bucket.kills++;
            } else {
              continue;
            }
            changed = true;
          }
        }
        _lastLogEvent = last;
      }

      final autoLen = session.automation.logs.length;
      if (autoLen > _lastAutoLogLength) {
        final start = math.max(0, _lastAutoLogLength);
        for (var i = start; i < autoLen; i++) {
          final line = session.automation.logs[i];
          if (line.contains('命中') ||
              line.contains('触发') ||
              line.contains('执行')) {
            bucket.automationHits += 1;
            changed = true;
          }
        }
      }
      _lastAutoLogLength = autoLen;

      if (changed) {
        _touchCharacterAndRealm(bucket);
        _dirty = true;
        notifyListeners();
      }
    } else {
      _lastRoomRevision = session.roomRevision;
      _lastCombatRevision = session.combatRevision;
      _lastLogEvent = _committedLast(session);
      _lastAutoLogLength = session.automation.logs.length;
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
    _dirty = true;
    _ticksSinceSave += 1;
    if (_ticksSinceSave >= 5) {
      _ticksSinceSave = 0;
      flush();
    }
    notifyListeners();
  }

  void recordCommand(String raw, {required bool manual}) {
    if (session.phase != SessionPhase.playing) return;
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
    _dirty = true;
    notifyListeners();
  }

  void recordChatSent() {
    if (session.phase != SessionPhase.playing) return;
    final bucket = _data.bucketFor(DateTime.now());
    bucket.chatSent += 1;
    _dirty = true;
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

    final killPatterns = checked(kills, defaultChronicleKillPatterns);
    final deathPatterns = checked(deaths, defaultChronicleDeathPatterns);
    _data.killPatterns = killPatterns;
    _data.deathPatterns = deathPatterns;
    _compilePatterns();
    _dirty = true;
    await flush();
    if (!_disposed) notifyListeners();
  }

  Future<void> resetAll() async {
    _data = ChronicleData(
      killPatterns: _data.killPatterns,
      deathPatterns: _data.deathPatterns,
    );
    _dirty = true;
    await flush();
    notifyListeners();
  }

  Future<void> flush() async {
    if (!_dirty) return;
    _dirty = false;
    try {
      await ChronicleStorage.instance.save(_data);
    } on Object {
      _dirty = true;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSessionChanged);
    _minuteTimer?.cancel();
    _minuteTimer = null;
    if (_dirty) {
      ChronicleStorage.instance.save(_data).ignore();
    }
    super.dispose();
  }
}
