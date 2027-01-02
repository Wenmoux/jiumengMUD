// [INPUT]: 触发器匹配源、同包变量、行位置、计时器和运行代次。
// [OUTPUT]: 捕获窗口、触发组与语言VM状态，正则执行器、计时、队列与VM共用取消边界。
// [POS]: 会话触发器的内部状态，供触发、倒计时和列表推进共享。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

Future<List<String?>?> _matchTrigger(
  AutomationTrigger rule,
  AutomationSource source,
  String line,
  _TriggerPosition position,
  _TriggerRun run,
  Map<String, String> variables, {
  MessageRegexWorker? worker,
}) async {
  Future<List<String?>?> match(int step) {
    if (worker == null ||
        rule.runtimeType != AutomationTrigger ||
        rule.match != AutomationMatch.regex) {
      return rule.matchLine(source, line, step: step, variables: variables);
    }
    return rule.matchRegex(line, step, variables, worker);
  }

  if (rule.following.isEmpty) {
    return match(0);
  }
  if (line.length > _sequenceTextLimit) {
    run.progress.remove(source);
    return null;
  }
  var progress = run.progress[source];
  if (progress != null && !_withinSequence(progress, position)) {
    run.progress.remove(source);
    progress = null;
  }
  var step = progress?.next ?? 0;
  var groups = await match(step);
  run.check();
  if (groups == null && step > 0) {
    groups = await match(0);
    run.check();
    if (groups != null) {
      step = 0;
      progress = null;
    }
  }
  if (groups == null) return null;
  final captures = [...?progress?.captures, ...groups.skip(1)];
  if (captures.length > 99 ||
      captures.fold<int>(0, (total, value) => total + (value?.length ?? 0)) >
          _sequenceTextLimit) {
    run.progress.remove(source);
    throw const FormatException('多行匹配最多捕获 99 组共 8192 字');
  }
  if (step == rule.following.length) {
    run.progress.remove(source);
    return [line, ...captures];
  }
  run.progress[source] = (
    first: progress?.first ?? position,
    next: step + 1,
    captures: captures,
  );
  return null;
}

typedef _TriggerPosition = ({int index, int epoch, int time});
bool _withinSequence(_TriggerProgress progress, _TriggerPosition position) =>
    position.epoch == progress.first.epoch &&
    position.index - progress.first.index < _sequenceLineLimit &&
    position.time - progress.first.time < _sequenceWindowMs;

typedef _TriggerProgress = ({
  _TriggerPosition first,
  int next,
  List<String?> captures,
});

class _TriggerStream {
  int index = 0, epoch = 0;
}

class _TriggerRun extends _Run {
  bool awaitingOrder = false;
  Timer? interval;
  int startedAt = 0;
  void cancelTimer() {
    interval?.cancel();
    interval = null;
  }

  Future<void>? active;
  final progress = <AutomationSource, _TriggerProgress>{};
}

class _TriggerGeneration {
  final regex = MessageRegexWorker();
  final lua = <String, ScriptLuaRuntime>{};
  final javascript = <String, ScriptJavaScriptRuntime>{};
  final countdowns = <(String, String), _Run>{};
  final expiring = <_Run>{};
  void cancelCountdowns() {
    for (final lease in [...countdowns.values, ...expiring]) {
      lease.cancel();
    }
  }

  final intervals = <String, int>{};
  bool timersClosed = false;
  final packages = <String, AutomationData>{};
  final orders = <String, Set<String>>{};
  final muted = <String>{};
  _TriggerGeneration(List<AutomationTrigger> rules)
    : bySource = {
        for (final source in AutomationSource.values)
          source: [
            for (final rule in rules)
              if (rule.enabled &&
                  !rule.manual &&
                  rule.intervalMs == 0 &&
                  rule.acceptsSource(source))
                rule,
          ],
      };

  final Map<AutomationSource, List<AutomationTrigger>> bySource;
  final runs = <String, _TriggerRun>{};
  final _streams = <AutomationSource, _TriggerStream>{};
  Future<void> matchTail = Future.value();
  Future<void> dataTail = Future.value();
  int pending = 0,
      pendingChars = 0,
      pendingScripts = 0,
      dropped = 0,
      droppedScripts = 0;

  _TriggerStream stream(AutomationSource source) =>
      _streams.putIfAbsent(source, _TriggerStream.new);

  void breakSequence(AutomationSource source) => stream(source).epoch++;

  void cancel() {
    regex.close();
    for (final runtime in lua.values) {
      runtime.close();
    }
    lua.clear();
    for (final runtime in javascript.values) {
      runtime.close();
    }
    javascript.clear();
    cancelCountdowns();
    for (final run in runs.values) {
      run.cancel();
    }
    runs.clear();
  }
}
