// [INPUT]: ANSI 单行命令与有界重复组文本。
// [OUTPUT]: 识别并展开分号序列、嵌套组和重复次数。
// [POS]: 协议无关的命令语法；目录模型和 ANSI 工作台共享同一校验器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

bool hasAnsiCommandMacro(String input) =>
    RegExp(r'(^|;)\s*(?:#|\d+#|\{)').hasMatch(input);

List<String> expandAnsiCommandMacro(String input) {
  if (input.length > 8192 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(input)) {
    throw const FormatException('整批指令最多 8192 字，不能含换行或控制字');
  }
  final output = <String>[];
  void expand(String source, int level) {
    if (level > 8) throw const FormatException('指令组最多嵌套 8 层');
    var depth = 0;
    var start = 0;
    final parts = <String>[];
    for (var i = 0; i < source.length; i++) {
      if (source[i] == '{') depth++;
      if (source[i] == '}') depth--;
      if (depth < 0) throw const FormatException('指令组花括号不匹配');
      if (source[i] == ';' && depth == 0) {
        parts.add(source.substring(start, i));
        start = i + 1;
      }
    }
    if (depth != 0) throw const FormatException('指令组花括号不匹配');
    parts.add(source.substring(start));
    for (final raw in parts) {
      var command = raw.trim();
      if (command.isEmpty) continue;
      var count = 1;
      final repeat = RegExp(r'^#(\d+)(?:\s+|(?=\{))(.+)$').firstMatch(command);
      if (repeat != null) {
        count = int.tryParse(repeat[1]!) ?? 0;
        if (count < 1 || count > 50) {
          throw const FormatException('重复次数须为 1 至 50');
        }
        command = repeat[2]!.trim();
      } else if (command.startsWith('#') ||
          RegExp(r'^\d+#').hasMatch(command)) {
        throw const FormatException('重复指令格式为 #5 {attribute con;y}，次数写在 # 后');
      }
      for (var n = 0; n < count; n++) {
        if (command.startsWith('{') && command.endsWith('}')) {
          expand(command.substring(1, command.length - 1), level + 1);
        } else {
          if (command.startsWith('#') || RegExp(r'[{}]').hasMatch(command)) {
            throw const FormatException('指令组须完整写为 {命令;命令}，不能混入宏残片');
          }
          if (command.startsWith('_') || command.length > 2048) {
            throw const FormatException('宏中只允许单条最多 2048 字的游戏命令');
          }
          output.add(command);
        }
        if (output.length > 80 || output.join('\n').length > 8192) {
          throw const FormatException('宏展开最多 80 条命令，总长最多 8192 字');
        }
      }
    }
  }

  expand(input, 0);
  if (output.isEmpty) throw const FormatException('请填写游戏命令');
  return List.unmodifiable(output);
}
