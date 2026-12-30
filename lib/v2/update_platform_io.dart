/*
 * [INPUT]: GitHub Release latest.json 或 preview.json 清单地址。
 * [OUTPUT]: 带版本、下载地址和 SHA-256 的远程更新结果。
 * [POS]: Windows、Android 和其他 IO 平台的更新清单读取器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'update_common.dart';

class MudUpdateServiceImpl implements MudUpdateService {
  @override
  Future<MudUpdateInfo> check({
    required Uri manifestUri,
    required String currentVersion,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client
          .getUrl(manifestUri)
          .timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          '更新清单返回 HTTP ${response.statusCode}',
          uri: manifestUri,
        );
      }
      final decoded = jsonDecode(await response.transform(utf8.decoder).join());
      if (decoded is! Map) throw const FormatException('更新清单格式无效');
      final json = Map<String, Object?>.from(
        decoded.map((key, value) => MapEntry('$key', value)),
      );
      final latestVersion = '${json['version'] ?? ''}'.trim();
      if (latestVersion.isEmpty) throw const FormatException('更新清单缺少 version');
      final windows = _map(json['windows']);
      final android = _map(json['android']);
      return MudUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        build: json['build']?.toString(),
        publishedAt: DateTime.tryParse('${json['publishedAt'] ?? ''}'),
        windowsUrl: _uri(windows['url']),
        windowsSha256: _text(windows['sha256']),
        androidUrl: _uri(android['url']),
        androidSha256: _text(android['sha256']),
      );
    } on Object catch (error) {
      return MudUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: currentVersion,
        error: '$error',
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<MudUpdateDownload> download(MudUpdateInfo info) async {
    if (info.hasError) throw StateError(info.error!);
    final uri = _downloadUri(info);
    if (uri == null) throw StateError('更新清单没有可下载文件');
    final expected = info
        .sha256ForPlatform(android: Platform.isAndroid)
        ?.trim()
        .toLowerCase();
    final directory = Directory(
      '${_updateBaseDirectory()}${Platform.pathSeparator}updates',
    );
    await directory.create(recursive: true);
    final fileName = _safeFileName(
      uri.pathSegments.isEmpty ? 'jiumeng-update.bin' : uri.pathSegments.last,
    );
    final suffix = expected == null || expected.length < 12
        ? _safeFileName(info.latestVersion)
        : expected.substring(0, 12);
    final target = File(
      '${directory.path}${Platform.pathSeparator}$suffix-$fileName',
    );
    final temporary = File('${target.path}.download');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 10));
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('更新文件返回 HTTP ${response.statusCode}', uri: uri);
      }
      final digestSink = _DigestSink();
      final hashSink = sha256.startChunkedConversion(digestSink);
      var byteCount = 0;
      final output = temporary.openWrite();
      try {
        await for (final chunk in response) {
          output.add(chunk);
          hashSink.add(chunk);
          byteCount += chunk.length;
        }
      } finally {
        await output.close();
        hashSink.close();
      }
      final actual = digestSink.value.toString().toLowerCase();
      if (expected != null && actual != expected) {
        throw StateError('更新文件 SHA-256 校验失败，期望 $expected，实际 $actual');
      }
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      return MudUpdateDownload(
        filePath: target.path,
        sha256: actual,
        bytes: byteCount,
      );
    } finally {
      client.close(force: true);
      if (await temporary.exists()) await temporary.delete();
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get value {
    final value = _value;
    if (value == null) throw StateError('SHA-256 摘要尚未生成');
    return value;
  }

  @override
  void add(Digest value) {
    if (_value != null) throw StateError('SHA-256 摘要只能写入一次');
    _value = value;
  }

  @override
  void close() {
    if (_value == null) throw StateError('SHA-256 摘要未生成');
  }
}

MudUpdateService createMudUpdateService() => MudUpdateServiceImpl();

Map<String, Object?> _map(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return {for (final entry in value.entries) '${entry.key}': entry.value};
  }
  return const {};
}

Uri? _uri(Object? value) {
  final text = _text(value);
  if (text == null) return null;
  final uri = Uri.tryParse(text);
  return uri == null || !uri.hasScheme ? null : uri;
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

Uri? _downloadUri(MudUpdateInfo info) {
  return info.urlForPlatform(android: Platform.isAndroid);
}

String _updateBaseDirectory() {
  final environment = Platform.environment;
  return environment['LOCALAPPDATA'] ??
      environment['XDG_CONFIG_HOME'] ??
      environment['HOME'] ??
      Directory.systemTemp.path;
}

String _safeFileName(String value) {
  final normalized = value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return normalized.isEmpty ? 'jiumeng-update.bin' : normalized;
}
