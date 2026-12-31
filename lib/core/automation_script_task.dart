// [INPUT]: 所选任务的监听项、启动入口、参数和当前会话发送队列。
// [OUTPUT]: 启程、计次、重启、停止、监听、JS状态与输入效果。
// [POS]: 会话内临时运行脚本组，复用触发器和主队列。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

typedef ScriptListener = ({
  AutomationTrigger rule,
  AutomationSource source,
  int step,
  String pattern,
});

extension AutomationScriptTask on SessionAutomation {
  Map<String, String> get scriptVariables =>
      _scriptTask?.aliasVariables ?? const {};

  Future<void> settleScriptMatches() async {
    await _scriptTask?._triggers?.matchTail;
    for (final runtime
        in _scriptTask?._triggers?.javascript.values.toList() ??
            <ScriptJavaScriptRuntime>[]) {
      await runtime.settle();
    }
  }

  Map<String, Object?> get scriptJavaScriptState =>
      _scriptTask?._triggers?.javascript.values.firstOrNull?.state ?? const {};
  String get scriptJavaScriptInput =>
      _scriptTask?._javaScriptInput ?? _javaScriptInput;
  int get scriptJavaScriptInputRevision =>
      _scriptTask?._javaScriptInputRevision ?? _javaScriptInputRevision;

  int get scriptMessageHits {
    final task = _scriptTask;
    if (task == null) return 0;
    return task._rules
        .where((rule) => !rule.manual && rule.intervalMs == 0)
        .fold<int>(0, (total, rule) => total + task.countFor(rule.id));
  }

  List<ScriptListener> scriptListeners(AutomationSource source) {
    final task = _scriptTask;
    final generation = task?._triggers;
    if (task == null || generation == null) return const [];
    final current = <ScriptListener>[], others = <ScriptListener>[];
    for (final rule in task._rules) {
      final run = generation.runs[rule.id];
      if (rule.manual ||
          rule.intervalMs != 0 ||
          run == null ||
          run.cancelled ||
          generation.muted.contains(rule.id) ||
          rule.maxTimes > 0 && task.countFor(rule.id) >= rule.maxTimes) {
        continue;
      }
      final accepts = rule.acceptsSource(source);
      final incoming = accepts
          ? source
          : rule.source == AutomationSource.all
          ? AutomationSource.text
          : rule.source;
      final progress = run.progress[incoming];
      final stream = generation.stream(incoming);
      final step =
          progress != null &&
              _withinSequence(progress, (
                epoch: stream.epoch,
                index: stream.index + 1,
                time: task._clock.elapsedMilliseconds,
              ))
          ? progress.next
          : 0;
      var pattern = step == 0 ? rule.pattern : rule.following[step - 1];
      try {
        pattern = resolveScriptPattern(
          pattern,
          generation.packages[rule.scriptScope]?.variables ??
              task._triggerData.variables,
        );
      } on FormatException {
        pattern = pattern.replaceAll(r'\Q@{', '@').replaceAll(r'}\E', '');
      }
      (accepts ? current : others).add((
        rule: rule,
        source: incoming,
        step: step,
        pattern: pattern,
      ));
    }
    return [
      ...current.where((listener) => listener.step > 0),
      ...current.where((listener) => listener.step == 0),
      ...others,
    ];
  }

  int get scriptCompleted => _scriptCompleted;
  int get scriptLimit => _scriptLimit;
  bool get scriptRetryOnTimeout => _scriptRetry;
  bool get scriptRestartPending => _scriptRestart != null;
  String? get activeScriptTitle => _scriptTitle;
  String? get scriptTaskKey => _scriptTaskKey;
  String? get activeScriptEntryId => _scriptEntryId;
  Map<String, String> get activeScriptInputs => _scriptInputs;
  String get scriptReceipt => _scriptTask?.lastReceipt ?? _lastScriptReceipt;
  String get scriptNote => _scriptTask?._scriptNote ?? _scriptNote;
  Map<String, String> get scriptProgress =>
      _scriptTask == null ? _lastScriptProgress : _scriptTask!._progress;
  Map<String, String> get _progress => {
    if (_scriptCursors.length == 1) ..._listProgress(),
    for (final e in aliasVariables.entries)
      if (const {
        'main::dali.phase',
        'main::dali.status',
        'main::dali.count',
        'main::study.skill',
        'main::study.count',
        'main::study.index',
      }.contains(e.key))
        e.key: e.value,
  };
  Map<String, String> _listProgress() {
    final cursor = _scriptCursors.values.single;
    final data = aliasVariables;
    final total =
        data[cursor.list]?.split('|').where((e) => e.isNotEmpty).length ?? 0;
    final position = int.tryParse(data[cursor.index] ?? '') ?? 0;
    if (total == 0 || position < 1) return const {};
    return {'listPosition': '${position.clamp(1, total)} / $total'};
  }

  List<String> get activeScriptLogs => _scriptTask?.logs ?? _lastTaskLogs;
  String get activeScriptCommand =>
      _scriptTask?.lastCommand ?? _lastScriptCommand;

  void startFlow(
    String title,
    AutomationFlow flow, {
    required String taskKey,
    required Map<String, String> inputs,
    int? limit,
    bool retryOnTimeout = false,
  }) {
    for (final key in flow.requiredInputs) {
      if ((inputs[key] ?? '').trim().isEmpty) {
        throw FormatException(
          '请填写：${flow.prompts[key] ?? key.split('::').last}',
        );
      }
    }
    startScriptTask(
      title,
      flow.boundRules,
      inputs: inputs,
      manualId: flow.entry.id,
      taskKey: taskKey,
      deferred: flow.deferred,
      limit: limit ?? (flow.continuation == null ? 1 : 0),
      retryOnTimeout: retryOnTimeout,
      continuation: flow.continuation,
    );
  }

  void startScriptTask(
    String title,
    List<AutomationTrigger> rules, {
    required Map<String, String> inputs,
    String? manualId,
    String? taskKey,
    Set<String> deferred = const {},
    bool Function(Map<String, String>)? finished,
    int limit = 1,
    bool retryOnTimeout = false,
    String? continuation,
  }) {
    if (limit < 0 || limit > 10000) {
      throw const FormatException('运行次数须为 0 至 10000');
    }
    if (_scriptTask != null || running) {
      throw const FormatException('请先停止正在运行的任务');
    }
    if (rules.isEmpty || rules.any((rule) => rule.program == null)) {
      throw const FormatException('没有可运行的脚本');
    }
    if (manualId != null &&
        !rules.any((rule) => rule.id == manualId && rule.manual)) {
      throw const FormatException('启动入口已失效');
    }
    if (rules.any((rule) => hasActiveTrigger(rule.id))) {
      throw const FormatException('这些规则已经在监听，请先停止重复的触发器');
    }
    if (!ready()) {
      throw FormatException('当前连接无法启动此任务：${_automationReadyReason()}');
    }
    late final SessionAutomation task;
    task = createAuxiliary(
      requireAuxiliaryReady: false,
      onFault: (reason) {
        scheduleMicrotask(() {
          if (identical(_scriptTask, task)) {
            task._scriptNote = reason;
            stopScriptTask();
            _record(reason);
          }
        });
      },
    );
    task._bindScriptCursors(rules);
    final enabled = [for (final rule in rules) rule.edited(enabled: true)];
    final initial = Map<String, String>.unmodifiable(inputs);
    final dormant = Set<String>.unmodifiable(deferred);
    void launch() {
      _requireReady();
      task._scriptNote = '';
      task.enableTriggers(enabled, inputs: initial);
      final generation = task._triggers!;
      for (final id in dormant) {
        generation.muted.add(id);
        generation.runs.remove(id)?.cancel();
      }
      if (manualId != null && !task.invokeTrigger(manualId)) {
        throw const FormatException('当前连接无法启动此任务');
      }
    }

    // 重跑只替换规则代次。原任务持有计次、日志和停止权，旧回包与排队指令一起失效。
    void endRound(String outcome) {
      if (!identical(_scriptTask, task) || _scriptRestart != null) return;
      final reason = task._scriptNote.trim();
      final timeout =
          outcome == 'timeout' ||
          outcome == 'finish' &&
              RegExp(
                r'^(?:等候|等待)?(?:回执|回包|响应|任务)?已?超时|^timeout\b',
                caseSensitive: false,
              ).hasMatch(reason);
      final succeeded =
          !timeout &&
          (outcome == 'complete' ||
              RegExp('^(?:已完成|任务完成|执行完毕|已遍历|已全部处理|本轮.*结束|成功)')
                  .hasMatch(reason));
      if (succeeded) _scriptCompleted++;
      if (timeout
          ? !retryOnTimeout
          : !succeeded || limit != 0 && _scriptCompleted >= limit) {
        stopScriptTask();
        return;
      }
      final prior = task._triggers;
      task._triggers = null;
      prior?.cancel();
      task._scriptNote = timeout
          ? '回执超时，准备重跑第 ${_scriptCompleted + 1} 轮'
          : '已完成 $_scriptCompleted 轮，准备下一轮';
      _scriptRestart = Timer(Duration(seconds: timeout ? 2 : 1), () {
        if (!identical(_scriptTask, task)) return;
        _scriptRestart = null;
        try {
          launch();
        } catch (error) {
          task._scriptNote = SessionAutomation._error(error);
          stopScriptTask();
        }
      });
      task._record(task._scriptNote);
    }

    task._finishScriptTask = endRound;
    final entryOrder = manualId == null
        ? null
        : rules
              .singleWhere((rule) => rule.id == manualId)
              .orderPreview
              .lastOrNull;
    final cycleOrder =
        continuation == null &&
            entryOrder != null &&
            rules.any(
              (rule) => !rule.manual && rule.orderPreview.contains(entryOrder),
            )
        ? entryOrder
        : null;
    final countedOrder = continuation ?? cycleOrder;
    void armCycleWatchdog() {
      if (!retryOnTimeout || countedOrder == null) return;
      _scriptWatchdog?.cancel();
      _scriptWatchdog = Timer(const Duration(seconds: 90), () {
        if (identical(_scriptTask, task) && _scriptRestart == null) {
          endRound('timeout');
        }
      });
    }

    if (countedOrder != null) {
      task._onScriptContinuation = (command) {
        if (command != countedOrder) return false;
        armCycleWatchdog();
        _scriptCompleted++;
        if (limit == 0 || _scriptCompleted < limit) return false;
        task._scriptNote = '已完成 $_scriptCompleted 次';
        stopScriptTask();
        return true;
      };
    }
    final oneShot =
        rules.every((rule) => rule.manual) &&
        rules.every((rule) => rule.javascript == null);
    if (finished != null || deferred.isNotEmpty || oneShot) {
      bool done() {
        if (finished?.call(task.aliasVariables) == true) return true;
        final generation = task._triggers;
        return (oneShot || deferred.isNotEmpty) &&
            generation != null &&
            generation.countdowns.isEmpty &&
            generation.expiring.isEmpty &&
            generation.pendingScripts <= 1 &&
            rules
                .where((rule) => !rule.manual)
                .every(
                  (rule) =>
                      generation.muted.contains(rule.id) ||
                      rule.maxTimes > 0 &&
                          task.countFor(rule.id) >= rule.maxTimes,
                );
      }

      task._onScriptStep = () {
        if (!done()) return;
        scheduleMicrotask(() {
          if (identical(_scriptTask, task) && done()) {
            endRound(finished == null ? 'complete' : 'finish');
          }
        });
      };
    }
    try {
      launch();
    } catch (_) {
      task.dispose();
      rethrow;
    }
    _scriptIds = {for (final rule in rules) rule.id};
    _scriptTask = task;
    _scriptCompleted = 0;
    _scriptLimit = limit;
    _scriptRetry = retryOnTimeout;
    _scriptTaskKey = taskKey;
    _scriptEntryId = manualId;
    _scriptInputs = initial;
    _scriptTitle = title;
    task.addListener(_scriptChanged);
    _record('任务启动 · $title');
  }

  String _automationReadyReason() =>
      readyReason?.call() ?? '会话未达到可发送状态，请返回房间后重试';

  void stopScriptTask() {
    final task = _scriptTask;
    if (task == null) return;
    final title = _scriptTitle;
    _scriptRestart?.cancel();
    _scriptRestart = null;
    _scriptWatchdog?.cancel();
    _scriptWatchdog = null;
    task._onScriptContinuation = null;
    _lastScriptCommand = task.lastCommand;
    _lastScriptReceipt = task.lastReceipt;
    _lastScriptProgress = task._progress;
    _scriptNote = task._scriptNote;
    task._onScriptStep = null;
    task._finishScriptTask = null;
    _scriptTask = null;
    _scriptEntryId = null;
    _scriptInputs = const {};
    _scriptIds = const {};
    _scriptTitle = null;
    _lastTaskLogs = task.logs;
    task.removeListener(_scriptChanged);
    task.dispose();
    _record('任务停止 · $title');
  }
}
