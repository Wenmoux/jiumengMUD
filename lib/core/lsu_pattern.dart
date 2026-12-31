// [INPUT]: 导入记录的 Trigger 原文和 AsRegEx 标记。
// [OUTPUT]: 单行匹配表达式，动态变量按包限定并作为字面文字插入。
// [POS]: 旧方案的通配语法入口；运行时匹配由 message_regex 负责。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'message_regex.dart';

final _broad = RegExp(
  r'^(?:\(\?[ims]+\))?(?:\^|\$|\(\?:|[().*+?]|\\[Ss]|\[\\s\\S\]|\[\\S\\s\]|\{\d+,?\})+$',
);
final _control = RegExp(r'[\x00-\x1f\x7f]');
final _prefix = RegExp(r'\?{2,6}');
final _escape = RegExp(r'\\(.)');
final _lastWildcard = RegExp(r'[)}]*(?:\$|\||$)');
final _dynamic = RegExp(
  r'@((?:[\w\u3400-\u9fff]+::)?(?:\w+|[\u3400-\u9fff]+)(?:\.(?:\w+|[\u3400-\u9fff]+))*)',
);
const _unsupported = FormatException('匹配条件含未支持的通配、变量或跨行依赖');

String lsuPattern(String raw, {required bool regex, String module = 'main'}) {
  if (raw.trim().isEmpty || raw.length > 256 || _control.hasMatch(raw)) {
    throw const FormatException('匹配条件须为 1 至 256 字的单行文本');
  }
  if (regex) {
    if (raw.contains(r'${')) throw _unsupported;
    for (final escape in _escape.allMatches(raw)) {
      final value = escape[1]!;
      if (!const {'s', 'S', 'd', 'D', 'w', 'W', 'b', 'B'}.contains(value) &&
          !r'\.*+?^$()|[]{}-/%<>'.contains(value)) {
        throw _unsupported;
      }
    }
  }
  final pattern = regex ? _regexTemplate(raw, module) : _wildcard(raw, module);
  if (pattern.length > 256) throw const FormatException('转换后匹配条件超过 256 字');
  final compiled = compileMessageRegex(pattern);
  if (compiled.hasMatch('') || _broad.hasMatch(pattern)) {
    throw const FormatException('匹配条件过宽，请指定触发文字');
  }
  return pattern;
}

String _dynamicToken(String name, String module) {
  final key = name.toLowerCase().replaceFirst(RegExp(r'^self::'), '$module::');
  final qualified = key.contains('::') ? key : '${module.toLowerCase()}::$key';
  if (qualified.length > 138) throw _unsupported;
  return r'\Q@{' + qualified + r'}\E';
}

String _regexTemplate(String raw, String module) =>
    raw.replaceAllMapped(_dynamic, (match) => _dynamicToken(match[1]!, module));

String _wildcard(String raw, String module) {
  final output = StringBuffer();
  final groups = <String>[];
  var atStart = true;
  for (var index = 0; index < raw.length; index++) {
    final token = raw[index];
    switch (token) {
      case '~':
        if (++index == raw.length) throw _unsupported;
        output.write(RegExp.escape(raw[index]));
      case '^':
        if (!atStart) throw _unsupported;
        output.write('^');
        final padding = _prefix.matchAsPrefix(raw, index + 1);
        if (padding != null) {
          final width = padding.end - padding.start;
          output.write(
            r'[>\s]{0,'
            '$width}',
          );
          index = padding.end - 1;
        }
      case r'$':
        if (index + 1 < raw.length && !'|})'.contains(raw[index + 1])) {
          throw _unsupported;
        }
        output.write(r'$');
      case '{':
      case '(':
        groups.add(token);
        output.write(token == '{' ? '(?:' : '(');
      case '}':
      case ')':
        if (atStart ||
            groups.isEmpty ||
            groups.removeLast() != (token == '}' ? '{' : '(')) {
          throw _unsupported;
        }
        output.write(')');
      case '|':
        if (atStart) throw _unsupported;
        output.write('|');
      case '*':
        final last = _lastWildcard.matchAsPrefix(raw, index + 1) != null;
        output.write(last ? '.*' : '.*?');
      case '?':
        output.write('.');
      case '%':
        if (++index == raw.length) throw _unsupported;
        output.write(switch (raw[index]) {
          's' => r'\s+',
          'd' => r'\d+',
          'w' => r'\w+',
          'x' =>
            _lastWildcard.matchAsPrefix(raw, index + 1) == null
                ? r'\S+?'
                : r'\S+',
          _ => throw _unsupported,
        });
      case '@':
        final variable = _dynamic.matchAsPrefix(raw, index);
        if (variable == null) throw _unsupported;
        final key = variable[1]!;
        output.write(_dynamicToken(key, module));
        index = variable.end - 1;
      case r'\':
        throw _unsupported;
      default:
        output.write(RegExp.escape(token));
    }
    atStart = token == '{' || token == '(' || token == '|';
  }
  if (groups.isNotEmpty || atStart) throw _unsupported;
  return output.toString();
}
