// [INPUT]: 当前配置卷、地图作用域和 GpsAtlas 快照。
// [OUTPUT]: MapStorage 按作用域串行读写地图，替换前核验原档。
// [POS]: GPS 的本地存储入口，独立 isolate 承担编解码与文件读写。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../core/gps_atlas.dart';
import 'preferences.dart';

class MapStorage {
  const MapStorage(this.scope);

  final String scope;
  static final _pending = <String, Future<void>>{};

  Future<GpsAtlas?> read() async {
    if (scope == 'demo') return null;
    return _serial((path) => Isolate.run(() => _load(path)));
  }

  Future<void> save(GpsAtlas atlas) async {
    if (scope == 'demo') return;
    await _serial((path) => Isolate.run(() => _replace(path, atlas)));
  }

  Future<T> _serial<T>(Future<T> Function(String path) action) async {
    final key = sha256.convert(utf8.encode(scope)).toString();
    final preceding = _pending[key] ?? Future<void>.value();
    final operation = preceding.then((_) async {
      final root = await ClientPreferences.instance.configurationDirectory;
      final separator = Platform.pathSeparator;
      return action('${root.path}${separator}maps$separator$key.json');
    });
    final completion = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    _pending[key] = completion;
    try {
      return await operation;
    } finally {
      if (identical(_pending[key], completion)) _pending.remove(key);
    }
  }

  static GpsAtlas? _load(String path) {
    final file = File(path);
    if (!file.existsSync()) return null;
    final input = file.openSync();
    try {
      final length = input.lengthSync();
      if (length > GpsAtlas.maxBytes) {
        throw const FormatException('本地地图超过 8 MiB，已保留原文件');
      }
      final bytes = input.readSync(length);
      if (bytes.length != length || input.lengthSync() != length) {
        throw const FormatException('读取时地图发生变化，请重新加载');
      }
      return GpsAtlas.decode(utf8.decode(bytes));
    } on FormatException catch (error) {
      throw FormatException('本地地图无法读取，原文件已保留。${error.message}');
    } finally {
      input.closeSync();
    }
  }

  static void _replace(String path, GpsAtlas atlas) {
    final source = atlas.encode();
    final target = File(path);
    target.parent.createSync(recursive: true);
    final temporary = File(
      '$path.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      temporary.writeAsStringSync(source, flush: true);
      // Validate the newly written snapshot before replacing the active file.
      // Reading `path` here only validates the old file and lets a malformed
      // temporary snapshot replace it without a decode gate.
      _load(temporary.path);
      temporary.renameSync(path);
    } finally {
      if (temporary.existsSync()) temporary.deleteSync();
    }
  }
}
