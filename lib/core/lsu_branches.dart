// [INPUT]: 包内条件语句、分行选择分支、别名替换与子块展开回调。
// [OUTPUT]: 将单行动作、选择与条件循环归一为带边界的脚本动作块。
// [POS]: 静态展开的一部分。条件值交给表达式编译器，动作按原模块展开。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'legacy_triggers.dart';

final _lsuCaseHeader = RegExp(r'^#casedo\s+', caseSensitive: false);
final _lsuCaseLabel = RegExp(
  r'''^("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[\w\u3400-\u9fff.·「」『』〖〗-]*)\s*:(?!:)\s*''',
);

// 旧格式的每行是 "取值":{动作}，前一行只有 #casedo 和选择值。
// 只合并连续分支；结束后的命令仍按原始分号或换行独立执行。
Iterable<String> _lsuStatements(String source) sync* {
  final rows = scriptStatements(source);
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (!_lsuCaseHeader.hasMatch(row) || row.contains('{')) {
      yield row;
      continue;
    }
    final result = StringBuffer(row);
    var count = 0;
    while (i + 1 < rows.length) {
      final next = rows[i + 1];
      final label = _lsuCaseLabel.firstMatch(next);
      if (label == null) break;
      if (++count > 80) throw const FormatException('条件分支超过 80 项');
      final blocks = _lsuBodies(next.substring(label.end));
      if (blocks.length != 1) throw const FormatException('取值对应的条件体不完整');
      result.write(' {${label[1]}:${blocks.single}}');
      i++;
    }
    if (count == 0) throw const FormatException('缺少选择分支');
    yield result.toString();
  }
}

// 空格只有在引号和函数括号外，且两边都不是运算符时才分开条件与动作。
int _lsuTestEnd(String text) {
  const operators = '|&=!<>';
  var level = 0;
  String? quote;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quote != null) {
      if (ch == '\\') {
        i++;
      } else if (ch == quote) {
        quote = null;
      }
    } else if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == '(') {
      level++;
    } else if (ch == ')') {
      if (--level < 0) throw const FormatException('条件右括号多余');
    } else if (level == 0) {
      if (ch == '{') return i;
      if (ch.trim().isNotEmpty) continue;
      final last = text[i - 1];
      while (i + 1 < text.length && text[i + 1].trim().isEmpty) {
        i++;
      }
      if (i + 1 < text.length &&
          !operators.contains(last) &&
          !operators.contains(text[i + 1])) {
        return i + 1;
      }
    }
  }
  throw const FormatException('缺少条件体');
}

List<String> _lsuBodies(String source) {
  final result = <String>[];
  var level = 0, begin = 0;
  for (var i = 0; i < source.length; i++) {
    final ch = source[i];
    if (ch == '{') {
      if (level++ == 0) begin = i + 1;
    } else if (ch == '}') {
      if (--level < 0) throw const FormatException('条件体右括号多余');
      if (level == 0) result.add(source.substring(begin, i).trim());
    } else if (level == 0 && ch.trim().isNotEmpty) {
      throw const FormatException('条件体之外含有未识别内容');
    }
  }
  if (level != 0 || result.isEmpty) throw const FormatException('条件体未闭合');
  return result;
}

String _lsuBranch(
  String action,
  String text,
  String Function(String) substitute,
  String Function(String) child,
) {
  // 下游条件编译器使用花括号分块。引号中的花括号不可作为结构边界。
  for (final literal in RegExp(
    r'''(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')''',
  ).allMatches(text)) {
    if (literal[0]!.contains(RegExp(r'[{}]'))) {
      throw const FormatException('引号中含分支边界');
    }
  }
  final end = _lsuTestEnd(text);
  final test = text.substring(0, end).trim();
  if (test.isEmpty) throw const FormatException('条件缺少取值');
  final body = text.substring(end).trim();
  final out = StringBuffer('#$action ${substitute(test)} ');
  if (!const {'case', 'casedo'}.contains(action) && !body.startsWith('{')) {
    out.write('{${child(body)}}');
    return out.toString();
  }
  final parts = _lsuBodies(body);
  final limit = const {'case', 'casedo'}.contains(action)
      ? 80
      : action == 'if'
      ? 2
      : 1;
  if (parts.length > limit) {
    throw const FormatException('条件分支过多');
  }
  for (final (index, part) in parts.indexed) {
    var command = part;
    out.write('{');
    if (action == 'casedo') {
      final label = _lsuCaseLabel.firstMatch(part);
      if (label == null ||
          label[1]!.isEmpty && (index == 0 || index != parts.length - 1)) {
        throw const FormatException('选择分支缺少取值或默认项位置错误');
      }
      out.write('${label[1]}:');
      command = part.substring(label.end);
    }
    out.write('${child(command)}}');
  }
  return out.toString();
}
