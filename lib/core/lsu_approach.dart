// [INPUT]: 已解码的按钮、别名、静态路径赋值、选择分支与任务首令。
// [OUTPUT]: 按路线之后的实际指令归集去重的启程路线，保留同一入口的备选路径。
// [POS]: 保留飞行、方向和显式等待。任务主体与派单路线由 lsu_jobs 组装。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'ansi_command_macro.dart';
import 'automation_models.dart';
import 'lsu_archive.dart';
import 'script_directions.dart';
import 'script_program.dart' show scriptStatements;

final _fly = RegExp(r'^fly [a-z0-9_-]{1,24}$');
final _settings = RegExp(r'^(?:unwield all|hj|hq|hp)$');
final _action = RegExp(r'^[a-z][a-z0-9_-]*(?: [^;{}#]+)?$');
final _routeValue = RegExp(r'^([\w.]+)\s*=\s*\{?"([^"{}]+)"\}?$');
final _branch = RegExp(r'^(?:#(?:yesno|if|case)\b|(?:main::)?walk\s*\{)');
final _choice = RegExp(r'^#(?:pi|pick)\s+o:1\b');
final _random = RegExp(r'^#var ([\w.]+) %case\(%random\(1,\s*\d+\),');
final _reassign = RegExp(r'^(?:#(?:pr|var|set|unvar) )?([\w.]+)(?:\s*=| |$)');
final _whitespace = RegExp(r'[ \t]+');

// 保留选项和 walk 的嵌套边界；窗口文案中的花括号不是动作。
Iterable<String> _bodies(String source) sync* {
  int depth = 0, begin = 0;
  String? quote;
  for (var i = 0; i < source.length; i++) {
    final token = source[i];
    if (quote != null) {
      if (token == r'\') {
        i++;
      } else if (token == quote) {
        quote = null;
      }
    } else if (token == '"' || token == "'") {
      quote = token;
    } else if (token == '{') {
      if (depth++ == 0) begin = i + 1;
    } else if (token == '}' && --depth == 0) {
      yield source.substring(begin, i).trim();
    }
  }
}

List<String>? _route(List<String> parts) {
  if (parts.isEmpty || !_fly.hasMatch(parts.first)) return null;
  final result = [parts.first];
  for (final (i, part) in parts.indexed.skip(1)) {
    if (i == parts.length - 1 &&
        (part == 'rango' || RegExp(r'^ddd=[\u3400-\u9fff]+$').hasMatch(part))) {
      continue;
    }
    if (approachWaitMs(part) case final ms?) {
      result.add('#wa $ms');
      continue;
    }
    if (part.contains(RegExp('[{}]'))) return null;
    for (final token in expandAnsiCommandMacro(part)) {
      if (!scriptOpposites.containsKey(token) || result.length >= 80) {
        return null;
      }
      result.add(scriptDirections[token] ?? token);
    }
  }
  return parseApproach(result.join(';'));
}

List<String> _rows(String source) =>
    scriptStatements(source)
        .map((s) => s.replaceAll(_whitespace, ' ').toLowerCase())
        .toList();

// 只有在调用点前明确执行过的赋值才提供路线。单选覆盖此前的临时默认值。
Iterable<(String, List<String>)> _extract(
  String source,
  Map<String, String?> helpers, {
  Map<String, List<String>> inherited = const {},
  int depth = 0,
}) sync* {
  if (depth > 8 || source.length > 12000) return;
  final paths = {...inherited};
  final rows = _rows(source);
  for (final (index, row) in rows.indexed) {
    if (_choice.hasMatch(row)) {
      final options = <String, List<String>>{};
      for (final option in _bodies(row)) {
        final body = option.replaceFirst(RegExp(r'^"[^"]+"\s*[:：]\s*'), '');
        final value = _routeValue.firstMatch(body);
        if (value != null) (options[value[1]!] ??= []).add(value[2]!);
      }
      paths.addAll(options);
    } else if (_branch.hasMatch(row)) {
      for (final body in _bodies(row)) {
        yield* _extract(body, helpers, inherited: paths, depth: depth + 1);
      }
    } else if (_routeValue.firstMatch(row) case final value?) {
      paths[value[1]!] = [value[2]!];
    } else if (_random.firstMatch(row) case final random?) {
      paths[random[1]!] = _bodies(row).toList();
    } else if (_reassign.firstMatch(row) case final change?) {
      paths.remove(change[1]);
    }

    final action = row.replaceFirst(RegExp(r' #cq \d+$'), '');
    if (!_action.hasMatch(action) ||
        _fly.hasMatch(action) ||
        _settings.hasMatch(action) ||
        scriptOpposites.containsKey(action) ||
        helpers.containsKey(action)) {
      continue;
    }
    var at = index - 1;
    while (at >= 0) {
      if (_settings.hasMatch(rows[at]) || approachWaitMs(rows[at]) != null) {
        at--;
      } else if (at > 0 &&
          rows[at - 1] == 'unwield all' &&
          RegExp(r'^@[\w.]+$').hasMatch(rows[at]) &&
          !paths.containsKey(rows[at].substring(1))) {
        at -= 2;
      } else {
        break;
      }
    }
    if (at < 0) continue;
    final waits = rows
        .sublist(at + 1, index)
        .where((s) => approachWaitMs(s) != null);
    final call = rows[at].replaceFirst(RegExp(r'^#run\s+(?=@)'), '');
    if (call.startsWith('@')) {
      for (final value in paths[call.substring(1)] ?? const <String>[]) {
        if (_route([..._rows(value), ...waits]) case final path?)
          yield (action, path);
      }
    } else if (helpers[call] case final helper?
        when !scriptOpposites.containsKey(call)) {
      // 间接入口只展开一层纯路线，禁止把无关别名中的路线串入任务。
      yield* _extract(
        [helper, ...waits, action].join(';'),
        const {},
        depth: depth + 1,
      );
    } else {
      final fly = rows.lastIndexWhere(_fly.hasMatch, at);
      if (fly >= 0) {
        final path = _route([...rows.sublist(fly, at + 1), ...waits]);
        if (path != null) yield (action, path);
      }
    }
  }
}

Map<String, List<List<String>>> lsuApproaches(List<LsuRecord> records) {
  final aliases = <String, String?>{};
  final modules = <String, Map<String, String?>>{};
  for (final record in records.where((r) => r.kind == 'Aliases')) {
    final key = (record.fields['Key'] ?? '').trim().toLowerCase();
    if (key.isEmpty) continue;
    final local = modules[record.package.toLowerCase()] ??= {};
    final value = (record.fields['CD'] ?? '0') == '0'
        ? record.fields['Value']
        : null;
    local[key] = local.containsKey(key) ? null : value;
    aliases[key] = aliases.containsKey(key) ? null : value;
  }
  final buttons = <String, Map<String, List<String>>>{};
  final shortcuts = <String, Map<String, List<String>>>{};
  for (final record in records) {
    final alias = record.kind == 'Aliases';
    if (!alias && record.kind != 'Buttons') continue;
    final fields = record.fields;
    final routes = alias ? shortcuts : buttons;
    try {
      final paths = _extract(
        fields[alias ? 'Value' : 'CMD'] ?? '',
        record.package.isEmpty
            ? aliases
            : modules[record.package.toLowerCase()] ?? const {},
      ).toList();
      for (final (action, path) in paths) {
        (routes[action] ??= {})[path.join(';')] = path;
      }
    } on FormatException {
      continue;
    }
  }
  return Map.unmodifiable({
    // 完整按钮带有选项和设置，裸别名仅补充没有按钮的命令。
    for (final e in {...shortcuts, ...buttons}.entries)
      e.key: List<List<String>>.unmodifiable(e.value.values),
  });
}

// 入口动作取自阶段声明，方案可声明多种原始入口。任务名与文件名不用于定位。
AutomationRobot attachApproaches(
  AutomationRobot plan,
  Map<String, List<List<String>>> routes,
) {
  final extra = plan.toJson()['entryCommands'];
  final actions = [
    plan.stages[plan.start]!.command,
    if (extra is List) ...extra.whereType<String>(),
  ];
  final paths = <String, List<String>>{};
  for (final template in actions) {
    final command = template
        .trim()
        .replaceAll(_whitespace, ' ')
        .toLowerCase()
        .split(RegExp(r'\$\{\w+\}'))
        .map(RegExp.escape)
        .join(r'[^;{}]+');
    final pattern = RegExp('^$command\$');
    for (final entry in routes.entries.where((e) => pattern.hasMatch(e.key))) {
      for (final path in entry.value) {
        paths[path.join(';')] = path;
      }
    }
    if (paths.isNotEmpty) break;
  }
  if (paths.isEmpty || paths.length > 12) return plan;
  return plan.withApproaches(paths.values.toList());
}
