// [INPUT]: 服务端菜单动作、适配包查询、用户分栏与状态、属性和装备快照。
// [OUTPUT]: 青竹经卷人物志分栏、区服默认预设、结构化数值/装备与 JSON 序列化。
// [POS]: 人物属性面板的纯数据模型层；不依赖 Flutter UI，不触碰 lib/core 协议解析。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../core/ansi_commands.dart';
import '../core/ansi_adapter_rules.dart';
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
    final rawId = (json['id'] as String?)?.trim() ?? '';
    final builtin = json['builtin'] == true;
    final id = builtin
        ? switch (rawId) {
            'hp' => 'vitals',
            'score' => 'profile',
            'score1' => 'attributes',
            'equip' => 'equipment',
            _ => rawId,
          }
        : rawId;
    final label = (json['label'] as String?)?.trim() ?? '';
    final command = json['command'] as String? ?? '';
    if (id.isEmpty || label.isEmpty || command.isEmpty) return null;
    final subtitle = (json['subtitle'] as String?)?.trim() ?? '';
    return CharacterFolioTab(
      id: id,
      label: label.length > 12 ? label.substring(0, 12) : label,
      subtitle: subtitle.length > 16 ? subtitle.substring(0, 16) : subtitle,
      command: validCommand(command) ? command.trim() : command,
      template: FolioTabTemplate.fromName(json['template'] as String?),
      enabled: json['enabled'] != false,
      builtin: builtin,
    );
  }

  static final _unresolved = RegExp(r'[;{}]|\$\w+#');
  static final _labelDecoration = RegExp(r'[\s【】\[\]]');
  static final _nonQuery = RegExp(
    r'^(?:mycmds|use|wear|wield|remove|unwield|drop|sell|give|buy|kill|fight|'
    r'perform|exert|quit|destroy|discard|put|get)(?:\s|$)|^equip\s',
    caseSensitive: false,
  );

  static bool validCommand(String command) {
    final line = command.trim();
    return validAnsiCommand(command) &&
        !line.startsWith('_') &&
        !hasAnsiCommandMacro(line) &&
        !_unresolved.hasMatch(line);
  }

  // ZJ 的菜单父项只打开菜单。仅从叶子动作取完整指令。
  static Map<String, String> serverCommands(
    Iterable<GameAction> actions, {
    Iterable<CharacterValue> status = const [],
    AnsiFolioQueries? queries,
  }) {
    final commands = <String, String>{};
    void collect(GameAction action) {
      if (action.menu.isNotEmpty) {
        action.menu.forEach(collect);
        return;
      }
      final command = action.command.trim();
      final label = visibleText(action.label)
          .replaceAll(_labelDecoration, '')
          .toLowerCase();
      final family =
          queries?.familyOf(label) ??
          _queryFamily(label) ??
          _queryFamily(action.key.trim().toLowerCase()) ??
          _queryFamily(command.toLowerCase());
      if (family == null ||
          _nonQuery.hasMatch(command) ||
          !validCommand(action.command)) {
        return;
      }
      commands.putIfAbsent(family, () => command);
    }

    actions.forEach(collect);
    // 状态栏的气血等字段也能绑定恢复动作，只接收明确的查询命令。
    for (final field in status) {
      final command = field.command;
      if (command == null || !validCommand(command)) continue;
      final family = _queryFamily(command.trim().toLowerCase());
      if (family != null) commands.putIfAbsent(family, () => command.trim());
    }
    return commands;
  }

  static final _queryLabels = <String, RegExp>{
    'status': RegExp(r'^(?:状态|人物状态|角色状态|查看状态|气血|生命|健康|行气|hp|status)$'),
    'profile': RegExp(
      r'^(?:人物|人物志|人物信息|人物资料|角色信息|个人信息|个人资料|基本资料|属性|'
      r'人物属性|角色属性|个人属性|综合属性|综合|资料|score|profile|character)$',
    ),
    'attributes': RegExp(
      r'^(?:玄机|属性明细|详细属性|属性详情|扩展属性|战斗属性|score1|attributes)$',
    ),
    'equipment': RegExp(
      r'^(?:装备|装备栏|装备列表|装备信息|装备展示|查看装备|当前装备|人物装备|'
      r'兵甲|穿戴|equipment|equip|arm)$',
    ),
  };

  static String? _queryFamily(String name) {
    for (final entry in _queryLabels.entries) {
      if (entry.value.hasMatch(name)) return entry.key;
    }
    return null;
  }

  static List<CharacterFolioTab> defaultsFor({
    bool isAnsi = false,
    bool structured = false,
    String? statusCommand,
    String? profileCommand,
    String? equipmentCommand,
    String? attributesCommand,
    Map<String, String> structuredCommands = const {},
  }) {
    String? resolve(String? configured, String family) {
      if (configured != null && validCommand(configured)) {
        return configured.trim();
      }
      if (isAnsi && !structured) return null;
      final action = structuredCommands[family];
      return action != null && validCommand(action) ? action.trim() : null;
    }

    final hpCommand = resolve(statusCommand, 'status');
    final scoreCommand = resolve(profileCommand, 'profile');
    final equipCommand = resolve(equipmentCommand, 'equipment');
    final resolvedAttributes = resolve(attributesCommand, 'attributes');
    final tabs = <CharacterFolioTab>[];
    if (hpCommand != null) {
      tabs.add(
        CharacterFolioTab(
          id: 'vitals',
          label: '行气',
          subtitle: hpCommand,
          command: hpCommand,
          template: FolioTabTemplate.vitals,
          builtin: true,
        ),
      );
    }
    if (scoreCommand != null) {
      tabs.add(
        CharacterFolioTab(
          id: 'profile',
          label: '名录',
          subtitle: scoreCommand,
          command: scoreCommand,
          template: FolioTabTemplate.profile,
          builtin: true,
        ),
      );
    }
    if (resolvedAttributes != null) {
      final tab = CharacterFolioTab(
        id: 'attributes',
        label: '玄机',
        subtitle: resolvedAttributes,
        command: resolvedAttributes,
        template: FolioTabTemplate.attributes,
        builtin: true,
      );
      tabs.add(tab);
    }
    if (equipCommand != null) {
      final equipSubtitle = equipCommand.split(RegExp(r'\s+')).first;
      tabs.add(
        CharacterFolioTab(
          id: 'equipment',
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
    this.configuredFields = const {},
    this.inventory = const [],
    this.actions = const [],
  });

  final String rawText;
  final FolioParsedData parsed;
  final DateTime? updatedAt;
  final bool loading;
  final bool isDemo;
  final Map<String, String> configuredFields;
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
    configuredFields: configuredFields,
    inventory: inventory ?? this.inventory,
    actions: actions ?? this.actions,
  );
}
