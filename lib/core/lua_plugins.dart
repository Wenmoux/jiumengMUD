// [INPUT]: Lua模块、收发钩子、计时器、插件文件和当前 GPS 图集。
// [OUTPUT]: LordStar Lua 宿主、插件拆分、生命周期日志、离线预检与 GPS/地点扩展效果。
// [POS]: 会话自动化的 Lua 边界；插件状态与模块文件在宿主内隔离。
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
      roomData: roomData,
      writeRoomData: writeRoomData,
    );
    try {
      for (final item in [...companions, bundle]) {
        host.install(item);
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
    this.filesChanged,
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
  final Future<bool> Function(String target)? navigateTo;
  final void Function(LuaPluginBundle bundle)? filesChanged;
  final Map<String, String> Function()? roomData;
  final void Function(String roomId, String key, String value)? writeRoomData;
  final GpsAtlas Function()? gpsAtlas;
  final int Function()? gpsRevision;
  final _plugins = <String, _Plugin>{};
  Map<String, String>? _gpsBridgeFiles;
  int _gpsBridgeRevision = -1;
  String? _gpsBridgeReferenceKey;
  bool _closed = false;
  List<LuaPluginInfo> get plugins => List.unmodifiable([
    for (final p in _plugins.values)
      LuaPluginInfo(p.bundle.id, p.bundle.name, p.enabled),
  ]);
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
    _log(plugin, '参数已更新，下一次运行使用新配置');
    return plugin.bundle;
  }

  Iterable<_Plugin> get _active =>
      _plugins.values.where((p) => p.enabled).toList();
  void install(LuaPluginBundle bundle) {
    _check();
    if (bundle.id.isEmpty ||
        bundle.name.isEmpty ||
        !bundle.sources.containsKey(bundle.entryModule)) {
      throw const FormatException('Lua插件包无效');
    }
    _plugins.remove(bundle.id)?.close();
    _plugins[bundle.id] = _Plugin(bundle);
    _log(_plugins[bundle.id]!, '插件加载成功');
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final p = _get(id);
    if (!enabled) {
      p.enabled = false;
      p.closeRuntime();
      _log(p, '插件已停用');
      return;
    }
    p.enabled = true;
    try {
      await _invoke(p, 'OnReceive', const ['', '']);
      _log(p, '插件已启用');
    } catch (_) {
      p.enabled = false;
      p.closeRuntime();
      rethrow;
    }
  }

  void remove(String id) {
    _check();
    final p = _plugins.remove(id);
    if (p != null) {
      p.close();
      _log(p, '插件已卸载');
    }
  }

  Future<bool> onSend(String command) async {
    for (final p in _active) {
      final effects = await _invoke(p, 'OnSend', [command]);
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
    for (final p in _active) {
      await _invoke(p, 'OnReceive', [visible ?? raw, raw]);
    }
  }

  Future<List<LuaHostEffect>> invoke(
    String id,
    String function, {
    List<String> arguments = const [],
  }) => _invoke(_get(id), function, arguments);
  Future<List<LuaHostEffect>> _invoke(
    _Plugin p,
    String function,
    List<String> arguments,
  ) async {
    if (function != 'OnReceive') _log(p, '运行：$function');
    final revision = gpsRevision?.call() ?? 0;
    try {
      if (p.runtime != null && p.runtimeRevision != revision) {
        p.closeRuntime();
      }
      if (p.runtime == null) {
        final files = <String, String>{...p.bundle.files};
        if (p.bundle.sources.containsKey('gps') && gpsAtlas != null) {
          files.addAll(_bridgeFiles(p.bundle.files, revision));
        }
        p.runtime = ScriptLuaRuntime(sources: p.bundle.sources, files: files);
        p.runtimeRevision = revision;
      }
      final effects = await p.runtime!.execute(
        module: p.bundle.entryModule,
        function: function,
        arguments: arguments,
        variables: const {},
        roomData: roomData?.call() ?? const {},
        timeout: const Duration(seconds: 30),
      );
      for (final e in effects) {
        switch (e.kind) {
          case LuaHostEffectKind.order:
            if (!await _sendThroughHooks(p, e.value)) {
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
              () => _timer(p, v['command'] as String),
            );
          case LuaHostEffectKind.timerCancel:
            p.cancelTimer(e.name);
          case LuaHostEffectKind.fileWrite:
            p.bundle.files[e.name] = e.value;
            filesChanged?.call(p.bundle);
          case LuaHostEffectKind.roomDataWrite:
            final pair = jsonDecode(e.name) as List<dynamic>;
            writeRoomData?.call(pair[0] as String, pair[1] as String, e.value);
          case LuaHostEffectKind.gpsNavigate:
            final navigate = navigateTo;
            if (navigate == null || !await navigate(e.value)) {
              _log(p, 'GPS定位失败：${e.value}');
              notice('${p.bundle.name}: GPS无法定位目标地点“${e.value}”');
            }
          case LuaHostEffectKind.set ||
              LuaHostEffectKind.clear ||
              LuaHostEffectKind.result:
            break;
        }
      }
      return effects;
    } catch (error) {
      _log(p, '运行失败：$error');
      rethrow;
    }
  }

  Future<void> _timer(_Plugin p, String command) async {
    if (_closed || !p.enabled) return;
    final m = RegExp(
      r'^\s*gv=%%(?:[\w\u3400-\u9fff]+::)?([A-Za-z_][A-Za-z0-9_.]*)\(\)\s*$|^\s*%%(?:[\w\u3400-\u9fff]+::)?([A-Za-z_][A-Za-z0-9_.]*)\(\)\s*$|^\s*([A-Za-z_][A-Za-z0-9_.]*)\(\)\s*$',
    ).firstMatch(command);
    if (m == null) {
      _log(p, '计时器命令不支持：$command');
      notice('${p.bundle.name}: 不支持的计时器');
      return;
    }
    await _invoke(p, m.group(1) ?? m.group(2) ?? m.group(3)!, const []);
  }

  Future<bool> _sendThroughHooks(_Plugin source, String command) async {
    if (command.isEmpty) return true;
    // LordStar 的 Run/Send 会重新进入 OnSend。这样 dashui 发出的 gt
    // 才能被同包 GPS 插件拦截，而普通指令仍会落到游戏会话。
    for (final p in _active) {
      final effects = await _invoke(p, 'OnSend', [command]);
      if (effects.any(
        (e) => e.kind == LuaHostEffectKind.result && e.value == '0',
      )) {
        _log(p, '命令已拦截：$command');
        return true;
      }
    }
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
    _gpsBridgeFiles = null;
    _gpsBridgeReferenceKey = null;
    for (final p in _plugins.values) {
      p.close();
    }
    _plugins.clear();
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
  _Plugin(this.bundle);
  final LuaPluginBundle bundle;
  final _timers = <String, Timer>{};
  ScriptLuaRuntime? runtime;
  int runtimeRevision = 0;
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
      _timers[name] = Timer(interval, () async {
        if (!enabled) {
          _timers.remove(name);
          return;
        }
        await callback();
        if (count > 0 && --remaining <= 0) {
          _timers.remove(name);
          return;
        }
        if (enabled) schedule();
      });
    }

    schedule();
  }

  void cancelTimer(String name) {
    _timers.remove(name)?.cancel();
  }

  void closeRuntime() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    runtime?.close();
    runtime = null;
  }

  void close() {
    enabled = false;
    closeRuntime();
  }
}
