/*
 * [INPUT]: 会话文本帧、触发器、机器人方案与回放 JSON。
 * [OUTPUT]: 有界会话录制、回放文件交换和离线规则预演。
 * [POS]: 自动化运行态的离线调试边界，不向真实会话发送命令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';
import 'dart:convert';

import 'events.dart';
import 'protocol.dart';
import 'regex.dart';

enum MudReplaySource { text, structured }

class MudReplayEvent {
  const MudReplayEvent({
    required this.source,
    required this.afterMs,
    this.text = '',
    this.topic = '',
    this.fields = const {},
  });

  final MudReplaySource source;
  final int afterMs;
  final String text;
  final String topic;
  final Map<String, Object?> fields;

  Map<String, Object?> toJson() => {
    'source': source.name,
    'afterMs': afterMs,
    if (text.isNotEmpty) 'text': text,
    if (topic.isNotEmpty) 'topic': topic,
    if (fields.isNotEmpty) 'fields': fields,
  };

  factory MudReplayEvent.fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('回放事件须为 JSON 对象');
    final source = switch ('${raw['source'] ?? 'text'}'.toLowerCase()) {
      'text' => MudReplaySource.text,
      'structured' => MudReplaySource.structured,
      _ => throw const FormatException('回放事件来源无效'),
    };
    final afterMs = raw['afterMs'];
    if (afterMs is! int || afterMs < 0 || afterMs > maxAfterMs) {
      throw const FormatException('afterMs 须为 0 至 120000 的整数');
    }
    final text = '${raw['text'] ?? ''}';
    final topic = '${raw['topic'] ?? ''}';
    final fields = raw['fields'];
    if (fields != null && fields is! Map) {
      throw const FormatException('回放字段须为 JSON 对象');
    }
    if (source == MudReplaySource.text && text.trim().isEmpty) {
      throw const FormatException('文字回放事件不能为空');
    }
    if (source == MudReplaySource.structured && topic.trim().isEmpty) {
      throw const FormatException('结构化回放事件缺少 topic');
    }
    return MudReplayEvent(
      source: source,
      afterMs: afterMs,
      text: text,
      topic: topic,
      fields: fields == null
          ? const {}
          : Map<String, Object?>.from(fields as Map),
    );
  }

  static const maxAfterMs = 120000;
}

class MudReplaySnapshot {
  const MudReplaySnapshot({this.events = const [], this.durationMs = 0});

  static const format = 'jiumeng-v2-replay';
  static const version = 1;
  static const maxBytes = 1024 * 1024;
  static const maxEvents = 512;
  static const maxDurationMs = 120000;

  final List<MudReplayEvent> events;
  final int durationMs;

  bool get isEmpty => events.isEmpty;

  String encode() => jsonEncode({
    'format': format,
    'version': version,
    'events': [for (final event in events) event.toJson()],
  });

  factory MudReplaySnapshot.decode(String source) {
    if (utf8.encode(source).length > maxBytes) {
      throw const FormatException('回放文件超过 1 MiB');
    }
    final root = jsonDecode(source.replaceFirst(RegExp(r'^\uFEFF'), ''));
    if (root is! Map ||
        root['format'] != format ||
        root['version'] != version ||
        root['events'] is! List) {
      throw const FormatException('回放格式无效，需要 jiumeng-v2-replay v1');
    }
    final rawEvents = root['events'] as List;
    if (rawEvents.length > maxEvents) {
      throw const FormatException('回放最多包含 512 条事件');
    }
    var duration = 0;
    final events = <MudReplayEvent>[];
    for (final raw in rawEvents) {
      final event = MudReplayEvent.fromJson(raw);
      duration += event.afterMs;
      if (duration > maxDurationMs) {
        throw const FormatException('回放累计时长超过 120 秒');
      }
      events.add(event);
    }
    final snapshot = MudReplaySnapshot(
      events: List.unmodifiable(events),
      durationMs: duration,
    );
    if (utf8.encode(snapshot.encode()).length > maxBytes) {
      throw const FormatException('规范化回放超过 1 MiB');
    }
    return snapshot;
  }

  Future<List<String>> preview(
    Iterable<MudAutomationRule> rules, {
    Object? robot,
    void Function(int done, int total)? onProgress,
  }) async {
    if (events.isEmpty) return const ['回放没有事件'];
    final output = <String>[];
    final activeRules = rules
        .where((rule) => rule.enabled)
        .toList(growable: false);
    var robotStage = 0;
    var robotStarted = false;

    void trace(String value) {
      if (output.length < 1000) output.add(value);
    }

    void sendRuleCommand(
      MudAutomationRule rule,
      RegExpMatch match,
      String text,
    ) {
      final commands = <String>[
        if (rule.command != null) rule.command!,
        ...rule.commands,
      ];
      for (final template in commands) {
        var command = template.replaceAll(r'${text}', text);
        command = command.replaceAllMapped(RegExp(r'\$(\d+)'), (item) {
          return match.group(int.parse(item.group(1)!)) ?? '';
        });
        trace('拟发送 · ${rule.name} · ${command.trim()}');
      }
    }

    void sendRobotStage() {
      final plan = robot as dynamic;
      if (robot == null ||
          plan.stages.isEmpty ||
          robotStage >= plan.stages.length) {
        return;
      }
      robotStarted = true;
      final stage = plan.stages[robotStage];
      trace('拟发送 · ${plan.name} · ${stage.command}');
    }

    if (robot != null) sendRobotStage();
    onProgress?.call(0, events.length);
    for (var index = 0; index < events.length; index++) {
      await Future<void>.delayed(Duration.zero);
      final event = events[index];
      final text = event.source == MudReplaySource.structured
          ? '${event.topic} ${event.fields}'
          : event.text;
      for (final rule in activeRules.where(
        (item) => item.kind == MudAutomationKind.trigger,
      )) {
        final pattern = _compile(rule.pattern);
        final match = pattern?.firstMatch(text);
        if (match != null) sendRuleCommand(rule, match, text);
      }
      if (robot != null && robotStarted) {
        final plan = robot as dynamic;
        if (robotStage >= plan.stages.length) continue;
        final stage = plan.stages[robotStage];
        final expression = _compile(stage.waitPattern);
        if (stage.waitPattern.trim().isEmpty ||
            expression?.hasMatch(text) == true) {
          robotStage++;
          if (robotStage < plan.stages.length) {
            sendRobotStage();
          } else {
            trace('机器人预演 · ${plan.name} · 完成一轮');
          }
        }
      }
      onProgress?.call(index + 1, events.length);
    }
    trace('回放结束 · ${events.length} 条事件');
    return List.unmodifiable(output);
  }

  static RegExp? _compile(String? source) {
    final value = source?.trim() ?? '';
    if (value.isEmpty) return null;
    try {
      return compileMudRegExp(value, multiLine: true);
    } on FormatException {
      return null;
    }
  }
}

class MudReplayRecorder {
  final _clock = Stopwatch()..start();
  final _events = <({int at, MudReplayEvent event})>[];

  void addFrame(MudFrame frame) {
    final text = frame.cleanText.trim();
    if (text.isEmpty) return;
    addText(text);
  }

  void addText(String text) {
    final value = text.trim();
    if (value.isEmpty) return;
    _events.add((
      at: _clock.elapsedMilliseconds,
      event: MudReplayEvent(
        source: MudReplaySource.text,
        afterMs: 0,
        text: value,
      ),
    ));
    _prune();
  }

  MudReplaySnapshot snapshot() {
    _prune();
    if (_events.isEmpty) return const MudReplaySnapshot();
    var previous = _events.first.at;
    final events = <MudReplayEvent>[];
    for (final item in _events) {
      events.add(
        MudReplayEvent(
          source: item.event.source,
          afterMs: item.at - previous,
          text: item.event.text,
          topic: item.event.topic,
          fields: item.event.fields,
        ),
      );
      previous = item.at;
    }
    return MudReplaySnapshot(
      events: List.unmodifiable(events),
      durationMs: _events.last.at - _events.first.at,
    );
  }

  void clear() => _events.clear();

  void _prune() {
    final now = _clock.elapsedMilliseconds;
    _events.removeWhere(
      (item) => now - item.at > MudReplaySnapshot.maxDurationMs,
    );
    if (_events.length > MudReplaySnapshot.maxEvents) {
      _events.removeRange(0, _events.length - MudReplaySnapshot.maxEvents);
    }
    while (_events.isNotEmpty &&
        utf8
                .encode(
                  MudReplaySnapshot(
                    events: [for (final item in _events) item.event],
                    durationMs: 0,
                  ).encode(),
                )
                .length >
            MudReplaySnapshot.maxBytes) {
      _events.removeAt(0);
    }
  }
}
