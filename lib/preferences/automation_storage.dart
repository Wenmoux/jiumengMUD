// [INPUT]: 当前配置卷、连接身份、自动化方案与 Lua 插件包。
// [OUTPUT]: 账号方案、图标和别名的一致快照，独立的 Lua 源码、文件与启用状态。
// [POS]: 本地自动化与插件库；草稿隔离，插件状态采用原子替换。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../core/automation_aliases.dart';
import '../core/automation_models.dart';
import '../core/lua_plugins.dart';
import 'preferences.dart';

typedef AutomationLibrary = ({
  List<AutomationTrigger> rules,
  List<AutomationRobot> robots,
});

typedef AutomationSnapshot = ({
  AutomationLibrary library,
  List<AutomationAlias> aliases,
  Map<String, String> icons,
});

// 小库直接读，大库的 JSON、规则编译和脚本验证移到工作 isolate。
const _backgroundDecodeBytes = 64 * 1024;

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

  Future<AutomationLibrary> read() async => (await readSnapshot()).library;

  Future<AutomationSnapshot> readSnapshot() async {
    if (scope == 'demo') {
      await _pendingWrites['demo'];
      return (library: _demo, aliases: _demoAliases, icons: Map.of(_demoIcons));
    }
    final file = await _file();
    await _pendingWrites[file.path];
    final source = await _readFile(file);
    return source != null && source.length >= _backgroundDecodeBytes
        ? Isolate.run(() => _snapshot(source))
        : _snapshot(source);
  }

  Future<List<AutomationAlias>> readAliases() async {
    if (scope == 'demo') {
      await _pendingWrites['demo'];
      return _demoAliases;
    }
    final file = await _file();
    await _pendingWrites[file.path];
    final source = await _readFile(file);
    if (source == null) return const [];
    return source.length >= _backgroundDecodeBytes
        ? Isolate.run(() => decodeAliases(source))
        : decodeAliases(source);
  }

  static Map<String, String> _icons(Object? raw) {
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
    final source = await _readFile(file);
    if (source == null) return {};
    return _icons(_checkedRaw(source).data['icons']);
  }

  Future<void> setIcon(String id, String? choice) => _modify((file) async {
    final saved = _snapshot(file == null ? null : await _readFile(file));
    final icons = file == null ? _demoIcons : saved.icons;
    if (choice == null) {
      icons.remove(id);
    } else {
      icons[id] = choice;
    }
    if (file != null) {
      await _writeFile(file, saved.library, saved.aliases, icons);
    }
  });

  static Future<String?> _readFile(File file) async {
    if (!await file.exists()) return null;
    if (await file.length() > 6000000) {
      throw const FormatException('本机方案库过大');
    }
    return file.readAsString();
  }

  static ({Map<String, dynamic> data, List<AutomationAlias> aliases})
  _checkedRaw(String source) {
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
    return (
      data: raw,
      aliases: raw['aliases'] == null
          ? const <AutomationAlias>[]
          : decodeAutomationAliases(raw['aliases'] as String),
    );
  }

  static AutomationSnapshot _snapshot(String? source) {
    if (source == null) {
      return (
        library: empty,
        aliases: const <AutomationAlias>[],
        icons: <String, String>{},
      );
    }
    final (:data, :aliases) = _checkedRaw(source);
    return (
      aliases: aliases,
      icons: _icons(data['icons']),
      library: (
        rules: decodeAutomationTriggers(
          data['rules'] as String,
          allowEmpty: true,
          localIds: (data['ruleIds'] as List?)?.cast<String>(),
        ),
        robots: decodeAutomationRobots(
          data['robots'] as String,
          allowEmpty: true,
        ),
      ),
    );
  }

  static AutomationLibrary decode(String source) => _snapshot(source).library;

  static List<AutomationAlias> decodeAliases(String source) =>
      _checkedRaw(source).aliases;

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
      final saved = _snapshot(await _readFile(file));
      await _writeFile(
        file,
        library,
        nextAliases ?? saved.aliases,
        saved.icons,
      );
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
      final saved = _snapshot(await _readFile(file));
      await _writeFile(file, saved.library, next, saved.icons);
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
      final saved = _snapshot(file == null ? null : await _readFile(file));
      final current = file == null ? _demo : saved.library;
      final currentAliases = file == null ? _demoAliases : saved.aliases;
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
        await _writeFile(file, next, nextAliases, saved.icons);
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
  LuaPluginRecord(
    this.bundle, {
    this.enabled = true,
    this.validated = false,
    Map<String, String> variables = const {},
  }) : variables = Map.unmodifiable(variables);
  final LuaPluginBundle bundle;
  final bool enabled;
  final bool validated;
  final Map<String, String> variables;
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
    await _pendingPluginWrites[file.path];
    if (!await file.exists()) return const [];
    final source = await file.readAsString();
    return source.length >= _backgroundDecodeBytes
        ? Isolate.run(() => _decode(source))
        : _decode(source);
  }

  static List<LuaPluginRecord> _decode(String source) {
    final decoded = jsonDecode(source);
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
            variables: _variables(item['variables']),
          ),
    ];
  }

  // 同一份插件列表只排队一次，开始序列化后产生的变更进入下一次写入。
  static final _queued =
      <String, ({List<LuaPluginRecord> records, Future<void> write})>{};

  Future<void> save(
    Iterable<LuaPluginRecord> records, {
    bool coalesce = false,
  }) async {
    if (scope == 'demo') return;
    final list = coalesce && records is List<LuaPluginRecord>
        ? records
        : records.toList(growable: false);
    if (list.length > 32) throw const FormatException('最多保存 32 个 Lua 插件');
    final file = await _file();
    final key = file.path;
    final pending = _queued[key];
    if (coalesce && pending != null && identical(pending.records, list)) {
      return pending.write;
    }
    final previous = _pendingPluginWrites[key] ?? Future<void>.value();
    late final Future<void> write;
    write = previous.then((_) {
      if (identical(_queued[key]?.write, write)) _queued.remove(key);
      return _write(file, list);
    });
    _queued[key] = (records: list, write: write);
    final completion = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _pendingPluginWrites[key] = completion;
    try {
      await write;
    } finally {
      if (identical(_pendingPluginWrites[key], completion)) {
        _pendingPluginWrites.remove(key);
      }
    }
  }

  static String _encode(List<LuaPluginRecord> list) => jsonEncode({
    'version': 1,
    'plugins': [
      for (final record in list)
        {
          ..._encodeBundle(record.bundle),
          'enabled': record.enabled,
          'validated': record.validated,
          if (record.variables.isNotEmpty) 'variables': record.variables,
        },
    ],
  });

  static Future<void> _write(File file, List<LuaPluginRecord> list) async {
    var size = 0;
    for (final record in list) {
      final bundle = record.bundle;
      _validate(bundle);
      _variables(record.variables);
      for (final text in bundle.sources.values.followedBy(
        bundle.files.values,
      )) {
        size += text.length;
      }
    }
    final content = size >= _backgroundDecodeBytes
        ? await Isolate.run(() => _encode(list))
        : _encode(list);
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.${newAutomationId()}.tmp');
    try {
      await temporary.writeAsString(content, flush: true);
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

  static Map<String, String> _variables(Object? raw) {
    if (raw == null) return const {};
    if (raw is! Map || raw.length > 2048) {
      throw const FormatException('Lua 插件变量无效');
    }
    final result = <String, String>{};
    for (final entry in raw.entries) {
      if (entry.key is! String ||
          entry.value is! String ||
          (entry.key as String).isEmpty ||
          (entry.key as String).length > 138 ||
          (entry.value as String).length > 8192) {
        throw const FormatException('Lua 插件变量无效');
      }
      result[entry.key as String] = entry.value as String;
    }
    return Map.unmodifiable(result);
  }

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
    _validate(bundle);
    return bundle;
  }

  static void _validate(LuaPluginBundle bundle) {
    final sources = bundle.sources;
    final files = bundle.files;
    if (bundle.id.isEmpty ||
        bundle.name.isEmpty ||
        sources.length > 128 ||
        files.length > 128 ||
        !sources.containsKey(bundle.entryModule) ||
        sources.values.fold<int>(0, (sum, text) => sum + text.length) >
            8 * 1024 * 1024 ||
        files.values.fold<int>(0, (sum, text) => sum + text.length) >
            8 * 1024 * 1024) {
      throw const FormatException('Lua 插件内容超出限制或入口缺失');
    }
  }
}

class JavaScriptStateStorage {
  const JavaScriptStateStorage(this.scope);

  final String scope;
  static final _pending = <String, Future<void>>{};

  Future<File> _file() async {
    final root = await ClientPreferences.instance.automationDirectory;
    final key = sha256.convert(utf8.encode(scope));
    return File('${root.path}${Platform.pathSeparator}javascript-$key.json');
  }

  Future<Map<String, Object?>> read(String id) async {
    if (scope == 'demo') return const {};
    final file = await _file();
    await _pending[file.path];
    if (!await file.exists()) return const {};
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map || decoded[id] is! Map) return const {};
    return _state(decoded[id]);
  }

  Future<void> write(String id, Map<String, Object?> state) async {
    if (scope == 'demo') return;
    final file = await _file();
    final previous = _pending[file.path] ?? Future<void>.value();
    final operation = previous.then((_) async {
      final root = await _readRoot(file);
      root[id] = state;
      final content = jsonEncode(root);
      if (utf8.encode(content).length > 1024 * 1024) {
        throw const FormatException('JavaScript状态库超过 1 MiB');
      }
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.${newAutomationId()}.tmp');
      try {
        await temporary.writeAsString(content, flush: true);
        await temporary.rename(file.path);
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    });
    final completion = operation.then<void>((_) {}, onError: (Object _) {});
    _pending[file.path] = completion;
    try {
      await operation;
    } finally {
      if (identical(_pending[file.path], completion))
        _pending.remove(file.path);
    }
  }

  static Future<Map<String, dynamic>> _readRoot(File file) async {
    if (!await file.exists()) return {};
    final decoded = jsonDecode(await file.readAsString());
    return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
  }

  static Map<String, Object?> _state(Object? raw) {
    if (raw is! Map) return const {};
    final value = <String, Object?>{};
    for (final entry in raw.entries) {
      if (entry.key is String) value[entry.key as String] = entry.value;
    }
    return Map.unmodifiable(value);
  }
}
