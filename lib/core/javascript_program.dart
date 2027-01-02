// [INPUT]: JavaScript 入口、ZIP 模块、执行模式与 com/my 定义。
// [OUTPUT]: 可保存和编辑的 JavaScript 入口、包内模块与定义。
// [POS]: JavaScript导入的数据边界；不执行源码或创建运行句柄。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
import 'dart:convert';

import 'package:archive/archive.dart';

class JavaScriptProgram {
  JavaScriptProgram({
    this.source = '',
    this.invokeFunction = false,
    Map<String, String> definitions = const {},
    Map<String, String> modules = const {},
  }) : definitions = Map.unmodifiable(definitions),
       modules = Map.unmodifiable(modules) {
    if (modules.length > 63 || modules.isNotEmpty && source.trim().isEmpty) {
      throw const FormatException('JavaScript 包需要 main.js 入口和最多 63 个依赖文件');
    }
    final names = {'main.js'};
    var byteCount = utf8.encode(source).length;
    for (final entry in modules.entries) {
      _checkPath(entry.key);
      if (!names.add(entry.key.toLowerCase()) ||
          entry.value.contains('\u0000') ||
          entry.value.length > maxSourceLength) {
        throw FormatException('模块重复或源码无效：${entry.key}');
      }
      byteCount +=
          utf8.encode(entry.key).length + utf8.encode(entry.value).length;
    }
    if (source.trim().isEmpty && definitions.isEmpty) {
      throw const FormatException('请填写脚本源码或导入定义');
    }
    if (source.contains('\u0000') ||
        source.length > maxSourceLength ||
        definitions.length > 2 ||
        !definitions.keys.every(const {'com', 'my'}.contains) ||
        byteCount +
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
  final Map<String, String> modules;

  static void _checkPath(String path) {
    if (path.length > 256 ||
        !path.endsWith('.js') ||
        path
            .split('/')
            .any(
              (part) => !RegExp(
                r'^[a-zA-Z0-9_\u3400-\u9fff-][a-zA-Z0-9_.\u3400-\u9fff-]*$',
              ).hasMatch(part),
            )) {
      throw FormatException('请使用包内相对路径和 .js 扩展名：$path');
    }
  }

  factory JavaScriptProgram.fromArchive(List<int> bytes) {
    if (bytes.length > maxBytes) {
      throw const FormatException('JavaScript ZIP 超过 512 KiB');
    }
    try {
      return _readArchive(bytes);
    } on ArchiveException {
      throw const FormatException('JavaScript ZIP 损坏或格式不支持');
    }
  }

  static JavaScriptProgram _readArchive(List<int> bytes) {
    final decoder = ZipDecoder();
    final archive = decoder.decodeBytes(bytes, verify: true);
    if (decoder.directory.fileHeaders.length != archive.length) {
      throw const FormatException('JavaScript ZIP 中存在同名文件');
    }
    final files = <String, String>{};
    var remaining = maxBytes;
    for (final file in archive) {
      if (file.isSymbolicLink) {
        throw const FormatException('JavaScript 包不能包含链接');
      }
      if (!file.isFile) continue;
      _checkPath(file.name);
      if (files.length >= 64 ||
          file.size < 0 ||
          file.size > remaining ||
          files.containsKey(file.name)) {
        throw const FormatException('JavaScript 包的文件重复或超出容量');
      }
      final data = file.content;
      if (data.length != file.size) {
        throw const FormatException('JavaScript 模块长度与清单不符');
      }
      remaining -= data.length;
      files[file.name] = utf8.decode(data);
    }
    final entry = files.remove('main.js');
    if (entry == null) throw const FormatException('请在 ZIP 根目录放置 main.js');
    return JavaScriptProgram(source: entry, modules: files);
  }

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
    final modules = raw['modules'] ?? const {};
    if (modules is! Map ||
        modules.entries.any((e) => e.key is! String || e.value is! String)) {
      throw const FormatException('modules 须为文件名与源码的映射');
    }
    return JavaScriptProgram(
      modules: modules.cast<String, String>(),
      source: raw['source'] as String,
      invokeFunction: raw['invokeFunction'] as bool,
      definitions: definitions.cast<String, String>(),
    );
  }

  Map<String, Object> toJson() => {
    'source': source,
    'invokeFunction': invokeFunction,
    'definitions': definitions,
    if (modules.isNotEmpty) 'modules': modules,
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
      }.contains(item['type'])) {
        continue;
      }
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
