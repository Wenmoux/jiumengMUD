// [INPUT]: 北侠 GMCP 模块及当前连接的角色代号。
// [OUTPUT]: 本人状态、移动回执、战斗属性和自动化标量。
// [POS]: 北侠配置专属适配器，与通用 Telnet/GMCP 解码分离。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_room.dart';
import 'gmcp_protocol.dart';

enum PkuxkxLoginPrompt { account, password, enter }

typedef PkuxkxMove = ({String room, List<GameAction>? exits});
typedef PkuxkxUpdate = ({
  GmcpFields fields,
  PkuxkxMove? move,
  GameEvent? event,
  bool? fighting,
});

class PkuxkxProtocol {
  PkuxkxProtocol(String account) : _selfId = playerId(account);

  static const statusTopic = 'GMCP.Status';
  static const _vitals = [
    ('气血', 'qi', 'max_qi', 'eff_qi'),
    ('内力', 'neili', 'max_neili', ''),
    ('精神', 'jing', 'max_jing', 'eff_jing'),
    ('精力', 'jingli', 'max_jingli', ''),
  ];
  static const _numbers = {
    'qi',
    'max_qi',
    'eff_qi',
    'jing',
    'max_jing',
    'eff_jing',
    'neili',
    'max_neili',
    'jingli',
    'max_jingli',
    'combat_exp',
    'potential',
    'food',
    'water',
    'level',
    'per',
    'int',
    'dex',
    'con',
    'str',
    'fighter_spirit',
    'vigour_qi',
    'vigour_yuan',
  };
  static const _labels = {
    'name': '姓名',
    'title': '头衔',
    'family_name': '门派',
    'combat_exp': '经验',
    'potential': '潜能',
    'food': '食物',
    'water': '饮水',
  };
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

  static PkuxkxLoginPrompt? loginPrompt(String plain) => switch (plain.trim()) {
    '您的英文名字（要注册新人物请输入new。）：' ||
    '您的英文名字（要注册新人物请输入new）：' => PkuxkxLoginPrompt.account,
    '您的密码：' ||
    '请输入密码：' ||
    '请输入密码:' ||
    '此ID档案已存在，请输入密码：' => PkuxkxLoginPrompt.password,
    '请按回车进入普通模式' || '请按回车进入普通模式。' => PkuxkxLoginPrompt.enter,
    _ => null,
  };

  static bool loggedIn(String plain) => switch (plain.trim()) {
    '重新连线完毕' ||
    '重新连线完毕。' ||
    '欢迎来到北大侠客行' ||
    '欢迎来到北大侠客行。' ||
    '欢迎来到北大侠客行！' => true,
    _ => false,
  };

  PkuxkxUpdate project(String topic, GmcpFields raw) {
    final fields = GmcpMessage.scalarFields(raw);
    GameEvent? event;
    PkuxkxMove? move;
    bool? fighting;
    switch (topic) {
      case statusTopic:
        if (raw.containsKey('id') || raw.containsKey('ＩＤ')) {
          _statusActor = playerId(raw['id'] ?? raw['ＩＤ']);
        }
        final own = _statusActor.isNotEmpty && _statusActor == _selfId;
        fields['is_self'] = own;
        if (!own) {
          event = _opponentVitals(_statusActor, raw);
          break;
        }
        for (final (source, target) in const [
          ('family/family_name', 'family_name'),
          ('vigour/qi', 'vigour_qi'),
          ('vigour/yuan', 'vigour_yuan'),
        ]) {
          if (raw[source] case final Object value) {
            fields[target] = value;
          }
        }
        var changed = false;
        for (final key in {
          ..._numbers,
          ..._labels.keys,
          'is_busy',
          'is_fighting',
        }) {
          final rawValue = fields[key];
          final value = switch (key) {
            'is_busy' || 'is_fighting' => _bool(rawValue),
            _ when _numbers.contains(key) => _number(rawValue),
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
      case 'GMCP.Move':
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
      case 'GMCP.Combat':
        final id = playerId(raw['id']);
        event =
            _opponentVitals(id == _selfId ? '' : id, raw) ??
            const GameEvent(EventKind.combat, '');
      case 'GMCP.Buff':
        if (_bool(raw['is_end']) case final bool ended) {
          fields['is_end'] = ended;
        }
      case 'GMCP.Message':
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

  static GameEvent? _opponentVitals(String id, GmcpFields raw) {
    if (id.isEmpty) {
      return null;
    }
    final current = _number(raw['qi']);
    final maximum = _number(raw['max_qi']);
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
        _number(raw['eff_qi']) ?? maximum,
      ),
    );
  }

  List<CharacterValue> get playerValues => [
    for (final (label, key, maximum, limit) in _vitals)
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
    for (final entry in _labels.entries)
      if (_status[entry.key] case final Object value)
        CharacterValue(entry.value, '$value', '', null),
  ];
}
