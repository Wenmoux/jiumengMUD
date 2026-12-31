// [INPUT]: 配置卷、预览或正式及自定义更新清单、系统文档选择器与原生构建号。
// [OUTPUT]: 配置导入预览与导出、版本检查、下载、Android 安装确认与 Windows 重启更新。
// [POS]: 机枢参数页的本机文件入口。游戏会话独立运行。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../preferences/preferences.dart';
import '../preferences/settings_backup.dart';
import '../preferences/software_update.dart';

class WorkspaceTransfer extends StatefulWidget {
  const WorkspaceTransfer({super.key});
  @override
  State<WorkspaceTransfer> createState() => _WorkspaceTransferState();
}

const _documents = MethodChannel('jiumeng/documents');
const _bundleTypes = [
  XTypeGroup(
    label: '旧梦泥巴配置卷',
    extensions: ['jmbak'],
    mimeTypes: ['application/octet-stream'],
  ),
];

class _WorkspaceTransferState extends State<WorkspaceTransfer> {
  bool busy = false;
  String status = '';
  SoftwareUpdate? release;
  File? downloaded;

  void _message(String text) {
    if (mounted) setState(() => status = text);
  }

  Future<void> _act(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = '';
    });
    try {
      await task();
    } catch (error) {
      _message(
        error is PlatformException
            ? (error.message ?? error.code)
            : error.toString(),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      mounted &&
      await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(title),
              content: Text(body),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(action),
                ),
              ],
            ),
          ) ==
          true;

  Future<void> _export() async {
    final support = await getApplicationSupportDirectory();
    final appearance = Directory('${support.path}/appearance');
    if (Platform.isAndroid) {
      final temp = await (await getTemporaryDirectory()).createTemp('backup-');
      try {
        final out = File('${temp.path}/jiumeng.jmbak');
        await exportSettingsBackup(out, appearance: appearance);
        if (!mounted) return;
        if (await _documents.invokeMethod<bool>('exportBackup', {
              'path': out.path,
            }) !=
            true) {
          return;
        }
      } finally {
        await temp.delete(recursive: true);
      }
    } else {
      final out = await getSaveLocation(
        suggestedName: '旧梦泥巴配置.jmbak',
        acceptedTypeGroups: _bundleTypes,
      );
      if (out == null) return;
      await exportSettingsBackup(File(out.path), appearance: appearance);
    }
    _message('配置卷已导出');
  }

  Future<void> _import() async {
    final source = await openFile(acceptedTypeGroups: _bundleTypes);
    if (source == null) return;
    final preview = await previewSettingsBackup(File(source.path));
    try {
      final yes = await _confirm(
        '恢复配置卷',
        '${preview.sections} 个设置分区、${preview.libraries} 个账号方案库、${preview.media} 个媒体文件。重启时用此卷替换本机设置和方案。口令继续由本机保管。',
        '重启时恢复',
      );
      if (!yes) return;
      preview.confirm();
      _message('恢复已排定。请退出并重新打开旧梦泥巴；重启前的设置编辑将被此次恢复覆盖。');
    } finally {
      preview.discard();
    }
  }

  Future<void> _check() async {
    final root = await ClientPreferences.instance.configurationDirectory;
    final sourceFile = File('${root.path}/update-source.txt');
    final saved = await sourceFile.exists()
        ? await sourceFile.readAsString()
        : '';
    final channel = Platform.isAndroid
        ? _documents
        : const MethodChannel('jiumeng/window');
    final installed = await channel.invokeMethod<int>('installedBuild');
    if (installed == null || installed < 1) throw StateError('未能读取当前安装版本');
    if (!mounted) return;
    final source = await showDialog<String>(
      context: context,
      builder: (_) => _UpdateSourceDialog(
        initial: saved.trim().isEmpty ? defaultUpdateSource : saved.trim(),
        installed: installed,
      ),
    );
    if (source == null) return;
    release = null;
    downloaded = null;
    _message('正在检查构建 $installed 的更新');
    final next = await SoftwareUpdate.check(
      source,
      platform: Platform.isAndroid ? 'android' : 'windows-x64',
      installed: installed,
    );
    await root.create(recursive: true);
    final tmp = await root.createTemp('update-source-');
    try {
      final staged = await File('${tmp.path}/source')
          .writeAsString(source, flush: true);
      await staged.rename(sourceFile.path);
    } finally {
      await tmp.delete(recursive: true);
    }
    release = next;
    _message(
      next == null
          ? '当前 $clientVersion（构建 $installed），此发布源暂无更高版本'
          : '发现 ${next.version}（构建 ${next.build}），${(next.size / 1048576).toStringAsFixed(1)} MiB',
    );
  }

  Future<void> _download() async {
    final next = release!;
    var last = -1;
    final cache = await getTemporaryDirectory();
    downloaded = await next.download(
      Directory('${cache.path}/updates'),
      progress: (n) {
        final percent = n * 100 ~/ next.size;
        if (last != percent) {
          last = percent;
          _message('正在下载 ${next.version} · $percent%');
        }
      },
    );
    _message('构建 ${next.build} 已下载，SHA-256 校验通过');
  }

  Future<void> _saveZip() async {
    final next = release!;
    final location = await getSaveLocation(
      suggestedName: '旧梦泥巴.zip',
      acceptedTypeGroups: const [
        XTypeGroup(label: '旧梦泥巴 Windows 包', extensions: ['zip']),
      ],
    );
    if (location == null) return;
    await next.verifyFile(downloaded!);
    await downloaded!.copy(location.path);
    _message('Windows 更新包已保存到 ${location.path}');
  }

  Future<void> _install() async {
    final next = release!, file = downloaded!;
    final restart = Platform.isWindows && next.format == 'zip';
    final notice = restart ? '\n更新将断开当前连接并重启旧梦泥巴。' : '';
    if (!await _confirm(
      '安装 ${next.version}',
      '来源 ${next.url.origin}\n构建 ${next.build}\nSHA-256 ${next.sha256Hex}$notice',
      restart ? '安装并重启' : '安装',
    )) {
      return;
    }
    if (Platform.isAndroid) {
      await next.verifyFile(file);
      final launched = await _documents.invokeMethod<bool>('installUpdate', {
        'path': file.path,
        'build': next.build,
      });
      _message(launched == true ? '请在系统安装窗口确认更新' : '允许安装此来源后，再点安装');
      return;
    }
    if (restart) {
      _message('正在校验并解压更新包');
      await next.installWindowsZip(file);
      _message('更新已就绪，请退出旧梦泥巴以完成重启');
      await ServicesBinding.instance.exitApplication(AppExitType.required);
      return;
    }
    var target = Platform.environment['JIUMENG_LAUNCHER_PATH'];
    if (target == null || target.isEmpty || !File(target).existsSync()) {
      final location = await getSaveLocation(
        suggestedName: '旧梦泥巴.exe',
        acceptedTypeGroups: const [
          XTypeGroup(label: '旧梦泥巴便携包', extensions: ['exe']),
        ],
      );
      if (location == null) return;
      target = location.path;
    }
    await next.installPortable(file, File(target));
    _message('安装包已保存。退出后从 $target 启动。');
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton(
              onPressed: busy ? null : () => _act(_export),
              child: const Text('导出配置卷'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => _act(_import),
              child: const Text('导入配置卷'),
            ),
            TextButton(
              onPressed: busy ? null : () => _act(_check),
              child: const Text('检查更新'),
            ),
            if (release != null && downloaded == null)
              FilledButton(
                onPressed: busy ? null : () => _act(_download),
                child: const Text('下载更新'),
              ),
            if (downloaded != null && release?.format == 'zip')
              TextButton(
                onPressed: busy ? null : () => _act(_saveZip),
                child: const Text('另存 ZIP'),
              ),
            if (downloaded != null)
              FilledButton(
                onPressed: busy ? null : () => _act(_install),
                child: const Text('安装更新'),
              ),
          ],
        ),
        if (status.isNotEmpty)
          Semantics(liveRegion: true, child: SelectableText(status)),
      ],
    ),
  );
}

class _UpdateSourceDialog extends StatefulWidget {
  const _UpdateSourceDialog({required this.initial, required this.installed});
  final int installed;
  final String initial;
  @override
  State<_UpdateSourceDialog> createState() => _UpdateSourceDialogState();
}

class _UpdateSourceDialogState extends State<_UpdateSourceDialog> {
  late final source = TextEditingController(text: widget.initial);
  String? error;

  void _select(String address) {
    source.text = address;
    setState(() => error = null);
  }

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('检查更新'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('当前 $clientVersion（构建 ${widget.installed}）'),
        Wrap(
          children: [
            TextButton(
              onPressed: () => _select(previewUpdateSource),
              child: const Text('预览版'),
            ),
            TextButton(
              onPressed: () => _select(stableUpdateSource),
              child: const Text('正式版'),
            ),
          ],
        ),
        TextField(
          controller: source,
          keyboardType: TextInputType.url,
          maxLines: 3,
          minLines: 1,
          decoration: InputDecoration(
            labelText: '可信发布者的 HTTPS 清单网址',
            errorText: error,
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          try {
            final url = updateSourceUri(source.text);
            Navigator.pop(context, url.toString());
          } on FormatException catch (e) {
            setState(() => error = e.message);
          }
        },
        child: const Text('检查'),
      ),
    ],
  );
}
