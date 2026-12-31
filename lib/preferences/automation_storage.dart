// [INPUT]: 当前配置卷、连接身份、自动化方案与 Lua 插件包。
// [OUTPUT]: 按账号恢复自动化数据和独立 Lua 插件源码、文件、预检及启用状态。
// [POS]: 本地自动化与插件库；草稿隔离，插件状态采用原子替换。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../core/automation_aliases.dart';
import '../core/automation_models.dart';
import '../core/lua_plugins.dart';
import 'preferences.dart';

typedef AutomationLibrary = ({
  List<AutomationTrigger> rules,
  List<AutomationRobot> robots,
});

class AutomationStorage {
  const AutomationStorage(this.scope);
  final String scope;
  static const empty = (
    rules: <AutomationTrigger>[],
    robots: <AutomationRobot>[],
  );
  static AutomationLibrary _demo = empty;
  static List<AutomationAlias> _demoAliases = const [];
  static final _demoIcons = <String, String>{};
  static final _pendingWrites = <String, Future<void>>{};

  Future<File> _file() async {
    final root = await ClientPreferences.instance.automationDirectory;
    final key = sha256.convert(utf8.encode(scope));
    final sep = Platform.pathSeparator;
    return File('${root.path}$sep$key.json');
  }

  Future<AutomationLibrary> read() async {
    if (scope == 'demo') {
      await _pendingWrites['demo'];
      return _demo;
    }
    final file = await _file();
    await _pendingWrites[file.path];
    final source = await _readFile(file);
    return source == null ? empty : decode(source);
  }

  Future<List<AutomationAlias>> readAliases() async {
    if (scope == 'demo') {
      await _pendingWrites['demo'];
      return _demoAliases;
    }
    final file = await _file();
    await _pendingWrites[file.path];
    final source = await _readFile(file);
    return source == null ? const [] : decodeAliases(source);
  }

  static Map<String, String> _icons(String? source) {
    final raw = source == null ? null : _checkedRaw(source)['icons'];
    return {
      if (raw is Map)
        for (final item in raw.entries.take(600))
          if (item.key is String &&
              item.value is String &&
              (item.value as String).length <= 24)
            item.key as String: item.value as String,
    };
  }

  Future<Map<String, String>> readIcons() async {
    if (scope == 'demo') return Map.of(_demoIcons);
    final file = await _file();
    await _pendingWrites[file.path];
    return _icons(await _readFile(file));
  }

  Future<void> setIcon(String id, String? choice) => _modify((file) async {
    final source = file == null ? null : await _readFile(file);
    final icons = file == null ? _demoIcons : _icons(source);
    if (choice == null) {
      icons.remove(id);
    } else {
      icons[id] = choice;
    }
    if (file != null) {
      await _writeFile(
        file,
        source == null ? empty : decode(source),
        source == null ? const [] : decodeAliases(source),
        icons,
      );
    }
  });

  static Future<String?> _readFile(File file) async {
    if (!await file.exists()) return null;
    if (await file.length() > 6000000) {
      throw const FormatException('本机方案库过大');
    }
    return file.readAsString();
  }

  static Map<String, dynamic> _checkedRaw(String source) {
    if (utf8.encode(source).length > 6000000) {
      throw const FormatException('本机方案库过大');
    }
    final raw = jsonDecode(source);
    if (raw is! Map<String, dynamic> ||
        raw['version'] != 1 ||
        raw['rules'] is! String ||
        raw['robots'] is! String ||
        (raw['aliases'] != null && raw['aliases'] is! String) ||
        (raw['ruleIds'] != null &&
            (raw['ruleIds'] is! List ||
                !(raw['ruleIds'] as List).every((item) => item is String)))) {
      throw const FormatException('本机方案库格式不正确，原文件已保留');
    }
    if (raw['aliases'] != null) {
      decodeAutomationAliases(raw['aliases'] as String);
    }
    return raw;
  }

  static AutomationLibrary decode(String source) {
    final raw = _checkedRaw(source);
    return (
      rules: decodeAutomationTriggers(
        raw['rules'] as String,
        allowEmpty: true,
        localIds: (raw['ruleIds'] as List?)?.cast<String>(),
      ),
      robots: decodeAutomationRobots(raw['robots'] as String, allowEmpty: true),
    );
  }

  static List<AutomationAlias> decodeAliases(String source) {
    final raw = _checkedRaw(source);
    return raw['aliases'] == null
        ? const []
        : decodeAutomationAliases(raw['aliases'] as String);
  }

  Future<void> save(
    AutomationLibrary library, {
    Iterable<AutomationAlias>? aliases,
  }) async {
    if (library.rules.length > maxAutomationTriggers ||
        library.robots.length > 20) {
      throw const FormatException('每个账号最多 $maxAutomationTriggers 条触发器、20 个机器人');
    }
    final rules = encodeAutomationTriggers(library.rules);
    final robots = encodeAutomationRobots(library.robots);
    if (rules.length > automationTriggerLimit ||
        robots.length > automationRobotLimit) {
      throw const FormatException('方案库已达容量上限');
    }
    final nextAliases = aliases == null
        ? null
        : List<AutomationAlias>.unmodifiable(aliases);
    if (nextAliases != null) encodeAutomationAliases(nextAliases);
    await _modify((file) async {
      if (file == null) {
        _demo = library;
        if (nextAliases != null) _demoAliases = nextAliases;
        return;
      }
      final source = await _readFile(file);
      final savedAliases =
          nextAliases ??
          (source == null ? const <AutomationAlias>[] : decodeAliases(source));
      if (source != null) decode(source);
      await _writeFile(file, library, savedAliases, _icons(source));
    });
  }

  Future<void> saveAliases(Iterable<AutomationAlias> aliases) async {
    final next = List<AutomationAlias>.unmodifiable(aliases);
    encodeAutomationAliases(next);
    await _modify((file) async {
      if (file == null) {
        _demoAliases = next;
        return;
      }
      final source = await _readFile(file);
      final library = source == null ? empty : decode(source);
      await _writeFile(file, library, next, _icons(source));
    });
  }

  Future<AutomationLibrary> mergeImported({
    Iterable<AutomationTrigger> rules = const [],
    Iterable<AutomationRobot> robots = const [],
    Iterable<AutomationAlias> aliases = const [],
  }) {
    final importedRules = List<AutomationTrigger>.unmodifiable(rules);
    final importedRobots = List<AutomationRobot>.unmodifiable(robots);
    final importedAliases = List<AutomationAlias>.unmodifiable(aliases);
    return _modify((file) async {
      final source = file == null ? null : await _readFile(file);
      final stored = source == null ? empty : decode(source);
      final storedAliases = source == null
          ? const <AutomationAlias>[]
          : decodeAliases(source);
      final current = file == null ? _demo : stored;
      final currentAliases = file == null ? _demoAliases : storedAliases;
      final mergedRules = {
        for (final rule in current.rules) rule.id: rule,
        for (final rule in importedRules) rule.id: rule,
      };
      final mergedRobots = {
        for (final robot in current.robots) robot.id: robot,
        for (final robot in importedRobots) robot.id: robot,
      };
      final mergedAliases = {
        for (final alias in currentAliases) alias.id: alias,
        for (final alias in importedAliases) alias.id: alias,
      };
      final next = (
        rules: List<AutomationTrigger>.unmodifiable(mergedRules.values),
        robots: List<AutomationRobot>.unmodifiable(mergedRobots.values),
      );
      final nextAliases = List<AutomationAlias>.unmodifiable(
        mergedAliases.values,
      );
      if (next.rules.length > maxAutomationTriggers ||
          next.robots.length > 20) {
        throw const FormatException(
          '每个账号最多 $maxAutomationTriggers 条触发器、20 个机器人',
        );
      }
      if (encodeAutomationTriggers(next.rules).length >
              automationTriggerLimit ||
          encodeAutomationRobots(next.robots).length > automationRobotLimit) {
        throw const FormatException('方案库已达容量上限');
      }
      encodeAutomationAliases(nextAliases);
      if (file == null) {
        _demo = next;
        _demoAliases = nextAliases;
      } else {
        await _writeFile(file, next, nextAliases, _icons(source));
      }
      return next;
    });
  }

  Future<T> _modify<T>(Future<T> Function(File?) update) async {
    final file = scope == 'demo' ? null : await _file();
    final key = file?.path ?? 'demo';
    final preceding = _pendingWrites[key] ?? Future<void>.value();
    final operation = preceding.then((_) => update(file));
    final completion = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    _pendingWrites[key] = completion;
    try {
      return await operation;
    } finally {
      if (identical(_pendingWrites[key], completion)) {
        _pendingWrites.remove(key);
      }
    }
  }

  static Future<void> _writeFile(
    File file,
    AutomationLibrary library,
    List<AutomationAlias> aliases,
    Map<String, String> icons,
  ) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.${newAutomationId()}.tmp');
    try {
      await temporary.writeAsString(
        jsonEncode({
          'version': 1,
          if (icons.isNotEmpty) 'icons': icons,
          'rules': encodeAutomationTriggers(library.rules),
          'robots': encodeAutomationRobots(library.robots),
          'ruleIds': library.rules.map((rule) => rule.id).toList(),
          if (aliases.isNotEmpty) 'aliases': encodeAutomationAliases(aliases),
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}

class LuaPluginRecord {
  const LuaPluginRecord(
    this.bundle, {
    this.enabled = true,
    this.validated = false,
  });
  final LuaPluginBundle bundle;
  final bool enabled;
  final bool validated;
}

class LuaPluginStorage {
  static final _pendingPluginWrites = <String, Future<void>>{};
  const LuaPluginStorage(this.scope);
  final String scope;

  Future<Directory> _backupDirectory() async {
    final root = await ClientPreferences.instance.automationDirectory;
    final key = sha256.convert(utf8.encode(scope));
    return Directory('${root.path}${Platform.pathSeparator}lua-$key-backups');
  }

  Future<void> backup(LuaPluginRecord record) async {
    if (scope == 'demo') return;
    final directory = await _backupDirectory();
    await directory.create(recursive: true);
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final file = File(
      '${directory.path}${Platform.pathSeparator}${record.bundle.id}-$stamp-${newAutomationId()}.json',
    );
    await file.writeAsString(
      jsonEncode({
        ..._encodeBundle(record.bundle),
        'enabled': record.enabled,
        'validated': record.validated,
        'backedUpAt': DateTime.now().toUtc().toIso8601String(),
      }),
      flush: true,
    );
  }

  Future<File> _file() async {
    final root = await ClientPreferences.instance.automationDirectory;
    final key = sha256.convert(utf8.encode(scope));
    return File('${root.path}${Platform.pathSeparator}lua-$key.json');
  }

  Future<List<LuaPluginRecord>> read() async {
    if (scope == 'demo') return const [];
    final file = await _file();
    if (!await file.exists()) return const [];
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
      throw const FormatException('Lua 插件库版本无效');
    }
    final plugins = decoded['plugins'];
    if (plugins is! List || plugins.length > 32) {
      throw const FormatException('Lua 插件库数量无效');
    }
    return [
      for (final item in plugins)
        if (item is Map<String, dynamic>)
          LuaPluginRecord(
            _decodeBundle(item),
            enabled: item['enabled'] != false,
            validated: item['validated'] == true || item['enabled'] == true,
          ),
    ];
  }

  Future<void> save(Iterable<LuaPluginRecord> records) async {
    if (scope == 'demo') return;
    final list = records.toList(growable: false);
    if (list.length > 32) throw const FormatException('最多保存 32 个 Lua 插件');
    final file = await _file();
    final previous = _pendingPluginWrites[file.path] ?? Future<void>.value();
    final write = previous.then((_) => _write(file, list));
    _pendingPluginWrites[file.path] = write;
    try {
      await write;
    } finally {
      if (identical(_pendingPluginWrites[file.path], write)) {
        _pendingPluginWrites.remove(file.path);
      }
    }
  }

  Future<void> _write(File file, List<LuaPluginRecord> list) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.${newAutomationId()}.tmp');
    try {
      await temporary.writeAsString(
        jsonEncode({
          'version': 1,
          'plugins': [
            for (final record in list)
              {
                ..._encodeBundle(record.bundle),
                'enabled': record.enabled,
                'validated': record.validated,
              },
          ],
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  static Map<String, dynamic> _encodeBundle(LuaPluginBundle bundle) => {
    'id': bundle.id,
    'name': bundle.name,
    'entryModule': bundle.entryModule,
    'sources': bundle.sources,
    'files': bundle.files,
  };

  static LuaPluginBundle _decodeBundle(Map<String, dynamic> raw) {
    Map<String, String> strings(Object? value, String label) {
      if (value is! Map || value.length > 128) {
        throw FormatException('Lua 插件$label无效');
      }
      final result = <String, String>{};
      for (final entry in value.entries) {
        if (entry.key is! String || entry.value is! String) {
          throw FormatException('Lua 插件$label字段无效');
        }
        result[entry.key as String] = entry.value as String;
      }
      return result;
    }

    final sources = strings(raw['sources'], '源码');
    final files = strings(raw['files'], '数据文件');
    final bundle = LuaPluginBundle(
      id: raw['id'] as String? ?? '',
      name: raw['name'] as String? ?? '',
      entryModule: raw['entryModule'] as String? ?? '',
      sources: sources,
      files: files,
    );
    if (bundle.id.isEmpty ||
        bundle.name.isEmpty ||
        !sources.containsKey(bundle.entryModule) ||
        sources.values.fold<int>(0, (sum, text) => sum + text.length) >
            8 * 1024 * 1024 ||
        files.values.fold<int>(0, (sum, text) => sum + text.length) >
            8 * 1024 * 1024) {
      throw const FormatException('Lua 插件内容超出限制或入口缺失');
    }
    return bundle;
  }
}
