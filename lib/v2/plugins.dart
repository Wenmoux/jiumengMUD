/*
 * [INPUT]: Lua 或 JavaScript 插件源码、MudFrame、MudEvent 与会话宿主能力。
 * [OUTPUT]: 每个会话独立的脚本运行时、生命周期、事件、定时器和命令拦截。
 * [POS]: 自动化层和脚本层边界。插件错误只回传当前会话，不修改其他会话状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';
import 'dart:convert';

import 'package:jsf/jsf.dart';
import 'package:lua_dardo_plus/lua.dart';

import 'events.dart';
import 'protocol.dart';
import 'regex.dart';

typedef MudPluginCommand = Future<void> Function(String command);
typedef MudPluginBroadcast = void Function(String channel, Object? payload);
typedef MudPluginEventEmitter = void Function(MudEvent event);
typedef MudPluginValueWriter = void Function(
  String key,
  String value, {
  String type,
  String scope,
});
typedef MudPluginValueDeleter = void Function(String key);

void _ignorePluginBroadcast(String channel, Object? payload) {}
void _ignorePluginEvent(MudEvent event) {}

Map<String, Object?> _emptyPluginWorldInfo() => const {};

class MudPluginHost {
  const MudPluginHost({
    required this.sendCommand,
    required this.readValue,
    required this.readSnapshot,
    required this.notice,
    this.writeValue,
    this.deleteValue,
    this.broadcast = _ignorePluginBroadcast,
    this.emitEvent = _ignorePluginEvent,
    this.worldInfo = _emptyPluginWorldInfo,
  });

  final MudPluginCommand sendCommand;
  final String? Function(String key) readValue;
  final Map<String, Object?> Function() readSnapshot;
  final void Function(String message) notice;
  final MudPluginValueWriter? writeValue;
  final MudPluginValueDeleter? deleteValue;
  final MudPluginBroadcast broadcast;
  final MudPluginEventEmitter emitEvent;
  final Map<String, Object?> Function() worldInfo;
}

abstract interface class MudPluginRuntime {
  MudPluginDefinition get definition;

  bool get isLoaded;

  Future<void> load(String source);

  Future<void> onFrame(MudFrame frame);

  Future<bool> interceptCommand(String command);

  Future<void> dispose();
}

class MudLuaPluginRuntime implements MudPluginRuntime {
  MudLuaPluginRuntime({required this.definition, required this.host});

  static const _timerTable = '__mud_timers';

  @override
  final MudPluginDefinition definition;
  final MudPluginHost host;
  final _timers = <int, Timer>{};
  final _legacyTimers = <String, Timer>{};
  final _triggers = <String, _MudPluginRule>{};
  final _aliases = <String, _MudPluginRule>{};
  LuaState? _state;
  Future<void> _tail = Future.value();
  var _timerSequence = 0;
  var _legacyCommandIssued = false;
  bool _loaded = false;
  bool _disposed = false;

  @override
  bool get isLoaded => _loaded;

  @override
  Future<void> load(String source) async {
    if (_disposed) throw StateError('插件运行时已经释放');
    final state = LuaState.newState();
    _state = state;
    try {
      state.openLibs();
      _registerHostFunctions(state);
      final loadStatus = state.loadString(_normalizeLuaSource(source));
      _throwIfLuaFailed(state, loadStatus);
      final runStatus = await state.pCallAsync(0, 0, 0);
      _throwIfLuaFailed(state, runStatus);
      _loaded = true;
      await _invokeNoResult('on_load', const []);
    } catch (_) {
      for (final timer in _timers.values) {
        timer.cancel();
      }
      for (final timer in _legacyTimers.values) {
        timer.cancel();
      }
      _timers.clear();
      _legacyTimers.clear();
      _triggers.clear();
      _aliases.clear();
      _loaded = false;
      _state = null;
      rethrow;
    }
  }

  @override
  Future<void> onFrame(MudFrame frame) {
    return _enqueue(() async {
      if (!_loaded) return;
      await _invokeLegacyReceive(frame.cleanText, frame.text);
      await _runRules(_triggers, frame.cleanText);
      await _invokeNoResult(definition.entry, [
        (state) => state.pushString(frame.cleanText),
      ]);
      for (final event in frame.events) {
        await _invokeEvent(event);
      }
    });
  }

  @override
  Future<bool> interceptCommand(String command) {
    return _enqueueResult(() async {
      if (!_loaded) return false;
      if (await _invokeLegacySend(command)) return true;
      if (await _runRules(_aliases, command)) return true;
      return _invokeBoolean('on_command', [
        (state) => state.pushString(command),
      ]);
    });
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    for (final timer in _legacyTimers.values) {
      timer.cancel();
    }
    _timers.clear();
    _legacyTimers.clear();
    _triggers.clear();
    _aliases.clear();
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
      lua.pushString(_readPluginValue(key));
      return 1;
    });
    state.setGlobal('mud_get');

    state.pushDartFunction((lua) {
      host.writeValue?.call(
        lua.checkString(1) ?? '',
        lua.checkString(2) ?? '',
        type: lua.checkString(3) ?? 'text',
        scope: lua.checkString(4) ?? 'session',
      );
      return 0;
    });
    state.setGlobal('mud_set');

    state.pushDartFunction((lua) {
      host.deleteValue?.call(lua.checkString(1) ?? '');
      return 0;
    });
    state.setGlobal('mud_delete');

    state.pushDartFunction((lua) {
      _pushLuaValue(lua, host.readSnapshot());
      return 1;
    });
    state.setGlobal('mud_snapshot');

    state.pushDartFunction((lua) {
      final channel = lua.checkString(1) ?? '';
      final payload = lua.isNoneOrNil(2) ? null : lua.toString2(2);
      host.broadcast(channel, payload);
      lua.pushBoolean(true);
      return 1;
    });
    state.setGlobal('mud_broadcast');

    state.pushDartFunction((lua) {
      final message = lua.checkString(1) ?? '';
      if (message.isNotEmpty) host.notice(message);
      return 0;
    });
    state.setGlobal('mud_notify');

    state.pushDartFunction((lua) {
      _pushLuaValue(lua, host.worldInfo());
      return 1;
    });
    state.setGlobal('mud_world_info');

    state.pushDartFunction((lua) {
      _pushLuaValue(lua, definition.cfg);
      return 1;
    });
    state.setGlobal('mud_config');

    state.pushDartFunction((lua) {
      final title = lua.checkString(1) ?? '';
      final text = lua.checkString(2) ?? '';
      final actionsJson = lua.isNoneOrNil(3) ? null : lua.toString2(3);
      Object? actions;
      if (actionsJson != null && actionsJson.trim().isNotEmpty) {
        try {
          actions = jsonDecode(actionsJson);
        } on FormatException {
          actions = null;
        }
      }
      _emitPopup(title, text, actions);
      return 0;
    });
    state.setGlobal('mud_popup');

    state.pushDartFunction((lua) {
      return _addLuaRule(lua, _triggers, 'trigger');
    });
    state.setGlobal('mud_add_trigger');

    state.pushDartFunction((lua) {
      lua.pushBoolean(_triggers.remove(lua.checkString(1) ?? '') != null);
      return 1;
    });
    state.setGlobal('mud_remove_trigger');

    state.pushDartFunction((lua) {
      return _addLuaRule(lua, _aliases, 'alias');
    });
    state.setGlobal('mud_add_alias');

    state.pushDartFunction((lua) {
      lua.pushBoolean(_aliases.remove(lua.checkString(1) ?? '') != null);
      return 1;
    });
    state.setGlobal('mud_remove_alias');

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

    // Legacy LordStar/Jiumeng Lua globals. They share the current session
    // host with the v2 API and remain isolated per plugin runtime.
    state.pushDartFunction((lua) {
      final command = _legacyCommand(lua.checkString(1));
      _scheduleLegacyCommand(command);
      return 0;
    });
    state.setGlobal('Run');
    state.pushDartFunction((lua) {
      final command = _legacyCommand(lua.checkString(1));
      _scheduleLegacyCommand(command);
      return 0;
    });
    state.setGlobal('Send');
    state.pushDartFunction((lua) {
      final message = lua.checkString(1) ?? '';
      if (message.isNotEmpty) host.notice(message);
      return 0;
    });
    state.setGlobal('Note');
    state.pushDartFunction((lua) {
      final message = lua.checkString(1) ?? '';
      if (message.isNotEmpty) host.notice(message);
      return 0;
    });
    state.setGlobal('Print');
    state.pushDartFunction((lua) {
      final key = lua.checkString(1) ?? '';
      final configured = definition.cfg[key];
      final value = configured ?? host.readValue(key);
      if (value == null) {
        lua.pushNil();
      } else {
        lua.pushString('$value');
      }
      return 1;
    });
    state.setGlobal('__mud_legacy_get_var');
    state.pushDartFunction((lua) {
      final key = lua.checkString(1) ?? '';
      final value = lua.checkString(2) ?? '';
      if (key.trim().isNotEmpty) {
        host.writeValue?.call(key, value, type: 'text', scope: 'session');
      }
      return 0;
    });
    state.setGlobal('SetVar');
    state.pushDartFunction((lua) {
      final name = lua.checkString(1)?.trim() ?? '';
      final timer = name.isEmpty ? null : _legacyTimers.remove(name);
      timer?.cancel();
      lua.pushBoolean(timer != null);
      return 1;
    });
    state.setGlobal('DelTimer');
    state.pushDartFunction((lua) {
      final name = lua.checkString(1)?.trim() ?? '';
      final command = lua.checkString(2)?.trim() ?? '';
      final delay = lua.checkInteger(3) ?? 0;
      final repetitions = lua.checkInteger(4) ?? 1;
      if (name.isEmpty || command.isEmpty || delay <= 0) {
        lua.pushBoolean(false);
        return 1;
      }
      _armLegacyTimer(name, command, delay, repetitions);
      lua.pushBoolean(true);
      return 1;
    });
    state.setGlobal('AddTimer');

    state.newTable();
    state.setGlobal(_timerTable);
  }

  String _legacyCommand(String? value) {
    var command = value?.trim() ?? '';
    while (command.endsWith('\n') || command.endsWith('\r')) {
      command = command.substring(0, command.length - 1).trimRight();
    }
    return command;
  }

  void _scheduleLegacyCommand(String command) {
    if (command.isEmpty) return;
    _legacyCommandIssued = true;
    unawaited(
      host.sendCommand(command).catchError((error) {
        host.notice('插件 ${definition.name} 发送失败：$error');
      }),
    );
  }

  String _normalizeLuaSource(String source) {
    // lua_dardo_plus accepts the Lua numeric escape semantically, but its
    // lexer performs arithmetic on a Dart String for escapes such as \\27.
    // Materializing the byte keeps old ANSI-cleaning scripts loadable without
    // changing their resulting Lua string values.
    var normalized = source.replaceAllMapped(RegExp(r'\\([0-9]{1,3})'), (
      match,
    ) {
      final value = int.tryParse(match.group(1)!) ?? 0;
      return value <= 255 ? String.fromCharCode(value) : match.group(0)!;
    });
    normalized = normalized
        .replaceAll(
          'return v:gsub("^%s+", ""):gsub("%s+\$", "")',
          'if v == "" then return "" end\n  return string.match(v, "^%s*(.-)%s*\$") or v',
        )
        .replaceAll(
          'return value:gsub("^%s+", ""):gsub("%s+\$", "")',
          'if value == "" then return "" end\n  return string.match(value, "^%s*(.-)%s*\$") or value',
        );
    // lua_dardo_plus 的模式引擎在非贪婪空前缀上会把下一次匹配位置
    // 计算到字符串末尾之外。等价的否定字符类保留 Lua 语义并避开该边界。
    normalized = normalized
        .replaceAll('gmatch("(.-)|")', 'gmatch("([^|]*)|")')
        .replaceAll('gmatch("(.-)\\n")', 'gmatch("([^\\n]*)\\n")');
    normalized = normalized
        .replaceAll('string.gmatch(', '__mud_gmatch(')
        .replaceAllMapped(
          RegExp(r'((?:\([^()\r\n]*\))|(?:[A-Za-z_][A-Za-z0-9_]*))[:.]gmatch\('),
          (match) => '__mud_gmatch(${match.group(1)}, ',
        );
    // lua_dardo_plus 对 pcall(DartFunction, nonEmptyValue) 的返回栈处理
    // 不稳定。旧梦脚本的 GetVar 桥接没有可恢复异常，直接保留双返回值语义。
    normalized = normalized.replaceAll(
      'pcall(GetVar, name)',
      'true, GetVar(name)',
    );
    return '''
do
  local __mud_gsub = string.gsub
  string.gsub = function(value, pattern, replacement, count)
    if value == "" then return "", 0 end
    if count == nil then return __mud_gsub(value, pattern, replacement) end
    return __mud_gsub(value, pattern, replacement, count)
  end
end
function GetVar(key)
  return __mud_legacy_get_var(key)
end
local function __mud_gmatch(value, pattern)
  local index = 1
  return function()
    local length = string.len(value)
    if index > length then return nil end
    if pattern == "([^|]*)|" then
      local start_pos, end_pos = string.find(value, "|", index, true)
      if not start_pos then return nil end
      local item = string.sub(value, index, start_pos - 1)
      index = end_pos + 1
      return item
    end
    if pattern == "([^\\n]*)\\n" then
      local start_pos, end_pos = string.find(value, "\\n", index, true)
      if not start_pos then return nil end
      local item = string.sub(value, index, start_pos - 1)
      index = end_pos + 1
      return item
    end
    local tail = string.sub(value, index)
    local item = string.match(tail, pattern)
    if not item then return nil end
    local start_pos, end_pos = string.find(tail, item, 1, true)
    if not start_pos then return nil end
    index = index + end_pos
    local open = string.find(item, "(", 1, true)
    local close = open and string.find(item, ")", open + 1, true)
    local slash = close and string.find(item, "/", close + 1, true)
    if open == 1 and close and slash then
      local skill = string.sub(item, open + 1, close - 1)
      local level = string.match(item, "%d+")
      return skill, level
    end
    return item
  end
end
$normalized''';
  }

  void _armLegacyTimer(
    String name,
    String command,
    int delayMilliseconds,
    int repetitions,
  ) {
    _legacyTimers.remove(name)?.cancel();
    var remaining = repetitions;
    final delay = Duration(milliseconds: delayMilliseconds.clamp(1, 86400000));

    void schedule() {
      _legacyTimers[name] = Timer(delay, () async {
        if (_disposed || !_loaded) {
          _legacyTimers.remove(name);
          return;
        }
        await _enqueue(() => _invokeLegacyTimer(command));
        if (repetitions > 0 && --remaining <= 0) {
          _legacyTimers.remove(name);
          return;
        }
        if (!_disposed && _loaded && _legacyTimers.containsKey(name)) {
          schedule();
        }
      });
    }

    schedule();
  }

  Future<void> _invokeLegacyTimer(String command) async {
    final match = RegExp(
      r'^\s*gv=%%(?:[\w\u3400-\u9fff]+::)?([A-Za-z_][A-Za-z0-9_.]*)\(\)\s*$|^\s*%%(?:[\w\u3400-\u9fff]+::)?([A-Za-z_][A-Za-z0-9_.]*)\(\)\s*$|^\s*([A-Za-z_][A-Za-z0-9_.]*)\(\)\s*$',
    ).firstMatch(command);
    if (match == null) {
      host.notice('插件 ${definition.name} 的旧式计时器命令不支持：$command');
      return;
    }
    await _invokeNoResult(
      match.group(1) ?? match.group(2) ?? match.group(3)!,
      const [],
    );
  }

  Future<void> _invokeLegacyReceive(String visible, String raw) async {
    await _invokeNoResult('OnReceive', [
      (state) => state.pushString(visible),
      (state) => state.pushString(raw),
    ]);
  }

  Future<bool> _invokeLegacySend(String command) async {
    final state = _state;
    if (state == null || !_loaded) return false;
    final base = state.getTop();
    _legacyCommandIssued = false;
    try {
      state.getGlobal('OnSend');
      if (!state.isFunction(-1)) return false;
      state.pushString(command);
      final status = await state.pCallAsync(1, 1, 0);
      _throwIfLuaFailed(state, status);
      // lua_dardo_plus 0.3.x can collapse numeric return values from a Lua
      // protected call into a boolean. Run/Send remains an observable legacy
      // interception signal because it reaches this bridge directly.
      if (_legacyCommandIssued) return true;
      if (state.type(-1) == LuaType.luaNumber) {
        return state.toInteger(-1) == 0;
      }
      if (state.type(-1) == LuaType.luaBoolean) {
        return !state.toBoolean(-1);
      }
      return false;
    } finally {
      state.setTop(base);
    }
  }

  String _readPluginValue(String key) {
    final normalized = key.trim();
    if (normalized.isEmpty) return '';
    final configured = definition.cfg[normalized];
    if (configured != null) return '$configured';
    return host.readValue(normalized) ?? '';
  }

  void _emitPopup(String title, String text, Object? rawActions) {
    final actions = rawActions is List
        ? [
            for (final item in rawActions)
              if (item is Map) Map<String, Object?>.from(item),
          ]
        : const <Map<String, Object?>>[];
    host.emitEvent(
      MudEvent(
        kind: MudEventKind.popup,
        source: '插件:${definition.name}',
        text: text,
        fields: {
          'id':
              'plugin:${definition.id}:${DateTime.now().microsecondsSinceEpoch}',
          'title': title,
          'text': text,
        },
        data: {'actions': actions},
      ),
    );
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
    try {
      state.getGlobal(_timerTable);
      if (state.getI(-1, id) != LuaType.luaFunction) return;
      final status = await state.pCallAsync(0, 0, 0);
      _throwIfLuaFailed(state, status);
    } finally {
      state.setTop(base);
    }
  }

  Future<void> _invokeNoResult(
    String name,
    List<void Function(LuaState)> arguments,
  ) async {
    final state = _state;
    if (state == null || (!_loaded && name != 'on_load')) return;
    final base = state.getTop();
    try {
      state.getGlobal(name);
      if (!state.isFunction(-1)) return;
      for (final argument in arguments) {
        argument(state);
      }
      final status = await state.pCallAsync(arguments.length, 0, 0);
      _throwIfLuaFailed(state, status);
    } finally {
      state.setTop(base);
    }
  }

  Future<bool> _invokeBoolean(
    String name,
    List<void Function(LuaState)> arguments,
  ) async {
    final state = _state;
    if (state == null || !_loaded) return false;
    final base = state.getTop();
    try {
      state.getGlobal(name);
      if (!state.isFunction(-1)) return false;
      for (final argument in arguments) {
        argument(state);
      }
      final status = await state.pCallAsync(arguments.length, 1, 0);
      _throwIfLuaFailed(state, status);
      return state.toBoolean(-1);
    } finally {
      state.setTop(base);
    }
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

  void _pushLuaValue(LuaState state, Object? value, {int depth = 0}) {
    if (value == null) {
      state.pushNil();
      return;
    }
    if (depth >= 8) {
      state.pushString('$value');
      return;
    }
    if (value is bool) {
      state.pushBoolean(value);
      return;
    }
    if (value is int) {
      state.pushInteger(value);
      return;
    }
    if (value is num) {
      state.pushNumber(value.toDouble());
      return;
    }
    if (value is String) {
      state.pushString(value);
      return;
    }
    if (value is Map) {
      state.newTable();
      for (final entry in value.entries) {
        _pushLuaValue(state, entry.value, depth: depth + 1);
        state.setField(-2, '${entry.key}');
      }
      return;
    }
    if (value is Iterable) {
      state.newTable();
      var index = 1;
      for (final item in value) {
        _pushLuaValue(state, item, depth: depth + 1);
        state.setI(-2, index++);
      }
      return;
    }
    state.pushString('$value');
  }

  int _addLuaRule(
    LuaState state,
    Map<String, _MudPluginRule> target,
    String kind,
  ) {
    final requestedId = state.checkString(1)?.trim() ?? '';
    final pattern = state.checkString(2)?.trim() ?? '';
    final command = state.checkString(3)?.trim() ?? '';
    if (pattern.isEmpty || command.isEmpty) {
      host.notice('插件 ${definition.name} 的 $kind 参数错误：pattern 和 command 不能为空');
      state.pushNil();
      return 1;
    }
    final id = requestedId.isEmpty
        ? '${kind}_${DateTime.now().microsecondsSinceEpoch}'
        : requestedId;
    final rawCooldown = state.checkInteger(4) ?? 0;
    try {
      target[id] = _MudPluginRule(
        id: id,
        pattern: pattern,
        commands: [command],
        cooldownMs: rawCooldown < 0 ? 0 : rawCooldown,
        stopPropagation: state.toBoolean(5),
      );
      state.pushString(id);
    } on FormatException catch (error) {
      host.notice('插件 ${definition.name} 的 $kind 正则无效：$error');
      state.pushNil();
    }
    return 1;
  }

  Future<bool> _runRules(
    Map<String, _MudPluginRule> rules,
    String source,
  ) async {
    for (final rule in rules.values) {
      if (!rule.ready) continue;
      final match = rule.expression.firstMatch(source);
      if (match == null) continue;
      rule.lastRun = DateTime.now();
      for (final template in rule.commands) {
        final command = _expandRule(template, match, source).trim();
        if (command.isNotEmpty) await host.sendCommand(command);
      }
      if (rule.stopPropagation) return true;
    }
    return false;
  }

  String _expandRule(String template, RegExpMatch match, String source) {
    var value = template.replaceAll(r'${text}', source);
    value = value.replaceAllMapped(RegExp(r'\$(\d+)'), (replacement) {
      final index = int.parse(replacement.group(1)!);
      return match.group(index) ?? '';
    });
    return value.replaceAllMapped(RegExp(r'\$\{([A-Za-z_][A-Za-z0-9_]*)\}'), (
      replacement,
    ) {
      return match.namedGroup(replacement.group(1)!) ?? replacement.group(0)!;
    });
  }

  void _throwIfLuaFailed(LuaState state, ThreadStatus status) {
    if (status == ThreadStatus.luaOk) return;
    String message = 'Lua 调用失败';
    try {
      message = state.toString2(-1) ?? message;
    } on Object {
      // Some lua_dardo_plus error paths leave no value on the stack.
    }
    throw StateError(message);
  }
}

class _MudJavaScriptTimer {
  _MudJavaScriptTimer(this.timer, this.callback);

  final Timer timer;
  final JsValue callback;

  void dispose() {
    timer.cancel();
    callback.dispose();
  }
}

class _MudPluginRule {
  _MudPluginRule({
    required this.id,
    required this.pattern,
    required this.commands,
    required this.cooldownMs,
    required this.stopPropagation,
  }) : expression = compileMudRegExp(pattern, multiLine: true);

  final String id;
  final String pattern;
  final List<String> commands;
  final int cooldownMs;
  final bool stopPropagation;
  final RegExp expression;
  DateTime? lastRun;

  bool get ready {
    if (lastRun == null || cooldownMs <= 0) return true;
    return DateTime.now().difference(lastRun!).inMilliseconds >= cooldownMs;
  }
}

class MudJavaScriptPluginRuntime implements MudPluginRuntime {
  MudJavaScriptPluginRuntime({required this.definition, required this.host})
    : _runtime = JsRuntime();

  @override
  final MudPluginDefinition definition;
  final MudPluginHost host;
  final JsRuntime _runtime;
  final _timers = <int, _MudJavaScriptTimer>{};
  final _triggers = <String, _MudPluginRule>{};
  final _aliases = <String, _MudPluginRule>{};
  final _registrations = <JsCallbackRegistration>[];
  Future<void> _tail = Future.value();
  var _timerSequence = 0;
  bool _loaded = false;
  bool _disposed = false;

  @override
  bool get isLoaded => _loaded;

  @override
  Future<void> load(String source) async {
    if (_disposed) throw StateError('插件运行时已经释放');
    try {
      if (_runtime.capabilities.executionTimeout) {
        _runtime.setTimeout(const Duration(seconds: 2));
      }
      _registerHostFunctions();
      _runtime.execInitScript(_javascriptFacade);
      await _runtime.evalAsync(source, filename: definition.name);
      _loaded = true;
      await _invoke('on_load');
    } catch (_) {
      await dispose();
      rethrow;
    }
  }

  @override
  Future<void> onFrame(MudFrame frame) {
    return _enqueue(() async {
      if (!_loaded) return;
      await _runRules(_triggers, frame.cleanText);
      await _invoke(definition.entry, [frame.cleanText]);
      for (final event in frame.events) {
        await _invoke('on_event', [_eventMap(event)]);
      }
    });
  }

  @override
  Future<bool> interceptCommand(String command) {
    return _enqueueResult(() async {
      if (!_loaded) return false;
      if (await _runRules(_aliases, command)) return true;
      final result = await _invokeResult('on_command', [command]);
      return result == true;
    });
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _timers.values) {
      timer.dispose();
    }
    _timers.clear();
    _triggers.clear();
    _aliases.clear();
    await _tail;
    if (_loaded) {
      try {
        await _invoke('on_unload');
      } catch (error) {
        host.notice('插件 ${definition.name} 卸载失败：$error');
      }
    }
    _loaded = false;
    for (final registration in _registrations) {
      registration.dispose();
    }
    _registrations.clear();
    _runtime.dispose();
  }

  void _registerHostFunctions() {
    _registrations.add(
      _runtime.registerFunction('mud_send', (arguments) async {
        final command = _argumentText(arguments, 0).trim();
        if (command.isNotEmpty) await host.sendCommand(command);
        return null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_log', (arguments) {
        final message = _argumentText(arguments, 0);
        if (message.isNotEmpty) host.notice(message);
        return null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_get', (arguments) {
        return _readPluginValue(_argumentText(arguments, 0));
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_set', (arguments) {
        host.writeValue?.call(
          _argumentText(arguments, 0),
          _argumentText(arguments, 1),
          type: _argumentText(arguments, 2).isEmpty
              ? 'text'
              : _argumentText(arguments, 2),
          scope: _argumentText(arguments, 3).isEmpty
              ? 'session'
              : _argumentText(arguments, 3),
        );
        return null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_delete', (arguments) {
        host.deleteValue?.call(_argumentText(arguments, 0));
        return null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_config', (_) => definition.cfg),
    );
    _registrations.add(
      _runtime.registerFunction('mud_popup', (arguments) {
        final title = _argumentText(arguments, 0);
        final message = _argumentText(arguments, 1);
        final actions = arguments.length > 2 ? arguments[2] : null;
        _emitPopup(title, message, actions);
        return null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_snapshot', (_) => host.readSnapshot()),
    );
    _registrations.add(
      _runtime.registerHandleFunction('mud_timer', (arguments) {
        if (arguments.length < 2) return 0;
        final milliseconds = _argumentInt(arguments, 0);
        if (milliseconds <= 0) return 0;
        final callback = arguments[1].duplicate();
        final id = ++_timerSequence;
        final timer = Timer(
          Duration(milliseconds: milliseconds),
          () => unawaited(_enqueue(() => _invokeTimer(id))),
        );
        _timers[id] = _MudJavaScriptTimer(timer, callback);
        return id;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_timer_cancel', (arguments) {
        final id = _argumentInt(arguments, 0);
        final timer = _timers.remove(id);
        timer?.dispose();
        return timer != null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_add_trigger', (arguments) {
        return _addRule(_triggers, arguments, 'trigger');
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_remove_trigger', (arguments) {
        return _triggers.remove(_argumentText(arguments, 0)) != null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_add_alias', (arguments) {
        return _addRule(_aliases, arguments, 'alias');
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_remove_alias', (arguments) {
        return _aliases.remove(_argumentText(arguments, 0)) != null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_broadcast', (arguments) {
        final channel = _argumentText(arguments, 0);
        final payload = arguments.length > 1 ? arguments[1] : null;
        host.broadcast(channel, payload);
        return null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_notify', (arguments) {
        final message = _argumentText(arguments, 0);
        if (message.isNotEmpty) host.notice(message);
        return null;
      }),
    );
    _registrations.add(
      _runtime.registerFunction('mud_world_info', (_) => host.worldInfo()),
    );
  }

  String _readPluginValue(String key) {
    final normalized = key.trim();
    if (normalized.isEmpty) return '';
    final configured = definition.cfg[normalized];
    if (configured != null) return '$configured';
    return host.readValue(normalized) ?? '';
  }

  void _emitPopup(String title, String text, Object? rawActions) {
    final actions = rawActions is List
        ? [
            for (final item in rawActions)
              if (item is Map) Map<String, Object?>.from(item),
          ]
        : const <Map<String, Object?>>[];
    host.emitEvent(
      MudEvent(
        kind: MudEventKind.popup,
        source: '插件:${definition.name}',
        text: text,
        fields: {
          'id':
              'plugin:${definition.id}:${DateTime.now().microsecondsSinceEpoch}',
          'title': title,
          'text': text,
        },
        data: {'actions': actions},
      ),
    );
  }

  String _addRule(
    Map<String, _MudPluginRule> target,
    List<Object?> arguments,
    String kind,
  ) {
    final options = _argumentMap(arguments, 0);
    final pattern = '${options['pattern'] ?? ''}'.trim();
    if (pattern.isEmpty) throw ArgumentError('$kind pattern 不能为空');
    final id =
        options['id']?.toString() ??
        '${kind}_${DateTime.now().microsecondsSinceEpoch}';
    final rawCommands = options['commands'];
    final commands = <String>[
      if (options['command'] != null) '${options['command']}',
      if (rawCommands is List)
        for (final item in rawCommands)
          if ('$item'.trim().isNotEmpty) '$item',
    ];
    if (commands.isEmpty) throw ArgumentError('$kind 至少需要一条 command');
    target[id] = _MudPluginRule(
      id: id,
      pattern: pattern,
      commands: commands,
      cooldownMs: _optionInt(options['cooldownMs']),
      stopPropagation: options['stopPropagation'] == true,
    );
    return id;
  }

  Future<bool> _runRules(
    Map<String, _MudPluginRule> rules,
    String source,
  ) async {
    for (final rule in rules.values) {
      if (!rule.ready) continue;
      final match = rule.expression.firstMatch(source);
      if (match == null) continue;
      rule.lastRun = DateTime.now();
      for (final template in rule.commands) {
        final command = _expandRule(template, match, source).trim();
        if (command.isNotEmpty) await host.sendCommand(command);
      }
      if (rule.stopPropagation) return true;
    }
    return false;
  }

  Future<void> _invoke(
    String name, [
    List<Object?> arguments = const [],
  ]) async {
    await _invokeResult(name, arguments);
  }

  Future<Object?> _invokeResult(
    String name, [
    List<Object?> arguments = const [],
  ]) async {
    final type = _runtime.eval('typeof globalThis[${jsonEncode(name)}]');
    if (type != 'function') return null;
    final function = _runtime.getGlobalValue(name);
    try {
      final result = _runtime.callValue(function, arguments);
      try {
        return await _runtime.awaitValue(result);
      } finally {
        result.dispose();
      }
    } finally {
      function.dispose();
    }
  }

  Future<void> _invokeTimer(int id) async {
    final timer = _timers.remove(id);
    if (timer == null || !_loaded) {
      timer?.dispose();
      return;
    }
    try {
      final result = _runtime.callValue(timer.callback);
      try {
        await _runtime.awaitValue(result);
      } finally {
        result.dispose();
      }
    } finally {
      timer.callback.dispose();
    }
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

  Map<String, Object?> _eventMap(MudEvent event) => {
    'kind': event.kind.name,
    'source': event.source,
    'text': event.text,
    'fields': event.fields,
    'data': event.data,
    'receivedAt': event.receivedAt?.toIso8601String(),
  };

  String _argumentText(List<Object?> arguments, int index) {
    if (index >= arguments.length || arguments[index] == null) return '';
    return '${arguments[index]}';
  }

  Map<String, Object?> _argumentMap(List<Object?> arguments, int index) {
    if (index >= arguments.length || arguments[index] is! Map) {
      return const {};
    }
    return Map<String, Object?>.from(
      (arguments[index] as Map).map((key, value) => MapEntry('$key', value)),
    );
  }

  int _optionInt(Object? value) {
    final result = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    return result < 0 ? 0 : result;
  }

  String _expandRule(String template, RegExpMatch match, String source) {
    var value = template.replaceAll(r'${text}', source);
    value = value.replaceAllMapped(RegExp(r'\$(\d+)'), (replacement) {
      final index = int.parse(replacement.group(1)!);
      return match.group(index) ?? '';
    });
    return value.replaceAllMapped(RegExp(r'\$\{([A-Za-z_][A-Za-z0-9_]*)\}'), (
      replacement,
    ) {
      return match.namedGroup(replacement.group(1)!) ?? replacement.group(0)!;
    });
  }

  int _argumentInt(List<Object?> arguments, int index) {
    if (index >= arguments.length) return 0;
    final raw = arguments[index];
    final value = raw is JsValue ? raw.toDart() : raw;
    return value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  }

  static const _javascriptFacade = r'''
(function () {
  globalThis.mud = {
    send: function (command) { return mud_send(String(command)); },
    sendImmediate: function (command) { return mud_send(String(command)); },
    sendNoEcho: function (command) { return mud_send(String(command)); },
    log: function (message) { return mud_log(String(message)); },
    get: function (key) { return mud_get(String(key)); },
    set: function (key, value, type, scope) {
      return mud_set(String(key), String(value), type == null ? 'text' : String(type), scope == null ? 'session' : String(scope));
    },
    delete: function (key) { return mud_delete(String(key)); },
    snapshot: function () { return mud_snapshot(); },
    timer: function (milliseconds, callback) {
      return mud_timer(Number(milliseconds), callback);
    },
    timerCancel: function (id) { return mud_timer_cancel(Number(id)); },
    addTrigger: function (options) { return mud_add_trigger(options); },
    removeTrigger: function (id) { return mud_remove_trigger(String(id)); },
    addAlias: function (options) { return mud_add_alias(options); },
    removeAlias: function (id) { return mud_remove_alias(String(id)); },
    broadcast: function (channel, payload) {
      return mud_broadcast(String(channel), payload);
    },
    notify: function (message) { return mud_notify(String(message)); },
    worldInfo: function () { return mud_world_info(); }
  };
})();
''';
}

class MudPluginManager {
  MudPluginManager({required this.host, this.onError});

  static const _maxQueuedFrames = 64;
  static const _maxCoalescedTextLength = 64 * 1024;

  final MudPluginHost host;
  final void Function(String pluginId, String message)? onError;
  final _runtimes = <String, MudPluginRuntime>{};
  final _pendingFrames = <String, List<MudFrame>>{};
  final _frameDrains = <String, Future<void>>{};
  final _droppedFrameCounts = <String, int>{};

  Iterable<String> get loadedIds => _runtimes.keys;

  Future<void> load(
    MudPluginDefinition definition, {
    required String source,
  }) async {
    if (!definition.enabled) {
      await unload(definition.id);
      return;
    }
    await unload(definition.id);
    final runtime = switch (definition.language) {
      MudScriptLanguage.lua => MudLuaPluginRuntime(
        definition: definition,
        host: host,
      ),
      MudScriptLanguage.javascript => MudJavaScriptPluginRuntime(
        definition: definition,
        host: host,
      ),
    };
    try {
      await runtime.load(source);
      _runtimes[definition.id] = runtime;
      _pendingFrames[definition.id] = [];
    } catch (_) {
      await runtime.dispose();
      rethrow;
    }
  }

  Future<void> onFrame(MudFrame frame) {
    final drains = <Future<void>>[];
    for (final entry in _runtimes.entries.toList(growable: false)) {
      drains.add(_enqueueFrame(entry.key, entry.value, frame));
    }
    return Future.wait(drains).then<void>((_) {});
  }

  Future<bool> interceptCommand(String command) async {
    for (final runtime in _runtimes.values) {
      try {
        if (await runtime.interceptCommand(command)) return true;
      } catch (error) {
        final message = '插件 ${runtime.definition.name} 执行命令钩子失败：$error';
        onError?.call(runtime.definition.id, message);
        host.notice(message);
      }
    }
    return false;
  }

  Future<void> unload(String id) async {
    final runtime = _runtimes.remove(id);
    final queue = _pendingFrames[id];
    queue?.clear();
    final drain = _frameDrains[id];
    if (drain != null) await drain;
    _pendingFrames.remove(id);
    _droppedFrameCounts.remove(id);
    if (runtime != null) await runtime.dispose();
  }

  Future<void> clear() async {
    for (final id in _runtimes.keys.toList(growable: false)) {
      await unload(id);
    }
  }

  Future<void> _enqueueFrame(
    String id,
    MudPluginRuntime runtime,
    MudFrame frame,
  ) {
    final queue = _pendingFrames.putIfAbsent(id, () => []);
    if (_canCoalesce(queue, frame)) {
      queue[queue.length - 1] = _mergeFrames(queue.last, frame);
    } else {
      if (queue.length >= _maxQueuedFrames) {
        final staleIndex = queue.indexWhere((item) => item.events.isEmpty);
        if (staleIndex < 0) {
          _noticeDroppedFrames(id, runtime, structured: true);
          return _frameDrains[id] ?? Future.value();
        }
        queue.removeAt(staleIndex);
        _noticeDroppedFrames(id, runtime);
      }
      queue.add(frame);
    }
    return _frameDrains[id] ??= _drainFrames(id, runtime, queue);
  }

  bool _canCoalesce(List<MudFrame> queue, MudFrame frame) {
    if (queue.isEmpty || frame.events.isNotEmpty) return false;
    final previous = queue.last;
    return previous.events.isEmpty &&
        previous.cleanText.length + frame.cleanText.length <=
            _maxCoalescedTextLength;
  }

  MudFrame _mergeFrames(MudFrame previous, MudFrame next) {
    return MudFrame(
      text: '${previous.text}${next.text}',
      cleanText: '${previous.cleanText}${next.cleanText}',
      events: const [],
      lines: [...previous.lines, ...next.lines],
      snapshot: next.snapshot,
      receivedAt: next.receivedAt,
    );
  }

  Future<void> _drainFrames(
    String id,
    MudPluginRuntime runtime,
    List<MudFrame> queue,
  ) async {
    try {
      while (queue.isNotEmpty) {
        final frame = queue.removeAt(0);
        await _runFrame(runtime, frame);
      }
    } finally {
      _frameDrains.remove(id);
      if (identical(_pendingFrames[id], queue)) _pendingFrames.remove(id);
    }
  }

  void _noticeDroppedFrames(
    String id,
    MudPluginRuntime runtime, {
    bool structured = false,
  }) {
    final count = (_droppedFrameCounts[id] ?? 0) + 1;
    _droppedFrameCounts[id] = count;
    if (count == 1) {
      final detail = structured ? '跳过当前结构化帧' : '淘汰过期纯文本帧';
      host.notice('插件 ${runtime.definition.name} 处理过慢，$detail');
    }
  }

  Future<void> _runFrame(MudPluginRuntime runtime, MudFrame frame) async {
    try {
      await runtime.onFrame(frame);
    } catch (error) {
      final message = '插件 ${runtime.definition.name} 执行失败：$error';
      onError?.call(runtime.definition.id, message);
      host.notice(message);
    }
  }
}
