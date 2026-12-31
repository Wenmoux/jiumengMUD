// [INPUT]: 原始脚本、方向表、宏、分支与嵌套花括号。
// [OUTPUT]: 顶层语句切分、动作块边界与静态路线展开。
// [POS]: 脚本编译和导入归一共用的词法分部。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'script_program.dart';

String _unwrap(String raw) => raw.startsWith('{') && raw.endsWith('}')
    ? raw.substring(1, raw.length - 1)
    : raw;

int _caseColon(String value) {
  String? quote;
  for (var i = 0; i < value.length; i++) {
    final char = value[i];
    if (quote != null) {
      if (char == '\\') {
        i++;
      } else if (char == quote) {
        quote = null;
      }
    } else if (char == '"' || char == "'") {
      quote = char;
    } else if (char == ':') {
      return i;
    }
  }
  return -1;
}

List<String> _blocks(String raw) {
  final start = raw.indexOf('{');
  if (start < 0) throw const FormatException('缺少条件分支');
  final parts = [raw.substring(0, start).trim()];
  var level = 0, begin = 0;
  for (var index = start; index < raw.length; index++) {
    if (raw[index] == '{') {
      if (level++ == 0) begin = index + 1;
    } else if (raw[index] == '}') {
      if (--level == 0) parts.add(raw.substring(begin, index));
    } else if (level == 0 && raw[index].trim().isNotEmpty) {
      throw const FormatException('条件分支之间存在未知内容');
    }
  }
  if (level != 0 || parts.length > 81) throw const FormatException('分支数量或层次无效');
  return parts;
}

List<String> scriptStatements(String source) {
  final clean = source
      .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), ' ')
      .replaceAll(RegExp(r'//[^\r\n]*'), '')
      .replaceAll('\r', '')
      .replaceAll(RegExp(r'\n\s*(?=\{)'), ' ');
  if (clean.contains('/*') || clean.contains('*/')) {
    throw const FormatException('脚本注释未闭合');
  }
  final result = <String>[];
  var level = 0, start = 0;
  String? quote;
  for (var at = 0; at <= clean.length; at++) {
    final token = at == clean.length ? ';' : clean[at];
    if (quote != null) {
      if (token == quote) {
        quote = null;
      } else if (token == '\\') {
        at++;
      }
      continue;
    }
    if (token == '"' || token == "'") {
      quote = token;
      continue;
    }
    if (token == '{') level++;
    if (token == '}') level--;
    if (level < 0 || level > 10) throw const FormatException('脚本括号层次错误');
    if (level == 0 && (token == ';' || token == '\n')) {
      final statement = clean.substring(start, at).trim();
      if (statement.isNotEmpty) result.add(statement);
      start = at + 1;
    }
  }
  if (level != 0 || quote != null) throw const FormatException('脚本括号或引号未闭合');
  return result;
}

// 先尝试完整算式，保留含空格的毫秒表达式。
({String duration, String condition}) scriptWaitParts(String args) {
  final raw = args.trim();
  if (raw.isEmpty) return (duration: '1000', condition: '');
  try {
    ScriptExpression.validateMath(raw);
    return (duration: raw, condition: '');
  } on FormatException {
    final match = RegExp(r'^(\S+)\s+(.+)$').firstMatch(raw);
    if (match == null) rethrow;
    final duration = match[1]!;
    final condition = _unwrap(match[2]!.trim());
    ScriptExpression.validateMath(duration);
    ScriptExpression.validateCondition(condition);
    return (duration: duration, condition: condition);
  }
}

final _flight = RegExp(r'^fly [a-z0-9_-]{1,24}$');
final _waitOrder = RegExp(r'^#wa(?:it)?(?:\s+(\d+))?$');

int? approachWaitMs(String order) {
  final match = _waitOrder.firstMatch(order);
  if (match == null) return null;
  final ms = int.tryParse(match[1] ?? '1000');
  if (ms == null || ms > 60000) throw const FormatException('等待时间超限');
  return ms;
}

List<String> parseScriptRoute(String source) {
  if (source.length > 8192 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(source)) {
    throw const FormatException('启程路线最多 8192 字，不能含控制字');
  }
  final normalized = source.trim().toLowerCase();
  final commands = <String>[];
  if (normalized.contains('#wa')) {
    for (final part in scriptStatements(normalized)) {
      if (approachWaitMs(part.trim()) case final ms?) {
        commands.add('#wa $ms');
      } else {
        commands.addAll(expandAnsiCommandMacro(part));
      }
      if (commands.length > 80) throw const FormatException('启程路线最多 80 步');
    }
  } else {
    commands.addAll(expandAnsiCommandMacro(normalized));
  }
  if (commands.isEmpty || commands.length > 80)
    throw const FormatException('启程路线须为 1 至 80 步');
  final result = <String>[];
  var delay = 0;
  for (final command in commands) {
    if (approachWaitMs(command) case final ms? when result.isNotEmpty) {
      delay += ms;
      if (delay > 120000) throw const FormatException('等待时间超限');
      result.add(command);
      continue;
    }
    if (result.isEmpty && _flight.hasMatch(command)) {
      result.add(command);
      continue;
    }
    final direction = scriptDirections[command] ?? command;
    if (!ansiDirectionLabels.containsKey(direction)) {
      throw FormatException('路线仅支持开头飞行、方向和等待，请检查「$command」');
    }
    result.add(direction);
  }
  return List.unmodifiable(result);
}
