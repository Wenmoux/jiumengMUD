// [INPUT]: ANSI map/maphere 完整定尺寸格图及其 SGR 标记。
// [OUTPUT]: 只读地点和服务端高亮的当前位置，原图保留。
// [POS]: 文字舆图适配器；当前房间的出口由会话提供。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_rendition.dart';

class AnsiMap {
  static final _heading = RegExp(
    r'^即时地图v[\d.]+[^\r\n]{0,100}地图大小[：:]\s*([1-7])/(\d{1,2})\s*$',
  );
  static final _gap = RegExp(r'[─━—－│┃｜|／/＼\\↑↓←→↖↗↘↙-]+|[ 　]{2,}');
  static final _name = RegExp(
    r'^[\u3400-\u9fffA-Za-z0-9· ][\u3400-\u9fffA-Za-z0-9· ]{0,63}$',
  );

  static CatalogSnapshot? read(String source, String title) {
    final rows = source.split('\n');
    final start = rows.indexWhere(
      (line) => _heading.hasMatch(AnsiRendition.text(line).trim()),
    );
    if (start < 0) return null;
    final height = int.parse(
      _heading.firstMatch(AnsiRendition.text(rows[start]).trim())![2]!,
    );
    final end = start + 2 * height + 2;
    if (height < 1 ||
        height > 30 ||
        end > rows.length ||
        rows
            .skip(end)
            .any((line) => AnsiRendition.text(line).trim().isNotEmpty)) {
      return null;
    }
    final rooms = <CatalogEntry>[];
    for (final raw in rows.getRange(start + 1, end)) {
      if (raw.length > 2048) return null;
      final style = AnsiRendition();
      var offset = 0;
      void observe(String run) {
        for (final cell in run.split(_gap)) {
          final name = cell.trim();
          if (name.isEmpty || !_name.hasMatch(name)) continue;
          rooms.add(
            CatalogEntry(
              name: name,
              type: '地图地点',
              status: style.marked
                  ? '当前位置'
                  : style.yellow
                  ? '特殊出口'
                  : '',
            ),
          );
        }
      }

      for (final marker in AnsiRendition.marker.allMatches(raw)) {
        observe(raw.substring(offset, marker.start));
        style.apply(marker[1]!);
        offset = marker.end;
      }
      observe(raw.substring(offset));
      if (rooms.length > 600) return null;
    }
    return rooms.isEmpty
        ? null
        : CatalogSnapshot(title: title, raw: source, entries: rooms);
  }
}
