// [INPUT]: 包内 Lua 源码、模块调用、变量、历史行、会话快照及原生运行时。
// [OUTPUT]: 持久隔离调用、房间快照与地图更新、请求超时和原生中断取消。
// [POS]: 原语言执行边界；不直接修改会话变量，不持有网络发送出口。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'script_program.dart';
import 'lua_compat.dart';
import 'script_expression.dart';
import 'models.dart' show visibleText;

import 'package:lua_dart/lua_dart.dart';

part 'lua_runtime_worker.dart';
part 'lua_runtime_plugin.dart';

enum LuaHostEffectKind {
  set,
  clear,
  order,
  note,
  result,
  timer,
  timerCancel,
  timerCancelAll,
  fileWrite,
  gpsNavigate,
  gpsStop,
  roomDataWrite,
}

class LuaHostEffect {
  const LuaHostEffect(this.kind, this.value, {this.name = ''});
  final LuaHostEffectKind kind;
  final String name, value;
}

class ScriptLuaRuntime {
  ScriptLuaRuntime({
    required Map<String, String> sources,
    Map<String, String> files = const {},
  }) : sources = Map.unmodifiable({
         for (final entry in sources.entries)
           entry.key.toLowerCase(): entry.value,
       }),
       files = Map.unmodifiable(files) {
    if (sources.isEmpty ||
        sources.length > 64 ||
        sources.keys.map((key) => key.toLowerCase()).toSet().length !=
            sources.length ||
        sources.entries.any(
          (entry) =>
              !_luaModule.hasMatch(entry.key) ||
              entry.value.isEmpty ||
              entry.value.length > _luaSourceLimit,
        ) ||
        sources.values.fold<int>(0, (n, source) => n + source.length) >
            1024 * 1024) {
      throw const FormatException('Lua模块、源码长度或重复定义无效');
    }
    if (files.length > 128 ||
        files.entries.any(
          (entry) =>
              entry.key.isEmpty ||
              entry.key.length > 240 ||
              entry.key.contains('..') ||
              entry.value.length > 8 * 1024 * 1024,
        ) ||
        files.values.fold<int>(0, (n, value) => n + value.length) >
            8 * 1024 * 1024) {
      throw const FormatException('Lua虚拟文件数量、路径或容量无效');
    }
  }

  final Map<String, String> sources;
  final Map<String, String> files;
  Future<void> _tail = Future.value();
  Future<SendPort>? _opening;
  Completer<SendPort>? _ready;
  Completer<List<LuaHostEffect>>? _pending;
  ReceivePort? _messages;
  StreamSubscription<Object?>? _subscription;
  Isolate? _isolate;
  SendPort? _workerPort;
  LuaInterruptHandle? _interrupt;
  bool _closed = false;
  int _requestId = 0;
  String? _roomModule;
  Map<String, String>? _roomSnapshot;

  bool get isClosed => _closed;

  /// 插件传入 variables: null 沿用模块变量，并共享只读房间快照。
  /// 自动化脚本逐次传入变量，按调用复制房间数据。
  Future<List<LuaHostEffect>> execute({
    required String module,
    required String function,
    required List<String> arguments,
    required Map<String, String>? variables,
    List<String> rawHistory = const [],
    Map<String, String> roomData = const {},
    Map<String, Object?>? sessionData,
    String? gpsMap,
    Duration timeout = const Duration(seconds: 5),
  }) {
    final name = module.toLowerCase();
    if (_closed) return Future.error(const FormatException('Lua运行已停止'));
    if (!sources.containsKey(name) ||
        !_luaFunction.hasMatch(function) ||
        arguments.length > 64 ||
        arguments.any((s) => s.length > _luaValueLimit) ||
        (variables?.length ?? 0) > _luaVariableLimit ||
        rawHistory.length > 128 ||
        rawHistory.fold<int>(0, (sum, s) => sum + s.length) > 65536 ||
        (variables ?? const <String, String>{}).entries.any(
          (entry) =>
              !_luaVariable.hasMatch(entry.key) ||
              entry.value.length > _luaValueLimit,
        ) ||
        timeout.inMilliseconds < 1 ||
        timeout.inMilliseconds > 120000) {
      return Future.error(const FormatException('Lua函数、参数、变量或超时时限无效'));
    }
    final args = arguments.isEmpty
        ? const <String>[]
        : List<String>.unmodifiable(arguments);
    final history = rawHistory.isEmpty
        ? const <String>[]
        : List<String>.unmodifiable(rawHistory);
    final values = variables == null
        ? null
        : Map<String, String>.unmodifiable(variables);
    final result = _tail.then(
      (_) => _execute(
        name,
        function,
        args,
        values,
        history,
        variables == null ? roomData : Map.unmodifiable(roomData),
        sessionData,
        gpsMap,
        timeout,
      ),
    );
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<List<LuaHostEffect>> _execute(
    String module,
    String function,
    List<String> arguments,
    Map<String, String>? variables,
    List<String> rawHistory,
    Map<String, String> roomData,
    Map<String, Object?>? sessionData,
    String? gpsMap,
    Duration timeout,
  ) async {
    if (_closed) throw const FormatException('Lua运行已停止');
    final completion = _pending = Completer<List<LuaHostEffect>>();
    unawaited(completion.future.then<void>((_) {}, onError: (Object _) {}));
    final id = ++_requestId;
    final timer = Timer(
      timeout,
      () => _shutdown(const FormatException('Lua执行超时')),
    );
    try {
      final port = await (_opening ??= _start());
      if (_closed) throw const FormatException('Lua运行已停止');
      // 排队的回包会引用同一份只读快照，在实际发送时去重。
      final sameRooms =
          _roomModule == module && identical(_roomSnapshot, roomData);
      port.send((
        id: id,
        module: module,
        function: function,
        arguments: arguments,
        variables: variables,
        rawHistory: rawHistory,
        roomData: sameRooms ? null : roomData,
        sessionData: sessionData,
        gpsMap: gpsMap,
      ));
      _roomModule = module;
      _roomSnapshot = variables == null ? roomData : null;
      return await completion.future;
    } catch (error) {
      _shutdown(error);
      // The pending future may be completed before worker startup fails.
      return await completion.future;
    } finally {
      timer.cancel();
      if (identical(_pending, completion)) _pending = null;
    }
  }

  Future<SendPort> _start() async {
    await LuaState.loadRuntime();
    if (_closed) throw const FormatException('Lua运行已停止');
    final interrupt = _interrupt = LuaInterruptHandle();
    final messages = _messages = ReceivePort();
    final ready = _ready = Completer<SendPort>();
    unawaited(ready.future.then<void>((_) {}, onError: (Object _) {}));
    _subscription = messages.listen((message) {
      if (_closed) return;
      if (message is SendPort) {
        _workerPort = message;
        if (!ready.isCompleted) ready.complete(message);
      } else if (message is _LuaResponse) {
        if (message.id != _requestId) return;
        if (message.error != null) {
          _shutdown(FormatException(message.error!));
        } else if (_pending case final pending? when !pending.isCompleted) {
          pending.complete(message.effects);
        }
      } else {
        _shutdown(const FormatException('Lua工作进程已结束'));
      }
    });
    final isolate = await Isolate.spawn(
      _luaWorker,
      (
        reply: messages.sendPort,
        interrupt: interrupt.share(),
        sources: sources,
        files: files,
      ),
      onError: messages.sendPort,
      onExit: messages.sendPort,
      errorsAreFatal: true,
    );
    _isolate = isolate;
    if (_closed) isolate.kill(priority: Isolate.immediate);
    return await ready.future;
  }

  void cancel() => _shutdown(const FormatException('Lua运行已取消'));
  void close() => _shutdown(const FormatException('Lua运行已停止'));

  void _shutdown(Object error) {
    if (_closed) return;
    _closed = true;
    _roomSnapshot = null;
    _workerPort?.send('close');
    _interrupt?.trigger();
    final ready = _ready;
    if (ready != null && !ready.isCompleted) ready.completeError(error);
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.completeError(error);
    // The native interrupt gives Lua a chance to unwind and release its VM.
    // A C library call may finish later; the isolate is also asked to terminate.
    Timer(const Duration(milliseconds: 250), () {
      _isolate?.kill(priority: Isolate.immediate);
      _isolate = null;
      _subscription?.cancel();
      _messages?.close();
      _messages = null;
      _workerPort = null;
    });
  }
}

const _luaSourceLimit = 256 * 1024;
const _luaValueLimit = 8192;
const _luaVariableLimit = 2048;
const _luaEffectLimit = 512;
const _luaMemoryLimit = 8 * 1024 * 1024;
final _luaModule = RegExp(r'^[\w\u3400-\u9fff]{1,40}$');
final _luaFunction = RegExp(
  r'^[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*){0,7}$',
);
final _luaVariable = RegExp(
  r'^(?:[\w\u3400-\u9fff]{1,40}::)?[\w\u3400-\u9fff]+(?:\.[\w\u3400-\u9fff]+)*$',
);
final _luaControl = RegExp(r'[\x00-\x1f\x7f]');

typedef _LuaRequest = ({
  int id,
  String module,
  String function,
  List<String> arguments,
  Map<String, String>? variables,
  List<String> rawHistory,
  Map<String, String>? roomData,
  Map<String, Object?>? sessionData,
  String? gpsMap,
});
typedef _LuaStart = ({
  SendPort reply,
  SharedLuaInterruptHandle interrupt,
  Map<String, String> sources,
  Map<String, String> files,
});

class _LuaResponse {
  const _LuaResponse(this.id, this.effects, [this.error]);
  final int id;
  final List<LuaHostEffect> effects;
  final String? error;
}
