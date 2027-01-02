// [INPUT]: JavaScript 入口与依赖、兼容引导、FJS 引擎和会话记录。
// [OUTPUT]: 持久闭包执行、串行宿主效果、状态快照、计时与原生取消。
// [POS]: JavaScript语言边界；会话负责发送，运行时负责VM与回调句柄。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fjs/fjs.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

import 'javascript_compat.dart';
import 'javascript_program.dart';

class JavaScriptHostEffect {
  JavaScriptHostEffect.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['kind'] is! String ||
        !const {
          'send',
          'timerStart',
          'timerCancel',
          'local',
          'diagnostic',
          'input',
          'displayTimer',
          'gpsGo',
          'gpsStop',
        }.contains(value['kind'])) {
      throw const FormatException('JavaScript宿主效果无效');
    }
    fields = Map.unmodifiable(value);
  }
  late final Map<String, Object?> fields;
  String get kind => fields['kind'] as String;
}

class ScriptJavaScriptRuntime {
  ScriptJavaScriptRuntime({
    required this.program,
    required this.onEffects,
    this.initialVariables = const {},
    this.readGps,
    this.onState,
    this.onFault,
    this.scheduleTimers = true,
    this.timeout = const Duration(seconds: 5),
  });

  final JavaScriptProgram program;
  final Map<String, Object?> initialVariables;
  final Map<String, Object?> Function()? readGps;
  final FutureOr<void> Function(List<JavaScriptHostEffect>) onEffects;
  final void Function(Map<String, Object?>)? onState;
  final void Function(Object)? onFault;
  final bool scheduleTimers;
  final Duration timeout;
  static Future<void>? _library;
  JsEngine? _engine;
  Future<void>? _opening;
  Future<void> _tail = Future.value();
  final _timers = <int, Timer>{};
  Map<String, Object?> _state = const {};
  bool _closed = false;
  int _queued = 0;
  bool get isClosed => _closed;
  Map<String, Object?> get state => _state;
  Future<void> settle() => _tail;

  static Future<void> _loadLibrary() async {
    final path = Platform.environment['JIUMENG_FJS_LIBRARY'];
    await LibFjs.init(
      externalLibrary: path == null || path.isEmpty
          ? null
          : ExternalLibrary.open(path),
    );
  }

  void _check() {
    if (_closed) throw const FormatException('JavaScript运行已停止');
  }

  Future<void> _open() async {
    await (_library ??= _loadLibrary());
    _check();
    final engine = await JsEngine.create(
      builtins: JsBuiltinOptions.none(),
      runtimeOptions: JsEngineRuntimeOptions(
        memoryLimit: BigInt.from(32 * 1024 * 1024),
        maxStackSize: BigInt.from(1024 * 1024),
      ),
    );
    if (_closed) {
      await engine.close();
      _check();
    }
    _engine = engine;
    await engine.initWithoutBridge();
    await _eval(
      'globalThis.__hostEffects=[];'
      'globalThis.__hostEffect=(effect)=>{'
      'if(__hostEffects.length>=512) throw new Error("宿主效果超过512项");'
      '__hostEffects.push(effect);};',
    );
    await _eval(javascriptCompatibility);
  }

  Future<JsValue> _eval(String source) async {
    _check();
    try {
      return await _engine!
          .eval(
            source: JsCode.code(source),
            options: JsEvalOptions.raw(
              global: true,
              strict: false,
              promise: false,
            ),
          )
          .timeout(
            timeout,
            onTimeout: () {
              close();
              throw const FormatException('JavaScript执行超时');
            },
          );
    } on JsError catch (error) {
      if (_closed) throw const FormatException('JavaScript运行已停止');
      throw FormatException('JavaScript执行失败：${error.toString()}');
    }
  }

  Future<Map<String, dynamic>> _submit(String action) {
    if (_closed) return Future.error(const FormatException('JavaScript运行已停止'));
    if (++_queued > 64) {
      _queued--;
      final error = const FormatException('JavaScript待执行记录超过64项');
      _fault(error);
      return Future.error(error);
    }
    final result = _tail.then((_) async {
      _check();
      await (_opening ??= _open());
      _check();
      final gps = readGps?.call();
      final update = gps == null
          ? ''
          : '__sysHost.updateGps(${jsonEncode(gps)});';
      await _eval('$update$action;void 0;');
      final result = await _eval(
        'JSON.stringify({effects:__hostEffects.splice(0),state:__sysHost.snapshot()});',
      );
      _check();
      if (result.value is! String ||
          (result.value as String).length > 512 * 1024) {
        throw const FormatException('JavaScript返回记录无效或超限');
      }
      final envelope =
          jsonDecode(result.value as String) as Map<String, dynamic>;
      final effects = (envelope['effects'] as List)
          .map(JavaScriptHostEffect.fromJson)
          .toList();
      if (effects.length > 512 || envelope['state'] is! Map<String, dynamic>) {
        throw const FormatException('JavaScript效果或状态无效');
      }
      final state = envelope['state'] as Map<String, dynamic>;
      for (final effect in effects) {
        if (effect.kind == 'diagnostic' && effect.fields['fatal'] == true) {
          throw FormatException('JavaScript资源超限：${effect.fields['message']}');
        }
        if (effect.kind == 'timerStart') {
          final id = effect.fields['id'], ms = effect.fields['milliseconds'];
          if (id is! int ||
              id < 1 ||
              ms is! num ||
              !ms.isFinite ||
              ms < 0 ||
              ms > 2147483647 ||
              effect.fields['repeat'] is! bool) {
            throw const FormatException('JavaScript计时参数无效');
          }
        } else if (effect.kind == 'timerCancel' &&
            effect.fields['id'] is! int) {
          throw const FormatException('JavaScript计时编号无效');
        }
      }
      await onEffects(List.unmodifiable(effects));
      _check();
      for (final effect in effects) {
        if (effect.kind == 'timerStart' && scheduleTimers) {
          _schedule(effect);
        } else if (effect.kind == 'timerCancel') {
          _timers.remove(effect.fields['id'])?.cancel();
        }
      }
      _state = Map.unmodifiable(state);
      onState?.call(_state);
      return envelope;
    });
    _tail = result
        .then<void>(
          (_) {},
          onError: (Object error) {
            if (!_closed ||
                error is FormatException && error.message == 'JavaScript执行超时') {
              _fault(error);
            }
          },
        )
        .whenComplete(() => _queued--);
    return result;
  }

  void _schedule(JavaScriptHostEffect effect) {
    final id = effect.fields['id'] as int;
    final repeat = effect.fields['repeat'] as bool;
    final duration = Duration(
      milliseconds: (effect.fields['milliseconds'] as num).round(),
    );
    _timers.remove(id)?.cancel();
    if (_timers.length >= 256)
      throw const FormatException('JavaScript计时超过256项');
    void fire() {
      if (_closed) return;
      if (!repeat) _timers.remove(id);
      unawaited(fireTimer(id).catchError((Object _) {}));
    }

    _timers[id] = repeat
        ? Timer.periodic(duration, (_) => fire())
        : Timer(duration, fire);
  }

  Future<void> start({Map<String, Object?> status = const {}}) async {
    final actions = <String>[
      '__sysHost.updateStatus(${jsonEncode(status)})',
      if (program.modules.isNotEmpty)
        '__sysHost.loadModules(JSON.parse(${jsonEncode(jsonEncode(program.modules))}))',
      for (final entry in program.definitions.entries)
        '__sysHost.loadDefinitions(JSON.parse(${jsonEncode(entry.value)}),${jsonEncode(entry.key)})',
      if (initialVariables.isNotEmpty)
        '__sysHost.restoreVariables(JSON.parse(${jsonEncode(jsonEncode(initialVariables))}))',
      if (program.source.trim().isNotEmpty)
        '__sysHost.execute(${jsonEncode(program.source)},${program.invokeFunction})',
    ];
    await _submit(actions.join(';'));
  }

  Future<void> receive(
    String raw,
    String clean, {
    Map<String, Object?> status = const {},
  }) async {
    if (raw.length > 8192 || clean.length > 8192) {
      throw const FormatException('JavaScript单行记录超过8192字');
    }
    await _submit(
      '__sysHost.updateStatus(${jsonEncode(status)});'
      '__sysHost.receive(${jsonEncode(raw)},${jsonEncode(clean)})',
    );
  }

  Future<void> command(String text) async {
    if (text.isEmpty ||
        text.length > 8192 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) {
      throw const FormatException('JavaScript输入须为有效单行文字');
    }
    await _submit('__sysHost.command(${jsonEncode(text)})');
  }

  Future<void> gmcp(String topic, Map<String, Object?> values) async {
    await _submit(
      '__sysHost.updateStatus(${jsonEncode(values)});'
      '__sysHost.gmcp(${jsonEncode({'command': topic, 'content': values})})',
    );
  }

  Future<void> fireTimer(int id) async {
    await _submit('__sysHost.fireTimer($id)');
  }

  void _fault(Object error) {
    close();
    onFault?.call(error);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    final engine = _engine;
    if (engine != null) unawaited(engine.close().catchError((Object _) {}));
  }
}
