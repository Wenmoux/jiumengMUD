// [INPUT]: HTTPS 发布清单、原生构建号、包摘要与 Windows 系统 PowerShell 模块。
// [OUTPUT]: 分渠道检查、流式下载、完整性校验及 Windows ZIP 重启更新与便携 EXE 替换。
// [POS]: 只在用户操作时联网，更新信任来源单独保存在本机。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

const _timeout = Duration(seconds: 20);
const _maxPackage = 512 * 1024 * 1024;

const _repository = String.fromEnvironment(
  'JIUMENG_REPOSITORY',
  defaultValue: 'Wenmoux/jiumengMUD',
);
const _releases = 'https://github.com/$_repository/releases';
const previewUpdateSource = '$_releases/download/preview/preview.json';
const stableUpdateSource = '$_releases/latest/download/latest.json';
const clientVersion = String.fromEnvironment('FLUTTER_BUILD_NAME');
const _clientChannel = String.fromEnvironment('JIUMENG_UPDATE_CHANNEL');
const defaultUpdateSource = _clientChannel == 'stable'
    ? stableUpdateSource
    : previewUpdateSource;

// Android 安装器要求 versionCode 严格递增。另按数值比较版本，阻止旧分支的高构建号回退。
final _versionPattern = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:-preview\.(\d+))?$');

bool _olderVersion(String candidate, String current, String channel) {
  final next = _versionPattern.firstMatch(candidate);
  final local = _versionPattern.firstMatch(current);
  if (next == null || local == null) return false;
  for (var index = 1; index <= 3; index++) {
    final result = BigInt.parse(next[index]!)
        .compareTo(BigInt.parse(local[index]!));
    if (result != 0) return result < 0;
  }
  if (next[4] == null) return false;
  if (local[4] == null) return channel == 'stable';
  return BigInt.parse(next[4]!) < BigInt.parse(local[4]!);
}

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
  String get fileName => 'jiumeng-$build-$sha256Hex.$format';

  static SoftwareUpdate? parse(
    String text, {
    required Uri source,
    required String platform,
    required int installed,
    String installedVersion = '',
    String installedChannel = 'stable',
    bool portable = false,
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
        '请选择旧梦泥巴发布清单，需提供 product、version、build 和 packages',
      );
    }
    final build = data['build'] as int;
    final version = data['version'] as String;
    if (build < 1 ||
        build > 2147483647 ||
        version.isEmpty ||
        version.length > 64 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(version)) {
      throw const FormatException('版本号或构建号无效');
    }
    final channel = data['channel'];
    final official =
        source.toString() == previewUpdateSource ||
        source.toString() == stableUpdateSource;
    if (official || channel != null) {
      final match = _versionPattern.firstMatch(version);
      if (match == null ||
          channel != (match[4] == null ? 'stable' : 'preview') ||
          source.toString() == previewUpdateSource && channel != 'preview' ||
          source.toString() == stableUpdateSource && channel != 'stable') {
        throw const FormatException('更新清单的渠道与版本不匹配');
      }
    }
    if (build <= installed ||
        _olderVersion(version, installedVersion, installedChannel)) {
      return null;
    }
    final packages = data['packages'] as Map;
    final package = portable && platform == 'windows-x64'
        ? packages['windows-portable'] ?? packages[platform]
        : packages[platform];
    if (package == null) {
      throw FormatException('此版本尚未发布 $platform 安装包');
    }
    if (package is! Map ||
        package['size'] is! int ||
        package['sha256'] is! String ||
        package['url'] is! String ||
        package.containsKey('format') && package['format'] is! String) {
      throw FormatException('清单缺少 $platform 的 url、size、sha256 或 format');
    }
    final hash = (package['sha256'] as String).toLowerCase();
    final size = package['size'] as int;
    final path = package['url'] as String;
    final url = _sameOrigin(source, path);
    final format =
        (package['format'] as String?)?.trim().toLowerCase() ??
        switch (platform) {
          'android' => 'apk',
          _ when url.path.toLowerCase().endsWith('.zip') => 'zip',
          _ => 'exe',
        };
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
        size < 1 ||
        size > _maxPackage ||
        path.trim().isEmpty ||
        !RegExp(r'^[a-z0-9][a-z0-9.-]{0,15}$').hasMatch(format) ||
        platform == 'android' && format != 'apk' ||
        platform == 'windows-x64' && !{'zip', 'exe'}.contains(format)) {
      throw const FormatException('安装包大小、网址或 SHA-256 无效');
    }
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
        installedVersion: clientVersion,
        installedChannel: _clientChannel,
        portable:
            Platform.isWindows &&
            Platform.environment['JIUMENG_LAUNCHER_PATH']?.isNotEmpty == true,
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

  Future<void> installWindowsZip(File verified) async {
    if (!Platform.isWindows || platform != 'windows-x64' || format != 'zip') {
      throw const FormatException('需要 Windows x64 ZIP 更新包');
    }
    final target = File(Platform.resolvedExecutable);
    final executableName = target.uri.pathSegments.last;
    if (!{'旧梦泥巴.exe', 'jiumeng.exe'}.contains(executableName.toLowerCase())) {
      throw StateError('请在安装目录中启动旧梦泥巴后更新');
    }
    final stage = await target.parent.createTemp('jiumeng-update-');
    final next = File('${stage.path}/new/$executableName');
    final environment = {
      'JIUMENG_STAGE': stage.path,
      'JIUMENG_EXECUTABLE': executableName,
      'JIUMENG_PARENT_PID': '$pid',
      'JIUMENG_BUILD': '$build',
      'JIUMENG_VERSION': version,
    };
    try {
      final zip = File('${stage.path}/release.zip');
      await writeVerified(verified.openRead(), zip);
      final result = await Process.run(_powershell, [
        ..._shellOptions,
        _systemModules + _extractZip,
      ], environment: environment);
      if (result.exitCode != 0) {
        throw StateError('ZIP 路径、解压大小、运行文件或版本校验失败 (${result.exitCode})');
      }
      await _verifyPublisher(next, target);
      await zip.delete();
      // 进程持有更新锁并取得父进程句柄后，才允许调用方退出客户端。
      final worker = await Process.start(
        _powershell,
        [..._shellOptions, _systemModules + _applyZip],
        mode: ProcessStartMode.detachedWithStdio,
        workingDirectory: target.parent.path,
        environment: environment,
      );
      try {
        final ready = await worker.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first
            .timeout(_timeout);
        if (ready != 'READY') throw StateError('更新进程未就绪，请关闭其他旧梦泥巴窗口后重试');
        worker.stdin.writeln('APPLY');
      } finally {
        await worker.stdin.close();
      }
    } catch (_) {
      await stage.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> installPortable(File verified, File target) async {
    if (platform != 'windows-x64' ||
        format != 'exe' ||
        !target.path.toLowerCase().endsWith('.exe')) {
      throw const FormatException('需要 Windows 便携 EXE 更新包');
    }
    final staging = await target.parent.createTemp('jiumeng-update-');
    try {
      final next = File('${staging.path}/new.exe');
      await writeVerified(verified.openRead(), next);
      if (Platform.isWindows) await _verifyPublisher(next, target);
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

String get _powershell {
  final system = Platform.environment['SystemRoot'];
  if (system == null) throw StateError('无法定位 Windows PowerShell');
  return '$system/System32/WindowsPowerShell/v1.0/powershell.exe';
}

const _shellOptions = ['-NoProfile', '-NonInteractive', '-Command'];
// 从 PowerShell 7 启动时，系统 PowerShell 不能加载继承的同名二进制模块。
const _systemModules = r'''$env:PSModulePath = Join-Path $PSHOME 'Modules'
''';

Future<void> _verifyPublisher(File next, File target) async {
  final result = await Process.run(
    _powershell,
    [..._shellOptions, _systemModules + _publisherCheck],
    environment: {
      'JIUMENG_NEXT_EXE': next.path,
      'JIUMENG_OLD_EXE': target.path,
    },
  );
  if (result.exitCode != 0) {
    throw StateError('Windows 发布者签名校验失败 (${result.exitCode})');
  }
}

// 仅在空暂存目录创建常规文件。限制声明大小与实际输出，拒绝链接和 Win32 路径别名。
const _extractZip = r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$stage = $env:JIUMENG_STAGE
$root = [IO.Directory]::CreateDirectory((Join-Path $stage 'new')).FullName + '\'
$zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $stage 'release.zip'))
try {
  if ($zip.Entries.Count -gt 20000) { throw 'Entry limit' }
  $remaining = 1GB
  $buffer = [byte[]]::new(65536)
  $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach ($entry in $zip.Entries) {
    $name = $entry.FullName.Replace('/', '\')
    $directory = $name.EndsWith('\')
    if ($directory) { $name = $name.Substring(0, $name.Length - 1) }
    if (($entry.ExternalAttributes -band 0x400) -or
        (($entry.ExternalAttributes -shr 16) -band 0xF000) -eq 0xA000 -or
        !$paths.Add($name)) { throw 'Link or duplicate' }
    foreach ($part in $name.Split('\')) {
      if (!$part -or $part -match '[\x00-\x1f<>:"|?*~]|[. ]$|^(con|prn|aux|nul|com[0-9]|lpt[0-9]) *(\.|$)') {
        throw 'Unsafe path'
      }
    }
    $file = [IO.Path]::GetFullPath([IO.Path]::Combine($root, $name))
    if (!$file.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { throw 'Outside stage' }
    if ($directory) { continue }
    if ($name -match '^(旧梦泥巴|jiumeng)\.exe$') {
      $file = Join-Path $root $env:JIUMENG_EXECUTABLE
    } elseif ($name -notmatch '^([^\\]+\.dll|data\\(app\.so|icudtl\.dat|flutter_assets\\.+))$') {
      throw 'Unexpected payload'
    }
    $remaining -= $entry.Length
    if ($remaining -lt 0) { throw 'Size limit' }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
    $inputStream = $entry.Open()
    try {
      $output = [IO.File]::Open($file, [IO.FileMode]::CreateNew)
      try {
        $left = $entry.Length
        while (($count = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
          $left -= $count
          if ($left -lt 0) { throw 'Excess data' }
          $output.Write($buffer, 0, $count)
        }
        if ($left -ne 0) { throw 'Truncated file' }
      } finally { $output.Dispose() }
    } finally { $inputStream.Dispose() }
  }
} finally { $zip.Dispose() }
foreach ($name in @($env:JIUMENG_EXECUTABLE,'flutter_windows.dll','fjs.dll','lua_dart.dll','data\app.so','data\icudtl.dat','data\flutter_assets\AssetManifest.bin')) {
  if ([IO.FileInfo]::new($root + $name).Length -lt 1) { throw 'Missing runtime' }
}
$info = [Diagnostics.FileVersionInfo]::GetVersionInfo($root + $env:JIUMENG_EXECUTABLE)
if ($info.OriginalFilename -ne 'jiumeng.exe' -or $info.FilePrivatePart -ne [int]$env:JIUMENG_BUILD -or
    $info.FileVersion -ne ($env:JIUMENG_VERSION + '+' + $env:JIUMENG_BUILD)) { throw 'Version mismatch' }
''';

const _publisherCheck = r'''
$ErrorActionPreference = 'Stop'
$next = Get-AuthenticodeSignature -LiteralPath $env:JIUMENG_NEXT_EXE
if ($next.Status -notin 'NotSigned','Valid') { exit 2 }
if (Test-Path -LiteralPath $env:JIUMENG_OLD_EXE) {
  $old = Get-AuthenticodeSignature -LiteralPath $env:JIUMENG_OLD_EXE
  if ($old.Status -ne 'NotSigned' -and ($old.Status -ne 'Valid' -or $next.Status -ne 'Valid' -or $old.SignerCertificate.Thumbprint -ne $next.SignerCertificate.Thumbprint)) { exit 3 }
}
''';

// 只替换清单中的文件，保留目录中的配置与用户文件。回滚失败时保留备份供恢复。
const _applyZip = r'''
$ErrorActionPreference = 'Stop'
$stage = [IO.DirectoryInfo]::new($env:JIUMENG_STAGE)
$root = $stage.Parent.FullName
$next = Join-Path $stage.FullName 'new'
$backup = Join-Path $stage.FullName 'old'
$exe = Join-Path $root $env:JIUMENG_EXECUTABLE
$lock = [Threading.Mutex]::new($false, 'Local\JiumengWindowsUpdate')
if (!$lock.WaitOne(0)) { [Console]::WriteLine('BUSY'); exit 1 }
function Start-Client {
  Start-Process -FilePath $exe -WorkingDirectory $root -PassThru
}
function Report-Failure([string]$detail) {
  Add-Type -AssemblyName System.Windows.Forms
  [void][Windows.Forms.MessageBox]::Show($detail, '旧梦泥巴更新失败')
}
try {
  $client = [Diagnostics.Process]::GetProcessById([int]$env:JIUMENG_PARENT_PID)
  [void]$client.Handle
  [Console]::WriteLine('READY')
  if ([Console]::ReadLine() -ne 'APPLY') { exit 1 }
  if (!$client.WaitForExit(60000)) {
    [IO.Directory]::Delete($stage.FullName, $true)
    throw '旧梦泥巴仍在运行，更新已取消'
  }
  $moved = [Collections.Generic.Stack[string]]::new()
  $installed = [Collections.Generic.Stack[string]]::new()
  try {
    foreach ($file in [IO.Directory]::EnumerateFiles($next, '*', [IO.SearchOption]::AllDirectories)) {
      $relative = $file.Substring($next.Length + 1)
      $dest = [IO.Path]::Combine($root, $relative)
      $parent = [IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($dest))
      while ($parent.FullName -ne $root) {
        if ($parent.Exists -and ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
          throw '安装目录包含链接'
        }
        $parent = $parent.Parent
      }
      [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
      if ([IO.File]::Exists($dest)) {
        $saved = [IO.Path]::Combine($backup, $relative)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($saved))
        [IO.File]::Move($dest, $saved)
        $moved.Push($relative)
      }
      [IO.File]::Move($file, $dest)
      $installed.Push($dest)
    }
    $app = Start-Client
    if ($app.WaitForExit(5000)) { throw '旧梦泥巴启动后立即退出' }
  } catch {
    $reason = $_.Exception.Message
    $failed = $false
    foreach ($path in $installed) {
      try { [IO.File]::Delete($path) } catch { $failed = $true }
    }
    foreach ($relative in $moved) {
      try {
        [IO.File]::Move([IO.Path]::Combine($backup, $relative), [IO.Path]::Combine($root, $relative))
      } catch { $failed = $true }
    }
    if ($failed) { throw "回退未完成，备份位于 $backup" }
    [void](Start-Client)
    Report-Failure "已恢复当前安装。$reason"
  }
  [IO.Directory]::Delete($stage.FullName, $true)
} catch {
  Report-Failure $_.Exception.Message
} finally {
  $lock.ReleaseMutex()
  $lock.Dispose()
}
''';

bool _githubRelease(Uri uri) =>
    uri.origin == 'https://github.com' &&
    RegExp(r'^/[^/]+/[^/]+/releases/(?:latest/)?download/').hasMatch(uri.path);

Uri _sameOrigin(Uri base, String location) {
  final next = updateSourceUri(base.resolve(location).toString());
  if (next.origin != base.origin) throw const FormatException('更新链接离开所选发布源');
  if (_githubRelease(base)) {
    final repository = base.pathSegments.take(2).join('/').toLowerCase();
    if (!_githubRelease(next) ||
        !next.path.toLowerCase().startsWith('/$repository/')) {
      throw const FormatException('更新链接离开所选 GitHub 发布仓库');
    }
  }
  return next;
}

Uri _redirect(Uri target, String location) {
  final next = updateSourceUri(target.resolve(location).toString());
  if (_githubRelease(target) &&
      const {
        'https://release-assets.githubusercontent.com',
        'https://objects.githubusercontent.com',
        'https://github-releases.githubusercontent.com',
      }.contains(next.origin)) {
    return next;
  }
  return _sameOrigin(target, location);
}

Future<(HttpClientResponse, Uri)> _get(HttpClient client, Uri url) async {
  var target = url;
  for (var redirects = 0; redirects <= 5; redirects++) {
    final request = await client.getUrl(target).timeout(_timeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close().timeout(_timeout);
    if (response.statusCode == 200) {
      // GitHub CDN 的临时签名链接只用于传输，清单中的包地址仍以仓库为基准。
      return (response, _githubRelease(url) ? url : target);
    }
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (response.statusCode == HttpStatus.notFound &&
        (url.toString() == stableUpdateSource ||
            url.toString() == previewUpdateSource)) {
      throw const FormatException('此渠道尚未发布更新清单');
    }
    if (!response.isRedirect || location == null) {
      throw HttpException(
        '更新源返回 HTTP ${response.statusCode}',
        uri: Uri.parse(target.origin),
      );
    }
    await response.detachSocket().then((socket) => socket.destroy());
    target = _redirect(target, location);
  }
  throw const FormatException('更新链接重定向超过五次');
}
