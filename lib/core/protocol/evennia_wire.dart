// [INPUT]: Evennia JSON 三元组与带色网页文本。
// [OUTPUT]: EvenniaFrame 解码消息、编码单条指令并转换终端文本。
// [POS]: 结构化线路的帧边界。仅解析文本与颜色，不执行网页动作。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

class EvenniaFrame {
  const EvenniaFrame._(this.topic, this.args, this.data);

  final String topic;
  final List<dynamic> args;
  final Map<String, dynamic> data;

  static String command(String order) => jsonEncode([
    'text',
    [order],
    <String, dynamic>{},
  ]);

  static EvenniaFrame? decode(String raw) {
    if (raw.length > 1024 * 1024) return null;
    try {
      if (jsonDecode(raw) case [
        String topic,
        List<dynamic> args,
        Map<String, dynamic> data,
      ]) {
        return EvenniaFrame._(topic, args, data);
      }
    } on FormatException {
      return null;
    } on StackOverflowError {
      return null;
    }
    return null;
  }

  static final _markup = RegExp(
    r'<[^>]*>|&(?:amp|lt|gt|quot|apos|nbsp|#\d{1,7}|#x[\da-fA-F]{1,6});',
  );
  static final _color = RegExp(r'\bcolor-(\d{3})\b');
  static final _controls = RegExp(r'[\x00-\x08\x0b-\x1f\x7f-\x9f]');
  static const _entities = {
    '&lt;': '<',
    '&gt;': '>',
    '&amp;': '&',
    '&quot;': '"',
    '&apos;': "'",
    '&nbsp;': ' ',
  };

  String get text {
    final source = args.firstOrNull;
    if (source is! String) return '';
    return source.replaceAll(_controls, '').replaceAllMapped(_markup, (match) {
      final tag = match[0]!;
      if (tag.startsWith('<br')) return '\n';
      if (tag == '</span>') return '\x1b[0m';
      if (tag.startsWith('<span ')) {
        final color = int.tryParse(_color.firstMatch(tag)?[1] ?? '');
        if (color != null && color <= 255) return '\x1b[38;5;${color}m';
      }
      if (tag.startsWith('&#')) {
        final hex = tag.startsWith('&#x');
        final code = int.parse(
          tag.substring(hex ? 3 : 2, tag.length - 1),
          radix: hex ? 16 : 10,
        );
        if (code < 32 ||
            code >= 127 && code <= 159 ||
            code > 0x10ffff ||
            code >= 0xd800 && code <= 0xdfff) {
          return '';
        }
        return String.fromCharCode(code);
      }
      return _entities[tag] ?? '';
    });
  }
}
