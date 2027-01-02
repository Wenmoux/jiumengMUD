// [INPUT]: 无编号条目格式、用户路由和同源适配包。
// [OUTPUT]: 校验条目捕获组，为低版本配置补全缺少的只读查询。
// [POS]: ANSI 适配包的只读目录声明，解析由工作线程执行。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'ansi_adapter_rules.dart';

void _validateFacts(Map<String, dynamic> p) {
  adapterString(p['entryType'], 'facts.entryType', limit: 64);
  final formats = adapterList(p['formats'], 'facts.formats', 32);
  if (formats.isEmpty) throw const FormatException('facts 需要至少一种格式');
  for (final format in formats) {
    final row = adapterObject(format, {
      'headingPattern',
      'pattern',
      'name',
      'status',
      'defaultStatus',
    }, 'facts.format');
    if (row.containsKey('headingPattern')) {
      _pattern(row['headingPattern'], 'headingPattern');
    }
    final regex = compileMessageRegex(
      adapterString(row['pattern'], 'facts.pattern', limit: 512),
    );
    final groups = RegExp('(?:${regex.pattern})|').firstMatch('')!.groupCount;
    for (final key in ['name', 'status']) {
      final value = row[key];
      if (value is int) {
        _positive(value, 'facts.$key', groups);
      } else {
        adapterString(value, 'facts.$key', limit: 128);
      }
    }
    if (row.containsKey('defaultStatus')) {
      adapterString(row['defaultStatus'], 'defaultStatus', limit: 128);
    }
  }
}

extension AnsiFactRules on AnsiAdapterPackage {
  // 补全同源低版本包缺少的只读查询。用户已声明的解析器、命令和规则编号优先。
  AnsiAdapterPackage inheritFacts(AnsiAdapterPackage preset) {
    final additions = <Map<String, dynamic>>[];
    final definitions = <String, Map<String, dynamic>>{};
    final ids = rules.map((r) => r.id).toSet();
    for (final row
        in (preset.json['rules'] as List).cast<Map<String, dynamic>>()) {
      final key = row['parserRef'];
      final def = preset.parsers[key];
      if (key is! String ||
          def?['kind'] != 'facts' ||
          parsers.containsKey(key) ||
          ids.contains(row['id'])) {
        continue;
      }
      final exact = (row['match']['exact'] as List?)?.cast<String>();
      if (exact == null) continue;
      final commands = exact.where((cmd) => match(cmd) == null).toList();
      if (commands.isEmpty) continue;
      definitions[key] = def!;
      additions.add({
        ...row,
        'match': {'exact': commands},
      });
    }
    if (additions.isEmpty ||
        rules.length + additions.length > 256 ||
        parsers.length + definitions.length > 128) {
      return this;
    }
    final merged = {
      ...this.json,
      'parsers': {...parsers, ...definitions},
      'rules': [...this.json['rules'] as List, ...additions],
    };
    if (utf8.encode(jsonEncode(merged)).length > maxAnsiAdapterBytes) {
      return this;
    }
    return AnsiAdapterPackage.parse(merged);
  }
}
