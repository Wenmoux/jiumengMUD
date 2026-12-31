// [INPUT]: 会话发送命令、协议原始回执和解析事件。
// [OUTPUT]: 脱敏环形诊断记录、可导出的原始日志文本与会话清除接口。
// [POS]: 会话诊断的唯一记录器；不参与游戏解析与界面状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

class DebugTraceBuffer {
  DebugTraceBuffer({this.maxEntries = 4000});

  final int maxEntries;
  final _entries = <String>[];
  final _secrets = <String>{};
  bool enabled = false;

  int get length => _entries.length;

  void setSecrets(Iterable<String> values) {
    _secrets
      ..clear()
      ..addAll(
        values.map((value) => value.trim()).where((value) => value.length >= 2),
      );
  }

  void clear() => _entries.clear();

  void record({
    required String direction,
    required String protocol,
    required String text,
    String? kind,
    Map<String, Object?> meta = const {},
  }) {
    if (!enabled) return;
    final payload = <String, Object?>{
      'time': DateTime.now().toIso8601String(),
      'direction': direction,
      'protocol': protocol,
      if (kind != null && kind.isNotEmpty) 'kind': kind,
      'text': _scrub(text),
      if (meta.isNotEmpty) 'meta': meta,
    };
    _entries.add(jsonEncode(payload));
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
  }

  String exportText() => _entries.join('\n');

  String _scrub(String value) {
    var result = value;
    for (final secret in _secrets) {
      result = result.replaceAll(secret, '<已脱敏>');
    }
    result = result.replaceAllMapped(
      RegExp(r'(password|passwd|口令|密码)(\s*[:=：]\s*)\S+', caseSensitive: false),
      (match) => '${match[1]}${match[2]}<已脱敏>',
    );
    return result;
  }
}
