// [INPUT]: 完整 ZJ 帧、共享事件类型和用户频道归属。
// [OUTPUT]: ZJ 语义事件、出口标签、对象标识、ZjStatus 属性帧与命令编码。
// [POS]: ZJ 帧号、字段顺序和线路分隔规则的唯一解释层；识别 008/009 行囊菜单。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import '../models.dart';
import 'channel_rules.dart';

part 'zj_inventory.dart';

const meridianPoints = <String, List<String>>{
  '带脉': [
    '带脉',
    '五枢',
    '维',
    '天冲',
    '浮白',
    '头窍阴',
    '完骨',
    '本神',
    '阳白',
    '头临泣',
    '目窗',
    '正营',
    '承灵',
    '脑空',
    '外丘',
    '光明',
    '阳辅',
    '悬钟',
    '丘墟',
  ],
  '冲脉': [
    '会阴',
    '阴交',
    '气冲',
    '横骨',
    '大赫',
    '气',
    '四满',
    '中注',
    '肓俞',
    '商曲',
    '石关',
    '阴都',
    '通谷',
    '幽门',
    '关门',
    '太乙',
    '滑肉门',
    '天枢',
    '外陵',
    '大巨',
    '水道',
    '归来',
    '水突',
    '气舍',
  ],
  '阴维脉': [
    '府舍',
    '大横',
    '阳交',
    '腹哀',
    '期门',
    '廉泉',
    '天突',
    '极泉',
    '青灵',
    '少海',
    '冲门',
    '灵道',
    '通里',
    '阴郄',
    '神门',
    '少府',
    '少冲',
    '筑宾',
  ],
  '阳维脉': [
    '金门',
    '阳交',
    '臑俞',
    '天髎',
    '肩井',
    '头维',
    '本神',
    '阳白',
    '头临泣',
    '目窗',
    '正营',
    '承灵',
    '脑空',
    '风池',
    '风府',
    '哑门',
    '云门',
    '尺泽',
    '孔最',
    '列缺',
    '经渠',
    '太渊',
    '鱼际',
    '少商',
  ],
  '阴跷脉': [
    '然谷',
    '照海',
    '交信',
    '阴谷',
    '横谷',
    '气冲',
    '乳根',
    '盆缺',
    '人迎',
    '睛明',
    '不容',
    '梁门',
    '横鼻',
    '足三里',
    '丰隆',
    '解溪',
    '冲阳',
    '属兑',
  ],
  '阳跷脉': [
    '申脉',
    '仆参',
    '跗阳',
    '居髎',
    '臑俞',
    '肩髃',
    '巨骨',
    '地仓',
    '巨髎',
    '承泣',
    '风池',
    '攒竹',
    '眉冲',
    '曲差',
    '五处',
    '承光',
    '通天',
    '络却',
    '玉枕',
    '天柱',
    '承山',
    '飞扬',
    '昆仑',
  ],
  '手三阳经': [
    '迎香',
    '禾髎',
    '扶突',
    '天鼎',
    '巨骨',
    '手五里',
    '阳溪',
    '商阳',
    '丝竹空',
    '角孙',
    '天牖',
    '肩髎',
    '清冷渊',
    '四渎',
    '中渚',
    '关冲',
    '听宫',
    '颧髎',
    '天容',
    '天窗',
    '天宗',
    '小海',
    '后溪',
    '少泽',
  ],
  '手三阴经': [
    '天府',
    '尺泽',
    '孔最',
    '列缺',
    '经渠',
    '太渊',
    '鱼际',
    '少商',
    '天池',
    '曲泽',
    '郄门',
    '间使',
    '内关',
    '大陵',
    '劳宫',
    '中冲',
    '极泉',
    '少海',
    '灵道',
    '通里',
    '阴郄',
    '神门',
    '少府',
    '少冲',
  ],
};

/// Screens depend on events; a protocol adapter owns the wire format.
abstract interface class GameProtocol {
  String get id;

  List<GameEvent> decode(String text);

  String encodeCommand(String command, {required String lineEnding});
}

class ZjProtocol implements GameProtocol {
  static const escape = '\x1b';
  static const scrollActions = [
    GameAction(key: 'previous', label: '上一页', command: 'b'),
    GameAction(key: 'next', label: '下一页', command: 'n'),
  ];
  static final _frameStart = RegExp(r'\x1b(\d{3})');
  static final _gridPrefix = RegExp(r'^\$(\d+)(?:,\d+)*#');
  static final _menuStart = RegExp(r'\x1b020');

  @override
  String get id => 'zj';

  @override
  List<GameEvent> decode(String text) {
    final bareStatus = RegExp(r'^\s*012(?=\$[\d,]+#)').firstMatch(text);
    if (bareStatus != null) {
      text = '$escape${text.substring(bareStatus.end - 3)}';
    }
    if (text.trimLeft().startsWith('{')) {
      final items = _decodeBag(text);
      if (items != null) {
        return [GameEvent(EventKind.panel, '', inventory: items)];
      }
    }
    final events = <GameEvent>[];
    int? code;
    var start = 0;
    for (final match in _frameStart.allMatches(text)) {
      final next = int.parse(match.group(1)!);
      if (next == 20 &&
          {6, 8, 9, 21}.contains(code) &&
          match.start > 0 &&
          text[match.start - 1] == ':') {
        continue;
      }
      if (code != null || match.start > start) {
        events.add(_event(code, text.substring(start, match.start)));
      }
      code = next;
      start = match.end;
    }
    if (code != null || start < text.length) {
      events.add(_event(code, text.substring(start)));
    }
    return events;
  }

  static GameEvent _event(int? code, String body) {
    final kind = switch (code) {
      0 => EventKind.control,
      2 => EventKind.room,
      3 => EventKind.exits,
      4 => EventKind.description,
      5 => EventKind.objects,
      6 => EventKind.shortcuts,
      1 || 7 || 8 || 9 || 10 || 13 || 20 => _semanticPanel(body),
      11 || 286 => EventKind.map,
      12 => EventKind.status,
      14 => EventKind.requestCommand,
      15 => EventKind.notice,
      16 || 17 => EventKind.combat,
      21 => EventKind.titleActions,
      22 => EventKind.objectVitals,
      100 => EventKind.chat,
      903 => EventKind.removeExit,
      913 => EventKind.clearExits,
      905 => EventKind.removeObject,
      _ => EventKind.text,
    };
    final content = switch (code) {
      12 => body.replaceFirst(_gridPrefix, ''),
      905 => _objectId(body),
      _ => body,
    };
    final actions = switch (code) {
      3 || 5 || 6 || 8 || 9 || 20 || 21 => _actions(code!, body),
      _ => const <GameAction>[],
    };
    final meridians = code == 1 || code == 7 || code == 8 || code == 9
        ? parseMeridians(body)
        : null;
    final panelPart = switch (code) {
      1 => PanelPart.inputTemplate,
      7 => PanelPart.body,
      8
          when actions.isNotEmpty &&
              actions.every((a) => _inventoryPage.hasMatch(a.command)) =>
        PanelPart.inventoryCategories,
      8 => PanelPart.primaryActions,
      9 => PanelPart.secondaryActions,
      11 || 286 => PanelPart.map,
      13 => PanelPart.scroll,
      _ => null,
    };
    return GameEvent(
      kind,
      content,
      actions: actions,
      code: code,
      panelPart: panelPart,
      confirmation: code == 10 ? _decodeConfirmation(body) : null,
      columns: code == 8 || code == 9 || code == 20 ? _columns(body) : null,
      objectVitals: code == 22 ? _objectVitals(body) : null,
      meridians: meridians,
    );
  }

  static EventKind _semanticPanel(String body) {
    if (body.contains('装备了下列物品') || body.startsWith('装备展示')) {
      return EventKind.equipment;
    }
    if (parseMeridians(body) != null) return EventKind.meridians;
    return EventKind.panel;
  }

  static int? _columns(String body) {
    final first = _gridPrefix.firstMatch(body)?.group(1);
    final columns = first == null ? null : int.tryParse(first);
    return columns != null && columns > 0 ? columns.clamp(1, 4) : null;
  }

  static ObjectVitals? _objectVitals(String body) {
    final fields = body.split(r'$zj#');
    if (fields.length < 2) return null;
    final id = _objectId(fields.first);
    if (id.isEmpty) return null;
    final values = fields[1]
        .split(':')
        .map((part) => num.tryParse(part.trim()))
        .toList();
    if (values.length < 2 ||
        values.take(3).any((number) => number == null || !number.isFinite)) {
      return null;
    }
    final current = values[0]!;
    final maximum = values[1]!;
    final limit = values.length > 2 ? values[2]! : maximum;
    if (maximum <= 0 || limit <= 0) return null;
    return ObjectVitals(
      id,
      current.clamp(0, limit),
      maximum.clamp(0, limit),
      limit,
    );
  }

  static String _objectId(String target) =>
      target.trim().replaceFirst(RegExp(r'^look\s+'), '').trim();

  static List<GameAction> _actions(int code, String body) {
    final grid = _gridPrefix.firstMatch(body);
    final entries = body
        .substring(grid?.end ?? 0)
        .split(code == 20 ? r'$z2#' : r'$zj#');
    final result = <GameAction>[];
    for (final entry in entries) {
      final separator = code == 20 ? '|' : ':';
      final first = _separatorOutsideStyle(entry, separator);
      if (first < 1) continue;
      final head = entry.substring(0, first);
      final tail = entry.substring(first + 1);
      if (code == 20) {
        if (head.trim().isNotEmpty &&
            tail.trim().isNotEmpty &&
            !tail.contains(escape)) {
          result.add(GameAction(key: head, label: head, command: tail));
        }
      } else if (code == 8 || code == 9) {
        final label = head.replaceAll(r'$br#', '\n');
        final subtitleAt = label.indexOf('|');
        if (tail.isEmpty) continue;
        result.add(
          _button(
            head,
            subtitleAt < 0 ? label : label.substring(0, subtitleAt),
            tail,
            subtitle: subtitleAt < 0 ? null : label.substring(subtitleAt + 1),
          ),
        );
      } else if (code == 5) {
        final target = tail.trim();
        final id = _objectId(target);
        if (id.isNotEmpty) {
          result.add(
            GameAction(
              key: id,
              label: head,
              command: RegExp(r'^look\s+').hasMatch(target)
                  ? target
                  : 'look $target',
            ),
          );
        }
      } else if (code == 3) {
        final key = head;
        final second = _separatorOutsideStyle(tail, ':');
        final command = compassDirection(key) != null && second >= 0
            ? tail.substring(second + 1)
            : key;
        final label = second < 0 ? tail : tail.substring(0, second);
        if (command.isNotEmpty) {
          result.add(
            GameAction(
              key: key,
              label: label.replaceAll(r'$br#', '\n'),
              command: command,
            ),
          );
        }
      } else if (code == 6) {
        final second = _separatorOutsideStyle(tail, ':');
        if (second < 0) continue;
        final command = tail.substring(second + 1);
        final label = tail
            .substring(0, second)
            .replaceAll(r'$br#', '\n')
            .split('|')
            .first;
        final action = _button(head, label, command);
        if (command.contains(escape) && action.menu.isEmpty) continue;
        if (command.isNotEmpty && visibleText(label).trim().isEmpty) continue;
        result.add(action);
      } else if (tail.isNotEmpty) {
        result.add(_button(head, head, tail));
      }
    }
    return List.unmodifiable(result);
  }

  static int _separatorOutsideStyle(String text, String separator) {
    var at = text.indexOf(separator);
    if (at < 0) return -1;
    for (final style in gameTextControl.allMatches(text)) {
      if (style.start > at) break;
      if (style.end > at) at = text.indexOf(separator, style.end);
      if (at < 0) break;
    }
    return at;
  }

  static GameAction _button(
    String key,
    String label,
    String command, {
    String? subtitle,
  }) {
    final nested = _menuStart.firstMatch(command);
    return GameAction(
      key: key,
      label: label,
      subtitle: subtitle,
      command: nested == null ? command : command.substring(0, nested.start),
      menu: nested == null
          ? const []
          : _actions(20, command.substring(nested.end)),
    );
  }

  @override
  String encodeCommand(String command, {required String lineEnding}) =>
      '$command$lineEnding';
}

/// 仅在服务端同时给出八脉或完整穴位计数时结构化，普通正文继续原样显示。
MeridianProfile? parseMeridians(String source) {
  final compact = source.replaceAll(RegExp(r'\s+'), '');
  if (compact.contains('奇经八脉属性') && compact.contains('目前打通穴脉加成')) {
    final bonuses = <(String, String)>[];
    for (final line
        in source.replaceAll(r'$br#', '\n').split(RegExp(r'\r?\n'))) {
      final separator = RegExp(r'[：:]').firstMatch(line);
      final at = separator?.start ?? -1;
      final name = at < 0
          ? ''
          : line.substring(0, at).replaceAll(RegExp(r'\s'), '');
      if (meridianPoints.containsKey(name)) {
        bonuses.add((name, line.substring(at + 1).trim()));
      }
    }
    final names = bonuses.map((item) => item.$1).toSet();
    if (bonuses.length == 8 && names.length == 8) {
      return MeridianProfile(bonuses: List.unmodifiable(bonuses));
    }
  }
  final heading = RegExp(r'[\[【](.+?)[\]】]\s*共\s*(\d+)\s*个穴道')
      .firstMatch(source);
  final count = RegExp(r'已经冲开\s*(\d+)\s*个\s*还有\s*(\d+)\s*个未冲开')
      .firstMatch(source);
  if (heading == null || count == null) return null;
  final name = heading.group(1)!.trim();
  final points = meridianPoints[name];
  final total = int.tryParse(heading.group(2)!);
  final opened = int.tryParse(count.group(1)!);
  final closed = int.tryParse(count.group(2)!);
  if (total == null ||
      opened == null ||
      closed == null ||
      total < 1 ||
      total > 100 ||
      opened < 0 ||
      opened > total ||
      closed != total - opened) {
    return null;
  }
  if (points == null || points.length != total || count.start <= heading.end) {
    return null;
  }
  final rawNames = source
      .substring(heading.end, count.start)
      .replaceAllMapped(RegExp(r'\x1b\[[0-9;]*m'), (_) => '')
      .replaceAll(r'$br#', ' ')
      .replaceAll(RegExp(r'\s+'), ' ');
  final names = RegExp(r'([^\s]+?)穴')
      .allMatches(rawNames)
      .map((match) => match.group(1)!)
      .toList();
  if (names.length != total ||
      List.generate(
        total,
        (index) => names[index] == points[index],
      ).contains(false)) {
    return null;
  }
  return MeridianProfile(
    channels: [
      (
        name,
        [for (var i = 0; i < names.length; i++) (names[i], i < opened)],
        opened,
        source.substring(count.end).trim(),
      ),
    ],
  );
}

class ZjStatus {
  ZjStatus(this.source) : values = List.unmodifiable(parseStatus(source)) {
    primary = List.unmodifiable(primaryStatusValues(values));
  }
  final String source;
  final List<CharacterValue> values;
  late final List<CharacterValue> primary;
}

List<CharacterValue> parseStatus(String input) {
  if (input.isEmpty) return const [];
  final content = input.replaceFirst(RegExp(r'^\$[0-9,]+#'), '');
  final embedded = RegExp(r'^(.*?)([万亿兆京]?)\.(\d+)$');
  final textField = RegExp(r'^([^：]+)：(.+)$');
  const units = {
    '万': 10000,
    '亿': 100000000,
    '兆': 1000000000000,
    '京': 10000000000000000,
  };
  return content
      .split('║')
      .map((field) {
        final parts = normalizeGameColors(field).split(':');
        if (parts.length < 3) return null;
        final rawName = visibleText(parts.first).trim();
        final absolute = rawName.startsWith('·');
        final label = absolute ? rawName.substring(1) : rawName;
        final match = embedded.firstMatch(label);
        final text = parts[1] == '100/100' ? textField.firstMatch(label) : null;
        final legacyName =
            parts[1].isNotEmpty &&
            num.tryParse(parts[1].replaceAll(',', '')) == null &&
            (label == '姓名' || label == '名字' || label == '角色名');
        final name = text?.group(1) ?? match?.group(1) ?? label;
        final displayName = text?.group(2) ?? (legacyName ? parts[1] : null);
        if (name.isEmpty) return null;
        final unit = match?.group(2) ?? '';
        final domain = visibleText(parts[1]);
        final rawValues = domain.split('/');
        final display =
            displayName ??
            text?.group(2) ??
            (absolute && match != null
                ? '${match.group(3)}$unit'
                : unit.isEmpty
                ? parts[1]
                : rawValues.map((v) => '$v$unit').join('/'));
        num? number(String? value) {
          if (value == null || text != null) return null;
          final normalized = value.replaceAll(',', '').trim();
          if (normalized.isEmpty) return null;
          final suffix = units[normalized[normalized.length - 1]];
          final numeric = num.tryParse(
            suffix == null
                ? normalized
                : normalized.substring(0, normalized.length - 1),
          );
          return numeric == null || !numeric.isFinite
              ? null
              : numeric * (suffix ?? units[unit] ?? 1);
        }

        final command = parts.length > 3 ? parts.sublist(3).join(':') : null;
        return CharacterValue(
          name,
          display,
          parts[2],
          command == null || command.isEmpty ? null : command,
          current: number(
            absolute && match != null ? match.group(3) : rawValues.first,
          ),
          maximum: number(
            absolute || rawValues.length < 2 ? null : rawValues[1],
          ),
          limit: number(absolute || rawValues.length < 3 ? null : rawValues[2]),
        );
      })
      .whereType<CharacterValue>()
      .toList(growable: false);
}

final _statusSuffix = RegExp(r'[.：:]');

List<CharacterValue> primaryStatusValues(List<CharacterValue> values) {
  final byName = <String, CharacterValue>{};
  for (final value in values) {
    final end = value.name.indexOf(_statusSuffix);
    final name = (end < 0 ? value.name : value.name.substring(0, end)).trim();
    byName.putIfAbsent(name, () => value);
  }
  const defaults = ['气血', '内力', '精神', '精力', '修为', '潜能'];
  const identity = {'姓名', '名字', '角色名', '称号', '等级'};
  final available = byName.keys.where((name) => !identity.contains(name));
  // 主栏优先展示服务器提供操作的属性，其余字段仍可在状态显示中选用。
  final actionable = available.where((name) => byName[name]!.command != null);

  final keys =
      defaults.every(byName.containsKey) ||
          byName.containsKey('气血') &&
              byName.containsKey('内力') &&
              available.length < 6
      ? defaults
      : {...actionable, ...available, ...defaults}.take(6);
  return [
    for (final key in keys) byName[key] ?? CharacterValue(key, '—', '', null),
  ];
}

final _channelPrefix = RegExp(r'^(?:【([^】]+)】|\[([^\]]+)\])');
final _speaker = RegExp(r'^[^：:\n]{1,60}[：:]');
String? zjChannelName(String input) {
  final tag = _channelPrefix.firstMatch(visibleText(input).trimLeft());
  return (tag?[1] ?? tag?[2])?.trim();
}

ChatCategory? zjChatCategory(
  String input,
  Map<String, ChatCategory?> overrides,
) {
  final text = visibleText(input).trim();
  final tag = _channelPrefix.firstMatch(text);
  final name = (tag?[1] ?? tag?[2])?.trim();
  if (name != null) {
    if (overrides.containsKey(name)) return overrides[name];
    if (overrides.isNotEmpty) {
      final pattern = matchingChannelWildcard(name, overrides);
      if (pattern != null) return overrides[pattern];
    }
    switch (name.toLowerCase()) {
      case '系统' || '系统提示' || '提示' || '通知' || '公告' || '新闻' || 'system':
        return ChatCategory.system;
      case '谣言' || '江湖谣言' || 'rumor':
        return ChatCategory.rumor;
      case '活动':
        return ChatCategory.activity;
      case '世界' ||
          '闲聊' ||
          '异域' ||
          'chat' ||
          'world' ||
          'ic' ||
          '同门' ||
          '门派' ||
          '帮派' ||
          '私聊' ||
          '交易' ||
          '拍卖' ||
          '队伍' ||
          '附近':
        return ChatCategory.player;
    }
    if (overrides.containsKey('*')) return overrides['*'];
  }
  final body = text.substring(tag?.end ?? 0).trimLeft();
  return _speaker.hasMatch(body) ? ChatCategory.player : ChatCategory.system;
}

ChatCategory classifyChat(String input) => zjChatCategory(input, const {})!;
