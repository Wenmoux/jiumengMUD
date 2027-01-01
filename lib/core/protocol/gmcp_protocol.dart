// [INPUT]: Telnet 201 子协商内容及 ANSI 文本控制码规则。
// [OUTPUT]: GMCP 模块名、JSON 内容和可交给自动化的标量字段。
// [POS]: 线路与服务端适配的边界，保留对象、数组及未知模块。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import '../models.dart';

typedef GmcpFields = Map<String, Object?>;

class GmcpMessage {
  GmcpMessage._(this.topic, this.content);

  static const maxBytes = 64 * 1024;
  static final _topic = RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,95}$');
  static final _key = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,31}$');
  static final _csi = RegExp(r'\x1b\[[0-?]*[ -/]*[@-~]');
  static final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f]');

  static final _privateField = RegExp(
    r'password|passwd|(?:^|_)pass(?:_|$)|secret|token|credential|cookie|verification',
    caseSensitive: false,
  );
  static bool privateField(String key) => _privateField.hasMatch(key);

  final String topic;
  final Object? content;

  static GmcpMessage? decode(List<int> bytes, {bool stripLiteralAnsi = false}) {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      return null;
    }
    try {
      final wire = utf8.decode(bytes);
      final split = wire.indexOf(' ');
      final topic = split < 0 ? wire : wire.substring(0, split);
      if (!_topic.hasMatch(topic)) {
        return null;
      }
      var json = split < 0 ? '' : wire.substring(split + 1).trim();
      if (stripLiteralAnsi && json.contains('\x1b')) {
        json = json.replaceAll(_csi, '');
      }
      return GmcpMessage._(topic, json.isEmpty ? null : jsonDecode(json));
    } on FormatException {
      return null;
    } on StackOverflowError {
      return null;
    }
  }

  Iterable<GmcpFields> get objects sync* {
    final data = content;
    if (data is GmcpFields) {
      yield data;
    } else if (data is List) {
      yield* data.whereType<GmcpFields>();
    }
  }

  static GmcpFields scalarFields(GmcpFields fields) {
    final result = <String, Object?>{};
    for (final entry in fields.entries) {
      if (result.length >= 64) {
        break;
      }
      if (!_key.hasMatch(entry.key) || privateField(entry.key)) {
        continue;
      }
      final value = entry.value;
      if (value is String && value.length <= 256) {
        result[entry.key] = cleanText(value);
      } else if (value is bool || value is num && value.isFinite) {
        result[entry.key] = value;
      }
    }
    return result;
  }

  static String cleanText(String text) =>
      visibleText(text).replaceAll(_csi, '').replaceAll(_controls, '').trim();
}
