// [INPUT]: 适配包 JSON、档案表、菜单、只读条目、武学和正则契约。
// [OUTPUT]: 连接预设、首选档案、端点匹配、频道、菜单资源、结束串与命令路由。
// [POS]: ANSI 规则编译入口；不读取线路、不保存配置、不执行游戏命令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import 'ansi_commands.dart';
import 'catalog.dart';
import 'message_regex.dart';
import 'models.dart' show ChatCategory, GameAction;
import 'protocol/ansi_chat.dart';
import 'protocol/ansi_profile.dart';
import 'protocol/gmcp_protocol.dart';

part 'ansi_adapter_validation.dart';
part 'ansi_fact_rules.dart';
part 'ansi_line_rules.dart';
part 'ansi_skill_rules.dart';
part 'evennia_mapping.dart';
part 'ansi_storage_rules.dart';

const maxAnsiAdapterBytes = 4 * 1024 * 1024;
final _recordEndSgr = RegExp(r'\x1b\[[0-9;]*m');

void _checkRecordEnd(dynamic value) {
  if (value is! String || value.isEmpty || value.length > 128) {
    throw const FormatException('recordEnd 须为 1 至 128 字符的结束串');
  }
  final text = value.replaceAll(_recordEndSgr, '');
  if (text.isEmpty ||
      text.runes.length > 32 ||
      RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]').hasMatch(text)) {
    throw const FormatException('recordEnd 只允许 SGR 和 1 至 32 个可打印字符');
  }
}

Map<String, dynamic> adapterObject(dynamic value, Set<String> keys, String at) {
  if (value is! Map || value.keys.any((key) => !keys.contains(key))) {
    throw FormatException('$at 须为对象，且只能包含 ${keys.join("、")}');
  }
  return Map<String, dynamic>.from(value);
}

String adapterString(dynamic value, String at, {int limit = 256}) {
  if (value is! String ||
      value.isEmpty ||
      value.length > limit ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
    throw FormatException('$at 须为 1 至 $limit 字的单行文本');
  }
  return value;
}

List<dynamic> adapterList(dynamic value, String at, int maximum) {
  if (value is! List || value.length > maximum) {
    throw FormatException('$at 须为最多 $maximum 项的数组');
  }
  return value;
}

String _id(dynamic value, String at) {
  final id = adapterString(value, at, limit: 64);
  if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
    throw FormatException('$at 只能含英文字母、数字、下划线和连字符');
  }
  return id;
}

dynamic _freeze(dynamic value) => switch (value) {
  Map() => Map<String, dynamic>.unmodifiable({
    for (final entry in value.entries)
      entry.key as String: _freeze(entry.value),
  }),
  List() => List<dynamic>.unmodifiable(value.map(_freeze)),
  _ => value,
};

void _pattern(dynamic value, String at) {
  if (value is! String || value.isEmpty) throw FormatException('$at 须为非空正则');
  compileMessageRegex(value);
}

void _choice(dynamic value, Set<String> choices, String at) {
  if (!choices.contains(value))
    throw FormatException('$at 须为 ${choices.join(" / ")}');
}

void _positive(dynamic value, String at, int maximum) {
  if (value is! int || value < 1 || value > maximum) {
    throw FormatException('$at 须为 1 至 $maximum 的整数');
  }
}

void _transforms(dynamic raw, String at) {
  for (final value in adapterList(raw ?? [], at, 4)) {
    _choice(value, {'trim', 'collapseSpaces', 'lowerAscii', 'positiveInt'}, at);
  }
}

final _slots = RegExp(r'\{([A-Za-z0-9_\u3400-\u9fff]{1,32})\}');

CatalogParameter _parameter(dynamic raw) {
  final p = adapterObject(raw, {
    'name',
    'kind',
    'source',
    'optional',
    'maximum',
    'catalogKey',
    'query',
  }, '参数');
  final kind = p['kind'] ?? 'text', source = p['source'] ?? 'input';
  _choice(kind, CatalogValue.values.map((v) => v.name).toSet(), '参数 kind');
  _choice(source, CatalogSource.values.map((v) => v.name).toSet(), '参数 source');
  if (p.containsKey('optional') && p['optional'] is! bool ||
      p.containsKey('maximum') && p['maximum'] is! int) {
    throw const FormatException('参数 optional 或 maximum 类型无效');
  }
  return CatalogParameter(
    name: adapterString(p['name'], '参数 name', limit: 32),
    kind: CatalogValue.values.byName(kind),
    source: CatalogSource.values.byName(source),
    optional: p['optional'] == true,
    maximum: p['maximum'] as int?,
    catalogKey: p['catalogKey'] as String?,
    query: p['query'] as String?,
  );
}

String normalizeAdapterCommand(String command) {
  final value = command.trim();
  final space = value.indexOf(RegExp(r'\s'));
  return space < 0
      ? value.toLowerCase()
      : '${value.substring(0, space).toLowerCase()}${value.substring(space)}';
}

class AnsiAdapterRule {
  AnsiAdapterRule._(
    this.spec,
    this.exact,
    this.parameters,
    this.template,
    this._endPattern,
  );
  final RegExp? _endPattern;
  bool get customEnd => _endPattern != null;
  bool matchesEnd(String line, {required bool tail}) {
    if (!customEnd || tail && spec['completion']['matchTail'] != true)
      return false;
    return AnsiLineRules._match(_endPattern, line) != null;
  }

  String? get snapshotTopic => spec['snapshotTopic'] as String?;
  bool get refreshOnOpen => spec['refreshOnOpen'] == true;
  bool get fallbackToText => spec['onFailure'] == 'text';
  int? get timeoutMs => spec['timeoutMs'] as int?;
  final Map<String, dynamic> spec;
  final List<String> exact;
  final List<CatalogParameter> parameters;
  final RegExp? template;
  String get id => spec['id'] as String;
  String get family => spec['family'] as String;
  bool get panel => spec['mode'] == 'panel';
  bool get builtin => spec['mode'] == 'builtin';
  bool get attachment => spec['attachment'] != null;
  bool hasEffect(String effect) =>
      (spec['effects'] as List? ?? const []).contains(effect);
  String? get refreshCommand => spec['refreshCommand'] as String?;
  String get presentationKind =>
      (spec['presentation'] as Map?)?['kind'] as String? ?? 'text';
  String get title =>
      (spec['presentation'] as Map?)?['title'] as String? ?? family;
  String get firstWord =>
      normalizeAdapterCommand(spec['match']['template'] as String)
          .split(' ')
          .first;
  int get priority => spec['priority'] as int? ?? 0;
  int compareRank(AnsiAdapterRule other) {
    final rank = other.priority.compareTo(priority);
    return rank != 0 ? rank : other.specificity.compareTo(specificity);
  }

  int get specificity =>
      (spec['match']['template'] as String).replaceAll(_slots, '').length;

  Map<String, String>? captures(String command) {
    final normalized = normalizeAdapterCommand(command);
    if (exact.isNotEmpty) return exact.contains(normalized) ? const {} : null;
    final pattern = normalizeAdapterCommand(
      spec['match']['template'] as String,
    );
    final slots = _slots.allMatches(pattern).toList();
    final prefix = pattern.substring(0, slots.first.start);
    if (!normalized.startsWith(prefix)) return null;
    var cursor = prefix.length;
    final values = <String, String>{};
    try {
      for (final (index, parameter) in parameters.indexed) {
        final suffix = pattern.substring(
          slots[index].end,
          index + 1 == slots.length ? pattern.length : slots[index + 1].start,
        );
        final end = index + 1 == slots.length
            ? normalized.endsWith(suffix)
                  ? normalized.length - suffix.length
                  : -1
            : normalized.indexOf(suffix, cursor);
        if (end <= cursor) return null;
        values[parameter.name] = parameter.validate(
          normalized.substring(cursor, end),
          const [],
        );
        cursor = end + suffix.length;
      }
    } on FormatException {
      return null;
    }
    return cursor == normalized.length ? Map.unmodifiable(values) : null;
  }

  String wireCommand(String command, Map<String, String> captures) {
    final wire = spec['wireCommand'] as String?;
    return wire == null
        ? command.trim()
        : wire.replaceAllMapped(_slots, (m) => captures[m[1]]!);
  }
}

class AnsiAdapterMatch {
  const AnsiAdapterMatch(this.package, this.rule, this.command, this.captures);
  final AnsiAdapterPackage package;
  final AnsiAdapterRule rule;
  final String command;
  final Map<String, String> captures;
  String get wireCommand => rule.wireCommand(command, captures);
}

typedef AnsiAdapterConnection = ({
  String? name,
  String host,
  int port,
  String protocol,
  String encoding,
  String lineEnding,
  bool autoLogin,
  String? url,
});

class AnsiEquipmentActions {
  AnsiEquipmentActions(Map<String, Map<String, String>> actions)
    : _actions = {
        for (final entry in actions.entries)
          entry.key: Map.unmodifiable(entry.value),
      };

  final Map<String, Map<String, String>> _actions;

  String? command(String category, String operation) =>
      _actions[category]?[operation];
}

class AnsiEquipmentRules {
  const AnsiEquipmentRules({
    required this.categories,
    required this.slots,
    required this.slotCategories,
    required this.facts,
    required this.flags,
    required this.equipmentCategories,
    required this.propertyLabels,
    required this.consumeVerbs,
    required this.runeCommand,
  });

  final Map<String, String> categories;
  final Map<String, String> slots;
  final Map<String, String> slotCategories;
  final Map<String, String> facts;
  final Map<String, List<String>> flags;
  final Set<String> equipmentCategories;
  final Map<String, String> propertyLabels;
  final Map<String, String> consumeVerbs;
  final String? runeCommand;

  static const empty = AnsiEquipmentRules(
    categories: {},
    slots: {},
    slotCategories: {},
    facts: {},
    flags: {},
    equipmentCategories: {},
    propertyLabels: {},
    consumeVerbs: {},
    runeCommand: null,
  );
}

class AnsiStatusRules {
  const AnsiStatusRules({
    required this.labels,
    required this.identityLabels,
    required this.textLabels,
    required this.aliases,
    required this.primary,
  });

  final List<String> labels;
  final Set<String> identityLabels;
  final Set<String> textLabels;
  final Map<String, String> aliases;
  final List<String> primary;

  static const empty = AnsiStatusRules(
    labels: [],
    identityLabels: {},
    textLabels: {},
    aliases: {},
    primary: [],
  );
}

AnsiStatusRules? _statusRules(dynamic raw) {
  if (raw == null) return null;
  final value = adapterObject(raw, {
    'labels',
    'identityLabels',
    'textLabels',
    'aliases',
    'primary',
  }, 'statusRules');
  List<String> list(Object? input, String at, int limit) {
    final rows = adapterList(input ?? const [], at, limit);
    return List.unmodifiable([
      for (final item in rows) adapterString(item, '$at item', limit: 32),
    ]);
  }

  final labels = list(value['labels'], 'statusRules.labels', 128);
  if (labels.isEmpty) throw const FormatException('statusRules.labels 不能为空');
  final identityLabels = list(
    value['identityLabels'],
    'statusRules.identityLabels',
    32,
  ).toSet();
  final textLabels = list(
    value['textLabels'],
    'statusRules.textLabels',
    64,
  ).toSet();
  final primary = list(value['primary'], 'statusRules.primary', 16);
  final aliasesInput = value['aliases'] ?? const {};
  if (aliasesInput is! Map) {
    throw const FormatException('statusRules.aliases 须为对象');
  }
  final aliases = <String, String>{};
  for (final entry in aliasesInput.entries) {
    aliases[adapterString(entry.key, 'statusRules.aliases key', limit: 32)] =
        adapterString(entry.value, 'statusRules.aliases value', limit: 32);
  }
  return AnsiStatusRules(
    labels: labels,
    identityLabels: Set.unmodifiable(identityLabels),
    textLabels: Set.unmodifiable(textLabels),
    aliases: Map.unmodifiable(aliases),
    primary: primary,
  );
}

class AnsiFolioQueries {
  const AnsiFolioQueries(this.aliases);

  final Map<String, Set<String>> aliases;

  String? familyOf(String value) {
    final normalized = value.trim().toLowerCase();
    for (final entry in aliases.entries) {
      if (entry.value.contains(normalized)) return entry.key;
    }
    return null;
  }
}

AnsiFolioQueries? _folioQueries(dynamic raw) {
  if (raw == null) return null;
  final value = adapterObject(raw, {'aliases'}, 'folioQueries');
  final input = value['aliases'];
  if (input is! Map) {
    throw const FormatException('folioQueries.aliases 须为对象');
  }
  final result = <String, Set<String>>{};
  for (final entry in input.entries) {
    final family = _id(entry.key, 'folioQueries.aliases key');
    if (!const {
      'status',
      'profile',
      'attributes',
      'equipment',
    }.contains(family)) {
      throw FormatException('folioQueries.aliases 不支持查询族 $family');
    }
    final values = adapterList(entry.value, 'folioQueries.aliases.$family', 64);
    result[family] = {
      for (final item in values)
        adapterString(
          item,
          'folioQueries.aliases.$family item',
          limit: 64,
        ).trim().toLowerCase(),
    };
  }
  return AnsiFolioQueries(
    Map.unmodifiable({
      for (final entry in result.entries)
        entry.key: Set.unmodifiable(entry.value),
    }),
  );
}

AnsiEquipmentRules? _equipmentRules(dynamic raw) {
  if (raw == null) return null;
  final value = adapterObject(raw, {
    'categories',
    'slots',
    'slotCategories',
    'facts',
    'flags',
    'equipmentCategories',
    'propertyLabels',
    'consumeVerbs',
    'runeCommand',
  }, 'equipmentRules');

  Map<String, String> strings(Object? input, String at, {int limit = 128}) {
    if (input is! Map) throw FormatException('$at 须为对象');
    final object = Map<String, dynamic>.from(input);
    if (object.length > 512) throw FormatException('$at 最多 512 项');
    return {
      for (final entry in object.entries)
        _id(entry.key, '$at key'): adapterString(
          entry.value,
          '$at value',
          limit: limit,
        ),
    };
  }

  final flagsInput = value['flags'] ?? const {};
  if (flagsInput is! Map) {
    throw const FormatException('equipmentRules.flags 须为对象');
  }
  final flagsRaw = Map<String, dynamic>.from(flagsInput);
  if (flagsRaw.length > 128) {
    throw const FormatException('equipmentRules.flags 最多 128 项');
  }
  final flags = <String, List<String>>{};
  for (final entry in flagsRaw.entries) {
    final key = _id(entry.key, 'equipmentRules.flags key');
    final rows = adapterList(entry.value, 'equipmentRules.flags.$key', 16);
    flags[key] = List.unmodifiable([
      for (final item in rows) _id(item, 'equipmentRules.flags.$key item'),
    ]);
  }
  final categories = strings(
    value['categories'] ?? const {},
    'equipmentRules.categories',
    limit: 32,
  );
  final slots = strings(
    value['slots'] ?? const {},
    'equipmentRules.slots',
    limit: 32,
  );
  final slotCategories = strings(
    value['slotCategories'] ?? const {},
    'equipmentRules.slotCategories',
    limit: 32,
  );
  final facts = strings(
    value['facts'] ?? const {},
    'equipmentRules.facts',
    limit: 32,
  );
  final propertyLabels = strings(
    value['propertyLabels'] ?? const {},
    'equipmentRules.propertyLabels',
    limit: 64,
  );
  final categoryList = adapterList(
    value['equipmentCategories'] ?? const [],
    'equipmentRules.equipmentCategories',
    128,
  );
  final equipmentCategories = {
    for (final item in categoryList)
      adapterString(item, 'equipmentRules.equipmentCategories item', limit: 32),
  };
  final consume = strings(
    value['consumeVerbs'] ?? const {},
    'equipmentRules.consumeVerbs',
    limit: 32,
  );
  final runeCommand = value['runeCommand'] == null
      ? null
      : adapterString(
          value['runeCommand'],
          'equipmentRules.runeCommand',
          limit: 256,
        );
  if (runeCommand != null &&
      (runeCommand.contains(';') || hasAnsiCommandMacro(runeCommand))) {
    throw const FormatException('equipmentRules.runeCommand 须为单条命令');
  }
  return AnsiEquipmentRules(
    categories: Map.unmodifiable(categories),
    slots: Map.unmodifiable(slots),
    slotCategories: Map.unmodifiable(slotCategories),
    facts: Map.unmodifiable(facts),
    flags: Map.unmodifiable({
      for (final entry in flags.entries)
        entry.key: List<String>.unmodifiable(entry.value),
    }),
    equipmentCategories: Set.unmodifiable(equipmentCategories),
    propertyLabels: Map.unmodifiable(propertyLabels),
    consumeVerbs: Map.unmodifiable(consume),
    runeCommand: runeCommand,
  );
}

AnsiEquipmentActions? _equipmentActions(dynamic raw) {
  if (raw == null) return null;
  if (raw is! Map || raw.length > 32) {
    throw const FormatException('equipmentActions 须为最多 32 项的对象');
  }
  final result = <String, Map<String, String>>{};
  for (final entry in raw.entries) {
    final category = _id(entry.key, 'equipmentActions category');
    final actions = adapterObject(entry.value, {
      'equip',
      'unequip',
    }, 'equipmentActions.$category');
    final parsed = <String, String>{};
    for (final operation in actions.keys) {
      final command = actions[operation];
      if (command == null) continue;
      final value = adapterString(
        command,
        'equipmentActions.$category.$operation',
      );
      if (value.contains(';') || hasAnsiCommandMacro(value)) {
        throw FormatException('equipmentActions.$category.$operation 须为单条游戏命令');
      }
      if (RegExp(r'\{(?!id\}|slot\})').hasMatch(value)) {
        throw FormatException(
          'equipmentActions.$category.$operation 只支持 {id} 和 {slot}',
        );
      }
      parsed[operation] = value;
    }
    if (parsed.isNotEmpty) result[category] = parsed;
  }
  return AnsiEquipmentActions(result);
}

Map<String, List<GameAction>> _clientActions(dynamic raw) {
  final result = <String, List<GameAction>>{};
  for (final value in adapterList(raw ?? [], 'clientActions', 128)) {
    final item = adapterObject(value, {
      'family',
      'id',
      'name',
      'command',
    }, 'clientAction');
    final command = adapterString(item['command'], 'clientAction command');
    if (command.contains(';')) {
      throw const FormatException('clientAction command 须为单条命令');
    }
    final family = _id(item['family'], 'clientAction family');
    final action = GameAction(
      key: _id(item['id'], 'clientAction id'),
      label: adapterString(item['name'], 'clientAction name', limit: 64),
      command: command,
    );
    result.putIfAbsent(family, () => []).add(action);
  }
  return {
    for (final entry in result.entries)
      entry.key: List<GameAction>.unmodifiable(entry.value),
  };
}

class AnsiAdapterPackage {
  AnsiAdapterPackage._(
    this.json,
    this.connection,
    this.menus,
    this.parsers,
    this.rules,
    this.channels,
    this.storage,
    this.clientActions,
    this.equipmentActions,
    this.equipmentRules,
    this.statusRules,
    this.folioQueries,
    this.skillCommands,
    this.autoMoves,
    this.evenniaMapping,
    this.gmcpMapping,
  ) : lines = AnsiLineRules(json) {
    for (final rule in rules) {
      if (rule.refreshCommand != null)
        refresh[rule.family] = rule.refreshCommand!;
      if (rule.attachment) {
        inspectionItem = rule;
      } else if (rule.exact.isNotEmpty) {
        for (final command in rule.exact) {
          if (_exact.containsKey(command))
            throw FormatException('重复命令路由 $command');
          _exact[command] = rule;
        }
      } else {
        _templates.putIfAbsent(rule.firstWord, () => []).add(rule);
      }
    }
    for (final bucket in _templates.values) {
      bucket.sort((a, b) => a.compareRank(b));
    }
  }
  final Map<String, dynamic> json;
  final AnsiAdapterConnection? connection;
  final AnsiLineRules lines;
  final Map<String, ChatCategory?> channels;
  final List<AnsiCommandGroup> menus;
  final Map<String, Map<String, dynamic>> parsers;
  final List<AnsiAdapterRule> rules;
  final List<AnsiStorageDefinition> storage;
  final Map<String, List<GameAction>> clientActions;
  final AnsiEquipmentActions? equipmentActions;
  final AnsiEquipmentRules? equipmentRules;
  final AnsiStatusRules? statusRules;
  final AnsiFolioQueries? folioQueries;
  final AnsiSkillCommands? skillCommands;
  final AnsiAutoMoves? autoMoves;
  final _exact = <String, AnsiAdapterRule>{};
  final _templates = <String, List<AnsiAdapterRule>>{};
  final refresh = <String, String>{};
  AnsiAdapterRule? inspectionItem;
  int evaluations = 0;
  String get id => json['id'] as String;
  String get name => json['name'] as String;
  int get version => json['version'] as int;
  String? get recordEnd => json['recordEnd'] as String?;
  String? get recordEndText => recordEnd?.replaceAll(_recordEndSgr, '');
  final EvenniaMapping? evenniaMapping;
  String? get projectionId =>
      evenniaMapping?.id ?? json['projection'] as String?;
  final GmcpMapping? gmcpMapping;
  String? get gmcpProjection => gmcpMapping == null
      ? json['gmcpProjection'] as String?
      : json['gmcpProjection']['id'] as String;
  List<String> get profiles => List<String>.from(json['scope']['profiles']);
  String get preferredProfile =>
      json['scope']['preferredProfile'] as String? ??
      (profiles.contains(AnsiProfile.generic.name)
          ? AnsiProfile.generic.name
          : profiles.first);

  /// 区服业务能力只从适配包读取。
  /// ANSI、Telnet、ZJ 和 WebSocket 的传输能力仍由协议层提供。
  bool hasCapability(String name) =>
      (json['capabilities'] as Map?)?[name] == true;

  String? commandFor(String name) =>
      ((json['commands'] as Map?)?[name] as String?)?.trim();

  String? personTarget(String command) => lines.targetOf(command, true);

  late final menuAssets = Map<String, Map<String, String>>.unmodifiable({
    for (final raw in (json['menuAssets'] as List? ?? const []))
      raw['id'] as String: (raw as Map).cast<String, String>(),
  });

  bool declaresEndpoint(String host, int port) {
    final preset = connection;
    return preset != null &&
        preset.host.toLowerCase() == AnsiProfile.endpointHost(host) &&
        (!host.contains('://') || host.trim() == preset.url) &&
        preset.port == port;
  }

  bool _sameDefaults(
    List<AnsiCommandGroup> groups,
    List<AnsiCommandGroup> defaults,
  ) {
    if (groups.length != defaults.length) return false;
    for (final (index, group) in groups.indexed) {
      final original = defaults[index];
      if (sameAnsiGroupContents(group, original)) continue;
      if (original.id != null ||
          !isGeneratedGroupId(group.id) ||
          !sameAnsiGroupContents(group, original.copyWith(id: group.id))) {
        return false;
      }
    }
    return true;
  }

  List<AnsiCommandGroup> mergeMenus(
    List<AnsiCommandGroup> existing, {
    AnsiAdapterPackage? previous,
  }) {
    if (menus.isEmpty) return List.unmodifiable(existing);
    if (existing.isEmpty) return menus;
    if (_sameDefaults(existing, commonAnsiGroups) ||
        previous != null && _sameDefaults(existing, previous.menus)) {
      if (!menus.any(
        (g) => !g.listOnly && currentAnsiDefaultName(g.name) == '常用指令',
      )) {
        return menus;
      }
      return addAnsiRobotButtons(
        menus,
        buttons: existing
            .expand((g) => g.commands)
            .where(ansiRobotButtons.contains),
      );
    }
    final merged = [...existing];
    final retained = <(String, String)>{};
    bool matches(AnsiCommandGroup current, AnsiCommandGroup original) =>
        jsonEncode(withoutDefaultRobotButtons(current).toJson()) ==
        jsonEncode(withoutDefaultRobotButtons(original).toJson());
    void replace(int index, AnsiCommandGroup menu) {
      retained.addAll(merged[index].commands.where(ansiRobotButtons.contains));
      merged[index] = menu;
    }

    for (final menu in menus) {
      final current = menu.id == null
          ? null
          : merged.where((g) => g.id == menu.id).firstOrNull;
      if (current != null) {
        if (!matches(current, menu)) {
          final original = previous?.menus
              .where((g) => g.id == menu.id)
              .firstOrNull;
          if (original == null) {
            throw FormatException('适配包菜单 ${menu.id} 与本机菜单冲突，原菜单已保留');
          }
          if (matches(current, original)) {
            replace(merged.indexOf(current), menu);
          }
        }
      } else {
        final defaultIndex = merged.indexWhere(
          (group) =>
              group.name == menu.name &&
              (isBuiltinAnsiGroup(group) ||
                  menu.id == null && sameAnsiGroupContents(group, menu)),
        );
        if (defaultIndex >= 0) {
          replace(defaultIndex, menu);
        } else {
          merged.add(menu);
        }
      }
    }
    return AnsiCommandGroup.parse([
      for (final group in addAnsiRobotButtons(merged, buttons: retained))
        group.toJson(),
    ]);
  }

  AnsiAdapterMatch? match(String command) {
    final normalized = normalizeAdapterCommand(command);
    final exact = _exact[normalized];
    if (exact != null) {
      evaluations++;
      return AnsiAdapterMatch(this, exact, command, const {});
    }
    AnsiAdapterMatch? winner;
    for (final rule
        in _templates[normalized.split(RegExp(r'\s+')).first] ??
            const <AnsiAdapterRule>[]) {
      if (winner != null && rule.compareRank(winner.rule) > 0) break;
      evaluations++;
      final values = rule.captures(normalized);
      if (values == null) continue;
      if (winner != null)
        throw FormatException('路由歧义：${winner.rule.id}、${rule.id}');
      winner = AnsiAdapterMatch(this, rule, command, values);
    }
    return winner;
  }

  static AnsiAdapterPackage decode(String source) {
    if (utf8.encode(source).length > maxAnsiAdapterBytes) {
      throw const FormatException('适配包超过 4 MiB');
    }
    return parse(jsonDecode(source));
  }

  static AnsiAdapterPackage parse(dynamic raw) {
    try {
      return _parse(raw);
    } on TypeError catch (_) {
      throw const FormatException('适配包字段类型无效');
    }
  }

  static AnsiAdapterPackage _parse(dynamic raw) {
    final p = adapterObject(raw, {
      'format',
      'schemaVersion',
      'id',
      'version',
      'name',
      'engineVersion',
      'scope',
      'connection',
      'menus',
      'commandGroups',
      'parsers',
      'rules',
      'recordEnd',
      'channels',
      'statusFields',
      'gpsWorldKey',
      'metadata',
      'connectCommands',
      'login',
      'room',
      'roomEntities',
      'person',
      'object',
      'serverCommands',
      'chatChannels',
      'panels',
      'capabilities',
      'commands',
      'menuAssets',
      'projection',
      'gmcpProjection',
      'storage',
      'clientActions',
      'equipmentActions',
      'equipmentRules',
      'statusRules',
      'folioQueries',
      'actorQueries',
      'skillCommands',
      'autoMoves',
    }, '适配包');
    if (utf8.encode(jsonEncode(p)).length > maxAnsiAdapterBytes ||
        p['format'] != 'jiumeng-ansi-adapter' ||
        p['schemaVersion'] != 1 ||
        p['engineVersion'] != 1) {
      throw const FormatException('适配包大小、格式或引擎版本不支持');
    }
    _id(p['id'], '适配包 id');
    adapterString(p['name'], '适配包 name', limit: 128);
    _positive(p['version'], '适配包 version', 2147483647);
    final connection = p['connection'] == null
        ? null
        : _connection(p['connection']);
    final storage = _storageDefinitions(p['storage']);
    final clientActions = _clientActions(p['clientActions']);
    final equipmentActions = _equipmentActions(p['equipmentActions']);
    final equipmentRules = _equipmentRules(p['equipmentRules']);
    final statusRules = _statusRules(p['statusRules']);
    final folioQueries = _folioQueries(p['folioQueries']);
    final projection = p['projection'];
    final evennia = projection is Map ? EvenniaMapping.parse(projection) : null;
    if (evennia == null && p.containsKey('projection')) {
      _id(projection, 'projection');
    }
    final gmcp = p['gmcpProjection'];
    final mapping = gmcp is Map ? GmcpMapping.parse(gmcp) : null;
    if (mapping == null && p.containsKey('gmcpProjection')) {
      final projection = adapterString(
        p['gmcpProjection'],
        'gmcpProjection',
        limit: 64,
      );
      if (!RegExp(r'^[A-Za-z][A-Za-z0-9_.-]*$').hasMatch(projection)) {
        throw const FormatException('gmcpProjection 标识无效');
      }
    }
    if (p.containsKey('recordEnd')) _checkRecordEnd(p['recordEnd']);
    if (p.containsKey('statusFields')) {
      final slots = adapterList(p['statusFields'], 'statusFields', 7);
      if (slots.length != 7 || slots.toSet().length != 7) {
        throw const FormatException('statusFields 须包含昵称旁字段和六个不同属性');
      }
      for (final name in slots) {
        adapterString(name, 'statusFields 字段名', limit: 24);
      }
    }
    if (p.containsKey('gpsWorldKey')) {
      adapterString(p['gpsWorldKey'], 'gpsWorldKey', limit: 256);
    }
    if (p.containsKey('metadata') && p['metadata'] is! Map) {
      throw const FormatException('metadata 须为对象');
    }
    if (p.containsKey('capabilities')) {
      final capabilities = adapterObject(
        p['capabilities'],
        (p['capabilities'] as Map).keys.map((key) => key.toString()).toSet(),
        'capabilities',
      );
      if (capabilities.length > 64 ||
          capabilities.keys.any(
            (key) =>
                !RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,63}$').hasMatch(key) ||
                capabilities[key] is! bool,
          )) {
        throw const FormatException('capabilities 须为布尔能力对象');
      }
    }
    if (p.containsKey('commands')) {
      final commands = adapterObject(
        p['commands'],
        (p['commands'] as Map).keys.map((key) => key.toString()).toSet(),
        'commands',
      );
      if (commands.length > 128) {
        throw const FormatException('commands 最多声明 128 个命令');
      }
      for (final entry in commands.entries) {
        if (!RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,63}$').hasMatch(entry.key)) {
          throw const FormatException('commands 名称无效');
        }
        final command = adapterString(entry.value, 'commands.${entry.key}');
        if (command.contains(';') || hasAnsiCommandMacro(command)) {
          throw const FormatException('commands 只能声明单条游戏命令');
        }
      }
    }
    if (p.containsKey('panels')) {
      final panels = adapterObject(p['panels'], {'unmatched'}, 'panels');
      _choice(panels['unmatched'], {'text', 'builtin'}, 'panels.unmatched');
    }
    if (p.containsKey('connectCommands')) {
      for (final order in adapterList(
        p['connectCommands'],
        'connectCommands',
        16,
      )) {
        final text = adapterString(order, '连接指令', limit: 256);
        if (text.trim() != text ||
            text.startsWith('_') ||
            text.contains(';') ||
            hasAnsiCommandMacro(text)) {
          throw const FormatException('连接指令须为单条游戏命令');
        }
      }
    }
    final scope = adapterObject(p['scope'], {
      'mode',
      'profiles',
      'preferredProfile',
    }, 'scope');
    if (scope['mode'] != 'ansi') throw const FormatException('适配包只支持 ANSI');
    final profiles = adapterList(scope['profiles'], 'profiles', 64);
    if (profiles.isEmpty || profiles.toSet().length != profiles.length) {
      throw const FormatException('profiles 须非空且无重复');
    }
    for (final profile in profiles) {
      if (!AnsiProfile.isValidId(profile)) {
        throw const FormatException('profile 必须是合法的档案 ID');
      }
    }
    if (scope.containsKey('preferredProfile') &&
        !profiles.contains(scope['preferredProfile'])) {
      throw const FormatException('首选档案必须列在 scope.profiles 中');
    }
    if (p.containsKey('commandGroups')) {
      if (p.containsKey('menus')) {
        throw const FormatException('commandGroups 与 menus 只需填写一个');
      }
      p['menus'] = p.remove('commandGroups');
    }
    final menus = AnsiCommandGroup.parse(p['menus']);
    _checkMenus(
      p['menus'] as List,
      menus,
      adapterList(p['menuAssets'] ?? const [], 'menuAssets', 16),
    );
    if (p['parsers'] is! Map ||
        (p['parsers'] as Map).length > 128 ||
        (p['parsers'] as Map).isEmpty) {
      throw const FormatException('parsers 须为 1 至 128 个具名描述');
    }
    final parsers = <String, Map<String, dynamic>>{};
    for (final entry in (p['parsers'] as Map).entries) {
      parsers[_id(entry.key, 'parser id')] = _parser(entry.value);
    }
    void checkParser(String name, Set<String> path) {
      if (!parsers.containsKey(name) || !path.add(name) || path.length > 4)
        throw const FormatException('解析器引用缺失、循环或嵌套超过四层');
      final parser = parsers[name]!;
      for (final ref in [
        if (parser['itemParserRef'] != null) parser['itemParserRef'] as String,
        if (parser['fieldParserRef'] != null)
          parser['fieldParserRef'] as String,
        ...(parser['sectionParserRefs'] as Map? ?? const {}).values
            .cast<String>(),
      ]) {
        checkParser(ref, {...path});
      }
    }

    for (final name in parsers.keys) {
      checkParser(name, {});
    }
    final rules = adapterList(
      p['rules'],
      'rules',
      256,
    ).map((r) => _rule(r, parsers)).toList();
    if (rules.isEmpty ||
        rules.map((r) => r.id).toSet().length != rules.length) {
      throw const FormatException('rules 须非空且 id 唯一');
    }
    final topicFamilies = <String, String>{};
    for (final rule in rules) {
      final topic = rule.snapshotTopic;
      if (topic == null) continue;
      if (connection?.protocol != 'evennia' || p['projection'] == null) {
        throw const FormatException('snapshotTopic 需要 Evennia 线路和 projection');
      }
      final event = evennia?.topics[topic];
      if (EvenniaMapping.reservedTopics.contains(topic) ||
          event != null && event != rule.family) {
        throw FormatException('快照主题 $topic 与结构化事件冲突');
      }
      if (topicFamilies.putIfAbsent(topic, () => rule.family) != rule.family) {
        throw FormatException('同一快照主题 $topic 只能使用一个解析器');
      }
    }
    final refresh = <String>{},
        attachments = <String>{},
        templates = <(String, int)>{};
    for (final rule in rules) {
      if (rule.refreshCommand != null && !refresh.add(rule.family)) {
        throw FormatException('查询族 ${rule.family} 重复声明刷新入口');
      }
      if (rule.attachment && !attachments.add('inspection.item')) {
        throw const FormatException('inspection.item 重复挂载');
      }
      if (!rule.attachment &&
          rule.template != null &&
          !templates.add((rule.template!.pattern, rule.priority))) {
        throw const FormatException('模板路由重复');
      }
    }
    for (final rule in rules) {
      for (final action in rule.spec['actions'] as List) {
        if (action['kind'] == 'refresh' &&
            action['target'] == 'family' &&
            !refresh.contains(action['family'])) {
          throw FormatException('动作 ${action['id']} 缺少唯一 family 刷新入口');
        }
      }
    }
    return AnsiAdapterPackage._(
      _freeze(p),
      connection,
      menus,
      Map.unmodifiable(parsers),
      List.unmodifiable(rules),
      p.containsKey('channels') ? parseAnsiChannels(p['channels']) : const {},
      List.unmodifiable(storage),
      Map.unmodifiable(clientActions),
      equipmentActions,
      equipmentRules,
      statusRules,
      folioQueries,
      p.containsKey('skillCommands')
          ? AnsiSkillCommands.parse(p['skillCommands'])
          : null,
      p.containsKey('autoMoves') ? AnsiAutoMoves.parse(p['autoMoves']) : null,
      evennia,
      mapping,
    );
  }
}
