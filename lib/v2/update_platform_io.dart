/*
 * [INPUT]: GitHub Release latest.json 或 preview.json 清单地址。
 * [OUTPUT]: 带版本、下载地址和 SHA-256 的远程更新结果。
 * [POS]: Windows、Android 和其他 IO 平台的更新清单读取器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:convert';
import 'dart:io';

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
