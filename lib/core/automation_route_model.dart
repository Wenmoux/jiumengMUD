// [INPUT]: 任务分派回执、路线表、可选引导命令和末次交付动作。
// [OUTPUT]: 有界且按目标唯一选择的路线，含每步方向与回执要求。
// [POS]: 机器人方案导入与导出共用的线路校验边界。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation_models.dart';

class AutomationRoute {
  AutomationRoute._(Map<String, dynamic> raw)
    : prefix = _str(raw['prefix'] ?? '', 32, '移动前缀'),
      arrival = _pattern(raw['arrival']),
      reward = _pattern(raw['reward']),
      busy = _pattern(raw['busy']),
      suffix = raw['suffix'] == true,
      paths = _paths(_obj(raw['paths'])) {
    _check(prefix.isEmpty || prefix == 'gan che to ', '移动前缀格式无效');
    _check(
      paths.values.every(
        (steps) => _jump.hasMatch(steps.first) == prefix.isEmpty,
      ),
      '路线类型与移动前缀不符',
    );
    _check(
      reward.isNotEmpty && (prefix.isEmpty || arrival.isNotEmpty),
      '路线缺少到达或完成回执',
    );
    _check(raw['suffix'] == null || raw['suffix'] is bool, '目标匹配模式无效');
  }
  final String prefix, arrival, reward, busy;
  final bool suffix;
  final Map<String, List<String>> paths;
  static final _jump = RegExp(r'^fly [a-z]{1,12}$');
  static final _handoff = RegExp(
    r'^give biao(?: yin)? to [a-z][a-z0-9_-]{0,31}(?: [a-z][a-z0-9_-]{0,31}){0,3}$',
  );
  static Map<String, List<String>> _paths(Map<String, dynamic> paths) {
    _check(paths.isNotEmpty && paths.length <= 128, '任务路线须为 1 至 128 条');
    return Map.unmodifiable(
      paths.map((target, raw) {
        _check(
          RegExp(r'^[\u3400-\u9fff]{1,24}$').hasMatch(target) &&
              raw is List &&
              raw.isNotEmpty &&
              raw.length <= 82,
          '目标或路线长度无效',
        );
        final commands = List<String>.unmodifiable(
          (raw as List).map(
            (order) => _str(order, 180, '路线指令', required: true),
          ),
        );
        final delivery = _jump.hasMatch(commands.first);
        _check(
          !delivery || commands.length >= 2 && _handoff.hasMatch(commands.last),
          '派送路线缺少明确交付动作',
        );
        final moves = delivery
            ? commands.sublist(1, commands.length - 1)
            : commands;
        _check(
          moves.length <= 80 && moves.every(ansiDirectionLabels.containsKey),
          '路线包含非方向动作',
        );
        return MapEntry(target, commands);
      }),
    );
  }

  String resolve(String name) {
    final candidates = paths.keys.where(
      (key) => suffix ? name.endsWith(key) : name == key,
    );
    final target = candidates.singleOrNull;
    if (target == null) throw FormatException('未找到唯一可用路线：$name');
    return target;
  }
}
