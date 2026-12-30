/*
 * [INPUT]: 运行统计自然日桶与查询时间。
 * [OUTPUT]: 跨平台统计模型和持久化存储接口。
 * [POS]: chronicle.dart 的平台无关模型层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';

class MudChronicleTotals {
  const MudChronicleTotals({
    this.sessions = 0,
    this.connectedSeconds = 0,
    this.commands = 0,
    this.triggerHits = 0,
    this.robotRuns = 0,
    this.combatEvents = 0,
    this.errorCount = 0,
    this.kills = 0,
    this.deaths = 0,
    this.chatSent = 0,
    this.rooms = const {},
    this.topCommands = const {},
  });

  final int sessions;
  final int connectedSeconds;
  final int commands;
  final int triggerHits;
  final int robotRuns;
  final int combatEvents;
  final int errorCount;
  final int kills;
  final int deaths;
  final int chatSent;
  final Set<String> rooms;
  final Map<String, int> topCommands;

  bool get isEmpty =>
      sessions == 0 &&
      connectedSeconds == 0 &&
      commands == 0 &&
      triggerHits == 0 &&
      robotRuns == 0 &&
      combatEvents == 0 &&
      errorCount == 0 &&
      kills == 0 &&
      deaths == 0 &&
      chatSent == 0;

  String get durationLabel {
    if (connectedSeconds < 60) return '$connectedSeconds 秒';
    final minutes = connectedSeconds / 60;
    if (minutes < 60) return '${minutes.toStringAsFixed(1)} 分钟';
    return '${(minutes / 60).toStringAsFixed(1)} 小时';
  }
}

class MudChronicleSnapshot {
  const MudChronicleSnapshot({
    this.today = const MudChronicleTotals(),
    this.week = const MudChronicleTotals(),
    this.year = const MudChronicleTotals(),
    this.lifetime = const MudChronicleTotals(),
  });

  final MudChronicleTotals today;
  final MudChronicleTotals week;
  final MudChronicleTotals year;
  final MudChronicleTotals lifetime;

  MudChronicleTotals forLabel(String label) => switch (label) {
    '今日' => today,
    '本周' => week,
    '年度' => year,
    _ => lifetime,
  };
}

abstract interface class MudChronicleStore {
  Future<void> load();

  void recordSessionStart(DateTime now);

  void recordSessionEnd(int connectedSeconds, DateTime now);

  void recordCommand(String command, DateTime now);

  void recordTrigger(DateTime now);

  void recordRobot(DateTime now);

  void recordCombat(DateTime now);

  void recordKill(DateTime now);

  void recordDeath(DateTime now);

  void recordError(DateTime now);

  void recordRoom(String room, DateTime now);

  void recordChat(DateTime now);

  MudChronicleSnapshot snapshot({DateTime? now});

  Future<void> flush();
}

String mudChronicleDateKey(DateTime value) {
  final year = value.year.toString().padLeft(4, '0');
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

DateTime mudChronicleDate(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime mudChronicleWeekStart(DateTime value) {
  final date = mudChronicleDate(value);
  return date.subtract(Duration(days: date.weekday - DateTime.monday));
}

class MudChronicleBucket {
  MudChronicleBucket({required this.dateKey});

  final String dateKey;
  int sessions = 0;
  int connectedSeconds = 0;
  int commands = 0;
  int triggerHits = 0;
  int robotRuns = 0;
  int combatEvents = 0;
  int kills = 0;
  int deaths = 0;
  int errorCount = 0;
  int chatSent = 0;
  final Set<String> rooms = <String>{};
  final Map<String, int> topCommands = <String, int>{};

  Map<String, Object?> toJson() => {
    'sessions': sessions,
    'connectedSeconds': connectedSeconds,
    'commands': commands,
    'triggerHits': triggerHits,
    'robotRuns': robotRuns,
    'combatEvents': combatEvents,
    'kills': kills,
    'deaths': deaths,
    'errorCount': errorCount,
    'chatSent': chatSent,
    if (rooms.isNotEmpty) 'rooms': rooms.take(500).toList(),
    if (topCommands.isNotEmpty) 'topCommands': topCommands,
  };

  factory MudChronicleBucket.fromJson(
    String dateKey,
    Map<String, dynamic> json,
  ) {
    final bucket = MudChronicleBucket(dateKey: dateKey);
    int intOr(String key) => (json[key] as num?)?.toInt() ?? 0;
    bucket
      ..sessions = intOr('sessions')
      ..connectedSeconds = intOr('connectedSeconds')
      ..commands = intOr('commands')
      ..triggerHits = intOr('triggerHits')
      ..robotRuns = intOr('robotRuns')
      ..combatEvents = intOr('combatEvents')
      ..errorCount = intOr('errorCount')
      ..kills = intOr('kills')
      ..deaths = intOr('deaths')
      ..chatSent = intOr('chatSent');
    final rawRooms = json['rooms'];
    if (rawRooms is List) {
      bucket.rooms.addAll(
        rawRooms.whereType<String>().map((item) => item.trim()).where(
          (item) => item.isNotEmpty,
        ),
      );
    }
    final rawCommands = json['topCommands'];
    if (rawCommands is Map) {
      for (final entry in rawCommands.entries) {
        final key = '${entry.key}'.trim();
        final count = (entry.value as num?)?.toInt() ?? 0;
        if (key.isNotEmpty && count > 0) bucket.topCommands[key] = count;
      }
    }
    return bucket;
  }
}

MudChronicleTotals aggregateMudChronicleBuckets(
  Iterable<MudChronicleBucket> buckets,
) {
  var sessions = 0;
  var connectedSeconds = 0;
  var commands = 0;
  var triggerHits = 0;
  var robotRuns = 0;
  var combatEvents = 0;
  var errorCount = 0;
  var kills = 0;
  var deaths = 0;
  var chatSent = 0;
  final rooms = <String>{};
  final topCommands = <String, int>{};
  for (final bucket in buckets) {
    sessions += bucket.sessions;
    connectedSeconds += bucket.connectedSeconds;
    commands += bucket.commands;
    triggerHits += bucket.triggerHits;
    robotRuns += bucket.robotRuns;
    combatEvents += bucket.combatEvents;
    errorCount += bucket.errorCount;
    kills += bucket.kills;
    deaths += bucket.deaths;
    chatSent += bucket.chatSent;
    rooms.addAll(bucket.rooms);
    for (final entry in bucket.topCommands.entries) {
      topCommands[entry.key] = (topCommands[entry.key] ?? 0) + entry.value;
    }
  }
  return MudChronicleTotals(
    sessions: sessions,
    connectedSeconds: connectedSeconds,
    commands: commands,
    triggerHits: triggerHits,
    robotRuns: robotRuns,
    combatEvents: combatEvents,
    errorCount: errorCount,
    kills: kills,
    deaths: deaths,
    chatSent: chatSent,
    rooms: Set.unmodifiable(rooms),
    topCommands: Map.unmodifiable(topCommands),
  );
}

void scheduleMudChronicleFlush(
  Timer? Function() readTimer,
  void Function(Timer timer) writeTimer,
  Future<void> Function() flush,
) {
  if (readTimer() != null) return;
  writeTimer(
    Timer(const Duration(seconds: 2), () {
      unawaited(flush());
    }),
  );
}
