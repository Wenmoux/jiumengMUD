// [INPUT]: 登录、房间、频道、人物补查、实体与按钮的单行规则。
// [OUTPUT]: 登录状态转换、已编译的匹配器、移动刷新策略和用户动作。
// [POS]: ANSI 实时行匹配；命令回包由独立解析器处理。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'ansi_adapter_rules.dart';

class GmcpMapping {
  GmcpMapping._(
    this.topics,
    this.aliases,
    this.vitals,
    this.numbers,
    this.labels,
    this.stripLiteralAnsi,
  );

  final Map<String, String> topics;
  final Map<String, String> aliases;
  final List<(String, String, String, String)> vitals;
  final Set<String> numbers;
  final Map<String, String> labels;
  final bool stripLiteralAnsi;

  static GmcpMapping parse(dynamic raw) {
    final spec = adapterObject(raw, {
      'id',
      'topics',
      'aliases',
      'vitals',
      'numbers',
      'labels',
      'stripLiteralAnsi',
    }, 'gmcpProjection');
    _id(spec['id'], 'gmcpProjection.id');
    final sources = adapterObject(spec['topics'], {
      'status',
      'move',
      'combat',
      'buff',
      'message',
    }, 'gmcpProjection.topics');
    final topics = <String, String>{};
    for (final entry in sources.entries) {
      final topic = adapterString(entry.value, 'GMCP topic', limit: 96);
      if (!RegExp(r'^[A-Za-z][A-Za-z0-9_.-]*$').hasMatch(topic) ||
          topics.containsValue(topic)) {
        throw FormatException('GMCP 主题名重复或无效 $topic');
      }
      topics[entry.key] = topic;
    }
    if (topics.isEmpty) throw const FormatException('GMCP 至少需要一个主题');
    String key(dynamic input) {
      final name = adapterString(input, 'GMCP 字段', limit: 32);
      if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name) ||
          name == 'is_self' ||
          GmcpMessage.privateField(name)) {
        throw FormatException('GMCP 字段无效 $name');
      }
      return name;
    }

    Map<String, String> mapping(String field) {
      final table = spec[field] ?? const {};
      if (table is! Map || table.length > 64)
        throw FormatException('$field 最多 64 项');
      final result = <String, String>{};
      for (final entry in table.entries) {
        final source = adapterString(entry.key, field, limit: 96);
        if (GmcpMessage.privateField(source))
          throw FormatException('$field 字段无效');
        if (field == 'aliases') {
          result[source] = key(entry.value);
        } else {
          result[key(source)] = adapterString(entry.value, field, limit: 24);
        }
      }
      return Map.unmodifiable(result);
    }

    final numbers = adapterList(
      spec['numbers'] ?? [],
      'gmcpProjection.numbers',
      64,
    ).map(key).toSet();
    final vitals = <(String, String, String, String)>[];
    for (final value in adapterList(
      spec['vitals'] ?? [],
      'gmcpProjection.vitals',
      16,
    )) {
      final vital = adapterObject(value, {
        'name',
        'current',
        'maximum',
        'limit',
      }, 'GMCP 数值');
      final name = adapterString(vital['name'], 'GMCP 数值名称', limit: 24);
      final current = key(vital['current']);
      final maximum = key(vital['maximum']);
      final limit = vital['limit'] == null ? '' : key(vital['limit']);
      numbers.addAll([current, maximum, if (limit.isNotEmpty) limit]);
      vitals.add((name, current, maximum, limit));
    }
    if (numbers.contains('is_busy') || numbers.contains('is_fighting')) {
      throw const FormatException('GMCP 布尔状态不能作为数值');
    }
    return GmcpMapping._(
      Map.unmodifiable(topics),
      mapping('aliases'),
      List.unmodifiable(vitals),
      Set.unmodifiable(numbers),
      mapping('labels'),
      spec['stripLiteralAnsi'] as bool? ?? false,
    );
  }
}

enum AnsiLoginStep {
  start,
  encoding,
  account,
  password,
  enter,
  takeover,
  entered,
}

Map<AnsiLoginStep, Set<AnsiLoginStep>>? _loginTransitions(dynamic raw) {
  if (raw == null) return null;
  final states = AnsiLoginStep.values.asNameMap();
  final graph = adapterObject(
    raw,
    {...states.keys}..remove('entered'),
    'login.transitions',
  );
  final result = <AnsiLoginStep, Set<AnsiLoginStep>>{};
  for (final entry in graph.entries) {
    final from = states[entry.key]!;
    final targets = <AnsiLoginStep>{};
    for (final name in adapterList(
      entry.value,
      'login.transitions.${entry.key}',
      states.length,
    )) {
      final to = states[name];
      if (to == null ||
          to == AnsiLoginStep.start ||
          from == to ||
          !targets.add(to)) {
        throw FormatException('登录状态转换无效 ${entry.key} → $name');
      }
    }
    result[from] = Set.unmodifiable(targets);
  }
  final reachable = <AnsiLoginStep>{AnsiLoginStep.start};
  final pending = [AnsiLoginStep.start];
  while (pending.isNotEmpty) {
    for (final next
        in result[pending.removeLast()] ?? const <AnsiLoginStep>{}) {
      if (reachable.add(next)) pending.add(next);
    }
  }
  if (!reachable.contains(AnsiLoginStep.entered) ||
      !reachable.containsAll(result.keys)) {
    throw const FormatException('登录状态须从 start 可达，并包含入境路径');
  }
  return Map.unmodifiable(result);
}

class AnsiActorQueries {
  AnsiActorQueries._(
    this.inquiry,
    this.all,
    this.merchant,
    this.probeTopics,
    this.probeVendor,
  );
  final String inquiry, all, merchant;
  final bool probeTopics, probeVendor;

  factory AnsiActorQueries.parse(dynamic value) {
    final row = adapterObject(value, {
      'inquiry',
      'all',
      'merchant',
      'probeTopics',
      'probeVendor',
    }, 'actorQueries');
    final inquiry = adapterString(row['inquiry'], 'actorQueries.inquiry');
    if (!RegExp(
      r'^[A-Za-z][A-Za-z0-9_ -]* \{target\} [A-Za-z0-9_ -]*\{topic\}$',
    ).hasMatch(inquiry)) {
      throw const FormatException(
        'actorQueries.inquiry 须依次包含 {target} 和 {topic}',
      );
    }
    final merchant = AnsiLineRules._template({
      'commandTemplate': row['merchant'],
    });
    final all = _id(row['all'], 'actorQueries.all');
    return AnsiActorQueries._(
      inquiry,
      all,
      merchant,
      row['probeTopics'] as bool? ?? true,
      row['probeVendor'] as bool? ?? true,
    );
  }

  String ask(String target, String topic) =>
      inquiry.replaceFirst('{target}', target).replaceFirst('{topic}', topic);
  String goods(String target) => merchant.replaceFirst('{target}', target);
  static RegExp _patternFor(String template) {
    final pattern = RegExp.escape(template)
        .replaceFirst(RegExp.escape('{target}'), r'(.+?)')
        .replaceFirst(RegExp.escape('{topic}'), r'(.+)');
    return RegExp('^$pattern\$');
  }

  late final _question = _patternFor(inquiry);
  late final _vendor = _patternFor(merchant);
  RegExpMatch? question(String order) => _question.firstMatch(order);
  String? seller(String order) => _vendor.firstMatch(order)?[1];
}

class AnsiLineRules {
  final AnsiActorQueries? actorQueries;
  AnsiLineRules(Map<String, dynamic> package)
    : actorQueries = package.containsKey('actorQueries')
          ? AnsiActorQueries.parse(package['actorQueries'])
          : null {
    final login = adapterObject(package['login'] ?? {}, {
      'accountPrompt',
      'passwordPrompt',
      'enterPrompt',
      'encodingPrompt',
      'encodingCommand',
      'encoding',
      'transitions',
      'waitForEntry',
      'takeoverPrompt',
      'takeoverCommand',
      'enteredPatterns',
    }, 'login');
    final room = adapterObject(package['room'] ?? {}, {
      'headingPattern',
      'exitPattern',
      'refreshAfterMove',
    }, 'room');
    _account = _optional(login, 'accountPrompt');
    _password = _optional(login, 'passwordPrompt');
    _enter = _optional(login, 'enterPrompt');
    _takeover = _optional(login, 'takeoverPrompt');
    encodingPrompt = login['encodingPrompt'] == null
        ? null
        : adapterString(login['encodingPrompt'], 'login.encodingPrompt');
    encodingCommand = _loginCommand(
      login,
      'encodingCommand',
      encodingPrompt != null,
    );
    takeoverCommand = _loginCommand(
      login,
      'takeoverCommand',
      _takeover != null,
    );
    encoding = login['encoding'] as String? ?? 'gbk';
    _choice(encoding, {'utf8', 'gbk', 'latin1'}, 'login.encoding');
    waitForEntry = login['waitForEntry'] as bool?;
    transitions = _loginTransitions(login['transitions']);
    _entered = [
      for (final raw in adapterList(
        login['enteredPatterns'] ?? [],
        'login.enteredPatterns',
        16,
      ))
        _compile(raw, 0),
    ];
    _heading = _optional(room, 'headingPattern', 1);
    _exit = _optional(room, 'exitPattern', 1);
    refreshAfterMove = room['refreshAfterMove'] as bool?;
    for (final raw in adapterList(
      package['roomEntities'] ?? [],
      'roomEntities',
      16,
    )) {
      final row = adapterObject(raw, {'pattern', 'kind'}, 'roomEntities');
      _choice(row['kind'], {'person', 'object'}, 'kind');
      _entities.add((_compile(row['pattern'], 2), row['kind'] == 'person'));
    }
    for (final kind in ['person', 'object']) {
      for (final raw in adapterList(package[kind] ?? [], kind, 24)) {
        final action = adapterObject(raw, {
          'name',
          'commandTemplate',
          'confirm',
          'confirmationPrompt',
          'vendorOnly',
        }, kind);
        if (action['confirm'] != null && action['confirm'] is! bool) {
          throw FormatException('$kind confirm 须为布尔值');
        }
        if (action['vendorOnly'] != null && action['vendorOnly'] is! bool) {
          throw FormatException('$kind vendorOnly 须为布尔值');
        }
        if (action['confirmationPrompt'] != null) {
          if (action['confirm'] != true) {
            throw FormatException('$kind confirmationPrompt 只能用于确认动作');
          }
          final prompt = adapterString(
            action['confirmationPrompt'],
            '$kind confirmationPrompt',
            limit: 256,
          );
          if (RegExp(r'\{(?!target\})[^}]+\}').hasMatch(prompt)) {
            throw FormatException('$kind confirmationPrompt 只支持 {target}');
          }
        }
        _actions[kind == 'person']!.add((
          adapterString(action['name'], kind, limit: 40),
          _template(action),
          action['confirm'] == true,
          action['confirmationPrompt'] as String?,
          action['vendorOnly'] == true,
        ));
      }
    }
    for (final raw in adapterList(
      package['chatChannels'] ?? [],
      'chatChannels',
      32,
    )) {
      final row = adapterObject(raw, {'pattern', 'category'}, 'chatChannels');
      final category = parseAnsiChannels({
        'channel': row['category'],
      })['channel'];
      if (category == null) throw const FormatException('chatChannels 须指定聊天分类');
      _channels.add((_compile(row['pattern'], 0), category));
    }
    for (final raw in adapterList(
      package['serverCommands'] ?? [],
      'serverCommands',
      32,
    )) {
      final row = adapterObject(raw, {
        'pattern',
        'commandTemplate',
      }, 'serverCommands');
      _buttons.add((_compile(row['pattern'], 2), _template(row)));
    }
  }

  late final bool? refreshAfterMove;
  late final String? encodingPrompt, encodingCommand, takeoverCommand;
  late final String encoding;
  late final bool? waitForEntry;
  late final RegExp? _takeover;
  late final Map<AnsiLoginStep, Set<AnsiLoginStep>>? transitions;

  static String? _loginCommand(Map login, String key, bool hasPrompt) {
    if (!hasPrompt && login[key] == null) return null;
    final value = adapterString(login[key], 'login.$key');
    if (!hasPrompt ||
        value.trim() != value ||
        value.contains(';') ||
        value.startsWith('_') ||
        hasAnsiCommandMacro(value)) {
      throw FormatException('login.$key 需要对应提示和单行指令');
    }
    return value;
  }

  late final RegExp? _account, _password, _enter, _heading, _exit;
  late final List<RegExp> _entered;
  final _entities = <(RegExp, bool)>[];
  final _channels = <(RegExp, ChatCategory)>[];
  final _buttons = <(RegExp, String)>[];
  final _actions = {
    true: <(String, String, bool, String?, bool)>[],
    false: <(String, String, bool, String?, bool)>[],
  };
  static final _target = RegExp(
    r'^[a-zA-Z0-9_\u3400-\u9fff][a-zA-Z0-9_ .\u3400-\u9fff-]{0,100}$',
  );

  static String _template(Map row) {
    final template = adapterString(row['commandTemplate'], 'commandTemplate');
    if (!RegExp(
      r'^[a-zA-Z][a-zA-Z0-9_ .\u3400-\u9fff-]* \{target\}[a-zA-Z0-9_ .\u3400-\u9fff-]*$',
    ).hasMatch(template)) {
      throw const FormatException('动作须为单条指令，如 look {target}');
    }
    return template;
  }

  static RegExp? _optional(Map row, String key, [int groups = 0]) =>
      row.containsKey(key) ? _compile(row[key], groups) : null;

  static RegExp _compile(dynamic source, int groups) {
    final pattern = adapterString(source, 'pattern', limit: 256);
    // 收包路径只接受单行全匹配。复杂、多行表达式使用有时限的解析 worker。
    if (!(pattern.startsWith('^') || pattern.startsWith('(?i)^')) ||
        !pattern.endsWith(r'$') ||
        RegExp(r'\)(?:[+*?]|\{)|\.\*.*\.\*|\.\+.*\.\+').hasMatch(pattern)) {
      throw const FormatException('实时规则须以 ^ 开始、以美元符结束，不能重复分组或通配段');
    }
    final compiled = compileMessageRegex(pattern);
    final count = RegExp('(?:' + compiled.pattern + ')|')
        .firstMatch('')!
        .groupCount;
    if (count < groups || compiled.hasMatch(''))
      throw FormatException('实时规则需要 $groups 个捕获组且不能匹配空行');
    return compiled;
  }

  static Match? _match(RegExp? pattern, String text) {
    if (pattern == null || text.isEmpty || text.length > 1024) return null;
    final result = pattern.matchAsPrefix(text);
    return result?.end == text.length ? result : null;
  }

  bool loginPrompt(String line, bool askingId) =>
      _match(askingId ? _account : _password, line) != null;
  bool enterPrompt(String line) => _match(_enter, line) != null;
  bool takeoverPrompt(String line) => _match(_takeover, line) != null;
  bool get hasAccountPrompt => _account != null;
  bool get hasPasswordPrompt => _password != null;
  bool get hasEnterPrompt => _enter != null;
  bool get hasEntryPatterns => _entered.isNotEmpty;
  bool entered(String text) =>
      _entered.any((pattern) => _match(pattern, text) != null);
  String? heading(String line) => _match(_heading, line)?[1]?.trim();
  String? exits(String line) => _match(_exit, line)?[1]?.trim();
  ChatCategory? chat(String line) {
    for (final (pattern, category) in _channels) {
      if (_match(pattern, line) != null) return category;
    }
    return null;
  }

  static (String, String)? _pair(RegExp pattern, String line) {
    final match = _match(pattern, line);
    final label = match?[1]?.trim() ?? '';
    final target = match?[2]?.trim() ?? '';
    if (label.isEmpty || label.length > 100 || !_target.hasMatch(target))
      return null;
    return (label, target);
  }

  ({String id, String label, bool person})? entity(String line) {
    for (final (pattern, person) in _entities) {
      if (_pair(pattern, line) case (final label, final id))
        return (id: id, label: label, person: person);
    }
    return null;
  }

  List<GameAction> actions(
    String target,
    bool person, {
    bool vendor = false,
  }) => [
    for (final (label, template, confirm, prompt, vendorOnly)
        in _actions[person]!)
      if (!vendorOnly || vendor)
        GameAction(
          key: template,
          label: label,
          command: confirm ? '' : template.replaceFirst('{target}', target),
          operation: confirm
              ? CatalogOperation(
                  label: label,
                  commandTemplate: template.replaceFirst('{target}', target),
                  confirm: true,
                  confirmationPrompt: prompt?.replaceAll('{target}', target),
                )
              : null,
        ),
  ];

  String? targetOf(String order, bool person) {
    final normalized = order.trim();
    for (final (_, template, _, _, _) in _actions[person]!) {
      final slot = template.indexOf('{target}');
      if (slot < 0) continue;
      final prefix = template.substring(0, slot);
      final suffix = template.substring(slot + '{target}'.length);
      if (!normalized.startsWith(prefix) || !normalized.endsWith(suffix)) {
        continue;
      }
      final end = normalized.length - suffix.length;
      if (end <= prefix.length) continue;
      final target = normalized.substring(prefix.length, end).trim();
      if (_target.hasMatch(target)) return target;
    }
    return null;
  }

  GameAction? button(String line) {
    for (final (pattern, template) in _buttons) {
      if (_pair(pattern, line) case (final label, final id)) {
        return GameAction(
          key: label,
          label: label,
          command: template.replaceFirst('{target}', id),
        );
      }
    }
    return null;
  }
}
