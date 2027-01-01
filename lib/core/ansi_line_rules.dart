// [INPUT]: 适配包登录、房间、频道、实体与按钮的单行规则。
// [OUTPUT]: 已编译的匹配器、移动刷新策略和用户可点击的动作。
// [POS]: ANSI 实时行匹配；命令回包由独立解析器处理。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'ansi_adapter_rules.dart';

class AnsiLineRules {
  AnsiLineRules(Map<String, dynamic> package) {
    final login = adapterObject(package['login'] ?? {}, {
      'accountPrompt',
      'passwordPrompt',
      'enterPrompt',
      'encodingPrompt',
      'encodingCommand',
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
    encodingPrompt = login['encodingPrompt'] as String?;
    encodingCommand = login['encodingCommand'] as String?;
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
  late final String? encodingPrompt, encodingCommand;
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
    if (!pattern.startsWith('^') ||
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
  bool loginPromptInText(String text, bool askingId) =>
      text.split('\n').any((line) => loginPrompt(line.trim(), askingId));
  bool get hasAccountPrompt => _account != null;
  bool get hasPasswordPrompt => _password != null;
  bool entered(String text) =>
      _entered.any((pattern) => pattern.hasMatch(text));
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
