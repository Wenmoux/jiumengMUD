/*
 * [INPUT]: V2 自然日统计事件。
 * [OUTPUT]: Web 或受限平台的内存行迹统计实现。
 * [POS]: chronicle.dart 的非 IO 存储层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'chronicle_common.dart';

class _MudChronicleStoreMemory implements MudChronicleStore {
  final _days = <String, MudChronicleBucket>{};

  @override
  Future<void> load() async {}

  MudChronicleBucket _bucket(DateTime now) => _days.putIfAbsent(
    mudChronicleDateKey(now),
    () => MudChronicleBucket(dateKey: mudChronicleDateKey(now)),
  );

  @override
  void recordSessionStart(DateTime now) => _bucket(now).sessions++;

  @override
  void recordSessionEnd(int seconds, DateTime now) {
    var remaining = seconds.clamp(0, 604800);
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
  }

  @override
  void recordCommand(String command, DateTime now) {
    final key = command.trim().split(RegExp(r'\s+')).first.toLowerCase();
    if (key.isEmpty) return;
    final bucket = _bucket(now);
    bucket.commands++;
    bucket.topCommands[key] = (bucket.topCommands[key] ?? 0) + 1;
  }

  @override
  void recordTrigger(DateTime now) => _bucket(now).triggerHits++;

  @override
  void recordRobot(DateTime now) => _bucket(now).robotRuns++;

  @override
  void recordCombat(DateTime now) => _bucket(now).combatEvents++;

  @override
  void recordKill(DateTime now) => _bucket(now).kills++;

  @override
  void recordDeath(DateTime now) => _bucket(now).deaths++;

  @override
  void recordError(DateTime now) => _bucket(now).errorCount++;

  @override
  void recordRoom(String room, DateTime now) {
    if (room.trim().isNotEmpty) _bucket(now).rooms.add(room.trim());
  }

  @override
  void recordChat(DateTime now) => _bucket(now).chatSent++;

  @override
  MudChronicleSnapshot snapshot({DateTime? now}) {
    final anchor = now ?? DateTime.now();
    final today = mudChronicleDate(anchor);
    final week = mudChronicleWeekStart(anchor);
    final year = DateTime(anchor.year);
    final todayItems = <MudChronicleBucket>[];
    final weekItems = <MudChronicleBucket>[];
    final yearItems = <MudChronicleBucket>[];
    for (final bucket in _days.values) {
      final date = DateTime.tryParse(bucket.dateKey);
      if (date == null) continue;
      if (!date.isBefore(today) && date.isBefore(today.add(const Duration(days: 1)))) {
        todayItems.add(bucket);
      }
      if (!date.isBefore(week) && date.isBefore(week.add(const Duration(days: 7)))) {
        weekItems.add(bucket);
      }
      if (!date.isBefore(year) && date.isBefore(DateTime(anchor.year + 1))) {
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
  Future<void> flush() async {}
}

MudChronicleStore createMudChronicleStore() => _MudChronicleStoreMemory();
