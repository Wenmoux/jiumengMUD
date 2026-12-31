// [INPUT]: who 返回的带色名册、括号账号和身份标签。
// [OUTPUT]: 保留原始 SGR 的姓名账号主行、身份副行及双列面板事件。
// [POS]: 只拆分在线名册；未知文字保留，点击携带小写玩家账号。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_rendition.dart';
import 'ansi_items.dart';

class AnsiPlayers {
  static final _record = RegExp(
    r'^\s*(?:\d+[.、)]\s*)?(.{1,300}?)\s*[(（]([A-Za-z][A-Za-z0-9_-]{0,31})[)）](?:\s*[(（]LV\.?\s*\d{1,5}[)）])?\s*$',
  );
  static final _tag = RegExp(r'【([^【】]{1,80})】');

  static List<GameEvent>? events(
    String source,
    String title, {
    String? progress,
  }) {
    final actions = <GameAction>[];
    final copy = <String>[];
    final seen = <String>{};
    for (final raw in source.split('\n')) {
      final untrimmed = AnsiRendition.text(visibleText(raw));
      final leading = untrimmed.length - untrimmed.trimLeft().length;
      final plain = untrimmed.trim();
      if (plain.isEmpty || AnsiItems.border(plain)) continue;
      final match = _record.firstMatch(plain);
      if (match == null) {
        copy.add(raw.trim());
        continue;
      }
      final id = match[2]!;
      if (seen.contains(id.toLowerCase())) continue;
      final contentStart = leading + match.start + match[0]!.indexOf(match[1]!);
      final content = match[1]!;
      final tags = _tag.allMatches(content).toList();
      var masked = content;
      for (final tag in tags.reversed) {
        masked = masked.replaceRange(
          tag.start,
          tag.end,
          ' ' * (tag.end - tag.start),
        );
      }
      final words = RegExp(r'\S+').allMatches(masked).toList();
      if (words.isEmpty) {
        copy.add(raw.trim());
        continue;
      }
      seen.add(id.toLowerCase());
      final nameLabel = _styledRange(
        raw,
        contentStart + words.last.start.toInt(),
        contentStart + words.last.end.toInt(),
      );
      final details = [
        for (final tag in tags)
          if (tag[1]!.trim().isNotEmpty)
            _styledRange(
              raw,
              contentStart +
                  tag.start.toInt() +
                  tag[0]!.indexOf(tag[1]!.trim()),
              contentStart +
                  tag.start.toInt() +
                  tag[0]!.indexOf(tag[1]!.trim()) +
                  tag[1]!.trim().length,
            ),
        for (final word in words.take(words.length - 1))
          _styledRange(
            raw,
            contentStart + word.start.toInt(),
            contentStart + word.end.toInt(),
          ),
      ].join(' · ');
      actions.add(
        GameAction(
          key: 'player-${id.toLowerCase()}',
          label: '$nameLabel ($id)',
          subtitle: details.isEmpty ? '江湖道友' : details,
          command: 'look ${id.toLowerCase()}',
        ),
      );
    }
    if (actions.isEmpty) return null;
    return [
      GameEvent(
        EventKind.panel,
        '$title\n${[...copy, '本页 ${actions.length} 位道友${progress == null ? '' : ' · $progress'}'].join('\n')}',
        panelPart: PanelPart.body,
      ),
      GameEvent(
        EventKind.panel,
        '',
        actions: actions,
        columns: 2,
        panelPart: PanelPart.primaryActions,
      ),
    ];
  }

  static String _styledRange(String source, int start, int end) {
    final result = StringBuffer();
    var visibleOffset = 0;
    final active = <String>[];
    var started = false;
    var index = 0;
    while (index < source.length && visibleOffset < end) {
      final sgr = AnsiRendition.marker.matchAsPrefix(source, index);
      if (sgr != null) {
        final codes = sgr[1]!.split(';');
        if (codes.contains('0')) active.clear();
        if (sgr[1]!.isNotEmpty && !codes.contains('0')) {
          active.add(sgr[0]!);
        }
        if (visibleOffset >= start) {
          result.write(sgr[0]!);
          started = true;
        }
        index = sgr.end;
        continue;
      }
      if (visibleOffset >= start) {
        if (!started && active.isNotEmpty) result.writeAll(active);
        result.write(source[index]);
        started = true;
      }
      visibleOffset++;
      index++;
    }
    if (started && active.isNotEmpty) result.write('\x1b[0m');
    return result.toString();
  }
}
