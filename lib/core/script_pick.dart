// [INPUT]: 脚本赋值右侧的静态 %pick 标题、模式与选项。
// [OUTPUT]: 按原顺序保留的标题和值，校验启动时的单选与有序多选。
// [POS]: 编译、任务表单与运行器共享的选项契约。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

class ScriptPick {
  ScriptPick._(this.title, this.multiple, this.choices, this.source);
  final String source;
  final String title;
  final bool multiple;
  final Map<String, String> choices;

  static final _start = RegExp(r'^%pick\s*\(', caseSensitive: false);
  static final _option = RegExp(r'^[\w\u3400-\u9fff .-]{1,64}$');
  static ScriptPick? parse(String source) {
    final head = _start.firstMatch(source);
    if (head == null) return null;
    const invalid = FormatException('选择须为静态标题、单选或多选模式和不同的名称与值');
    if (!source.endsWith(')')) throw invalid;
    final parts = source
        .substring(head.end, source.length - 1)
        .split(',')
        .map((e) => e.trim())
        .toList();
    if (parts.length < 3 ||
        parts.length > 66 ||
        !const {'0', '1'}.contains(parts[1])) {
      throw invalid;
    }
    final title = RegExp(r'''^(["'])([^"'@%{};\x00-\x1f]{1,96})\1$''')
        .firstMatch(parts.first)?[2]
        ?.trim();
    if (title == null || title.isEmpty) throw invalid;
    final choices = <String, String>{};
    for (final part in parts.skip(2)) {
      final fields = part.split(RegExp('[:：]')).map((e) => e.trim()).toList();
      if (fields.length != 2 ||
          !fields.every(_option.hasMatch) ||
          choices.containsKey(fields.first) ||
          choices.containsValue(fields.last)) {
        throw invalid;
      }
      choices[fields.first] = fields.last;
    }
    return ScriptPick._(
      title,
      parts[1] == '0',
      Map.unmodifiable(choices),
      source,
    );
  }

  String? validate(String? value) {
    if (value == null || value.isEmpty) return '请至少选择一项';
    final selected = value.split('|');
    if (!multiple && selected.length != 1) return '只能选择一项';
    if (value.length > 256 ||
        selected.toSet().length != selected.length ||
        !selected.every(choices.containsValue)) {
      return '请从原有选项中选择，不能重复';
    }
    return null;
  }
}
