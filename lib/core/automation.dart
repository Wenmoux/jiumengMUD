// [INPUT]: 已校验方案、脚本初值、会话事件、场景、目录与独立发令回调。
// [OUTPUT]: 原文历史、任务启停、语言宿主、自动化活动计数、GPS 出队与共享限速发送。
// [POS]: 会话自动化组合根。触发器、Lua、手动批次和机器人共用发送队列与运行租约；手动撤销只针对手动批次。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'automation_models.dart';
import 'models.dart';
import 'script_program.dart';
import 'script_expression.dart';
import 'script_lua_call.dart';
import 'lua_runtime.dart';
import 'javascript_runtime.dart';

import 'dart:convert';

part 'automation_robot.dart';
part 'automation_run.dart';
part 'automation_rounds.dart';
part 'automation_triggers.dart';
part 'automation_trigger_preview.dart';
part 'automation_lua.dart';
part 'automation_javascript.dart';
part 'automation_trigger_state.dart';
part 'automation_countdown.dart';
part 'automation_script_task.dart';
part 'automation_script_cursor.dart';
part 'automation_route.dart';

typedef AutomationGps = ({
  Map<String, Object?> Function() snapshot,
  Object? Function() owner,
  Future<bool> Function(String target, Object owner) navigate,
  void Function(Object owner) stop,
});

typedef AutomationRoom = ({String name, String description, int revision});

class AutomationReplyTimeout extends FormatException {
  const AutomationReplyTimeout([super.message = '等待回包超时']);
}

typedef RobotReport = ({
  bool running,
  String status,
  int completed,
  int limit,
  bool retryTimeout,
  int restarts,
  String lastCommand,
  String lastReceipt,
  List<String> logs,
});
typedef AutomationEventObserver = void Function(
  AutomationSource source,
  String text, {
  Map<String, Object?>? fields,
  String? rawText,
});
typedef AutomationQuery = ({
  Future<CatalogSnapshot> reply,
  void Function() cancel,
  bool Function() current,
});

class SessionAutomation extends ChangeNotifier {
  static const combatEventTopic = 'jiumeng.combat';
  SessionAutomation({
    required this.ready,
    required this.room,
    required this.player,
    required this.transmit,
    this.beginQuery,
    this.auxiliaryTransmit,
    this.gps,
    this.readJavaScriptState,
    this.writeJavaScriptState,
    this.supportsPrompt = true,
    this.readyReason,
    void Function(String message)? onTrace,
    void Function(String message)? onFault,
    AutomationEventObserver? onEvent,
    List<GameAction> Function()? exits,
    List<GameAction> Function()? objects,
    bool Function()? auxiliaryReady,
    bool Function()? transmitReady,
  }) : _auxiliaryReady = auxiliaryReady ?? ready,
       _transmitReady = transmitReady ?? ready,
       _trace = onTrace,
       _fault = onFault,
       _observeEvent = onEvent,
       exits = exits ?? _noExits,
       objects = objects ?? _noExits;
  final bool Function() ready;
  final String Function()? readyReason;
  final bool Function() _auxiliaryReady;
  final bool Function() _transmitReady;
  final AutomationRoom Function() room;
  final AutomationGps? gps;
  final Future<Map<String, Object?>> Function(String ruleId)?
  readJavaScriptState;
  final Future<void> Function(String ruleId, Map<String, Object?> state)?
  writeJavaScriptState;
  final String Function() player;
  final List<GameAction> Function() exits;
  final List<GameAction> Function() objects;
  final FutureOr<bool> Function(String command) transmit;
  final bool Function(String command)? auxiliaryTransmit;
  final void Function(String message)? _trace;
  final void Function(String message)? _fault;
  final AutomationEventObserver? _observeEvent;
  final bool supportsPrompt;
  final AutomationQuery Function(
    String command,
    int timeoutMs, {
    String confirmation,
    void Function(String)? onReceipt,
  })?
  beginQuery;

  SessionAutomation? _auxiliary;
  SessionAutomation? _scriptTask;
  Timer? _scriptRestart;
  Timer? _scriptWatchdog;
  int _scriptCompleted = 0, _scriptLimit = 1;
  bool _scriptRetry = false;
  bool Function(String command)? _onScriptContinuation;
  String? _scriptTaskKey;
  String? _scriptEntryId;
  final _scriptCursors = <(String, String), _ScriptCursor>{};
  Map<String, String> _scriptInputs = const {};
  String _scriptNote = '', _lastScriptReceipt = '', _lastScriptCommand = '';
  Map<String, String> _lastScriptProgress = const {};
  String _javaScriptInput = '';
  int _javaScriptInputRevision = 0;
  static int _javaScriptInputSerial = 0;
  Timer? _javaScriptNotifyTimer;
  VoidCallback? _onScriptStep;
  ValueChanged<String>? _finishScriptTask;
  void _scriptChanged() => notifyListeners();
  void _notifyJavaScript() {
    if (_javaScriptNotifyTimer != null) return;
    _javaScriptNotifyTimer = Timer(const Duration(milliseconds: 16), () {
      _javaScriptNotifyTimer = null;
      if (!hasListeners) return;
      notifyListeners();
    });
  }

  String? _scriptTitle;
  List<String> _lastTaskLogs = const [];
  Set<String> _scriptIds = const {};
  final _rawHistory = Queue<String>();
  int _rawHistoryChars = 0;
  Future<bool> Function(String, _Run)? _transmitOwned;
  // 内置招式独立启停，最终仍经主运行器的同一限速队列发送。
  SessionAutomation get auxiliary =>
      _auxiliary ??= createAuxiliary(dispatch: auxiliaryTransmit);
  bool get auxiliaryEnabled => _auxiliary?.enabled ?? false;

  // 独立内置任务各持有自己的启停状态，共用根运行器发送队列。
  SessionAutomation createAuxiliary({
    bool Function(String command)? dispatch,
    void Function(String)? onSent,
    void Function(String)? onFault,
    bool requireAuxiliaryReady = true,
  }) {
    late final SessionAutomation child;
    child = SessionAutomation(
      ready: requireAuxiliaryReady ? _auxiliaryReady : ready,
      onTrace: _trace,
      onFault: onFault,
      room: room,
      player: player,
      gps: gps,
      transmit: (_) => false,
    );
    child._transmitOwned = (command, run) async {
      final sent = await _send(
        command,
        run,
        dispatch: dispatch,
        beforeTransmit: () {
          if (!child.ready()) throw const _AutomationInputBlocked();
          return true;
        },
      );
      if (sent) onSent?.call(command);
      return sent;
    };
    return child;
  }

  _TriggerGeneration? _triggers;
  _Run? _robot;
  Object? _robotOwner;
  final _commandRuns = <_Run, Set<String>>{};
  final _manualCommandRuns = <_Run>{};
  final _disabledGroups = <String>{};
  final _groupRevisions = <String, int>{};
  int _commandRevision = 0;
  int get commandRevision => _commandRevision;
  bool get enabled => _triggers != null;
  bool hasActiveTrigger(String id) => _triggers?.runs.containsKey(id) ?? false;
  bool invokeTrigger(String id) {
    final generation = _triggers;
    final run = generation?.runs[id];
    if (generation == null ||
        run == null ||
        run.active != null ||
        generation.muted.contains(id)) {
      return false;
    }
    for (final rule in _rules) {
      if (rule.id != id ||
          rule.source == AutomationSource.structured ||
          rule.following.isNotEmpty ||
          !_canExecute(rule)) {
        continue;
      }
      if (generation.pendingScripts >= _queueLimit) return false;
      unawaited(_startHit(generation, rule, const [], '', run));
      return true;
    }
    return false;
  }

  bool isTriggerGroupEnabled(String group) =>
      !_disabledGroups.contains(group.trim());

  int triggerGroupRevision(String group) => _groupRevisions[group.trim()] ?? 0;

  void setTriggerGroupEnabled(String group, bool enabled) {
    final name = group.trim();
    if (enabled ? !_disabledGroups.remove(name) : !_disabledGroups.add(name)) {
      return;
    }
    _groupRevisions[name] = triggerGroupRevision(name) + 1;
    if (!enabled) cancelCommands(group: name);
    if (_triggers case final generation?) {
      for (final rule in _rules.where(
        (rule) => rule.enabled && rule.group == name,
      )) {
        if (enabled) {
          _startTrigger(generation, rule);
        } else {
          generation.runs.remove(rule.id)?.cancel();
        }
      }
    }
    _record('触发组 · ${name.isEmpty ? '未分组' : name} · ${enabled ? '开启' : '停止'}');
  }

  Map<String, String> get aliasVariables => Map.unmodifiable({
    ..._triggerData.variables,
    if (_triggers?.packages.length == 1)
      ..._triggers!.packages.values.single.variables,
    'room': room().name,
    'player': player(),
  });

  Future<bool> executeCommands(
    List<String> commands, {
    String? group,
    Iterable<String> groups = const [],
    bool cancelOnManualInput = false,
  }) async {
    final batch = List<String>.unmodifiable(commands);
    if (batch.isEmpty ||
        batch.length > 80 ||
        !batch.every(validAutomationCommand)) {
      throw const FormatException('批量执行须为 1 至 80 条有效单行指令');
    }
    final names = {
      if (group != null) group.trim(),
      ...groups.map((name) => name.trim()),
    };
    if (names.isEmpty) names.add('');
    if (!ready() ||
        names.any((name) => !isTriggerGroupEnabled(name)) ||
        _commandRuns.length >= _queueLimit) {
      return false;
    }
    final run = _Run();
    final cancelled = Completer<bool>();
    void release() => cancelled.complete(false);
    run.cleanup.add(release);
    _commandRuns[run] = Set.unmodifiable(names);
    if (cancelOnManualInput) _manualCommandRuns.add(run);
    try {
      for (final command in batch) {
        final sent = await Future.any([_send(command, run), cancelled.future]);
        if (!sent) return false;
      }
      return true;
    } catch (error) {
      if (!run.cancelled && error is! _AutomationInputBlocked) {
        _record('批量指令 · ${_error(error)}');
      }
      return false;
    } finally {
      run.cleanup.remove(release);
      if (!cancelled.isCompleted) release();
      _commandRuns.remove(run);
      _manualCommandRuns.remove(run);
    }
  }

  void cancelCommands({String? group}) {
    final name = group?.trim();
    if (name == null) _commandRevision++;
    _commandRuns.removeWhere((run, batchGroups) {
      if (name != null && !batchGroups.contains(name)) return false;
      run.cancel();
      return true;
    });
  }

  /// 取消上一笔手动别名批次，不影响 Lua、触发器或机器人。
  void cancelManualCommands() {
    for (final run in _manualCommandRuns.toList()) {
      run.cancel();
    }
  }

  bool get running => _robot != null;
  String? get activeRobotId => _robot?.planId;
  String? get activeRobotTitle => _robotTitle;
  bool get canNavigate {
    if (_fighting || running || !_auxiliaryReady()) return false;
    final task = _scriptTask;
    if (task == null) return true;
    final owner = gps?.owner();
    return owner is _TriggerRun &&
        !owner.cancelled &&
        task._triggers?.runs.containsValue(owner) == true;
  }

  Future<bool> queueMovement(
    String command,
    bool Function() valid,
    bool Function(String) write,
  ) => _send(
    command,
    _Run(),
    beforeTransmit: () => canNavigate && valid(),
    dispatch: write,
  );
  bool ownsRobot(Object owner) => identical(_robotOwner, owner);
  String robotStatus = '未运行';
  String lastCommand = '', lastReceipt = '';
  int completed = 0;
  static const _logLimit = 30;
  static const _reportLimit = 20;
  final _reports = <String, RobotReport>{};
  RobotReport robotReport(String planId) =>
      _reports[planId] ??
      const (
        running: false,
        status: '未运行',
        completed: 0,
        limit: 1,
        retryTimeout: true,
        restarts: 0,
        lastCommand: '',
        lastReceipt: '',
        logs: <String>[],
      );
  final _logs = <String>[];
  List<String> get logs => List.unmodifiable(_logs);
  int _activityCount = 0;
  int get activityCount => _activityCount;
  final _counts = <String, int>{};
  int countFor(String id) => _counts[id] ?? 0;
  final _last = <String, int>{};
  var _triggerData = AutomationData();
  final _clock = Stopwatch()..start();
  int _lastSend = -250;
  Future<void> _sendTail = Future.value();
  static const _queueLimit = 64;
  List<AutomationTrigger> _rules = [];
  _Replies? _inbox;
  List<AutomationRobotTrigger> _robotTriggers = const [];
  final _robotTriggerCounts = <String, int>{};
  final _robotTriggerLast = <String, int>{};
  Future<void> _robotTriggerTail = Future.value();
  String? _robotTriggerNext;
  bool _fighting = false;
  bool _stopRobotOnCombat = false;
  bool _robotPendingStart = false;
  String? _robotTitle;
  AutomationRoom? _combatRoom;
  static List<GameAction> _noExits() => const [];

  void _record(String content, {_Run? run, bool finished = false}) {
    final now = DateTime.now().toIso8601String().substring(11, 19);
    if (content.contains('命中') ||
        content.contains('触发') ||
        content.contains('执行')) {
      _activityCount++;
    }
    final line = '$now $content';
    _logs.insert(0, line);
    if (_logs.length > _logLimit) _logs.removeLast();
    // 共用发送队列中只有本方案的事件进入详情。停止时一并冻结最后回执。
    if (run?.planId case final id? when finished || identical(run, _robot)) {
      final prior = _reports[id];
      _reports[id] = (
        running: !finished,
        status: robotStatus,
        completed: completed,
        limit: run!.limit,
        retryTimeout: run.retryTimeout,
        restarts: run.restarts,
        lastCommand: lastCommand,
        lastReceipt: lastReceipt,
        logs: List<String>.unmodifiable([
          line,
          ...?prior?.logs.take(_logLimit - 1),
        ]),
      );
      if (_reports.length > _reportLimit) _reports.remove(_reports.keys.first);
    }
    _trace?.call(content);
    notifyListeners();
  }

  void _traceCaptures(AutomationData before, AutomationData after) {
    final trace = _trace;
    if (trace == null) return;
    for (final MapEntry(:key, :value) in after.variables.entries) {
      if (before.variables[key] != value) trace('抓取变量 · $key = $value');
    }
  }

  void pauseTriggers() {
    final run = _triggers;
    if (run == null) return;
    _triggers = null;
    run.cancel();
    _record('触发器已手动停止');
  }

  void enableTriggers(
    List<AutomationTrigger> rules, {
    Map<String, String> inputs = const {},
  }) {
    if (!rules.any((rule) => rule.enabled)) {
      throw const FormatException('请先保存并启用一条规则');
    }
    final missing = AutomationTrigger.missingDependencies(
      rules.where((rule) => rule.enabled),
    );
    if (missing.isNotEmpty) {
      throw FormatException('请先补齐脚本依赖：${missing.values.take(6).join('、')}');
    }
    for (final rule in rules.where((rule) => rule.enabled)) {
      for (final prompt in rule.scriptPrompts.entries) {
        if ((inputs[prompt.key] ?? '').trim().isEmpty) {
          throw FormatException('请填写：${prompt.value}');
        }
        final error = rule.scriptPicks[prompt.key]?.validate(
          inputs[prompt.key],
        );
        if (error != null) throw FormatException('${prompt.value}：$error');
      }
    }
    final initial = AutomationData();
    if (inputs.isNotEmpty) {
      final expected = AutomationTrigger.scriptInputs(
        rules.where((rule) => rule.enabled),
      );
      for (final entry in inputs.entries) {
        if (!expected.contains(entry.key) || entry.value.length > 2048) {
          throw FormatException('变量 ${entry.key} 超过 2048 字或含控制字符');
        }
        if (!RegExp(r'^[\w\u3400-\u9fff .|,-]{1,256}$').hasMatch(entry.value)) {
          final trusted = rules.where(
            (rule) =>
                rule.enabled &&
                rule.program != null &&
                rule.program!.operations.any(
                  (step) => step.name == entry.key && step.declaresOrder,
                ),
          );
          try {
            if (trusted.isEmpty) throw const FormatException('未声明为指令参数');
            for (final rule in trusted) {
              ScriptProgram.staticOrders(
                entry.value,
                blockedOrders: rule.blockedScriptOrders,
              );
            }
          } on FormatException {
            throw FormatException('变量 ${entry.key} 只接受安全的静态游戏指令');
          }
        }
        if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(entry.value)) {
          throw FormatException('变量 ${entry.key} 含控制字符');
        }
        initial.set(entry.key, entry.value);
      }
    }
    _rules = _checkRuleIds(rules);
    _counts.clear();
    _last.clear();
    _triggerData = AutomationData();
    _rawHistory.clear();
    _rawHistoryChars = 0;
    _startTriggerRun(inputs: initial.variables);
    _record('触发器已启用');
  }

  void updateTriggers(List<AutomationTrigger> rules, {bool library = false}) {
    if (_scriptTask != null && _scriptIds.isNotEmpty) {
      final changed = rules
          .where((item) => _scriptIds.contains(item.id))
          .toList();
      final active = _scriptTask!._rules;
      if (changed.length != active.length ||
          changed.any(
            (item) => !active.any(
              (old) =>
                  old.id == item.id &&
                  old.script == item.script &&
                  old.pattern == item.pattern &&
                  old.group == item.group,
            ),
          )) {
        stopScriptTask();
      }
    }
    _rules = _checkRuleIds(
      library ? rules.where((rule) => rule.taskKey.isEmpty).toList() : rules,
    );
    if (enabled) {
      _startTriggerRun(preserveData: true);
      _record('触发规则已更新，继续监听');
    }
  }

  List<AutomationTrigger> _checkRuleIds(List<AutomationTrigger> rules) {
    final ids = <String>{};
    for (final rule in rules) {
      if (!ids.add(rule.id)) {
        throw FormatException('重复规则编号 ${rule.id}（${rule.name}）');
      }
    }
    return List.unmodifiable(rules);
  }

  void _requireReady() {
    if (!ready()) throw const FormatException('当前连接暂时不可发送');
  }

  void stopRobot([String reason = '机器人已停止']) {
    final run = _robot;
    if (run != null) _stopRobotRun(run, reason);
  }

  void _stopRobotRun(_Run run, String reason) {
    if (!identical(_robot, run)) return;
    final inbox = _inbox;
    _robot = null;
    _robotTitle = null;
    _inbox = null;
    _robotOwner = null;
    _robotTriggers = const [];
    _robotTriggerNext = null;
    _robotPendingStart = false;
    _stopRobotOnCombat = false;
    _combatRoom = null;
    robotStatus = reason;
    inbox?.close();
    run.cancel();
    _record(reason, run: run, finished: true);
  }

  void stop([String reason = '机器人已停止']) {
    stopScriptTask();
    cancelCommands();
    pauseTriggers();
    stopRobot(reason);
    _auxiliary?.stop(reason);
  }

  void reset({bool clearLogs = false, String reason = '会话已离开，机器人已停止'}) {
    stopScriptTask();
    cancelCommands();
    _triggerData = AutomationData();
    if (enabled) _startTriggerRun();
    if (!_robotPendingStart) stopRobot(reason);
    _auxiliary?.stop('会话已离开，自动招式已停止');
    _combatRoom = null;
    _fighting = false;
    if (clearLogs) {
      _lastTaskLogs = const [];
      _scriptTaskKey = null;
      _lastScriptCommand = _lastScriptReceipt = _scriptNote = '';
      _lastScriptProgress = const {};
      _logs.clear();
      _reports.clear();
      lastCommand = '';
      lastReceipt = '';
      _counts.clear();
      if (!running) robotStatus = '未运行';
      completed = 0;
      if (_robot?.planId case final id?) {
        _reports[id] = (
          running: true,
          status: robotStatus,
          completed: 0,
          limit: _robot!.limit,
          retryTimeout: _robot!.retryTimeout,
          restarts: _robot!.restarts,
          lastCommand: '',
          lastReceipt: '',
          logs: const <String>[],
        );
      }
      notifyListeners();
    }
  }

  // 同一会话限速，等待后再确认当前连接仍可发送。
  Future<bool> _send(
    String command,
    _Run run, {
    bool Function()? beforeTransmit,
    FutureOr<bool> Function(String)? dispatch,
    Future<void>? holdUntil,
  }) {
    final sent = _sendTail.then((_) async {
      run.check();
      if (!ready()) throw const _AutomationInputBlocked();
      if (!validAutomationCommand(command)) {
        throw const FormatException('指令须为 1 至 2048 字的单行文字');
      }
      final remaining = _lastSend + 250 - _clock.elapsedMilliseconds;
      if (remaining > 0) await run.wait(remaining);
      run.check();
      if (!ready()) throw const _AutomationInputBlocked();
      if (!_transmitReady()) {
        _record('等待查询结束 · $command', run: run);
      }
      while (!_transmitReady()) {
        await run.wait(25);
        run.check();
        if (!ready()) throw const _AutomationInputBlocked();
      }
      if (beforeTransmit?.call() == false) return false;
      run.check();
      _lastSend = _clock.elapsedMilliseconds;
      final result = dispatch != null
          ? dispatch(command)
          : _transmitOwned?.call(command, run) ?? transmit(command);
      if (!await result) {
        throw FormatException('指令未能发送：$command');
      }
      run.check();
      if (dispatch == null) {
        if (!running || identical(_robot, run)) lastCommand = command;
        _record('已发送 · $command', run: run);
      }
      return true;
    });
    _sendTail = sent.then<void>((wrote) async {
      if (wrote && holdUntil != null) await holdUntil;
    }, onError: (Object _) {});
    return sent;
  }

  void receive(GameEvent event) {
    _scriptTask?.receive(event);
    final kind = event.kind;
    if (kind == EventKind.combat && event.code == 17) {
      _setCombat(false);
    } else if (kind == EventKind.combat && event.code == 16) {
      _setCombat(true);
    } else if (kind == EventKind.status) {
      final labels = visibleText(event.text)
          .split('║')
          .map((s) => s.split(RegExp(r'[:：]')).first.trim());
      if (labels.any((label) => label == '我' || label == '敌')) {
        _setCombat(true);
      } else if (labels.any(
        (label) => const {'姓名', '名字', '角色名'}.contains(label),
      )) {
        _setCombat(false);
      }
    }
    final active = enabled || running;
    if (!active && _observeEvent == null) return;
    if (kind == EventKind.room &&
        running &&
        _fighting &&
        _combatRoom?.revision != room().revision) {
      stopRobot('战斗期间位置变化，机器人已停止');
    }
    if (kind == EventKind.room || kind == EventKind.description) {
      _reply((type: _ReplyType.room, text: '', room: room(), fields: null));
    }
    final source = switch (kind) {
      EventKind.chat => AutomationSource.channel,
      EventKind.room || EventKind.description => AutomationSource.scene,
      EventKind.text ||
      EventKind.combat ||
      EventKind.notice ||
      EventKind.map => AutomationSource.text,
      EventKind.panel when const {7, 13}.contains(event.code) =>
        AutomationSource.text,
      _ => null,
    };
    if (source == null) return;
    for (final raw in event.text.replaceAll(r'$br#', '\n').split('\n')) {
      final line = visibleText(raw).trim();
      if (line.isEmpty || line.startsWith('› ')) continue;
      if (line.length > maxMessageLength || raw.length > maxMessageLength) {
        if (!active) continue;
        _triggers?.breakSequence(source);
        final message = '单行回包 ${line.length} 字符超过 $maxMessageLength，未用于自动操作';
        if (running && source == AutomationSource.text) {
          stopRobot(message);
        } else {
          _record(message);
        }
        continue;
      }
      _observeEvent?.call(source, line, rawText: raw);
      if (raw.length <= 65536) {
        _rawHistory.addLast(raw);
        _rawHistoryChars += raw.length;
        while (_rawHistory.length > 128 || _rawHistoryChars > 65536) {
          _rawHistoryChars -= _rawHistory.removeFirst().length;
        }
      }
      if (!active) continue;
      if (_scriptTask == null) unawaited(receiveJavaScript(raw, line));
      if (source == AutomationSource.text && kind != EventKind.combat) {
        if (_down.hasMatch(line)) {
          stopRobot('角色倒下，机器人已停止');
          _record('角色倒下，触发器继续监听');
        }
        if (_battle(line)) _setCombat(true);
        _reply((type: _ReplyType.text, text: line, room: null, fields: null));
      } else if (source == AutomationSource.text && event.code != 17) {
        _reply((type: _ReplyType.text, text: line, room: null, fields: null));
      }
      _queueRobotTrigger(source, line);
      _triggerLine(source, line, rawText: raw);
    }
  }

  void receivePrompt() {
    if (running) {
      _reply((type: _ReplyType.prompt, text: '>', room: null, fields: null));
    }
  }

  void receiveStructured(String topic, Map<String, Object?> values) {
    _scriptTask?.receiveStructured(topic, values);
    if (!validAutomationEventTopic(topic)) return;
    _observeEvent?.call(AutomationSource.structured, topic, fields: values);
    final reply = _inbox?.eventTopic == topic;
    final fields = automationEventFields(topic, values);
    _queueRobotTrigger(AutomationSource.structured, topic, fields: fields);
    if (!reply && !enabled) return;
    if (reply) {
      _reply((
        type: _ReplyType.structured,
        text: topic,
        room: null,
        fields: fields,
      ));
    }
    _triggerLine(AutomationSource.structured, topic, fields: fields);
    final generation = _triggers;
    if (generation != null) {
      for (final runtime in generation.javascript.values.toList()) {
        unawaited(
          runtime.gmcp(topic, values).catchError((Object error) {
            _record('JavaScript结构消息 · ${SessionAutomation._error(error)}');
          }),
        );
      }
    }
  }

  void receiveCombatState(bool fighting) => _setCombat(fighting);

  static final _down = RegExp(r'你(?:已经死了|死了|陷入了昏迷|眼前一黑|昏了过去)');
  static bool _battle(String line) {
    if (line.contains('你现在正在战斗') || line.contains('开始攻击你')) return true;
    final start = line.indexOf('你对着');
    return start >= 0 &&
        start + 4 <= line.length &&
        (line.indexOf('攻击', start + 4) >= 0 ||
            line.indexOf('扑去', start + 4) >= 0);
  }

  void _setCombat(bool fighting) {
    if (_fighting == fighting) return;
    _fighting = fighting;
    _observeEvent?.call(
      AutomationSource.structured,
      combatEventTopic,
      fields: {'fighting': fighting},
    );
    if (fighting && running) {
      if (_stopRobotOnCombat) {
        stopRobot('再次遇袭，机器人已停止');
        return;
      }
      _combatRoom = room();
      robotStatus = '遇到战斗，暂停等候脱战';
      _record(robotStatus, run: _robot);
    }
    _reply((type: _ReplyType.combat, text: '', room: null, fields: null));
  }

  void _reply(_Reply event) {
    if (_inbox?.push(event) == false) stopRobot('回包过多，机器人已停止');
  }

  static String _error(Object error) => switch (error) {
    _AutomationInputBlocked() => '当前暂时不可发送',
    FormatException(:final message) => message,
    TimeoutException() => '正则匹配超时',
    _ => '执行失败',
  };

  @override
  void dispose() {
    _scriptRestart?.cancel();
    _javaScriptNotifyTimer?.cancel();
    _javaScriptNotifyTimer = null;
    _scriptTask?.dispose();
    _scriptTask = null;
    cancelCommands();
    _auxiliary?.dispose();
    final triggers = _triggers;
    _triggers = null;
    triggers?.cancel();
    _robot?.cancel();
    _robotOwner = null;
    _inbox?.close();
    super.dispose();
  }
}
