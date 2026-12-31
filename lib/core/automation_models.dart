// [INPUT]: 本机与分享 JSON、脚本路线、触发匹配、文字和结构化回执及目录。
// [OUTPUT]: 脚本指令、可编辑机器人阶段图、被动触发器、启程路线、有序选择与启动参数。
// [POS]: 自动化模型入口。触发分享与捕获细节由分部文件收口。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:math';

import 'catalog.dart';
import 'message_regex.dart';
import 'script_program.dart';
import 'script_expression.dart';
import 'script_pick.dart';
import 'script_directions.dart';
import 'javascript_program.dart';
import 'protocol/ansi_room.dart' show ansiDirectionLabels;
export 'message_regex.dart';
export 'script_pick.dart';
export 'javascript_program.dart';
export 'script_program.dart' show approachWaitMs;

part 'automation_capture.dart';
part 'automation_trigger_models.dart';
part 'automation_route_model.dart';
part 'automation_approach.dart';
part 'automation_flow.dart';

const automationTriggerLimit = 800000;
const maxAutomationTriggers = 500;
const automationRobotLimit = 500000;
final _control = RegExp(r'[\x00-\x1f\x7f]');
final _id = RegExp(r'^[A-Za-z0-9_-]{1,60}$');
final _rng = Random.secure();
String newAutomationId() =>
    'ng-${DateTime.now().microsecondsSinceEpoch}-${_rng.nextInt(1 << 30)}';

void _check(bool ok, String error) {
  if (!ok) throw FormatException(error);
}

String _str(Object? value, int max, String label, {bool required = false}) {
  if (value is String &&
      value.length <= max &&
      (!required || value.trim().isNotEmpty)) {
    return value;
  }
  throw FormatException('$label格式或长度有误');
}

int _int(Object? value, int min, int max, String label) {
  if (value is num && value >= min && value <= max && value == value.round()) {
    return value.toInt();
  }
  throw FormatException('$label须为 $min 至 $max');
}

Map<String, dynamic> _obj(Object? value) {
  if (value is Map<String, dynamic>) return value;
  throw const FormatException('方案字段格式不正确');
}

String _numberId(Object? value) {
  final id = _str(value, 60, '编号', required: true);
  _check(_id.hasMatch(id), '方案或阶段编号无效');
  return id;
}

Object? _decode(String raw, int max) {
  _check(raw.length <= max, '文件过大，请拆分方案');
  try {
    return jsonDecode(raw.replaceFirst('\ufeff', '').trim());
  } on FormatException {
    throw const FormatException('无法读取 JSON，请检查分享内容');
  }
}

bool validAutomationCommand(String command) =>
    command.trim().isNotEmpty &&
    command.length <= 2048 &&
    !_control.hasMatch(command);

String _pattern(Object? value) {
  final pattern = _str(value ?? '', 512, '正则');
  compileMessageRegex(pattern);
  return pattern;
}

enum ScriptAction { send, wait, set, stop }

typedef AutomationInstruction = ({
  ScriptAction action,
  String value,
  String name,
  int ms,
});

List<AutomationInstruction> _compileScript(String script) {
  final lines = script.split('\n').expand((raw) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('//')) return const <String>[];
    return line.startsWith('#')
        ? [line]
        : line.split(';').map((s) => s.trim()).where((s) => s.isNotEmpty);
  }).toList();
  _check(lines.isNotEmpty && lines.length <= 80, '请填写 1 至 80 行指令');
  var total = 0;
  final output = <AutomationInstruction>[];
  for (final line in lines) {
    _check(!_control.hasMatch(line), '指令不能含控制字符');
    var action = ScriptAction.send;
    var value = line;
    var name = '';
    var ms = 0;
    if (line.startsWith('#wait ')) {
      action = ScriptAction.wait;
      ms = _int(int.tryParse(line.substring(6).trim()), 0, 60000, '等待毫秒');
      total += ms;
      _check(total <= 120000, '单次等待总计最多 120 秒');
    } else if (line.startsWith('#set ')) {
      action = ScriptAction.set;
      final match = RegExp(r'^#set ([A-Za-z_][A-Za-z0-9_]{0,31}) (.+)$')
          .firstMatch(line);
      _check(
        match != null && !const {'line', 'room', 'player'}.contains(match[1]),
        '请使用 #set target 值；line、room、player 只读',
      );
      name = match![1]!;
      value = match[2]!;
    } else if (line == '#stop') {
      action = ScriptAction.stop;
    } else if (line.startsWith('#send ')) {
      value = line.substring(6).trim();
    } else {
      _check(!line.startsWith('#'), '未知脚本指令：${line.split(' ').first}');
    }
    if (action == ScriptAction.send) {
      _check(validAutomationCommand(value), '指令须为 1 至 2048 字的单行文字');
    }
    output.add((action: action, value: value, name: name, ms: ms));
  }
  return List.unmodifiable(output);
}

final _template = RegExp(
  r'\$\{([A-Za-z_][A-Za-z0-9_]*)\}|\$(\d{1,2})|%(\d{1,2})',
);
String expandAutomation(
  String text,
  List<String?> groups,
  Map<String, String> variables,
) => text.replaceAllMapped(_template, (m) {
  final name = m[1];
  if (name != null) {
    return variables[name] ?? (throw FormatException('变量未设置：$name'));
  }
  final index = int.parse(m[2] ?? m[3]!);
  _check(index < groups.length, '捕获组不存在：$index');
  return groups[index] ?? '';
});

class AutomationStage {
  factory AutomationStage.fromJson(Map<String, dynamic> value) =>
      AutomationStage._(value);
  AutomationStage._(Map<String, dynamic> v)
    : id = _numberId(v['id']),
      label = _str(v['label'], 80, '阶段名称', required: true),
      command = _str(v['command'], 2048, '指令', required: true),
      room = _pattern(v['room']),
      description = _pattern(v['description']),
      expect = _pattern(v['expect']),
      event = v['event'] == null
          ? null
          : AutomationEventFilter._(_obj(v['event'])),
      pending = _pattern(v['pending']),
      retry = _pattern(v['retry']),
      timeoutMs = _int(v['timeoutMs'] ?? 8000, 500, 120000, '超时'),
      delayMs = _int(v['delayMs'] ?? 500, 250, 60000, '间隔'),
      retries = _int(v['retries'] ?? 0, 0, 10, '重试'),
      next = _str(v['next'] ?? '', 60, '下一阶段'),
      branches = _readBranches(v['branches']),
      captures = AutomationCapture.read(v['captures']),
      clear = _readClear(v['clear']),
      settleMs = _int(v['settleMs'] ?? 0, 0, 3000, '收集静默'),
      query = v['query'] == true,
      empty = _pattern(v['empty']),
      confirm = _pattern(v['confirm']),
      duringCombat = v['duringCombat'] == true,
      move = v['move'] == true,
      prompt = v['prompt'] == true,
      combatEnd = v['combatEnd'] == true,
      repeat = _str((v['repeat'] ?? 1).toString(), 128, '阶段重复'),
      forEach = v['forEach'] == null ? null : _readEach(v['forEach']) {
    _check(validAutomationCommand(command), '每阶段须为一条普通游戏指令');
    _check(v['query'] == null || v['query'] is bool, 'query须为布尔值');
    _check(
      v['duringCombat'] == null || v['duringCombat'] is bool,
      'duringCombat须为布尔值',
    );
    _check(v['move'] == null || v['move'] is bool, 'move须为布尔值');
    _check(v['prompt'] == null || v['prompt'] is bool, 'prompt须为布尔值');
    _check(v['combatEnd'] == null || v['combatEnd'] is bool, 'combatEnd须为布尔值');
    _check(!query || settleMs == 0, '完整查询query不能同时设置settleMs');
    _check(!query || room.isEmpty && description.isEmpty, '完整目录查询不能兼作移动阶段');
    _check(
      !move || !query && room.isEmpty && description.isEmpty,
      'move阶段不能查询目录或设置房间条件',
    );
    _check(!move || duringCombat, 'move阶段必须声明duringCombat:true');
    _check(!duringCombat || !query, 'duringCombat不能用于目录查询');
    _check(
      !combatEnd || duringCombat && prompt,
      'combatEnd须同时声明duringCombat和prompt',
    );
    _check(!prompt || !query && !move, 'prompt不能用于目录查询或移动阶段');
    _check(!prompt || settleMs == 0, 'prompt阶段须等结束提示符，不能同时设置settleMs');
    _check(
      pending.isEmpty || prompt && expect.isNotEmpty,
      'pending须与prompt和expect一起使用',
    );
    _check(
      !prompt || combatEnd || expect.isNotEmpty || branches.isNotEmpty,
      'prompt阶段须声明expect、branches或combatEnd作为回执',
    );
    _check(
      query || empty.isEmpty && confirm.isEmpty,
      'empty和confirm仅用于query:true阶段',
    );
    _check(
      query || captures.every((capture) => !capture.catalog),
      '目录抓取须设置query:true',
    );
    _check(
      event != null || captures.every((capture) => !capture.structured),
      '结构化抓取须设置event回执',
    );
    _check(
      event == null || !query && !move && !prompt && expect.isEmpty,
      'event回执不能与query、move、prompt或expect合用',
    );
    _check(
      room.isNotEmpty ||
          expect.isNotEmpty ||
          event != null ||
          branches.isNotEmpty ||
          prompt ||
          move,
      '每阶段须配置房间或文字回执',
    );
    _check(retries == 0 || retry.isNotEmpty, '重试须有明确忙碌回执');
    _check(
      settleMs == 0 || settleMs >= 100 && settleMs < timeoutMs,
      '收集静默须为 100 至 3000 毫秒且小于超时',
    );
    final count = int.tryParse(repeat);
    _check(
      repeat.contains(r'${') || count != null && count >= 1 && count <= 100,
      '阶段重复须为 1 至 100 或变量模板',
    );
  }
  final String id,
      label,
      command,
      room,
      description,
      expect,
      pending,
      retry,
      next;
  final int timeoutMs, delayMs, retries;
  final AutomationEventFilter? event;
  final List<({String pattern, String next})> branches;
  final List<AutomationCapture> captures;
  final List<String> clear;
  final int settleMs;
  final bool query;
  final bool duringCombat, move;
  final bool prompt, combatEnd;
  final String empty, confirm;
  final String repeat;
  final ({String table, String keys, bool allowEmpty, String through})? forEach;

  static List<String> _readClear(Object? raw) {
    final list = raw ?? const [];
    _check(list is List && list.length <= 8, '每阶段最多清空 8 张表');
    return List.unmodifiable(
      (list as List).map((name) {
        final value = _str(name, 32, '数据表');
        _check(_variableName.hasMatch(value), '清空数据表名无效');
        return value;
      }),
    );
  }

  static ({String table, String keys, bool allowEmpty, String through})
  _readEach(Object? raw) {
    final map = _obj(raw);
    final name = _str(map['table'], 32, '遍历数据表', required: true);
    _check(_variableName.hasMatch(name), '遍历数据表名无效');
    _check(
      map['allowEmpty'] == null || map['allowEmpty'] is bool,
      'forEach.allowEmpty须为布尔值',
    );
    return (
      table: name,
      keys: _str(map['keys'] ?? '', 1024, '遍历表键'),
      allowEmpty: map['allowEmpty'] == true,
      through: map['through'] == null ? '' : _numberId(map['through']),
    );
  }

  static List<({String pattern, String next})> _readBranches(Object? value) {
    final list = value ?? const [];
    _check(list is List && list.length <= 8, '每阶段最多 8 个分支');
    return List.unmodifiable(
      (list as List).map((entry) {
        final branch = _obj(entry);
        final pattern = _pattern(branch['pattern']);
        _check(pattern.isNotEmpty, '分支回执不可为空');
        return (pattern: pattern, next: _numberId(branch['next']));
      }),
    );
  }
}

class AutomationRobot {
  factory AutomationRobot.fromJson(Map<String, dynamic> value) =>
      AutomationRobot._(value);
  Map<String, dynamic> toJson() =>
      jsonDecode(jsonEncode(_raw)) as Map<String, dynamic>;
  AutomationRobot withApproaches(List<List<String>> paths) =>
      AutomationRobot._({..._raw, 'approaches': paths});
  AutomationRobot._(Map<String, dynamic> v)
    : id = _numberId(v['id']),
      name = _str(v['name'], 60, '机器人名称', required: true),
      description = _str(v['description'] ?? '', 3000, '说明'),
      start = _numberId(v['start']),
      stopOnCombat = v['stopOnCombat'] == true,
      loop = _str(v['loop'] ?? '', 60, '循环阶段'),
      stop = _pattern(v['stop']),
      startRoom = _pattern(v['startRoom']),
      startDescription = _pattern(v['startDescription']),
      approaches = _readApproaches(v['approaches']),
      variables = _variableMap(v['variables']),
      inputLabels = _variableMap(v['inputLabels']),
      inputMaximums = Map.unmodifiable(
        _obj(
          v['inputMaximums'] ?? <String, dynamic>{},
        ).map((key, value) => MapEntry(key, _int(value, 1, 999999999, '次数上限'))),
      ),
      route = v['route'] == null ? null : AutomationRoute._(_obj(v['route'])),
      triggers = _robotTriggers(v['triggers']),
      stages = _stages(v['steps']),
      _raw = v {
    _check(inputMaximums.keys.every(inputLabels.containsKey), '次数上限须对应启程参数');
    for (final entry in inputLabels.entries) {
      _check(variables.containsKey(entry.key), '启程参数未声明变量：${entry.key}');
      _check(
        entry.value.trim().isNotEmpty &&
            entry.value.length <= 40 &&
            !_control.hasMatch(entry.value),
        '启程参数名称无效',
      );
    }
    _check(
      stages.containsKey(start) && (loop.isEmpty || stages.containsKey(loop)),
      '起点或循环阶段不存在',
    );
    _check(
      triggers.every(
        (trigger) => trigger.next.isEmpty || stages.containsKey(trigger.next),
      ),
      '机器人触发器的目标阶段不存在',
    );
    if (route != null) {
      final entry = stages[start]!;
      _check(
        RegExp(
          r'^ask [a-z][a-z0-9_-]*(?: [a-z][a-z0-9_-]*){0,3} about [a-zA-Z0-9_\u3400-\u9fff-]{1,32}$',
        ).hasMatch(entry.command),
        '路线接单指令格式无效',
      );
      _check(
        stages.length == 1 &&
            loop.isEmpty &&
            stopOnCombat &&
            entry.prompt &&
            entry.expect.isNotEmpty &&
            entry.branches.isEmpty &&
            entry.next.isEmpty &&
            entry.repeat == '1' &&
            entry.forEach == null &&
            entry.retries == 0,
        '路线方案须有唯一的单次接单阶段及遇战停止条件',
      );
    }
    _check(
      v['stopOnCombat'] == null || v['stopOnCombat'] is bool,
      'stopOnCombat须为布尔值',
    );
    final predecessors = <String, String>{};
    for (final stage in stages.values) {
      _check(
        (stage.next.isEmpty || stages.containsKey(stage.next)) &&
            stage.branches.every((branch) => stages.containsKey(branch.next)),
        '阶段跳转不存在',
      );
      final through = stage.forEach?.through ?? '';
      if (through.isEmpty) continue;
      final sequence = [stage];
      final visited = {stage.id};
      while (sequence.last.id != through) {
        final prior = sequence.last;
        final member = stages[prior.next];
        if (member == null ||
            !visited.add(member.id) ||
            member.forEach != null ||
            member.id == start ||
            member.id == loop ||
            predecessors.containsKey(member.id)) {
          throw FormatException('阶段 ${stage.id} 的forEach.through须指向同一直线阶段组的末项');
        }
        predecessors[member.id] = prior.id;
        sequence.add(member);
      }
      _check(sequence.every((s) => s.branches.isEmpty), '逐项阶段组不能在组内分支');
      _sequences[stage.id] = List.unmodifiable(sequence);
    }
    for (final stage in stages.values) {
      _check(
        !predecessors.containsKey(stage.next) ||
            predecessors[stage.next] == stage.id,
        '阶段 ${stage.id} 的next跳入遍历中段',
      );
      _check(
        stage.branches.every((b) => !predecessors.containsKey(b.next)),
        '阶段 ${stage.id} 的分支跳入遍历中段',
      );
    }
  }

  final String id,
      name,
      description,
      start,
      loop,
      stop,
      startRoom,
      startDescription;
  final bool stopOnCombat;
  final List<List<String>> approaches;
  final AutomationRoute? route;
  final List<AutomationRobotTrigger> triggers;
  final Map<String, AutomationStage> stages;
  final _sequences = <String, List<AutomationStage>>{};
  List<AutomationStage> sequence(AutomationStage first) =>
      _sequences[first.id] ?? [first];
  final Map<String, String> variables;
  final Map<String, String> inputLabels;
  final Map<String, int> inputMaximums;
  final Map<String, dynamic> _raw;

  AutomationRobot withInputs(Map<String, String> values) {
    _check(values.keys.every(inputLabels.containsKey), '存在未声明的启程参数');
    if (inputLabels.isEmpty) return this;
    final parameters = {...variables, ...values};
    for (final entry in inputLabels.entries) {
      final value = parameters[entry.key]!.trim();
      _check(value.isNotEmpty, '请填写${entry.value}');
      if (inputMaximums[entry.key] case final maximum?) {
        final count = int.tryParse(value);
        _check(
          count != null &&
              count >= 1 &&
              count <= maximum &&
              RegExp(r'^[0-9]{1,9}$').hasMatch(value),
          '${entry.value}须为 1 至 $maximum 的整数',
        );
        parameters[entry.key] = count.toString();
        continue;
      }
      _check(
        value.length <= 80 &&
            RegExp(r'^[A-Za-z0-9\u3400-\u9fff][A-Za-z0-9 _\u3400-\u9fff-]*$')
                .hasMatch(value),
        '${entry.value}只接受文字、数字、空格、下划线和短横线',
      );
      parameters[entry.key] = value;
    }
    return AutomationRobot._({..._raw, 'variables': parameters});
  }

  static Map<String, AutomationStage> _stages(Object? value) {
    _check(
      value is List && value.isNotEmpty && value.length <= 300,
      '每个机器人须有 1 至 300 个阶段',
    );
    final stages = <String, AutomationStage>{};
    for (final entry in value as List) {
      final stage = AutomationStage._(_obj(entry));
      _check(!stages.containsKey(stage.id), '阶段编号重复');
      stages[stage.id] = stage;
    }
    return Map.unmodifiable(stages);
  }
}

class AutomationRobotTrigger {
  AutomationRobotTrigger._(Map<String, dynamic> raw)
    : id = _numberId(raw['id']),
      source = AutomationSource.values.firstWhere(
        (item) => item.wire == _str(raw['source'] ?? 'Text', 16, '触发来源'),
        orElse: () => throw const FormatException('机器人触发来源无效'),
      ),
      pattern = _pattern(raw['pattern'] ?? ''),
      match = AutomationMatch.values.firstWhere(
        (item) => item.wire == _str(raw['match'] ?? 'Contains', 16, '触发匹配'),
        orElse: () => throw const FormatException('机器人触发匹配无效'),
      ),
      next = _str(raw['next'] ?? '', 60, '触发目标阶段'),
      stop = raw['stop'] == true,
      message = _str(raw['message'] ?? '', 160, '触发提示'),
      when = _robotTriggerFields(raw['when']),
      cooldownMs = _int(raw['cooldownMs'] ?? 1000, 0, 3600000, '触发冷却'),
      maxTimes = _int(raw['maxTimes'] ?? 0, 0, 100000, '触发次数'),
      enabled = raw['enabled'] ?? true {
    _check(raw['enabled'] == null || raw['enabled'] is bool, '触发启用状态须为布尔值');
    _check(stop || next.isNotEmpty, '机器人触发器须配置next或stop:true');
    _check(pattern.isNotEmpty, '机器人触发器须配置pattern');
    _check(
      source != AutomationSource.structured || pattern.isNotEmpty,
      '结构化触发器须配置事件主题',
    );
    _check(
      source != AutomationSource.structured || match == AutomationMatch.exact,
      '结构化触发器的match须为Exact',
    );
  }

  final String id, pattern, next, message;
  final AutomationSource source;
  final AutomationMatch match;
  final bool stop, enabled;
  final Map<String, String> when;
  final int cooldownMs, maxTimes;

  bool accepts(AutomationSource incoming) =>
      source == incoming ||
      source == AutomationSource.all && incoming != AutomationSource.structured;

  bool matchesFields(Map<String, String> fields) => when.entries.every((entry) {
    final actual = fields[entry.key] ?? fields['event_${entry.key}'];
    return actual == entry.value;
  });

  static Map<String, String> _robotTriggerFields(Object? raw) {
    final value = _obj(raw ?? <String, dynamic>{});
    _check(value.length <= 16, '机器人触发字段最多 16 项');
    return Map.unmodifiable(
      value.map((key, value) {
        _check(_variableName.hasMatch(key), '机器人触发字段名无效');
        return MapEntry(key, _str(value, 256, '机器人触发字段值'));
      }),
    );
  }
}

List<AutomationRobotTrigger> _robotTriggers(Object? raw) {
  final value = raw ?? const [];
  _check(value is List && value.length <= 16, '每个机器人最多 16 个触发器');
  final result = [
    for (final entry in value as List) AutomationRobotTrigger._(_obj(entry)),
  ];
  _check(
    result.map((trigger) => trigger.id).toSet().length == result.length,
    '机器人触发器编号重复',
  );
  return List.unmodifiable(result);
}

String encodeAutomationRobots(List<AutomationRobot> robots) =>
    const JsonEncoder.withIndent('  ').convert({
      'format': 'ng-robot',
      'version': 1,
      'robots': robots.map((p) => p._raw).toList(),
    });

// 旧方案把师傅保存在变量表中。读取和导入共用迁移，保留用户的参数与阶段。
Map<String, dynamic> _restoreStudyInputs(Map<String, dynamic> plan) {
  if (plan.containsKey('inputLabels')) return plan;
  final fields = switch (plan['id']) {
    'user-learn-all-skills' => (
      'newTimes',
      '单次研习次数',
      80,
      '到师傅面前，填写完整代号。每轮比较双方技能，逐项请教未学或等级落后的技能。仅在师傅要求时改用研习，自动确认消耗 1 点技能点的问询。',
    ),
    'user-learn-known-skills' => (
      'perSkill',
      '每门请教次数',
      100,
      '到师傅面前，填写完整代号。每轮比较双方技能，只请教自己已学且等级落后的技能。每门按指定次数请教，受阻即停。',
    ),
    _ => null,
  };
  if (fields == null) return plan;
  final steps = plan['steps'];
  if (steps is! List ||
      !steps.any(
        (step) => step is Map && step['command'] == r'skills ${teacher}',
      )) {
    return plan;
  }
  final (key, label, maximum, description) = fields;
  final oldDescription = plan['description'];
  return {
    ...plan,
    if (oldDescription is String &&
        oldDescription.contains('variables') &&
        oldDescription.contains('teacher'))
      'description': description,
    'variables': {'teacher': '', key: '1', ..._variableMap(plan['variables'])},
    'inputLabels': {'teacher': '师傅代号', key: label},
    'inputMaximums': {key: maximum},
  };
}

List<AutomationRobot> decodeAutomationRobots(
  String raw, {
  bool allowEmpty = false,
}) {
  final root = _obj(_decode(raw, automationRobotLimit));
  final entries = root['robots'];
  _check(
    root['format'] == 'ng-robot' &&
        root['version'] == 1 &&
        entries is List &&
        (allowEmpty || entries.isNotEmpty) &&
        entries.length <= 20,
    '请使用机器人方案 JSON，单份最多 20 个方案',
  );
  final result = (entries as List)
      .map((entry) => AutomationRobot._(_restoreStudyInputs(_obj(entry))))
      .toList();
  _check(
    result.map((plan) => plan.id).toSet().length == result.length,
    '机器人编号重复',
  );
  return result;
}

String newAutomationRobotTemplate() =>
    const JsonEncoder.withIndent('  ').convert({
      'format': 'ng-robot',
      'version': 1,
      'robots': [
        {
          'id': newAutomationId(),
          'name': '我的方案',
          'start': 'observe',
          'steps': [
            {'id': 'observe', 'label': '观察四周', 'command': 'look', 'room': '.+'},
          ],
        },
      ],
    });
