// [INPUT]: 本人 hp/score 状态行与通过适配包校验的本人属性字段。
// [OUTPUT]: 属性采集状态、本人属性、等级、称号和中文道行原文。
// [POS]: 只采集本人查询。武学归为经验，缺项用已返回状态补足。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_rendition.dart';

class AnsiStatusObserver {
  final _values = <String, CharacterValue>{};
  bool _reading = false;
  bool get reading => _reading;
  CharacterValue? field(String name) => _values[name];
  List<CharacterValue> get values => _values.values.toList();
  List<CharacterValue> get primaryValues => [
    for (final name in const [
      '气血',
      '内力',
      '法力',
      '经验',
      '道行',
      '潜能',
      '精神',
      '精力',
      '修为',
      '体力',
      '修炼',
    ])
      ?_values[name],
  ].take(6).toList();
  static const _labels =
      r'中文姓名|中文名|姓名|名字|昵称|角色名|玩家名|等级|级别|称号|头衔|气血|体力|内力|精神|心神|精力|法力|潜能|战斗经验|经验|武学|修为|道行|修炼|食物|饮水|福缘|根骨|悟性|身法|臂力';
  static final _fields = RegExp(
    '[〖【]\\s*($_labels)\\s*[〗】]\\s*[：:]?\\s*'
    '|(?:^|[\\s┃║│｜])(姓\\s*名|$_labels)(?:\\s*[：:]\\s*|\\s+)',
  );
  static const _number = r'[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?';
  static final _vital = RegExp(
    '^$_number(?:\\s*/\\s*$_number)?(?!\\s*[/.,\\d])(?=\\s|[（(【\\[]|\$)',
  );
  void begin(String order, {required bool statusQuery}) {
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
      if (const {
        '中文姓名',
        '中文名',
        '姓名',
        '名字',
        '昵称',
        '角色名',
        '玩家名',
      }.contains(name)) {
        value = value.replaceFirst(RegExp(r'^\['), '').split(']').first.trim();
        value = value.split(RegExp(r'\s{2,}|\s+I\s*D\s*[：:]')).first;
        name = '姓名';
      } else if (const {'道行', '修为', '称号', '头衔', '等级', '级别'}.contains(name)) {
        value = value.split(RegExp(r'\s{2,}|[〖【]')).first.trim();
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
      name = switch (name) {
        '武学' || '战斗经验' => '经验',
        '心神' => '精神',
        '级别' => '等级',
        '头衔' => '称号',
        _ => name,
      };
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
}
