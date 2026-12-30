/*
 * [INPUT]: V2 自然日统计事件与本机应用目录。
 * [OUTPUT]: Windows/Android/Linux 的行迹 JSON 持久化实现。
 * [POS]: chronicle.dart 的 IO 存储层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'chronicle_common.dart';

class _MudChronicleStoreIo implements MudChronicleStore {
  final _days = <String, MudChronicleBucket>{};
  Timer? _flushTimer;
  var _loaded = false;
  var _dirty = false;

  @override
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = _chronicleFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map || decoded['days'] is! Map) return;
      for (final entry in (decoded['days'] as Map).entries) {
        if (entry.value is Map) {
          final key = '${entry.key}'.trim();
          if (key.isNotEmpty) {
            _days[key] = MudChronicleBucket.fromJson(
              key,
              Map<String, dynamic>.from(entry.value as Map),
            );
          }
        }
      }
    } on Object {
      _days.clear();
    }
  }

  MudChronicleBucket _bucket(DateTime now) => _days.putIfAbsent(
    mudChronicleDateKey(now),
    () => MudChronicleBucket(dateKey: mudChronicleDateKey(now)),
  );

  void _changed() {
    _dirty = true;
    _flushTimer ??= Timer(const Duration(seconds: 2), () {
      _flushTimer = null;
      unawaited(flush());
    });
  }

  @override
  void recordSessionStart(DateTime now) {
    _bucket(now).sessions++;
    _changed();
  }

  @override
  void recordSessionEnd(int connectedSeconds, DateTime now) {
    var remaining = connectedSeconds.clamp(0, 604800);
    var cursor = now.subtract(Duration(seconds: remaining));
    while (remaining > 0) {
      final nextDate = DateTime(cursor.year, cursor.month, cursor.day + 1);
      final secondsUntilNextDate = nextDate.difference(cursor).inSeconds;
      final portion = remaining < secondsUntilNextDate
          ? remaining
          : secondsUntilNextDate;
      _bucket(cursor).connectedSeconds += portion;
      remaining -= portion;
      cursor = nextDate;
    }
    _changed();
  }

  @override
  void recordCommand(String command, DateTime now) {
    final clean = command.trim().split(RegExp(r'\s+')).first.toLowerCase();
    if (clean.isEmpty) return;
    final bucket = _bucket(now);
    bucket.commands++;
    bucket.topCommands[clean] = (bucket.topCommands[clean] ?? 0) + 1;
    _changed();
  }

  @override
  void recordTrigger(DateTime now) {
    _bucket(now).triggerHits++;
    _changed();
  }

  @override
  void recordRobot(DateTime now) {
    _bucket(now).robotRuns++;
    _changed();
  }

  @override
  void recordCombat(DateTime now) {
    _bucket(now).combatEvents++;
    _changed();
  }

  @override
  void recordKill(DateTime now) {
    _bucket(now).kills++;
    _changed();
  }

  @override
  void recordDeath(DateTime now) {
    _bucket(now).deaths++;
    _changed();
  }

  @override
  void recordError(DateTime now) {
    _bucket(now).errorCount++;
    _changed();
  }

  @override
  void recordRoom(String room, DateTime now) {
    final clean = room.trim();
    if (clean.isEmpty) return;
    _bucket(now).rooms.add(clean);
    _changed();
  }

  @override
  void recordChat(DateTime now) {
    _bucket(now).chatSent++;
    _changed();
  }

  @override
  MudChronicleSnapshot snapshot({DateTime? now}) {
    final anchor = now ?? DateTime.now();
    final today = mudChronicleDate(anchor);
    final week = mudChronicleWeekStart(anchor);
    final year = DateTime(anchor.year);
    bool inRange(String key, DateTime start, DateTime end) {
      final date = DateTime.tryParse(key);
      return date != null && !date.isBefore(start) && date.isBefore(end);
    }
    final todayItems = <MudChronicleBucket>[];
    final weekItems = <MudChronicleBucket>[];
    final yearItems = <MudChronicleBucket>[];
    for (final bucket in _days.values) {
      final date = DateTime.tryParse(bucket.dateKey);
      if (date == null) continue;
      if (inRange(bucket.dateKey, today, today.add(const Duration(days: 1)))) {
        todayItems.add(bucket);
      }
      if (inRange(bucket.dateKey, week, week.add(const Duration(days: 7)))) {
        weekItems.add(bucket);
      }
      if (inRange(
        bucket.dateKey,
        year,
        DateTime(anchor.year + 1),
      )) {
        yearItems.add(bucket);
      }
    }
    return MudChronicleSnapshot(
      today: aggregateMudChronicleBuckets(todayItems),
      week: aggregateMudChronicleBuckets(weekItems),
      year: aggregateMudChronicleBuckets(yearItems),
      lifetime: aggregateMudChronicleBuckets(_days.values),
    );
  }

  @override
  Future<void> flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!_dirty) return;
    _dirty = false;
    final file = _chronicleFile();
    final temporary = File('${file.path}.tmp');
    try {
      await file.parent.create(recursive: true);
      final content = const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'days': {for (final entry in _days.entries) entry.key: entry.value.toJson()},
      });
      await temporary.writeAsString(content);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    } on Object {
      _dirty = true;
      if (await temporary.exists()) await temporary.delete();
    }
  }

  File _chronicleFile() {
    final environment = Platform.environment;
    final base =
        environment['LOCALAPPDATA'] ??
        environment['XDG_CONFIG_HOME'] ??
        environment['HOME'] ??
        Directory.systemTemp.path;
    return File(
      '$base${Platform.pathSeparator}jiumeng-v2${Platform.pathSeparator}chronicle.json',
    );
  }
}

MudChronicleStore createMudChronicleStore() => _MudChronicleStoreIo();
