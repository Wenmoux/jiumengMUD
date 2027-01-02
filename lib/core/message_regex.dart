// [INPUT]: 受限正则表达式和单条消息正文。
// [OUTPUT]: 字面模式直接比较，正则按执行代次串行隔离匹配。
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

const _matchTimeout = Duration(milliseconds: 250);

typedef RegexHit = ({int index, List<String?> groups});

// 一个执行代次按 matchTail 串行调用。取消或超时后关闭端口，
// 下一次请求使用独立的端口，旧结果无法进入新请求。
final class MessageRegexWorker {
  Isolate? _worker;
  SendPort? _requests;
  ReceivePort? _replies;
  StreamIterator<Object?>? _results;
  bool _closed = false;

  static Iterable<RegexHit> _scan(List<RegExp> patterns, String line) sync* {
    for (var index = 0; index < patterns.length; index++) {
      final match = patterns[index].firstMatch(line);
      if (match != null) {
        yield (
          index: index,
          groups: List<String?>.generate(match.groupCount + 1, match.group),
        );
      }
    }
  }

  static void _listen(SendPort reply) {
    final requests = ReceivePort();
    reply.send(requests.sendPort);
    Iterator<RegexHit>? pending;
    var lastIndex = -1;
    requests.listen((request) {
      try {
        if (request case (List<RegExp> patterns, String line)) {
          pending = _scan(patterns, line).iterator;
          lastIndex = patterns.length - 1;
        }
        final scan = pending!;
        if (scan.moveNext()) {
          reply.send(scan.current);
          if (scan.current.index == lastIndex) pending = null;
        } else {
          pending = null;
          reply.send(false);
        }
      } catch (error) {
        pending = null;
        reply.send(error.toString());
      }
    });
  }

  Future<Object> _next() async {
    final results = _results!;
    if (await results.moveNext().timeout(_matchTimeout)) {
      final value = results.current;
      if (value != null) return value;
    }
    throw StateError('正则执行已停止');
  }

  Future<void> _start() async {
    final port = _replies = ReceivePort();
    _results = StreamIterator(port);
    final worker = await Isolate.spawn(
      _listen,
      port.sendPort,
      onExit: port.sendPort,
      onError: port.sendPort,
      debugName: 'message-regex',
    );
    if (_closed) {
      worker.kill(priority: Isolate.immediate);
      return;
    }
    _worker = worker;
    _requests = await _next() as SendPort;
  }

  // 仅重试尚未返回的部分，逐项定位超时或异常，避免重复触发。
  Stream<RegexHit> matches(
    List<RegExp> patterns,
    String line, {
    void Function(int index, Object error)? onError,
  }) async* {
    checkMessageLength(line);
    var next = 0;
    try {
      await for (final hit in _batch(patterns, line)) {
        next = hit.index + 1;
        yield hit;
      }
      return;
    } catch (error) {
      if (onError == null) rethrow;
      if (next == patterns.length - 1) {
        onError(next, error);
        return;
      }
    }
    for (var i = next; i < patterns.length && !_closed; i++) {
      try {
        await for (final hit in _batch([patterns[i]], line)) {
          yield (index: i, groups: hit.groups);
        }
      } catch (error) {
        onError(i, error);
      }
    }
  }

  // 一次发送整段规则。命中后让主会话先提交当前动作，再继续查找。
  Stream<RegexHit> _batch(List<RegExp> patterns, String line) async* {
    if (_closed) return;
    try {
      if (_requests == null) await _start();
      if (_closed) return;
      _requests!.send((patterns, line));
      while (!_closed) {
        final result = await _next();
        if (result == false) return;
        if (result is String) throw FormatException(result);
        final hit = result as RegexHit;
        yield hit;
        if (_closed || hit.index == patterns.length - 1) return;
        _requests!.send(true);
      }
    } catch (_) {
      _reset();
      if (!_closed) rethrow;
    }
  }

  void _reset() {
    _worker?.kill(priority: Isolate.immediate);
    _worker = null;
    _requests = null;
    _replies?.close();
    _replies = null;
    unawaited(_results?.cancel());
    _results = null;
  }

  void close() {
    _closed = true;
    _reset();
  }
}

String? messageRegexLiteral(String pattern, {bool multiline = false}) {
  final start = pattern.startsWith('^'), end = pattern.endsWith(r'$');
  if (multiline && (start || end)) return null;
  final literal = pattern.substring(
    start ? 1 : 0,
    pattern.length - (end ? 1 : 0),
  );
  return RegExp.escape(literal) == literal ? literal : null;
}

Future<List<String?>?> matchMessageRegex(
  String pattern,
  String line, {
  bool multiline = false,
  MessageRegexWorker? worker,
}) async {
  if (pattern.isEmpty) return null;
  if (pattern.length > 512) throw const FormatException('正则超过 512 字');
  checkMessageLength(line);
  final start = pattern.startsWith('^'), end = pattern.endsWith(r'$');
  final literal = messageRegexLiteral(pattern, multiline: multiline);
  if (literal != null) {
    final matches = start && end
        ? line == literal
        : start
        ? line.startsWith(literal)
        : end
        ? line.endsWith(literal)
        : line.contains(literal);
    return matches ? [literal] : null;
  }
  final regex = compileMessageRegex(pattern, multiline: multiline);
  if (worker != null) {
    await for (final hit in worker._batch([regex], line)) {
      return hit.groups;
    }
    return null;
  }
  final receive = ReceivePort();
  Isolate? once;
  try {
    once = await Isolate.spawn(_matchOnce, (receive.sendPort, regex, line));
    return await receive.first.timeout(_matchTimeout) as List<String?>?;
  } finally {
    receive.close();
    once?.kill(priority: Isolate.immediate);
  }
}

void _matchOnce((SendPort, RegExp, String) request) {
  final (reply, regex, line) = request;
  final match = regex.firstMatch(line);
  reply.send(
    match == null
        ? null
        : List<String?>.generate(match.groupCount + 1, match.group),
  );
}
