// [INPUT]: 应用数据目录、ANSI 档案表与列表资源、连接查询配置、媒体文件选择器和音频播放器。
// [OUTPUT]: INI 内容快照与分区索引、角色使命组合、配置卷切换、原子分区写入与媒体缓存。
// [POS]: 负责 INI 与私有媒体缓存。按需创建播放器，密码由系统安全存储负责。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:file_selector/file_selector.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier, visibleForTesting;

import 'package:path_provider/path_provider.dart';

import '../core/models.dart';
import '../core/ansi_commands.dart';
import '../core/ansi_menu_assets.dart';
import '../core/ansi_adapter_rules.dart';
import '../core/ansi_filters.dart';
import '../core/protocol/ansi_chat.dart';
import '../core/protocol/ansi_profile.dart';

part 'ansi_preferences.dart';
part 'connection_preferences.dart';
part 'custom_realm.dart';

typedef ChatFilterPreferences = ({
  Set<ChatCategory> categories,
  List<String> words,
});

const playerAvatarIds = [
  'default',
  '0ae8f7548e308ee06eb4',
  '2ef0a7a1a6c7b780abe0',
  '39518f9815b402cbf955',
  '3c4a224c43ceb3983490',
  '3ee9614ab2322a5156ed',
  '68354f3c44ace69359c8',
  '8e1da57e1fc2e6af52e2',
  'a61cb054d8b9b4e81149',
  'ab83feb3cb03cf7dd58b',
  'd293751ca4c6ab90f8b4',
  'd3db16c2b3db25fe30c3',
  'db361b3733c65678298b',
  'dbf2b27562293f574296',
  'fba1e409ed764ce3751b',
];
const readingFontIds = ['default', 'serif', 'kai', 'mono'];
const customShortcutLimit = 10;
const chatUtilityButtonLimit = 6;

bool isCustomShortcutValid(String label, String command) =>
    label.trim().isNotEmpty &&
    label.runes.length <= 24 &&
    command.trim().isNotEmpty &&
    command.runes.length <= 240 &&
    !ClientPreferences._hasControl(label) &&
    !ClientPreferences._hasControl(command);

class _IniSnapshot {
  _IniSnapshot(this.contents);

  static final _lineBreak = RegExp(r'\r?\n');
  static final _header = RegExp(r'^\s*\[([^\]]+)\]\s*$');
  static final _embeddedBreak = RegExp(r'[\r\u2028\u2029]');

  final String contents;
  late final lines = contents.split(_lineBreak);
  late final _values = _index();

  Map<String?, Map<String, String>> _index() {
    // null 保存全文件最后一次赋值，具名分区各自覆盖，重复分区继续累积。
    final global = <String, String>{};
    final sections = <String?, Map<String, String>>{null: global};
    Map<String, String>? current;
    for (final line in lines) {
      final header = _header.firstMatch(line);
      if (header != null) {
        current = sections[header.group(1)!] ??= <String, String>{};
        continue;
      }
      final split = line.indexOf('=');
      if (split < 0) continue;
      // 键从行首匹配，值可包含等号。沿用旧正则对单行值的约束。
      final key = line.substring(0, split).trimRight();
      final value = line.substring(split + 1).trim();
      if (_embeddedBreak.hasMatch(value)) continue;
      global[key] = value;
      current?[key] = value;
    }
    return sections;
  }

  String read(String name, String fallback, {String? section}) =>
      _values[section]?[name] ?? fallback;
}

class ClientPreferences {
  ClientPreferences._();
  static final instance = ClientPreferences._();
  @visibleForTesting
  static set directoryForTesting(String path) {
    instance._file = instance._activate(
      File('$path${Platform.pathSeparator}config.ini'),
    );
  }

  File? _file;
  _IniSnapshot? _snapshot;
  bool _writing = false;

  Future<Directory> get configurationDirectory async =>
      (await _resolveFile()).parent;

  Future<File> get configurationFile => _resolveFile();

  static final _restoreGeneration = RegExp(r'^restore-[a-zA-Z0-9_-]+$');
  static const cultivationFileName = 'cultivation_wheel.json';

  static File cultivationFileFor(File config, String? generation) {
    final base = config.parent.path;
    if (generation != null && _restoreGeneration.hasMatch(generation)) {
      final restored = File('$base/$generation/$cultivationFileName');
      if (restored.existsSync()) return restored;
    }
    return File('$base/$cultivationFileName');
  }

  File _activeCultivationFile(File config) {
    final generation = _readIni(config)
        .read('generation', '', section: 'storage');
    return cultivationFileFor(config, generation);
  }

  Future<File> get cultivationFile async =>
      _activeCultivationFile(await _resolveFile());

  Future<void> editCultivationFile(void Function(File) action) async {
    final config = await _resolveFile();
    if (!config.parent.existsSync()) config.parent.createSync(recursive: true);
    for (var attempt = 0; ; attempt++) {
      try {
        withRestoreLock(config, () => action(_activeCultivationFile(config)));
        return;
      } on PathAccessException catch (error) {
        if (!Platform.isWindows ||
            attempt == 2 ||
            !const {5, 32, 33}.contains(error.osError?.errorCode)) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 30 * (attempt + 1)));
      }
    }
  }

  static T withRestoreLock<T>(File file, T Function() commit) {
    final lock = File('${file.path}.restore-lock')
        .openSync(mode: FileMode.append);
    try {
      lock.lockSync(FileLock.exclusive);
      return commit();
    } finally {
      lock.closeSync();
    }
  }

  Future<Directory> get automationDirectory async {
    final file = await _resolveFile();
    final generation = await _load('generation', '', section: 'storage');
    return Directory(
      '${file.parent.path}/${_restoreGeneration.hasMatch(generation) ? '$generation/' : ''}automation',
    );
  }

  // 只有新进程切换整卷。旧会话和运行中的机器人继续使用原配置。
  File _activate(File file) {
    _snapshot = null;
    final pending = File('${file.path}.pending');
    if (pending.existsSync()) {
      withRestoreLock(file, () {
        if (!pending.existsSync()) return;
        if (file.existsSync()) {
          final old = file.copySync('${file.path}.previous.tmp');
          old.renameSync('${file.path}.previous');
        }
        pending.renameSync(file.path);
      });
    }
    return file;
  }

  Future<File> _resolveFile() async {
    if (_file case final file?) return file;
    final explicit = Platform.environment['JIUMENG_CONFIG_FILE'];
    final local = Platform.environment['LOCALAPPDATA'];
    if ((explicit == null || explicit.isEmpty) &&
        Platform.isWindows &&
        local != null) {
      final stable = File('$local/Jiumeng/config/config.ini');
      if (!await stable.exists()) {
        final legacy = File(
          '${(await getApplicationSupportDirectory()).path}/config.ini',
        );
        if (await legacy.exists()) {
          await stable.parent.create(recursive: true);
          await legacy.copy(stable.path);
        }
      }
      return _file ??= _activate(stable);
    }
    final base = explicit == null || explicit.isEmpty
        ? await getApplicationSupportDirectory()
        : File(explicit).parent;
    _file ??= _activate(
      File(
        explicit == null || explicit.isEmpty
            ? '${base.path}${Platform.pathSeparator}config.ini'
            : explicit,
      ),
    );
    return _file!;
  }

  _IniSnapshot _readIni(File file) {
    // 外部编辑与原子替换可保留长度和时间戳，按实际内容复用解析结果。
    final contents = file.existsSync() ? file.readAsStringSync() : '';
    final cached = _snapshot;
    if (cached != null && cached.contents == contents) return cached;
    return _snapshot = _IniSnapshot(contents);
  }

  Future<String> _load(String name, String fallback, {String? section}) async {
    try {
      final file = await _resolveFile();
      return _readIni(file).read(name, fallback, section: section);
    } on FileSystemException {
      return fallback;
    }
  }

  Future<bool> loadDarkTheme() async => await _load('theme', 'light') == 'dark';
  Future<List<String>> loadStatusFields(String scope) async {
    try {
      final raw = jsonDecode(
        await _load('statusFields', '[]', section: ansiSection(scope)),
      );
      if (raw is List &&
          raw.length == 7 &&
          raw.toSet().length == 7 &&
          raw.every((v) => v is String && v.isNotEmpty && v.length <= 24))
        return raw.cast<String>();
    } on FormatException {
      return const [];
    }
    return const [];
  }

  Future<void> saveStatusFields(String scope, List<String> fields) =>
      _updateSection(ansiSection(scope), {
        'statusFields': jsonEncode(fields),
      }, reportFailure: true);
  Future<bool> loadPortraitLayout() async =>
      await _load('portrait', 'false') == 'true';
  Future<bool> loadTerminalMode() async =>
      await _load('terminalMode', 'false') == 'true';
  Future<bool> loadAutoReconnect() async =>
      await _load('reconnect', 'false') == 'true';
  Future<bool> loadCommandEcho() async =>
      await _load('commandEcho', 'false', section: 'parameters') == 'true';
  Future<bool> loadDebugTrace() async =>
      await _load('debugTrace', 'false', section: 'parameters') == 'true';
  static bool isValidPlayerAvatar(String value) {
    if (playerAvatarIds.contains(value)) return true;
    if (value.startsWith('file:')) {
      final path = value.substring(5).trim();
      return path.isNotEmpty && path.length <= 512 && !_hasControl(path);
    }
    return false;
  }

  Future<String> loadPlayerAvatar() async {
    final value = await _load('playerAvatar', 'default');
    return isValidPlayerAvatar(value) ? value : 'default';
  }

  Future<String> loadReadingFont() async {
    final value = await _load('readingFont', 'default');
    return readingFontIds.contains(value) ? value : 'default';
  }

  Future<double> loadFontScale() async =>
      double.tryParse(await _load('fontScale', '1'))?.clamp(.86, 1.3) ?? 1;
  Future<double> loadChatPreviewHeight() async =>
      double.tryParse(await _load('chatPreviewHeight', '68'))?.clamp(52, 140) ??
      68;
  Future<String> loadWallpaper() async => _load('wallpaper', 'plain');
  Future<String> loadMediaPath(String key) => _load(key, '');
  Future<String> loadVisualSetting(String key, String fallback) =>
      _load(key, fallback, section: 'visual');
  Future<void> saveVisual(Map<String, String> values) =>
      _updateSection('visual', values);

  Future<List<(String, String)>> loadCustomShortcuts({
    String scope = 'zj',
  }) async {
    try {
      final decoded = jsonDecode(
        await _load(
          'items',
          '[]',
          section: scope == 'zj' ? 'shortcuts' : ansiSection(scope),
        ),
      );
      if (decoded is! List) return const [];
      final items = <(String, String)>[];
      for (final item in decoded.whereType<Map>().take(customShortcutLimit)) {
        final label = item['label'];
        final command = item['command'];
        if (label is! String || command is! String) continue;
        final cleanLabel = label.trim();
        final cleanCommand = command.trim();
        if ((cleanLabel.isEmpty && cleanCommand.isEmpty) ||
            isCustomShortcutValid(cleanLabel, cleanCommand)) {
          items.add((cleanLabel, cleanCommand));
        }
      }
      return List.unmodifiable(items);
    } on FormatException {
      return const [];
    }
  }

  Future<void> saveCustomShortcuts(
    List<(String, String)> shortcuts, {
    String scope = 'zj',
  }) => _updateSection(scope == 'zj' ? 'shortcuts' : ansiSection(scope), {
    'items': jsonEncode(
      shortcuts
          .take(customShortcutLimit)
          .map((entry) => (entry.$1.trim(), entry.$2.trim()))
          .where(
            (entry) =>
                entry == ('', '') || isCustomShortcutValid(entry.$1, entry.$2),
          )
          .map((entry) => {'label': entry.$1, 'command': entry.$2})
          .toList(),
    ),
  }, reportFailure: true);

  String _chatUtilitySection(String scope) =>
      scope == 'zj' ? 'chat-utilities' : '${ansiSection(scope)}_chat';

  Future<List<(String, String)>> loadChatUtilityButtons({
    String scope = 'zj',
  }) async {
    try {
      final decoded = jsonDecode(
        await _load('items', '[]', section: _chatUtilitySection(scope)),
      );
      if (decoded is! List) return const [];
      return [
        for (final item in decoded.whereType<Map>().take(
          chatUtilityButtonLimit,
        ))
          if (item['label'] is String && item['command'] is String)
            if (isCustomShortcutValid(
              (item['label'] as String).trim(),
              (item['command'] as String).trim(),
            ))
              (
                (item['label'] as String).trim(),
                (item['command'] as String).trim(),
              ),
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> saveChatUtilityButtons(
    List<(String, String)> buttons, {
    String scope = 'zj',
  }) => _updateSection(_chatUtilitySection(scope), {
    'items': jsonEncode(
      buttons
          .take(chatUtilityButtonLimit)
          .where((item) => isCustomShortcutValid(item.$1, item.$2))
          .map((item) => {'label': item.$1.trim(), 'command': item.$2.trim()})
          .toList(),
    ),
  }, reportFailure: true);

  Future<ChatFilterPreferences> loadChatFilters() async {
    final names = (await _load('chatBlockedTypes', '')).split(',');
    final categories = ChatCategory.values
        .where((c) => c != ChatCategory.all && names.contains(c.name))
        .toSet();
    try {
      final decoded = jsonDecode(await _load('chatBlockedWords', '[]'));
      final words = decoded is List
          ? decoded
                .whereType<String>()
                .map((s) => s.trim())
                .where(
                  (s) =>
                      s.isNotEmpty && s.runes.length <= 80 && !_hasControl(s),
                )
                .toSet()
                .take(50)
                .toList()
          : <String>[];
      return (categories: categories, words: words);
    } on FormatException {
      return (categories: categories, words: <String>[]);
    }
  }

  static final _control = RegExp(r'[\x00-\x1f\x7f]');
  static bool _hasControl(String value) => _control.hasMatch(value);

  Future<void> save({
    bool? darkTheme,
    bool? portraitLayout,
    bool? terminalMode,
    bool? autoReconnect,
    Set<ChatCategory>? blockedChatCategories,
    List<String>? blockedChatWords,
    String? playerAvatar,
    String? readingFont,
    double? fontScale,
    String? wallpaper,
    double? chatPreviewHeight,
    bool? commandEcho,
    bool? debugTrace,
  }) async {
    final appearance = <String, String>{
      if (darkTheme != null) 'theme': darkTheme ? 'dark' : 'light',
      if (portraitLayout != null) 'portrait': portraitLayout.toString(),
      if (terminalMode != null) 'terminalMode': terminalMode.toString(),
      if (autoReconnect != null) 'reconnect': autoReconnect.toString(),
      if (playerAvatar case final avatar?)
        if (isValidPlayerAvatar(avatar)) 'playerAvatar': avatar,
      if (readingFont != null && readingFontIds.contains(readingFont))
        'readingFont': readingFont,
      if (fontScale != null)
        'fontScale': fontScale.clamp(.86, 1.3).toStringAsFixed(2),
      if (wallpaper != null) 'wallpaper': wallpaper,
      if (chatPreviewHeight != null)
        'chatPreviewHeight': chatPreviewHeight
            .clamp(52, 140)
            .round()
            .toString(),
    };
    await _updateSection('appearance', appearance);
    final chat = <String, String>{
      if (blockedChatCategories != null)
        'chatBlockedTypes': blockedChatCategories
            .where((c) => c != ChatCategory.all)
            .map((c) => c.name)
            .join(','),
      if (blockedChatWords != null)
        'chatBlockedWords': jsonEncode(
          blockedChatWords
              .map((s) => s.trim())
              .where(
                (s) => s.isNotEmpty && s.runes.length <= 80 && !_hasControl(s),
              )
              .toSet()
              .take(50)
              .toList(),
        ),
    };
    await _updateSection('chat', chat);
    if (commandEcho != null) {
      await _updateSection('parameters', {
        'commandEcho': commandEcho.toString(),
        if (debugTrace != null) 'debugTrace': debugTrace.toString(),
      });
    } else if (debugTrace != null) {
      await _updateSection('parameters', {'debugTrace': debugTrace.toString()});
    }
  }

  Future<void> saveMedia({
    String? backgroundPath,
    String? backgroundSource,
    String? musicPath,
    String? musicSource,
    bool? musicEnabled,
    double? musicVolume,
  }) => _updateSection('media', {
    if (backgroundPath case final path?) 'backgroundPath': path,
    if (backgroundSource case final src?) 'backgroundSource': src,
    if (musicPath case final path?) 'musicPath': path,
    if (musicSource case final src?) 'musicSource': src,
    if (musicEnabled != null) 'musicEnabled': musicEnabled.toString(),
    if (musicVolume != null)
      'musicVolume': musicVolume.clamp(0, 1).toStringAsFixed(2),
  });

  Future<void> _updateSection(
    String section,
    Map<String, String> updates, {
    bool reportFailure = false,
    Map<String, String>? expected,
  }) async {
    if (updates.isEmpty) return;
    try {
      final file = await _resolveFile();
      final snapshot = _readIni(file);
      if (expected != null &&
          expected.entries.any(
            (e) => snapshot.read(e.key, '', section: section) != e.value,
          )) {
        throw const FormatException('端点配置在导入期间变化，原配置已保留，请重新读取后导入');
      }
      // 解析到原子替换连续执行；小型 INI 不跨 await，避免分区并发互相覆盖。
      assert(!_writing);
      _writing = true;
      try {
        final output = <String>[];
        final header = '[$section]';
        var inTarget = false;
        var found = false;
        final written = <String>{};
        void appendUpdates() {
          for (final entry in updates.entries) {
            if (written.add(entry.key)) {
              output.add('${entry.key}=${entry.value}');
            }
          }
        }

        for (final line in snapshot.lines) {
          final trimmed = line.trim();
          if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
            if (inTarget) appendUpdates();
            inTarget = trimmed == header;
            found = found || inTarget;
            output.add(line);
          } else if (inTarget) {
            final split = line.indexOf('=');
            final key = split < 1 ? '' : line.substring(0, split).trim();
            if (updates.containsKey(key)) {
              if (written.add(key)) output.add('$key=${updates[key]}');
            } else if (trimmed.isNotEmpty) {
              output.add(line);
            }
          } else if (trimmed.isNotEmpty) {
            output.add(line);
          }
        }
        if (inTarget) appendUpdates();
        if (!found) {
          output.add(header);
          appendUpdates();
        }
        file.parent.createSync(recursive: true);
        final temporary = File('${file.path}.tmp');
        temporary.writeAsStringSync('${output.join('\r\n')}\r\n', flush: true);
        temporary.renameSync(file.path);
        _snapshot = null;
      } finally {
        _writing = false;
      }
    } on FileSystemException {
      if (reportFailure) rethrow;
      // 配置不可写时仍保留当前会话状态。
    }
  }
}

class AppearanceMedia extends ChangeNotifier {
  AppearanceMedia._();
  static final instance = AppearanceMedia._();
  late final AudioPlayer player = AudioPlayer();
  File? imageFile;
  File? _musicFile;
  String imageSource = '';
  String musicSource = '';
  double volume = .5;
  bool enabled = true;
  bool playing = false;
  String? error;
  bool _loaded = false;
  StreamSubscription<PlayerState>? _stateSubscription;

  void _changed() => notifyListeners();

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = ClientPreferences.instance;
    final image = await prefs.loadMediaPath('backgroundPath');
    final music = await prefs.loadMediaPath('musicPath');
    imageSource = await prefs.loadMediaPath('backgroundSource');
    musicSource = await prefs.loadMediaPath('musicSource');
    volume =
        double.tryParse(await prefs.loadMediaPath('musicVolume'))
            ?.clamp(0, 1) ??
        .5;
    enabled = await prefs.loadMediaPath('musicEnabled') != 'false';
    if (image.isNotEmpty && await File(image).exists()) imageFile = File(image);
    if (music.isNotEmpty && await File(music).exists()) {
      _musicFile = File(music);
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(volume);
      await player.setSource(DeviceFileSource(music));
      _stateSubscription ??= player.onPlayerStateChanged.listen((s) {
        playing = s == PlayerState.playing;
        _changed();
      });
      if (enabled) await player.resume();
    }
  }

  Future<void> choose(String kind, {String? url}) async {
    error = null;
    final XFile? picked = url == null
        ? await openFile(
            acceptedTypeGroups: [
              XTypeGroup(
                label: kind == 'image' ? '图片' : '音频',
                extensions: kind == 'image'
                    ? ['jpg', 'jpeg', 'png', 'webp', 'gif']
                    : ['mp3', 'm4a', 'aac', 'ogg', 'wav', 'flac'],
              ),
            ],
          )
        : null;
    if (url == null && picked == null) return;
    final limit = kind == 'image' ? 12 * 1024 * 1024 : 30 * 1024 * 1024;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}${Platform.pathSeparator}appearance');
    await dir.create(recursive: true);
    final extension = kind == 'image'
        ? 'img'
        : _audioExtension(picked?.name ?? Uri.tryParse(url ?? '')?.path ?? '');
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final target = File(
      '${dir.path}${Platform.pathSeparator}${kind == 'image' ? 'background' : 'music'}-$stamp.$extension',
    );
    final temp = File('${target.path}.tmp');
    try {
      if (picked != null) {
        final pickedLength = await picked.length();
        if (pickedLength <= 0 || pickedLength > limit) {
          throw Exception('文件为空或超过 ${kind == 'image' ? '12MB' : '30MB'}');
        }
        final sink = temp.openWrite();
        try {
          await for (final part in picked.openRead()) {
            sink.add(part);
          }
        } finally {
          await sink.close();
        }
      } else {
        final uri = Uri.parse(url!);
        if (!['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty) {
          throw Exception('请填写 HTTP/HTTPS 直链');
        }
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10);
        try {
          final request = await client
              .getUrl(uri)
              .timeout(const Duration(seconds: 10));
          final response = await request.close().timeout(
            const Duration(seconds: 15),
          );
          if (response.statusCode != 200 || response.contentLength > limit) {
            throw Exception('下载失败或文件过大');
          }
          var size = 0;
          final sink = temp.openWrite();
          try {
            await for (final part in response.timeout(
              const Duration(seconds: 15),
            )) {
              size += part.length;
              if (size > limit) {
                throw Exception('文件过大');
              }
              sink.add(part);
            }
          } finally {
            await sink.close();
          }
          if (size == 0 ||
              (response.contentLength >= 0 && size != response.contentLength)) {
            throw Exception('文件下载不完整');
          }
        } finally {
          client.close(force: true);
        }
      }
      final bytes = await temp.readAsBytes();
      if (kind == 'image') {
        final valid =
            (bytes.length > 3 && bytes[0] == 0xff && bytes[1] == 0xd8) ||
            (bytes.length > 8 &&
                bytes[0] == 0x89 &&
                bytes[1] == 0x50 &&
                bytes[2] == 0x4e &&
                bytes[3] == 0x47) ||
            (bytes.length > 12 &&
                String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
                String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') ||
            (bytes.length > 6 &&
                String.fromCharCodes(bytes.sublist(0, 3)) == 'GIF');
        if (!valid) throw Exception('无法读取图片，请使用 JPG、PNG、WebP 或 GIF');
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        final codec = await ui.instantiateImageCodecWithSize(
          buffer,
          getTargetSize: (width, height) {
            if (width > 30000 || height > 30000) {
              throw Exception('图片尺寸过大');
            }
            final scale = (2048 / (width > height ? width : height)).clamp(
              0,
              1,
            );
            return ui.TargetImageSize(
              width: (width * scale).round().clamp(1, 2048),
              height: (height * scale).round().clamp(1, 2048),
            );
          },
        );
        final frame = await codec.getNextFrame();
        frame.image.dispose();
        codec.dispose();
        buffer.dispose();
      } else if (!_isAudio(bytes)) {
        throw Exception('无法识别音频格式，请重新选择');
      }
      final oldPath = await ClientPreferences.instance.loadMediaPath(
        kind == 'image' ? 'backgroundPath' : 'musicPath',
      );
      await temp.rename(target.path);
      final source = picked == null ? url! : '本地文件';
      if (kind == 'image') {
        await ClientPreferences.instance.saveMedia(
          backgroundPath: target.path,
          backgroundSource: source,
        );
        imageFile = target;
        imageSource = source;
      } else {
        await player.setReleaseMode(ReleaseMode.loop);
        await player.setVolume(volume);
        await player.setSource(DeviceFileSource(target.path));
        _stateSubscription ??= player.onPlayerStateChanged.listen((s) {
          playing = s == PlayerState.playing;
          _changed();
        });
        await ClientPreferences.instance.saveMedia(
          musicPath: target.path,
          musicSource: source,
          musicEnabled: true,
        );
        _musicFile = target;
        musicSource = source;
        enabled = true;
        await player.resume();
      }
      if (oldPath.isNotEmpty && oldPath != target.path) {
        final oldFile = File(oldPath);
        if (await oldFile.exists()) await oldFile.delete();
      }
      _changed();
    } catch (e) {
      error = '应用失败：${e.toString().replaceFirst('Exception: ', '')}';
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  bool _isAudio(Uint8List b) =>
      b.length > 12 &&
      (String.fromCharCodes(b.sublist(0, 3)) == 'ID3' ||
          (b[0] == 0xff && (b[1] & 0xe0) == 0xe0) ||
          String.fromCharCodes(b.sublist(4, 8)) == 'ftyp' ||
          String.fromCharCodes(b.sublist(0, 4)) == 'OggS' ||
          String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' ||
          String.fromCharCodes(b.sublist(0, 4)) == 'fLaC');

  String _audioExtension(String name) {
    final ext = name.split('.').last.toLowerCase().split('?').first;
    return const {'mp3', 'm4a', 'aac', 'ogg', 'wav', 'flac'}.contains(ext)
        ? ext
        : 'm4a';
  }

  Future<void> setEnabled(bool value) async {
    if (_musicFile == null) return;
    enabled = value;
    await ClientPreferences.instance.saveMedia(musicEnabled: value);
    if (value && musicSource.isNotEmpty) {
      await player.resume();
    } else {
      await player.pause();
    }
    _changed();
  }

  Future<void> setVolume(double value) async {
    volume = value.clamp(0, 1);
    await player.setVolume(volume);
    await ClientPreferences.instance.saveMedia(musicVolume: volume);
    _changed();
  }

  Future<void> reset(String kind) async {
    final file = kind == 'image' ? imageFile : _musicFile;
    if (kind != 'image') await player.stop();
    if (file != null && await file.exists()) await file.delete();
    if (kind == 'image') {
      imageFile = null;
      imageSource = '';
      await ClientPreferences.instance.saveMedia(
        backgroundPath: '',
        backgroundSource: '',
      );
    } else {
      _musicFile = null;
      musicSource = '';
      enabled = false;
      await ClientPreferences.instance.saveMedia(
        musicPath: '',
        musicSource: '',
        musicEnabled: false,
      );
    }
    _changed();
  }
}
