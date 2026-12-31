// [INPUT]: ClientPreferences 配置目录、角色实时状态字段及自动化方案存储。
// [OUTPUT]: 修行罗盘扇区配置、6大武侠姿态、门派识别档案与 JSON 持久化。
// [POS]: 修行罗盘与动态门派立绘的数据契约与状态模型；不发送网络指令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../preferences/preferences.dart';

enum CultivationPose {
  idle('平时', '静候', null),
  meditate('打坐', '吐纳中', null),
  rest('休息', '养神中', null),
  combat('战斗', '交锋中', null),
  practice('练功', '演武中', 'combat'),
  enlighten('悟道', '参禅中', 'meditate');

  const CultivationPose(this.label, this.verb, this._fallbackName);

  final String label;
  final String verb;
  final String? _fallbackName;

  CultivationPose get assetFallback => switch (_fallbackName) {
    'combat' => CultivationPose.combat,
    'meditate' => CultivationPose.meditate,
    _ => this,
  };

  static CultivationPose fromName(String? raw) => values.firstWhere(
    (pose) => pose.name == raw,
    orElse: () => CultivationPose.idle,
  );
}

enum CultivationRunMode {
  command('单发指令'),
  loop('定时循环'),
  automation('自动化方案');

  const CultivationRunMode(this.label);

  final String label;

  static CultivationRunMode fromName(String? raw) => values.firstWhere(
    (mode) => mode.name == raw,
    orElse: () => CultivationRunMode.command,
  );
}

enum SectFormation {
  taiji,
  lotus,
  peakSword,
  moonPlum,
  coinWind,
  starBoard,
  mechGear,
  sacredFlame,
}

class SectProfile {
  const SectProfile({
    required this.id,
    required this.name,
    required this.primaryColor,
    required this.secondaryColor,
    required this.formation,
    required this.keywords,
  });

  final String id;
  final String name;
  final Color primaryColor;
  final Color secondaryColor;
  final SectFormation formation;
  final List<String> keywords;

  String assetPath(String gender, CultivationPose pose) {
    final safeGender = gender == 'female' ? 'female' : 'male';
    final filePose = pose.assetFallback.name;
    return 'assets/cultivation/$id/${safeGender}_$filePose.jpg';
  }

  static const common = SectProfile(
    id: 'common',
    name: '通用侠客',
    primaryColor: Color(0xff5fa392),
    secondaryColor: Color(0xffd6b770),
    formation: SectFormation.taiji,
    keywords: [],
  );

  static const all = <SectProfile>[
    common,
    SectProfile(
      id: 'wudang',
      name: '武当派',
      primaryColor: Color(0xffc9d6df),
      secondaryColor: Color(0xffd6b770),
      formation: SectFormation.taiji,
      keywords: ['武当', '三丰', '太极'],
    ),
    SectProfile(
      id: 'shaolin',
      name: '少林派',
      primaryColor: Color(0xffd8a852),
      secondaryColor: Color(0xff8d6e48),
      formation: SectFormation.lotus,
      keywords: ['少林', '达摩', '罗汉', '般若'],
    ),
    SectProfile(
      id: 'huashan',
      name: '华山派',
      primaryColor: Color(0xff4e9b7d),
      secondaryColor: Color(0xffe8d08b),
      formation: SectFormation.peakSword,
      keywords: ['华山', '紫霞', '独孤', '气宗', '剑宗'],
    ),
    SectProfile(
      id: 'emei',
      name: '峨眉派',
      primaryColor: Color(0xff8cc7de),
      secondaryColor: Color(0xffe7f1f6),
      formation: SectFormation.moonPlum,
      keywords: ['峨眉', '金顶', '灭绝', '九阴'],
    ),
    SectProfile(
      id: 'gaibang',
      name: '丐帮',
      primaryColor: Color(0xff5e9e62),
      secondaryColor: Color(0xffc78a47),
      formation: SectFormation.coinWind,
      keywords: ['丐帮', '降龙', '打狗', '洪七'],
    ),
    SectProfile(
      id: 'xiaoyao',
      name: '逍遥派',
      primaryColor: Color(0xff44b69f),
      secondaryColor: Color(0xff8fd3c9),
      formation: SectFormation.starBoard,
      keywords: ['逍遥', '灵鹫', '北冥', '珍珑'],
    ),
    SectProfile(
      id: 'tangmen',
      name: '唐门',
      primaryColor: Color(0xff2cb5a0),
      secondaryColor: Color(0xff61e0a8),
      formation: SectFormation.mechGear,
      keywords: ['唐门', '蜀中', '千机', '霹雳堂'],
    ),
    SectProfile(
      id: 'mingjiao',
      name: '明教',
      primaryColor: Color(0xffd9533e),
      secondaryColor: Color(0xfff0ae4b),
      formation: SectFormation.sacredFlame,
      keywords: ['明教', '光明顶', '圣火', '乾坤'],
    ),
  ];

  static SectProfile byId(String? id) {
    if (id == null || id.isEmpty) return common;
    for (final item in all) {
      if (item.id == id) return item;
    }
    return common;
  }

  static ({SectProfile sect, String gender}) detectFromStatus(
    List<CharacterValue> statusValues,
  ) {
    var gender = 'male';
    var sect = common;
    for (final item in statusValues) {
      final label = item.name.split(RegExp(r'[.：:]')).first.trim();
      final val = visibleText(item.value).trim();
      if (val.isEmpty) continue;
      if (label.contains('性别') && val.contains('女')) {
        gender = 'female';
      }
      if (RegExp(r'门派|师承|宗门|帮派|教派').hasMatch(label)) {
        for (final candidate in all) {
          if (candidate.keywords.any(val.contains)) {
            sect = candidate;
            break;
          }
        }
      }
    }
    return (sect: sect, gender: gender);
  }
}

class CultivationSector {
  const CultivationSector({
    required this.id,
    required this.label,
    required this.pose,
    this.mode = CultivationRunMode.command,
    this.command = '',
    this.stopCommand = 'halt',
    this.intervalSeconds = 12,
    this.automationId,
    this.accentHex,
  });

  final String id;
  final String label;
  final CultivationPose pose;
  final CultivationRunMode mode;
  final String command;
  final String stopCommand;
  final int intervalSeconds;
  final String? automationId;
  final String? accentHex;

  Color? get accentColor => parseHexColor(accentHex);

  static Color? parseHexColor(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final clean = raw.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final value = int.tryParse('FF$clean', radix: 16);
      return value == null ? null : Color(value);
    }
    if (clean.length == 8) {
      final value = int.tryParse(clean, radix: 16);
      return value == null ? null : Color(value);
    }
    return null;
  }

  CultivationSector copyWith({
    String? id,
    String? label,
    CultivationPose? pose,
    CultivationRunMode? mode,
    String? command,
    String? stopCommand,
    int? intervalSeconds,
    Object? automationId = _sentinel,
    Object? accentHex = _sentinel,
  }) => CultivationSector(
    id: id ?? this.id,
    label: label ?? this.label,
    pose: pose ?? this.pose,
    mode: mode ?? this.mode,
    command: command ?? this.command,
    stopCommand: stopCommand ?? this.stopCommand,
    intervalSeconds: intervalSeconds ?? this.intervalSeconds,
    automationId: identical(automationId, _sentinel)
        ? this.automationId
        : automationId as String?,
    accentHex: identical(accentHex, _sentinel)
        ? this.accentHex
        : accentHex as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'pose': pose.name,
    'mode': mode.name,
    'command': command,
    'stopCommand': stopCommand,
    'intervalSeconds': intervalSeconds,
    if (automationId != null) 'automationId': automationId,
    if (accentHex != null) 'accentHex': accentHex,
  };

  factory CultivationSector.fromJson(
    Map<String, dynamic> json, {
    required CultivationSector fallback,
  }) {
    final interval =
        (json['intervalSeconds'] as num?)?.toInt() ?? fallback.intervalSeconds;
    final label = (json['label'] as String?)?.trim() ?? '';
    return CultivationSector(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? json['id'] as String
          : fallback.id,
      label: label.isEmpty ? fallback.label : label,
      pose: CultivationPose.fromName(json['pose'] as String?),
      mode: CultivationRunMode.fromName(json['mode'] as String?),
      command: (json['command'] as String?) ?? fallback.command,
      stopCommand: (json['stopCommand'] as String?) ?? fallback.stopCommand,
      intervalSeconds: interval.clamp(2, 300),
      automationId: json['automationId'] as String?,
      accentHex: json['accentHex'] as String?,
    );
  }
}

const _sentinel = Object();

enum CultivationStyle {
  sword('青锋双翼', '双翼'),
  fan('墨竹折扇', '折扇'),
  stele('竹影剑碑', '剑碑'),
  screen('山水玉屏', '玉屏'),
  cauldron('丹鼎星宿', '丹鼎'),
  scabbard('青玉剑匣', '剑匣'),
  wheel('太极罗盘', '罗盘');

  const CultivationStyle(this.label, this.shortLabel);

  final String label;
  final String shortLabel;

  CultivationStyle get next => values[(index + 1) % values.length];

  static CultivationStyle fromName(String? raw) => values.firstWhere(
    (style) => style.name == raw,
    orElse: () => CultivationStyle.sword,
  );
}

enum PcCultivationDisplay {
  docked,
  orb;

  static PcCultivationDisplay fromName(String? raw) => values.firstWhere(
    (mode) => mode.name == raw,
    orElse: () => PcCultivationDisplay.docked,
  );
}

class CultivationConfig {
  const CultivationConfig({
    this.sectorCount = 5,
    this.autoCombatPose = true,
    this.showVitalArcs = true,
    this.tapOuterToggles = false,
    this.pcDisplay = PcCultivationDisplay.docked,
    this.style = CultivationStyle.sword,
    this.overrideSect,
    this.overrideGender,
    this.customPoseFiles = const {},
    this.sectors = defaultSectors,
    this.orbX,
    this.orbY,
  });

  final int sectorCount;
  final bool autoCombatPose;
  final bool showVitalArcs;
  final bool tapOuterToggles;
  final PcCultivationDisplay pcDisplay;
  final CultivationStyle style;
  final String? overrideSect;
  final String? overrideGender;
  final Map<String, String> customPoseFiles;
  final List<CultivationSector> sectors;
  final double? orbX;
  final double? orbY;

  static const supportedCounts = [4, 5, 6, 8];

  static const defaultSectors = <CultivationSector>[
    CultivationSector(
      id: 's1',
      label: '练',
      pose: CultivationPose.practice,
      command: '',
      stopCommand: 'halt',
    ),
    CultivationSector(
      id: 's2',
      label: '悟',
      pose: CultivationPose.enlighten,
      command: '',
      stopCommand: 'halt',
    ),
    CultivationSector(
      id: 's3',
      label: '坐',
      pose: CultivationPose.meditate,
      command: '',
      stopCommand: 'halt',
    ),
    CultivationSector(
      id: 's4',
      label: '休',
      pose: CultivationPose.rest,
      command: '',
      stopCommand: '',
    ),
    CultivationSector(
      id: 's5',
      label: '战',
      pose: CultivationPose.combat,
      command: '',
      stopCommand: 'halt',
    ),
    CultivationSector(
      id: 's6',
      label: '修',
      pose: CultivationPose.meditate,
      command: '',
      stopCommand: 'halt',
    ),
    CultivationSector(
      id: 's7',
      label: '演',
      pose: CultivationPose.practice,
      command: '',
      stopCommand: 'halt',
    ),
    CultivationSector(
      id: 's8',
      label: '行',
      pose: CultivationPose.idle,
      command: '',
      stopCommand: '',
    ),
  ];

  List<CultivationSector> get activeSectors =>
      sectors.take(sectorCount.clamp(4, 8)).toList(growable: false);

  CultivationConfig copyWith({
    int? sectorCount,
    bool? autoCombatPose,
    bool? showVitalArcs,
    bool? tapOuterToggles,
    PcCultivationDisplay? pcDisplay,
    CultivationStyle? style,
    Object? overrideSect = _sentinel,
    Object? overrideGender = _sentinel,
    Map<String, String>? customPoseFiles,
    List<CultivationSector>? sectors,
    Object? orbX = _sentinel,
    Object? orbY = _sentinel,
  }) => CultivationConfig(
    sectorCount: sectorCount ?? this.sectorCount,
    autoCombatPose: autoCombatPose ?? this.autoCombatPose,
    showVitalArcs: showVitalArcs ?? this.showVitalArcs,
    tapOuterToggles: tapOuterToggles ?? this.tapOuterToggles,
    pcDisplay: pcDisplay ?? this.pcDisplay,
    style: style ?? this.style,
    overrideSect: identical(overrideSect, _sentinel)
        ? this.overrideSect
        : overrideSect as String?,
    overrideGender: identical(overrideGender, _sentinel)
        ? this.overrideGender
        : overrideGender as String?,
    customPoseFiles: customPoseFiles ?? this.customPoseFiles,
    sectors: sectors ?? this.sectors,
    orbX: identical(orbX, _sentinel) ? this.orbX : orbX as double?,
    orbY: identical(orbY, _sentinel) ? this.orbY : orbY as double?,
  );

  Map<String, dynamic> toJson() => {
    'version': 1,
    'sectorCount': sectorCount,
    'autoCombatPose': autoCombatPose,
    'showVitalArcs': showVitalArcs,
    'tapOuterToggles': tapOuterToggles,
    'pcDisplay': pcDisplay.name,
    'style': style.name,
    if (overrideSect != null) 'overrideSect': overrideSect,
    if (overrideGender != null) 'overrideGender': overrideGender,
    if (customPoseFiles.isNotEmpty) 'customPoseFiles': customPoseFiles,
    if (orbX != null) 'orbX': orbX,
    if (orbY != null) 'orbY': orbY,
    'sectors': [for (final s in sectors) s.toJson()],
  };

  factory CultivationConfig.fromJson(Map<String, dynamic> json) {
    final rawCount = (json['sectorCount'] as num?)?.toInt() ?? 5;
    final count = supportedCounts.contains(rawCount) ? rawCount : 5;
    final rawSectors = json['sectors'];
    final parsedSectors = <CultivationSector>[];
    if (rawSectors is List) {
      for (var i = 0; i < defaultSectors.length; i++) {
        if (i < rawSectors.length && rawSectors[i] is Map<String, dynamic>) {
          parsedSectors.add(
            CultivationSector.fromJson(
              rawSectors[i] as Map<String, dynamic>,
              fallback: defaultSectors[i],
            ),
          );
        } else {
          parsedSectors.add(defaultSectors[i]);
        }
      }
    } else {
      parsedSectors.addAll(defaultSectors);
    }
    final rawCustom = json['customPoseFiles'];
    final customFiles = <String, String>{};
    if (rawCustom is Map) {
      for (final entry in rawCustom.entries) {
        if (entry.key is String && entry.value is String) {
          customFiles[entry.key as String] = entry.value as String;
        }
      }
    }
    return CultivationConfig(
      sectorCount: count,
      autoCombatPose: json['autoCombatPose'] as bool? ?? true,
      showVitalArcs: json['showVitalArcs'] as bool? ?? true,
      tapOuterToggles: json['tapOuterToggles'] as bool? ?? false,
      pcDisplay: PcCultivationDisplay.fromName(json['pcDisplay'] as String?),
      style: CultivationStyle.fromName(json['style'] as String?),
      overrideSect: json['overrideSect'] as String?,
      overrideGender: json['overrideGender'] as String?,
      customPoseFiles: customFiles,
      sectors: List.unmodifiable(parsedSectors),
      orbX: (json['orbX'] as num?)?.toDouble(),
      orbY: (json['orbY'] as num?)?.toDouble(),
    );
  }
}

class CultivationStorage {
  CultivationStorage._();

  static final instance = CultivationStorage._();
  final _pendingSaves = <String, Object>{};

  Future<CultivationConfig> load(String? scope) async {
    try {
      final file = await ClientPreferences.instance.cultivationFile;
      if (!file.existsSync()) return const CultivationConfig();
      final decoded = jsonDecode(file.readAsStringSync());
      final key = scope?.trim().isNotEmpty == true ? scope!.trim() : 'default';
      final bucket = decoded is Map ? decoded[key] ?? decoded['default'] : null;
      return bucket is Map<String, dynamic>
          ? CultivationConfig.fromJson(bucket)
          : const CultivationConfig();
    } catch (_) {
      return const CultivationConfig();
    }
  }

  Future<void> save(String? scope, CultivationConfig config) async {
    final key = scope?.trim().isNotEmpty == true ? scope!.trim() : 'default';
    final revision = _pendingSaves[key] = Object();
    try {
      await ClientPreferences.instance.editCultivationFile((file) {
        if (!identical(_pendingSaves[key], revision)) return;
        final root = file.existsSync()
            ? jsonDecode(file.readAsStringSync())
            : <String, dynamic>{};
        if (root is! Map<String, dynamic>) {
          throw const FormatException('修行罗盘配置格式错误');
        }
        root[key] = config.toJson();
        final temporary = File('${file.path}.tmp');
        try {
          temporary.writeAsStringSync(jsonEncode(root), flush: true);
          temporary.renameSync(file.path);
        } finally {
          if (temporary.existsSync()) temporary.deleteSync();
        }
      });
    } finally {
      if (identical(_pendingSaves[key], revision)) _pendingSaves.remove(key);
    }
  }
}
