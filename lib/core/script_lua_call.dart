// [INPUT]: 原包%%函数调用、模块和表达式参数。
// [OUTPUT]: 模块限定的函数名与完整参数列表，不拼接Lua源码。
// [POS]: 导入和脚本编译共用的Lua调用词法边界。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
import 'script_expression.dart';

class ScriptLuaCall {
  const ScriptLuaCall(this.module, this.function, this.arguments);
  final String module, function;
  final List<String> arguments;
  String get target => '$module::$function';
  static final name = RegExp(r'^[\w\u3400-\u9fff]{1,40}$');
  static ScriptLuaCall parse(String raw, String module) {
    final match = RegExp(
      r'^%%(?:(\w[\w\u3400-\u9fff]*)::)?([A-Za-z_][A-Za-z0-9_]*)\((.*)\)$',
      dotAll: true,
    ).firstMatch(raw.trim());
    if (match == null || !name.hasMatch(match[1] ?? module)) {
      throw const FormatException('扩展函数调用格式无效');
    }
    final body = match[3]!;
    final args = <String>[];
    var start = 0, depth = 0;
    String? quote;
    for (var at = 0; at < body.length; at++) {
      final char = body[at];
      if (quote != null) {
        if (char == '\\') {
          at++;
        } else if (char == quote) {
          quote = null;
        }
      } else if (char == '"' || char == "'") {
        quote = char;
      } else if (char == '(') {
        depth++;
      } else if (char == ')') {
        depth--;
      } else if (char == ',' && depth == 0) {
        args.add(body.substring(start, at).trim());
        start = at + 1;
      }
      if (depth < 0 || depth > 16) throw const FormatException('扩展函数参数括号无效');
    }
    if (quote != null || depth != 0) throw const FormatException('扩展函数参数未闭合');
    if (body.trim().isNotEmpty) args.add(body.substring(start).trim());
    if (args.length > 32 || args.any((s) => s.isEmpty))
      throw const FormatException('扩展函数最多32个完整参数');
    for (final arg in args) {
      ScriptExpression.validate(arg);
    }
    return ScriptLuaCall(
      (match[1] ?? module).toLowerCase(),
      match[2]!,
      List.unmodifiable(args),
    );
  }
}
