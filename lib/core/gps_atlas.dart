// [INPUT]: 地图包、玩家标注、房间观测、共享可见文本和方向词表。
// [OUTPUT]: GpsMapDocument 地图包解析、GpsAtlas 快照、地点检索、实测边合并、条件边隔离、描述指纹与来路定位、步行与换乘。
// [POS]: 会话与工作台共用地图模型。包读写委托 gps_atlas_json 和 gps_atlas_details。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:collection';
import 'dart:convert';
import 'dart:math' show sqrt;

import 'models.dart' show visibleText;
import 'script_directions.dart';

part 'gps_atlas_json.dart';
part 'gps_atlas_details.dart';

enum GpsKind { room, person, item, marker, transport, shop, sect, task }

enum GpsFacility {
  station('驿', '驿站', GpsKind.transport),
  ferry('渡', '渡口', GpsKind.transport),
  shop('店', '商店', GpsKind.shop),
  sect('派', '门派', GpsKind.sect);

  const GpsFacility(this.symbol, this.label, this.kind);
  final String symbol;
  final String label;
  final GpsKind kind;
}

class GpsHit {
  const GpsHit(this.room, this.kind, this.title, this.detail);

  final GpsRoom room;
  final GpsKind kind;
  final String title;
  final String detail;
}

class GpsInteraction {
  const GpsInteraction({
    required this.target,
    required this.status,
    required this.description,
    this.conditions = const [],
    this.metadata = const {},
  });

  final String target;
  final String status;
  final String description;
  final List<String> conditions;
  final Map<String, Object?> metadata;

  String get detail => [
    description,
    if (conditions.isNotEmpty) '条件：${conditions.join('；')}',
    for (final entry in metadata.entries)
      '${entry.key}：${entry.value is String ? entry.value : jsonEncode(entry.value)}',
  ].where((part) => part.isNotEmpty).join(' · ');
}

class GpsHazard {
  const GpsHazard({
    required this.severity,
    required this.type,
    required this.description,
  });

  final String severity;
  final String type;
  final String description;

  String get detail => [
    severity,
    type,
    description,
  ].where((part) => part.isNotEmpty).join(' · ');
}

class GpsResearchReference {
  const GpsResearchReference({
    this.index,
    required this.name,
    this.status = '',
    this.evidence = '',
  });

  final int? index;
  final String name;
  final String status;
  final String evidence;

  String get label => index == null ? name : '$index $name';
}

class GpsTaskMarker {
  const GpsTaskMarker({required this.id, required this.name, this.note = ''});

  final String id;
  final String name;
  final String note;
}

class GpsTask {
  const GpsTask({
    required this.id,
    required this.name,
    this.index,
    this.status = '',
    this.detail = '',
    this.executionClass = '',
    this.combatRequired,
    this.candidates = const [],
    this.sourcePaths = const [],
    this.targetNpcs = const [],
    this.commands = const [],
  });

  final String id;
  final String name;
  final int? index;
  final String status;
  final String detail;
  final String executionClass;
  final bool? combatRequired;
  final List<(String id, String name, String area, String status)> candidates;
  final List<String> sourcePaths;
  final List<String> targetNpcs;
  final List<String> commands;
}

class GpsEntry {
  const GpsEntry({required this.name, this.id = '', String detail = ''})
    : _detail = detail,
      _extra = const {},
      goods = const [];

  const GpsEntry._(this.name, this.id, this._detail, this._extra, this.goods);

  factory GpsEntry.product({
    required String id,
    required String name,
    required String price,
    required String stock,
  }) => _entry({
    'id': id,
    'name': name,
    'price': price,
    if (stock.trim().isNotEmpty) 'stock': stock,
  });

  final String name;
  final String id;
  final String _detail;
  final _Json _extra;
  final List<GpsEntry> goods;

  bool get isDriver => name.endsWith('车夫') || keywords.contains('驿站');
  bool get isBoatman => name.endsWith('船夫') || name.endsWith('船公');

  String get detail => [
    if (_detail.isNotEmpty) _detail,
    if (_extra['level'] is int) 'Lv.${_extra['level']}',
    if ((_extra['price'] as String?)?.trim().isNotEmpty ?? false)
      _extra['price'],
    if ((_extra['stock'] as String?)?.trim().isNotEmpty ?? false)
      '库存${_extra['stock']}',
  ].join(' · ');

  GpsEntry withGoods(List<GpsEntry> items) {
    if (items.length > _maxObjects) {
      throw const FormatException('货单超过 $_maxObjects 项');
    }
    final merchant = _writeEntry(this)..remove('shopStatus');
    merchant['shop'] = {
      'status': 'observed',
      'items': items.map(_writeEntry).toList(),
    };
    return _entry(merchant, person: true);
  }

  List<String> get keywords =>
      (_extra['keywords'] as List?)?.cast<String>() ?? const [];

  GpsEntry _supplementPerson(GpsEntry incoming) {
    final merged = {..._writeEntry(incoming), ..._writeEntry(this)};
    final terms = {...keywords, ...incoming.keywords};
    if (terms.isNotEmpty) merged['keywords'] = terms.toList();
    if (incoming.goods.isNotEmpty) {
      final products = _supplementEntries(goods, incoming.goods);
      merged.remove('shopStatus');
      merged['shop'] = {
        ...incoming._extra['shop'] as _Json,
        ...?_extra['shop'] as _Json?,
        'items': products.map(_writeEntry).toList(),
      };
    }
    return _entry(merged, person: true);
  }

  GpsEntry copyWith({String? name, String? id, String? detail}) => GpsEntry._(
    name ?? this.name,
    id ?? this.id,
    detail == null || detail == this.detail ? _detail : detail,
    _extra,
    goods,
  );
}

List<GpsEntry> _supplementEntries(
  List<GpsEntry> local,
  List<GpsEntry> incoming, {
  bool people = false,
}) {
  if (incoming.isEmpty) return local;
  final entries = [...local];
  for (final entry in incoming) {
    final index = entries.indexWhere(
      (known) => entry.id.isEmpty || known.id.isEmpty
          ? known.name == entry.name
          : known.id == entry.id,
    );
    if (index < 0) {
      entries.add(entry);
    } else if (people && entries[index].name == entry.name) {
      entries[index] = entries[index]._supplementPerson(entry);
    }
  }
  return entries;
}

List<GpsTaskMarker> _mergeTaskMarkers(
  List<GpsTaskMarker> local,
  List<GpsTaskMarker> incoming,
) {
  final merged = [...local];
  final indexes = {for (final (i, marker) in merged.indexed) marker.id: i};
  for (final marker in incoming) {
    final index = indexes[marker.id];
    if (index == null) {
      indexes[marker.id] = merged.length;
      merged.add(marker);
    } else if (merged[index].name != marker.name) {
      throw FormatException('任务标注编号冲突：${marker.id}');
    } else if (merged[index].note.isEmpty && marker.note.isNotEmpty) {
      merged[index] = marker;
    }
  }
  return List.unmodifiable(merged);
}

class GpsRoom {
  static const maxSectLength = 64;

  GpsRoom({
    required this.id,
    required this.name,
    this.area = '',
    this.fingerprint = '',
    Set<String>? exits,
    List<String> rides = const [],
    List<GpsEntry> people = const [],
    List<GpsEntry> items = const [],
    this.note = '',
    this.hazard,
    List<GpsInteraction> interactions = const [],
    List<GpsTaskMarker> taskMarkers = const [],
    List<GpsResearchReference> researchRefs = const [],
    List<String> sameNameSource = const [],
    List<Map<String, dynamic>> dynamicExits = const [],
    Map<String, dynamic> legacyMap = const {},
    Map<String, dynamic> extensions = const {},
    String sect = '',
    this.x = 0,
    this.y = 0,
    this.floor = 0,
    this.status = '',
  }) : sect = sect.trim(),
       exits = exits == null ? null : Set.unmodifiable(exits),
       rides = List.unmodifiable(rides),
       people = List.unmodifiable(people),
       items = List.unmodifiable(items),
       interactions = List.unmodifiable(interactions),
       taskMarkers = List.unmodifiable(taskMarkers),
       researchRefs = List.unmodifiable(researchRefs),
       sameNameSource = List.unmodifiable(sameNameSource),
       dynamicExits = List.unmodifiable(
         dynamicExits.map((exit) => Map<String, dynamic>.unmodifiable(exit)),
       ),
       legacyMap = Map<String, dynamic>.unmodifiable(legacyMap),
       extensions = Map<String, dynamic>.unmodifiable(extensions);

  final String id;
  final String name;
  final String area;
  final String fingerprint;
  final Set<String>? exits;
  final List<String> rides;
  final List<GpsEntry> people;
  final List<GpsEntry> items;
  final String note;
  final GpsHazard? hazard;
  final List<GpsInteraction> interactions;
  final List<GpsTaskMarker> taskMarkers;
  final List<GpsResearchReference> researchRefs;
  final List<String> sameNameSource;
  final List<Map<String, dynamic>> dynamicExits;
  final Map<String, dynamic> legacyMap;
  final Map<String, dynamic> extensions;
  final String sect;
  final int x;
  final int y;
  final int floor;
  final String status;

  late final List<GpsFacility> facilities = List.unmodifiable([
    if (sect.isNotEmpty) GpsFacility.sect,
    if (name.endsWith('驿站') ||
        name.endsWith('驿') ||
        people.any((person) => person.isDriver))
      GpsFacility.station,
    if (name.endsWith('渡口') ||
        name.endsWith('码头') ||
        people.any((person) => person.isBoatman))
      GpsFacility.ferry,
    if (people.any((person) => person.goods.isNotEmpty)) GpsFacility.shop,
  ]);

  bool _samePlace(GpsRoom other) =>
      id == other.id && name == other.name && area == other.area;

  GpsRoom _withoutRidesTo(Set<String> removed) {
    if (!rides.any(removed.contains)) return this;
    return copyWith(rides: rides.where((id) => !removed.contains(id)).toList());
  }

  GpsRoom supplement(GpsRoom incoming) {
    if (!_samePlace(incoming)) return this;
    return copyWith(
      rides: {...rides, ...incoming.rides}.toList(),
      people: _supplementEntries(people, incoming.people, people: true),
      items: _supplementEntries(items, incoming.items),
      note: note.isEmpty ? incoming.note : note,
      hazard: hazard ?? incoming.hazard,
      interactions: interactions.isEmpty ? incoming.interactions : interactions,
      taskMarkers: _mergeTaskMarkers(taskMarkers, incoming.taskMarkers),
      researchRefs: researchRefs.isEmpty ? incoming.researchRefs : researchRefs,
      sameNameSource: sameNameSource.isEmpty
          ? incoming.sameNameSource
          : sameNameSource,
      dynamicExits: dynamicExits.isEmpty ? incoming.dynamicExits : dynamicExits,
      legacyMap: legacyMap.isEmpty ? incoming.legacyMap : legacyMap,
      extensions: {...incoming.extensions, ...extensions},
      sect: sect.isEmpty ? incoming.sect : sect,
    );
  }

  GpsRoom copyWith({
    String? id,
    String? name,
    String? area,
    String? fingerprint,
    Set<String>? exits,
    bool clearExits = false,
    List<String>? rides,
    List<GpsEntry>? people,
    List<GpsEntry>? items,
    String? note,
    GpsHazard? hazard,
    List<GpsInteraction>? interactions,
    List<GpsTaskMarker>? taskMarkers,
    List<GpsResearchReference>? researchRefs,
    List<String>? sameNameSource,
    List<Map<String, dynamic>>? dynamicExits,
    Map<String, dynamic>? legacyMap,
    Map<String, dynamic>? extensions,
    String? sect,
    int? x,
    int? y,
    int? floor,
    String? status,
  }) => GpsRoom(
    id: id ?? this.id,
    name: name ?? this.name,
    area: area ?? this.area,
    fingerprint: fingerprint ?? this.fingerprint,
    exits: clearExits ? null : exits ?? this.exits,
    rides: rides ?? this.rides,
    people: people ?? this.people,
    items: items ?? this.items,
    note: note ?? this.note,
    hazard: hazard ?? this.hazard,
    interactions: interactions ?? this.interactions,
    taskMarkers: taskMarkers ?? this.taskMarkers,
    researchRefs: researchRefs ?? this.researchRefs,
    sameNameSource: sameNameSource ?? this.sameNameSource,
    dynamicExits: dynamicExits ?? this.dynamicExits,
    legacyMap: legacyMap ?? this.legacyMap,
    extensions: extensions ?? this.extensions,
    sect: sect ?? this.sect,
    x: x ?? this.x,
    y: y ?? this.y,
    floor: floor ?? this.floor,
    status: status ?? this.status,
  );
}

class GpsEdge {
  const GpsEdge({
    required this.id,
    required this.from,
    required this.to,
    required this.command,
    this.status = 'manual',
    this.cost = 1,
    this.condition = '',
    this.legacyCommand = '',
    this.sourceId = '',
    this.note = '',
  });

  final String id;
  final String from;
  final String to;
  final String command;
  final String status;
  final num cost;
  final String condition;
  final String legacyCommand;
  final String sourceId;
  final String note;

  bool get verified => status == 'observed' || status == 'verified';
  bool get isRide => status == 'ride';

  static bool isDirection(String command) =>
      command == 'in' ||
      command == 'down' ||
      scriptOpposites.containsKey(command);

  bool get requiresManualConfirmation =>
      status != 'disabled' && condition.isNotEmpty;

  bool needsConfirmationAt(GpsRoom origin) =>
      requiresManualConfirmation ||
      status == 'map-only' && _missingExit(origin);

  bool _missingExit(GpsRoom room) =>
      room.exits != null &&
      !isSpecial(command) &&
      !room.exits!.map(canonical).contains(canonical(command));

  static final specialCommand = RegExp(
    r'^(?:climb tree|climb up|climb down|swing (?:north|south|east|west)|charge|ride)$',
  );
  static bool isSpecial(String command) => specialCommand.hasMatch(command);
  static bool isCommand(String command) =>
      isDirection(command) || isSpecial(command);
  static String canonical(String command) =>
      scriptDirections[command] ?? command;

  static bool isSlope(String command) {
    final direction = canonical(command);
    return isDirection(direction) &&
        direction != 'up' &&
        direction != 'down' &&
        (direction.endsWith('up') || direction.endsWith('down'));
  }

  GpsEdge copyWith({
    String? id,
    String? from,
    String? to,
    String? command,
    String? status,
    num? cost,
    String? condition,
    String? legacyCommand,
    String? sourceId,
    String? note,
  }) => GpsEdge(
    id: id ?? this.id,
    from: from ?? this.from,
    to: to ?? this.to,
    command: command ?? this.command,
    status: status ?? this.status,
    cost: cost ?? this.cost,
    condition: condition ?? this.condition,
    legacyCommand: legacyCommand ?? this.legacyCommand,
    sourceId: sourceId ?? this.sourceId,
    note: note ?? this.note,
  );
}

final _space = RegExp(r'[\s\x00-\x1f\x7f-\x9f]+');
String _fold(String text) =>
    visibleText(text).replaceAll(_space, '').toLowerCase();

class GpsAtlas {
  factory GpsAtlas({
    required String worldKey,
    String version = 'local',
    Iterable<GpsRoom> rooms = const [],
    Iterable<GpsEdge> edges = const [],
    Map<String, String> sectGuide = const {},
  }) => GpsAtlas._(
    worldKey,
    version,
    rooms,
    edges,
    _readSectGuide(sectGuide),
    const {},
  );

  GpsAtlas._(
    this.worldKey,
    this.version,
    Iterable<GpsRoom> places,
    Iterable<GpsEdge> links,
    this.sectGuide,
    this._metadata,
  ) : rooms = _index(places, (room) => room.id, maxRooms, '房间'),
      edges = _index(links, (edge) => edge.id, maxEdges, '路线') {
    _validateAtlas(this);
  }

  factory GpsAtlas.decode(String source) =>
      GpsMapDocument.decode(source).toAtlas();
  String encode() => _encodeAtlas(this);

  static const maxBytes = 8 * 1024 * 1024;
  static const maxRooms = 20000;
  static const maxEdges = 80000;
  final String worldKey;
  final String version;
  final Map<String, GpsRoom> rooms;
  final Map<String, GpsEdge> edges;
  final Map<String, String> sectGuide;
  final _Json _metadata;

  GpsAtlas copyWith({
    String? worldKey,
    String? version,
    Iterable<GpsRoom>? rooms,
    Iterable<GpsEdge>? edges,
    Map<String, String>? sectGuide,
  }) => GpsAtlas._(
    worldKey ?? this.worldKey,
    version ?? this.version,
    rooms ?? this.rooms.values,
    edges ?? this.edges.values,
    sectGuide == null ? this.sectGuide : _readSectGuide(sectGuide),
    _metadata,
  );

  GpsAtlas merge(GpsAtlas incoming) {
    final conflicts = <String>{};
    for (final room in incoming.rooms.values) {
      final local = rooms[room.id];
      if (local != null && !local._samePlace(room)) conflicts.add(room.id);
    }
    final merged = {...rooms};
    for (final room in incoming.rooms.values) {
      if (conflicts.contains(room.id)) continue;
      final update = room._withoutRidesTo(conflicts);
      merged[room.id] = rooms[room.id]?.supplement(update) ?? update;
    }
    return incoming.copyWith(
      worldKey: worldKey,
      rooms: _separateOverlaps(merged.values.toList()),
      sectGuide: {...incoming.sectGuide, ...sectGuide},
      edges: {
        for (final edge in incoming.edges.values)
          if (!conflicts.contains(edge.from) && !conflicts.contains(edge.to))
            edge.id: edge,
        for (final edge in edges.values)
          edge.id:
              edge.status == 'map-only' &&
                  !edge.requiresManualConfirmation &&
                  (incoming.edges[edge.id]?.requiresManualConfirmation ==
                          true ||
                      incoming.edges[edge.id]?.verified == true &&
                          !edge.needsConfirmationAt(rooms[edge.from]!)) &&
                  incoming.edges[edge.id]!.from == edge.from &&
                  incoming.edges[edge.id]!.to == edge.to &&
                  GpsEdge.canonical(incoming.edges[edge.id]!.command) ==
                      GpsEdge.canonical(edge.command) &&
                  !conflicts.contains(edge.from) &&
                  !conflicts.contains(edge.to)
              ? incoming.edges[edge.id]!
              : edge,
      }.values,
    );
  }

  GpsAtlas withoutRoom(String id) {
    final removed = {id};
    return copyWith(
      rooms: rooms.values
          .where((room) => room.id != id)
          .map((room) => room._withoutRidesTo(removed)),
      edges: edges.values.where((edge) => edge.from != id && edge.to != id),
    );
  }

  late final _byName = _groupRooms();

  Map<String, List<GpsRoom>> _groupRooms() {
    final groups = <String, List<GpsRoom>>{};
    for (final room in rooms.values) {
      (groups[_fold(room.name)] ??= []).add(room);
    }
    return groups;
  }

  List<GpsRoom> candidates({
    required String name,
    required String description,
    required Set<String> exits,
    String area = '',
  }) {
    final body = _fold(description);
    final region = _fold(area);
    final directions = exits.map(GpsEdge.canonical).toSet();
    final matches = <GpsRoom>[];
    final unassigned = <GpsRoom>[];
    for (final room in _byName[_fold(name)] ?? const <GpsRoom>[]) {
      if (room.status == 'map-only') continue;
      if (region.isNotEmpty &&
          room.area.isNotEmpty &&
          _fold(room.area) != region)
        continue;
      final known = room.exits?.map(GpsEdge.canonical).toSet();
      if (known != null &&
          (known.length != directions.length || !directions.containsAll(known)))
        continue;
      if (room.fingerprint.isNotEmpty &&
          !room.fingerprint.split('|').map(_fold).every(body.contains))
        continue;
      if (region.isNotEmpty && room.area.isEmpty) {
        unassigned.add(room);
      } else {
        matches.add(room);
      }
    }
    final candidates = matches.isEmpty ? unassigned : matches;
    if (candidates.length < 2) return candidates;
    int specificity(GpsRoom room) => room.fingerprint
        .split('|')
        .map(_fold)
        .fold(0, (total, part) => total + part.length);

    final strongest = candidates
        .map(specificity)
        .reduce((a, b) => a > b ? a : b);
    if (strongest == 0) return candidates;
    return candidates.where((room) => specificity(room) == strongest).toList();
  }

  /// 图示候选仅供实采升级，不参与当前位置辨位。
  List<GpsRoom> referenceCandidates({
    required String name,
    required String area,
  }) {
    final region = _fold(area);
    return [
      for (final room in _byName[_fold(name)] ?? const <GpsRoom>[])
        if (room.status == 'map-only' && _fold(room.area) == region) room,
    ];
  }

  late final _links = _adjacency();

  Map<String, List<GpsEdge>> _adjacency() {
    final choices = <(String, String), List<GpsEdge>>{};
    final observed = {
      for (final edge in edges.values)
        if (edge.verified) (edge.from, GpsEdge.canonical(edge.command)),
    };
    for (final edge in edges.values) {
      if (edge.status == 'disabled') continue;
      if (edge.command == 'ride') continue;
      final key = (edge.from, GpsEdge.canonical(edge.command));
      if (edge.status == 'map-only' && observed.contains(key)) continue;
      final origin = rooms[edge.from]!;
      if (edge.verified && edge._missingExit(origin)) continue;
      final step = edge.condition.isEmpty && edge.needsConfirmationAt(origin)
          ? edge.copyWith(condition: '当前地点未记录该出口')
          : edge;
      final group = choices.putIfAbsent(key, () => []);
      if (!group.any((current) => current.to == step.to)) group.add(step);
    }
    final outgoing = <String, List<GpsEdge>>{};
    for (final group in choices.values) {
      final verified = group.where((edge) => edge.verified).toList();
      final candidates = verified.isEmpty
          ? group
          : verified.length == 1
          ? verified
          : const <GpsEdge>[];
      for (final edge in candidates) {
        (outgoing[edge.from] ??= []).add(edge);
      }
    }
    return outgoing;
  }

  String? arrival(String from, String command) {
    final direction = GpsEdge.canonical(command);
    if (direction == 'ride') {
      final landings = edges.values
          .where(
            (edge) =>
                edge.from == from &&
                edge.verified &&
                GpsEdge.canonical(edge.command) == direction,
          )
          .map((edge) => edge.to)
          .toSet();
      return landings.length == 1 ? landings.single : null;
    }
    for (final edge in _links[from] ?? const <GpsEdge>[]) {
      if (edge.verified && GpsEdge.canonical(edge.command) == direction) {
        return edge.to;
      }
    }
    return null;
  }

  /// 在所有可能位置上选择共同可往返的方向，允许连续穿过同名路段。
  ({String command, Set<String> landings})? probe(
    List<GpsRoom> origins,
    Set<String> exits,
    String target, {
    Set<String> visited = const {},
    bool useRides = true,
  }) {
    if (origins.length < 2 || !rooms.containsKey(target)) return null;
    final directions = exits.map(GpsEdge.canonical).toList();
    final distances = <String, int?>{};
    ({String command, Set<String> landings})? best;
    int? fewest;
    int? shortest;
    // 同距离时固定方向顺序，避免出口回显顺序改变按钮。
    for (final direction in directions.toSet().toList()..sort()) {
      final back = scriptOpposites[direction];
      if (back == null ||
          const {'enter', 'out', 'up', 'down'}.contains(direction) ||
          directions.where((d) => d == direction).length != 1) {
        continue;
      }
      final landings = <String>{};
      var total = 0;
      for (final origin in origins) {
        final next = rooms[arrival(origin.id, direction)];
        if (next == null ||
            next.id == origin.id ||
            next.area != origin.area ||
            (next.floor != origin.floor && !GpsEdge.isSlope(direction)) ||
            next.exits == null ||
            !next.exits!.map(GpsEdge.canonical).contains(back) ||
            arrival(next.id, back) != origin.id) {
          break;
        }
        final distance = distances.putIfAbsent(
          next.id,
          () => itinerary(next.id, target, useRides: useRides)?.length,
        );
        if (distance == null) break;
        total += distance;
        landings.add(next.id);
      }
      if (landings.length != origins.length ||
          visited.contains(probeKey(landings)))
        continue;
      // 优先选下一步能区分更多位置的路口，同分再比较剩余路程。
      var worst = 0;
      for (final id in landings) {
        final next = rooms[id]!;
        final count = candidates(
          name: next.name,
          area: next.area,
          description: next.fingerprint,
          exits: next.exits!,
        ).where((room) => landings.contains(room.id)).length;
        if (count > worst) worst = count;
      }
      if (fewest == null ||
          worst < fewest ||
          worst == fewest && total <= shortest!) {
        fewest = worst;
        shortest = total;
        best = (command: direction, landings: Set.unmodifiable(landings));
      }
    }
    return best;
  }

  static String probeKey(Iterable<String> ids) =>
      jsonEncode(ids.toList()..sort());

  List<GpsEdge>? route(String from, String to, {bool preview = false}) {
    if (!rooms.containsKey(from) || !rooms.containsKey(to)) return null;
    if (from == to) return const [];
    final pending = Queue<String>()..add(from);
    final previous = <String, GpsEdge>{};
    while (pending.isNotEmpty) {
      final here = pending.removeFirst();
      for (final edge in _links[here] ?? const <GpsEdge>[]) {
        if ((!preview && !edge.verified) ||
            edge.to == from ||
            previous.containsKey(edge.to))
          continue;
        previous[edge.to] = edge;
        if (edge.to == to) return _trace(from, to, previous);
        pending.addLast(edge.to);
      }
    }
    return null;
  }

  List<GpsEdge> _trace(String from, String to, Map<String, GpsEdge> previous) {
    final steps = <GpsEdge>[];
    while (to != from) {
      final edge = previous[to]!;
      steps.add(edge);
      to = edge.from;
    }
    return List.unmodifiable(steps.reversed);
  }

  Iterable<GpsEdge> _legs(String here) sync* {
    for (final edge in _links[here] ?? const <GpsEdge>[]) {
      if (edge.verified) yield edge;
    }
    for (final destination in rooms[here]!.rides) {
      yield GpsEdge(
        id: 'ride:${jsonEncode([here, destination])}',
        from: here,
        to: destination,
        command: '',
        status: 'ride',
      );
    }
  }

  /// 同区域优先步行。跨区域按总步数选路，同步数时减少乘车。
  List<GpsEdge>? itinerary(String from, String to, {bool useRides = true}) {
    if (!rooms.containsKey(from) || !rooms.containsKey(to)) return null;
    final walk = route(from, to);
    if (!useRides ||
        walk != null && rooms[from]!.area == rooms[to]!.area ||
        !rooms.values.any((room) => room.rides.isNotEmpty)) {
      return walk;
    }
    final best = {from: 0};
    final previous = <String, GpsEdge>{};
    final pending = SplayTreeMap<int, Queue<String>>();
    pending[0] = Queue<String>()..add(from);
    while (pending.isNotEmpty) {
      final score = pending.firstKey()!;
      final bucket = pending[score]!;
      final here = bucket.removeFirst();
      if (bucket.isEmpty) pending.remove(score);
      if (best[here] != score) continue;
      if (here == to) return _trace(from, to, previous);
      for (final edge in _legs(here)) {
        // 无环路径至多经过 N−1 段；先比总步数，再比乘车次数。
        final next = score + rooms.length + (edge.isRide ? 1 : 0);
        final known = best[edge.to];
        if (known != null && known <= next) continue;
        best[edge.to] = next;
        previous[edge.to] = edge;
        (pending[next] ??= Queue<String>()).add(edge.to);
      }
    }
    return null;
  }

  late final _catalog = _entries().toList(growable: false);

  List<GpsTask> get tasks => [
    for (final raw in (_metadata['tasks'] as List?) ?? const [])
      if (raw is Map<String, dynamic>)
        GpsTask(
          id: raw['id'] as String? ?? '',
          name: raw['name'] as String? ?? '',
          index: raw['index'] is int ? raw['index'] as int : null,
          status: raw['status'] as String? ?? '',
          executionClass: raw['executionClass'] as String? ?? '',
          combatRequired: raw['combatRequired'] is bool
              ? raw['combatRequired'] as bool
              : null,
          detail: [
            if (raw['executionClass'] != null) '类型：${raw['executionClass']}',
            if (raw['combatRequired'] is bool)
              (raw['combatRequired'] as bool) ? '战斗项' : '非战斗项',
            raw['nextAction'],
            if (raw['officialText'] != null) '官网：${raw['officialText']}',
            if (raw['conditions'] is List)
              '条件：${(raw['conditions'] as List).join('；')}',
            if (raw['missing'] is List && (raw['missing'] as List).isNotEmpty)
              '缺口：${(raw['missing'] as List).join('；')}',
            if (raw['sourceEvidence'] != null) '证据：${raw['sourceEvidence']}',
            if (raw['targetNpcs'] is List &&
                (raw['targetNpcs'] as List).isNotEmpty)
              'NPC：${(raw['targetNpcs'] as List).join('、')}',
            if (raw['commands'] is List && (raw['commands'] as List).isNotEmpty)
              '命令：${(raw['commands'] as List).join('；')}',
            if (raw['sourcePaths'] is List &&
                (raw['sourcePaths'] as List).isNotEmpty)
              '源码：${(raw['sourcePaths'] as List).join('；')}',
            if (raw['gpsCandidates'] is List &&
                (raw['gpsCandidates'] as List).isNotEmpty)
              '候选地点：${(raw['gpsCandidates'] as List).length}处',
          ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
          candidates: [
            for (final item in (raw['gpsCandidates'] as List?) ?? const [])
              if (item is Map<String, dynamic> && item['id'] is String)
                (
                  item['id'] as String,
                  item['name'] as String? ?? item['id'] as String,
                  item['area'] as String? ?? '',
                  item['status'] as String? ?? 'map-only',
                ),
          ],
          sourcePaths: [
            for (final item in (raw['sourcePaths'] as List?) ?? const [])
              if (item is String) item,
          ],
          targetNpcs: [
            for (final item in (raw['targetNpcs'] as List?) ?? const [])
              if (item is String) item,
          ],
          commands: [
            for (final item in (raw['commands'] as List?) ?? const [])
              if (item is String) item,
          ],
        ),
  ];

  List<GpsTask> searchTasks(String query) {
    final term = _fold(query);
    return tasks
        .where(
          (task) =>
              _fold('${task.name} ${task.id} ${task.detail}').contains(term),
        )
        .toList();
  }

  Iterable<(GpsHit, String)> _entries() sync* {
    for (final room in rooms.values) {
      final place = [
        room.area,
        room.name,
        '${room.floor}层',
      ].where((part) => part.isNotEmpty).join(' · ');
      final hit = GpsHit(room, GpsKind.room, room.name, place);
      final labels = room.facilities
          .map((facility) => facility.label)
          .join(' ');
      yield (hit, _fold('$place ${room.id} $labels'));
      if (room.sect.isNotEmpty) {
        yield (
          GpsHit(room, GpsKind.sect, room.sect, place),
          _fold('${room.sect} ${GpsFacility.sect.label} $place'),
        );
      }
      if (room.note.isNotEmpty) {
        yield (
          GpsHit(room, GpsKind.marker, room.note, place),
          _fold(room.note),
        );
      }
      for (final marker in room.taskMarkers) {
        yield (
          GpsHit(room, GpsKind.task, marker.name, place),
          _fold('${marker.name} ${marker.note} ${room.name} ${room.area}'),
        );
      }
      if (room.hazard != null && room.hazard!.detail.isNotEmpty) {
        yield (
          GpsHit(room, GpsKind.marker, '风险 · ${room.name}', place),
          _fold('${room.name} ${room.hazard!.detail}'),
        );
      }
      for (final interaction in room.interactions) {
        yield (
          GpsHit(
            room,
            GpsKind.marker,
            '${interaction.status == 'disabled' ? '危险动作' : '交互线索'} · ${interaction.target}',
            place,
          ),
          _fold('${room.name} ${interaction.target} ${interaction.detail}'),
        );
      }
      for (final reference in room.researchRefs) {
        yield (
          GpsHit(room, GpsKind.marker, '研究引用 · ${reference.label}', place),
          _fold(
            '${room.name} ${reference.label} ${reference.status} ${reference.evidence}',
          ),
        );
      }
      (GpsHit, String) result(
        GpsEntry entry,
        GpsKind kind, [
        String shop = '',
      ]) {
        final detail = [
          place,
          shop,
          entry.id,
          entry.detail,
        ].where((part) => part.isNotEmpty).join(' · ');
        final text = [
          entry.name,
          entry.id,
          ...entry.keywords,
          entry.detail,
        ].map(_fold).join('\n');
        return (GpsHit(room, kind, entry.name, detail), text);
      }

      for (final person in room.people) {
        yield result(person, GpsKind.person);
        for (final item in person.goods) {
          yield result(item, GpsKind.item, person.name);
        }
      }
      for (final item in room.items) {
        yield result(item, GpsKind.item);
      }
    }
  }

  late final _facilities = _facilityEntries().toList(growable: false);

  Iterable<(GpsHit, String)> _facilityEntries() sync* {
    for (final room in rooms.values) {
      for (final kind in room.facilities.map((item) => item.kind).toSet()) {
        if (kind == GpsKind.sect) continue;
        final staff = room.people.where(
          (person) => kind == GpsKind.shop
              ? person.goods.isNotEmpty
              : person.isDriver || person.isBoatman,
        );
        final labels = room.facilities
            .where((item) => item.kind == kind)
            .map((item) => item.label);
        final detail = [
          room.area,
          ...labels,
          ...staff.map((person) => person.name),
        ].where((part) => part.isNotEmpty).join(' · ');
        final words = [
          room.name,
          detail,
          if (kind == GpsKind.transport)
            for (final id in room.rides) rooms[id]!.name,
          for (final person in staff) ...[
            person.id,
            ...person.keywords,
            person.detail,
            if (kind == GpsKind.shop)
              for (final product in person.goods) ...[
                product.name,
                product.id,
                ...product.keywords,
              ],
          ],
        ];
        yield (
          GpsHit(room, kind, room.name, detail),
          words.map(_fold).join('\n'),
        );
      }
    }
  }

  List<GpsHit> search(String query, {GpsKind? kind}) {
    final term = _fold(query);
    final entries = kind == GpsKind.transport || kind == GpsKind.shop
        ? _facilities
        : _catalog;
    return [
      for (final (hit, text) in entries)
        if ((kind == null || hit.kind == kind) && text.contains(term)) hit,
    ];
  }
}
