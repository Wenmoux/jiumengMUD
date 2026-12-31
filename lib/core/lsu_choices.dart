// [INPUT]: 手动按钮、跨模块别名索引、带标题的单选和确认脚本。
// [OUTPUT]: 过滤取消项，保留原序号与模块，各手动入口独立进入脚本校验。
// [POS]: 导入阶段拆分顶层选项。运行中遇到的交互仍由别名编译器拒绝。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'legacy_triggers.dart';

final _lsuChoiceStart = RegExp(
  r'^#(?:yesno|pi(?:ck)?)\b',
  caseSensitive: false,
);
final _lsuChoiceToken = RegExp(r'#(?:yesno|pi(?:ck)?)\b', caseSensitive: false);
final _pickOne = RegExp(r'^#pi(?:ck)?\s+o:1(?=\s|\{|$)', caseSensitive: false);
final _choicePrefix = RegExp(
  r'''^("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[\w\u3400-\u9fff、·，（）()-]+)\s*[:：](?!:)\s*''',
);
final _choiceTitle = RegExp(r'^[\u3400-\u9fff0-9、·，（）() -]{1,24}$');
final _declineChoice = RegExp(
  r'^(?:否|取消|放弃|返回|不开始|不启程|否定|拒绝|暂不|算了|退出|关闭窗口|不执行|不启动|不要|不用|no|cancel|back)(?:[。！!？?]|操作|任务|选择|上一步|上级|菜单|启动|这次|本次|执行|本次任务)*$',
  caseSensitive: false,
);
final _dismissOnly = RegExp(
  r'''^(?:#(?:mess|sh|show|echo|say)(?:\s+.*)?|#(?:stop|ab|abort|finish)|quit|[\w\u3400-\u9fff.:]+\s*=\s*(?:""|'')?)$''',
  caseSensitive: false,
);
const _choiceAliasKey = '\x00choiceAlias', _choiceAliasBody = '\x00choiceBody';
typedef _LsuOption = ({String title, String body});

// 标题仅取静态菜单文字；提示正文、变量和参数都不进入入口名称。
String _choiceName(String value, int index, RegExp sensitive) {
  final label = value.trim().replaceAll(RegExp(r'''^["']|["']$'''), '');
  if (!_choiceTitle.hasMatch(label) ||
      !RegExp(r'[\u3400-\u9fff]').hasMatch(label) ||
      RegExp(r'\d{5}|账号|帐号|姓名|角色名|手机|身份').hasMatch(label) ||
      sensitive.hasMatch(label)) {
    return '选项${index + 1}';
  }
  return label;
}

// 收齐最外层花括号，保留独立前缀（如「是:」）。引号内的内容只作为数据。
List<(String, String)> _choiceBlocks(String text) {
  final result = <(String, String)>[];
  int level = 0, start = 0, prefix = 0;
  String? quote;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quote != null) {
      if (c == '\\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
    } else if (c == '"' || c == "'") {
      quote = c;
    } else if (c == '{') {
      if (level++ == 0) start = i;
    } else if (c == '}') {
      if (--level < 0) throw const FormatException('选择括号多余');
      if (level == 0) {
        result.add((
          text.substring(prefix, start).trim(),
          text.substring(start + 1, i).trim(),
        ));
        prefix = i + 1;
      }
    }
  }
  if (quote != null || level != 0 || text.substring(prefix).trim().isNotEmpty) {
    throw const FormatException('选择格式不完整');
  }
  return result;
}

List<_LsuOption> _readChoices(String statement, RegExp sensitive) {
  final single = _pickOne.firstMatch(statement);
  final yesNo = RegExp(
    r'^#yesno\s+',
    caseSensitive: false,
  ).firstMatch(statement);
  if (single == null && yesNo == null) throw const FormatException('只支持确认和单选');
  final blocks = _choiceBlocks(statement.substring((single ?? yesNo!).end));
  if (blocks.isEmpty || yesNo != null && blocks.length != 2) {
    throw const FormatException('选择数量不完整');
  }
  final choices = <_LsuOption>[];
  final explicit = <bool>[];
  for (final (index, (before, body)) in blocks.indexed) {
    var prefix = before;
    if (index == 0 && yesNo != null) {
      // 首段是问句，只有问句后独立的标签才是选项名。
      final label = RegExp(
        r'''(?:^|\s)("[^"\n]+"|'[^'\n]+'|[^\s:：]+)\s*[:：]$''',
      ).firstMatch(prefix);
      prefix = label == null || label.start == 0 ? '' : label[0]!.trim();
    }
    final external = _choicePrefix.firstMatch(prefix);
    if (prefix.isNotEmpty && external?.end != prefix.length) {
      throw const FormatException('选项前缀无效');
    }
    final internal = prefix.isEmpty ? _choicePrefix.firstMatch(body) : null;
    final title = external?[1] ?? internal?[1];
    if (title == null && yesNo == null) {
      if (index == 0 &&
          blocks.length > 1 &&
          RegExp(r'^"[^"\r\n]+"$').hasMatch(body))
        continue;
      throw const FormatException('单选项缺少标题');
    }
    final text = title?.replaceAll(RegExp(r'''^["']|["']$'''), '').trim();
    if (text != null && _declineChoice.hasMatch(text)) continue;
    final script = body.substring(internal?.end ?? 0).trim();
    if (script.isEmpty) continue;
    if (index == 1 &&
        yesNo != null &&
        title == null &&
        scriptStatements(script).every(_dismissOnly.hasMatch)) {
      continue;
    }
    explicit.add(title != null);
    choices.add((
      title: title == null
          ? (index == 0 ? '启程' : '备选操作')
          : _choiceName(title, index, sensitive),
      body: script,
    ));
  }
  if (choices.isEmpty) throw const FormatException('此入口只有取消选项');
  if (yesNo != null && choices.length == 2 && !explicit[0] && !explicit[1]) {
    if (choices.first.body == choices.last.body) return [choices.first];
    return [
      (title: '方案一', body: choices.first.body),
      (title: '方案二', body: choices.last.body),
    ];
  }
  return choices;
}

List<_LsuOption> _choiceVariants(List<String> rows, RegExp sensitive) {
  if (rows.length > 160) throw const FormatException('选择入口超过 160 条语句');
  var results = <_LsuOption>[(title: '', body: '')];
  for (var i = 0; i < rows.length; i++) {
    var row = rows[i];
    if (_pickOne.firstMatch(row)?.end == row.length) {
      final lines = StringBuffer(row);
      while (i + 1 < rows.length && _choicePrefix.hasMatch(rows[i + 1])) {
        lines.write(' ${rows[++i]}');
      }
      row = lines.toString();
    }
    final options = _lsuChoiceStart.hasMatch(row)
        ? _readChoices(row, sensitive)
        : [(title: '', body: row)];
    if (results.length * options.length > 32) {
      throw const FormatException('单个入口的选项组合超过 32 项');
    }
    results = [
      for (final prior in results)
        for (final option in options)
          (
            title: [
              prior.title,
              option.title,
            ].where((t) => t.isNotEmpty).join(' · '),
            body: [
              prior.body,
              option.body,
            ].where((s) => s.isNotEmpty).join(';\n'),
          ),
    ];
  }
  return results;
}

Iterable<(int, LsuRecord, String)> _lsuChoiceRecords(
  List<LsuRecord> records,
  _LsuSymbols definitions,
  RegExp sensitive,
  List<String> skipped,
) sync* {
  final interactive = definitions.aliases.keys
      .where((key) => _lsuChoiceToken.hasMatch(definitions.aliases[key]!))
      .toSet();
  for (final (index, record) in records.indexed) {
    final fields = record.fields;
    final source = (fields[record.kind == 'Aliases' ? 'Value' : 'CMD'] ?? '')
        .trim();
    if (!const {'Buttons', 'Aliases'}.contains(record.kind) ||
        source.isEmpty ||
        source.length > 12000 ||
        !(_lsuChoiceToken.hasMatch(source) || interactive.isNotEmpty)) {
      yield (index, record, '');
      continue;
    }
    try {
      final root = record.package.isEmpty
          ? 'main'
          : record.package.toLowerCase();
      final rows = _lsuStatements(source).toList();
      final direct = rows.any(_lsuChoiceStart.hasMatch);
      String? alias;
      for (final row in rows) {
        final call = _LsuAliases._call.firstMatch(
          row.replaceFirst(_LsuAliases._run, ''),
        );
        if (call == null) continue;
        final full = definitions.resolve(call[1]!.toLowerCase(), root);
        if (!interactive.contains(full)) continue;
        if (alias != null || direct) {
          throw const FormatException('多处交互调用需要单独选择');
        }
        alias = full;
      }
      if (!direct && alias == null) {
        yield (index, record, '');
        continue;
      }
      final title = [fields['Name'], fields['Caption'], fields['Key']]
          .whereType<String>()
          .map((text) => text.trim())
          .where((text) => text.isNotEmpty)
          .firstOrNull;
      final name =
          title == null ||
              RegExp(r'[\x00-\x1f@%$]|\d{5}|账号|帐号|姓名|角色名|手机|身份').hasMatch(title)
          ? '入口${index + 1}'
          : title;
      final body = alias == null ? source : definitions.aliases[alias]!;
      if (body.length > 12000 ||
          sensitive.hasMatch('$title $root ${alias ?? ''}') ||
          fields.containsKey(_choiceAliasKey) ||
          fields.containsKey(_choiceAliasBody)) {
        throw const FormatException('入口不可用');
      }
      final options = _choiceVariants(
        alias == null ? rows : _lsuStatements(body).toList(),
        sensitive,
      );
      for (final (i, option) in options.indexed) {
        if (option.title.isEmpty ||
            option.body.isEmpty ||
            _lsuChoiceToken.hasMatch(option.body)) {
          skipped.add('第 ${index + 1} 项 · 选项 ${i + 1} 为空或需要继续选择');
          continue;
        }
        final caption = '$name · ${option.title}';
        final candidate = <String, String>{
          ...fields,
          'Name': caption,
          'Caption': caption,
          'CMD': alias == null ? option.body : source,
          if (alias != null) ...{
            _choiceAliasKey: alias,
            _choiceAliasBody: option.body,
          },
        };
        yield (
          index,
          (package: record.package, kind: 'Buttons', fields: candidate),
          '-c${i + 1}',
        );
      }
    } on FormatException catch (error) {
      skipped.add('第 ${index + 1} 项 · ${error.message}');
    }
  }
}

(List<String>, bool, Map<String, String>) _expandLsuChoice(
  LsuRecord record,
  String choice,
  _LsuSymbols definitions,
  RegExp sensitive,
  String module,
  String source,
) {
  final alias = choice.isEmpty ? null : record.fields[_choiceAliasKey];
  final body = record.fields[_choiceAliasBody];
  final expander = _LsuAliases(
    definitions,
    sensitive,
    module,
    choice: alias != null && body != null ? (alias: alias, body: body) : null,
  );
  return (
    expander.expand(source),
    expander.omittedDisplay,
    expander.optionalPrompts,
  );
}
