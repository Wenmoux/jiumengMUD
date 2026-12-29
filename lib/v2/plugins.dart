import 'events.dart';
import 'protocol.dart';

import 'package:lua_dardo_plus/lua.dart';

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
  MudLuaPluginRuntime({
    required this.definition,
    required this.host,
  });

  final MudPluginDefinition definition;
  final MudPluginHost host;
  LuaState? _state;
  bool _loaded = false;

  bool get isLoaded => _loaded;

  Future<void> load(String source) async {
    final state = LuaState.newState();
    state.openLibs();
    _registerHostFunctions(state);
    state.loadString(source);
    state.call(0, 0);
    _state = state;
    _loaded = true;
  }

  Future<void> onFrame(MudFrame frame) async {
    final state = _state;
    if (state == null || !_loaded) return;
    state.getGlobal(definition.entry);
    if (!state.isFunction(-1)) {
      state.pop(1);
      return;
    }
    state.pushString(frame.cleanText);
    state.pCall(1, 0, 0);
  }

  void _registerHostFunctions(LuaState state) {
    state.pushDartFunction((lua) {
      final command = lua.checkString(1) ?? '';
      lua.pop(1);
      if (command.trim().isNotEmpty) {
        host.sendCommand(command.trim());
      }
      return 0;
    });
    state.setGlobal('mud_send');

    state.pushDartFunction((lua) {
      final message = lua.checkString(1) ?? '';
      lua.pop(1);
      if (message.isNotEmpty) host.notice(message);
      return 0;
    });
    state.setGlobal('mud_log');

    state.pushDartFunction((lua) {
      final key = lua.checkString(1) ?? '';
      lua.pop(1);
      lua.pushString(host.readValue(key) ?? '');
      return 1;
    });
    state.setGlobal('mud_get');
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
      host.notice('${definition.name} 暂不支持 ${definition.language.name} 脚本');
      return;
    }
    final runtime = MudLuaPluginRuntime(definition: definition, host: host);
    await runtime.load(source);
    _lua[definition.id] = runtime;
  }

  Future<void> onFrame(MudFrame frame) async {
    for (final runtime in _lua.values) {
      try {
        await runtime.onFrame(frame);
      } catch (error) {
        host.notice('插件 ${runtime.definition.name} 执行失败：$error');
      }
    }
  }

  void unload(String id) => _lua.remove(id);

  void clear() => _lua.clear();
}
