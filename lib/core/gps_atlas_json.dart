// [INPUT]: jiumeng-gps/1~3 地图包、GpsAtlas 编辑快照与方向词表。
// [OUTPUT]: GpsMapDocument 归位紧凑地点字段，校验地图来源、任务、机关、驿站和货单。
// [POS]: gps_atlas 的序列化分片，导入和本地编辑共用图约束。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'gps_atlas.dart';

typedef _Json = Map<String, dynamic>;

const _legacyFormat = 'jiumeng-map/1';
const _format = 'jiumeng-gps/2';
const _compactFormat = 'jiumeng-gps/3';
const _supportedFormats = {_legacyFormat, _format, _compactFormat};
const _maxObjects = 512;
const _maxSourceMethod = 8192;
const _maxSectGuides = 512;
const _maxExits = 128;
const _maxCoordinate = 100000;
const _statuses = {'manual', 'map-only', 'observed', 'verified', 'disabled'};
final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]');

Map<String, T> _index<T>(
  Iterable<T> records,
  String Function(T) key,
  int limit,
  String label,
) {
  final result = <String, T>{};
  for (final record in records) {
    final id = _text(key(record), '$label编号');
    if (result.containsKey(id)) throw FormatException('$label编号重复：$id');
    if (result.length >= limit) throw FormatException('$label数量超过 $limit');
    result[id] = record;
  }
  return Map.unmodifiable(result);
}

String _text(
  Object? value,
  String field, {
  int limit = 256,
  bool empty = false,
}) {
  if (value is! String ||
      value.length > limit ||
      (!empty && value.trim().isEmpty) ||
      _controls.hasMatch(value)) {
    throw FormatException('$field 需为不超过 $limit 字的单行文本');
  }
  return value;
}

String _optional(_Json data, String key, {int limit = 256}) =>
    data.containsKey(key)
    ? _text(data[key], key, limit: limit, empty: true)
    : '';

_Json _object(
  Object? value,
  String field,
  Set<String> keys, {
  bool allowUnknown = false,
}) {
  if (value is! _Json) throw FormatException('$field 需为对象');
  for (final key in value.keys) {
    if (!allowUnknown && !keys.contains(key))
      throw FormatException('$field 不支持字段 $key');
  }
  return value;
}

List<dynamic> _array(
  _Json data,
  String key,
  int limit, {
  bool optional = false,
}) {
  if (optional && !data.containsKey(key)) return const [];
  return _boundedArray(data[key], key, limit);
}

List<dynamic> _boundedArray(Object? value, String key, int limit) {
  if (value is! List) throw FormatException('$key 需为数组');
  if (value.length > limit) {
    throw FormatException('$key 共 ${value.length} 项，超过 $limit 项上限');
  }
  return value;
}

int _coordinate(Object? number) {
  if (number is! int || number < -_maxCoordinate || number > _maxCoordinate) {
    throw const FormatException('地图坐标与楼层需为 ±100000 以内的整数');
  }
  return number;
}

void _validateAtlas(GpsAtlas atlas) {
  _text(atlas.worldKey, '世界标识', limit: 512);
  _text(atlas.version, '地图版本');
  var links = atlas.edges.length;
  final taskMarkerIds = <String>{};
  for (final room in atlas.rooms.values) {
    _text(room.name, '房名');
    _text(room.area, '区域', empty: true);
    _text(room.status, '地点状态', empty: true);
    _text(room.fingerprint, '描述指纹', empty: true, limit: 4096);
    if (room.fingerprint.isNotEmpty &&
        _fold(room.fingerprint).replaceAll('|', '').isEmpty) {
      throw FormatException('${room.name} 的描述指纹仅含空白或分隔符');
    }
    _text(room.note, '标注', empty: true, limit: 1024);
    for (final marker in room.taskMarkers) {
      _text(marker.id, '任务标注编号', limit: 128);
      _text(marker.name, '任务标注名称', limit: 128);
      _text(marker.note, '任务标注备注', empty: true, limit: 512);
      if (!taskMarkerIds.add(marker.id)) {
        throw FormatException('任务标注编号重复：${marker.id}');
      }
    }
    _text(room.sect, '门派', empty: true, limit: GpsRoom.maxSectLength);
    _coordinate(room.x);
    _coordinate(room.y);
    _coordinate(room.floor);
    if ((room.exits?.length ?? 0) > _maxExits) {
      throw FormatException('${room.name} 的出口超过 $_maxExits 个');
    }
    for (final exit in room.exits ?? const <String>{}) {
      _text(exit, '出口');
    }
    if (room.rides.isNotEmpty) {
      links += room.rides.length;
      if (links > GpsAtlas.maxEdges) {
        throw const FormatException('步行与乘车路线合计超过 ${GpsAtlas.maxEdges} 条');
      }
      if (!room.facilities.contains(GpsFacility.station)) {
        throw FormatException('${room.name} 的乘车起点须为驿站');
      }
      final destinations = <String>{};
      for (final id in room.rides) {
        final destination = atlas.rooms[id];
        if (destination == null ||
            !destination.facilities.contains(GpsFacility.station)) {
          throw FormatException('${room.name} 的乘车终点须为已收录的驿站');
        }
        if (id == room.id || !destinations.add(id)) {
          throw FormatException('${room.name} 的乘车终点重复或与起点相同');
        }
      }
    }
    if (room.people.length > _maxObjects || room.items.length > _maxObjects) {
      throw FormatException('${room.name} 的人物或物品超过 $_maxObjects 项');
    }
    for (final item in room.items) {
      if (item._extra.containsKey('shop')) {
        throw FormatException('${item.name} 的货单需挂在人物下');
      }
    }
    for (final entry in room.people.followedBy(room.items)) {
      _text(entry.name, '人物或物品名');
      _text(entry.id, '人物或物品编号', empty: true);
      _text(entry._detail, '人物或物品详情', empty: true, limit: 1024);
    }
  }
  for (final edge in atlas.edges.values) {
    if (!atlas.rooms.containsKey(edge.from) ||
        !atlas.rooms.containsKey(edge.to)) {
      throw FormatException('路线 ${edge.id} 引用了不存在的地点');
    }
    if (!GpsEdge.isCommand(edge.command) &&
        !(edge.status == 'map-only' && edge.condition.isNotEmpty)) {
      throw FormatException('路线 ${edge.id} 仅支持单个方向词');
    }
    if (!_statuses.contains(edge.status)) {
      throw FormatException('路线 ${edge.id} 状态未知');
    }
    if (edge.condition.isNotEmpty) {
      _text(edge.condition, '通行条件', limit: 1024);
      if (edge.verified) {
        throw FormatException('路线 ${edge.id} 含通行条件，不能标记为直接通行');
      }
    }
    if (!edge.cost.isFinite || edge.cost < 0) {
      throw FormatException('路线 ${edge.id} 费用需为非负有限数');
    }
  }
}

GpsEntry _entry(Object? value, {bool person = false}) {
  final raw = _object(value, person ? '人物' : '物品', {
    'name',
    'id',
    'detail',
    'keywords',
    'status',
    'price',
    'stock',
    if (person) ...{'shop', 'role', 'shopStatus', 'skillTeaching', 'level'},
  });
  final name = _text(raw['name'], '名称');
  final id = _optional(raw, 'id');
  final detail = _optional(raw, 'detail', limit: 1024);
  final extra = <String, dynamic>{};
  for (final key in [
    'price',
    'stock',
    'status',
    'role',
    'shopStatus',
    'skillTeaching',
  ]) {
    if (raw.containsKey(key)) extra[key] = _optional(raw, key);
  }
  if (raw.containsKey('level')) {
    final level = raw['level'];
    if (level is! int || level < 0 || level > 10000) {
      throw const FormatException('人物等级需为 0 到 10000 的整数');
    }
    extra['level'] = level;
  }
  if (raw.containsKey('keywords')) {
    extra['keywords'] = List<String>.unmodifiable(
      _array(raw, 'keywords', 64).map((word) => _text(word, '关键词')),
    );
  }
  var goods = const <GpsEntry>[];
  if (raw.containsKey('shop')) {
    final shop = _object(raw['shop'], '商店', const {
      'status',
      'items',
      'containsQuestItem',
    });
    _optional(shop, 'status');
    if (shop.containsKey('containsQuestItem') &&
        shop['containsQuestItem'] is! bool) {
      throw const FormatException('商店任务物品标志需为布尔值');
    }
    goods = List.unmodifiable(_array(shop, 'items', _maxObjects).map(_entry));
    extra['shop'] = shop;
  }
  return GpsEntry._(name, id, detail, extra, goods);
}

_Json _writeEntry(GpsEntry entry) => {
  ...entry._extra,
  'name': entry.name,
  if (entry.id.isNotEmpty) 'id': entry.id,
  if (entry._detail.isNotEmpty) 'detail': entry._detail,
};

typedef _Position = ({int x, int y, int floor});

List<GpsRoom> _separateOverlaps(List<GpsRoom> rooms) {
  final occupied = <(String, int, int, int)>{};
  final overlaps = <int>[];
  for (final (index, room) in rooms.indexed) {
    if (!occupied.add((room.area, room.floor, room.x, room.y))) {
      overlaps.add(index);
    }
  }
  final offsets = <(String, int, int, int), int>{};
  for (final index in overlaps) {
    final room = rooms[index];
    final origin = (room.area, room.floor, room.x, room.y);
    var offset = offsets[origin] ?? 0;
    while (true) {
      final distance = offset ~/ 2 + 1;
      final x = room.x + (offset.isEven ? distance : -distance);
      offset++;
      if (x.abs() > _maxCoordinate ||
          !occupied.add((room.area, room.floor, x, room.y))) {
        continue;
      }
      offsets[origin] = offset;
      rooms[index] = room.copyWith(x: x);
      break;
    }
  }
  return rooms;
}

Map<String, dynamic> _readDynamicExit(Object? value) {
  final exit = _object(value, '动态出口', const {
    'command',
    'kind',
    'target',
    'targetPattern',
    'candidateTargets',
    'unmappedTargets',
    'requires',
    'sourceFile',
    'sourceId',
    'autoNavigationAllowed',
    'repeat',
    'note',
    'evidence',
  });
  for (final key in const {
    'command',
    'kind',
    'target',
    'targetPattern',
    'sourceFile',
    'sourceId',
    'note',
  }) {
    if (exit.containsKey(key)) _optional(exit, key, limit: 1024);
  }
  for (final key in const {'candidateTargets', 'unmappedTargets', 'requires'}) {
    if (exit.containsKey(key)) {
      for (final target in _array(exit, key, GpsAtlas.maxRooms)) {
        _text(target, key);
      }
    }
  }
  if (exit.containsKey('repeat')) {
    final repeat = exit['repeat'];
    if (repeat is! int || repeat < 1 || repeat > 1000) {
      throw const FormatException('动态出口 repeat 需为 1 到 1000 的整数');
    }
  }
  if (exit.containsKey('autoNavigationAllowed') &&
      exit['autoNavigationAllowed'] is! bool) {
    throw const FormatException('动态出口自动导航标记需为布尔值');
  }
  return exit;
}

Map<String, dynamic> _readLegacyMap(Object? value) {
  final legacy = _object(value, '兼容地图来源', const {
    'sourceId',
    'roomIndex',
    'descriptionHash',
    'links',
    'aliases',
    'reference',
    'referenceCommand',
    'yz',
  });
  if (legacy.containsKey('roomIndex') && legacy['roomIndex'] is! int) {
    throw const FormatException('兼容地图房间序号需为整数');
  }
  for (final key in const {
    'sourceId',
    'descriptionHash',
    'links',
    'reference',
    'referenceCommand',
    'yz',
  }) {
    if (legacy.containsKey(key)) _optional(legacy, key, limit: 1024);
  }
  if (legacy.containsKey('aliases')) {
    for (final value in _array(legacy, 'aliases', 4096)) {
      if (value is String) {
        _text(value, '兼容地图别名', limit: 1024);
        continue;
      }
      final alias = _object(value, '兼容地图别名', const {'name', 'keyword'});
      _text(alias['name'], '兼容地图别名');
      _text(alias['keyword'], '兼容地图关键词');
    }
  }
  return legacy;
}

GpsRoom _readRoom(
  Object? value,
  Map<String, _Position> positions,
  _Position Function() freeSlot,
) {
  final room = _object(value, '房间', const {
    'id',
    'name',
    'area',
    'descriptionFingerprint',
    'exits',
    'rides',
    'npc',
    'items',
    'note',
    'sect',
    'status',
    'hazard',
    'interactions',
    'taskMarkers',
    'researchRefs',
    'sameNameSource',
    'referenceInteractions',
    'dynamicExits',
    'legacyMap',
    'extensions',
  }, allowUnknown: true);
  final id = _text(room['id'], '房间编号');
  final position = positions.remove(id) ?? freeSlot();
  return GpsRoom(
    id: id,
    name: _text(room['name'], '房名'),
    area: _optional(room, 'area'),
    fingerprint: _optional(room, 'descriptionFingerprint', limit: 4096),
    status: _optional(room, 'status'),
    extensions: _readRoomExtensions(room),
    note: _optional(room, 'note', limit: 1024),
    hazard: room.containsKey('hazard') ? _readHazard(room['hazard']) : null,
    interactions: _array(
      room,
      'interactions',
      _maxObjects,
      optional: true,
    ).map(_readInteraction).toList(),
    taskMarkers: _array(
      room,
      'taskMarkers',
      _maxObjects,
      optional: true,
    ).map(_readTaskMarker).toList(),
    researchRefs: _array(
      room,
      'researchRefs',
      _maxObjects,
      optional: true,
    ).map(_readReference).toList(),
    sameNameSource: _labels(room, 'sameNameSource'),
    dynamicExits: [
      for (final exit in _array(
        room,
        'dynamicExits',
        _maxObjects,
        optional: true,
      ))
        _readDynamicExit(exit),
    ],
    legacyMap: room.containsKey('legacyMap')
        ? _readLegacyMap(room['legacyMap'])
        : const {},
    sect: _optional(room, 'sect', limit: GpsRoom.maxSectLength),
    rides: [
      for (final id in _array(room, 'rides', GpsAtlas.maxRooms, optional: true))
        _text(id, '乘车终点编号'),
    ],
    exits: room.containsKey('exits')
        ? {
            for (final exit in _array(room, 'exits', _maxExits))
              _text(exit, '出口'),
          }
        : null,
    people: [
      for (final person in _array(room, 'npc', _maxObjects, optional: true))
        _entry(person, person: true),
    ],
    items: _array(
      room,
      'items',
      _maxObjects,
      optional: true,
    ).map(_entry).toList(),
    x: position.x,
    y: position.y,
    floor: position.floor,
  );
}

Map<String, dynamic> _readRoomExtensions(_Json room) {
  const known = {
    'id',
    'name',
    'area',
    'descriptionFingerprint',
    'exits',
    'rides',
    'npc',
    'items',
    'note',
    'sect',
    'status',
    'hazard',
    'interactions',
    'taskMarkers',
    'researchRefs',
    'sameNameSource',
    'referenceInteractions',
    'dynamicExits',
    'legacyMap',
    'extensions',
  };
  final raw = room['extensions'];
  final result = <String, dynamic>{};
  if (raw != null) {
    if (raw is! Map || raw.keys.any((key) => key is! String)) {
      throw const FormatException('地点扩展需为文字键对象');
    }
    result.addAll({
      for (final entry in raw.entries) entry.key as String: entry.value,
    });
  }
  for (final entry in room.entries) {
    if (!known.contains(entry.key)) {
      final imported = result['imported'];
      result['imported'] = {
        if (imported is Map) ...imported,
        entry.key: entry.value,
      };
    }
  }
  if (jsonEncode(result).length > 65536) {
    throw const FormatException('地点扩展超过 64 KiB');
  }
  return result;
}

GpsEdge _readEdge(Object? value) {
  final edge = _object(value, '路线', const {
    'id',
    'from',
    'to',
    'command',
    'status',
    'cost',
    'condition',
    'legacyCommand',
    'sourceId',
    'note',
    'evidence',
  });
  final cost = edge.containsKey('cost') ? edge['cost'] : 1;
  if (cost is! num) throw const FormatException('路线费用需为数字');
  final command = _text(edge['command'], '方向');
  final status = edge.containsKey('status')
      ? _text(edge['status'], '路线状态')
      : 'manual';
  final condition = _optional(edge, 'condition', limit: 1024);
  final navigableCommand = GpsEdge.isCommand(command);
  return GpsEdge(
    id: _text(edge['id'], '路线编号'),
    from: _text(edge['from'], '起点编号'),
    to: _text(edge['to'], '终点编号'),
    command: command,
    condition: navigableCommand
        ? condition
        : condition.isEmpty
        ? '需手动执行地图包指令并刷新位置'
        : condition,
    legacyCommand: _optional(edge, 'legacyCommand', limit: 1024),
    sourceId: _optional(edge, 'sourceId', limit: 1024),
    note: _optional(edge, 'note', limit: 1024),
    status: navigableCommand ? status : 'map-only',
    cost: cost,
  );
}

const _compactRoomId = 0;
const _compactRoomName = 1;
const _compactRoomArea = 2;
const _compactRoomX = 3;
const _compactRoomY = 4;
const _compactRoomFloor = 5;
const _compactRoomStatus = 6;
const _compactRoomFingerprint = 7;
const _compactRoomExits = 8;
const _compactRoomRides = 9;
const _compactRoomPeople = 10;
const _compactRoomItems = 11;
const _compactRoomNote = 12;
const _compactRoomSect = 13;
const _compactRoomHazard = 14;
const _compactRoomInteractions = 15;
const _compactRoomTaskMarkers = 16;
const _compactRoomDynamicExits = 17;
const _compactRoomExtensions = 18;
const _compactRoomLegacyMap = 19;

// 兼容紧凑行的观测记录有数种错位。只归位能由相邻字段确认的组合，
// 保留原始文档，归位后的字段仍通过 _readRoom 的类型、文本与总项数校验。
List<dynamic> _normalizeCompactRoom(List<dynamic> source) {
  final row = List<dynamic>.filled(_compactRoomLegacyMap + 1, null)
    ..setAll(0, source);
  final items = row[_compactRoomItems];
  if (items is String &&
      row[_compactRoomNote] == null &&
      row[_compactRoomPeople] is List &&
      _observationDate.hasMatch(items)) {
    row[_compactRoomItems] = null;
    row[_compactRoomNote] = items;
  }

  final rides = row[_compactRoomRides];
  final hazard = row[_compactRoomHazard];
  if (rides is List &&
      rides.isNotEmpty &&
      rides.first is List &&
      row[_compactRoomPeople] == null &&
      hazard is List &&
      hazard.length == 1 &&
      hazard.single is List &&
      row[_compactRoomInteractions] == null) {
    final records = hazard.single as List;
    if (records.isNotEmpty &&
        records.length <= _maxObjects &&
        records.every(_isObservation)) {
      row[_compactRoomPeople] = rides;
      row[_compactRoomRides] = null;
      row[_compactRoomHazard] = null;
      row[_compactRoomInteractions] = records;
    }
  }

  final interactions = row[_compactRoomInteractions];
  if (interactions is _Json) row[_compactRoomInteractions] = [interactions];
  final markers = row[_compactRoomTaskMarkers];
  final sect = row[_compactRoomSect];
  if (markers is List &&
      markers.length == 1 &&
      _isObservation(markers.single) &&
      sect is String &&
      sect.length > GpsRoom.maxSectLength &&
      row[_compactRoomNote] == null) {
    final description = (markers.single as _Json)['description'];
    if (sect == description || sect == '；$description') {
      final existing = _boundedArray(
        row[_compactRoomInteractions] ?? const [],
        'interactions',
        _maxObjects,
      );
      row[_compactRoomNote] = sect;
      row[_compactRoomSect] = null;
      row[_compactRoomInteractions] = [...existing, markers.single];
      row[_compactRoomTaskMarkers] = null;
    }
  }
  return row;
}

final _observationDate = RegExp(r'^\d{4}-\d{2}-\d{2}');

bool _isObservation(Object? value) =>
    value is _Json &&
    value['target'] is String &&
    value['status'] is String &&
    value['description'] is String &&
    value['source'] is String;

_Json _expandCompactEntry(Object? value, {bool person = false}) {
  if (value is! List || value.length > 5) {
    throw const FormatException('紧凑人物或物品需为不超过 5 项的数组');
  }
  final raw = <String, dynamic>{
    'name': _text(value.isNotEmpty ? value[0] : null, '人物或物品名'),
  };
  final id = value.length > 1 ? value[1] : null;
  final detail = value.length > 2 ? value[2] : null;
  if (id != null && id != '') raw['id'] = _text(id, '人物或物品编号', empty: true);
  if (detail != null && detail != '') {
    raw['detail'] = _text(detail, '人物或物品详情', limit: 1024, empty: true);
  }
  if (value.length > 3 && value[3] != null) {
    final extra = _object(value[3], '人物或物品扩展', const {}, allowUnknown: true);
    raw.addAll(extra);
  }
  if (value.length > 4 && value[4] != null) {
    if (!person) throw const FormatException('紧凑货单需挂在人物下');
    final goods = _boundedArray(value[4], '紧凑货单', _maxObjects);
    raw['shop'] = {
      'items': [for (final item in goods) _expandCompactEntry(item)],
    };
  }
  if (person) return raw;
  raw.remove('shop');
  return raw;
}

GpsAtlas _decodeCompactAtlas(_Json root) {
  final world = _object(root['world'], '世界', const {
    'key',
    'datasetVersion',
    'name',
    'region',
  });
  _optional(world, 'name');
  _optional(world, 'region');
  final rawRooms = _array(root, 'rooms', GpsAtlas.maxRooms);
  final roomIds = <String>[];
  final positions = <String, _Position>{};
  for (final value in rawRooms) {
    if (value is! List ||
        value.length < 6 ||
        value.length > _compactRoomLegacyMap + 1) {
      throw const FormatException('紧凑地点需为 6 到 20 项的数组');
    }
    final id = _text(value[_compactRoomId], '房间编号');
    if (positions.containsKey(id)) throw FormatException('房间编号重复：$id');
    roomIds.add(id);
    positions[id] = (
      x: _coordinate(value[_compactRoomX]),
      y: _coordinate(value[_compactRoomY]),
      floor: _coordinate(value[_compactRoomFloor]),
    );
  }
  String roomId(Object? value, String field) {
    if (value is! int || value < 0 || value >= roomIds.length) {
      throw FormatException('$field 含无效地点索引');
    }
    return roomIds[value];
  }

  final rooms = <GpsRoom>[];
  for (final value in rawRooms) {
    final row = _normalizeCompactRoom(value as List<dynamic>);
    final id = row[_compactRoomId] as String;
    final room = <String, dynamic>{
      'id': id,
      'name': _text(row[_compactRoomName], '房名'),
    };
    final rides = row[_compactRoomRides];
    if (rides != null) {
      room['rides'] = [
        for (final item in _boundedArray(rides, '乘车终点', GpsAtlas.maxRooms))
          roomId(item, '乘车终点'),
      ];
    }
    for (final (index, key) in const [
      (_compactRoomPeople, 'npc'),
      (_compactRoomItems, 'items'),
    ]) {
      if (row[index] == null) continue;
      final entries = _boundedArray(row[index], key, _maxObjects);
      room[key] = [
        for (final item in entries)
          _expandCompactEntry(item, person: index == _compactRoomPeople),
      ];
    }
    for (final (index, key) in const [
      (_compactRoomArea, 'area'),
      (_compactRoomStatus, 'status'),
      (_compactRoomFingerprint, 'descriptionFingerprint'),
      (_compactRoomExits, 'exits'),
      (_compactRoomNote, 'note'),
      (_compactRoomSect, 'sect'),
      (_compactRoomHazard, 'hazard'),
      (_compactRoomInteractions, 'interactions'),
      (_compactRoomTaskMarkers, 'taskMarkers'),
      (_compactRoomDynamicExits, 'dynamicExits'),
      (_compactRoomExtensions, 'extensions'),
      (_compactRoomLegacyMap, 'legacyMap'),
    ]) {
      if (row[index] != null) room[key] = row[index];
    }
    rooms.add(_readRoom(room, positions, () => (x: 0, y: 0, floor: 0)));
  }

  final edges = <GpsEdge>[];
  for (final value in _array(root, 'edges', GpsAtlas.maxEdges)) {
    if (value is! List || value.length < 4 || value.length > 8) {
      throw const FormatException('紧凑路线需为 4 到 8 项的数组');
    }
    final id = _text(value[0], '路线编号');
    final from = roomId(value[1], '路线起点');
    final to = roomId(value[2], '路线终点');
    final command = _text(value[3], '方向');
    final status = value.length > 4 && value[4] != null
        ? _text(value[4], '路线状态')
        : 'manual';
    // 紧凑 v3 的六项路线把第六项用于备注。需要表达通行条件时，
    // 生成器保留第六项占位，并把备注放到第七项，避免备注被当作条件。
    final explicitCondition = value.length > 6;
    final condition = explicitCondition && value[5] != null
        ? _text(value[5], '通行条件', limit: 1024, empty: true)
        : '';
    final noteIndex = explicitCondition ? 6 : 5;
    final note = value.length > noteIndex && value[noteIndex] != null
        ? _text(value[noteIndex], '路线备注', limit: 1024, empty: true)
        : '';
    final cost = value.length > 7 && value[7] != null ? value[7] : 1;
    if (cost is! num) throw const FormatException('路线费用需为数字');
    final navigable = GpsEdge.isCommand(command);
    edges.add(
      GpsEdge(
        id: id,
        from: from,
        to: to,
        command: command,
        status: navigable ? status : 'map-only',
        condition: navigable
            ? condition
            : condition.isEmpty
            ? '需手动执行地图包指令并刷新位置'
            : condition,
        note: note,
        cost: cost,
      ),
    );
  }

  final tasks = <Map<String, dynamic>>[];
  for (final value in _array(root, 'tasks', 4096, optional: true)) {
    if (value is! List || value.length < 2 || value.length > 9) {
      throw const FormatException('紧凑任务需为 2 到 9 项的数组');
    }
    final task = <String, dynamic>{
      'id': _text(value[0], '任务编号'),
      'name': _text(value[1], '任务名称'),
    };
    final fields = <int, String>{
      2: 'index',
      3: 'status',
      4: 'executionClass',
      5: 'combatRequired',
      7: 'targetNpcs',
      8: 'commands',
    };
    for (final entry in fields.entries) {
      if (entry.key >= value.length || value[entry.key] == null) continue;
      task[entry.value] = value[entry.key];
    }
    if (value.length > 6 && value[6] != null) {
      final candidates = _boundedArray(value[6], '任务候选地点', _maxObjects);
      task['gpsCandidates'] = [
        for (final candidate in candidates)
          if (candidate is List &&
              candidate.isNotEmpty &&
              candidate.length <= 4)
            {
              'id': candidate[0] is int
                  ? roomId(candidate[0], '任务候选地点')
                  : _text(candidate[0], '候选地点编号'),
              if (candidate.length > 1 && candidate[1] != null)
                'name': _text(candidate[1], '候选地点名称'),
              if (candidate.length > 2 && candidate[2] != null)
                'area': _text(candidate[2], '候选地点区域', empty: true),
              if (candidate.length > 3 && candidate[3] != null)
                'status': _text(candidate[3], '候选地点状态', empty: true),
            }
          else
            throw const FormatException('任务候选地点行无效'),
      ];
    }
    tasks.add(task);
  }
  final metadata = <String, dynamic>{
    ...root,
    if (root.containsKey('tasks')) 'tasks': tasks,
  };
  return GpsAtlas._(
    _text(world['key'], '世界标识', limit: 512),
    _text(world['datasetVersion'], '地图版本'),
    _separateOverlaps(rooms),
    edges,
    root.containsKey('sectGuide')
        ? _readSectGuide(root['sectGuide'])
        : const {},
    _readMetadata(metadata),
  );
}

void _limitSize(String source) {
  if (source.length > GpsAtlas.maxBytes ||
      utf8.encode(source).length > GpsAtlas.maxBytes) {
    throw const FormatException('地图包超过 8 MiB');
  }
}

Map<String, String> _readSectGuide(Object? value) {
  if (value is! _Json || value.length > _maxSectGuides) {
    throw const FormatException('门派线索需为不超过 $_maxSectGuides 项的对象');
  }
  final guide = <String, String>{};
  for (final entry in value.entries) {
    final name = _text(entry.key, '门派名', limit: GpsRoom.maxSectLength).trim();
    if (guide.containsKey(name)) throw FormatException('门派线索重复：$name');
    guide[name] = _text(entry.value, '门派线索').trim();
  }
  return Map.unmodifiable(guide);
}

class GpsMapDocument {
  GpsMapDocument._(this.data);

  factory GpsMapDocument.decode(String source) {
    _limitSize(source);
    final data = jsonDecode(source);
    if (data is! _Json) throw const FormatException('地图包需为对象');
    return GpsMapDocument._(data);
  }

  final Map<String, dynamic> data;

  GpsAtlas toAtlas() => _decodeAtlas(data);
}

_Json _readMetadata(_Json root) {
  if (root.containsKey('provenance')) {
    final info = _object(root['provenance'], '来源', const {
      'source',
      'capturedAt',
      'method',
      'mapRoomCount',
      'mapEdgeCount',
      'status',
      'hash',
      'lastLiveObservation',
      'lastReferenceReview',
      'referenceArchiveSha256',
    });
    for (final key in info.keys) {
      if (key == 'mapRoomCount' || key == 'mapEdgeCount') {
        final limit = key == 'mapRoomCount'
            ? GpsAtlas.maxRooms
            : GpsAtlas.maxEdges;
        final count = info[key];
        if (count is! int || count < 0 || count > limit) {
          throw FormatException('来源 $key 需为 0 到 $limit 的整数');
        }
      } else {
        _optional(info, key, limit: key == 'method' ? _maxSourceMethod : 1024);
      }
    }
  }
  for (final record in _array(root, 'researchSources', 4096, optional: true)) {
    final source = _object(record, '研究来源', const {
      'id',
      'artifact',
      'sha256',
      'classification',
      'scope',
      'capturedAt',
      'importedAt',
      'sourceFormat',
      'importedInventory',
      'inventory',
      'sourceFiles',
      'semantics',
    });
    for (final key in const {
      'id',
      'artifact',
      'sha256',
      'classification',
      'scope',
      'capturedAt',
      'importedAt',
      'sourceFormat',
    }) {
      if (source.containsKey(key)) _optional(source, key, limit: 1024);
    }
    for (final inventoryKey in const {'importedInventory', 'inventory'}) {
      if (!source.containsKey(inventoryKey)) continue;
      final inventory = _object(source[inventoryKey], '导入统计', const {
        'roomRows',
        'uniquelyMatchedCurrentRooms',
        'uniquelyMappedExistingRooms',
        'ambiguousSourceRows',
        'referenceRoomNodes',
        'referenceEdgesAdded',
        'addedReferenceRoomNodes',
        'addedReferenceEdges',
        'unresolvedEdges',
        'multiActionDefinitions',
        'unmappedCommandKeys',
      });
      for (final value in inventory.values) {
        if (value is! int && value is! List) {
          throw const FormatException('导入统计需为整数或文本数组');
        }
        if (value is List &&
            (value.length > 4096 || value.any((item) => item is! String))) {
          throw const FormatException('未映射命令需为不超过 4096 项的文本数组');
        }
      }
    }
    if (source.containsKey('sourceFiles')) {
      for (final file in _array(source, 'sourceFiles', 4096)) {
        if (file is String) {
          _text(file, '来源文件名', limit: 1024);
          continue;
        }
        final record = _object(file, '来源文件', const {'name', 'bytes', 'sha256'});
        _text(record['name'], '来源文件名', limit: 1024);
        _text(record['sha256'], '来源文件散列', limit: 128);
        if (record['bytes'] is! int || (record['bytes'] as int) < 0) {
          throw const FormatException('来源文件长度需为非负整数');
        }
      }
    }
    if (source.containsKey('semantics')) {
      for (final text in _array(source, 'semantics', 4096)) {
        _text(text, '来源语义', limit: 1024);
      }
    }
  }
  final taskIndexes = <int>{};
  for (final record in _array(root, 'tasks', 4096, optional: true)) {
    final task = _object(record, '任务', const {
      'id',
      'name',
      'index',
      'executionClass',
      'combatRequired',
      'officialText',
      'sourceEvidence',
      'gpsCandidates',
      ..._taskLists,
      'stage',
      'stages',
      'targetNpc',
      'targetItem',
      'itemName',
      'status',
      'prerequisite',
      'nextAction',
      'procedure',
      'rules',
      'equipmentExamples',
      'liveExecution',
      'referenceNotes',
      'archiveRisk',
    });
    for (final key in task.keys) {
      if (key == 'index') {
        final index = task[key];
        if (index is! int || index < 1) {
          throw const FormatException('任务索引需为正整数');
        }
        if (!taskIndexes.add(index)) {
          throw FormatException('任务索引重复：$index');
        }
      } else if (key == 'combatRequired') {
        if (task[key] is! bool && task[key] != 'conditional') {
          throw const FormatException('任务战斗标记需为布尔值或 conditional');
        }
      } else if (_taskLists.contains(key)) {
        _labels(task, key);
      } else if (key == 'referenceNotes' || key == 'archiveRisk') {
        _textOrLabels(task, key);
      } else if (key == 'nextAction') {
        _optional(task, key, limit: 4096);
      } else if (key == 'gpsCandidates') {
        _validateCandidates(task);
      } else if (key == 'procedure' ||
          key == 'rules' ||
          key == 'equipmentExamples' ||
          key == 'liveExecution') {
        _validateTaskExtension(task[key], '任务.$key');
      } else if (key == 'stage' || key == 'stages') {
        if (task[key] is! int) throw const FormatException('任务阶段需为整数');
      } else if (key == 'prerequisite') {
        final rule = _object(task[key], '前置条件', const {'skill', 'level'});
        _text(rule['skill'], '技能');
        if (rule['level'] is! int) throw const FormatException('技能等级需为整数');
      } else {
        _optional(task, key);
      }
    }
  }
  for (final record in _array(root, 'regions', 4096, optional: true)) {
    if (record is String) {
      _text(record, '区域');
    } else {
      final region = _object(record, '区域', const {'id', 'name'});
      _text(region['id'], '区域编号');
      _text(region['name'], '区域名');
    }
  }
  return {
    for (final key in [
      'format',
      'world',
      'provenance',
      'tasks',
      'regions',
      'researchSources',
    ])
      if (root.containsKey(key)) key: root[key],
  };
}

GpsAtlas _decodeAtlas(_Json data) {
  final root = _object(data, '地图包', const {
    'format',
    'world',
    'rooms',
    'edges',
    'placements',
    'sectGuide',
    'provenance',
    'tasks',
    'regions',
    'researchSources',
  });
  if (root['format'] is! String ||
      !_supportedFormats.contains(root['format'] as String)) {
    throw const FormatException('仅支持 jiumeng-gps/1~3 或兼容的 jiumeng-map/1 地图包');
  }
  if (root['format'] == _compactFormat) return _decodeCompactAtlas(root);
  final world = _object(root['world'], '世界', const {
    'key',
    'datasetVersion',
    'name',
    'region',
  });
  _optional(world, 'name');
  _optional(world, 'region');
  final metadata = _readMetadata(root);
  final positions = <String, _Position>{};
  for (final raw in _array(
    root,
    'placements',
    GpsAtlas.maxRooms,
    optional: true,
  )) {
    final position = _object(raw, '布局', const {'roomId', 'x', 'y', 'floor'});
    final id = _text(position['roomId'], '布局房间编号');
    if (positions.containsKey(id)) throw FormatException('房间 $id 重复布局');
    positions[id] = (
      x: _coordinate(position['x']),
      y: _coordinate(position['y']),
      floor: position.containsKey('floor') ? _coordinate(position['floor']) : 0,
    );
  }
  final records = _array(root, 'rooms', GpsAtlas.maxRooms);
  final occupied = positions.values.toSet();
  final width = sqrt(records.length).ceil();
  var slot = 0;
  _Position freeSlot() {
    while (true) {
      final next = (x: slot % width, y: slot ~/ width, floor: 0);
      slot++;
      if (!occupied.contains(next)) return next;
    }
  }

  final rooms = [
    for (final raw in records) _readRoom(raw, positions, freeSlot),
  ];
  if (positions.isNotEmpty) throw const FormatException('布局引用了不存在的房间');
  return GpsAtlas._(
    _text(world['key'], '世界标识', limit: 512),
    _text(world['datasetVersion'], '地图版本'),
    _separateOverlaps(rooms),
    _array(root, 'edges', GpsAtlas.maxEdges).map(_readEdge),
    root.containsKey('sectGuide')
        ? _readSectGuide(root['sectGuide'])
        : const {},
    metadata,
  );
}

String _encodeAtlas(GpsAtlas atlas) {
  // The atlas model uses the object-shaped editor representation. Compact
  // jiumeng-gps/3 is an import/export transport format and must be expanded
  // before this encoder writes rooms and placements.
  final storedFormat = atlas._metadata['format'];
  final format =
      storedFormat is String &&
          _supportedFormats.contains(storedFormat) &&
          storedFormat != _compactFormat
      ? storedFormat
      : _format;
  final source = jsonEncode({
    ...atlas._metadata,
    'format': format,
    'world': {
      ...?atlas._metadata['world'] as _Json?,
      'key': atlas.worldKey,
      'datasetVersion': atlas.version,
    },
    if (atlas.sectGuide.isNotEmpty) 'sectGuide': atlas.sectGuide,
    'rooms': [
      for (final room in atlas.rooms.values)
        {
          'id': room.id,
          'name': room.name,
          if (room.area.isNotEmpty) 'area': room.area,
          if (room.fingerprint.isNotEmpty)
            'descriptionFingerprint': room.fingerprint,
          if (room.exits != null) 'exits': room.exits!.toList(),
          if (room.rides.isNotEmpty) 'rides': room.rides,
          if (room.people.isNotEmpty)
            'npc': room.people.map(_writeEntry).toList(),
          if (room.items.isNotEmpty)
            'items': room.items.map(_writeEntry).toList(),
          if (room.note.isNotEmpty) 'note': room.note,
          if (room.sect.isNotEmpty) 'sect': room.sect,
          if (room.status.isNotEmpty) 'status': room.status,
          if (room.extensions.isNotEmpty) 'extensions': room.extensions,
          if (room.dynamicExits.isNotEmpty) 'dynamicExits': room.dynamicExits,
          if (room.legacyMap.isNotEmpty) 'legacyMap': room.legacyMap,
          ..._writeDetails(room),
        },
    ],
    'placements': [
      for (final room in atlas.rooms.values)
        {'roomId': room.id, 'x': room.x, 'y': room.y, 'floor': room.floor},
    ],
    'edges': [
      for (final edge in atlas.edges.values)
        {
          'id': edge.id,
          'from': edge.from,
          'to': edge.to,
          'command': edge.command,
          'status': edge.status,
          if (edge.condition.isNotEmpty) 'condition': edge.condition,
          if (edge.legacyCommand.isNotEmpty)
            'legacyCommand': edge.legacyCommand,
          if (edge.sourceId.isNotEmpty) 'sourceId': edge.sourceId,
          if (edge.note.isNotEmpty) 'note': edge.note,
          if (edge.cost != 1) 'cost': edge.cost,
        },
    ],
  });
  _limitSize(source);
  return source;
}
