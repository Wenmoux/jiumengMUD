// [INPUT]: 本机 INI、区服线路校验、账号方案库、ANSI 适配包、修行罗盘与媒体文件。
// [OUTPUT]: 含 ANSI 按钮与角色使命分组的整卷备份、导入预览和启动切换。
// [POS]: 只交换已知设置字段。系统安全存储保持本机所有。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../core/ansi_commands.dart';
import '../core/ansi_adapter_rules.dart';
import '../core/protocol/ansi_chat.dart';
import '../core/protocol/ansi_profile.dart';
import 'automation_storage.dart';
import 'preferences.dart';

const _mib = 1024 * 1024;
const _maxBundle = 256 * _mib;
final _magic = ascii.encode('JIUMENG-SETTINGS/1\n');
final _hashId = RegExp(r'^[a-f0-9]{64}$');
final _ansiSection = RegExp(r'^ansi_[a-f0-9]{64}$');
final _customId = RegExp(r'^custom_[a-f0-9]{64}$');
final _libraryFile = RegExp(r'^automation/[a-f0-9]{64}\.json$');
final _adapterFile = RegExp(r'^ansi-adapters/([a-f0-9]{64})\.json$');
final _musicFile = RegExp(r'^media/music\.(?:m4a|mp3|aac|ogg|wav|flac)$');
const _cultivationFile = ClientPreferences.cultivationFileName;
final _poseFile = RegExp(
  r'^cultivation/portrait-[0-9]{1,4}\.(jpg|png|webp|gif)$',
);
const _fields = {
  'appearance': {
    'theme',
    'portrait',
    'terminalMode',
    'reconnect',
    'playerAvatar',
    'readingFont',
    'fontScale',
    'wallpaper',
    'chatPreviewHeight',
  },
  'chat': {'chatBlockedTypes', 'chatBlockedWords'},
  'parameters': {'commandEcho', 'androidKeepAlive'},
  'visual': {
    'skin',
    'combatEnabled',
    'reducedMotion',
    'combineHits',
    'flashEnabled',
    'shakeEnabled',
    'atmospheres',
    'flash',
  },
  'shortcuts': {'items'},
  'media': {'backgroundSource', 'musicSource', 'musicEnabled', 'musicVolume'},
  'ansiConnection': {'server'},
};
const _ansiFields = {
  'channels',
  'statusFields',
  'adapterBinding',
  'adapterAutoLogin',
  'shooterCooldown',
  'missions',
  'filters',
  'groups',
  'robotButtons',
  'directions',
  'items',
};
typedef _Sections = Map<String, Map<String, String>>;

/// Export from the same files normal callers use. The destination is replaced
/// only after the last byte has been hashed and flushed.
Future<void> exportSettingsBackup(
  File destination, {
  required Directory appearance,
}) async {
  if (!destination.path.toLowerCase().endsWith('.jmbak')) {
    throw const FormatException('备份文件名须以 .jmbak 结尾');
  }
  final prefs = ClientPreferences.instance;
  final file = await prefs.configurationFile;
  final library = await prefs.automationDirectory;
  final adapters = await prefs.ansiAdapterDirectory;
  await Isolate.run(
    () => _export(file, library, adapters, appearance, destination),
  );
}

class SettingsRestore {
  SettingsRestore._(
    this._config,
    this._folder,
    this.sections,
    this.libraries,
    this.media,
  );
  final File _config;
  final Directory _folder;
  final int sections, libraries, media;
  bool _published = false;

  /// Activation happens on cold start before the first INI read, so a running
  /// automation or settings editor cannot overwrite the newly imported data.
  void confirm() {
    if (_published) throw StateError('此配置卷已确认');
    ClientPreferences.withRestoreLock(_config, () {
      final pending = File('${_config.path}.pending');
      if (pending.existsSync()) throw StateError('已有等待重启的配置卷，请先重启');
      File('${_folder.path}/restored.ini').renameSync(pending.path);
      _published = true;
    });
  }

  void discard() {
    if (!_published && _folder.existsSync()) {
      _folder.deleteSync(recursive: true);
    }
  }
}

Future<SettingsRestore> previewSettingsBackup(File source) async {
  final config = await ClientPreferences.instance.configurationFile;
  if (File('${config.path}.pending').existsSync()) {
    throw StateError('已有等待重启的配置卷，请先重启');
  }
  return Isolate.run(() => _preview(config, source));
}

bool _supported(String s, String k) => switch (s) {
  'customConnection' => k == 'profile' || _customId.hasMatch(k),
  'entryRealms' => _hashId.hasMatch(k),
  _ when _ansiSection.hasMatch(s) => _ansiFields.contains(k),
  _ => _fields[s]?.contains(k) ?? false,
};

_Sections _parseIni(String raw) {
  final sections = <String, Map<String, String>>{};
  var section = '';
  for (final line in const LineSplitter().convert(raw)) {
    final stripped = line.trim();
    if (stripped.startsWith('[') && stripped.endsWith(']')) {
      section = stripped.substring(1, stripped.length - 1);
    } else if (section.isNotEmpty &&
        !stripped.startsWith(';') &&
        !stripped.startsWith('#')) {
      final split = line.indexOf('=');
      if (split > 0) {
        (sections[section] ??= {})[line.substring(0, split).trim()] = line
            .substring(split + 1)
            .trim();
      }
    }
  }
  return sections;
}

_Sections _portable(Object? source, {required bool importing}) {
  if (source is! Map) throw const FormatException('配置卷缺少设置分区');
  final result = <String, Map<String, String>>{};
  for (final section in source.entries) {
    final s = section.key;
    if (s is! String || section.value is! Map) {
      throw const FormatException('设置分区格式错误');
    }
    for (final pair in (section.value as Map).entries) {
      final k = pair.key;
      if (k is! String || !_supported(s, k)) {
        if (importing) throw FormatException('配置卷含未知字段 $s/$k');
        continue;
      }
      var value = pair.value;
      if (value is! String || RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
        throw FormatException('设置值无效 $s/$k');
      }
      if (s == 'customConnection' ||
          s == 'entryRealms' ||
          s == 'ansiConnection') {
        final profile = jsonDecode(value);
        if (profile is! Map<String, dynamic> ||
            profile['host'] is! String ||
            profile['port'] is! int) {
          throw FormatException('端点资料无效 $s/$k');
        }
        final host = profile['host'] as String;
        if (host.isEmpty || host.contains(RegExp(r'[\x00-\x1f\x7f@?#]'))) {
          throw FormatException('端点含私密授权或无效字符，请在本机重新填写 $s/$k');
        }
        final allowed = switch (s) {
          'entryRealms' => {'host', 'port', 'page'},
          'ansiConnection' => {
            'host',
            'port',
            'mode',
            'encoding',
            'lineEnding',
          },
          _ => {
            'host',
            'port',
            'mode',
            'encoding',
            'lineEnding',
            'account',
            'remember',
            'webSocket',
            'profile',
            'autoLogin',
          },
        };
        if (importing && profile.keys.any((key) => !allowed.contains(key))) {
          throw FormatException('端点资料含未知或私密字段 $s/$k');
        }
        if (s == 'customConnection') {
          if (!validProfileTransport(profile) ||
              profile.containsKey('profile') &&
                  !AnsiProfile.ids.contains(profile['profile']) ||
              profile.containsKey('autoLogin') &&
                  profile['autoLogin'] is! bool) {
            throw FormatException('区服适配或登录选项无效 $s/$k');
          }
          if (profile['account'] is! String ||
              !{'zj', 'ansi'}.contains(profile['mode'])) {
            throw FormatException('账号资料无效 $s/$k');
          }
          if (k != 'profile' && k != connectionCredentialKey(profile)) {
            throw FormatException('账号索引与端点不匹配 $s/$k');
          }
        }
        value = jsonEncode({
          for (final key in allowed)
            if (profile.containsKey(key)) key: profile[key],
        });
      } else if (k == 'adapterAutoLogin' &&
          !{'true', 'false', ''}.contains(value)) {
        throw const FormatException('自动登录设置无效');
      } else if (k == 'channels') {
        parseAnsiChannels(jsonDecode(value));
      } else if (k == 'statusFields') {
        final fields = jsonDecode(value);
        if (fields is! List ||
            fields.isNotEmpty && fields.length != 7 ||
            fields.any((e) => e is! String))
          throw const FormatException('状态字段须为七项文字列表或空列表');
      } else if (k == 'groups') {
        AnsiCommandGroup.parse(jsonDecode(value));
      } else if (k == 'missions') {
        value = jsonEncode(MissionPreferences.fromJson(jsonDecode(value)));
      } else if (k == 'adapterBinding' &&
          value.isNotEmpty &&
          !_hashId.hasMatch(value)) {
        throw FormatException('适配包绑定散列无效 $s/$k');
      } else if (const {
        'items',
        'chatBlockedWords',
        'directions',
        'filters',
      }.contains(k)) {
        final json = jsonDecode(value);
        if (const {'items', 'chatBlockedWords'}.contains(k)
            ? json is! List
            : json is! Map) {
          throw FormatException('设置格式错误 $s/$k');
        }
      } else if (s == 'media' && k.endsWith('Source') && value.isNotEmpty) {
        final uri = Uri.tryParse(value);
        if (uri == null ||
            !(uri.scheme == 'https' || uri.scheme == 'http') ||
            uri.userInfo.isNotEmpty ||
            uri.hasQuery ||
            uri.hasFragment) {
          value = '本地文件';
        }
      }
      (result[s] ??= {})[k] = value;
    }
  }
  return result;
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

void _copy(
  RandomAccessFile input,
  RandomAccessFile output,
  int left,
  ByteConversionSink hash,
) {
  final buffer = Uint8List(64 * 1024);
  while (left > 0) {
    final count = input.readIntoSync(buffer, 0, left.clamp(0, buffer.length));
    if (count == 0) throw const FormatException('配置卷或原文件提前结束');
    output.writeFromSync(buffer, 0, count);
    hash.addSlice(buffer, 0, count, false);
    left -= count;
  }
}

int _limit(String name) => _libraryFile.hasMatch(name)
    ? 6000000
    : _adapterFile.hasMatch(name)
    ? maxAnsiAdapterBytes
    : name == _cultivationFile
    ? 2 * _mib
    : _poseFile.hasMatch(name)
    ? 12 * _mib
    : name == 'media/background.img'
    ? 12 * _mib
    : _musicFile.hasMatch(name)
    ? 30 * _mib
    : 0;

String _name(FileSystemEntity file) =>
    file.uri.pathSegments.where((s) => s.isNotEmpty).last;

Map<String, dynamic> _cultivationProfiles(
  String source,
  String Function(String) mapPath,
) {
  final profiles = jsonDecode(source);
  if (profiles is! Map<String, dynamic>) {
    throw const FormatException('修行罗盘缺少角色配置');
  }
  const poses = {'idle', 'meditate', 'rest', 'combat', 'practice', 'enlighten'};
  for (final profile in profiles.values) {
    if (profile is! Map<String, dynamic> || profile['version'] != 1) {
      throw const FormatException('修行罗盘角色配置版本不支持');
    }
    final paths = profile['customPoseFiles'];
    if (paths == null) continue;
    if (paths is! Map<String, dynamic> ||
        paths.entries.any(
          (e) =>
              !poses.contains(e.key) ||
              e.value is! String ||
              (e.value as String).isEmpty,
        )) {
      throw const FormatException('修行立绘配置格式错误');
    }
    profile['customPoseFiles'] = paths.map(
      (pose, path) => MapEntry(pose, mapPath(path as String)),
    );
  }
  return profiles;
}

String _portraitExtension(File file) {
  if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
          FileSystemEntityType.file ||
      file.lengthSync() > 12 * _mib) {
    throw const FormatException('请在修行罗盘重新选择可读取的 12 MiB 以内立绘');
  }
  final input = file.openSync();
  try {
    final bytes = input.readSync(12);
    if (bytes.length >= 12) {
      if (listEqualsBytes(bytes.sublist(0, 8), const [
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
      ])) {
        return 'png';
      }
      if (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) return 'jpg';
      final marker = latin1.decode(bytes);
      if (marker.startsWith('GIF87a') || marker.startsWith('GIF89a')) {
        return 'gif';
      }
      if (marker.startsWith('RIFF') && marker.endsWith('WEBP')) return 'webp';
    }
    throw const FormatException('修行立绘须为 PNG、JPEG、GIF 或 WebP');
  } finally {
    input.closeSync();
  }
}

void _export(
  File config,
  Directory library,
  Directory adapters,
  Directory appearance,
  File destination,
) {
  if (config.existsSync() && config.lengthSync() > 8 * _mib) {
    throw const FormatException('本机设置超过 8 MiB');
  }
  final raw = config.existsSync() ? config.readAsStringSync() : '';
  final ini = _parseIni(raw);
  final files = <String, File>{};
  for (final section in ini.entries) {
    if (!_ansiSection.hasMatch(section.key)) continue;
    final binding = section.value['adapterBinding'] ?? '';
    if (binding.isEmpty) continue;
    if (!_hashId.hasMatch(binding)) throw const FormatException('适配包绑定散列无效');
    final adapter = File('${adapters.path}/$binding.json');
    if (!adapter.existsSync() || adapter.lengthSync() > maxAnsiAdapterBytes)
      throw const FormatException('绑定的适配包缺失或超限');
    _validateAdapterFile(adapter, binding);
    files['ansi-adapters/$binding.json'] = adapter;
  }
  if (library.existsSync()) {
    for (final entry
        in library.listSync(followLinks: false).whereType<File>()) {
      final name = 'automation/${_name(entry)}';
      if (_libraryFile.hasMatch(name)) files[name] = entry;
    }
  }
  for (final kind in ['background', 'music']) {
    final path = ini['media']?['${kind}Path'] ?? '';
    if (path.isEmpty) continue;
    final file = File(path);
    final real = File(file.resolveSymbolicLinksSync());
    final dir = real.parent.path;
    final generation = ini['storage']?['generation'];
    final importedMedia = Directory('${config.parent.path}/$generation/media');
    if (!(appearance.existsSync() &&
            dir == appearance.resolveSymbolicLinksSync()) &&
        !(generation != null &&
            RegExp(r'^restore-[a-zA-Z0-9_-]+$').hasMatch(generation) &&
            importedMedia.existsSync() &&
            dir == importedMedia.resolveSymbolicLinksSync())) {
      throw FormatException('请先从媒体页重新选取 $kind 文件');
    }
    final ext = kind == 'background'
        ? 'img'
        : _name(file).split('.').last.toLowerCase();
    files['media/$kind.$ext'] = real;
  }
  final wheel = ClientPreferences.cultivationFileFor(
    config,
    ini['storage']?['generation'],
  );
  if (wheel.existsSync() && wheel.lengthSync() > _limit(_cultivationFile)) {
    throw const FormatException('修行罗盘配置超过 2 MiB');
  }
  final wheelRaw = wheel.existsSync() ? wheel.readAsStringSync() : '{}';
  final portraits = <String, String>{};
  final wheelBackup = utf8.encode(
    jsonEncode(
      _cultivationProfiles(wheelRaw, (path) {
        final file = File(path).absolute;
        return portraits.putIfAbsent(file.path, () {
          final name =
              'cultivation/portrait-${portraits.length}.${_portraitExtension(file)}';
          files[name] = file;
          return name;
        });
      }),
    ),
  );
  final lengths = {
    _cultivationFile: wheelBackup.length,
    for (final e in files.entries) e.key: e.value.lengthSync(),
  };
  final header = utf8.encode(
    jsonEncode({
      'settings': _portable(ini, importing: false),
      'files': lengths,
    }),
  );
  if (wheelBackup.length > _limit(_cultivationFile) ||
      lengths.length > 4098 ||
      header.length > 8 * _mib ||
      _magic.length +
              4 +
              header.length +
              lengths.values.fold(32, (a, b) => a + b) >
          _maxBundle) {
    throw const FormatException('整卷超过 256 MiB 或设置超过 8 MiB');
  }
  destination.parent.createSync(recursive: true);
  final temp = destination.parent.createTempSync('.settings-export-');
  try {
    final file = File('${temp.path}/bundle');
    final out = file.openSync(mode: FileMode.write);
    try {
      final digest = _DigestSink();
      final hash = sha256.startChunkedConversion(digest)..add(header);
      out.writeFromSync(_magic);
      out.writeFromSync(
        (ByteData(4)..setUint32(0, header.length)).buffer.asUint8List(),
      );
      out.writeFromSync(header);
      out.writeFromSync(wheelBackup);
      hash.add(wheelBackup);
      for (final e in files.entries) {
        final size = lengths[e.key]!;
        if (size <= 0 || size > _limit(e.key)) {
          throw FormatException('文件大小或类型不受支持 ${e.key}');
        }
        if (_libraryFile.hasMatch(e.key)) {
          final contents = e.value.readAsBytesSync();
          if (contents.length != size) throw StateError('方案在导出期间变化，请重试');
          AutomationStorage.decode(utf8.decode(contents));
          out.writeFromSync(contents);
          hash.add(contents);
          continue;
        }
        if (_adapterFile.hasMatch(e.key)) {
          _validateAdapterFile(e.value, _adapterFile.firstMatch(e.key)![1]!);
        }
        final input = e.value.openSync();
        try {
          _copy(input, out, size, hash);
          if (input.lengthSync() != size) throw StateError('配置在导出期间变化，请重试');
        } finally {
          input.closeSync();
        }
      }
      if ((config.existsSync() ? config.readAsStringSync() : '') != raw) {
        throw StateError('配置在导出期间变化，请重试');
      }
      if ((wheel.existsSync() ? wheel.readAsStringSync() : '{}') != wheelRaw) {
        throw StateError('修行罗盘在导出期间变化，请重试');
      }
      hash.close();
      out.writeFromSync(digest.value.bytes);
      out.flushSync();
    } finally {
      out.closeSync();
    }
    file.renameSync(destination.path);
  } finally {
    temp.deleteSync(recursive: true);
  }
}

SettingsRestore _preview(File config, File source) {
  if (source.lengthSync() > _maxBundle) {
    throw const FormatException('整卷超过 256 MiB');
  }
  config.parent.createSync(recursive: true);
  final folder = config.parent.createTempSync('restore-');
  try {
    final input = source.openSync();
    try {
      if (input.lengthSync() > _maxBundle) {
        throw const FormatException('整卷超过 256 MiB');
      }
      if (!listEqualsBytes(input.readSync(_magic.length), _magic)) {
        throw const FormatException('请选择旧梦泥巴 .jmbak 配置卷');
      }
      final size = input.readSync(4);
      if (size.length != 4) throw const FormatException('配置卷索引截断');
      final n = ByteData.sublistView(size).getUint32(0);
      if (n > 8 * _mib || n > input.lengthSync() - input.positionSync() - 32) {
        throw const FormatException('配置卷索引长度错误');
      }
      final header = input.readSync(n);
      final data = jsonDecode(utf8.decode(header));
      if (data is! Map ||
          data['files'] is! Map ||
          (data['files'] as Map).length > 4098) {
        throw const FormatException('配置卷缺少文件索引');
      }
      final settings = _portable(data['settings'], importing: true);
      final sectionCount = settings.length;
      final digest = _DigestSink();
      final hash = sha256.startChunkedConversion(digest)..add(header);
      var libraries = 0, media = 0;
      File? wheel;
      final portraits = <String, File>{};
      for (final e in (data['files'] as Map).entries) {
        final name = e.key, length = e.value;
        if (name is! String ||
            length is! int ||
            length <= 0 ||
            length > _limit(name) ||
            length > input.lengthSync() - input.positionSync() - 32) {
          throw const FormatException('配置卷含未知文件或长度错误');
        }
        final file = File('${folder.path}/$name');
        file.parent.createSync(recursive: true);
        final out = file.openSync(mode: FileMode.write);
        try {
          _copy(input, out, length, hash);
          out.flushSync();
        } finally {
          out.closeSync();
        }
        if (_libraryFile.hasMatch(name)) {
          AutomationStorage.decode(file.readAsStringSync());
          libraries++;
        } else if (_adapterFile.hasMatch(name)) {
          _validateAdapterFile(file, _adapterFile.firstMatch(name)![1]!);
        } else if (name == _cultivationFile) {
          wheel = file;
        } else if (_poseFile.hasMatch(name)) {
          if (!name.endsWith('.${_portraitExtension(file)}')) {
            throw const FormatException('修行立绘格式与配置卷索引不一致');
          }
          portraits[name] = file;
          media++;
        } else {
          final key = name == 'media/background.img'
              ? 'backgroundPath'
              : 'musicPath';
          if ((settings['media'] ??= {}).containsKey(key)) {
            throw const FormatException('媒体文件重复');
          }
          settings['media']![key] = file.path;
          media++;
        }
      }
      hash.close();
      if (!listEqualsBytes(digest.value.bytes, input.readSync(32)) ||
          input.positionSync() != input.lengthSync()) {
        throw const FormatException('配置卷 SHA-256 不一致或存在多余数据');
      }
      final referenced = <String>{};
      final adapterReferences = <String>{};
      for (final section in settings.entries) {
        if (!_ansiSection.hasMatch(section.key)) continue;
        final binding = section.value['adapterBinding'] ?? '';
        if (binding.isEmpty) continue;
        final name = 'ansi-adapters/$binding.json';
        if (!(data['files'] as Map).containsKey(name))
          throw const FormatException('配置卷缺少绑定的 ANSI 适配包');
        adapterReferences.add(name);
      }
      if ((data['files'] as Map).keys
          .whereType<String>()
          .where(_adapterFile.hasMatch)
          .any((name) => !adapterReferences.contains(name))) {
        throw const FormatException('配置卷包含未绑定的 ANSI 适配包');
      }
      if (wheel != null) {
        final profiles = _cultivationProfiles(wheel.readAsStringSync(), (path) {
          final image = portraits[path];
          if (image == null) throw const FormatException('修行罗盘引用了卷外立绘或缺少对应文件');
          referenced.add(path);
          return image.path;
        });
        wheel.writeAsStringSync(jsonEncode(profiles), flush: true);
      }
      if (referenced.length != portraits.length) {
        throw const FormatException('配置卷包含没有对应修行档案的立绘');
      }
      settings['storage'] = {'generation': _name(folder)};
      final ini = [
        for (final s in settings.entries) ...[
          '[${s.key}]',
          for (final e in s.value.entries) '${e.key}=${e.value}',
        ],
      ].join('\r\n');
      File('${folder.path}/restored.ini')
          .writeAsStringSync('$ini\r\n', flush: true);
      return SettingsRestore._(config, folder, sectionCount, libraries, media);
    } finally {
      input.closeSync();
    }
  } catch (_) {
    folder.deleteSync(recursive: true);
    rethrow;
  }
}

void _validateAdapterFile(File file, String digest) {
  final source = file.readAsStringSync();
  if (sha256.convert(utf8.encode(source)).toString() != digest)
    throw const FormatException('ANSI 适配包散列不匹配');
  AnsiAdapterPackage.decode(source);
}

bool listEqualsBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
