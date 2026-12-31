// [INPUT]: ANSI 已完成行的频道前缀和正文。
// [OUTPUT]: 端点频道文件、精确频道、星号通配和可选的未知公频谣言分类。
// [POS]: ANSI 分流规则独立于 ZJ；会话决定是否启用未知公频分类，保留原行颜色和文字。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import '../models.dart';
import 'ansi_rendition.dart';

final _prefix = RegExp(r'^(?:\[([^\]]+)\]|【([^】]+)】|〖([^〗]+)〗|『([^』]+)』)');

final builtinAnsiChannels = Map<String, ChatCategory>.unmodifiable({
  '大宋襄阳': ChatCategory.system,
  for (final label in const {'系统', '系统公告', '系统提示', '公告', '通知', '新闻'})
    label: ChatCategory.system,
  for (final label in const {'谣言', '江湖谣言'}) label: ChatCategory.rumor,
  for (final label in const {
    '十劫战神',
    '十劫难',
    '灭灾宝藏',
    '灭寇宝藏',
    '灭倭宝藏',
    '西游记',
    '挖宝',
    '科举',
    '钓鱼',
    '垂钓',
    '活动',
    '活动广播',
    '守城',
    '寻宝',
    '全能任务',
    '大唐上柱国',
    '幽冥地府',
  })
    label: ChatCategory.activity,
  for (final label in const {
    '世界',
    '闲聊',
    '北侠QQ群',
    '仙侣奇缘',
    '仙侣情缘',
    '江湖',
    '同门',
    '门派',
    '帮派',
    '队伍',
    '私聊',
    '交易',
    '拍卖',
    '聊天',
    '宗师',
    '新手',
    '求助',
    '呐喊',
    '绿野仙踪',
    '潭际闲聊',
    '结拜',
    '好友',
  })
    label: ChatCategory.player,
});

Map<String, ChatCategory?> parseAnsiChannels(Object? raw) {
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

Map<String, String> encodeAnsiChannels(Map<String, ChatCategory?> channels) => {
  for (final entry in channels.entries) entry.key: entry.value?.name ?? 'log',
};

const _channelFormat = 'jiumeng-channels/1';

String exportAnsiChannels(String scope, Map<String, ChatCategory?> channels) =>
    const JsonEncoder.withIndent('  ').convert({
      'format': _channelFormat,
      'endpoint': jsonDecode(scope),
      'channels': encodeAnsiChannels(channels),
    });

Map<String, ChatCategory?> importAnsiChannels(
  String source,
  String scope,
  Map<String, ChatCategory?> draft,
) {
  final document = jsonDecode(source);
  if (document is! Map || document['format'] != _channelFormat) {
    throw const FormatException('请选择旧梦频道分类 JSON');
  }
  if (jsonEncode(document['endpoint']) != scope) {
    throw const FormatException('频道配置不属于当前区服');
  }
  final incoming = parseAnsiChannels(document['channels']);
  final merged = {...draft, ...incoming};
  return parseAnsiChannels(encodeAnsiChannels(merged));
}

ChatCategory? ansiChatCategory(
  String raw, {
  Map<String, ChatCategory?> overrides = const {},
  bool fallbackUnknown = false,
  ChatCategory? Function(String)? matchLine,
}) {
  var text = AnsiRendition.text(raw).trimLeft();
  if (text.startsWith('>')) text = text.substring(1).trimLeft();
  final match = _prefix.firstMatch(text);
  if (match == null) return matchLine?.call(text);
  final tag =
      (match.group(1) ?? match.group(2) ?? match.group(3) ?? match.group(4))!
          .trim();
  final body = text.substring(match.end).trim();
  if (body.isEmpty || RegExp(r'^-\s*/').hasMatch(body)) return null;
  if (overrides.containsKey(tag)) return overrides[tag];
  // 通配只作用于公频前缀，不接管〖属性〗或[房间]正文。
  if (match.group(2) != null) {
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
    if (selected != null) return overrides[selected];
  }
  final matched = matchLine?.call(text);
  if (matched != null) return matched;
  if (builtinAnsiChannels.containsKey(tag)) return builtinAnsiChannels[tag];
  if (match.group(2) == null) return null;
  if (overrides.containsKey('*')) return overrides['*'];
  return fallbackUnknown ? ChatCategory.rumor : null;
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
