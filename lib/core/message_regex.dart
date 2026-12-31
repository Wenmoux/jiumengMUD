// [INPUT]: 受限正则表达式和单条消息正文。
// [OUTPUT]: 按完整正文匹配；字面模式直接比较，其余正则限时隔离。
// [POS]: 目录回执与自动化共用的标准库匹配边界。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:isolate';

final _quote = RegExp(r'\\Q(.*?)\\E', dotAll: true);
final _unsupported = RegExp(r'\(\?[=!<>]|\\[1-9pP]');
final _flags = RegExp(r'^\(\?([ims]+)\)');
const maxMessageLength = 1024 * 1024;

void checkMessageLength(String text) {
  if (text.length > maxMessageLength) {
    throw FormatException(
      '回包超过 $maxMessageLength 字符（实际 ${text.length}），未匹配截断内容',
    );
  }
}

RegExp compileMessageRegex(String raw, {bool multiline = false}) {
  if (raw.length > 512) throw const FormatException('正则超过 512 字');
  final flags = _flags.firstMatch(raw);
  final pattern = raw
      .substring(flags?.end ?? 0)
      .replaceAllMapped(_quote, (m) => RegExp.escape(m[1]!));
  if (pattern.contains(r'\Q') || _unsupported.hasMatch(pattern)) {
    throw const FormatException('正则含不支持的断言、引用或转义');
  }
  final options = flags?[1] ?? '';
  return RegExp(
    pattern,
    caseSensitive: !options.contains('i'),
    multiLine: multiline || options.contains('m'),
    dotAll: options.contains('s'),
  );
}

void _match((SendPort, String, String, bool) request) {
  final (reply, pattern, line, multiline) = request;
  final match = compileMessageRegex(
    pattern,
    multiline: multiline,
  ).firstMatch(line);
  reply.send(match?.groups(List.generate(match.groupCount + 1, (i) => i)));
}

Future<List<String?>?> matchMessageRegex(
  String pattern,
  String line, {
  bool multiline = false,
}) async {
  if (pattern.isEmpty) return null;
  if (pattern.length > 512) throw const FormatException('正则超过 512 字');
  checkMessageLength(line);
  final start = pattern.startsWith('^'), end = pattern.endsWith(r'$');
  final literal = pattern.substring(
    start ? 1 : 0,
    pattern.length - (end ? 1 : 0),
  );
  if ((!multiline || !start && !end) && RegExp.escape(literal) == literal) {
    final matches = start && end
        ? line == literal
        : start
        ? line.startsWith(literal)
        : end
        ? line.endsWith(literal)
        : line.contains(literal);
    return matches ? [literal] : null;
  }
  compileMessageRegex(pattern, multiline: multiline);
  final receive = ReceivePort();
  Isolate? worker;
  try {
    worker = await Isolate.spawn(_match, (
      receive.sendPort,
      pattern,
      line,
      multiline,
    ));
    return await receive.first.timeout(const Duration(milliseconds: 250))
        as List<String?>?;
  } finally {
    receive.close();
    worker?.kill(priority: Isolate.immediate);
  }
}
