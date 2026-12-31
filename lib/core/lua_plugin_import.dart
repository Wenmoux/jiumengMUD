// [INPUT]: 用户选择的 Lua/TSV/TXT 文件或 ZIP 插件包。
// [OUTPUT]: 展开后的受限 Lua 插件文件，拒绝路径穿越、重复文件和超大包。
// [POS]: Lua 插件导入边界；不解析 Lua，不安装插件，不保存账号状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'package:archive/archive.dart';

class LuaPluginImportFile {
  const LuaPluginImportFile(this.name, this.bytes);

  final String name;
  final List<int> bytes;
}

const _allowedExtensions = {'lua', 'tsv', 'txt'};
const _maxEntries = 64;
const _maxBytes = 16 * 1024 * 1024;

/// 展开散文件和 ZIP。ZIP 内只接受 Lua 宿主需要的三类文本文件。
List<LuaPluginImportFile> expandLuaPluginFiles(
  Iterable<LuaPluginImportFile> selected,
) {
  final output = <LuaPluginImportFile>[];
  final names = <String>{};
  var totalBytes = 0;

  void add(String name, List<int> bytes) {
    final normalized = _fileName(name);
    final extension = _extension(normalized);
    if (!_allowedExtensions.contains(extension)) {
      throw FormatException('Lua 插件包包含不支持的文件：$name');
    }
    if (!names.add(normalized.toLowerCase())) {
      throw FormatException('Lua 插件文件重复：$normalized');
    }
    totalBytes += bytes.length;
    if (totalBytes > _maxBytes) {
      throw const FormatException('Lua 插件包超过 16 MB 限制');
    }
    output.add(LuaPluginImportFile(normalized, List<int>.unmodifiable(bytes)));
  }

  for (final file in selected) {
    if (_extension(file.name) != 'zip') {
      add(file.name, file.bytes);
      continue;
    }
    final archive = ZipDecoder().decodeBytes(file.bytes, verify: true);
    var entries = 0;
    for (final entry in archive) {
      if (!entry.isFile) continue;
      entries++;
      if (entries > _maxEntries) {
        throw const FormatException('Lua ZIP 文件数量超过 64 个限制');
      }
      add(entry.name, entry.content);
    }
  }
  if (output.isEmpty) throw const FormatException('没有可导入的 Lua 插件文件');
  return List.unmodifiable(output);
}

String _fileName(String raw) {
  final path = raw.replaceAll('\\', '/').trim();
  if (path.isEmpty || path.endsWith('/') || path.contains('\u0000')) {
    throw FormatException('Lua 插件文件名无效：$raw');
  }
  final parts = path.split('/');
  if (parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw FormatException('Lua ZIP 路径无效：$raw');
  }
  final name = parts.last;
  if (name.length > 128) throw FormatException('Lua 插件文件名过长：$name');
  return name;
}

String _extension(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}
