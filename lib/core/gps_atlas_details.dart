// [INPUT]: GPS 地图包中的地点风险、交互记录、谜题来源与候选地点。
// [OUTPUT]: 结构化地点详情编解码与任务线索校验。
// [POS]: gps_atlas 的详情分片，沿用地图包的字段与容量校验。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'gps_atlas.dart';

List<String> _labels(_Json data, String key) => [
  for (final item in _array(data, key, _maxObjects, optional: true))
    _text(item, key, limit: 1024),
];

List<String> _textOrLabels(_Json data, String key) {
  final value = data[key];
  if (value is String) return [_text(value, key, limit: 4096)];
  return _labels(data, key);
}

GpsHazard _readHazard(Object? value) {
  if (value is String) {
    return GpsHazard(
      severity: '',
      type: '',
      description: _text(value, '风险说明', limit: 1024),
    );
  }
  final hazard = _object(value, '地点风险', const {
    'severity',
    'type',
    'description',
    'observed',
  });
  return GpsHazard(
    severity: _optional(hazard, 'severity'),
    type: _optional(hazard, 'type'),
    description: _text(
      hazard['description'] ?? hazard['observed'],
      '风险说明',
      limit: 1024,
    ),
  );
}

GpsInteraction _readInteraction(Object? value) {
  final raw = _object(value, '地点交互', const {
    'target',
    'command',
    'status',
    'description',
    'effect',
    'conditions',
    'source',
    'lastObservedQuestion',
    'attempts',
    'ledgerIndices',
  });
  final metadata = <String, Object?>{
    for (final key in ['source', 'lastObservedQuestion'])
      if (raw.containsKey(key)) key: _optional(raw, key, limit: 1024),
  };
  if (raw.containsKey('attempts')) {
    final attempts = _array(raw, 'attempts', _maxObjects);
    for (final item in attempts) {
      final attempt = _object(item, '交互回执', const {
        'question',
        'command',
        'result',
      });
      for (final field in attempt.keys) {
        _optional(attempt, field, limit: 1024);
      }
    }
    metadata['attempts'] = attempts;
  }
  return GpsInteraction(
    target: _text(raw['target'] ?? raw['command'], '交互对象'),
    status: _text(raw['status'], '交互状态'),
    description: _text(
      raw['description'] ?? raw['effect'] ?? '',
      '交互说明',
      limit: 1024,
      empty: true,
    ),
    conditions: _labels(raw, 'conditions'),
    metadata: metadata,
  );
}

GpsResearchReference _readReference(Object? value) {
  if (value is String) return GpsResearchReference(name: _text(value, '来源名称'));
  final raw = _object(value, '谜题来源', const {
    'index',
    'name',
    'status',
    'evidence',
  });
  final index = raw['index'];
  if (raw.containsKey('index') && (index is! int || index < 1)) {
    throw const FormatException('来源索引需为正整数');
  }
  return GpsResearchReference(
    index: index as int?,
    name: _text(raw['name'], '来源名称'),
    status: _optional(raw, 'status'),
    evidence: _optional(raw, 'evidence', limit: 1024),
  );
}

GpsTaskMarker _readTaskMarker(Object? value) {
  final marker = _object(value, '任务标注', const {'id', 'name', 'note'});
  return GpsTaskMarker(
    id: _text(marker['id'], '任务标注编号', limit: 128),
    name: _text(marker['name'], '任务标注名称', limit: 128),
    note: _optional(marker, 'note', limit: 512),
  );
}

_Json _writeDetails(GpsRoom room) => {
  if (room.taskMarkers.isNotEmpty)
    'taskMarkers': [
      for (final marker in room.taskMarkers)
        {
          'id': marker.id,
          'name': marker.name,
          if (marker.note.isNotEmpty) 'note': marker.note,
        },
    ],
  if (room.hazard case final hazard?)
    'hazard': {
      'severity': hazard.severity,
      'type': hazard.type,
      'description': hazard.description,
    },
  if (room.interactions.isNotEmpty)
    'interactions': [
      for (final interaction in room.interactions)
        {
          ...interaction.metadata,
          'target': interaction.target,
          'status': interaction.status,
          'description': interaction.description,
          if (interaction.conditions.isNotEmpty)
            'conditions': interaction.conditions,
        },
    ],
  if (room.researchRefs.isNotEmpty)
    'researchRefs': [
      for (final ref in room.researchRefs)
        {
          if (ref.index != null) 'index': ref.index,
          'name': ref.name,
          if (ref.status.isNotEmpty) 'status': ref.status,
          if (ref.evidence.isNotEmpty) 'evidence': ref.evidence,
        },
    ],
  if (room.sameNameSource.isNotEmpty) 'sameNameSource': room.sameNameSource,
};

const _taskLists = {
  'conditions',
  'missing',
  'sourcePaths',
  'targetNpcs',
  'commands',
  'areas',
};

void _validateTaskExtension(Object? value, String field, {int depth = 0}) {
  if (depth > 8) throw FormatException('$field 嵌套层级超过 8');
  if (value == null || value is bool || value is num) return;
  if (value is String) {
    _text(value, field, limit: 4096, empty: true);
    return;
  }
  if (value is List) {
    if (value.length > _maxObjects) {
      throw FormatException('$field 超过 $_maxObjects 项');
    }
    for (final item in value) {
      _validateTaskExtension(item, field, depth: depth + 1);
    }
    return;
  }
  if (value is Map) {
    if (value.length > _maxObjects) {
      throw FormatException('$field 字段超过 $_maxObjects 项');
    }
    for (final entry in value.entries) {
      _text(entry.key, '$field 字段名', limit: 256);
      _validateTaskExtension(entry.value, field, depth: depth + 1);
    }
    return;
  }
  throw FormatException('$field 含不支持的值');
}

void _validateCandidates(_Json task) {
  for (final item in _array(task, 'gpsCandidates', _maxObjects)) {
    final place = _object(item, '候选地点', const {
      'id',
      'name',
      'area',
      'status',
      'navigable',
      'evidence',
      'note',
    });
    _text(place['id'], '候选地点编号');
    for (final key in place.keys) {
      if (key == 'navigable') {
        if (place[key] is! bool) throw const FormatException('可导航标记需为布尔值');
      } else {
        _optional(place, key);
      }
    }
  }
}
