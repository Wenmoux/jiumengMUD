// [INPUT]: GMCP 字段、适配包主题及当前连接的角色代号。
// [OUTPUT]: 本人状态、移动回执、战斗属性和自动化标量。
// [POS]: 会话级 GMCP 投影。按角色区分连续增量，按配置映射字段。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../ansi_adapter_rules.dart' show GmcpMapping;
import '../models.dart';
import 'ansi_room.dart';
import 'gmcp_protocol.dart';

typedef GmcpMove = ({String room, List<GameAction>? exits});
typedef GmcpUpdate = ({
  GmcpFields fields,
  GmcpMove? move,
  GameEvent? event,
  bool? fighting,
});

class GmcpProjection {
  GmcpProjection(this.mapping, String account) : _selfId = playerId(account);
  final GmcpMapping mapping;
  String? get statusTopic => mapping.topics['status'];
  static final _id = RegExp(r'^[a-z][a-z0-9_-]{0,39}$');

  String _selfId;
  String _statusActor = '';
  final _status = <String, Object?>{};

  GmcpFields get playerStatus => Map<String, Object?>.unmodifiable(_status);

  static String playerId(Object? value) {
    if (value is! String) {
      return '';
    }
    final id = value.trim().toLowerCase();
    return _id.hasMatch(id) ? id : '';
  }

  void selectPlayer(String account) {
    final id = playerId(account);
    if (id == _selfId) {
      return;
    }
    _selfId = id;
    _statusActor = '';
    _status.clear();
  }

  GmcpUpdate project(String topic, GmcpFields payload) {
    final kind = mapping.topics.entries
        .where((entry) => entry.value == topic)
        .firstOrNull
        ?.key;
    final raw = kind == null || mapping.aliases.isEmpty
        ? payload
        : <String, Object?>{
            ...payload,
            for (final alias in mapping.aliases.entries)
              if (!payload.containsKey(alias.value) &&
                  payload.containsKey(alias.key))
                alias.value: payload[alias.key],
          };
    final fields = GmcpMessage.scalarFields(raw);
    GameEvent? event;
    GmcpMove? move;
    bool? fighting;
    switch (kind) {
      case 'status':
        if (raw.containsKey('id')) {
          _statusActor = playerId(raw['id']);
        }
        final own = _statusActor.isNotEmpty && _statusActor == _selfId;
        fields['is_self'] = own;
        if (!own) {
          event = _opponentVitals(_statusActor, raw);
          break;
        }
        var changed = false;
        for (final key in {
          ...mapping.numbers,
          ...mapping.labels.keys,
          'is_busy',
          'is_fighting',
        }) {
          final rawValue = fields[key];
          final value = switch (key) {
            'is_busy' || 'is_fighting' => _bool(rawValue),
            _ when mapping.numbers.contains(key) => _number(rawValue),
            _ => _shortText(rawValue, 80),
          };
          if (value == null) {
            fields.remove(key);
            continue;
          }
          fields[key] = value;
          if (_status[key] == value) {
            continue;
          }
          _status[key] = value;
          changed = true;
          if (key == 'is_fighting' && value is bool) {
            fighting = value;
          }
        }
        if (changed) {
          event = GameEvent(
            EventKind.status,
            playerValues
                .map((value) => '${value.name}：${value.value}')
                .join('\n'),
          );
        }
      case 'move':
        final result = _bool(raw['result']);
        if (result == null) {
          break;
        }
        fields['result'] = result;
        if (!result) {
          break;
        }
        final name = _shortText(raw['short'], 80);
        if (name == null) {
          break;
        }
        final directions = raw['dir'];
        final actions = directions is List
            ? AnsiRoomObserver.exitActions(
                directions.whereType<String>(),
                named: true,
              )
            : null;
        move = (
          room: name,
          exits:
              directions is List && (directions.isEmpty || actions!.isNotEmpty)
              ? actions
              : null,
        );
      case 'combat':
        final id = playerId(raw['id']);
        event =
            _opponentVitals(id == _selfId ? '' : id, raw) ??
            const GameEvent(EventKind.combat, '');
      case 'buff':
        if (_bool(raw['is_end']) case final bool ended) {
          fields['is_end'] = ended;
        }
      case 'message':
        // Line text remains the single source for the chat pane.
        fields.remove('url');
    }
    return (fields: fields, move: move, event: event, fighting: fighting);
  }

  static bool? _bool(Object? value) => switch (value) {
    true || 1 || 'true' || '1' => true,
    false || 0 || 'false' || '0' => false,
    _ => null,
  };

  static num? _number(Object? value) {
    final parsed = value is num
        ? value
        : value is String && value.length <= 32
        ? num.tryParse(value)
        : null;
    return parsed?.isFinite == true ? parsed : null;
  }

  static String? _shortText(Object? value, int limit) {
    if (value is! String || value.length > 256) {
      return null;
    }
    final text = GmcpMessage.cleanText(value);
    return text.isEmpty || text.length > limit ? null : text;
  }

  GameEvent? _opponentVitals(String id, GmcpFields raw) {
    if (id.isEmpty || mapping.vitals.isEmpty) {
      return null;
    }
    final (_, currentField, maximumField, limitField) = mapping.vitals.first;
    final current = _number(raw[currentField]);
    final maximum = _number(raw[maximumField]);
    if (current == null || maximum == null || maximum <= 0) {
      return null;
    }
    return GameEvent(
      EventKind.objectVitals,
      '',
      objectVitals: ObjectVitals(
        id,
        current,
        maximum,
        limitField.isEmpty ? maximum : _number(raw[limitField]) ?? maximum,
      ),
    );
  }

  List<CharacterValue> get playerValues => [
    for (final (label, key, maximum, limit) in mapping.vitals)
      if (_status[key] case final num current)
        CharacterValue(
          label,
          _status[maximum] == null
              ? '$current'
              : '$current/${_status[maximum]}',
          '',
          null,
          current: current,
          maximum: _status[maximum] as num?,
          limit: _status[limit] as num?,
        ),
    for (final entry in mapping.labels.entries)
      if (_status[entry.key] case final Object value)
        CharacterValue(entry.value, '$value', '', null),
  ];
}
