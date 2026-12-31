// [INPUT]: 幻想國度 Evennia 房间、实体、人物和战斗消息。
// [OUTPUT]: 投影场景与状态。NPC 主操作直达查看，信笺按目标读取交互动作。
// [POS]: 单连接投影，复用旧梦的方向、场景动作与属性契约。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_room.dart';
import 'gmcp_protocol.dart';

const fantatopiaAttributes = {
  'vitality': '体魄',
  'strength': '臂力',
  'agility': '身法',
  'constitution': '根骨',
  'spirit': '灵性',
  'comprehension': '悟性',
  'willpower': '心志',
  'perception': '感知',
  'presence': '魅力',
  'dexterity': '技巧',
};

const fantatopiaIdentity = {
  'origin': '出身',
  'personality': '性格',
  'talent': '天赋',
  'sect': '门派',
  'sect_role': '门派地位',
  'master': '师父',
  'alignment': '正邪',
  'reputation': '声望',
  'age': '年龄',
};

String _text(Object? value) =>
    value is String && value.length <= 256 ? GmcpMessage.cleanText(value) : '';

final _command = RegExp(
  r'^(?:look|ask|list|learn|work|consider|study|wield|unwield|wear|unwear|remove|lit|read|examine|skills|help|get|buy)(?: [A-Za-z0-9_#\-\u3400-\u9fff]+)*$',
);

bool _allowed(Object? command) =>
    command is String && command.length <= 256 && _command.hasMatch(command);

List<GameAction> fantatopiaActions(Object? raw) {
  final actions = <String, GameAction>{};
  void collect(Object? list, String prefix) {
    if (list is! List) return;
    for (final item in list.take(64).whereType<Map>()) {
      if (actions.length == 64) return;
      final label = _text(item['label']);
      if (label.isEmpty) continue;
      final kind = item['kind'];
      if (kind == 'submenu' && prefix.isEmpty) {
        collect(item['submenu'], '$label · ');
      } else if (kind == 'safe' || kind == null) {
        final command = item['cmd'];
        if (command is! String || !_allowed(command)) continue;
        actions[command] = GameAction(
          key: command,
          label: '$prefix$label',
          command: command,
        );
      }
    }
  }

  collect(raw, '');
  return actions.values.toList(growable: false);
}

class FantatopiaProjection {
  static const _resources = {
    'hp': '气血',
    'neili': '内力',
    'fali': '法力',
    'focus': '精神',
    'stamina': '体力',
    'satiety': '食物',
    'hydration': '饮水',
  };
  static const _attributes = {
    'name': '姓名',
    'name_en': '英文名',
    'level': '等级',
    'insight': '潜能',
    'wealth': '钱财（铜）',
    ...fantatopiaAttributes,
  };
  static const _conditions = {
    'wound_level': '外伤',
    'internal_injury': '内伤',
    'mind_drain': '心神耗损',
    'cold_injury': '寒伤',
  };

  final _status = <String, CharacterValue>{};
  final _maxima = <String, num>{};
  final _entities = <String, List<({String ref, GameAction action})>>{};
  final _exitsDetail = <String, String>{};
  List<ObjectVitals> _attackers = const [];
  ObjectVitals? _target;
  String room = '', roomId = '', area = '', instanceName = '';
  int depth = 0, depthTotal = 0;
  bool inInstance = false;
  List<GameAction> exits = const [];
  List<GameAction> objects = const [];
  Set<String> itemKeys = const {};
  bool fighting = false, busy = false;
  String combatMode = '', targetName = '';
  Map<String, ObjectVitals> objectVitals = const {};

  ObjectVitals? vitalsFor(String id) => objectVitals[id];
  ({String ref, GameAction action})? npcFor(String order) {
    final target = order.toLowerCase();
    return _entities['npcs']?.where((row) {
      final actor = row.action;
      return actor.command.toLowerCase() == target ||
          'look ${actor.label.toLowerCase()}' == target ||
          row.ref.isNotEmpty && 'look ${row.ref}' == target;
    }).singleOrNull;
  }

  List<CharacterValue> get statusValues => _status.values.toList();
  List<CharacterValue> get primaryPlayerStatus => [
    for (final label in const ['气血', '内力', '法力', '精神', '体力', '潜能'])
      ?_status[label],
  ];

  void reset() {
    _status.clear();
    _maxima.clear();
    _clearRoom();
  }

  void _clearRoom() {
    room = roomId = area = instanceName = '';
    depth = depthTotal = 0;
    inInstance = false;
    _entities.clear();
    _exitsDetail.clear();
    exits = objects = const [];
    itemKeys = const {};
    _endCombat();
  }

  bool apply(String topic, List<dynamic> args, Map<String, dynamic> data) {
    switch (topic) {
      case 'room_info':
        return _roomInfo(data);
      case 'room_exits':
        _setExits(args);
      case 'room_entities':
        _roomEntities(data);
      case 'char_stats':
        _mergeFields(data, _attributes);
        if (data['identity'] case final Map identity) {
          _mergeFields(identity, fantatopiaIdentity);
        }
      case 'char_vitals':
        _vitals(data);
        _mergeFields(data, _conditions);
      case 'char_combat':
        _combat(data);
      default:
        return false;
    }
    return true;
  }

  bool _roomInfo(Map<String, dynamic> data) {
    final name = _text(data['name']);
    if (name.isEmpty) return false;
    final instance = _text(data['instance']);
    final stable = _text(data['room_id']);
    final number = data['num'];
    final fallback = number is int ? '$number' : name;
    final id = instance.isNotEmpty
        ? '$instance:$fallback'
        : stable.isNotEmpty
        ? stable
        : fallback;
    if (id != roomId) _clearRoom();
    roomId = id;
    room = name;
    area = _text(data['area']);
    inInstance = instance.isNotEmpty;
    instanceName = _text(data['instance_name']);
    depth = data['depth'] is int ? data['depth'] as int : 0;
    depthTotal = data['depth_total'] is int ? data['depth_total'] as int : 0;
    if (data['exits_detail'] case final Map details) {
      _exitsDetail.clear();
      for (final direction in ansiDirectionLabels.keys) {
        if (details[direction] case final Map destination) {
          final title = _text(destination['name']);
          if (title.isNotEmpty) _exitsDetail[direction] = title;
        }
      }
    }
    if (data['exits'] case final Map directions) {
      _setExits(directions.keys);
    }
    return true;
  }

  void _setExits(Iterable<dynamic> directions) {
    final commands = directions.whereType<String>().where(
      ansiDirectionLabels.containsKey,
    );
    exits = [
      for (final exit in AnsiRoomObserver.exitActions(commands))
        GameAction(
          key: exit.key,
          command: exit.command,
          label: exit.label,
          subtitle: _exitsDetail[exit.key],
        ),
    ];
  }

  void _roomEntities(Map<String, dynamic> data) {
    for (final group in const ['npcs', 'players', 'items']) {
      final rows = data[group];
      if (rows is! List) continue;
      final entries = <({String ref, GameAction action})>[];
      final seen = <String>{};
      for (final row in rows.take(200).whereType<Map>()) {
        final key = _text(row['key']);
        final ref = _text(row['ref']);
        final shortName = _text(row['name_zh']);
        final name = shortName.isEmpty ? _text(row['name']) : shortName;
        if (name.isEmpty || key.isEmpty) continue;
        final id = seen.add(key) ? key : ref;
        if (id.isEmpty) continue;
        final menu = fantatopiaActions(row['actions']);
        final look = menu.where((item) => item.command.startsWith('look '));
        final command = look.firstOrNull?.command ?? 'look $key';
        entries.add((
          ref: ref,
          action: GameAction(
            key: id,
            label: name,
            command: _allowed(command) ? command : '',
            menu: menu,
          ),
        ));
      }
      _entities[group] = entries;
    }
    objects = [
      for (final group in _entities.entries)
        for (final actor in group.value.map((row) => row.action))
          if (group.key == 'npcs' && actor.command.isNotEmpty)
            GameAction(
              key: actor.key,
              label: actor.label,
              command: actor.command,
            )
          else
            actor,
    ];
    itemKeys =
        _entities['items']?.map((row) => row.action.key).toSet() ?? const {};
    _linkVitals();
  }

  void _mergeFields(Map data, Map<String, String> fields) {
    for (final entry in fields.entries) {
      if (!data.containsKey(entry.key)) continue;
      final raw = data[entry.key];
      final number = raw is num && raw.isFinite ? raw : null;
      final text = number == null ? _text(raw) : '$number';
      if (text.isEmpty) {
        _status.remove(entry.value);
      } else {
        _status[entry.value] = CharacterValue(
          entry.value,
          text,
          '',
          null,
          current: number,
        );
      }
    }
  }

  void _vitals(Map<String, dynamic> data) {
    for (final resource in _resources.entries) {
      final label = resource.value;
      final maximum = data['${resource.key}_max'];
      if (maximum is num && maximum.isFinite) _maxima[label] = maximum;
      final upper = _maxima[label];
      final current = data[resource.key] ?? _status[label]?.current;
      if (current is! num || !current.isFinite) continue;
      _status[label] = CharacterValue(
        label,
        upper == null ? '$current' : '$current/$upper',
        '',
        null,
        current: current,
        maximum: upper,
        limit: upper,
      );
    }
  }

  void _endCombat() {
    fighting = busy = false;
    combatMode = targetName = '';
    _target = null;
    _attackers = const [];
    objectVitals = const {};
  }

  void _combat(Map<String, dynamic> data) {
    if (data['active'] == false) {
      _endCombat();
      return;
    }
    if (data['active'] == true) fighting = true;
    if (!fighting) return;
    if (data['busy'] case final bool value) busy = value;
    if (data.containsKey('mode')) combatMode = _text(data['mode']);
    final target = data['target'];
    final attackers = data['attackers'];
    if (data.containsKey('target')) {
      targetName = target is Map
          ? _text(target['name_zh'] ?? target['name'])
          : '';
      _target = target is Map ? _opponent(target) : null;
    }
    if (attackers is List) {
      _attackers = [
        for (final actor in attackers.take(64).whereType<Map>())
          ?_opponent(actor),
      ];
    }
    _linkVitals();
  }

  ObjectVitals? _opponent(Map actor) {
    final ref = _text(actor['ref']);
    final id = ref.isEmpty ? _text(actor['key']) : ref;
    final hp = actor['hp'];
    final maximum = actor['hp_max'];
    if (id.isEmpty ||
        hp is! num ||
        !hp.isFinite ||
        maximum is! num ||
        !maximum.isFinite ||
        maximum <= 0) {
      return null;
    }
    return ObjectVitals(id, hp, maximum, maximum);
  }

  void _linkVitals() {
    final linked = <String, ObjectVitals>{};
    final byRef = {
      for (final item in [..._attackers, ?_target]) item.id: item,
    };
    for (final group in _entities.values) {
      for (final row in group) {
        final id = row.action.key;
        final vitals = byRef[row.ref] ?? byRef[id];
        if (vitals != null) {
          linked[id] = ObjectVitals(
            id,
            vitals.current,
            vitals.maximum,
            vitals.limit,
          );
        }
      }
    }
    objectVitals = linked;
  }
}
