// [INPUT]: GpsAtlas、插件包内的 LordStar 地图参考文件。
// [OUTPUT]: 生成 LordStar Lua 可读取的 gps_map.tsv，保留当前地图地点、人物、货单和可执行路线。
// [POS]: Lua 宿主与 GpsAtlas 的适配层；不包含送花、打水或任务业务。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import 'gps_atlas.dart';

/// 为旧版 GPS Lua 建立稳定的数字房间编号。
///
/// LordStar 的 `gps.lua` 使用数字编号并把编号嵌入出口字段。jiumeng
/// 地图使用字符串 ID，因此优先复用参考 TSV 的编号，再为没有参考编号的
/// 当前地点分配高位编号。分配只在一次导出中发生，不修改用户地图。
class LuaGpsBridge {
  const LuaGpsBridge._();

  static Map<String, String> filesFor(
    GpsAtlas atlas, {
    Map<String, String> originalFiles = const {},
  }) {
    final aliases = _aliases(atlas, originalFiles['gps_map.tsv'] ?? '');
    final rows = <String>[];
    final rooms =
        atlas.rooms.values.where((room) => room.status != 'map-only').toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    for (final room in rooms) {
      rows.add(_row(room, atlas, aliases));
    }
    return {'gps_map.tsv': '${rows.join('\n')}\n'};
  }

  static Map<String, String> _aliases(GpsAtlas atlas, String reference) {
    final result = <String, String>{};
    final used = <String>{};
    final candidates = _readReference(reference);
    var next = 100000;

    String allocate() {
      while (used.contains('$next')) {
        next++;
      }
      final value = '${next++}';
      used.add(value);
      return value;
    }

    final rooms = atlas.rooms.values.toList()
      // 当前实测地点优先复用旧版数字编号。参考节点不能抢占同一编号，
      // 否则 dashui 的固定目标会落到 map-only 副本。
      ..sort((a, b) {
        final aReference = a.status == 'map-only' ? 1 : 0;
        final bReference = b.status == 'map-only' ? 1 : 0;
        return aReference == bReference
            ? a.id.compareTo(b.id)
            : aReference.compareTo(bReference);
      });
    for (final room in rooms) {
      final legacy = room.legacyMap['roomIndex'];
      final direct = legacy is int
          ? '$legacy'
          : legacy is String
          ? legacy
          : null;
      if (direct != null && used.add(direct)) {
        result[room.id] = direct;
        continue;
      }
      final hit = _matchReference(room, candidates, used);
      if (hit != null) {
        result[room.id] = hit;
        used.add(hit);
      } else {
        result[room.id] = allocate();
      }
    }
    return result;
  }

  static String? _matchReference(
    GpsRoom room,
    _ReferenceIndex candidates,
    Set<String> used,
  ) {
    final candidatesForRoom =
        candidates.byNameArea[_referenceKey(room.name, room.area)] ??
        const <_ReferenceRoom>[];
    final exits = room.exits?.map(_canonical).toSet();
    _ReferenceRoom? hit;
    var count = 0;
    for (final candidate in candidatesForRoom) {
      if (used.contains(candidate.id)) continue;
      if (exits != null &&
          (exits.length != candidate.exits.length ||
              !exits.containsAll(candidate.exits))) {
        continue;
      }
      hit = candidate;
      count++;
      if (count > 1) return null;
    }
    if (count == 1) return hit!.id;
    return null;
  }

  static _ReferenceIndex _readReference(String text) {
    if (text.isEmpty) return const _ReferenceIndex.empty();
    final result = <_ReferenceRoom>[];
    for (final raw in const LineSplitter().convert(text)) {
      if (raw.isEmpty || raw.startsWith('#')) continue;
      final fields = raw.split('\t');
      if (fields.length < 8) continue;
      final id = fields[0].trim();
      final name = fields.length > 2 ? _repairUtf8(fields[2]).trim() : '';
      final area = fields.length > 4 ? _repairUtf8(fields[4]).trim() : '';
      if (id.isEmpty || name.isEmpty) continue;
      final exits = <String>{};
      for (final match in RegExp(r'([A-Za-z]+)=').allMatches(fields[7])) {
        exits.add(_canonical(match.group(1)!));
      }
      if (RegExp(r'^\d+$').hasMatch(id)) {
        result.add(_ReferenceRoom(id, name, area, exits));
      }
    }
    return _ReferenceIndex(result);
  }

  static String _referenceKey(String name, String area) => '$name\u0000$area';

  static String _row(
    GpsRoom room,
    GpsAtlas atlas,
    Map<String, String> aliases,
  ) {
    final id = aliases[room.id]!;
    final links = [
      for (final exit in room.exits ?? const <String>{}) _canonical(exit),
    ]..sort();
    final edges = <String>[];
    for (final edge in atlas.edges.values) {
      if (edge.from != room.id || !edge.verified) continue;
      if (atlas.rooms[edge.to]?.status == 'map-only') continue;
      final to = aliases[edge.to];
      if (to == null) continue;
      final command = _command(edge.command);
      if (command.isEmpty) continue;
      edges.add('$command=$to');
    }
    for (final target in room.rides) {
      if (atlas.rooms[target]?.status == 'map-only') continue;
      final to = aliases[target];
      if (to != null) edges.add('ride=$to');
    }
    final objects = <String>[];
    for (final person in room.people) {
      final personId = person.id.isEmpty ? person.name : person.id;
      objects.add('${_clean(person.name)}=${_clean(personId)}');
      // LordStar 任务脚本按稳定对象编号查找 NPC。保留编号和关键词别名，
      // 同时保留地图上显示的带称号名称。
      final cleanPersonId = _clean(personId);
      if (cleanPersonId.isNotEmpty && cleanPersonId != _clean(person.name)) {
        objects.add('$cleanPersonId=$cleanPersonId');
      }
      for (final keyword in person.keywords) {
        final cleanKeyword = _clean(keyword);
        if (cleanKeyword.isNotEmpty) {
          objects.add('$cleanKeyword=$cleanPersonId');
        }
      }
      for (final item in person.goods) {
        final itemName = _clean(item.name);
        final itemId = _clean(item.id.isEmpty ? item.name : item.id);
        objects.add('$itemName=$itemId|${_clean(personId)}|buy');
      }
    }
    for (final item in room.items) {
      final itemName = _clean(item.name);
      final itemId = _clean(item.id.isEmpty ? item.name : item.id);
      objects.add('$itemName=$itemId');
    }
    // Lua 任务插件只读取当前用户地图。把地点扩展压成短标记放入旧版
    // `ref` 列，避免把打水业务写进客户端或复制一份静态房间表。
    final ref = _luaReference(room);
    final hash = _hash(room.fingerprint);
    final fields = [
      id,
      _clean(room.name),
      _clean(room.name),
      _clean(room.area),
      _clean(room.area),
      hash,
      links.join('|'),
      edges.join(';'),
      objects.join(';'),
      ref,
      '',
      room.facilities.contains(GpsFacility.station) ? '1' : '',
      _clean(room.name),
      _clean(room.name),
    ];
    return fields.join('\t');
  }

  static String _luaReference(GpsRoom room) {
    final value = room.extensions['dashui.waterSource'];
    if (value is Map) {
      final kind = _clean('${value['kind'] ?? 'unknown'}');
      return '@jiumeng.waterSource=${kind.isEmpty ? 'unknown' : kind}';
    }
    return '';
  }

  static String _command(String command) {
    final canonical = _canonical(command);
    if (GpsEdge.isDirection(canonical)) return canonical;
    if (command.trim().isEmpty) return '';
    return command.trim().replaceAll(RegExp(r'\s+'), '_');
  }

  static String _canonical(String command) {
    final value = GpsEdge.canonical(command.trim());
    return const {
          'north': 'n',
          'south': 's',
          'east': 'e',
          'west': 'w',
          'northeast': 'ne',
          'northwest': 'nw',
          'southeast': 'se',
          'southwest': 'sw',
          'up': 'u',
          'down': 'd',
          'northup': 'nu',
          'northdown': 'nd',
          'southup': 'su',
          'southdown': 'sd',
          'eastup': 'eu',
          'eastdown': 'ed',
          'westup': 'wu',
          'westdown': 'wd',
        }[value] ??
        value;
  }

  static String _clean(String value) =>
      value.replaceAll(RegExp(r'[\x00-\x1f\x7f\t\r\n]'), ' ').trim();

  static String _repairUtf8(String value) {
    if (!RegExp(r'[ÃÂçåéèäöü]').hasMatch(value)) return value;
    try {
      return utf8.decode(latin1.encode(value));
    } on FormatException {
      return value;
    }
  }

  static String _hash(String value) {
    final normalized = _clean(value).replaceAll(RegExp(r'\s+'), '');
    var hash = 0;
    for (final byte in utf8.encode(normalized)) {
      hash = (hash * 131 + byte) % 2147483647;
    }
    return '$hash';
  }
}

class _ReferenceRoom {
  const _ReferenceRoom(this.id, this.name, this.area, this.exits);
  final String id;
  final String name;
  final String area;
  final Set<String> exits;
}

class _ReferenceIndex {
  const _ReferenceIndex.empty() : rooms = const [], byNameArea = const {};

  _ReferenceIndex(List<_ReferenceRoom> values)
    : rooms = List.unmodifiable(values),
      byNameArea = _index(values);

  final List<_ReferenceRoom> rooms;
  final Map<String, List<_ReferenceRoom>> byNameArea;

  static Map<String, List<_ReferenceRoom>> _index(List<_ReferenceRoom> values) {
    final result = <String, List<_ReferenceRoom>>{};
    for (final value in values) {
      (result.putIfAbsent(
        LuaGpsBridge._referenceKey(value.name, value.area),
        () => <_ReferenceRoom>[],
      )).add(value);
    }
    return {
      for (final entry in result.entries)
        entry.key: List.unmodifiable(entry.value),
    };
  }
}
