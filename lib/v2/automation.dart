import 'dart:async';

import 'events.dart';
import 'protocol.dart';
import 'regex.dart';

typedef MudCommandSender = Future<void> Function(String command);

class MudAutomationEngine {
  static const _maxPendingFrames = 64;

  MudAutomationEngine({
    required this.rules,
    required this.send,
    this.notice,
    this.maxCommandsPerRun = 32,
  });

  final List<MudAutomationRule> rules;
  final MudCommandSender send;
  final void Function(String message)? notice;
  final int maxCommandsPerRun;
  final _lastRun = <String, DateTime>{};
  final _patternCache = <String, RegExp?>{};
  final _timers = <Timer>[];
  Future<void> _tail = Future.value();
  int _pendingFrameCount = 0;
  bool _frameOverflowNotified = false;
  bool _started = false;
  bool _disposed = false;

  void start() {
    if (_disposed || _started) return;
    _started = true;
    for (final rule in rules.where(
      (item) =>
          item.enabled &&
          item.kind == MudAutomationKind.timer &&
          item.intervalMs > 0,
    )) {
      if (rule.runOnStart) {
        _enqueue(() => _run(rule, null, ''));
      }
      _timers.add(
        Timer.periodic(
          Duration(milliseconds: rule.intervalMs),
          (_) => _enqueue(() => _run(rule, null, '')),
        ),
      );
    }
  }

  Future<void> onFrame(MudFrame frame) {
    if (_disposed) {
      return Future.value();
    }
    final potentialMatches = _potentialMatches(frame.cleanText);
    if (potentialMatches.isEmpty) return Future.value();
    if (_pendingFrameCount >= _maxPendingFrames) {
      if (!_frameOverflowNotified) {
        _frameOverflowNotified = true;
        notice?.call('触发器处理过慢，已跳过过期文本帧');
      }
      return Future.value();
    }
    _pendingFrameCount++;
    return _enqueue(() async {
      try {
        await _handleFrame(frame, potentialMatches);
      } finally {
        _pendingFrameCount--;
        if (_pendingFrameCount == 0) _frameOverflowNotified = false;
      }
    });
  }

  Future<bool> interceptCommand(String command) async {
    for (final rule in rules.where(
      (item) => item.enabled && item.kind == MudAutomationKind.alias,
    )) {
      final match = _match(rule.pattern, command);
      if (match == null || !_ready(rule)) continue;
      _markRun(rule);
      await _enqueue(() => _run(rule, match, command));
      if (rule.stopPropagation) return true;
    }
    return false;
  }

  void resetCooldowns() => _lastRun.clear();

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    await _tail;
  }

  Future<void> _handleFrame(
    MudFrame frame,
    Map<String, RegExpMatch> potentialMatches,
  ) async {
    for (final rule in rules.where(
      (item) => item.enabled && item.kind == MudAutomationKind.trigger,
    )) {
      final match = potentialMatches[rule.id];
      if (match == null || !_ready(rule)) continue;
      _markRun(rule);
      await _run(rule, match, frame.cleanText);
      if (rule.stopPropagation) break;
    }
  }

  Map<String, RegExpMatch> _potentialMatches(String source) {
    final matches = <String, RegExpMatch>{};
    for (final rule in rules) {
      if (!rule.enabled || rule.kind != MudAutomationKind.trigger) continue;
      final match = _match(rule.pattern, source);
      if (match != null) matches[rule.id] = match;
    }
    return matches;
  }

  Future<void> _run(
    MudAutomationRule rule,
    RegExpMatch? match,
    String source,
  ) async {
    if (_disposed) return;
    final commands = <String>[
      if (rule.command != null) rule.command!,
      ...rule.commands,
    ];
    var executed = 0;
    for (final template in commands) {
      if (executed >= maxCommandsPerRun) {
        notice?.call('${rule.name} 超过单次命令上限');
        break;
      }
      final command = _expand(template, match, source).trim();
      if (command.isEmpty) continue;
      executed++;
      try {
        await send(command);
      } catch (error) {
        notice?.call('${rule.name} 执行失败：$error');
        break;
      }
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    _tail = _tail.then((_) => action()).catchError((Object error) {
      notice?.call('自动化执行失败：$error');
    });
    return _tail;
  }

  RegExpMatch? _match(String? pattern, String source) {
    if (pattern == null || pattern.isEmpty) return null;
    final expression = _patternCache.containsKey(pattern)
        ? _patternCache[pattern]
        : _compilePattern(pattern);
    return expression?.firstMatch(source);
  }

  RegExp? _compilePattern(String pattern) {
    try {
      final expression = compileMudRegExp(pattern, multiLine: true);
      _patternCache[pattern] = expression;
      return expression;
    } on FormatException {
      notice?.call('自动化规则正则无效：$pattern');
      _patternCache[pattern] = null;
      return null;
    }
  }

  bool _ready(MudAutomationRule rule) {
    final previous = _lastRun[rule.id];
    if (previous == null || rule.cooldownMs <= 0) return true;
    return DateTime.now().difference(previous).inMilliseconds >=
        rule.cooldownMs;
  }

  void _markRun(MudAutomationRule rule) => _lastRun[rule.id] = DateTime.now();

  String _expand(String template, RegExpMatch? match, String source) {
    var value = template.replaceAll(r'${text}', source);
    if (match == null) return value;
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
}
