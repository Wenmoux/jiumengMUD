// [INPUT]: ClientPreferences 配置目录与多账号 PC 双样式、编队及群令偏好。
// [OUTPUT]: PC 玉签/分屏样式、同心群令与编队预设的本地 JSON 原子持久化。
// [POS]: 偏好层只存多账号外观与档案键引用，不存明文口令，不侵入 core。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'preferences.dart';

enum PcMultiAccountStyle {
  tabs('玉签单卷', '玉签'),
  split73('主副分屏', '分屏');

  const PcMultiAccountStyle(this.label, this.shortLabel);
  final String label;
  final String shortLabel;
}

class MultiAccountSquad {
  const MultiAccountSquad({
    required this.id,
    required this.name,
    required this.profileKeys,
  });

  final String id;
  final String name;
  final List<String> profileKeys;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'profileKeys': profileKeys,
  };

  factory MultiAccountSquad.fromJson(Map<String, dynamic> json) {
    final rawKeys = json['profileKeys'];
    final keys = rawKeys is List
        ? rawKeys.whereType<String>().where((s) => s.trim().isNotEmpty).toList()
        : const <String>[];
    return MultiAccountSquad(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : 'squad_${DateTime.now().microsecondsSinceEpoch}',
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : '江湖编队',
      profileKeys: List.unmodifiable(keys),
    );
  }
}

class MultiAccountConfig {
  const MultiAccountConfig({
    this.pcStyle = PcMultiAccountStyle.tabs,
    this.lowHpThreshold = 0.30,
    this.healCommand = 'exert recover',
    this.staggerMs = 300,
    this.broadcastExpanded = true,
    this.sameRealmOnly = false,
    this.squads = const [],
  });

  final PcMultiAccountStyle pcStyle;
  final double lowHpThreshold;
  final String healCommand;
  final int staggerMs;
  final bool broadcastExpanded;
  final bool sameRealmOnly;
  final List<MultiAccountSquad> squads;

  MultiAccountConfig copyWith({
    PcMultiAccountStyle? pcStyle,
    double? lowHpThreshold,
    String? healCommand,
    int? staggerMs,
    bool? broadcastExpanded,
    bool? sameRealmOnly,
    List<MultiAccountSquad>? squads,
  }) {
    return MultiAccountConfig(
      pcStyle: pcStyle ?? this.pcStyle,
      lowHpThreshold: (lowHpThreshold ?? this.lowHpThreshold).clamp(0.05, 0.8),
      healCommand: healCommand ?? this.healCommand,
      staggerMs: (staggerMs ?? this.staggerMs).clamp(0, 2000),
      broadcastExpanded: broadcastExpanded ?? this.broadcastExpanded,
      sameRealmOnly: sameRealmOnly ?? this.sameRealmOnly,
      squads: squads ?? this.squads,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'pcStyle': pcStyle.name,
    'lowHpThreshold': lowHpThreshold,
    'healCommand': healCommand,
    'staggerMs': staggerMs,
    'broadcastExpanded': broadcastExpanded,
    'sameRealmOnly': sameRealmOnly,
    'squads': [for (final s in squads) s.toJson()],
  };

  factory MultiAccountConfig.fromJson(Map<String, dynamic> json) {
    final pcStyle =
        PcMultiAccountStyle.values
            .where((e) => e.name == json['pcStyle'])
            .firstOrNull ??
        PcMultiAccountStyle.tabs;
    final rawThreshold = json['lowHpThreshold'];
    final threshold = rawThreshold is num ? rawThreshold.toDouble() : 0.30;
    final rawStagger = json['staggerMs'];
    final stagger = rawStagger is num ? rawStagger.toInt() : 300;
    final rawHeal = json['healCommand'];
    final heal = rawHeal is String && rawHeal.trim().isNotEmpty
        ? rawHeal.trim()
        : 'exert recover';
    final rawSquads = json['squads'];
    final squads = <MultiAccountSquad>[];
    if (rawSquads is List) {
      for (final entry in rawSquads) {
        if (entry is Map<String, dynamic>) {
          final parsed = MultiAccountSquad.fromJson(entry);
          if (parsed.profileKeys.isNotEmpty) squads.add(parsed);
        }
      }
    }
    return MultiAccountConfig(
      pcStyle: pcStyle,
      lowHpThreshold: threshold.clamp(0.05, 0.8),
      healCommand: heal,
      staggerMs: stagger.clamp(0, 2000),
      broadcastExpanded: json['broadcastExpanded'] is bool
          ? json['broadcastExpanded'] as bool
          : true,
      sameRealmOnly: json['sameRealmOnly'] is bool
          ? json['sameRealmOnly'] as bool
          : false,
      squads: List.unmodifiable(squads),
    );
  }
}

class MultiAccountStorage {
  MultiAccountStorage._();
  static final instance = MultiAccountStorage._();
  static const fileName = 'multi_account.json';

  @visibleForTesting
  Future<File> get file async {
    final dir = await ClientPreferences.instance.configurationDirectory;
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  Future<MultiAccountConfig> load() async {
    try {
      final f = await file;
      if (!f.existsSync()) return const MultiAccountConfig();
      final raw = f.readAsStringSync();
      if (raw.trim().isEmpty) return const MultiAccountConfig();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return MultiAccountConfig.fromJson(decoded);
      }
    } on Object {
      /* 配置文件损坏时回退默认配置，不阻塞启动。 */
    }
    return const MultiAccountConfig();
  }

  Future<void> save(MultiAccountConfig config) async {
    final f = await file;
    if (!f.parent.existsSync()) {
      f.parent.createSync(recursive: true);
    }
    final payload = const JsonEncoder().convert(config.toJson());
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
