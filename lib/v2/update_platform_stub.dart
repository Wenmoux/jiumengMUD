/*
 * [INPUT]: Web 或不具备 IO 网络能力的平台调用。
 * [OUTPUT]: 不执行文件系统更新的占位更新服务。
 * [POS]: 更新服务的平台分支，保证网页构建仍可编译。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'update_common.dart';

class MudUpdateServiceImpl implements MudUpdateService {
  @override
  Future<MudUpdateInfo> check({
    required Uri manifestUri,
    required String currentVersion,
  }) async {
    return MudUpdateInfo(
      currentVersion: currentVersion,
      latestVersion: currentVersion,
      error: '当前平台不支持远程更新检查',
    );
  }

  @override
  Future<MudUpdateDownload> download(MudUpdateInfo info) async {
    throw UnsupportedError('当前平台不支持下载更新文件');
  }
}

MudUpdateService createMudUpdateService() => MudUpdateServiceImpl();
