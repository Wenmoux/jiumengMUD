// [INPUT]: ZJ 011 区域地图、当前房间名称与 003 出口。
// [OUTPUT]: 房间坐标、服务端连线、路线预览与唯一可核验的首步。
// [POS]: 适配旧端区域地图格。缺少可核验的出口时只给出路线。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';

typedef RegionRoom = ({String name, int x, int y, bool here, bool special});

class RegionMap {
  RegionMap(this.title, this.rooms, this.edges);

  final String title;
  final List<RegionRoom> rooms;
  final Set<(RegionRoom, RegionRoom)> edges;

  RegionRoom? get current {
    final marked = rooms.where((room) => room.here);
    return marked.length == 1 ? marked.single : null;
  }

  List<RegionRoom> _neighbors(RegionRoom room) => [
    for (final (a, b) in edges)
      if (a == room) b else if (b == room) a,
  ];

  ({List<RegionRoom> path, bool unique})? route(RegionRoom target) {
    final start = current;
    if (start == null) return null;
    final distance = {target: 0};
    final queue = [target];
    for (var index = 0; index < queue.length; index++) {
      final room = queue[index];
      if (room == start) break;
      for (final next in _neighbors(room)) {
        if (distance.containsKey(next)) continue;
        distance[next] = distance[room]! + 1;
        queue.add(next);
      }
    }
    if (!distance.containsKey(start)) return null;
    final path = [start];
    var unique = true;
    while (path.last != target) {
      final room = path.last;
      final next = _neighbors(room)
          .where((item) => distance[item] == distance[room]! - 1);
      if (path.length == 1) unique = next.length == 1;
      path.add(next.first);
    }
    return (path: path, unique: unique);
  }

  GameAction? exitTo(RegionRoom next, String room, List<GameAction> exits) {
    final start = current;
    if (start == null || !_neighbors(start).contains(next)) return null;
    final title = visibleText(room).trim();
    if (!title.startsWith(start.name) &&
        !title.split('·').any((part) => part.trim() == start.name)) {
      return null;
    }
    String? direction(RegionRoom target) =>
        switch (((target.x - start.x).sign, (target.y - start.y).sign)) {
          (-1, -1) => 'northwest',
          (0, -1) => 'north',
          (1, -1) => 'northeast',
          (-1, 0) => 'west',
          (1, 0) => 'east',
          (-1, 1) => 'southwest',
          (0, 1) => 'south',
          (1, 1) => 'southeast',
          _ => null,
        };
    final key = direction(next);
    if (_neighbors(start).where((room) => direction(room) == key).length != 1) {
      return null;
    }
    final matching = exits.where((exit) => compassDirection(exit.key) == key);
    if (matching.length != 1) return null;
    final exit = matching.single;
    return visibleText(exit.label).trim().startsWith(next.name) ? exit : null;
  }
}

const _connectors = r'—─━－｜│┃|／/＼\↑↓←→↖↗↘↙-';
final _tokens = RegExp('[^\\s　$_connectors]+|[$_connectors]');
int _width(String text) => text.runes.fold(0, (width, rune) {
  return width +
      (rune >= 0x2e80 ||
              rune >= 0x2000 && _connectors.contains(String.fromCharCode(rune))
          ? 2
          : 1);
});

RegionMap? parseZjRegionMap(String source) {
  final lines = source.replaceAll(r'$br#', '\n').split(RegExp(r'\r?\n'));
  final heading = lines.indexWhere(
    (line) => RegExp('即时地图显示|实时地图显示').hasMatch(visibleText(line)),
  );
  if (heading < 0 || source.contains('\x1b[u:')) return null;
  final positions = <(int, int), RegionRoom>{};
  final glyphs = <(int, int, String)>[];
  for (var y = 0; heading + y + 1 < lines.length; y++) {
    final raw = normalizeGameColors(lines[heading + y + 1]);
    final text = visibleText(raw);
    if (RegExp('提示|代表').hasMatch(text)) break;
    if (y > 100 || text.length > 500) return null;
    final styles = <(int, bool, bool)>[(0, false, false)];
    var removed = 0;
    var here = false;
    var special = false;
    for (final marker in gameTextControl.allMatches(raw).cast<RegExpMatch>()) {
      final sgr = marker.namedGroup('sgr');
      if (sgr != null) {
        for (final code
            in (sgr.isEmpty ? '0' : sgr).split(';').map(int.tryParse)) {
          if (code == null) continue;
          if (code == 0 || code == 49) here = false;
          if ((code >= 40 && code <= 47) || (code >= 100 && code <= 107)) {
            here = true;
          }
          if (code == 0 ||
              code >= 30 && code <= 39 ||
              code >= 90 && code <= 97) {
            special = code == 33 || code == 93;
          }
        }
        styles.add((marker.start - removed, here, special));
      }
      removed += marker.end - marker.start;
    }
    var extra = 0;
    for (final token in _tokens.allMatches(text)) {
      final value = token[0]!;
      final width = _width(value);
      final center = _width(text.substring(0, token.start)) - extra + width / 2;
      if (value.length == 1 && _connectors.contains(value)) {
        glyphs.add((((center - 6) / 5).round(), y, value));
        continue;
      }
      final style = styles.lastIndexWhere((style) => style.$1 <= token.start);
      final end = style + 1 < styles.length
          ? styles[style + 1].$1
          : text.length;
      final tail = _width(
        RegExp('^[ 　]*').stringMatch(
          text.substring(token.end, end < token.end ? token.end : end),
        )!,
      );
      final length = value.runes.length;
      final excess = length >= 7 && length <= 8 && width > 8
          ? width - 8
          : width > length && length < 7 && tail >= ((8 - length) / 2).ceil()
          ? width - length
          : 0;
      final x = ((center - excess / 2 - 6) / 10).round() * 2;
      if (positions.containsKey((x, y)) || positions.length >= 600) return null;
      positions[(x, y)] = (
        name: value,
        x: x,
        y: y,
        here: styles[style].$2,
        special: styles[style].$3,
      );
      extra += excess;
    }
  }
  final edges = <(RegionRoom, RegionRoom)>{};
  for (final (x, y, glyph) in glyphs) {
    final (dx, dy) = '—─━－-←→'.contains(glyph)
        ? (1, 0)
        : '｜│┃|↑↓'.contains(glyph)
        ? (0, 1)
        : '／/↗↙'.contains(glyph)
        ? (1, -1)
        : (1, 1);
    final a = positions[(x - dx, y - dy)];
    final b = positions[(x + dx, y + dy)];
    if (a != null && b != null) edges.add((a, b));
  }
  if (positions.isEmpty || positions.length > 1 && edges.isEmpty) return null;
  return RegionMap(lines[heading], positions.values.toList(), edges);
}
