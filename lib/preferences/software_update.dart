// [INPUT]: 用户指定的 HTTPS 清单、原生构建号、平台安装包与 SHA-256。
// [OUTPUT]: 版本检查、流式下载、完整性校验和 Windows 便携包替换。
// [POS]: 只在用户操作时联网，更新信任来源单独保存在本机。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

const _timeout = Duration(seconds: 20);
const _maxPackage = 512 * 1024 * 1024;

Uri updateSourceUri(String source) {
  final uri = Uri.tryParse(source.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    throw const FormatException('更新源须为可信发布者提供的 HTTPS 网址');
  }
  return uri;
}

class SoftwareUpdate {
  const SoftwareUpdate._(
    this.version,
    this.build,
    this.platform,
    this.format,
    this.url,
    this.size,
    this.sha256Hex,
  );
  final String version, platform, format, sha256Hex;
  final Uri url;
  final int build, size;
  String get fileName =>
      'jiumeng-$build-$sha256Hex.$format';

  static SoftwareUpdate? parse(
    String text, {
    required Uri source,
    required String platform,
    required int installed,
  }) {
    if (installed <= 0 || !{'android', 'windows-x64'}.contains(platform)) {
      throw const FormatException('无法读取本机平台或构建号');
    }
    final data = jsonDecode(text);
    if (data is! Map ||
        data['product'] != 'jiumeng' ||
        data['build'] is! int ||
        data['version'] is! String ||
        data['packages'] is! Map) {
      throw const FormatException(
        '请选择旧梦发布清单，需提供 product、version、build 和 packages',
      );
    }
    final build = data['build'] as int;
    final version = data['version'] as String;
    if (build < 1 ||
        build > 2147483647 ||
        version.isEmpty ||
        version.length > 64 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(version)) {
      throw const FormatException('更新版本或构建号无效');
    }
    if (build <= installed) return null;
    final package = data['packages'][platform];
    if (package is! Map ||
        package['size'] is! int ||
        package['sha256'] is! String ||
        package['url'] is! String ||
        package['format'] is! String) {
      throw FormatException('清单缺少 $platform 的 url、size、sha256 或 format');
    }
    final hash = (package['sha256'] as String).toLowerCase();
    final size = package['size'] as int;
    final path = package['url'] as String;
    final format = (package['format'] as String).trim().toLowerCase();
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
        size < 1 ||
        size > _maxPackage ||
        path.trim().isEmpty ||
        !RegExp(r'^[a-z0-9][a-z0-9.-]{0,15}$').hasMatch(format) ||
        platform == 'android' && format != 'apk' ||
        platform == 'windows-x64' && !{'zip', 'exe'}.contains(format)) {
      throw const FormatException('安装包大小、网址或 SHA-256 无效');
    }
    final url = _sameOrigin(source, path);
    return SoftwareUpdate._(version, build, platform, format, url, size, hash);
  }

  static Future<SoftwareUpdate?> check(
    String address, {
    required String platform,
    required int installed,
  }) async {
    final source = updateSourceUri(address);
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final (response, base) = await _get(client, source);
      if (response.contentLength > 64 * 1024) {
        throw const FormatException('更新清单超过 64 KiB');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(_timeout)) {
        if (bytes.length + chunk.length > 64 * 1024) {
          throw const FormatException('更新清单超过 64 KiB');
        }
        bytes.addAll(chunk);
      }
      return parse(
        utf8.decode(bytes),
        source: base,
        platform: platform,
        installed: installed,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<File> download(
    Directory directory, {
    void Function(int received)? progress,
  }) async {
    await directory.create(recursive: true);
    final file = File('${directory.path}/$fileName');
    final staging = await directory.createTemp('download-');
    final part = File('${staging.path}/package');
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final (response, _) = await _get(client, url);
      if (response.contentLength >= 0 && response.contentLength != size) {
        throw const FormatException('服务器长度与更新清单不一致');
      }
      await writeVerified(response.timeout(_timeout), part, progress: progress);
      await part.rename(file.path);
      return file;
    } finally {
      client.close(force: true);
      await staging.delete(recursive: true);
    }
  }

  // 将校验施加在最终写出的字节上，复制到便携 EXE 目录时同样复核。
  Future<void> writeVerified(
    Stream<List<int>> bytes,
    File output, {
    void Function(int)? progress,
  }) async {
    var received = 0;
    final sink = await output.open(mode: FileMode.write);
    try {
      await for (final chunk in bytes) {
        received += chunk.length;
        if (received > size) throw const FormatException('下载超过清单声明长度');
        await sink.writeFrom(chunk);
        progress?.call(received);
      }
      if (received != size) {
        throw FormatException('下载中断，收到 $received / $size 字节');
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    await verifyFile(output);
  }

  Future<void> verifyFile(File file) async {
    if (await file.length() != size ||
        (await sha256.bind(file.openRead()).single).toString() != sha256Hex) {
      throw const FormatException('安装包 SHA-256 或大小不一致，请核对发布源');
    }
  }

  Future<void> installPortable(File verified, File target) async {
    if (platform != 'windows-x64' ||
        format != 'exe' ||
        !target.path.toLowerCase().endsWith('.exe')) {
      throw const FormatException('当前 Windows 更新包为 ZIP，请保存后解压覆盖安装目录');
    }
    final staging = await target.parent.createTemp('jiumeng-update-');
    try {
      final next = File('${staging.path}/new.exe');
      await writeVerified(verified.openRead(), next);
      if (Platform.isWindows) {
        final system = Platform.environment['SystemRoot'];
        if (system == null) throw StateError('无法定位 Windows 签名验证工具');
        final result = await Process.run(
          '$system/System32/WindowsPowerShell/v1.0/powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            r'''
$ErrorActionPreference = 'Stop'
$next = Get-AuthenticodeSignature -LiteralPath $env:JIUMENG_NEXT_EXE
if ($next.Status -notin 'NotSigned','Valid') { exit 2 }
if (Test-Path -LiteralPath $env:JIUMENG_OLD_EXE) {
  $old = Get-AuthenticodeSignature -LiteralPath $env:JIUMENG_OLD_EXE
  if ($old.Status -ne 'NotSigned' -and ($old.Status -ne 'Valid' -or $next.Status -ne 'Valid' -or $old.SignerCertificate.Thumbprint -ne $next.SignerCertificate.Thumbprint)) { exit 3 }
}
''',
          ],
          environment: {
            'JIUMENG_NEXT_EXE': next.path,
            'JIUMENG_OLD_EXE': target.path,
          },
        );
        if (result.exitCode != 0) {
          throw StateError('Windows 发布者签名校验失败 (${result.exitCode})');
        }
      }
      if (await target.exists()) {
        final previous = await target.copy('${staging.path}/old.exe');
        await previous.rename('${target.path}.previous.exe');
      }
      await next.rename(target.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}

Uri _sameOrigin(Uri base, String location) {
  final next = updateSourceUri(base.resolve(location).toString());
  if (next.origin != base.origin) throw const FormatException('更新链接离开所选发布源');
  return next;
}

Future<(HttpClientResponse, Uri)> _get(HttpClient client, Uri url) async {
  var target = url;
  for (var redirects = 0; redirects <= 5; redirects++) {
    final request = await client.getUrl(target).timeout(_timeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close().timeout(_timeout);
    if (response.statusCode == 200) return (response, target);
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (!response.isRedirect || location == null) {
      throw HttpException(
        '更新源返回 HTTP ${response.statusCode}',
        uri: Uri.parse(target.origin),
      );
    }
    await response.detachSocket().then((socket) => socket.destroy());
    target = _sameOrigin(target, location);
  }
  throw const FormatException('更新链接重定向超过五次');
}
