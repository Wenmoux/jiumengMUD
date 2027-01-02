// [INPUT]: Lua 模块、收发钩子、计时器、插件文件、会话快照和 GPS 图集。
// [OUTPUT]: Lua 宿主、插件状态快照与通知、独立收包、离线预检与 GPS 效果。
// [POS]: 会话保有插件实例与计时器，按地图版本共享只读快照。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
import 'dart:async';
import 'dart:convert';

import 'gps_atlas.dart';
import 'lua_gps_bridge.dart';
import 'lua_plugin_parameters.dart';
import 'lua_runtime.dart';

export 'lua_runtime.dart' show LuaHostEffect, LuaHostEffectKind;
export 'lua_plugin_parameters.dart';

class LuaPluginBundle {
  LuaPluginBundle({
    required this.id,
    required this.name,
    required this.entryModule,
    required this.sources,
    Map<String, String> files = const {},
  }) : files = Map.of(files);
  final String id, name, entryModule;
  final Map<String, String> sources;
  final Map<String, String> files;
}

/// 将一个 Lua 文件选择拆为独立入口插件。
///
/// GPS 是共享兼容模块；送花和打水仍是独立入口。未被其他 Lua 模块
/// 依赖的用户模块也会成为独立入口，依赖模块只保存在 bundle 内。
/// 模块名按 Lua 宿主规则统一为小写，并拒绝大小写重复，避免导入时
/// 静默覆盖源码。
class LuaPluginBundleFactory {
  const LuaPluginBundleFactory._();

  static final _moduleName = RegExp(r'^[\w\u3400-\u9fff]{1,40}$');
  static final _require = RegExp(
    r'''\brequire\s*\(?\s*["']([\w\u3400-\u9fff]+)["']\s*\)?''',
  );
  static final _packageLoaded = RegExp(
    r'''\bpackage\.loaded\s*\[\s*["']([\w\u3400-\u9fff]+)["']\s*\]''',
  );
  static const _supportModules = {'map_record'};

  static List<LuaPluginBundle> split({
    required Map<String, String> sources,
    Map<String, String> files = const {},
  }) {
    if (sources.isEmpty) throw const FormatException('Lua插件包没有源码');
    final normalized = <String, String>{};
    for (final entry in sources.entries) {
      final name = entry.key.trim().toLowerCase();
      if (!_moduleName.hasMatch(name) || entry.value.isEmpty) {
        throw FormatException('Lua模块名或源码无效：${entry.key}');
      }
      if (normalized.containsKey(name)) {
        throw FormatException('Lua模块名重复：$name');
      }
      normalized[name] = entry.value;
    }
    final preferred = [
      'gps',
      'dashui',
      'songhua',
    ].where(normalized.containsKey).toList();
    final referenced = <String>{};
    for (final source in normalized.values) {
      for (final match in _require.allMatches(source)) {
        referenced.add(match.group(1)!.toLowerCase());
      }
      for (final match in _packageLoaded.allMatches(source)) {
        referenced.add(match.group(1)!.toLowerCase());
      }
    }
    final userEntries = normalized.keys.where(
      (name) =>
          !_supportModules.contains(name) &&
          !referenced.contains(name) &&
          !preferred.contains(name),
    );
    final entries = <String>{...preferred, ...userEntries}.toList();
    if (entries.isEmpty) entries.add(normalized.keys.first);
    final ids = <String>{};
    final bundles = <LuaPluginBundle>[];
    for (final entry in entries) {
      final id = entry.replaceAll(RegExp(r'[\s/\\]+'), '_');
      if (!ids.add(id.toLowerCase())) {
        throw FormatException('Lua插件编号重复：$id');
      }
      var source = normalized[entry]!;
      if (entry != 'gps' &&
          normalized.containsKey('gps') &&
          !_requiresGps(source)) {
        source = 'require("gps")\n$source';
      }
      bundles.add(
        LuaPluginBundle(
          id: id,
          name: entry,
          entryModule: entry,
          sources: {...normalized, entry: source},
          files: files,
        ),
      );
    }
    return List.unmodifiable(bundles);
  }

  static bool _requiresGps(String source) =>
      source.contains('require("gps")') ||
      source.contains("require('gps')") ||
      source.contains('require "gps"');
}

class LuaPluginHost {
  static Future<LuaPluginPreview> preview(
    LuaPluginBundle bundle, {
    required String sampleCommand,
    List<LuaPluginBundle> companions = const [],
    GpsAtlas Function()? gpsAtlas,
    int Function()? gpsRevision,
    Map<String, Object?> Function()? sessionData,
    Map<String, String> Function()? roomData,
    void Function(String roomId, String key, String value)? writeRoomData,
  }) async {
    final notices = <String>[];
    final commands = <String>[];
    final host = LuaPluginHost(
      dispatch: (command) async {
        commands.add(command);
        return true;
      },
      notice: notices.add,
      gpsAtlas: gpsAtlas,
      gpsRevision: gpsRevision,
      sessionData: sessionData,
      roomData: roomData,
      writeRoomData: writeRoomData,
    );
    try {
      for (final item in [...companions, bundle]) {
        host.install(
          LuaPluginBundle(
            id: item.id,
            name: item.name,
            entryModule: item.entryModule,
            sources: item.sources,
            files: item.files,
          ),
        );
      }
      for (final item in [...companions, bundle]) {
        await host.setEnabled(item.id, true);
      }
      final intercepted = await host.onSend(sampleCommand);
      return LuaPluginPreview(
        intercepted: intercepted,
        notices: List.unmodifiable(notices),
        commands: List.unmodifiable(commands),
      );
    } finally {
      host.close();
    }
  }

  LuaPluginHost({
    required this.dispatch,
    required this.notice,
    this.onLog,
    this.navigateTo,
    this.stopNavigation,
    this.sessionData,
    this.filesChanged,
    this.variablesChanged,
    this.roomData,
    this.writeRoomData,
    this.gpsAtlas,
    this.gpsRevision,
  });
  final Future<bool> Function(String) dispatch;
  final void Function(String) notice;

  /// Lua 生命周期与发令结果的可见日志出口。
  ///
  /// 宿主不依赖 UI。会话层把它写入主日志，离线预演可以留空。
  final void Function(String plugin, String message)? onLog;
  final void Function(String id, Map<String, String> variables)?
  variablesChanged;
  final Future<bool> Function(String target)? navigateTo;
  final void Function()? stopNavigation;
  final Map<String, Object?> Function()? sessionData;
  final void Function(LuaPluginBundle bundle)? filesChanged;
  final Map<String, String> Function()? roomData;
  final void Function(String roomId, String key, String value)? writeRoomData;
  final GpsAtlas Function()? gpsAtlas;
  final int Function()? gpsRevision;
  final _plugins = <String, _Plugin>{};
  final _pluginChanges = StreamController<Object?>.broadcast();
  List<LuaPluginInfo> _infos = const [];
  List<(_Plugin, int)> _active = const [];
  Map<String, String>? _roomSnapshot;
  int? _roomRevision;
  Map<String, String>? _gpsBridgeFiles;
  int _gpsBridgeRevision = -1;
  String? _gpsBridgeReferenceKey;
  bool _closed = false;
  bool get hasEnabled => _active.isNotEmpty;

  bool isEnabled(String id) => _plugins[id]?.enabled == true;
  List<LuaPluginInfo> get plugins => _infos;
  Stream<Object?> get pluginChanges => _pluginChanges.stream;

  /// Returns the immutable UI snapshot without allocating on each server line.
  List<LuaPluginInfo> get pluginInfos => _infos;

  // 在生命周期变化时替换快照，正在等待前一个插件的回包仍按原代次派发。
  void _refreshPlugins() {
    if (_closed) return;
    _active = [
      for (final plugin in _plugins.values)
        if (plugin.enabled) (plugin, plugin.generation),
    ];
    _infos = List.unmodifiable([
      for (final p in _plugins.values)
        LuaPluginInfo(p.bundle.id, p.bundle.name, p.enabled),
    ]);
    if (!_pluginChanges.isClosed) _pluginChanges.add(null);
  }

  ({LuaPluginBundle bundle, bool enabled})? installed(String id) {
    final plugin = _plugins[id];
    if (plugin == null) return null;
    return (bundle: plugin.bundle, enabled: plugin.enabled);
  }

  List<LuaPluginParameter> parameters(String id) {
    final plugin = _get(id);
    return extractLuaPluginParameters(
      plugin.bundle.sources[plugin.bundle.entryModule] ?? '',
    );
  }

  LuaPluginBundle updateParameters(String id, Map<String, String> values) {
    final plugin = _get(id);
    final module = plugin.bundle.entryModule;
    final source = plugin.bundle.sources[module];
    if (source == null) throw const FormatException('Lua插件入口源码不存在');
    final updated = updateLuaPluginParameters(source, values);
    if (updated == source) return plugin.bundle;
    plugin.bundle.sources[module] = updated;
    plugin.closeRuntime();
    _refreshPlugins();
    _log(plugin, '参数已更新，下一次运行使用新配置');
    return plugin.bundle;
  }

  void install(
    LuaPluginBundle bundle, {
    Map<String, String> variables = const {},
  }) {
    _check();
    if (bundle.id.isEmpty ||
        bundle.name.isEmpty ||
        !bundle.sources.containsKey(bundle.entryModule)) {
      throw const FormatException('Lua插件包无效');
    }
    _plugins.remove(bundle.id)?.close();
    _plugins[bundle.id] = _Plugin(bundle, variables: variables);
    _refreshPlugins();
    _log(_plugins[bundle.id]!, '插件加载成功');
  }

  void setVariables(String id, Map<String, String> variables) {
    final plugin = _get(id);
    plugin.variables
      ..clear()
      ..addAll(variables);
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final p = _get(id);
    if (!enabled) {
      if (!p.enabled && p.runtime == null) return;
      p.close();
      _refreshPlugins();
      _log(p, '插件已停用');
      return;
    }
    if (p.starting case final pending?) {
      try {
        await pending;
      } catch (_) {
        // 启动失败已由启动流程隔离。调用方可立即重试。
      }
      if (p.enabled && p.runtime != null) return;
    }
    if (p.runtime?.isClosed == true) p.closeRuntime();
    if (p.enabled && p.runtime != null) return;
    p.enabled = true;
    _refreshPlugins();
    final starting = _startPlugin(p);
    p.starting = starting;
    await starting;
  }

  Future<void> _startPlugin(_Plugin p) async {
    final generation = p.generation;
    try {
      await _invoke(p, 'OnReceive', const ['', '']);
      if (p.generation != generation) return;
      _log(p, '插件已启用');
    } catch (_) {
      if (p.generation == generation) {
        p.close();
        _refreshPlugins();
      }
      rethrow;
    } finally {
      if (p.generation == generation) p.starting = null;
    }
  }

  void remove(String id) {
    _check();
    final p = _plugins.remove(id);
    if (p != null) {
      p.close();
      _refreshPlugins();
      _log(p, '插件已卸载');
    }
  }

  Future<bool> onSend(String command) async {
    for (final (p, generation) in _active) {
      if (p.generation != generation) continue;
      late final List<LuaHostEffect> effects;
      try {
        effects = await _invoke(p, 'OnSend', [command]);
      } catch (_) {
        continue;
      }
      if (effects.any(
        (e) => e.kind == LuaHostEffectKind.result && e.value == '0',
      )) {
        _log(p, '命令已拦截：$command');
        return true;
      }
    }
    return false;
  }

  Future<void> onReceive(String raw, {String? visible}) async {
    if (!hasEnabled) return;
    final arguments = [visible ?? raw, raw];
    for (final (p, generation) in _active) {
      if (p.generation != generation) continue;
      try {
        await _invoke(p, 'OnReceive', arguments);
      } catch (_) {
        // _invoke 已记录错误。单行参数或宿主回调失败时仍可继续使用健康 VM。
        continue;
      }
    }
  }

  Future<List<LuaHostEffect>> invoke(
    String id,
    String function, {
    List<String> arguments = const [],
  }) => _invoke(_get(id), function, arguments);

  Map<String, String>? _readRooms(int? revision) {
    final read = roomData;
    if (read == null) return null;
    if (revision == null ||
        _roomSnapshot == null ||
        _roomRevision != revision) {
      _roomSnapshot = Map.unmodifiable(read());
      _roomRevision = revision;
    }
    return _roomSnapshot;
  }

  Future<List<LuaHostEffect>> _invoke(
    _Plugin p,
    String function,
    List<String> arguments,
  ) async {
    final generation = p.generation;
    if (function != 'OnReceive' && function != '__jiumeng_tick') {
      _log(p, '运行：$function');
      if (generation != p.generation) return const [];
    }
    var dirtyFiles = false;
    var dirtyVariables = false;
    try {
      final bridge = gpsAtlas != null && p.bundle.sources.containsKey('gps');
      final readRooms = roomData != null && p.readsRooms;
      final revision = bridge || readRooms ? gpsRevision?.call() : null;
      final rooms = readRooms ? _readRooms(revision) : null;
      final mapRevision = revision ?? 0;
      final refreshMap = bridge && p.mapRevision != mapRevision;
      final map = refreshMap
          ? _bridgeFiles(p.bundle.files, mapRevision)['gps_map.tsv']
          : null;
      final starting = p.runtime == null;
      final runtime = p.runtime ??= ScriptLuaRuntime(
        sources: p.bundle.sources,
        files: map == null
            ? p.bundle.files
            : {...p.bundle.files, 'gps_map.tsv': map},
      );
      final effects = await runtime.execute(
        module: p.bundle.entryModule,
        function: function,
        arguments: arguments,
        variables: p.variables,
        roomData: rooms ?? const {},
        sessionData: p.readsSession ? sessionData?.call() : null,
        gpsMap: starting ? null : map,
        timeout: const Duration(seconds: 30),
      );
      if (generation != p.generation) return const [];
      p.mapRevision = mapRevision;
      for (final e in effects) {
        if (generation != p.generation) return const [];
        switch (e.kind) {
          case LuaHostEffectKind.order:
            if (!await _sendThroughHooks(p, e.value) &&
                generation == p.generation) {
              _log(p, '发送失败：${e.value}');
              notice('${p.bundle.name}: 指令未发送');
            }
          case LuaHostEffectKind.note:
            _log(p, e.value);
            notice('${p.bundle.name}: ${e.value}');
          case LuaHostEffectKind.timer:
            final v = jsonDecode(e.value) as Map<String, dynamic>;
            p.arm(
              e.name,
              v['delayMs'] as int,
              v['repetitions'] as int,
              () => _timer(p, e.name, v['command'] as String),
            );
          case LuaHostEffectKind.timerCancel:
            p.cancelTimer(e.name);
          case LuaHostEffectKind.timerCancelAll:
            p.cancelTimers();
          case LuaHostEffectKind.fileWrite:
            p.bundle.files[e.name] = e.value;
            dirtyFiles = true;
          case LuaHostEffectKind.roomDataWrite:
            final pair = jsonDecode(e.name) as List<dynamic>;
            writeRoomData?.call(pair[0] as String, pair[1] as String, e.value);
            _roomSnapshot = null;
          case LuaHostEffectKind.gpsNavigate:
            final navigate = navigateTo;
            if ((navigate == null || !await navigate(e.value)) &&
                generation == p.generation) {
              _log(p, 'GPS定位失败：${e.value}');
              notice('${p.bundle.name}: GPS无法定位目标地点“${e.value}”');
            }
          case LuaHostEffectKind.gpsStop:
            stopNavigation?.call();
          case LuaHostEffectKind.set:
            p.variables[e.name] = e.value;
            dirtyVariables = true;
          case LuaHostEffectKind.clear:
            p.variables.removeWhere(
              (key, _) => key == e.name || key.startsWith('${e.name}.'),
            );
            dirtyVariables = true;
          case LuaHostEffectKind.result:
            break;
        }
      }
      return effects;
    } catch (error) {
      if (generation != p.generation) return const [];
      final stopped = p.runtime?.isClosed == true;
      if (stopped) {
        p.close();
        _refreshPlugins();
      }
      _log(p, stopped ? '运行失败，插件已停用：$error' : '运行失败：$error');
      rethrow;
    } finally {
      if (dirtyFiles && generation == p.generation) {
        try {
          filesChanged?.call(p.bundle);
        } catch (error) {
          _log(p, '插件文件变更通知失败：$error');
        }
      }
      if (dirtyVariables && generation == p.generation) {
        try {
          variablesChanged?.call(p.bundle.id, Map.unmodifiable(p.variables));
        } catch (error) {
          _log(p, '插件变量保存通知失败：$error');
        }
      }
    }
  }

  static final _callbackTimer = RegExp(r'^__jiumeng_tick:(\d+)$');
  static final _timerCommand = RegExp(
    r'^\s*(?:(?:[gh]v=)?%%(?:[\w\u3400-\u9fff]+::)?)?([A-Za-z_][A-Za-z0-9_.]*)\(\)\s*$',
  );

  Future<void> _timer(_Plugin p, String name, String command) async {
    if (_closed || !p.enabled) return;
    final tick = _callbackTimer.firstMatch(command);
    if (tick != null) {
      await _invoke(p, '__jiumeng_tick', [name, tick.group(1)!]);
      return;
    }
    final m = _timerCommand.firstMatch(command);
    if (m == null) {
      p.cancelTimer(name);
      _log(p, '计时器命令不支持：$command');
      notice('${p.bundle.name}: 不支持的计时器');
      return;
    }
    await _invoke(p, m.group(1)!, const []);
  }

  Future<bool> _sendThroughHooks(_Plugin source, String command) async {
    if (command.isEmpty) return true;
    // LordStar 的 Run/Send 会重新进入 OnSend。这样 dashui 发出的 gt
    // 才能被同包 GPS 插件拦截，而普通指令仍会落到游戏会话。
    final generation = source.generation;
    if (await onSend(command)) return true;
    if (source.generation != generation) return false;
    final sent = await dispatch(command);
    _log(source, sent ? '已发送：$command' : '发送失败：$command');
    return sent;
  }

  void _log(_Plugin plugin, String message) {
    try {
      onLog?.call(_pluginLabel(plugin), message);
    } catch (_) {
      // 日志观察者不能影响 Lua 执行和发令队列。
    }
  }

  String _pluginLabel(_Plugin plugin) {
    final label = plugin.bundle.name.trim();
    return label.isEmpty ? plugin.bundle.id : label;
  }

  _Plugin _get(String id) {
    _check();
    final p = _plugins[id];
    if (p == null) throw FormatException('Lua插件不存在: $id');
    return p;
  }

  void _check() {
    if (_closed) throw const FormatException('Lua插件宿主已关闭');
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _roomSnapshot = null;
    _gpsBridgeFiles = null;
    _gpsBridgeReferenceKey = null;
    for (final p in _plugins.values) {
      p.close();
    }
    _plugins.clear();
    _refreshPlugins();
    unawaited(_pluginChanges.close());
  }

  Map<String, String> _bridgeFiles(
    Map<String, String> originalFiles,
    int revision,
  ) {
    final reference = originalFiles['gps_map.tsv'] ?? '';
    final referenceKey = '${reference.length}:${reference.hashCode}';
    if (_gpsBridgeFiles == null ||
        _gpsBridgeRevision != revision ||
        _gpsBridgeReferenceKey != referenceKey) {
      _gpsBridgeFiles = LuaGpsBridge.filesFor(
        gpsAtlas!(),
        originalFiles: originalFiles,
      );
      _gpsBridgeRevision = revision;
      _gpsBridgeReferenceKey = referenceKey;
    }
    return _gpsBridgeFiles!;
  }
}

class LuaPluginInfo {
  const LuaPluginInfo(this.id, this.name, this.enabled);
  final String id, name;
  final bool enabled;
}

class LuaPluginPreview {
  const LuaPluginPreview({
    required this.intercepted,
    required this.notices,
    required this.commands,
  });
  final bool intercepted;
  final List<String> notices;
  final List<String> commands;
}

class _Plugin {
  _Plugin(this.bundle, {Map<String, String> variables = const {}})
    : variables = Map.of(variables);
  final LuaPluginBundle bundle;
  final Map<String, String> variables;
  final _timers = <String, Timer>{};
  ScriptLuaRuntime? runtime;
  Future<void>? starting;
  int generation = 0;
  int? mapRevision;
  // 包内 require 的模块也能读取地点。动态索引全局函数时保留快照。
  static final _dynamicAccess = RegExp(
    r'\b(?:_G|_ENV)\b\s*\[|\b(?:loadstring|getfenv)\s*\(',
  );
  static final _roomAccess = RegExp(
    r'GpsGetRoomData|\bGPS\s*(?:\.\s*(?:GetRoomData|Get)\b|\[)|'
    r'=\s*GPS\b(?!\s*[.(])',
  );
  static final _sessionAccess = RegExp(
    r'\b(?:Room|Person|Attributes|Inventory|Session)\b|'
    r'\bGPS\s*(?:[.(\[]|$)|=\s*GPS\b',
  );
  late final bool dynamicAccess = bundle.sources.values.any(
    _dynamicAccess.hasMatch,
  );
  late final bool readsRooms =
      dynamicAccess || bundle.sources.values.any(_roomAccess.hasMatch);
  late final bool readsSession =
      dynamicAccess || bundle.sources.values.any(_sessionAccess.hasMatch);

  bool enabled = false;
  void arm(
    String name,
    int delay,
    int count,
    Future<void> Function() callback,
  ) {
    _timers.remove(name)?.cancel();
    var remaining = count;
    final interval = Duration(milliseconds: delay.clamp(1, 86400000));
    void schedule() {
      late final Timer timer;
      timer = Timer(interval, () async {
        if (!enabled || !identical(_timers[name], timer)) return;
        try {
          await callback();
        } catch (_) {
          // _invoke 已记录失败。只移除本次触发的计时器。
          if (identical(_timers[name], timer)) _timers.remove(name);
          return;
        }
        if (!identical(_timers[name], timer)) return;
        if (count > 0 && --remaining <= 0) {
          _timers.remove(name);
          return;
        }
        if (enabled) schedule();
      });
      _timers[name] = timer;
    }

    schedule();
  }

  void cancelTimer(String name) {
    _timers.remove(name)?.cancel();
  }

  void cancelTimers() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }

  void closeRuntime() {
    generation++;
    starting = null;
    mapRevision = null;
    cancelTimers();
    runtime?.close();
    runtime = null;
  }

  void close() {
    enabled = false;
    closeRuntime();
  }
}
