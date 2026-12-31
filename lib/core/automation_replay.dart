// [INPUT]: 可见逻辑行、带色原行、结构化标量、回放 JSON 和自动化方案。
// [OUTPUT]: 有界统一时序、离线回放、交互式脚本试跑和拟执行记录。
// [POS]: 复用会话运行器。发送出口只追加本地记录。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'automation.dart';
import 'automation_models.dart';
import 'models.dart';

part 'automation_flow_trial.dart';

typedef AutomationReplayEvent = ({
  AutomationSource source,
  int afterMs,
  String text,
  String topic,
  Map<String, Object?> fields,
});

class AutomationReplayCancellation {
  bool _cancelled = false;
  final _listeners = <void Function()>{};

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final listeners = _listeners.toList();
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}

class AutomationReplay {
  AutomationReplay._(List<AutomationReplayEvent> events, this.durationMs)
    : events = List.unmodifiable(events);

  static const format = 'jiumeng-automation-replay';
  static const maxBytes = 1024 * 1024;
  static const maxEvents = 512;
  static const maxDurationMs = 120000;
  static const maxTextLength = 8192;

  final List<AutomationReplayEvent> events;
  final int durationMs;

  factory AutomationReplay.decode(String raw) {
    if (raw.length > maxBytes || utf8.encode(raw).length > maxBytes) {
      throw const FormatException('回放超过 1 MiB');
    }
    final root = _recordObject(
      jsonDecode(raw.replaceFirst(RegExp(r'^\uFEFF'), '')),
      '整份回放',
    );
    _requireKeys(root, const {'format', 'version', 'events'});
    final entries = root['events'];
    if (root['format'] != format ||
        root['version'] != 1 ||
        entries is! List ||
        entries.length > maxEvents) {
      throw const FormatException('请使用回放 v1 JSON，每份最多 512 条事件');
    }
    var duration = 0;
    final events = <AutomationReplayEvent>[];
    for (final (index, value) in entries.indexed) {
      try {
        final event = _readEvent(value);
        duration += event.afterMs;
        if (duration > maxDurationMs) {
          throw const FormatException('累计时长超过 120 秒');
        }
        events.add(event);
      } on FormatException catch (error) {
        throw FormatException('事件 ${index + 1} · ${error.message}');
      }
    }
    final replay = AutomationReplay._(events, duration);
    if (utf8.encode(replay.encode()).length > maxBytes) {
      throw const FormatException('规范化回放超过 1 MiB');
    }
    return replay;
  }

  String encode() => jsonEncode({
    'format': format,
    'version': 1,
    'events': [for (final event in events) _writeEvent(event)],
  });

  Future<List<String>> preview(
    Iterable<AutomationTrigger> rules, {
    AutomationRobot? robot,
    AutomationReplayCancellation? cancellation,
    void Function(int processed, int total)? onProgress,
  }) async {
    if (cancellation?._cancelled ?? false) return const ['回放已取消'];
    if (events.isEmpty) return const ['回放没有事件'];
    final chosen = rules.take(maxAutomationTriggers + 1).toList();
    if (chosen.length > maxAutomationTriggers) {
      throw const FormatException('回放最多使用 $maxAutomationTriggers 条触发规则');
    }

    final output = <String>[];
    var collecting = true, truncated = false, outputLength = 0;
    void trace(String line) {
      if (!collecting || truncated) return;
      if (output.length >= 1000 || outputLength + line.length > maxBytes) {
        truncated = true;
        return;
      }
      output.add(line);
      outputLength += line.length;
    }

    final stopped = Completer<void>();
    String? stopReason;
    void requestStop(String reason) {
      if (stopped.isCompleted) return;
      stopReason = reason;
      stopped.complete();
    }

    void cancel() => requestStop('回放已取消');
    cancellation?._listeners.add(cancel);
    final timeout = Timer(
      const Duration(milliseconds: maxDurationMs),
      () => requestStop('回放达到 120 秒，已取消剩余动作'),
    );
    final runtime = _offlineRuntime(
      () => !stopped.isCompleted,
      trace,
      (message) => requestStop('预演失败 · $message'),
    );
    final robotDone = Completer<void>();
    void checkRobot() {
      if (!runtime.running && !robotDone.isCompleted) robotDone.complete();
    }

    var played = 0;
    try {
      onProgress?.call(played, events.length);
      if (!stopped.isCompleted && chosen.any((rule) => rule.enabled)) {
        runtime.enableTriggers(chosen);
      }
      if (!stopped.isCompleted && robot != null) {
        final missing = _missingRobotSample(robot, events);
        if (missing == null) {
          await runtime.startRobot(robot, 1);
          runtime.addListener(checkRobot);
          checkRobot();
        } else {
          trace('机器人未启动 · 缺少$missing');
          robotDone.complete();
        }
      } else {
        robotDone.complete();
      }

      final clock = Stopwatch()..start();
      var scheduled = 0;
      for (final event in events) {
        scheduled += event.afterMs;
        if (stopped.isCompleted ||
            !await _pause(
              scheduled - clock.elapsedMilliseconds,
              stopped.future,
            ) ||
            stopped.isCompleted) {
          break;
        }
        _deliver(runtime, event);
        played++;
        onProgress?.call(played, events.length);
      }
      if (!stopped.isCompleted) {
        await _race(
          Future.wait([runtime.finishTriggerInput(), robotDone.future]),
          stopped.future,
        );
        if (robot != null && runtime.robotStatus.contains('等待回包超时')) {
          trace('机器人未完成 · 缺少匹配的后续回执样本');
        }
      }
    } finally {
      collecting = false;
      timeout.cancel();
      cancellation?._listeners.remove(cancel);
      if (!stopped.isCompleted) stopped.complete();
      runtime.removeListener(checkRobot);
      runtime.stop();
      runtime.dispose();
    }
    return List.unmodifiable([
      ...output,
      if (truncated) '回放输出达到上限，后续记录省略',
      if (stopReason != null) stopReason else '回放结束 · $played 条事件',
    ]);
  }
}

SessionAutomation _offlineRuntime(
  bool Function() ready,
  void Function(String) trace,
  void Function(String) fault,
) => SessionAutomation(
  ready: ready,
  room: () => (name: '', description: '', revision: 0),
  player: () => '',
  supportsPrompt: false,
  onFault: fault,
  onTrace: (line) {
    if (!line.startsWith('已发送 · ')) trace(line);
  },
  transmit: (command) {
    trace('拟发送 · $command');
    return true;
  },
);

class AutomationReplayRecorder {
  AutomationReplayRecorder({String Function(String)? redact})
    : _redact = redact;

  final String Function(String)? _redact;
  final _clock = Stopwatch()..start();
  final _records =
      Queue<({int time, int bytes, AutomationReplayEvent event})>();
  int _bytes = 0;

  void add(
    AutomationSource source,
    String text, {
    Map<String, Object?>? fields,
    String? rawText,
  }) {
    if (source == AutomationSource.all) return;
    final time = _clock.elapsedMilliseconds;
    final structured = source == AutomationSource.structured;
    final cleaned = _redactValue(structured ? text : visibleText(text).trim());
    if (cleaned == null) return;
    if (structured
        ? cleaned != text || !validAutomationEventTopic(text)
        : !_validText(cleaned)) {
      return;
    }
    final scalars = <String, Object?>{};
    if (structured && fields != null) {
      for (final entry in fields.entries.take(64)) {
        final value = entry.value;
        if (!_validFieldName(entry.key) || !_validScalar(value)) continue;
        final sanitized = value is String ? _redactValue(value) : value;
        if (_validScalar(sanitized)) scalars[entry.key] = sanitized;
      }
    } else if (!structured) {
      final original = _redactValue(rawText ?? text);
      if (original != null) {
        final colored = _replayColoredText(original);
        if (_validRawText(colored, cleaned) && colored != cleaned) {
          scalars['rawText'] = colored;
        }
      }
    }
    final event = (
      source: source,
      afterMs: 0,
      text: structured ? '' : cleaned,
      topic: structured ? text : '',
      fields: Map<String, Object?>.unmodifiable(scalars),
    );
    // 给快照的 JSON 根和每条实际相对时间留出空间。
    final bytes =
        utf8
            .encode(
              jsonEncode(
                _writeEvent(event, afterMs: AutomationReplay.maxDurationMs),
              ),
            )
            .length +
        1;
    _records.addLast((time: time, bytes: bytes, event: event));
    _bytes += bytes;
    _prune(time);
  }

  void _prune(int time) {
    while (_records.isNotEmpty &&
        (_records.length > AutomationReplay.maxEvents ||
            _bytes > AutomationReplay.maxBytes - 128 ||
            time - _records.first.time > AutomationReplay.maxDurationMs)) {
      _bytes -= _records.removeFirst().bytes;
    }
  }

  AutomationReplay snapshot() {
    _prune(_clock.elapsedMilliseconds);
    if (_records.isEmpty) return AutomationReplay._(const [], 0);
    var previous = _records.first.time;
    final events = <AutomationReplayEvent>[];
    for (final (:time, :event, bytes: _) in _records) {
      events.add((
        source: event.source,
        afterMs: time - previous,
        text: event.text,
        topic: event.topic,
        fields: event.fields,
      ));
      previous = time;
    }
    return AutomationReplay._(events, _records.last.time - _records.first.time);
  }

  void clear() {
    _records.clear();
    _bytes = 0;
  }

  String? _redactValue(String value) {
    try {
      return _redact?.call(value) ?? value;
    } catch (_) {
      // 脱敏失败时丢弃该值，接收路径仍继续。
      return null;
    }
  }
}

Map<String, dynamic> _recordObject(Object? value, String label) {
  if (value is Map<String, dynamic>) return value;
  throw FormatException('$label须为 JSON 对象');
}

void _requireKeys(Map<String, dynamic> object, Set<String> keys) {
  if (object.length != keys.length || !keys.every(object.containsKey)) {
    throw const FormatException('字段缺失或包含未知字段');
  }
}

final _badText = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
final _control = RegExp(r'[\x00-\x1F\x7F]');
final _fieldName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,31}$');
const _sensitiveFields = {
  'password',
  'passwd',
  'passphrase',
  'pwd',
  'token',
  'cookie',
  'credential',
  'authorization',
  'secret',
  'access_token',
  'refresh_token',
  'session_token',
};

bool _validFieldName(String name) =>
    name != 'topic' &&
    _fieldName.hasMatch(name) &&
    !_sensitiveFields.contains(name.toLowerCase());

bool _validScalar(Object? value) => switch (value) {
  final String text => text.length <= 2048 && !_control.hasMatch(text),
  final num number => number.isFinite,
  bool() => true,
  _ => false,
};

bool _validText(String text) =>
    text.length <= AutomationReplay.maxTextLength &&
    text.trim().isNotEmpty &&
    !_badText.hasMatch(text);

String _replayColoredText(String text) =>
    normalizeGameColors(text)
        .replaceAllMapped(
          gameTextControl,
          (match) =>
              (match as RegExpMatch).namedGroup('sgr') == null ? '' : match[0]!,
        )
        .replaceAll(r'$br#', '\n');

bool _validRawText(String raw, String text) =>
    raw.length <= AutomationReplay.maxTextLength &&
    !_badText.hasMatch(raw.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '')) &&
    visibleText(raw).trim() == text.trim();

AutomationReplayEvent _readEvent(Object? value) {
  final raw = _recordObject(value, '事件');
  final source = switch (raw['source']) {
    'Text' => AutomationSource.text,
    'Channel' => AutomationSource.channel,
    'Scene' => AutomationSource.scene,
    'Structured' => AutomationSource.structured,
    _ => throw const FormatException('事件来源须为 Text、Channel、Scene 或 Structured'),
  };
  final delay = raw['afterMs'];
  if (delay is! int || delay < 0 || delay > AutomationReplay.maxDurationMs) {
    throw const FormatException('afterMs 须为 0 至 120000 的整数');
  }
  if (source != AutomationSource.structured) {
    _requireKeys(raw, {
      'source',
      'afterMs',
      'text',
      if (raw.containsKey('rawText')) 'rawText',
    });
    final text = raw['text'];
    if (text is! String || !_validText(text)) {
      throw const FormatException('回放文字须为 1 至 8192 字，可包含换行');
    }
    final original = raw['rawText'];
    if (raw.containsKey('rawText') &&
        (original is! String || !_validRawText(original, text))) {
      throw const FormatException('原始回执行仅支持SGR颜色，且可见文字须与text一致');
    }
    return (
      source: source,
      afterMs: delay,
      text: text,
      topic: '',
      fields: {if (original != null) 'rawText': original},
    );
  }
  _requireKeys(raw, const {'source', 'afterMs', 'topic', 'fields'});
  final topic = raw['topic'];
  if (topic is! String || !validAutomationEventTopic(topic)) {
    throw const FormatException('结构化主题无效');
  }
  final fields = _recordObject(raw['fields'], '结构化字段');
  if (fields.length > 64 ||
      fields.entries.any(
        (entry) => !_validFieldName(entry.key) || !_validScalar(entry.value),
      )) {
    throw const FormatException('结构化字段仅接收最多 64 项可用命名的字符串、布尔或有限数字');
  }
  return (
    source: source,
    afterMs: delay,
    text: '',
    topic: topic,
    fields: Map.unmodifiable(fields),
  );
}

Map<String, Object?> _writeEvent(
  AutomationReplayEvent event, {
  int? afterMs,
}) => {
  'source': event.source.wire,
  'afterMs': afterMs ?? event.afterMs,
  if (event.source == AutomationSource.structured) ...{
    'topic': event.topic,
    'fields': event.fields,
  } else ...{
    'text': event.text,
    if (event.fields['rawText'] case final String original) 'rawText': original,
  },
};

String? _missingRobotSample(
  AutomationRobot plan,
  List<AutomationReplayEvent> events,
) {
  if (plan.stopOnCombat &&
      !events.any(
        (event) =>
            event.source == AutomationSource.structured &&
            event.topic == SessionAutomation.combatEventTopic &&
            event.fields['fighting'] is bool,
      )) {
    return '战斗状态样本';
  }
  if (plan.stages.values.any((step) => step.query)) return '完整目录查询样本';
  if (plan.stages.values.any((step) => step.prompt)) return '结束提示符样本';
  if (plan.startRoom.isNotEmpty ||
      plan.startDescription.isNotEmpty ||
      plan.stages.values.any((step) => step.move || step.room.isNotEmpty)) {
    return '可核验的房间与出口样本';
  }
  return null;
}

void _deliver(SessionAutomation runtime, AutomationReplayEvent event) {
  final text = event.source == AutomationSource.structured
      ? ''
      : event.fields['rawText'] as String? ?? event.text;
  switch (event.source) {
    case AutomationSource.text:
      runtime.receive(GameEvent(EventKind.text, text));
    case AutomationSource.channel:
      runtime.receive(GameEvent(EventKind.chat, text));
    case AutomationSource.scene:
      runtime.receive(GameEvent(EventKind.description, text));
    case AutomationSource.structured:
      if (event.topic == SessionAutomation.combatEventTopic) {
        final fighting = event.fields['fighting'];
        if (fighting is! bool) throw const FormatException('战斗状态须为布尔值');
        runtime.receiveCombatState(fighting);
      } else {
        runtime.receiveStructured(event.topic, event.fields);
      }
    case AutomationSource.all:
      throw StateError('回放事件必须带具体来源');
  }
}

Future<bool> _race(Future<void> active, Future<void> stopped) =>
    Future.any([active.then((_) => true), stopped.then((_) => false)]);

Future<bool> _pause(int ms, Future<void> stopped) async {
  final done = Completer<void>();
  final timer = Timer(Duration(milliseconds: ms), done.complete);
  try {
    return await _race(done.future, stopped);
  } finally {
    timer.cancel();
  }
}
