// [INPUT]: 适配包的 skillCommands 和 autoMoves。
// [OUTPUT]: 受限武学动词、巡检参数和自动招式命令。
// [POS]: ANSI 规则编译器，供技能面板和会话运行器共用。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'ansi_adapter_rules.dart';

class AnsiSkillCommands {
  AnsiSkillCommands._(
    this.list,
    this.current,
    this.choices,
    this.inspect,
    this.activate,
    this.abandon,
    this.practice,
  );
  final String list, current, choices, inspect, activate, abandon, practice;

  factory AnsiSkillCommands.parse(dynamic raw) {
    final values = adapterObject(raw, {
      'list',
      'current',
      'choices',
      'inspect',
      'activate',
      'abandon',
      'practice',
    }, 'skillCommands');
    String verb(String name) => _skillVerb(values[name], 'skillCommands.$name');
    final commands = AnsiSkillCommands._(
      verb('list'),
      _skillOrder(values['current'], 'skillCommands.current'),
      _skillOrder(values['choices'], 'skillCommands.choices'),
      verb('inspect'),
      verb('activate'),
      verb('abandon'),
      verb('practice'),
    );
    if ({commands.list, commands.current, commands.choices}.length != 3) {
      throw const FormatException('武学列表和两种激发查询必须互异');
    }
    return commands;
  }

  bool changesActivation(String order) =>
      order != current &&
      order != choices &&
      (order.startsWith('$activate ') || order.startsWith('$abandon '));
}

String _skillVerb(dynamic value, String at) {
  final verb = _id(value, at);
  if (!RegExp(r'^[a-zA-Z]').hasMatch(verb)) throw FormatException('$at 须以字母开头');
  return verb;
}

String _skillOrder(dynamic value, String at) {
  final order = adapterString(value, at).trim();
  if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9_ ?./-]*$').hasMatch(order)) {
    throw FormatException('$at 须为单条游戏命令');
  }
  return order;
}

class AnsiAutoMoves {
  AnsiAutoMoves._({
    required this.intervalMs,
    required this.maxMoves,
    required this.prepare,
    required this.action,
    required this.extraTypes,
    required this.query,
    required this.field,
    required this.thresholdPercent,
    required this.maxRounds,
    required this.recovery,
    required this.pollMs,
    required this.cooldownMs,
    required this.recheckMs,
  });
  final int intervalMs,
      maxMoves,
      thresholdPercent,
      maxRounds,
      pollMs,
      cooldownMs,
      recheckMs;
  final List<String> extraTypes, recovery;
  final String prepare, action, query, field;

  factory AnsiAutoMoves.parse(dynamic raw) {
    final values = adapterObject(raw, {
      'intervalMs',
      'maxMoves',
      'prepare',
      'action',
      'extraTypes',
      'query',
      'field',
      'thresholdPercent',
      'maxRounds',
      'recovery',
      'pollMs',
      'cooldownMs',
      'recheckMs',
    }, 'autoMoves');
    int count(String name, int max, {int min = 1}) {
      final value = values[name];
      _positive(value, 'autoMoves.$name', max);
      if (value < min) throw FormatException('autoMoves.$name 最小值为 $min');
      return value;
    }

    int delay(String name) => count(name, 60000, min: 1000);
    final recovery = adapterList(
      values['recovery'],
      'autoMoves.recovery',
      16,
    ).map((order) => _skillOrder(order, 'autoMoves.recovery')).toList();
    final query = _skillOrder(values['query'], 'autoMoves.query');
    if (recovery.isEmpty || recovery.contains(query)) {
      throw const FormatException('回气序列须有命令且不能包含巡检查询');
    }
    return AnsiAutoMoves._(
      intervalMs: delay('intervalMs'),
      maxMoves: count('maxMoves', 20),
      prepare: _skillVerb(values['prepare'], 'autoMoves.prepare'),
      action: _skillVerb(values['action'], 'autoMoves.action'),
      extraTypes: List.unmodifiable(
        adapterList(
          values['extraTypes'],
          'autoMoves.extraTypes',
          16,
        ).map((type) => _skillVerb(type, 'autoMoves.extraTypes')).toSet(),
      ),
      query: query,
      field: adapterString(values['field'], 'autoMoves.field', limit: 24),
      thresholdPercent: count('thresholdPercent', 100),
      maxRounds: count('maxRounds', 10),
      recovery: List.unmodifiable(recovery),
      pollMs: delay('pollMs'),
      cooldownMs: delay('cooldownMs'),
      recheckMs: delay('recheckMs'),
    );
  }
}
