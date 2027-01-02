// [INPUT]: 本人状态查询、适配包 statusRules 和 ANSI 彩色行。
// [OUTPUT]: 属性采集状态、本人属性、等级、称号和通用主属性。
// [POS]: ANSI 状态观察器。字段集合、别名和主属性顺序由适配包提供。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import '../ansi_adapter_rules.dart';
import 'ansi_rendition.dart';

class AnsiStatusObserver {
  AnsiStatusObserver({AnsiStatusRules? rules}) : _rules = rules ?? _legacyRules;

  final _values = <String, CharacterValue>{};
  AnsiStatusRules _rules;
  bool _reading = false;

  set rules(AnsiStatusRules? value) => _rules = value ?? _legacyRules;
  bool get reading => _reading;
  CharacterValue? field(String name) => _values[name];
  List<CharacterValue> get values => _values.values.toList();

  List<CharacterValue> get primaryValues => [
    for (final name in _rules.primary) ?_values[_rules.aliases[name] ?? name],
  ].take(6).toList();

  RegExp get _fields {
    final labels = _rules.labels.map(RegExp.escape).join('|');
    return RegExp(
      '[〖【]\\s*($labels)\\s*[〗】]\\s*[：:]?\\s*'
      '|(?:^|[\\s┃║│｜])($labels)(?:\\s*[：:]\\s*|\\s+)',
    );
  }

  static const _number = r'[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?';
  static final _vital = RegExp('^' + _number + r'(?:\s*/\s*' + _number + r')?');

  void begin(String order, {bool statusQuery = true}) {
    _reading = statusQuery;
  }

  void observe(String raw) {
    if (!_reading) return;
    final plain = AnsiRendition.text(raw).trim();
    if (plain == '>') {
      _reading = false;
      return;
    }
    final fields = _fields.allMatches(plain).toList();
    for (var i = 0; i < fields.length; i++) {
      final match = fields[i];
      var name = (match[1] ?? match[2])!.replaceAll(RegExp(r'\s'), '');
      var value = plain
          .substring(
            match.end,
            i + 1 < fields.length ? fields[i + 1].start : plain.length,
          )
          .split(RegExp('[┃║│]'))
          .first
          .trim();
      if (_rules.identityLabels.contains(name)) {
        value = value.replaceFirst(RegExp(r'^\['), '').split(']').first.trim();
        value = value.split(RegExp(r'\s{2,}|\\s+I\\s*D\\s*[：:]')).first;
        name = '姓名';
      } else if (_rules.textLabels.contains(name)) {
        value = value.split(RegExp(r'\s{2,}|[〖【]|\r?\n')).first.trim();
      } else {
        final number = _vital.firstMatch(value);
        if (number == null) continue;
        value = number[0]!;
        if (value
            .replaceAll(',', '')
            .split('/')
            .any((part) => num.tryParse(part.trim())?.isFinite != true)) {
          continue;
        }
      }
      if (value.isEmpty) continue;
      name = _rules.aliases[name] ?? name;
      _update(name, value);
    }
  }

  void updateFields(Map<String, String> fields) => fields.forEach(_update);

  void _update(String name, String value) {
    if (value.trim().isEmpty) return;
    final pair = value.replaceAll(',', '').split('/');
    num? number(String text) {
      final result = num.tryParse(text.trim());
      return result != null && result.isFinite ? result : null;
    }

    _values[name] = CharacterValue(
      name,
      value,
      '',
      null,
      current: number(pair.first),
      maximum: pair.length == 2 ? number(pair.last) : null,
    );
  }

  void clear() {
    _reading = false;
    _values.clear();
  }

  static const _legacyRules = AnsiStatusRules(
    labels: [
      '中文姓名',
      '中文名',
      '姓名',
      '名字',
      '昵称',
      '角色名',
      '玩家名',
      '等级',
      '级别',
      '称号',
      '头衔',
      '气血',
      '体力',
      '内力',
      '精神',
      '心神',
      '精力',
      '法力',
      '潜能',
      '战斗经验',
      '经验',
      '武学',
      '修为',
      '道行',
      '修炼',
      '食物',
      '饮水',
      '福缘',
      '根骨',
      '悟性',
      '身法',
      '臂力',
    ],
    identityLabels: {'中文姓名', '中文名', '姓名', '名字', '昵称', '角色名', '玩家名'},
    textLabels: {'道行', '修为', '称号', '头衔', '等级', '级别'},
    aliases: {'武学': '经验', '战斗经验': '经验', '心神': '精神', '级别': '等级', '头衔': '称号'},
    primary: ['气血', '内力', '法力', '经验', '道行', '潜能', '精神', '精力', '修为', '体力', '修炼'],
  );
}
