// [INPUT]: 频道标签与归属表。
// [OUTPUT]: 频道 JSON 校验、序列化和按具体度匹配的通配规则。
// [POS]: ANSI 与 ZJ 共用频道语法，协议各自决定归属优先级。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';

Map<String, ChatCategory?> parseChannels(Object? raw) {
  if (raw is! Map || raw.length > 256) {
    throw const FormatException('频道归属最多 256 项');
  }
  final channels = <String, ChatCategory?>{};
  for (final entry in raw.entries) {
    final tag = entry.key, name = entry.value;
    if (tag is! String ||
        tag.trim() != tag ||
        tag.isEmpty ||
        tag.length > 40 ||
        RegExp(r'[\x00-\x1f\x7f\[\]【】〖〗『』]').hasMatch(tag)) {
      throw const FormatException('频道名请填 1 至 40 字，不含括号或换行');
    }
    final category = ChatCategory.values
        .where((c) => c.name == name && c != ChatCategory.all)
        .firstOrNull;
    if (category == null && name != 'log') {
      throw FormatException('频道「$tag」的归属无效');
    }
    channels[tag] = category;
  }
  return Map.unmodifiable(channels);
}

Map<String, String> encodeChannels(Map<String, ChatCategory?> channels) => {
  for (final entry in channels.entries) entry.key: entry.value?.name ?? 'log',
};

String? matchingChannelWildcard(
  String tag,
  Map<String, ChatCategory?> overrides,
) {
  String? selected;
  var specificity = -1;
  for (final pattern in overrides.keys) {
    if (pattern == '*' || !pattern.contains('*')) continue;
    final literalLength = pattern.replaceAll('*', '').length;
    if (literalLength > specificity && _channelMatches(tag, pattern)) {
      selected = pattern;
      specificity = literalLength;
    }
  }
  return selected;
}

bool _channelMatches(String tag, String pattern) {
  final parts = pattern.split('*');
  if (!tag.startsWith(parts.first) || !tag.endsWith(parts.last)) return false;
  var offset = parts.first.length;
  final end = tag.length - parts.last.length;
  for (final part in parts.skip(1).take(parts.length - 2)) {
    if (part.isEmpty) continue;
    final index = tag.indexOf(part, offset);
    if (index < 0 || index + part.length > end) return false;
    offset = index + part.length;
  }
  return offset <= end;
}
