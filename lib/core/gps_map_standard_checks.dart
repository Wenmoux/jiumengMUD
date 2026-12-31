// [INPUT]: GpsMapStandard 的 JSON 根对象、地点和路线数据。
// [OUTPUT]: 地图根、地点、路线和紧凑格式的结构校验函数。
// [POS]: GPS 标准校验的结构分片，与 gps_map_standard_entries.dart 共享库私有符号。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'gps_map_standard.dart';

const _supportedFormats = {'jiumeng-map/1', 'jiumeng-gps/2', 'jiumeng-gps/3'};

const _statuses = {
  '',
  'manual',
  'map-only',
  'observed',
  'verified',
  'disabled',
};

const _maxNoteLength = 1024;
const _maxTaskNoteLength = 512;
const _maxCoordinate = 100000;
final _namespace = RegExp(r'^[a-z][a-z0-9_-]*\.[A-Za-z0-9_.-]+$');
final _taskId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$');

GpsMapValidationResult _validateSource(String source, {bool strict = true}) {
  final diagnostics = <GpsMapDiagnostic>[];
  dynamic decoded;
  try {
    decoded = jsonDecode(source);
  } on Object catch (error) {
    diagnostics.add(
      GpsMapDiagnostic(
        level: GpsMapDiagnosticLevel.error,
        code: 'MAP-001',
        path: '/',
        message: 'JSON 无法解析：$error',
      ),
    );
    return GpsMapValidationResult(List.unmodifiable(diagnostics));
  }
  if (decoded is! Map) {
    _error(diagnostics, 'MAP-002', '/', '根节点必须是对象');
    return GpsMapValidationResult(List.unmodifiable(diagnostics));
  }
  final root = _map(decoded);
  const rootFields = {
    'format',
    'world',
    'rooms',
    'placements',
    'edges',
    'tasks',
    'sectGuide',
    'provenance',
    'researchSources',
    'regions',
  };
  for (final key in root.keys) {
    if (rootFields.contains(key)) continue;
    if (strict) {
      _error(diagnostics, 'MAP-009', '/$key', '根对象不支持未登记字段');
    } else {
      _warning(diagnostics, 'MAP-009', '/$key', '历史包包含未登记根字段');
    }
  }
  final format = root['format'];
  if (format is! String || !_supportedFormats.contains(format)) {
    _error(
      diagnostics,
      'MAP-003',
      '/format',
      '必须是 jiumeng-map/1 或 jiumeng-gps/2~3',
    );
    return GpsMapValidationResult(List.unmodifiable(diagnostics));
  }
  final world = root['world'];
  if (world is! Map) {
    _error(diagnostics, 'MAP-004', '/world', '必须是对象');
  } else {
    final worldMap = _map(world);
    _requiredText(diagnostics, worldMap['key'], 'MAP-005', '/world/key');
    _requiredText(
      diagnostics,
      worldMap['datasetVersion'],
      'MAP-006',
      '/world/datasetVersion',
    );
  }

  final rawRooms = root['rooms'];
  if (rawRooms is! List) {
    _error(diagnostics, 'MAP-007', '/rooms', '必须是数组');
    return GpsMapValidationResult(List.unmodifiable(diagnostics));
  }
  final roomIds = <String>{};
  final roomIdOrder = <String>[];
  final roomIndexes = <String, String>{};
  final markerIds = <String, String>{};
  final routeKeys = <String, String>{};
  for (var index = 0; index < rawRooms.length; index++) {
    final path = '/rooms/$index';
    final raw = rawRooms[index];
    final room = format == 'jiumeng-gps/3'
        ? _compactRoom(raw, diagnostics, path)
        : _objectOrError(raw, diagnostics, 'MAP-008', path, '地点必须是对象');
    if (room == null) continue;
    final id = _requiredText(diagnostics, room['id'], 'ROOM-001', '$path/id');
    if (id == null) continue;
    if (!roomIds.add(id)) {
      _error(diagnostics, 'ROOM-002', '$path/id', '地点 ID 重复：$id');
    } else {
      roomIdOrder.add(id);
    }
    _requiredText(diagnostics, room['name'], 'ROOM-003', '$path/name');
    _optionalText(diagnostics, room['area'], 'ROOM-004', '$path/area');
    _optionalText(
      diagnostics,
      room['descriptionFingerprint'],
      'ROOM-005',
      '$path/descriptionFingerprint',
      maxLength: 4096,
    );
    const roomFields = {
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
      'x',
      'y',
      'floor',
    };
    for (final key in room.keys) {
      if (roomFields.contains(key)) continue;
      if (strict) {
        _error(
          diagnostics,
          'ROOM-015',
          '$path/$key',
          '地点字段必须进入 extensions 命名空间',
        );
      } else {
        _warning(
          diagnostics,
          'ROOM-015',
          '$path/$key',
          '历史地点字段应迁移到 extensions',
        );
      }
    }
    _status(diagnostics, room['status'], '$path/status', strict, room: true);
    _note(diagnostics, room['note'], '$path/note', strict);
    for (final key in const ['x', 'y', 'floor']) {
      if (room.containsKey(key)) {
        final value = room[key];
        if (value is! int || value.abs() > _maxCoordinate) {
          _error(
            diagnostics,
            'ROOM-006',
            '$path/$key',
            '坐标必须是 ±$_maxCoordinate 以内的整数',
          );
        }
      }
    }
    final exits = room['exits'];
    if (exits != null)
      _textArray(diagnostics, exits, 'ROOM-007', '$path/exits');
    _checkEntries(
      diagnostics,
      room['npc'],
      '$path/npc',
      person: true,
      strict: strict,
    );
    _checkEntries(
      diagnostics,
      room['items'],
      '$path/items',
      person: false,
      strict: strict,
    );
    _checkMarkers(
      diagnostics,
      room['taskMarkers'],
      '$path/taskMarkers',
      markerIds,
      strict,
    );
    _checkExtensions(
      diagnostics,
      room['extensions'],
      '$path/extensions',
      strict,
    );
    final legacy = room['legacyMap'];
    if (legacy is Map) {
      final legacyMap = _map(legacy);
      final roomIndex = legacyMap['roomIndex'];
      if (roomIndex != null) {
        if (roomIndex is! int || roomIndex < 0) {
          _error(
            diagnostics,
            'ROOM-008',
            '$path/legacyMap/roomIndex',
            '必须是非负整数',
          );
        } else {
          final previous = roomIndexes[roomIndex.toString()];
          if (previous != null && previous != id) {
            if (strict) {
              _error(
                diagnostics,
                'ROOM-009',
                '$path/legacyMap/roomIndex',
                'LordStar roomIndex $roomIndex 已被地点 $previous 使用',
              );
            } else {
              _warning(
                diagnostics,
                'ROOM-009',
                '$path/legacyMap/roomIndex',
                '历史包 roomIndex $roomIndex 同时来自 $previous 和 $id',
              );
            }
          } else {
            roomIndexes[roomIndex.toString()] = id;
          }
        }
      }
    } else if (legacy != null) {
      _error(diagnostics, 'ROOM-010', '$path/legacyMap', '必须是对象');
    }
  }

  final rawEdges = root['edges'];
  if (rawEdges is! List) {
    _error(diagnostics, 'EDGE-001', '/edges', '必须是数组');
  } else {
    for (var index = 0; index < rawEdges.length; index++) {
      final path = '/edges/$index';
      final edge = format == 'jiumeng-gps/3'
          ? _compactEdge(rawEdges[index], roomIdOrder, diagnostics, path)
          : _objectOrError(
              rawEdges[index],
              diagnostics,
              'EDGE-002',
              path,
              '路线必须是对象',
            );
      if (edge == null) continue;
      final id = _requiredText(diagnostics, edge['id'], 'EDGE-003', '$path/id');
      final from = _requiredText(
        diagnostics,
        edge['from'],
        'EDGE-004',
        '$path/from',
      );
      final to = _requiredText(diagnostics, edge['to'], 'EDGE-005', '$path/to');
      final command = _requiredText(
        diagnostics,
        edge['command'],
        'EDGE-006',
        '$path/command',
      );
      final status = _status(
        diagnostics,
        edge['status'],
        '$path/status',
        strict,
      );
      if (from != null && !roomIds.contains(from)) {
        _error(diagnostics, 'EDGE-007', '$path/from', '引用了不存在的地点：$from');
      }
      if (to != null && !roomIds.contains(to)) {
        _error(diagnostics, 'EDGE-008', '$path/to', '引用了不存在的地点：$to');
      }
      if (id != null &&
          from != null &&
          to != null &&
          command != null &&
          status != null) {
        final key =
            '$from\u0000$to\u0000${GpsEdge.canonical(command)}\u0000$status';
        final previous = routeKeys[key];
        if (previous != null && previous != id) {
          if (strict) {
            _error(diagnostics, 'EDGE-009', '$path', '路线复合键重复，已由 $previous 使用');
          } else {
            _warning(
              diagnostics,
              'EDGE-009',
              '$path',
              '历史包路线复合键重复，保留首条路线：$previous',
            );
          }
        } else {
          routeKeys[key] = id;
        }
      }
      if (command != null &&
          !GpsEdge.isCommand(command) &&
          status != 'map-only') {
        if (strict) {
          _error(
            diagnostics,
            'EDGE-010',
            '$path/command',
            '非标准命令只能标记为 map-only',
          );
        } else {
          _warning(
            diagnostics,
            'EDGE-010',
            '$path/command',
            '历史包非标准命令未标记 map-only',
          );
        }
      }
      _optionalText(
        diagnostics,
        edge['condition'],
        'EDGE-011',
        '$path/condition',
        maxLength: 1024,
      );
      _note(diagnostics, edge['note'], '$path/note', strict, edge: true);
      final cost = edge['cost'];
      if (cost != null && (cost is! num || !cost.isFinite || cost < 0)) {
        _error(diagnostics, 'EDGE-012', '$path/cost', '必须是非负有限数字');
      }
    }
  }

  _checkPlacements(diagnostics, root['placements'], roomIds, format, strict);
  _checkTasks(diagnostics, root['tasks'], roomIds, roomIdOrder, format, strict);
  if (strict && format == 'jiumeng-gps/3') {
    _warnRuntimeEvidence(diagnostics, rawRooms, rawEdges);
  }
  return GpsMapValidationResult(List.unmodifiable(diagnostics));
}

Map<String, dynamic>? _compactRoom(
  Object? raw,
  List<GpsMapDiagnostic> diagnostics,
  String path,
) {
  if (raw is! List || raw.length < 6 || raw.length > 20) {
    _error(diagnostics, 'ROOM-011', path, '紧凑地点必须是 6 到 20 项的数组');
    return null;
  }
  final result = <String, dynamic>{
    'id': raw[0],
    'name': raw[1],
    'area': raw[2],
    'x': raw[3],
    'y': raw[4],
    'floor': raw[5],
    if (raw.length > 6 && raw[6] != null) 'status': raw[6],
    if (raw.length > 7 && raw[7] != null) 'descriptionFingerprint': raw[7],
    if (raw.length > 8 && raw[8] != null) 'exits': raw[8],
    if (raw.length > 10 && raw[10] != null) 'npc': raw[10],
    if (raw.length > 11 && raw[11] != null) 'items': raw[11],
    if (raw.length > 12 && raw[12] != null) 'note': raw[12],
    if (raw.length > 16 && raw[16] != null) 'taskMarkers': raw[16],
    if (raw.length > 18 && raw[18] != null) 'extensions': raw[18],
    if (raw.length > 19 && raw[19] != null) 'legacyMap': raw[19],
  };
  return result;
}

Map<String, dynamic>? _compactEdge(
  Object? raw,
  List<String> roomIdOrder,
  List<GpsMapDiagnostic> diagnostics,
  String path,
) {
  if (raw is! List || raw.length < 4 || raw.length > 8) {
    _error(diagnostics, 'EDGE-013', path, '紧凑路线必须是 4 到 8 项的数组');
    return null;
  }
  String? resolve(Object? value, String label) {
    if (value is! int || value < 0 || value >= roomIdOrder.length) {
      _error(diagnostics, 'EDGE-014', '$path/$label', '紧凑路线端点不是有效地点下标');
      return null;
    }
    return roomIdOrder[value];
  }

  final from = resolve(raw[1], 'from');
  final to = resolve(raw[2], 'to');
  if (from == null || to == null) {
    _error(diagnostics, 'EDGE-014', path, '紧凑路线端点必须是地点数组下标');
  }
  return {
    'id': raw[0],
    'from': from,
    'to': to,
    'command': raw[3],
    if (raw.length > 4 && raw[4] != null) 'status': raw[4],
    if (raw.length > 5 && raw[5] != null) 'condition': raw[5],
    if (raw.length > 6 && raw[6] != null) 'note': raw[6],
    if (raw.length > 7 && raw[7] != null) 'cost': raw[7],
  };
}

void _checkEntries(
  List<GpsMapDiagnostic> diagnostics,
  Object? raw,
  String path, {
  required bool person,
  required bool strict,
}) {
  if (raw == null) return;
  if (raw is! List) {
    _error(diagnostics, 'ENTRY-001', path, '必须是数组');
    return;
  }
  final ids = <String, String>{};
  for (var index = 0; index < raw.length; index++) {
    final itemPath = '$path/$index';
    final item = raw[index];
    final entry = item is List
        ? {
            'name': item.isNotEmpty ? item[0] : null,
            'id': item.length > 1 ? item[1] : null,
            'detail': item.length > 2 ? item[2] : null,
            if (person && item.length > 4 && item[4] != null)
              'shop': {'items': item[4]},
          }
        : item is Map
        ? _map(item)
        : null;
    if (entry == null) {
      _error(diagnostics, 'ENTRY-002', itemPath, '人物或物品必须是对象或紧凑数组');
      continue;
    }
    final name = _requiredText(
      diagnostics,
      entry['name'],
      'ENTRY-003',
      '$itemPath/name',
    );
    final rawId = entry['id'];
    final id = rawId is String && rawId.trim().isNotEmpty ? rawId : name;
    if (id != null) {
      final previous = ids[id];
      if (previous != null) {
        final code = rawId is String && rawId.trim().isNotEmpty
            ? 'ENTRY-004'
            : 'ENTRY-005';
        if (strict) {
          _error(diagnostics, code, itemPath, '同一地点内人物/物品键重复：$id');
        } else {
          _warning(diagnostics, code, itemPath, '历史包同名人物/物品重复，导入时按名称合并：$id');
        }
      } else {
        ids[id] = itemPath;
      }
    }
    _optionalText(
      diagnostics,
      entry['detail'],
      'ENTRY-006',
      '$itemPath/detail',
      maxLength: 1024,
    );
    final shop = entry['shop'];
    if (shop != null) {
      final shopMap = shop is Map ? _map(shop) : {'items': shop};
      _checkEntries(
        diagnostics,
        shopMap['items'],
        '$itemPath/shop/items',
        person: false,
        strict: strict,
      );
    }
  }
}
