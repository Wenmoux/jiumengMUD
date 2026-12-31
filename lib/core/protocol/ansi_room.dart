// [INPUT]: ANSI 已完成行、房间与实体规则、方向词和动作模板。
// [OUTPUT]: 房名、区域、方向与进出动作、对象查看动作与等级标记。
// [POS]: 忽略输入暂存标记；提示符结束，下一房间清除旧对象。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../ansi_adapter_rules.dart' show AnsiLineRules;
import '../models.dart';

class AnsiRoomObserver {
  String area = '';
  final actors = <String>{};
  final items = <String>{};
  bool exitsKnown = false;
  bool _collecting = false;
  final _description = <String>[];
  final _objects = <GameAction>[];
  final _occurrences = <String, int>{};
  static final _object = RegExp(
    r'^(.+?)\s*[(（]([A-Za-z][A-Za-z0-9 _-]{0,79})[)）]'
    r'(\s*[(（][Ll][Vv]\.?\s*\d{1,9}[)）])?'
    r'(?:\s*[\[【][^\r\n]*[\]】])?\s*$',
  );
  static final _sgr = RegExp(r'\x1b\[[0-9;]*m');
  static final heading = RegExp(r'^[〖【\[「『]([^〗】\]」』\r\n]{1,40})[〗】\]」』]\s*$');
  static final _regionHeading = RegExp(
    r'^([\u3400-\u9fffA-Za-z0-9·]{1,40})\s+-\s*[(（]([\u3400-\u9fffA-Za-z0-9·]{1,40})[)）]$',
  );
  static final _pkuxkxHeading = RegExp(
    r'^[★☆∞㊣\s]*([^\[\]\r\n]{1,80}?)\s+-\s*'
    r'(?:\[[^\[\]\r\n]{1,36}\]\s*)+[★☆∞㊣\s]*$',
  );
  static final _exits = RegExp(r'^这里(?:明显|唯一)的出口是\s*(.+?)\s*[。.]$');
  static final _pkuxkxExits = RegExp(
    r'^这里(?:明显|唯一)的(?:出口|方向)(?:是|有)\s*(.+?)\s*[。.]$',
  );
  static final _labeledExits = RegExp(
    r'^(?:(?:唯一|明显)的\s*)?[〖【\[「『]\s*出口\s*[〗】\]」』]\s*[:：]\s*(.+?)\s*[。.]?$',
  );
  static String? _exitText(String line, {bool pkuxkx = false}) =>
      _labeledExits.firstMatch(line)?.group(1) ??
      (pkuxkx ? _pkuxkxExits : _exits).firstMatch(line)?.group(1);
  static bool _noExits(String line) =>
      line == '这里没有任何明显的出路。' || line == '这里没有任何明显的出口。';
  static bool exitLine(String line, {bool pkuxkx = false}) =>
      _noExits(line) ||
      _exitText(line, pkuxkx: pkuxkx) != null ||
      pkuxkx && line == '这里没有明显的出口。';

  static final _pkuxkxRegion = RegExp(r'^=[^=]{1,20}=\s*');
  static String? headingName(String line, {bool pkuxkx = false}) {
    final name = heading.firstMatch(line)?.group(1)?.trim();
    if (name == '输入时暂存讯息') return null;
    if (name != null) return name;
    final regionRoom = _regionHeading.firstMatch(line)?.group(1);
    if (!pkuxkx || regionRoom != null) return regionRoom;
    return _pkuxkxHeading
        .firstMatch(line)
        ?.group(1)
        ?.replaceFirst(_pkuxkxRegion, '')
        .trim();
  }

  static final _token = RegExp(
    r'^[A-Za-z\u3400-\u9fff][A-Za-z0-9_\-\u3400-\u9fff]{0,39}$',
  );
  static final _namedExit = RegExp(r'^(?:enter|out) [a-z][a-z0-9_-]{0,39}$');

  static List<GameAction> exitActions(
    Iterable<String> tokens, {
    bool named = false,
  }) {
    final commands = <String>{};
    for (final token in tokens) {
      final trimmed = token.trim();
      final command = named ? trimmed.toLowerCase() : trimmed;
      if (!_token.hasMatch(command) &&
          !(named && _namedExit.hasMatch(command))) {
        continue;
      }
      commands.add(command);
      if (commands.length >= 32) {
        break;
      }
    }
    return [
      for (final command in commands)
        GameAction(
          key: command,
          label: ansiDirectionLabels[command] ?? command,
          command: command,
        ),
    ];
  }

  ({
    String? room,
    List<GameAction>? exits,
    String? description,
    List<GameAction>? objects,
  })
  observe(
    String input, {
    String? visible,
    bool pkuxkx = false,
    AnsiLineRules? rules,
  }) {
    final plain = visible ?? input.replaceAll(_sgr, '');
    final line = plain.replaceFirst(RegExp(r'^>\s*'), '').trim();
    final name = rules?.heading(line) ?? headingName(line, pkuxkx: pkuxkx);
    if (name != null && name.isNotEmpty) {
      area = _regionHeading.firstMatch(line)?[2] ?? '';
      actors.clear();
      items.clear();
      exitsKnown = false;
      _collecting = true;
      _description.clear();
      _objects.clear();
      _occurrences.clear();
      return (
        room: name,
        exits: <GameAction>[],
        description: '',
        objects: <GameAction>[],
      );
    }
    if (_noExits(line) || pkuxkx && line == '这里没有明显的出口。') {
      exitsKnown = true;
      return (
        room: null,
        exits: <GameAction>[],
        description: _collecting ? _description.join('\n').trim() : null,
        objects: null,
      );
    }
    final description = rules?.exits(line) ?? _exitText(line, pkuxkx: pkuxkx);
    if (description == null) {
      if (plain.trim() == '>') {
        _collecting = false;
      } else if (_collecting && !exitsKnown && _description.length < 120) {
        _description.add(input);
        return (
          room: null,
          exits: null,
          description: _description.join('\n').trim(),
          objects: null,
        );
      } else if (_collecting && exitsKnown && _objects.length < 200) {
        final entity = rules?.entity(line);
        final match = entity == null ? _object.firstMatch(line) : null;
        if (entity != null || match != null) {
          final id = entity?.id ?? match![2]!.trim().toLowerCase();
          if (entity?.person == true || match?[3] != null) actors.add(id);
          if (entity?.person == false) items.add(id);
          final count = _occurrences.update(
            id,
            (n) => n + 1,
            ifAbsent: () => 1,
          );
          final target = count == 1 ? id : '$id $count';
          _objects.add(
            GameAction(
              key: id,
              label: entity?.label ?? match![1]!.trim(),
              command: 'look $target',
              menu: entity == null
                  ? const []
                  : rules!.actions(target, entity.person),
            ),
          );
          return (
            room: null,
            exits: null,
            description: null,
            objects: List.of(_objects),
          );
        }
      }
      return (room: null, exits: null, description: null, objects: null);
    }
    final tokens = description.split(
      RegExp(r'[、,，]|\s+(?:和|以及|and)\s+|(?<=[A-Za-z0-9_-])\s*和\s*'),
    );
    exitsKnown = true;
    return (
      room: null,
      description: _collecting ? _description.join('\n').trim() : null,
      objects: null,
      exits: exitActions(tokens, named: pkuxkx),
    );
  }

  void clear() {
    area = '';
    actors.clear();
    items.clear();
    exitsKnown = false;
    _collecting = false;
    _description.clear();
    _objects.clear();
    _occurrences.clear();
  }
}

const ansiDirectionLabels = {
  'north': '北',
  'south': '南',
  'east': '东',
  'west': '西',
  'northeast': '东北',
  'northwest': '西北',
  'southeast': '东南',
  'southwest': '西南',
  'up': '上',
  'down': '下',
  'in': '进入',
  'enter': '进入',
  'out': '离开',
  'northup': '北上',
  'northdown': '北下',
  'southup': '南上',
  'southdown': '南下',
  'eastup': '东上',
  'eastdown': '东下',
  'westup': '西上',
  'westdown': '西下',
};
