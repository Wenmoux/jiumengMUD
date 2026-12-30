/*
 * [INPUT]: jiumeng-gps/1~3 地图包、当前房间名称、描述与出口集合。
 * [OUTPUT]: V4 地图房间、路线、定位候选、导航命令和插件扩展数据。
 * [POS]: V2 GPS 的旧梦 V4 兼容核心。UI 只消费本文件投影出的节点与路线。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:collection';
import 'dart:convert';

class MudV4GpsRoom {
  const MudV4GpsRoom({
    required this.id,
    required this.name,
    this.area = '',
    this.x = 0,
    this.y = 0,
    this.floor = 0,
    this.status = 'manual',
    this.fingerprint = '',
    this.exits = const [],
    this.rides = const [],
    this.taskMarkers = const [],
    this.dynamicExits = const [],
    this.extensions = const {},
    this.raw = const [],
  });

  final String id;
  final String name;
  final String area;
  final int x;
  final int y;
  final int floor;
  final String status;
  final String fingerprint;
  final List<String> exits;
  final List<String> rides;
  final List<Object?> taskMarkers;
  final List<Object?> dynamicExits;
  final Map<String, Object?> extensions;
  final List<Object?> raw;

  bool get isMapOnly => status == 'map-only';
  bool get isObserved => status == 'observed' || status == 'verified';

  List<String> get tags => [
    if (area.isNotEmpty) area,
    if (status.isNotEmpty) status,
    if (taskMarkers.isNotEmpty) '任务',
    if (dynamicExits.isNotEmpty) '动态出口',
    ...extensions.keys.map((key) => '插件:$key'),
  ];
}

class MudV4GpsEdge {
  const MudV4GpsEdge({
    required this.id,
    required this.from,
    required this.to,
    required this.command,
    this.status = 'manual',
    this.condition = '',
    this.note = '',
    this.cost = 1,
    this.raw = const [],
  });

  final String id;
  final String from;
  final String to;
  final String command;
  final String status;
  final String condition;
  final String note;
  final num cost;
  final List<Object?> raw;

  bool get verified => status == 'observed' || status == 'verified';
  bool get ride => status == 'ride' || command.trim().isEmpty;
  bool get requiresConfirmation => condition.trim().isNotEmpty;
}

class MudV4GpsMap {
  const MudV4GpsMap({
    required this.worldKey,
    required this.version,
    required this.name,
    required this.region,
    required this.rooms,
    required this.edges,
    this.sectGuide = const {},
    this.tasks = const [],
    this.provenance = const {},
  });

  final String worldKey;
  final String version;
  final String name;
  final String region;
  final Map<String, MudV4GpsRoom> rooms;
  final Map<String, MudV4GpsEdge> edges;
  final Map<String, String> sectGuide;
  final List<Object?> tasks;
  final Map<String, Object?> provenance;

  static const _roomId = 0;
  static const _roomName = 1;
  static const _roomArea = 2;
  static const _roomX = 3;
  static const _roomY = 4;
  static const _roomFloor = 5;
  static const _roomStatus = 6;
  static const _roomFingerprint = 7;
  static const _roomExits = 8;
  static const _roomRides = 9;
  static const _roomTaskMarkers = 16;
  static const _roomDynamicExits = 17;
  static const _roomExtensions = 18;

  factory MudV4GpsMap.decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map) throw const FormatException('V4 地图根节点必须是对象');
    return MudV4GpsMap.fromJson(
      decoded.map((key, value) => MapEntry('$key', value)),
    );
  }

  factory MudV4GpsMap.fromJson(Map<String, Object?> root) {
    final format = '${root['format'] ?? ''}'.trim();
    if (format.isNotEmpty &&
        format != 'jiumeng-gps/1' &&
        format != 'jiumeng-gps/2' &&
        format != 'jiumeng-gps/3' &&
        format != 'jiumeng-map/1') {
      throw FormatException('不支持的 V4 地图格式：$format');
    }
    final world = _map(root['world']);
    final rawRooms = _list(root['rooms']);
    if (rawRooms.isEmpty) throw const FormatException('V4 地图没有房间');
    if (rawRooms.first is Map) {
      return _fromExpanded(root, world, rawRooms, format);
    }
    final ids = <String>[];
    final positions = <String, ({int x, int y, int floor})>{};
    final rows = <List<Object?>>[];
    for (final value in rawRooms) {
      final row = _row(value, 'V4 房间');
      if (row.length < 6) throw const FormatException('V4 房间字段不足');
      final id = _requiredText(_at(row, _roomId), 'V4 房间编号');
      if (ids.contains(id)) throw FormatException('V4 房间编号重复：$id');
      ids.add(id);
      final x = _integer(_at(row, _roomX), 'V4 房间横坐标');
      final y = _integer(_at(row, _roomY), 'V4 房间纵坐标');
      final floor = _integer(_at(row, _roomFloor), 'V4 房间楼层');
      positions[id] = (x: x, y: y, floor: floor);
      rows.add(row);
    }

    String roomId(Object? value, String field) {
      if (value is! int || value < 0 || value >= ids.length) {
        throw FormatException('$field 含无效房间索引');
      }
      return ids[value];
    }

    final rooms = <String, MudV4GpsRoom>{};
    for (final row in rows) {
      final id = _requiredText(_at(row, _roomId), 'V4 房间编号');
      final extensions = _map(_at(row, _roomExtensions));
      rooms[id] = MudV4GpsRoom(
        id: id,
        name: _requiredText(_at(row, _roomName), 'V4 房间名称'),
        area: _optionalText(_at(row, _roomArea)),
        x: positions[id]!.x,
        y: positions[id]!.y,
        floor: positions[id]!.floor,
        status: _optionalText(_at(row, _roomStatus), fallback: 'manual'),
        fingerprint: _optionalText(_at(row, _roomFingerprint)),
        exits: _strings(_at(row, _roomExits)),
        rides: [
          for (final item in _listOrEmpty(_at(row, _roomRides)))
            roomId(item, 'V4 乘车终点'),
        ],
        taskMarkers: List.unmodifiable(
          _listOrEmpty(_at(row, _roomTaskMarkers)),
        ),
        dynamicExits: List.unmodifiable(
          _listOrEmpty(_at(row, _roomDynamicExits)),
        ),
        extensions: Map.unmodifiable(extensions),
        raw: List.unmodifiable(row),
      );
    }

    final edges = <String, MudV4GpsEdge>{};
    for (final value in _list(root['edges'])) {
      final row = _row(value, 'V4 路线');
      if (row.length < 4) throw const FormatException('V4 路线字段不足');
      final id = _requiredText(_at(row, 0), 'V4 路线编号');
      if (edges.containsKey(id)) throw FormatException('V4 路线编号重复：$id');
      final from = _indexRoom(_at(row, 1), roomId, 'V4 路线起点');
      final to = _indexRoom(_at(row, 2), roomId, 'V4 路线终点');
      final command = _requiredText(_at(row, 3), 'V4 路线命令');
      final status = _optionalText(_at(row, 4), fallback: 'manual');
      final condition = _optionalText(_at(row, 5));
      final note = _optionalText(_at(row, 6));
      final cost = _number(_at(row, 7), fallback: 1);
      edges[id] = MudV4GpsEdge(
        id: id,
        from: from,
        to: to,
        command: command,
        status: status,
        condition: condition,
        note: note,
        cost: cost,
        raw: List.unmodifiable(row),
      );
    }

    final rawWorldName = _optionalText(world['name']);
    final rawRegion = _optionalText(world['region']);
    return MudV4GpsMap(
      worldKey: _requiredText(world['key'], 'V4 世界编号'),
      version: _requiredText(world['datasetVersion'], 'V4 地图版本'),
      name: rawWorldName.isEmpty ? format : rawWorldName,
      region: rawRegion,
      rooms: UnmodifiableMapView(rooms),
      edges: UnmodifiableMapView(edges),
      sectGuide: UnmodifiableMapView({
        for (final entry in _map(root['sectGuide']).entries)
          entry.key: entry.value.toString(),
      }),
      tasks: List.unmodifiable(_list(root['tasks'])),
      provenance: UnmodifiableMapView(_map(root['provenance'])),
    );
  }

  static MudV4GpsMap _fromExpanded(
    Map<String, Object?> root,
    Map<String, Object?> world,
    List<Object?> rawRooms,
    String format,
  ) {
    final rooms = <String, MudV4GpsRoom>{};
    for (final value in rawRooms) {
      final item = _map(value);
      final id = _requiredText(item['id'], 'V4 房间编号');
      if (rooms.containsKey(id)) throw FormatException('V4 房间编号重复：$id');
      rooms[id] = MudV4GpsRoom(
        id: id,
        name: _requiredText(item['name'] ?? item['title'], 'V4 房间名称'),
        area: _optionalText(item['area']),
        x: _integer(item['x'] ?? 0, 'V4 房间横坐标'),
        y: _integer(item['y'] ?? 0, 'V4 房间纵坐标'),
        floor: _integer(item['floor'] ?? 0, 'V4 房间楼层'),
        status: _optionalText(item['status'], fallback: 'manual'),
        fingerprint: _optionalText(
          item['descriptionFingerprint'] ?? item['fingerprint'],
        ),
        exits: _strings(item['exits']),
        rides: _strings(item['rides']),
        taskMarkers: List.unmodifiable(_list(item['taskMarkers'])),
        dynamicExits: List.unmodifiable(_list(item['dynamicExits'])),
        extensions: Map.unmodifiable(_map(item['extensions'])),
        raw: List.unmodifiable(item.entries.map((entry) => entry.value)),
      );
    }
    final edges = <String, MudV4GpsEdge>{};
    for (final value in _list(root['edges'])) {
      final item = _map(value);
      final id = _requiredText(item['id'], 'V4 路线编号');
      if (edges.containsKey(id)) throw FormatException('V4 路线编号重复：$id');
      edges[id] = MudV4GpsEdge(
        id: id,
        from: _requiredText(item['from'], 'V4 路线起点'),
        to: _requiredText(item['to'], 'V4 路线终点'),
        command: _requiredText(item['command'], 'V4 路线命令'),
        status: _optionalText(item['status'], fallback: 'manual'),
        condition: _optionalText(item['condition']),
        note: _optionalText(item['note']),
        cost: _number(item['cost']),
        raw: List.unmodifiable(item.entries.map((entry) => entry.value)),
      );
    }
    final rawWorldName = _optionalText(world['name']);
    return MudV4GpsMap(
      worldKey: _requiredText(world['key'], 'V4 世界编号'),
      version: _optionalText(world['datasetVersion'], fallback: format),
      name: rawWorldName.isEmpty ? format : rawWorldName,
      region: _optionalText(world['region']),
      rooms: UnmodifiableMapView(rooms),
      edges: UnmodifiableMapView(edges),
      sectGuide: UnmodifiableMapView({
        for (final entry in _map(root['sectGuide']).entries)
          entry.key: entry.value.toString(),
      }),
      tasks: List.unmodifiable(_list(root['tasks'])),
      provenance: UnmodifiableMapView(_map(root['provenance'])),
    );
  }

  MudV4GpsRoom? locate({
    required String name,
    String area = '',
    String description = '',
    Iterable<String> exits = const [],
  }) {
    final targetName = _fold(name);
    if (targetName.isEmpty) return null;
    final targetArea = _fold(area);
    final targetDescription = _fold(description);
    final targetExits = exits
        .map(_canonical)
        .where((item) => item.isNotEmpty)
        .toSet();
    final ranked = <({MudV4GpsRoom room, int score})>[];
    for (final room in rooms.values) {
      if (_fold(room.name) != targetName || room.isMapOnly) continue;
      var score = 100;
      if (targetArea.isNotEmpty && room.area.isNotEmpty) {
        if (_fold(room.area) == targetArea) {
          score += 30;
        } else {
          score -= 30;
        }
      }
      final fingerprint = room.fingerprint
          .split('|')
          .map(_fold)
          .where((item) => item.isNotEmpty);
      for (final part in fingerprint) {
        if (targetDescription.contains(part)) score += part.length.clamp(1, 20);
      }
      final knownExits = room.exits.map(_canonical).toSet();
      if (targetExits.isNotEmpty && knownExits.isNotEmpty) {
        score += targetExits.intersection(knownExits).length * 8;
        score -= (knownExits.length - targetExits.length).abs() * 3;
      }
      ranked.add((room: room, score: score));
    }
    if (ranked.isEmpty) return null;
    ranked.sort((a, b) => b.score.compareTo(a.score));
    return ranked.first.room;
  }

  Map<String, MudGpsNodeData> nodes() {
    final exits = <String, Map<String, String>>{};
    for (final room in rooms.values) {
      exits[room.id] = {
        for (final command in room.exits) _canonical(command): '',
      };
    }
    for (final edge in edges.values) {
      if (!rooms.containsKey(edge.from) || !rooms.containsKey(edge.to)) {
        continue;
      }
      if (edge.command.trim().isEmpty) continue;
      exits[edge.from]![_canonical(edge.command)] = edge.to;
    }
    return {
      for (final room in rooms.values)
        room.id: MudGpsNodeData(
          id: room.id,
          name: room.name,
          area: room.area.isEmpty ? region : room.area,
          exits: Map.unmodifiable(exits[room.id]!),
          x: room.x,
          y: room.y,
          tags: room.tags,
        ),
    };
  }

  List<MudV4GpsEdge>? route(
    String from,
    String to, {
    bool includeMapOnly = false,
  }) {
    if (!rooms.containsKey(from) || !rooms.containsKey(to)) return null;
    if (from == to) return const [];
    final adjacency = <String, List<MudV4GpsEdge>>{};
    for (final edge in edges.values) {
      if (!includeMapOnly && !edge.verified) continue;
      if (edge.ride || edge.command.trim().isEmpty) continue;
      if (edge.condition.trim().isNotEmpty) continue;
      adjacency.putIfAbsent(edge.from, () => []).add(edge);
    }
    final queue = Queue<String>()..add(from);
    final previous = <String, MudV4GpsEdge>{};
    final visited = <String>{from};
    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      for (final edge in adjacency[current] ?? const <MudV4GpsEdge>[]) {
        if (!visited.add(edge.to)) continue;
        previous[edge.to] = edge;
        if (edge.to == to) return _trace(from, to, previous);
        queue.add(edge.to);
      }
    }
    return null;
  }

  List<String>? routeCommands(String from, String to) {
    final path = route(from, to);
    if (path == null) return null;
    return [for (final edge in path) edge.command];
  }

  static List<MudV4GpsEdge> _trace(
    String from,
    String to,
    Map<String, MudV4GpsEdge> previous,
  ) {
    final result = <MudV4GpsEdge>[];
    var current = to;
    while (current != from) {
      final edge = previous[current];
      if (edge == null) return const [];
      result.add(edge);
      current = edge.from;
    }
    return result.reversed.toList(growable: false);
  }

  static String _fold(String value) =>
      value.replaceAll(RegExp(r'\s+'), '').toLowerCase();

  static String _canonical(String value) {
    return switch (value.trim().toLowerCase()) {
      'n' || '北' => 'north',
      's' || '南' => 'south',
      'e' || '东' => 'east',
      'w' || '西' => 'west',
      'ne' || '东北' => 'northeast',
      'nw' || '西北' => 'northwest',
      'se' || '东南' => 'southeast',
      'sw' || '西南' => 'southwest',
      'u' || '上' => 'up',
      'd' || '下' => 'down',
      'in' || '入' => 'in',
      'out' || '出' => 'out',
      _ => value.trim().toLowerCase(),
    };
  }

  static Map<String, Object?> _map(Object? value) {
    if (value is! Map) return const {};
    return {for (final entry in value.entries) '${entry.key}': entry.value};
  }

  static List<Object?> _list(Object? value) =>
      value is List ? List<Object?>.from(value) : const [];

  static List<Object?> _row(Object? value, String field) {
    if (value is! List) throw FormatException('$field必须是数组');
    return List<Object?>.from(value);
  }

  static List<Object?> _listOrEmpty(Object? value) =>
      value is List ? List<Object?>.from(value) : const [];

  static Object? _at(List<Object?> row, int index) =>
      index < row.length ? row[index] : null;

  static String _requiredText(Object? value, String field) {
    final text = '$value'.trim();
    if (value == null || text.isEmpty) throw FormatException('$field不能为空');
    return text;
  }

  static String _optionalText(Object? value, {String fallback = ''}) {
    if (value == null) return fallback;
    final text = '$value'.trim();
    return text.isEmpty ? fallback : text;
  }

  static int _integer(Object? value, String field) {
    if (value is int) return value;
    final parsed = int.tryParse('$value');
    if (parsed == null) throw FormatException('$field必须是整数');
    return parsed;
  }

  static num _number(Object? value, {num fallback = 1}) {
    if (value is num) return value;
    return num.tryParse('$value') ?? fallback;
  }

  static List<String> _strings(Object? value) {
    if (value is! List) return const [];
    return [
      for (final item in value)
        if ('$item'.trim().isNotEmpty) '$item'.trim(),
    ];
  }

  static String _indexRoom(
    Object? value,
    String Function(Object?, String) roomId,
    String field,
  ) => roomId(value, field);
}

class MudGpsNodeData {
  const MudGpsNodeData({
    required this.id,
    required this.name,
    required this.area,
    required this.exits,
    required this.x,
    required this.y,
    required this.tags,
  });

  final String id;
  final String name;
  final String area;
  final Map<String, String> exits;
  final int x;
  final int y;
  final List<String> tags;
}
