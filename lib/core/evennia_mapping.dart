// [INPUT]: 适配包 projection 对象与 Evennia 业务消息。
// [OUTPUT]: 主题路由、字段别名、属性标签、交互动词和名册匹配器。
// [POS]: 结构化线路的配置边界，供场景和面板共享。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'ansi_adapter_rules.dart';

class EvenniaMapping {
  static const reservedTopics = {
    'text',
    'prompt',
    'logged_in',
    'logged_out',
    'redirect',
  };
  EvenniaMapping._(Map<String, dynamic> spec) {
    id = _id(spec['id'], 'projection.id');
    final names = adapterObject(spec['topics'], const {
      'room',
      'exits',
      'entities',
      'status',
      'vitals',
      'combat',
      'chat',
    }, 'projection.topics');
    final routes = <String, String>{};
    for (final entry in names.entries) {
      final topic = adapterString(entry.value, 'projection.topics', limit: 96);
      if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9_.-]*$').hasMatch(topic) ||
          routes.containsKey(topic) ||
          reservedTopics.contains(topic)) {
        throw FormatException('主题重复、保留或无效：$topic');
      }
      routes[topic] = entry.key;
    }
    topics = Map.unmodifiable(routes);
    final aliases = adapterObject(spec['aliases'] ?? {}, const {
      'room',
      'destination',
      'entities',
      'entity',
      'action',
      'identity',
      'status',
      'equipment',
      'vitals',
      'combat',
      'opponent',
      'chat',
      'inventory',
      'item',
      'skills',
      'skill',
    }, 'projection.aliases');
    for (final entry in aliases.entries) {
      final table = _table(entry.value, entry.key, alias: true);
      if (table.values.toSet().length != table.length) {
        throw FormatException('字段别名冲突：${entry.key}');
      }
      _aliases[entry.key] = table;
    }
    resources = _table(spec['resources'], 'resources');
    attributes = _table(spec['attributes'], 'attributes');
    identity = _table(spec['identity'], 'identity');
    conditions = _table(spec['conditions'], 'conditions');
    categories = _table(spec['categories'], 'categories');
    primary = List.unmodifiable(
      adapterList(
        spec['primary'] ?? [],
        'primary',
        6,
      ).map((v) => adapterString(v, 'primary', limit: 24)),
    );
    if (primary.toSet().length != primary.length) {
      throw const FormatException('primary 属性重复');
    }
    verbs = Set.unmodifiable(
      adapterList(
        spec['allowedVerbs'] ?? [],
        'allowedVerbs',
        64,
      ).map((v) => _verb(v, 'allowedVerbs')),
    );
    inspect = _verb(spec['inspect'], 'inspect');
    skillInfo = spec['skillInfo'] == null
        ? null
        : _verb(spec['skillInfo'], 'skillInfo');
    activate = spec['activate'] == null
        ? null
        : _verb(spec['activate'], 'activate');
    exitPrefix = adapterString(spec['exitPrefix'], 'exitPrefix', limit: 32);
    prompt = AnsiLineRules._optional(spec, 'promptPattern');
    rosterHeader = AnsiLineRules._optional(spec, 'rosterHeader');
    rosterEnd = AnsiLineRules._optional(spec, 'rosterEnd');
    rosterRow = AnsiLineRules._optional(spec, 'rosterRow', 5);
    loginErrors = List.unmodifiable(
      adapterList(
        spec['loginErrors'] ?? [],
        'loginErrors',
        32,
      ).map((v) => adapterString(v, 'loginErrors', limit: 96).toLowerCase()),
    );
    loadUnit = spec['loadUnit'] == null
        ? ''
        : adapterString(spec['loadUnit'], 'loadUnit', limit: 12);
    if (spec['currency'] != null) {
      final money = adapterObject(spec['currency'], {
        'field',
        'name',
        'majorUnit',
        'unit',
        'ratio',
      }, 'currency');
      _positive(money['ratio'], 'currency.ratio', 1000000000);
      currency = (
        field: _id(money['field'], 'currency.field'),
        name: adapterString(money['name'], 'currency.name', limit: 24),
        major: adapterString(
          money['majorUnit'],
          'currency.majorUnit',
          limit: 12,
        ),
        minor: adapterString(money['unit'], 'currency.unit', limit: 12),
        ratio: money['ratio'] as int,
      );
    }
  }

  factory EvenniaMapping.parse(dynamic value) => EvenniaMapping._(
    adapterObject(value, const {
      'id',
      'topics',
      'aliases',
      'resources',
      'attributes',
      'identity',
      'conditions',
      'primary',
      'categories',
      'allowedVerbs',
      'inspect',
      'skillInfo',
      'activate',
      'exitPrefix',
      'promptPattern',
      'rosterHeader',
      'rosterEnd',
      'rosterRow',
      'loginErrors',
      'currency',
      'loadUnit',
    }, 'projection'),
  );

  late final String id, inspect, exitPrefix, loadUnit;
  late final String? skillInfo, activate;
  late final Map<String, String> topics,
      resources,
      attributes,
      identity,
      conditions,
      categories;
  late final List<String> primary, loginErrors;
  late final Set<String> verbs;
  late final RegExp? prompt, rosterHeader, rosterEnd, rosterRow;
  ({String field, String name, String major, String minor, int ratio})?
  currency;
  final _aliases = <String, Map<String, String>>{};
  static String _verb(dynamic value, String field) {
    final verb = _id(value, field);
    if (!RegExp(r'^[A-Za-z]').hasMatch(verb) ||
        const {
          'connect',
          'create',
          'password',
          'passwd',
        }.contains(verb.toLowerCase())) {
      throw FormatException('无效交互动词：$verb');
    }
    return verb;
  }

  static Map<String, String> _table(
    dynamic value,
    String field, {
    bool alias = false,
  }) {
    if (value == null) return const {};
    if (value is! Map || value.length > 64) {
      throw FormatException('projection.$field 最多 64 个字段');
    }
    final result = <String, String>{};
    for (final entry in value.entries) {
      final source = adapterString(entry.key, field, limit: 96);
      final label = alias
          ? _id(entry.value, field)
          : adapterString(entry.value, field, limit: 24);
      if (GmcpMessage.privateField(source) ||
          alias && GmcpMessage.privateField(label)) {
        throw FormatException('projection.$field 不支持私密字段');
      }
      result[source] = label;
    }
    return Map.unmodifiable(result);
  }

  Map<String, dynamic> fields(String group, Map source) {
    final aliases = _aliases[group];
    if (aliases == null) return source.cast<String, dynamic>();
    return {
      ...source.cast<String, dynamic>(),
      for (final entry in aliases.entries)
        if (source.containsKey(entry.key) && !source.containsKey(entry.value))
          entry.value: source[entry.key],
    };
  }
}
