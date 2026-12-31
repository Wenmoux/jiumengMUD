// [INPUT]: Lua 插件入口源码中的 CFG 配置表。
// [OUTPUT]: 可编辑的参数描述与保持源码注释的 CFG 值更新器。
// [POS]: Lua 插件参数边界；只识别简单标量，不执行或解释 Lua 代码。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

enum LuaPluginParameterType { text, number, boolean }

class LuaPluginParameter {
  const LuaPluginParameter({
    required this.key,
    required this.value,
    required this.type,
    this.comment = '',
  });

  final String key;
  final String value;
  final LuaPluginParameterType type;
  final String comment;
}

final _cfgStart = RegExp(r'^\s*local\s+CFG\s*=\s*\{\s*$');
final _cfgEnd = RegExp(r'^\s*}\s*[,;]?\s*(?:--.*)?$');
final _cfgEntry = RegExp(
  r'''^(\s*)([A-Za-z_][A-Za-z0-9_]*)\s*=\s*'''
  r'''((?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|'''
  r'''(-?(?:\d+\.?\d*|\.\d+))|(true|false))'''
  r'''(\s*,?\s*(?:--.*)?)$''',
);

List<LuaPluginParameter> extractLuaPluginParameters(String source) {
  final lines = source.split('\n');
  var inside = false;
  final result = <LuaPluginParameter>[];
  for (final line in lines) {
    if (!inside) {
      if (_cfgStart.hasMatch(line)) inside = true;
      continue;
    }
    if (_cfgEnd.hasMatch(line)) break;
    final match = _cfgEntry.firstMatch(line);
    if (match == null) continue;
    final raw = match.group(3) ?? match.group(4) ?? match.group(5)!;
    final type = match.group(4) != null
        ? LuaPluginParameterType.number
        : match.group(5) != null
        ? LuaPluginParameterType.boolean
        : LuaPluginParameterType.text;
    final comment = (match.group(6) ?? '')
        .replaceFirst(RegExp(r'^\s*,?\s*'), '')
        .replaceFirst(RegExp(r'^--\s*'), '')
        .trim();
    result.add(
      LuaPluginParameter(
        key: match.group(2)!,
        value: _decode(raw, type),
        type: type,
        comment: comment,
      ),
    );
  }
  return List.unmodifiable(result);
}

String updateLuaPluginParameters(String source, Map<String, String> values) {
  if (values.isEmpty) return source;
  final lines = source.split('\n');
  var inside = false;
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    if (!inside) {
      if (_cfgStart.hasMatch(line)) inside = true;
      continue;
    }
    if (_cfgEnd.hasMatch(line)) break;
    final match = _cfgEntry.firstMatch(line);
    if (match == null) continue;
    final key = match.group(2)!;
    final next = values[key];
    if (next == null) continue;
    final type = match.group(4) != null
        ? LuaPluginParameterType.number
        : match.group(5) != null
        ? LuaPluginParameterType.boolean
        : LuaPluginParameterType.text;
    final literal = _encode(next, type);
    lines[index] = '${match.group(1)}$key = $literal${match.group(6) ?? ''}';
  }
  return lines.join('\n');
}

String _decode(String raw, LuaPluginParameterType type) {
  if (type != LuaPluginParameterType.text) return raw;
  final quote = raw[0];
  final body = raw.substring(1, raw.length - 1);
  return body
      .replaceAll('\\$quote', quote)
      .replaceAll(r'\\', '\\')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '\r')
      .replaceAll(r'\t', '\t');
}

String _encode(String value, LuaPluginParameterType type) {
  switch (type) {
    case LuaPluginParameterType.text:
      return '"${value.replaceAll('\\', r'\\').replaceAll('"', r'\"').replaceAll('\n', r'\n').replaceAll('\r', r'\r')}"';
    case LuaPluginParameterType.number:
      final number = num.tryParse(value.trim());
      if (number == null || !number.isFinite) {
        throw FormatException('参数必须是数字：$value');
      }
      return value.trim();
    case LuaPluginParameterType.boolean:
      final normalized = value.trim().toLowerCase();
      if (normalized != 'true' && normalized != 'false') {
        throw FormatException('参数必须是 true 或 false：$value');
      }
      return normalized;
  }
}
