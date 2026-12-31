// [INPUT]: ClientPreferences 配置目录与每日聚合统计原始事件。
// [OUTPUT]: 行迹日桶、斩敌与死亡统计、区服别名聚合及战报文本。
// [POS]: 偏好层只存轻量化自然日计数与时长，不留明文密码或聊天原文；不侵入 core 协议。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'chronicle_realms.dart';
import 'preferences.dart';

enum ChroniclePeriod {
  month('本月'),
  year('本年'),
  lifetime('生涯');

  const ChroniclePeriod(this.label);
  final String label;
}

enum ChronicleCommandSource {
  all('全部'),
  manual('手书'),
  auto('机枢');

  const ChronicleCommandSource(this.label);
  final String label;
}

enum ChroniclePosterTheme {
  inkGold('墨玉鎏金'),
  xuanCeladon('素宣淡青'),
  crimsonGold('绯红漆金'),
  celadonXianxia('青瓷云岫'),
  midnightRain('寒江夜雨');

  const ChroniclePosterTheme(this.label);
  final String label;
}

const defaultChronicleKillPatterns = <String>[
  r'你.*?(?:刺死了|劈死了|斩杀了|击杀了|打死了|解决了|超度了)',
  r'(?:倒在地上|轰然倒下|扑倒在地).*?(?:断气了|气绝身亡|死了|一命呜呼)',
  r'你(?:战胜|消灭|诛杀)了',
  r'成功击杀',
];

const defaultChronicleDeathPatterns = <String>[
  r'^你(?:已经|已)?(?:死了|死亡了?|身亡了?|阵亡了?|气绝身亡|一命呜呼)(?:[。！!… .]|$)',
  r'^你被.{1,60}?(?:杀死|打死|击杀|斩杀|刺死|劈死|害死)了?(?:[。！!… .]|$)',
  r'^你(?:惨叫一声[，,]?)?(?:倒在地上|轰然倒下|扑倒在地).{0,32}(?:断气了|气绝身亡|死了|一命呜呼)',
];

const shichenNames = [
  '子时',
  '丑时',
  '寅时',
  '卯时',
  '辰时',
  '巳时',
  '午时',
  '未时',
  '申时',
  '酉时',
  '戌时',
  '亥时',
];

const shichenShortNames = [
  '子',
  '丑',
  '寅',
  '卯',
  '辰',
  '巳',
  '午',
  '未',
  '申',
  '酉',
  '戌',
  '亥',
];

const _movementCommands = {
  'n',
  's',
  'e',
  'w',
  'ne',
  'nw',
  'se',
  'sw',
  'u',
  'd',
  'north',
  'south',
  'east',
  'west',
  'northeast',
  'northwest',
  'southeast',
  'southwest',
  'up',
  'down',
  'enter',
  'out',
};

const _commandGlosses = <String, String>{
  'dazuo': '打坐吐纳',
  'tuna': '吐纳炼精',
  'kill': '拔剑交锋',
  'fight': '切磋较量',
  'look': '观察四周',
  'l': '环顾四周',
  'exert': '运功调息',
  'yun': '运功调息',
  'exert recover': '运功疗伤',
  'exert regenerate': '提振精神',
  'fly': '腾云驾雾',
  'lian': '勤修武艺',
  'practice': '勤修武艺',
  'study': '研读典籍',
  'du': '研读典籍',
  'lingwu': '参悟武道',
  'sleep': '安寝休整',
  'score': '查验修为',
  'hp': '吐纳状态',
  'inventory': '清点行囊',
  'i': '清点行囊',
  'skills': '观览武学',
  'quest': '问道寻机',
  'get': '拾取拾遗',
  'eat': '进食饮水',
  'drink': '饮水润喉',
  'perform': '施展绝招',
};

String chronicleDateKey(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String? lookupCommandGloss(String normalizedCmd) {
  final direct = _commandGlosses[normalizedCmd];
  if (direct != null) return direct;
  final first = normalizedCmd.split(' ').first;
  return _commandGlosses[first];
}

String normalizeChronicleCommand(String raw, {required bool mergeArgs}) {
  final firstSeg = raw.trim().split(';').first.trim().toLowerCase();
  if (firstSeg.isEmpty) return '';
  final collapsed = firstSeg.replaceAll(RegExp(r'\s+'), ' ');
  if (!mergeArgs) return collapsed;
  final parts = collapsed.split(' ');
  if (parts.length >= 2 &&
      const {
        'exert',
        'yun',
        'perform',
        'jifa',
        'enable',
        'fly',
      }.contains(parts.first)) {
    return '${parts[0]} ${parts[1]}';
  }
  return parts.first;
}

class ChronicleRealmDay {
  ChronicleRealmDay({
    required this.name,
    required this.protocol,
    this.minutes = 0,
    this.sessions = 0,
    this.character = '',
  });

  final String name;
  final String protocol;
  int minutes;
  int sessions;
  String character;

  Map<String, dynamic> toJson() => {
    'name': name,
    'protocol': protocol,
    'minutes': minutes,
    'sessions': sessions,
    if (character.isNotEmpty) 'character': character,
  };

  factory ChronicleRealmDay.fromJson(Map<String, dynamic> json) =>
      ChronicleRealmDay(
        name: (json['name'] as String? ?? '').trim(),
        protocol: (json['protocol'] as String? ?? 'zj').trim(),
        minutes: (json['minutes'] as num?)?.toInt() ?? 0,
        sessions: (json['sessions'] as num?)?.toInt() ?? 0,
        character: (json['character'] as String? ?? '').trim(),
      );
}

class ChronicleCommandDay {
  ChronicleCommandDay({this.manual = 0, this.auto = 0});

  int manual;
  int auto;

  int get total => manual + auto;

  Map<String, dynamic> toJson() => {'manual': manual, 'auto': auto};

  factory ChronicleCommandDay.fromJson(Map<String, dynamic> json) =>
      ChronicleCommandDay(
        manual: (json['manual'] as num?)?.toInt() ?? 0,
        auto: (json['auto'] as num?)?.toInt() ?? 0,
      );
}

class ChronicleDayBucket {
  ChronicleDayBucket({
    required this.dateKey,
    this.sessions = 0,
    this.onlineMinutes = 0,
    this.maxSessionMinutes = 0,
    this.kills = 0,
    this.deaths = 0,
    this.manualCommands = 0,
    this.autoCommands = 0,
    this.combats = 0,
    this.cultivationMinutes = 0,
    this.automationHits = 0,
    this.chatSent = 0,
    Set<String>? rooms,
    List<int>? hourMinutes,
    Map<String, ChronicleRealmDay>? realms,
    Map<String, ChronicleCommandDay>? commands,
    Set<String>? characters,
  }) : rooms = rooms ?? <String>{},
       hourMinutes = hourMinutes != null && hourMinutes.length == 24
           ? List<int>.from(hourMinutes)
           : List<int>.filled(24, 0),
       realms = realms ?? <String, ChronicleRealmDay>{},
       commands = commands ?? <String, ChronicleCommandDay>{},
       characters = characters ?? <String>{};

  final String dateKey;
  int sessions;
  int onlineMinutes;
  int maxSessionMinutes;
  int kills;
  int deaths;
  int manualCommands;
  int autoCommands;
  int combats;
  int cultivationMinutes;
  int automationHits;
  int chatSent;
  final Set<String> rooms;
  final List<int> hourMinutes;
  final Map<String, ChronicleRealmDay> realms;
  final Map<String, ChronicleCommandDay> commands;
  final Set<String> characters;

  int get totalCommands => manualCommands + autoCommands;

  Map<String, dynamic> toJson() => {
    'dateKey': dateKey,
    'sessions': sessions,
    'onlineMinutes': onlineMinutes,
    'maxSessionMinutes': maxSessionMinutes,
    'kills': kills,
    'deaths': deaths,
    'manualCommands': manualCommands,
    'autoCommands': autoCommands,
    'combats': combats,
    'cultivationMinutes': cultivationMinutes,
    'automationHits': automationHits,
    'chatSent': chatSent,
    if (rooms.isNotEmpty) 'rooms': rooms.take(400).toList(),
    'hourMinutes': hourMinutes,
    if (realms.isNotEmpty)
      'realms': {for (final e in realms.entries) e.key: e.value.toJson()},
    if (commands.isNotEmpty)
      'commands': {for (final e in commands.entries) e.key: e.value.toJson()},
    if (characters.isNotEmpty) 'characters': characters.toList(),
  };

  factory ChronicleDayBucket.fromJson(
    String fallbackKey,
    Map<String, dynamic> json,
  ) {
    final rawHours = (json['hourMinutes'] as List?)
        ?.map((e) => (e as num?)?.toInt() ?? 0)
        .toList();
    final hours = rawHours != null && rawHours.length == 24
        ? rawHours
        : List<int>.filled(24, 0);
    final rawRealms = json['realms'];
    final realms = <String, ChronicleRealmDay>{};
    if (rawRealms is Map) {
      for (final e in rawRealms.entries) {
        if (e.key is String && e.value is Map) {
          realms[e.key as String] = ChronicleRealmDay.fromJson(
            Map<String, dynamic>.from(e.value as Map),
          );
        }
      }
    }
    final rawCommands = json['commands'];
    final commands = <String, ChronicleCommandDay>{};
    if (rawCommands is Map) {
      for (final e in rawCommands.entries) {
        if (e.key is String && e.value is Map) {
          commands[e.key as String] = ChronicleCommandDay.fromJson(
            Map<String, dynamic>.from(e.value as Map),
          );
        }
      }
    }
    return ChronicleDayBucket(
      dateKey: (json['dateKey'] as String?) ?? fallbackKey,
      sessions: (json['sessions'] as num?)?.toInt() ?? 0,
      onlineMinutes: (json['onlineMinutes'] as num?)?.toInt() ?? 0,
      maxSessionMinutes: (json['maxSessionMinutes'] as num?)?.toInt() ?? 0,
      kills: (json['kills'] as num?)?.toInt() ?? 0,
      deaths: (json['deaths'] as num?)?.toInt() ?? 0,
      manualCommands: (json['manualCommands'] as num?)?.toInt() ?? 0,
      autoCommands: (json['autoCommands'] as num?)?.toInt() ?? 0,
      combats: (json['combats'] as num?)?.toInt() ?? 0,
      cultivationMinutes: (json['cultivationMinutes'] as num?)?.toInt() ?? 0,
      automationHits: (json['automationHits'] as num?)?.toInt() ?? 0,
      chatSent: (json['chatSent'] as num?)?.toInt() ?? 0,
      rooms: {
        for (final r in (json['rooms'] as List? ?? const []))
          if (r is String && r.trim().isNotEmpty) r.trim(),
      },
      hourMinutes: hours,
      realms: realms,
      commands: commands,
      characters: {
        for (final c in (json['characters'] as List? ?? const []))
          if (c is String && c.trim().isNotEmpty) c.trim(),
      },
    );
  }
}

class ChronicleHeatmapCell {
  const ChronicleHeatmapCell({
    required this.date,
    required this.dateKey,
    required this.minutes,
    required this.kills,
    required this.deaths,
    required this.sessions,
    required this.level,
  });

  final DateTime date;
  final String dateKey;
  final int minutes;
  final int kills;
  final int deaths;
  final int sessions;
  final int level;
}

class ChronicleRealmRank {
  const ChronicleRealmRank({
    required this.key,
    required this.name,
    required this.protocol,
    required this.minutes,
    required this.sessions,
    required this.share,
  });

  final String key;
  final String name;
  final String protocol;
  final int minutes;
  final int sessions;
  final double share;
}

class ChronicleCommandRank {
  const ChronicleCommandRank({
    required this.command,
    required this.count,
    this.gloss,
  });

  final String command;
  final int count;
  final String? gloss;
}

class ChronicleSummary {
  const ChronicleSummary({
    required this.period,
    required this.characterLabel,
    required this.totalSessions,
    required this.maxStreakDays,
    required this.activeDays,
    required this.totalMinutes,
    required this.longestSessionMinutes,
    required this.busiestDayMinutes,
    required this.busiestDayKey,
    required this.totalKills,
    required this.totalDeaths,
    required this.maxDailyKills,
    required this.maxDailyDeaths,
    required this.totalCommands,
    required this.manualCommands,
    required this.autoCommands,
    required this.uniqueRooms,
    required this.totalCombats,
    required this.cultivationMinutes,
    required this.automationHits,
    required this.chatSent,
    required this.heatmapDays,
    required this.topRealms,
    required this.topCommands,
    required this.shichenMinutes,
    required this.peakShichenIndex,
    required this.rhythmLabel,
    required this.badgeTitle,
    required this.couplet,
    required this.allCharacters,
  });

  final ChroniclePeriod period;
  final String characterLabel;
  final int totalSessions;
  final int maxStreakDays;
  final int activeDays;
  final int totalMinutes;
  final int longestSessionMinutes;
  final int busiestDayMinutes;
  final String busiestDayKey;
  final int totalKills;
  final int totalDeaths;
  final int maxDailyKills;
  final int maxDailyDeaths;
  final int totalCommands;
  final int manualCommands;
  final int autoCommands;
  final int uniqueRooms;
  final int totalCombats;
  final int cultivationMinutes;
  final int automationHits;
  final int chatSent;
  final List<ChronicleHeatmapCell> heatmapDays;
  final List<ChronicleRealmRank> topRealms;
  final List<ChronicleCommandRank> topCommands;
  final List<int> shichenMinutes;
  final int peakShichenIndex;
  final String rhythmLabel;
  final String badgeTitle;
  final String couplet;
  final List<String> allCharacters;

  double get hours => totalMinutes / 60.0;
  double get shichenCount => totalMinutes / 120.0;
  int get manualPercent =>
      totalCommands == 0 ? 0 : ((manualCommands * 100) / totalCommands).round();
  int get autoPercent => totalCommands == 0 ? 0 : 100 - manualPercent;
  String get peakShichenName => shichenNames[peakShichenIndex];
}

class ChronicleData {
  ChronicleData({
    this.version = 1,
    List<String>? killPatterns,
    List<String>? deathPatterns,
    Map<String, ChronicleDayBucket>? days,
  }) : killPatterns =
           killPatterns ?? List<String>.from(defaultChronicleKillPatterns),
       deathPatterns =
           deathPatterns ?? List<String>.from(defaultChronicleDeathPatterns),
       days = days ?? <String, ChronicleDayBucket>{};

  final int version;
  List<String> killPatterns;
  List<String> deathPatterns;
  final Map<String, ChronicleDayBucket> days;

  ChronicleDayBucket bucketFor(DateTime now) {
    final key = chronicleDateKey(now);
    return days.putIfAbsent(key, () => ChronicleDayBucket(dateKey: key));
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    'killPatterns': killPatterns,
    'deathPatterns': deathPatterns,
    'days': {for (final e in days.entries) e.key: e.value.toJson()},
  };

  factory ChronicleData.fromJson(Map<String, dynamic> json) {
    List<String>? patterns(String key) {
      final values = (json[key] as List?)
          ?.whereType<String>()
          .where((e) => e.trim().isNotEmpty)
          .toList();
      return values == null || values.isEmpty ? null : values;
    }

    final rawDays = json['days'];
    final days = <String, ChronicleDayBucket>{};
    if (rawDays is Map) {
      for (final e in rawDays.entries) {
        if (e.key is String && e.value is Map) {
          days[e.key as String] = ChronicleDayBucket.fromJson(
            e.key as String,
            Map<String, dynamic>.from(e.value as Map),
          );
        }
      }
    }
    return ChronicleData(
      version: (json['version'] as num?)?.toInt() ?? 1,
      killPatterns: patterns('killPatterns'),
      deathPatterns: patterns('deathPatterns'),
      days: days,
    );
  }

  ChronicleSummary summarize({
    DateTime? now,
    ChronicleRealms? realmNames,
    ChroniclePeriod period = ChroniclePeriod.year,
    String? characterFilter,
    bool mergeCommandArgs = true,
    bool hideMovement = true,
    ChronicleCommandSource commandSource = ChronicleCommandSource.all,
  }) {
    final anchor = now ?? DateTime.now();
    final allChars = <String>{};
    for (final b in days.values) {
      allChars.addAll(b.characters);
    }
    final charList = allChars.toList()..sort();

    bool inPeriod(DateTime d) => switch (period) {
      ChroniclePeriod.month => d.year == anchor.year && d.month == anchor.month,
      ChroniclePeriod.year => d.year == anchor.year,
      ChroniclePeriod.lifetime => true,
    };

    var totalSessions = 0;
    var totalMinutes = 0;
    var longestSessionMinutes = 0;
    var busiestDayMinutes = 0;
    var busiestDayKey = '';
    var totalKills = 0;
    var totalDeaths = 0;
    var maxDailyKills = 0;
    var maxDailyDeaths = 0;
    var manualCommands = 0;
    var autoCommands = 0;
    var totalCombats = 0;
    var cultivationMinutes = 0;
    var automationHits = 0;
    var chatSent = 0;
    final roomSet = <String>{};
    final hourTotals = List<int>.filled(24, 0);
    final realmTotals =
        <String, ({String name, String protocol, int min, int sess})>{};
    final cmdTotals = <String, int>{};
    final activeDateList = <DateTime>[];

    final sortedKeys = days.keys.toList()..sort();
    for (final key in sortedKeys) {
      final parsed = DateTime.tryParse(key);
      if (parsed == null || !inPeriod(parsed)) continue;
      final b = days[key]!;
      if (characterFilter != null &&
          characterFilter.isNotEmpty &&
          !b.characters.contains(characterFilter)) {
        continue;
      }
      final dayActive =
          b.sessions > 0 || b.onlineMinutes > 0 || b.totalCommands > 0;
      if (dayActive) activeDateList.add(parsed);
      totalSessions += b.sessions;
      totalMinutes += b.onlineMinutes;
      if (b.maxSessionMinutes > longestSessionMinutes) {
        longestSessionMinutes = b.maxSessionMinutes;
      }
      if (b.onlineMinutes > busiestDayMinutes) {
        busiestDayMinutes = b.onlineMinutes;
        busiestDayKey = key;
      }
      totalKills += b.kills;
      totalDeaths += b.deaths;
      if (b.kills > maxDailyKills) maxDailyKills = b.kills;
      if (b.deaths > maxDailyDeaths) maxDailyDeaths = b.deaths;
      manualCommands += b.manualCommands;
      autoCommands += b.autoCommands;
      totalCombats += b.combats;
      cultivationMinutes += b.cultivationMinutes;
      automationHits += b.automationHits;
      chatSent += b.chatSent;
      roomSet.addAll(b.rooms);
      for (var h = 0; h < 24; h++) {
        hourTotals[h] += b.hourMinutes[h];
      }
      for (final re in b.realms.entries) {
        if (characterFilter != null &&
            characterFilter.isNotEmpty &&
            re.value.character.isNotEmpty &&
            re.value.character != characterFilter) {
          continue;
        }
        final realmKey = realmNames?.keyOf(re.key) ?? re.key;
        final prev = realmTotals[realmKey];
        final displayName =
            realmNames?.nameOf(realmKey) ??
            ChronicleRealms.safeName(re.value.name) ??
            '未备注区服';
        if (prev == null) {
          realmTotals[realmKey] = (
            name: displayName,
            protocol: re.value.protocol,
            min: re.value.minutes,
            sess: re.value.sessions,
          );
        } else {
          realmTotals[realmKey] = (
            name: displayName,
            protocol: re.value.protocol,
            min: prev.min + re.value.minutes,
            sess: prev.sess + re.value.sessions,
          );
        }
      }
      for (final ce in b.commands.entries) {
        final rawCmd = ce.key;
        final normalized = normalizeChronicleCommand(
          rawCmd,
          mergeArgs: mergeCommandArgs,
        );
        if (normalized.isEmpty) continue;
        if (hideMovement && _movementCommands.contains(normalized)) continue;
        final count = switch (commandSource) {
          ChronicleCommandSource.all => ce.value.total,
          ChronicleCommandSource.manual => ce.value.manual,
          ChronicleCommandSource.auto => ce.value.auto,
        };
        if (count <= 0) continue;
        cmdTotals[normalized] = (cmdTotals[normalized] ?? 0) + count;
      }
    }

    // Compute longest streak across active dates
    var maxStreak = activeDateList.isEmpty ? 0 : 1;
    var streak = activeDateList.isEmpty ? 0 : 1;
    for (var i = 1; i < activeDateList.length; i++) {
      final diff = activeDateList[i].difference(activeDateList[i - 1]).inDays;
      if (diff == 1) {
        streak++;
        if (streak > maxStreak) maxStreak = streak;
      } else if (diff > 1) {
        streak = 1;
      }
    }

    // 12 shichen buckets: 子 (23, 0), 丑 (1, 2), ... 亥 (21, 22)
    final shichen = List<int>.filled(12, 0);
    shichen[0] = hourTotals[23] + hourTotals[0];
    for (var s = 1; s < 12; s++) {
      final h1 = s * 2 - 1;
      final h2 = s * 2;
      shichen[s] = hourTotals[h1] + hourTotals[h2];
    }
    var peakShichen = 0;
    for (var s = 1; s < 12; s++) {
      if (shichen[s] > shichen[peakShichen]) peakShichen = s;
    }
    final rhythmLabel = switch (peakShichen) {
      11 || 0 || 1 => '夜游侠客',
      2 || 3 || 4 => '闻鸡起舞',
      5 || 6 || 7 => '偷闲悟道',
      _ => '暮鼓归林',
    };

    // Build 52-week (364-day) heatmap grid ending on Sunday of current week (or today's aligned week end)
    final todayDate = DateTime(anchor.year, anchor.month, anchor.day);
    final daysUntilSun = DateTime.sunday - todayDate.weekday;
    final gridEnd = todayDate.add(Duration(days: daysUntilSun));
    const totalHeatmapDays = 52 * 7;
    final gridStart = gridEnd.subtract(
      const Duration(days: totalHeatmapDays - 1),
    );
    final heatmapDays = <ChronicleHeatmapCell>[];
    for (var i = 0; i < totalHeatmapDays; i++) {
      final d = gridStart.add(Duration(days: i));
      final k = chronicleDateKey(d);
      final day = days[k];
      final b =
          d.isAfter(todayDate) ||
              !inPeriod(d) ||
              (characterFilter != null &&
                  characterFilter.isNotEmpty &&
                  day?.characters.contains(characterFilter) != true)
          ? null
          : day;
      final m = b?.onlineMinutes ?? 0;
      final kills = b?.kills ?? 0;
      final deaths = b?.deaths ?? 0;
      final sess = b?.sessions ?? 0;
      final lvl = m <= 0 ? 0 : (m < 30 ? 1 : (m < 120 ? 2 : (m < 300 ? 3 : 4)));
      heatmapDays.add(
        ChronicleHeatmapCell(
          date: d,
          dateKey: k,
          minutes: m,
          kills: kills,
          deaths: deaths,
          sessions: sess,
          level: lvl,
        ),
      );
    }

    final totalRealmMin = realmTotals.values.fold<int>(0, (s, e) => s + e.min);
    final sortedRealms = realmTotals.entries.toList()
      ..sort((a, b) {
        final byMin = b.value.min.compareTo(a.value.min);
        return byMin != 0 ? byMin : b.value.sess.compareTo(a.value.sess);
      });
    final topRealms = [
      for (final e in sortedRealms.take(5))
        ChronicleRealmRank(
          key: e.key,
          name: e.value.name,
          protocol: e.value.protocol,
          minutes: e.value.minutesValueFallback(e.value.min),
          sessions: e.value.sess,
          share: totalRealmMin > 0
              ? e.value.min / totalRealmMin
              : (sortedRealms.isNotEmpty ? 1.0 / sortedRealms.length : 0),
        ),
    ];

    final sortedCmds = cmdTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topCommands = [
      for (final e in sortedCmds.take(8))
        ChronicleCommandRank(
          command: e.key,
          count: e.value,
          gloss: lookupCommandGloss(e.key),
        ),
    ];

    final totalCmds = manualCommands + autoCommands;
    final autoRatio = totalCmds > 0 ? autoCommands / totalCmds : 0.0;
    final nightMinutes = shichen[11] + shichen[0] + shichen[1];
    final nightRatio = totalMinutes > 0 ? nightMinutes / totalMinutes : 0.0;

    final (badgeTitle, couplet) = _resolveBadgeAndCouplet(
      totalMinutes: totalMinutes,
      totalKills: totalKills,
      nightRatio: nightRatio,
      autoRatio: autoRatio,
      realmCount: sortedRealms.length,
      uniqueRooms: roomSet.length,
      cultivationMinutes: cultivationMinutes,
      activeDays: activeDateList.length,
      peakShichenName: shichenNames[peakShichen],
    );

    return ChronicleSummary(
      period: period,
      characterLabel: (characterFilter == null || characterFilter.isEmpty)
          ? (charList.length == 1 ? charList.first : '诸位少侠')
          : characterFilter,
      totalSessions: totalSessions,
      maxStreakDays: maxStreak,
      activeDays: activeDateList.length,
      totalMinutes: totalMinutes,
      longestSessionMinutes: longestSessionMinutes,
      busiestDayMinutes: busiestDayMinutes,
      busiestDayKey: busiestDayKey,
      totalKills: totalKills,
      maxDailyKills: maxDailyKills,
      totalDeaths: totalDeaths,
      maxDailyDeaths: maxDailyDeaths,
      totalCommands: totalCmds,
      manualCommands: manualCommands,
      autoCommands: autoCommands,
      uniqueRooms: roomSet.length,
      totalCombats: totalCombats,
      cultivationMinutes: cultivationMinutes,
      automationHits: automationHits,
      chatSent: chatSent,
      heatmapDays: heatmapDays,
      topRealms: topRealms,
      topCommands: topCommands,
      shichenMinutes: shichen,
      peakShichenIndex: peakShichen,
      rhythmLabel: rhythmLabel,
      badgeTitle: badgeTitle,
      couplet: couplet,
      allCharacters: charList,
    );
  }
}

extension on ({String name, String protocol, int min, int sess}) {
  int minutesValueFallback(int m) => m;
}

(String, String) _resolveBadgeAndCouplet({
  required int totalMinutes,
  required int totalKills,
  required double nightRatio,
  required double autoRatio,
  required int realmCount,
  required int uniqueRooms,
  required int cultivationMinutes,
  required int activeDays,
  required String peakShichenName,
}) {
  if (totalMinutes < 60 && totalKills < 20) {
    return ('初入江湖', '青衫仗剑初问路，此去江湖万里长');
  }
  if (totalKills >= 500 || (totalKills >= 60 && totalKills > totalMinutes)) {
    return ('问剑狂客', '一剑寒光照三界，千场交锋笑傲江湖');
  }
  if (totalMinutes >= 1200 && nightRatio >= 0.38) {
    final nights = math.max(1, activeDays);
    return ('秉烛剑仙', '$nights夜灯未歇，独守$peakShichenName一盏青锋');
  }
  if (autoRatio >= 0.65 && totalMinutes >= 120) {
    return ('机枢大师', '巧设机枢代劳作，袖手闲看风云变');
  }
  if (cultivationMinutes >= totalMinutes * 0.4 && cultivationMinutes >= 60) {
    return ('太虚散人', '静坐红尘阅沧海，吐纳尽收云水间');
  }
  if (realmCount >= 3) {
    return ('四海游侠', '一叶扁舟渡诸界，处处青山处处家');
  }
  if (uniqueRooms >= 120) {
    return ('踏遍青山', '步履不停历千室，山河风物尽入囊');
  }
  return ('青衫问道', '风尘十载旧梦在，仗剑长歌意未央');
}

String buildChronicleShareText(
  ChronicleSummary s, {
  required bool detailed,
  required bool redactPrivacy,
  String? characterNameOverride,
}) {
  final year = DateTime.now().year;
  final hero = redactPrivacy
      ? '江湖侠客'
      : (characterNameOverride != null &&
                characterNameOverride.trim().isNotEmpty
            ? characterNameOverride.trim()
            : s.characterLabel);
  final firstRealm = s.topRealms.firstOrNull;
  final realmLine = firstRealm == null
      ? '暂无记录'
      : '${redactPrivacy ? '常驻区服' : firstRealm.name}（${(firstRealm.minutes / 60).toStringAsFixed(1)}h · ${(firstRealm.share * 100).round()}%）';
  final top3Cmd = s.topCommands.isEmpty
      ? '暂无记录'
      : s.topCommands
            .take(3)
            .map((e) => '${e.command}(${e.count})')
            .join(' · ');

  final lines = <String>[
    '【旧梦泥巴 · $year ${s.period.label}江湖行迹录】',
    '侠名：$hero · 称号：【${s.badgeTitle}】',
    '「${s.couplet}」',
    '━━━━━━━━━━━━━━',
    '✦ 入梦江湖：${s.totalSessions} 次（最长连登 ${s.maxStreakDays} 天）',
    '✦ 累计流光：${s.hours.toStringAsFixed(1)} 小时（约 ${s.shichenCount.toStringAsFixed(1)} 时辰）',
    '✦ 斩敌击杀：${s.totalKills} 敌（单日最高 ${s.maxDailyKills}）',
    '✦ 死亡次数：${s.totalDeaths} 次（单日最高 ${s.maxDailyDeaths}）',
    '✦ 挥毫发令：${s.totalCommands} 条 · 涉足 ${s.uniqueRooms} 处场景',
    '✦ 常驻故土：$realmLine',
    '✦ 绝学榜首：$top3Cmd',
    '✦ 昼夜节律：最爱${s.peakShichenName}入梦（${s.rhythmLabel}）',
  ];

  if (detailed) {
    lines.add('──────────────');
    if (s.topCommands.isNotEmpty) {
      lines.add('▶ 青锋指令 Top 5：');
      final maxCount = math.max(1, s.topCommands.first.count);
      for (final (i, c) in s.topCommands.take(5).indexed) {
        final filled = ((c.count / maxCount) * 8).round().clamp(1, 8);
        final bar = '▓' * filled + '░' * (8 - filled);
        final gloss = c.gloss == null ? '' : '(${c.gloss})';
        lines.add('  ${i + 1}. ${c.command}$gloss $bar ${c.count}次');
      }
    }
    if (s.topRealms.isNotEmpty && !redactPrivacy) {
      lines.add('▶ 常驻区服分布：');
      for (final (i, r) in s.topRealms.take(3).indexed) {
        lines.add(
          '  ${i + 1}. ${r.name} [${r.protocol.toUpperCase()}] ${(r.minutes / 60).toStringAsFixed(1)}h (${(r.share * 100).round()}%)',
        );
      }
    }
    lines.add(
      '▶ 闭关与机枢：盘面闭关 ${(s.cultivationMinutes / 60).toStringAsFixed(1)}h · 机枢命中 ${s.automationHits} 次 · 江湖传音 ${s.chatSent} 条',
    );
  }
  lines.addAll(['━━━━━━━━━━━━━━', '— 旧梦泥巴 · 岁华留痕 —']);
  return lines.join('\n');
}

class ChronicleStorage {
  ChronicleStorage._();
  static final instance = ChronicleStorage._();
  static const fileName = 'chronicle_stats.json';

  @visibleForTesting
  Future<File> get file async {
    final dir = await ClientPreferences.instance.configurationDirectory;
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  Future<ChronicleData> load() async {
    try {
      final f = await file;
      if (!f.existsSync()) return ChronicleData();
      final raw = f.readAsStringSync();
      if (raw.trim().isEmpty) return ChronicleData();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return ChronicleData.fromJson(decoded);
      }
    } on Object {
      /* 统计文件损坏时不阻塞客户端运行，回退空档案。 */
    }
    return ChronicleData();
  }

  Future<void> save(ChronicleData data) async {
    final f = await file;
    if (!f.parent.existsSync()) {
      f.parent.createSync(recursive: true);
    }
    final payload = const JsonEncoder().convert(data.toJson());
    for (var attempt = 0; ; attempt++) {
      try {
        final temp = File('${f.path}.tmp');
        temp.writeAsStringSync(payload, flush: true);
        temp.renameSync(f.path);
        return;
      } on PathAccessException catch (error) {
        if (!Platform.isWindows ||
            attempt == 2 ||
            !const {5, 32, 33}.contains(error.osError?.errorCode)) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 30 * (attempt + 1)));
      }
    }
  }
}
