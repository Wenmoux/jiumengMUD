// [INPUT]: 原JavaScript源码、执行模式与com/my定义JSON。
// [OUTPUT]: 可保存、重读与编辑的源码方案和完整定义原文。
// [POS]: JavaScript导入的数据边界；不执行源码或创建运行句柄。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
import 'dart:convert';

class JavaScriptProgram {
  JavaScriptProgram({
    this.source = '',
    this.invokeFunction = false,
    Map<String, String> definitions = const {},
  }) : definitions = Map.unmodifiable(definitions) {
    if (source.trim().isEmpty && definitions.isEmpty) {
      throw const FormatException('请填写脚本源码或导入定义');
    }
    if (source.contains('\u0000') ||
        source.length > maxSourceLength ||
        definitions.length > 2 ||
        !definitions.keys.every(const {'com', 'my'}.contains) ||
        utf8.encode(source).length +
                definitions.values.fold<int>(
                  0,
                  (total, value) => total + utf8.encode(value).length,
                ) >
            maxBytes) {
      throw const FormatException('JavaScript源码或定义容量无效');
    }
    if (invokeFunction && source.trim().isEmpty) {
      throw const FormatException('函数模式需要脚本源码');
    }
    for (final value in definitions.values) {
      validateDefinitions(value);
    }
  }

  static const maxSourceLength = 256 * 1024;
  static const maxBytes = 512 * 1024;
  final String source;
  final bool invokeFunction;
  final Map<String, String> definitions;

  factory JavaScriptProgram.fromJson(Object? raw) {
    if (raw is! Map ||
        raw['source'] is! String ||
        raw['invokeFunction'] is! bool ||
        raw['definitions'] is! Map) {
      throw const FormatException('JavaScript方案字段无效');
    }
    final definitions = raw['definitions'] as Map;
    if (definitions.entries.any(
      (e) => e.key is! String || e.value is! String,
    )) {
      throw const FormatException('定义须为命名空间与JSON文字表');
    }
    return JavaScriptProgram(
      source: raw['source'] as String,
      invokeFunction: raw['invokeFunction'] as bool,
      definitions: definitions.cast<String, String>(),
    );
  }

  Map<String, Object> toJson() => {
    'source': source,
    'invokeFunction': invokeFunction,
    'definitions': definitions,
  };

  static Map<String, dynamic> validateDefinitions(String text) {
    final raw = jsonDecode(text);
    if (raw is! Map<String, dynamic> || raw.isEmpty || raw.length > 1000) {
      throw const FormatException('定义JSON须为1至1000项的对象');
    }
    for (final entry in raw.entries) {
      final item = entry.value;
      if (entry.key.isEmpty ||
          entry.key.length > 128 ||
          item is! Map<String, dynamic> ||
          item['type'] is! String ||
          (item['type'] as String).trim().isEmpty ||
          item['enable'] is! bool) {
        throw FormatException('定义「${entry.key}」的类型或启用状态无效');
      }
      if (item['enable'] != true) continue;
      // Unknown definitions remain in the original JSON. The runtime reports
      // them as unsupported instead of dropping a user's imported file.
      if (!const {
        'fun',
        'var',
        'alias',
        'action',
        'actions_or',
        'actions_and',
      }.contains(item['type']))
        continue;
      if (const {'fun', 'var', 'alias'}.contains(item['type']) &&
          (item['name'] is! String ||
              (item['name'] as String).trim().isEmpty)) {
        throw FormatException('定义「${entry.key}」缺少名称');
      }
      if (const {'fun', 'var'}.contains(item['type'])) {
        if (item['data'] is! String) {
          throw FormatException('定义「${entry.key}」的内容须为文字');
        }
      } else if (item['cmd'] is! String) {
        throw FormatException('定义「${entry.key}」的动作须为文字');
      }
      if (item['type'] == 'action' && item['reg'] is! String ||
          const {'actions_or', 'actions_and'}.contains(item['type']) &&
              (item['reg'] is! List ||
                  (item['reg'] as List).isEmpty ||
                  (item['reg'] as List).any((value) => value is! String))) {
        throw FormatException('定义「${entry.key}」的匹配内容无效');
      }
    }
    return raw;
  }

  static List<String> unsupportedDefinitions(String text) {
    final raw = validateDefinitions(text);
    return [
      for (final entry in raw.entries)
        if (!const {
          'fun',
          'var',
          'alias',
          'action',
          'actions_or',
          'actions_and',
        }.contains((entry.value as Map<String, dynamic>)['type']))
          '${entry.key} · ${(entry.value as Map<String, dynamic>)['type']}',
    ];
  }

  static JavaScriptProgram? tryRead(String text, {bool topLevel = false}) {
    final trimmed = text.replaceFirst('\ufeff', '').trim();
    if (trimmed.startsWith('{')) {
      final raw = jsonDecode(trimmed);
      if (raw is Map && raw['format'] == 'jiumeng-javascript') {
        if (raw['version'] != 1) throw const FormatException('脚本方案版本不支持');
        return JavaScriptProgram.fromJson(raw);
      }
      if (raw is Map<String, dynamic> &&
          raw.isNotEmpty &&
          raw.values.every(
            (value) => value is Map && value.containsKey('type'),
          )) {
        return JavaScriptProgram(definitions: {'my': text});
      }
    }
    final function = RegExp(r'^\(?\s*(?:async\s+)?function\b')
        .hasMatch(trimmed);
    final topLevelSignal = RegExp(
      r'\b(?:sys|globalThis|window|document)\s*\.|\b(?:const|let|var|class)\s+[A-Za-z_$]|=>|\basync\s+function\b',
    ).hasMatch(trimmed);
    if (!function && (!topLevel || !topLevelSignal)) return null;
    final immediatelyInvoked = RegExp(r'\)\s*\([^)]*\)\s*;?$')
        .hasMatch(trimmed);
    return JavaScriptProgram(
      source: text,
      invokeFunction: function && !immediatelyInvoked,
    );
  }
}
