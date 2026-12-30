/*
 * [INPUT]: 远程 latest.json 更新清单与当前客户端版本。
 * [OUTPUT]: 跨平台更新结果模型与更新服务接口。
 * [POS]: 发布清单和设置界面之间的稳定边界，不负责替换正在运行的程序。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
class MudUpdateInfo {
  const MudUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    this.build,
    this.publishedAt,
    this.windowsUrl,
    this.windowsSha256,
    this.androidUrl,
    this.androidSha256,
    this.error,
  });

  final String currentVersion;
  final String latestVersion;
  final String? build;
  final DateTime? publishedAt;
  final Uri? windowsUrl;
  final String? windowsSha256;
  final Uri? androidUrl;
  final String? androidSha256;
  final String? error;

  bool get hasError => error != null && error!.trim().isNotEmpty;

  bool get available =>
      !hasError && _compareVersions(latestVersion, currentVersion) > 0;

  Uri? get downloadUrl => windowsUrl ?? androidUrl;

  String? get downloadSha256 =>
      windowsUrl != null ? windowsSha256 : androidSha256;

  Uri? urlForPlatform({required bool android}) {
    final preferred = android ? androidUrl : windowsUrl;
    return preferred ?? (android ? windowsUrl : androidUrl);
  }

  String? sha256ForPlatform({required bool android}) {
    final preferred = android ? androidSha256 : windowsSha256;
    return preferred ?? (android ? windowsSha256 : androidSha256);
  }
}

class MudUpdateDownload {
  const MudUpdateDownload({
    required this.filePath,
    required this.sha256,
    required this.bytes,
  });

  final String filePath;
  final String sha256;
  final int bytes;
}

const jiumengCurrentVersion = '2.0.0';

abstract interface class MudUpdateService {
  Future<MudUpdateInfo> check({
    required Uri manifestUri,
    required String currentVersion,
  });

  Future<MudUpdateDownload> download(MudUpdateInfo info);
}

int _compareVersions(String left, String right) {
  final a = _versionParts(left);
  final b = _versionParts(right);
  final length = a.length > b.length ? a.length : b.length;
  for (var index = 0; index < length; index++) {
    final leftPart = index < a.length ? a[index] : 0;
    final rightPart = index < b.length ? b[index] : 0;
    if (leftPart != rightPart) return leftPart.compareTo(rightPart);
  }
  return 0;
}

List<int> _versionParts(String value) {
  final match = RegExp(r'^v?(\d+(?:\.\d+)*)(?:[-+].*)?$')
      .firstMatch(value.trim());
  if (match == null) return const [0];
  return [
    for (final part in match.group(1)!.split('.')) int.tryParse(part) ?? 0,
  ];
}
