// [INPUT]: Lua 源码、5.1 引导、插件回调包装、会话快照和跨 Isolate 中断。
// [OUTPUT]: 函数环境、Result取值、有界宿主效果与可写泛型循环变量。
// [POS]: 模块独立 VM 保留闭包和插件变量，按请求刷新房间快照与虚拟地图。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'lua_runtime.dart';

const _luaVirtualIoCompatibility = r'''
local readVirtualFile = __jiumeng_read_file
local writeVirtualFile = __jiumeng_write_file
io = {open = function(path, mode)
  mode = mode or "r"
  if mode ~= "r" and mode ~= "rb" and mode ~= "w" and mode ~= "wb" and mode ~= "a" and mode ~= "ab" then return nil end
  local writing = mode == "w" or mode == "wb" or mode == "a" or mode == "ab"
  local content = writing and (mode == "a" or mode == "ab") and readVirtualFile(path) or ""
  if not writing then content = readVirtualFile(path) end
  if content == nil then return nil end
  local position = 1
  local output = content
  local file = {}
  local function nextLine()
    if position > #content then return nil end
    local stop = content:find("\n", position, true)
    local line
    if stop then
      line = content:sub(position, stop - 1)
      position = stop + 1
    else
      line = content:sub(position)
      position = #content + 1
    end
    return (line:gsub("\r$", ""))
  end
  function file:lines() return nextLine end
  function file:write(...)
    if not writing then return nil end
    local values = {...}
    for i = 1, #values do output = output .. tostring(values[i]) end
    return self
  end
  function file:read(format)
    if writing then return nil end
    if format == "*a" or format == "a" then
      local value = content:sub(position)
      position = #content + 1
      return value
    end
    if format == "*l" or format == "l" or format == nil then
      return nextLine()
    end
    return nil
  end
  function file:close()
    if writing then writeVirtualFile(path, output) end
    return true
  end
  return file
end}
''';

String _lua51MutableGenericFor(String source) {
  var sequence = 0;
  final loop = RegExp(
    r'^(\s*)for\s+([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)\s+in\s+(.+?)\s+do\s*$',
    multiLine: true,
  );
  return source.replaceAllMapped(loop, (match) {
    final indent = match.group(1)!;
    final variables = match
        .group(2)!
        .split(',')
        .map((value) => value.trim())
        .toList();
    final expression = match.group(3)!;
    final index = sequence++;
    final loopVariables = [
      for (var i = 0; i < variables.length; i++) '__jiumeng_for_${index}_$i',
    ];
    return '$indent'
        'for ${loopVariables.join(', ')} in $expression do\n'
        '$indent  local ${variables.join(', ')} = ${loopVariables.join(', ')}';
  });
}

Future<void> _luaWorker(_LuaStart start) async {
  await LuaState.loadRuntime();
  final interrupt = LuaInterruptHandle.receive(start.interrupt);
  final incoming = ReceivePort();
  final modules = <String, _LuaModuleState>{};
  start.reply.send(incoming.sendPort);
  try {
    await for (final message in incoming) {
      if (message == 'close') break;
      if (message is! _LuaRequest) continue;
      final request = message;
      try {
        final module = modules.putIfAbsent(
          request.module,
          () => _LuaModuleState(
            request.module,
            start.sources[request.module]!,
            start.sources,
            start.files,
          ),
        );
        module.state.attachInterruptHandle(interrupt);
        late final List<LuaHostEffect> effects;
        try {
          effects = module.execute(request);
        } finally {
          module.state.detachInterruptHandle();
        }
        start.reply.send(_LuaResponse(request.id, effects));
      } catch (error) {
        final text = error is FormatException ? error.message : '$error';
        start.reply.send(
          _LuaResponse(
            request.id,
            const [],
            'Lua执行失败：${text.length > 512 ? text.substring(0, 512) : text}',
          ),
        );
        break;
      }
      if (interrupt.triggered) break;
    }
  } finally {
    for (final module in modules.values) {
      module.close();
    }
    incoming.close();
  }
}

class _LuaModuleState {
  _LuaModuleState(this.module, this.source, this.moduleSources, this.files) {
    _virtualFiles = Map.of(files);
    try {
      state.openLibs(sandbox: true);
      state.openLibs(libs: {LuaLib.debug});
      if (!state.doString(lua51Compatibility, chunkName: 'lua51_compat')) {
        throw FormatException(state.toStr(-1) ?? 'Lua兼容引导载入失败');
      }
      state.setTop(0);
      final preload = StringBuffer();
      for (final entry in moduleSources.entries) {
        if (entry.key == module) continue;
        preload
          ..write('package.preload[${jsonEncode(entry.key)}] = function(...) ')
          ..write(
            'local chunk, err = loadstring(${jsonEncode(_lua51MutableGenericFor(entry.value))}, ${jsonEncode(entry.key)}); ',
          )
          // Preserve a Lua module's return value for standard require semantics.
          // LordStar gps.lua returns the shared {R, S, ...} table.
          ..write(
            'if not chunk then error(err) end; local result = chunk(...); ',
          )
          ..write('local value = package.loaded[${jsonEncode(entry.key)}]; ')
          ..write(
            'if value == nil or value == true or value == package.loading then ',
          )
          ..write(
            'if result ~= nil then value = result else local current = _G; ',
          )
          ..write(
            'for component in string.gmatch(${jsonEncode(entry.key)}, "[^.]+") do '
            'if type(current) ~= "table" then current = nil; break end; '
            'current = rawget(current, component); end; ',
          )
          ..write(
            'if type(current) == "table" then value = current end; end; end; ',
          )
          ..write('return value end\n');
      }
      if (preload.isNotEmpty &&
          !state.doString(preload.toString(), chunkName: 'plugin_preloads')) {
        throw FormatException(state.toStr(-1) ?? 'Lua模块预载失败');
      }
      state.setTop(0);
      _register('SetVar', _set);
      _register('SetVariable', _set);
      _register('GetVar', _get);
      _register('GetVariable', _get);
      _register('Delete', _delete);
      _register('Run', _order);
      _register('Send', _send);
      _register('Note', _note);
      _register('Print', _note);
      _register('print', _note);
      _register('Result', _result);
      _register('AddTimer', _timer);
      _register('DelTimer', _timerCancel);
      _register('GpsGo', _gpsNavigate);
      _register('GpsStop', _gpsStop);
      _register('GpsGetRoomData', _getRoomData);
      _register('GpsSetRoomData', _setRoomData);
      _register('__jiumeng_session', _sessionView);
      _register('__jiumeng_cancel_all', _cancelTimers);
      _register('__jiumeng_read_file', _readFile);
      _register('__jiumeng_write_file', _writeFile);
      if (!state.doString(
        _luaVirtualIoCompatibility,
        chunkName: 'lua_virtual_io',
      )) {
        throw FormatException(state.toStr(-1) ?? 'Lua虚拟文件接口载入失败');
      }
      state.setTop(0);
    } catch (_) {
      state.close();
      rethrow;
    }
  }
  final String module, source;
  final Map<String, String> moduleSources;
  final Map<String, String> files;
  late final Map<String, String> _virtualFiles;
  final state = LuaState.newState(memoryLimit: _luaMemoryLimit);
  bool _loaded = false;
  final _variables = <String, String>{};
  final _effects = <LuaHostEffect>[];
  int _orders = 0, _characters = 0;
  String? _hostFailure;
  List<String> _rawHistory = const [];
  Map<String, String> _roomData = const {};
  Map<String, Object?> _sessionData = const {};
  final _roomWrites = <String, String>{};

  void _register(String name, int Function(LuaState) action) {
    state.register(name, (lua) {
      try {
        return action(lua);
      } on LuaRaise {
        _hostFailure ??= 'Lua宿主参数无效';
        rethrow;
      } catch (error) {
        final message = error is FormatException ? error.message : '$error';
        _hostFailure ??= 'Lua宿主调用失败：$message';
        lua.error2(_hostFailure!);
      }
    });
  }

  List<LuaHostEffect> execute(_LuaRequest request) {
    _rawHistory = request.rawHistory;
    final refreshSession =
        _sessionData.isNotEmpty || request.sessionData != null;
    _sessionData = request.sessionData ?? const {};
    _roomWrites.clear();
    if (request.roomData case final snapshot?) _roomData = snapshot;
    if (request.gpsMap case final content?) {
      _replaceFile('gps_map.tsv', content);
    }
    if (request.variables case final variables?) {
      _variables.clear();
      for (final entry in variables.entries) {
        _variables[entry.key.toLowerCase()] = entry.value;
      }
    }
    _effects.clear();
    _orders = _characters = 0;
    _hostFailure = null;
    state.setTop(0);
    if (!_loaded || refreshSession) {
      state.createTable(0, 0);
      state.setGlobal('__jiumeng_snapshot');
    }
    if (!_loaded) {
      state.pushString(module);
      state.setGlobal('__jiumeng_module');
      if (!state.doString(_luaPluginApi, chunkName: 'plugin_api')) {
        throw FormatException(state.toStr(-1) ?? 'Lua插件接口载入失败');
      }
      state.setTop(0);
      if (!state.doString(
        _lua51MutableGenericFor(source),
        chunkName: '$module.lua',
      )) {
        throw FormatException(state.toStr(-1) ?? 'Lua源码载入失败');
      }
      _loaded = true;
      state.setTop(0);
    }
    if (_hostFailure case final failure?) throw FormatException(failure);
    final function = switch (request.function) {
      'OnReceive' => '__jiumeng_receive',
      'OnSend' => '__jiumeng_send',
      _ => request.function,
    };
    final names = function.split('.');
    state.getGlobal(names.first);
    if (!state.isFunction(-1) && names.length == 1) {
      state.pop(1);
      state.getGlobal('package');
      state.getField(-1, 'loaded');
      state.getField(-1, module);
      state.remove(-2);
      state.remove(-2);
      if (!state.isTable(-1)) {
        throw FormatException('Lua源码没有声明函数：${request.function}');
      }
      state.getField(-1, names.first);
      state.remove(-2);
    }
    for (final name in names.skip(1)) {
      if (!state.isTable(-1)) throw const FormatException('Lua函数所属对象不存在');
      state.getField(-1, name);
      state.remove(-2);
    }
    if (!state.isFunction(-1) || state.isDartFunction(-1)) {
      throw FormatException('Lua源码没有声明函数：${request.function}');
    }
    for (final argument in request.arguments) {
      state.pushString(argument);
    }
    if (state.pCall(request.arguments.length, 1, 0) != ThreadStatus.luaOk) {
      throw FormatException(state.toStr(-1) ?? 'Lua调用失败');
    }
    if (_hostFailure case final failure?) throw FormatException(failure);
    final result = switch (state.type(-1)) {
      LuaType.luaNil => '',
      LuaType.luaBoolean => state.toBoolean(-1) ? '1' : '0',
      LuaType.luaString || LuaType.luaNumber => state.toStr(-1) ?? '',
      _ => throw const FormatException('Lua返回值须为文字、数字、布尔或空值'),
    };
    if (result.length > _luaValueLimit) {
      throw const FormatException('Lua返回文字超过上限');
    }
    _effect(LuaHostEffect(LuaHostEffectKind.result, result));
    state.setTop(0);
    return List.unmodifiable(_effects);
  }

  String _key(String name) {
    if (!_luaVariable.hasMatch(name) || name.length > 138) {
      throw const FormatException('Lua变量名无效');
    }
    final key = name.toLowerCase();
    if (key.startsWith('self::')) return '$module::${key.substring(6)}';
    return key.contains('::') ? key : '$module::$key';
  }

  void _effect(LuaHostEffect effect) {
    _characters += effect.name.length + effect.value.length;
    if (_effects.length >= _luaEffectLimit || _characters > 256 * 1024) {
      _hostFailure = 'Lua宿主动作或文字超过上限';
      throw const FormatException('Lua宿主动作或文字超过上限');
    }
    _effects.add(effect);
  }

  void _setVariable(String key, String value) {
    if (value.length > _luaValueLimit ||
        (_variables.length >= _luaVariableLimit &&
            !_variables.containsKey(key))) {
      throw const FormatException('Lua变量数量或文字超过上限');
    }
    _variables[key] = value;
    _effect(LuaHostEffect(LuaHostEffectKind.set, value, name: key));
  }

  int _set(LuaState lua) {
    final count = lua.getTop();
    if (count < 2 || count.isOdd) lua.error2('变量赋值需要名称和值成对出现');
    for (var index = 1; index < count; index += 2) {
      final key = _key(lua.checkString(index));
      _setVariable(key, lua.checkString(index + 1));
    }
    return 0;
  }

  int _get(LuaState lua) {
    if (lua.getTop() != 1) lua.error2('变量读取需要一个名称');
    lua.pushString(_variables[_key(lua.checkString(1))]);
    return 1;
  }

  void _clearVariable(String name) {
    _variables.removeWhere((key, _) => key == name || key.startsWith('$name.'));
    _effect(LuaHostEffect(LuaHostEffectKind.clear, '', name: name));
  }

  int _delete(LuaState lua) {
    if (lua.getTop() != 1) lua.error2('Delete需要一个变量名');
    _clearVariable(_key(lua.checkString(1)));
    return 0;
  }

  int _sessionView(LuaState lua) {
    final section = lua.checkString(1);
    _pushSessionValue(lua, _sessionData[section]);
    return 1;
  }

  int _result(LuaState lua) {
    if (lua.getTop() != 1) lua.error2('表达式读取需要一项文字');
    final raw = _rawHistory.lastOrNull ?? '';
    final expr = ScriptExpression(
      _variables,
      [],
      visibleText(raw).trim(),
      module: module,
      legacyValues: true,
      rawLine: raw,
      rawHistory: _rawHistory,
    );
    lua.pushString(expr.text(lua.checkString(1)));
    return 1;
  }

  int _getRoomData(LuaState lua) {
    if (lua.getTop() != 2) lua.error2('GpsGetRoomData需要地点编号和字段名');
    final roomId = lua.checkString(1);
    final key = lua.checkString(2);
    final name = jsonEncode([roomId, key]);
    lua.pushString(_roomWrites[name] ?? _roomData[name]);
    return 1;
  }

  int _setRoomData(LuaState lua) {
    if (lua.getTop() != 3) lua.error2('GpsSetRoomData需要地点编号、字段名和值');
    final roomId = lua.checkString(1);
    final key = lua.checkString(2);
    final value = lua.checkString(3);
    if (roomId.isEmpty ||
        key.isEmpty ||
        roomId.length > 256 ||
        key.length > 128 ||
        value.length > _luaValueLimit ||
        _luaControl.hasMatch(roomId + key)) {
      lua.error2('GPS地点扩展参数无效');
    }
    final name = jsonEncode([roomId, key]);
    _roomWrites[name] = value;
    _effect(LuaHostEffect(LuaHostEffectKind.roomDataWrite, value, name: name));
    return 0;
  }

  int _readFile(LuaState lua) {
    if (lua.getTop() != 1) lua.error2('虚拟文件读取需要一个路径');
    final path = lua.checkString(1).replaceAll('\\', '/');
    final content = _virtualFiles[path];
    if (content == null) {
      lua.pushNil();
    } else {
      lua.pushString(content);
    }
    return 1;
  }

  int _writeFile(LuaState lua) {
    if (lua.getTop() != 2) lua.error2('Lua虚拟文件写入参数无效');
    final path = lua.checkString(1).replaceAll('\\', '/');
    final content = lua.checkString(2);
    _replaceFile(path, content);
    _effect(LuaHostEffect(LuaHostEffectKind.fileWrite, content, name: path));
    return 0;
  }

  void _replaceFile(String path, String content) {
    final prior = _virtualFiles[path] ?? '';
    final total = _virtualFiles.values.fold<int>(
      0,
      (n, value) => n + value.length,
    );
    if (path.isEmpty ||
        path.length > 240 ||
        path.contains('..') ||
        content.length > 8 * 1024 * 1024 ||
        total - prior.length + content.length > 8 * 1024 * 1024) {
      throw const FormatException('Lua虚拟文件路径或容量无效');
    }
    _virtualFiles[path] = content;
  }

  int _send(LuaState lua) {
    if (lua.getTop() != 1) lua.error2('发送指令需要一条文字');
    var command = lua.checkString(1);
    if (command.endsWith('\r\n')) {
      command = command.substring(0, command.length - 2);
    } else if (command.endsWith('\r') || command.endsWith('\n')) {
      command = command.substring(0, command.length - 1);
    }
    return _queueOrder(lua, command);
  }

  int _order(LuaState lua) {
    if (lua.getTop() != 1) lua.error2('执行指令需要一条文字');
    return _queueOrder(lua, lua.checkString(1));
  }

  int _queueOrder(LuaState lua, String command) {
    if (++_orders > 80 ||
        command.isEmpty ||
        command.length > 12000 ||
        _luaControl.hasMatch(command)) {
      _hostFailure = 'Lua指令无效或超过上限';
      lua.error2(_hostFailure!);
    }
    final program = ScriptProgram.compile(module, command);
    if (program.operations.every(
      (step) => const {
        ScriptOp.send,
        ScriptOp.wait,
        ScriptOp.set,
        ScriptOp.math,
        ScriptOp.add,
        ScriptOp.append,
        ScriptOp.clear,
        ScriptOp.note,
        ScriptOp.branch,
        ScriptOp.select,
        ScriptOp.repeat,
        ScriptOp.whileLoop,
        ScriptOp.untilLoop,
        ScriptOp.breakLoop,
        ScriptOp.stop,
      }.contains(step.op),
    )) {
      for (final step in program.evaluate(_variables, [], '')) {
        switch (step.op) {
          case ScriptOp.set:
            _setVariable(step.name, step.value);
          case ScriptOp.clear:
            _clearVariable(step.name);
          case ScriptOp.note:
            _effect(LuaHostEffect(LuaHostEffectKind.note, step.value));
          case ScriptOp.send:
            _effect(LuaHostEffect(LuaHostEffectKind.order, step.value));
          case ScriptOp.wait:
            _effect(
              LuaHostEffect(LuaHostEffectKind.order, '#wa ${step.value}'),
            );
          case ScriptOp.stop:
            return 0;
          default:
            throw const FormatException('Lua本地动作未转换');
        }
      }
    } else {
      _effect(LuaHostEffect(LuaHostEffectKind.order, command));
    }
    return 0;
  }

  int _note(LuaState lua) {
    final values = <String>[];
    final count = lua.getTop();
    for (var index = 1; index <= count; index++) {
      values.add(lua.toString2(index));
      lua.pop(1);
    }
    final text = values.join('\t');
    if (text.length > _luaValueLimit) lua.error2('Lua提示文字超过上限');
    _effect(LuaHostEffect(LuaHostEffectKind.note, text));
    return 0;
  }

  int _timer(LuaState lua) {
    if (lua.getTop() != 4) lua.error2('AddTimer需要名称、指令、毫秒和次数');
    final name = lua.checkString(1);
    final command = lua.checkString(2);
    final delayMs = lua.toInteger(3);
    final repetitions = lua.toInteger(4);
    if (name.isEmpty ||
        name.length > 80 ||
        command.isEmpty ||
        command.length > 12000 ||
        _luaControl.hasMatch(command) ||
        delayMs < 0 ||
        delayMs > 86400000 ||
        repetitions < 0 ||
        repetitions > 1000) {
      _hostFailure = 'Lua计时器参数无效';
      lua.error2(_hostFailure!);
    }
    _effect(
      LuaHostEffect(
        LuaHostEffectKind.timer,
        jsonEncode({
          'command': command,
          'delayMs': delayMs,
          'repetitions': repetitions,
        }),
        name: name,
      ),
    );
    return 0;
  }

  int _timerCancel(LuaState lua) {
    if (lua.getTop() != 1) lua.error2('DelTimer需要一个名称');
    final name = lua.checkString(1);
    if (name.isEmpty || name.length > 80 || _luaControl.hasMatch(name)) {
      _hostFailure = 'DelTimer名称无效';
      lua.error2(_hostFailure!);
    }
    _effect(LuaHostEffect(LuaHostEffectKind.timerCancel, '', name: name));
    return 0;
  }

  int _cancelTimers(LuaState lua) {
    _effect(const LuaHostEffect(LuaHostEffectKind.timerCancelAll, ''));
    return 0;
  }

  int _gpsStop(LuaState lua) {
    _effect(const LuaHostEffect(LuaHostEffectKind.gpsStop, ''));
    return 0;
  }

  int _gpsNavigate(LuaState lua) {
    if (lua.getTop() != 1) lua.error2('GpsGo需要一个地点编号或名称');
    final target = lua.checkString(1).trim();
    if (target.isEmpty || target.length > 256 || _luaControl.hasMatch(target)) {
      _hostFailure = 'GpsGo目标地点无效';
      lua.error2(_hostFailure!);
    }
    _effect(LuaHostEffect(LuaHostEffectKind.gpsNavigate, target));
    return 0;
  }

  void close() => state.close();
}
