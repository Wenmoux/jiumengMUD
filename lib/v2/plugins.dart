/*
 * [INPUT]: Lua 插件源码、MudFrame、MudEvent 与会话宿主能力。
 * [OUTPUT]: 每个会话独立的 Lua 运行时、生命周期、事件、定时器和命令拦截。
 * [POS]: 自动化层和脚本层边界。插件错误只回传当前会话，不修改其他会话状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';
import 'dart:convert';

import 'package:lua_dardo_plus/lua.dart';

import 'events.dart';
import 'protocol.dart';

typedef MudPluginCommand = Future<void> Function(String command);

class MudPluginHost {
  const MudPluginHost({
    required this.sendCommand,
    required this.readValue,
    required this.notice,
  });

  final MudPluginCommand sendCommand;
  final String? Function(String key) readValue;
  final void Function(String message) notice;
}

class MudLuaPluginRuntime {
  MudLuaPluginRuntime({required this.definition, required this.host});

  static const _timerTable = '__mud_timers';

  final MudPluginDefinition definition;
  final MudPluginHost host;
  final _timers = <int, Timer>{};
  LuaState? _state;
  Future<void> _tail = Future.value();
  var _timerSequence = 0;
  bool _loaded = false;
  bool _disposed = false;

  bool get isLoaded => _loaded;

  Future<void> load(String source) async {
    if (_disposed) throw StateError('插件运行时已经释放');
    final state = LuaState.newState();
    state.openLibs();
    _registerHostFunctions(state);
    final loadStatus = state.loadString(source);
    _throwIfLuaFailed(state, loadStatus);
    final runStatus = await state.pCallAsync(0, 0, 0);
    _throwIfLuaFailed(state, runStatus);
    _state = state;
    _loaded = true;
    await _invokeNoResult('on_load', const []);
  }

  Future<void> onFrame(MudFrame frame) {
    return _enqueue(() async {
      if (!_loaded) return;
      await _invokeNoResult(definition.entry, [
        (state) => state.pushString(frame.cleanText),
      ]);
      for (final event in frame.events) {
        await _invokeEvent(event);
      }
    });
  }

  Future<bool> interceptCommand(String command) {
    return _enqueueResult(() async {
      if (!_loaded) return false;
      return _invokeBoolean('on_command', [
        (state) => state.pushString(command),
      ]);
    });
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    await _tail;
    if (_loaded) {
      try {
        await _invokeNoResult('on_unload', const []);
      } catch (error) {
        host.notice('插件 ${definition.name} 卸载失败：$error');
      }
    }
    _loaded = false;
    _state = null;
  }

  void _registerHostFunctions(LuaState state) {
    state.pushDartFunctionAsync((lua) async {
      final command = lua.checkString(1) ?? '';
      if (command.trim().isNotEmpty) {
        await host.sendCommand(command.trim());
      }
      return 0;
    });
    state.setGlobal('mud_send');

    state.pushDartFunction((lua) {
      final message = lua.checkString(1) ?? '';
      if (message.isNotEmpty) host.notice(message);
      return 0;
    });
    state.setGlobal('mud_log');

    state.pushDartFunction((lua) {
      final key = lua.checkString(1) ?? '';
      lua.pushString(host.readValue(key) ?? '');
      return 1;
    });
    state.setGlobal('mud_get');

    state.pushDartFunction((lua) {
      final milliseconds = lua.checkInteger(1) ?? 0;
      if (!lua.isFunction(2) || milliseconds <= 0) {
        lua.pushInteger(0);
        return 1;
      }
      final id = ++_timerSequence;
      lua.getGlobal(_timerTable);
      lua.pushValue(2);
      lua.setI(-2, id);
      lua.pop(1);
      _timers[id] = Timer(Duration(milliseconds: milliseconds), () {
        _timers.remove(id);
        unawaited(_enqueue(() => _invokeTimer(id)));
      });
      lua.pushInteger(id);
      return 1;
    });
    state.setGlobal('mud_timer');

    state.pushDartFunction((lua) {
      final id = lua.checkInteger(1) ?? 0;
      _timers.remove(id)?.cancel();
      lua.getGlobal(_timerTable);
      lua.pushNil();
      lua.setI(-2, id);
      lua.pop(1);
      lua.pushBoolean(true);
      return 1;
    });
    state.setGlobal('mud_timer_cancel');

    state.newTable();
    state.setGlobal(_timerTable);
  }

  Future<void> _invokeEvent(MudEvent event) async {
    await _invokeNoResult('on_event', [
      (state) => _pushEventTable(state, event),
    ]);
  }

  Future<void> _invokeTimer(int id) async {
    final state = _state;
    if (state == null || !_loaded) return;
    final base = state.getTop();
    state.getGlobal(_timerTable);
    if (state.getI(-1, id) != LuaType.luaFunction) {
      state.setTop(base);
      return;
    }
    final status = await state.pCallAsync(0, 0, 0);
    _throwIfLuaFailed(state, status);
    state.setTop(base);
  }

  Future<void> _invokeNoResult(
    String name,
    List<void Function(LuaState)> arguments,
  ) async {
    final state = _state;
    if (state == null || (!_loaded && name != 'on_load')) return;
    final base = state.getTop();
    state.getGlobal(name);
    if (!state.isFunction(-1)) {
      state.setTop(base);
      return;
    }
    for (final argument in arguments) {
      argument(state);
    }
    final status = await state.pCallAsync(arguments.length, 0, 0);
    _throwIfLuaFailed(state, status);
    state.setTop(base);
  }

  Future<bool> _invokeBoolean(
    String name,
    List<void Function(LuaState)> arguments,
  ) async {
    final state = _state;
    if (state == null || !_loaded) return false;
    final base = state.getTop();
    state.getGlobal(name);
    if (!state.isFunction(-1)) {
      state.setTop(base);
      return false;
    }
    for (final argument in arguments) {
      argument(state);
    }
    final status = await state.pCallAsync(arguments.length, 1, 0);
    _throwIfLuaFailed(state, status);
    final result = state.toBoolean(-1);
    state.setTop(base);
    return result;
  }

  Future<void> _enqueue(Future<void> Function() action) {
    return _enqueueResult<void>(action);
  }

  Future<T> _enqueueResult<T>(Future<T> Function() action) {
    final operation = _tail.then((_) => action());
    _tail = operation
        .then<void>((_) {})
        .catchError((Object error, StackTrace stack) {});
    return operation;
  }

  void _pushEventTable(LuaState state, MudEvent event) {
    state.newTable();
    state.pushString(event.kind.name);
    state.setField(-2, 'kind');
    state.pushString(event.source);
    state.setField(-2, 'source');
    state.pushString(event.text);
    state.setField(-2, 'text');
    _pushStringMap(state, event.fields);
    state.setField(-2, 'fields');
    state.pushString(jsonEncode(event.data));
    state.setField(-2, 'data_json');
  }

  void _pushStringMap(LuaState state, Map<String, String> values) {
    state.newTable();
    for (final entry in values.entries) {
      state.pushString(entry.value);
      state.setField(-2, entry.key);
    }
  }

  void _throwIfLuaFailed(LuaState state, ThreadStatus status) {
    if (status == ThreadStatus.luaOk) return;
    final message = state.toString2(-1) ?? 'Lua 调用失败';
    state.pop(1);
    throw StateError(message);
  }
}

class MudPluginManager {
  MudPluginManager({required this.host});

  final MudPluginHost host;
  final _lua = <String, MudLuaPluginRuntime>{};

  Iterable<String> get loadedIds => _lua.keys;

  Future<void> load(
    MudPluginDefinition definition, {
    required String source,
  }) async {
    if (!definition.enabled) return;
    if (definition.language != MudScriptLanguage.lua) {
      throw UnsupportedError(
        '${definition.name} 暂不支持 ${definition.language.name} 脚本',
      );
    }
    final previous = _lua.remove(definition.id);
    if (previous != null) await previous.dispose();
    final runtime = MudLuaPluginRuntime(definition: definition, host: host);
    await runtime.load(source);
    _lua[definition.id] = runtime;
  }

  Future<void> onFrame(MudFrame frame) async {
    await Future.wait([
      for (final runtime in _lua.values) _runFrame(runtime, frame),
    ]);
  }

  Future<bool> interceptCommand(String command) async {
    for (final runtime in _lua.values) {
      try {
        if (await runtime.interceptCommand(command)) return true;
      } catch (error) {
        host.notice('插件 ${runtime.definition.name} 执行命令钩子失败：$error');
      }
    }
    return false;
  }

  Future<void> unload(String id) async {
    final runtime = _lua.remove(id);
    if (runtime != null) await runtime.dispose();
  }

  Future<void> clear() async {
    final runtimes = _lua.values.toList(growable: false);
    _lua.clear();
    for (final runtime in runtimes) {
      await runtime.dispose();
    }
  }

  Future<void> _runFrame(MudLuaPluginRuntime runtime, MudFrame frame) async {
    try {
      await runtime.onFrame(frame);
    } catch (error) {
      host.notice('插件 ${runtime.definition.name} 执行失败：$error');
    }
  }
}
