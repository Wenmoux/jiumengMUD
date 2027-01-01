// [INPUT]: 档案缺省指令、适配包装备查询、用户分栏与状态、属性和装备快照。
// [OUTPUT]: 青竹经卷人物志分栏、区服默认预设、结构化数值/装备与 JSON 序列化。
// [POS]: 人物属性面板的纯数据模型层；不依赖 Flutter UI，不触碰 lib/core 协议解析。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../core/models.dart';

enum FolioTabTemplate {
  vitals('脉象行气', '气血/内力双层进度条与核心状态卡'),
  profile('六维名录', '身世名帖、先天后天水墨雷达图与攻防概要'),
  attributes('朱丝玄机', '智能分组属性卡片与五行灵抗徽章'),
  equipment('兵甲披挂', '分部装备槽、奇珍灵槽与暗金铭文详情卡'),
  raw('宣纸原文', '完整保留服务端彩色原始卷面');

  const FolioTabTemplate(this.label, this.description);

  final String label;
  final String description;

  static FolioTabTemplate fromName(String? raw) => values.firstWhere(
    (item) => item.name == raw,
    orElse: () => FolioTabTemplate.attributes,
  );
}

class CharacterFolioTab {
  const CharacterFolioTab({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.command,
    required this.template,
    this.enabled = true,
    this.builtin = false,
  });

  final String id;
  final String label;
  final String subtitle;
  final String command;
  final FolioTabTemplate template;
  final bool enabled;
  final bool builtin;

  CharacterFolioTab copyWith({
    String? id,
    String? label,
    String? subtitle,
    String? command,
    FolioTabTemplate? template,
    bool? enabled,
    bool? builtin,
  }) => CharacterFolioTab(
    id: id ?? this.id,
    label: label ?? this.label,
    subtitle: subtitle ?? this.subtitle,
    command: command ?? this.command,
    template: template ?? this.template,
    enabled: enabled ?? this.enabled,
    builtin: builtin ?? this.builtin,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'subtitle': subtitle,
    'command': command,
    'template': template.name,
    'enabled': enabled,
    'builtin': builtin,
  };

  static CharacterFolioTab? fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    final label = (json['label'] as String?)?.trim() ?? '';
    final command = (json['command'] as String?)?.trim() ?? '';
    if (id.isEmpty || label.isEmpty || command.isEmpty) return null;
    final subtitle = (json['subtitle'] as String?)?.trim() ?? '';
    return CharacterFolioTab(
      id: id,
      label: label.length > 12 ? label.substring(0, 12) : label,
      subtitle: subtitle.length > 16 ? subtitle.substring(0, 16) : subtitle,
      command: command.length > 120 ? command.substring(0, 120) : command,
      template: FolioTabTemplate.fromName(json['template'] as String?),
      enabled: json['enabled'] != false,
      builtin: json['builtin'] == true,
    );
  }

  static List<CharacterFolioTab> defaultsFor({
    required bool isAnsi,
    required bool structured,
    String? statusCommand,
    String? profileCommand,
    String? equipmentCommand,
    String? attributesCommand,
    Map<String, String> structuredCommands = const {},
  }) {
    final hpCommand = statusCommand ?? structuredCommands['status'];
    final scoreCommand = profileCommand ?? structuredCommands['profile'];
    final equipCommand = equipmentCommand ?? structuredCommands['equipment'];
    final resolvedAttributes =
        attributesCommand ?? structuredCommands['attributes'];
    final tabs = <CharacterFolioTab>[];
    if (hpCommand != null && hpCommand.trim().isNotEmpty) {
      tabs.add(
        CharacterFolioTab(
          id: 'hp',
          label: '行气',
          subtitle: hpCommand,
          command: hpCommand,
          template: FolioTabTemplate.vitals,
          builtin: true,
        ),
      );
    }
    if (scoreCommand != null && scoreCommand.trim().isNotEmpty) {
      tabs.add(
        CharacterFolioTab(
          id: 'score',
          label: '名录',
          subtitle: scoreCommand,
          command: scoreCommand,
          template: FolioTabTemplate.profile,
          builtin: true,
        ),
      );
    }
    if (resolvedAttributes != null && resolvedAttributes.trim().isNotEmpty) {
      final tab = CharacterFolioTab(
        id: 'score1',
        label: '玄机',
        subtitle: resolvedAttributes,
        command: resolvedAttributes,
        template: FolioTabTemplate.attributes,
        builtin: true,
      );
      if (tabs.isEmpty) {
        tabs.add(tab);
      } else {
        tabs.insert(tabs.length - 1, tab);
      }
    }
    if (equipCommand != null && equipCommand.trim().isNotEmpty) {
      final equipSubtitle = equipCommand.split(RegExp(r'\s+')).first;
      tabs.add(
        CharacterFolioTab(
          id: 'equip',
          label: '兵甲',
          subtitle: equipSubtitle,
          command: equipCommand,
          template: FolioTabTemplate.equipment,
          builtin: true,
        ),
      );
    }
    if (tabs.isEmpty) {
      tabs.add(
        const CharacterFolioTab(
          id: 'raw',
          label: '原文',
          subtitle: '等待服务端指令',
          command: '',
          template: FolioTabTemplate.raw,
          builtin: true,
        ),
      );
    }
    return tabs;
  }
}

class FolioVital {
  const FolioVital({
    required this.name,
    required this.raw,
    this.current,
    this.effective,
    this.maximum,
    this.bonus,
    this.percent,
    this.command,
  });

  final String name;
  final String raw;
  final num? current;
  final num? effective;
  final num? maximum;
  final String? bonus;
  final int? percent;
  final String? command;

  double? get currentRatio {
    final maxVal = maximum ?? effective;
    if (current == null || maxVal == null || maxVal <= 0) return null;
    return (current! / maxVal).clamp(0.0, 1.0).toDouble();
  }

  double? get effectiveRatio {
    if (effective == null || maximum == null || maximum! <= 0) return null;
    return (effective! / maximum!).clamp(0.0, 1.0).toDouble();
  }
}

class FolioCoreStat {
  const FolioCoreStat({
    required this.name,
    required this.innate,
    required this.effective,
    this.raw = '',
  });

  final String name;
  final num innate;
  final num effective;
  final String raw;
}

class FolioAttrPair {
  const FolioAttrPair({
    required this.label,
    required this.value,
    this.raw = '',
    this.command,
  });

  final String label;
  final String value;
  final String raw;
  final String? command;
}

class FolioAttrGroup {
  const FolioAttrGroup({
    required this.title,
    required this.items,
    this.isElements = false,
  });

  final String title;
  final List<FolioAttrPair> items;
  final bool isElements;
}

enum FolioEquipCategory {
  weapon('兵器'),
  armor('防具'),
  accessory('灵饰'),
  spirit('奇珍');

  const FolioEquipCategory(this.label);
  final String label;
}

enum FolioEquipRarity {
  common('凡品'),
  fine('精良'),
  rare('珍品'),
  epic('玄品'),
  legendary('仙品'),
  darkGold('暗金');

  const FolioEquipRarity(this.label);
  final String label;
}

class FolioEquipItem {
  const FolioEquipItem({
    required this.slotKey,
    required this.slotLabel,
    required this.name,
    required this.category,
    this.id = '',
    this.rarity = FolioEquipRarity.common,
    this.gradeTag = '',
    this.forgeStars,
    this.suitName = '',
    this.suitCount = '',
    this.properties = const [],
    this.description = '',
    this.actions = const [],
    this.isSpirit = false,
  });

  final String slotKey;
  final String slotLabel;
  final String name;
  final FolioEquipCategory category;
  final String id;
  final FolioEquipRarity rarity;
  final String gradeTag;
  final int? forgeStars;
  final String suitName;
  final String suitCount;
  final List<FolioAttrPair> properties;
  final String description;
  final List<GameAction> actions;
  final bool isSpirit;
}

class FolioParsedData {
  const FolioParsedData({
    this.characterName,
    this.sect,
    this.title,
    this.realmLevel,
    this.vitals = const [],
    this.metrics = const [],
    this.coreStats = const [],
    this.groups = const [],
    this.equipment = const [],
    this.suitSummary = '',
    this.unmatchedLines = const [],
  });

  final String? characterName;
  final String? sect;
  final String? title;
  final String? realmLevel;
  final List<FolioVital> vitals;
  final List<FolioAttrPair> metrics;
  final List<FolioCoreStat> coreStats;
  final List<FolioAttrGroup> groups;
  final List<FolioEquipItem> equipment;
  final String suitSummary;
  final List<String> unmatchedLines;

  bool get hasStructuredContent =>
      vitals.isNotEmpty ||
      metrics.isNotEmpty ||
      coreStats.isNotEmpty ||
      groups.isNotEmpty ||
      equipment.isNotEmpty;
}

class FolioTabSnapshot {
  const FolioTabSnapshot({
    this.rawText = '',
    this.parsed = const FolioParsedData(),
    this.updatedAt,
    this.loading = false,
    this.isDemo = false,
    this.inventory = const [],
    this.actions = const [],
  });

  final String rawText;
  final FolioParsedData parsed;
  final DateTime? updatedAt;
  final bool loading;
  final bool isDemo;
  final List<InventoryItem> inventory;
  final List<GameAction> actions;

  bool get isEmpty =>
      rawText.trim().isEmpty &&
      !parsed.hasStructuredContent &&
      inventory.isEmpty &&
      actions.isEmpty;

  FolioTabSnapshot copyWith({
    String? rawText,
    FolioParsedData? parsed,
    DateTime? updatedAt,
    bool? loading,
    bool? isDemo,
    List<InventoryItem>? inventory,
    List<GameAction>? actions,
  }) => FolioTabSnapshot(
    rawText: rawText ?? this.rawText,
    parsed: parsed ?? this.parsed,
    updatedAt: updatedAt ?? this.updatedAt,
    loading: loading ?? this.loading,
    isDemo: isDemo ?? this.isDemo,
    inventory: inventory ?? this.inventory,
    actions: actions ?? this.actions,
  );
}
