// [INPUT]: 地图地点中的人物、商品、任务标注、扩展和根级任务记录。
// [OUTPUT]: 人物/商品唯一键、任务标注、插件命名空间和辅助字段校验函数。
// [POS]: GPS 标准校验的数据内容分片，由 gps_map_standard.dart 统一暴露。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'gps_map_standard.dart';

void _checkMarkers(
  List<GpsMapDiagnostic> diagnostics,
  Object? raw,
  String path,
  Map<String, String> markerIds,
  bool strict,
) {
  if (raw == null) return;
  if (raw is! List) {
    _error(diagnostics, 'MARKER-001', path, '必须是数组');
    return;
  }
  for (var index = 0; index < raw.length; index++) {
    final itemPath = '$path/$index';
    final item = raw[index];
    final marker = item is Map
        ? _map(item)
        : item is List
        ? {
            'id': item.isNotEmpty ? item[0] : null,
            'name': item.length > 1 ? item[1] : null,
            'note': item.length > 2 ? item[2] : null,
          }
        : null;
    if (marker == null) {
      _error(diagnostics, 'MARKER-002', itemPath, '任务标注必须是对象或紧凑数组');
      continue;
    }
    final id = _requiredText(
      diagnostics,
      marker['id'],
      'MARKER-003',
      '$itemPath/id',
    );
    final name = _requiredText(
      diagnostics,
      marker['name'],
      'MARKER-004',
      '$itemPath/name',
    );
    if (id != null && !_taskId.hasMatch(id)) {
      _error(
        diagnostics,
        'MARKER-005',
        '$itemPath/id',
        '任务标注 ID 只能使用字母、数字、点、冒号、下划线和短横线',
      );
    }
    _optionalText(
      diagnostics,
      marker['note'],
      'MARKER-006',
      '$itemPath/note',
      maxLength: _maxTaskNoteLength,
    );
    if (id != null && name != null) {
      final previous = markerIds[id];
      if (previous != null && previous != name) {
        _error(
          diagnostics,
          'MARKER-007',
          '$itemPath/id',
          '任务标注 ID 已被不同任务名使用：$previous',
        );
      } else if (previous != null && strict) {
        _error(diagnostics, 'MARKER-008', '$itemPath/id', '任务标注 ID 重复：$id');
      } else {
        markerIds[id] = name;
      }
    }
  }
}

void _checkExtensions(
  List<GpsMapDiagnostic> diagnostics,
  Object? raw,
  String path,
  bool strict,
) {
  if (raw == null) return;
  if (raw is! Map || raw.keys.any((key) => key is! String)) {
    _error(diagnostics, 'EXT-001', path, 'extensions 必须是文字键对象');
    return;
  }
  for (final key in raw.keys.cast<String>()) {
    if (key == 'imported' || _namespace.hasMatch(key)) continue;
    if (strict) {
      _error(
        diagnostics,
        'EXT-002',
        '$path/$key',
        '扩展键必须带插件命名空间，例如 dashui.waterSource',
      );
    } else {
      _warning(diagnostics, 'EXT-002', '$path/$key', '历史扩展键缺少插件命名空间');
    }
  }
}

void _checkPlacements(
  List<GpsMapDiagnostic> diagnostics,
  Object? raw,
  Set<String> roomIds,
  String format,
  bool strict,
) {
  if (format == 'jiumeng-gps/3') return;
  if (raw == null) return;
  if (raw is! List) {
    _error(diagnostics, 'PLACE-001', '/placements', '必须是数组');
    return;
  }
  final seen = <String>{};
  for (var index = 0; index < raw.length; index++) {
    final path = '/placements/$index';
    final value = raw[index];
    if (value is! Map) {
      _error(diagnostics, 'PLACE-002', path, '布局必须是对象');
      continue;
    }
    final item = _map(value);
    final id = _requiredText(
      diagnostics,
      item['roomId'],
      'PLACE-003',
      '$path/roomId',
    );
    if (id != null) {
      if (!roomIds.contains(id))
        _error(diagnostics, 'PLACE-004', '$path/roomId', '引用了不存在的地点：$id');
      if (!seen.add(id))
        _error(diagnostics, 'PLACE-005', '$path/roomId', '地点重复布局：$id');
    }
    for (final key in const ['x', 'y', 'floor']) {
      final value = item[key];
      if (value is! int || value.abs() > _maxCoordinate) {
        _error(
          diagnostics,
          'PLACE-006',
          '$path/$key',
          '坐标必须是 ±$_maxCoordinate 以内的整数',
        );
      }
    }
  }
}

void _checkTasks(
  List<GpsMapDiagnostic> diagnostics,
  Object? raw,
  Set<String> roomIds,
  List<String> roomIdOrder,
  String format,
  bool strict,
) {
  if (raw == null) return;
  if (raw is! List) {
    _error(diagnostics, 'TASK-001', '/tasks', '必须是数组');
    return;
  }
  final ids = <String>{};
  for (var index = 0; index < raw.length; index++) {
    final path = '/tasks/$index';
    final item = raw[index];
    final task = item is Map
        ? _map(item)
        : item is List
        ? {
            'id': item.isNotEmpty ? item[0] : null,
            'name': item.length > 1 ? item[1] : null,
            'gpsCandidates': item.length > 6 ? item[6] : null,
          }
        : null;
    if (task == null) {
      _error(diagnostics, 'TASK-002', path, '任务必须是对象或紧凑数组');
      continue;
    }
    final id = _requiredText(diagnostics, task['id'], 'TASK-003', '$path/id');
    _requiredText(diagnostics, task['name'], 'TASK-004', '$path/name');
    if (id != null && !ids.add(id))
      _error(diagnostics, 'TASK-005', '$path/id', '任务 ID 重复：$id');
    final candidates = task['gpsCandidates'];
    if (candidates is! List) continue;
    for (
      var candidateIndex = 0;
      candidateIndex < candidates.length;
      candidateIndex++
    ) {
      final candidate = candidates[candidateIndex];
      final candidatePath = '$path/gpsCandidates/$candidateIndex';
      final candidateId = candidate is Map
          ? _map(candidate)['id']
          : candidate is List && candidate.isNotEmpty
          ? candidate[0]
          : null;
      final resolvedCandidate = candidateId is int && format == 'jiumeng-gps/3'
          ? candidateId >= 0 && candidateId < roomIdOrder.length
                ? roomIdOrder[candidateId]
                : null
          : candidateId;
      if (resolvedCandidate == null ||
          resolvedCandidate is! String ||
          !roomIds.contains(resolvedCandidate)) {
        _error(
          diagnostics,
          'TASK-006',
          candidatePath,
          '任务候选地点不存在：$candidateId',
        );
      }
    }
  }
}

void _warnRuntimeEvidence(
  List<GpsMapDiagnostic> diagnostics,
  Object rawRooms,
  Object rawEdges,
) {
  if (rawRooms is List &&
      rawRooms.any(
        (item) =>
            item is List &&
            item.length > 12 &&
            item[12] is String &&
            (item[12] as String).length > 256,
      )) {
    _warning(
      diagnostics,
      'SIZE-001',
      '/rooms/*/note',
      '运行时包含较长地点备注；来源证据应移到 reference 包',
    );
  }
  if (rawEdges is List &&
      rawEdges.any(
        (item) =>
            item is List &&
            item.length > 6 &&
            item[6] is String &&
            (item[6] as String).length > 256,
      )) {
    _warning(
      diagnostics,
      'SIZE-002',
      '/edges/*/note',
      '运行时包含较长路线备注；来源证据应移到 reference 包',
    );
  }
}

Map<String, dynamic> _map(Map value) => {
  for (final entry in value.entries) entry.key.toString(): entry.value,
};

Map<String, dynamic>? _objectOrError(
  Object? value,
  List<GpsMapDiagnostic> diagnostics,
  String code,
  String path,
  String message,
) {
  if (value is! Map) {
    _error(diagnostics, code, path, message);
    return null;
  }
  return _map(value);
}

String? _requiredText(
  List<GpsMapDiagnostic> diagnostics,
  Object? value,
  String code,
  String path,
) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.contains(RegExp(r'[\x00-\x1f\x7f-\x9f]'))) {
    _error(diagnostics, code, path, '必须是非空单行文本');
    return null;
  }
  return value;
}

void _optionalText(
  List<GpsMapDiagnostic> diagnostics,
  Object? value,
  String code,
  String path, {
  int maxLength = 256,
}) {
  if (value == null) return;
  if (value is! String ||
      value.length > maxLength ||
      value.contains(RegExp(r'[\x00-\x1f\x7f-\x9f]'))) {
    _error(diagnostics, code, path, '必须是单行文本，长度不超过 $maxLength');
  }
}

void _textArray(
  List<GpsMapDiagnostic> diagnostics,
  Object? value,
  String code,
  String path,
) {
  if (value is! List) {
    _error(diagnostics, code, path, '必须是文本数组');
    return;
  }
  for (var index = 0; index < value.length; index++) {
    _requiredText(diagnostics, value[index], code, '$path/$index');
  }
}

String? _status(
  List<GpsMapDiagnostic> diagnostics,
  Object? value,
  String path,
  bool strict, {
  bool room = false,
}) {
  final status = value == null
      ? ''
      : value is String
      ? value
      : null;
  if (status == null || !_statuses.contains(status)) {
    _error(
      diagnostics,
      room ? 'ROOM-012' : 'EDGE-015',
      path,
      '状态必须是 manual/map-only/observed/verified/disabled',
    );
    return null;
  }
  if (status == 'verified' && room) {
    _warning(
      diagnostics,
      'ROOM-013',
      path,
      '地点通常使用 observed；verified 仅用于人工确认后的地点',
    );
  }
  return status;
}

void _note(
  List<GpsMapDiagnostic> diagnostics,
  Object? value,
  String path,
  bool strict, {
  bool edge = false,
}) {
  _optionalText(
    diagnostics,
    value,
    edge ? 'EDGE-016' : 'ROOM-014',
    path,
    maxLength: _maxNoteLength,
  );
  if (value is String && value.length > 256) {
    _warning(
      diagnostics,
      edge ? 'SIZE-002' : 'SIZE-001',
      path,
      '备注超过 256 字，建议把来源证据放进 reference 包',
    );
  }
}

void _error(
  List<GpsMapDiagnostic> diagnostics,
  String code,
  String path,
  String message,
) {
  diagnostics.add(
    GpsMapDiagnostic(
      level: GpsMapDiagnosticLevel.error,
      code: code,
      path: path,
      message: message,
    ),
  );
}

void _warning(
  List<GpsMapDiagnostic> diagnostics,
  String code,
  String path,
  String message,
) {
  diagnostics.add(
    GpsMapDiagnostic(
      level: GpsMapDiagnosticLevel.warning,
      code: code,
      path: path,
      message: message,
    ),
  );
}
