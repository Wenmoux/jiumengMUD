/*
 * [INPUT]: 用户输入、快捷按钮、插件、机器人和触发器生成的命令串。
 * [OUTPUT]: 有界、按顺序展开后的单条游戏命令。
 * [POS]: V2 统一命令语法边界，传输层只接收展开后的单行命令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

bool hasMudCommandMacro(String input) =>
    RegExp(r'(^|;)\s*(?:#|\d+#|\{)').hasMatch(input);

List<String> expandMudCommandMacro(String input) {
  if (input.length > 8192 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(input)) {
    throw const FormatException('整批指令最多 8192 字，不能含换行或控制字');
  }
  final output = <String>[];

  void expand(String source, int level) {
    if (level > 8) throw const FormatException('指令组最多嵌套 8 层');
    var depth = 0;
    var start = 0;
    final parts = <String>[];
    for (var index = 0; index < source.length; index++) {
      final char = source[index];
      if (char == '{') depth++;
      if (char == '}') depth--;
      if (depth < 0) throw const FormatException('指令组花括号不匹配');
      if (char == ';' && depth == 0) {
        parts.add(source.substring(start, index));
        start = index + 1;
      }
    }
    if (depth != 0) throw const FormatException('指令组花括号不匹配');
    parts.add(source.substring(start));

    for (final raw in parts) {
      var command = raw.trim();
      if (command.isEmpty) continue;
      var count = 1;
      final repeat = RegExp(r'^#(\d+)(?:\s+|(?=\{))(.+)$')
          .firstMatch(command);
      if (repeat != null) {
        count = int.tryParse(repeat[1]!) ?? 0;
        if (count < 1 || count > 50) {
          throw const FormatException('重复次数须为 1 至 50');
        }
        command = repeat[2]!.trim();
      } else if (command.startsWith('#') || RegExp(r'^\d+#').hasMatch(command)) {
        throw const FormatException('重复指令格式为 #5 {attribute con;y}，次数写在 # 后');
      }

      for (var repetition = 0; repetition < count; repetition++) {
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
