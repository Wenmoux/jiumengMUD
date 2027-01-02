// [INPUT]: 触发规则、可见和带色原行、结构化事件、会话数据与发送队列。
// [OUTPUT]: 按代次串行匹配、触发时原文快照、语言宿主调用、异步续行、调时和取消。
// [POS]: SessionAutomation 的触发器执行分支。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

const _sequenceLineLimit = 32;
const _sequenceWindowMs = 5000;
const _sequenceTextLimit = 8192;

typedef _ScriptContext = ({Map<String, String> fields, List<String>? history});

typedef TriggerPreview = ({
  List<({int number, String text})> hits,
  List<String?> captures,
  List<String>? steps,
});

extension AutomationTriggerExecution on SessionAutomation {
  void _startTriggerRun({
    Map<String, String> inputs = const {},
    bool preserveData = false,
  }) {
    final previous = preserveData ? _triggers : null;
    _triggers?.cancel();
    final generation = _triggers = _TriggerGeneration(_rules);
    final packages = <String, List<AutomationTrigger>>{};
    for (final rule in _rules.where(
      (rule) => rule.enabled && rule.program != null,
    )) {
      (packages[rule.scriptScope] ??= []).add(rule);
      if (rule.scriptDormant) generation.muted.add(rule.id);
    }
    for (final entry in packages.entries) {
      final data = entry.key.isEmpty
          ? _triggerData
          : (generation.packages[entry.key] =
                previous?.packages[entry.key]?.copy() ?? AutomationData());
      for (final key in AutomationTrigger.scriptInputs(entry.value)) {
        if (inputs[key] case final value?) {
          data.set(key, value);
        }
      }
      for (final rule in entry.value) {
        for (final step in rule.program!.operations.where(
          (step) => step.op == ScriptOp.variableOrder,
        )) {
          final defaults = {
            for (final branch in rule.program!.operations)
              if (branch.op == ScriptOp.branch &&
                  branch.value == '%null(@${step.name})')
                for (final assignment in branch.yes)
                  if (assignment.op == ScriptOp.set &&
                      assignment.name == step.name &&
                      assignment.declaresOrder)
                    assignment.value,
          };
          final value = data.variables[step.name];
          if (defaults.length == 1 && value != null) {
            try {
              final expected = ScriptProgram.staticOrders(
                defaults.single,
                blockedOrders: rule.blockedScriptOrders,
              );
              final actual = ScriptProgram.staticOrders(
                value,
                blockedOrders: rule.blockedScriptOrders,
              );
              if (expected.join('\n') == actual.join('\n')) {
                (generation.orders[entry.key] ??= {}).add(step.name);
              }
            } on FormatException {
              // 初值必须匹配原包唯一的静态默认声明。
            }
          }
        }
      }
    }
    for (final rule in _rules) {
      if (rule.enabled && isTriggerGroupEnabled(rule.group)) {
        _startTrigger(generation, rule);
      }
    }
  }

  void _startTrigger(_TriggerGeneration generation, AutomationTrigger rule) {
    final run = generation.runs[rule.id] = _TriggerRun();
    if (rule.intervalMs == 0 || generation.muted.contains(rule.id)) return;
    run.cleanup.add(run.cancelTimer);
    _scheduleTimer(generation, rule, run);
  }

  void _scheduleTimer(
    _TriggerGeneration generation,
    AutomationTrigger rule,
    _TriggerRun run, {
    bool keepElapsed = false,
  }) {
    run.cancelTimer();
    if (generation.timersClosed ||
        run.cancelled ||
        generation.muted.contains(rule.id) ||
        rule.maxTimes > 0 && countFor(rule.id) >= rule.maxTimes) {
      return;
    }
    final interval = generation.intervals[rule.id] ?? rule.intervalMs;
    final now = _clock.elapsedMilliseconds;
    // #ts 只改变间隔；#tz、重新开启与下一轮均从零开始计时。
    if (!keepElapsed) run.startedAt = now;
    final delay = interval - (now - run.startedAt);
    run.interval = Timer(Duration(milliseconds: delay < 0 ? 0 : delay), () {
      if (!identical(_triggers, generation) ||
          !identical(generation.runs[rule.id], run) ||
          generation.timersClosed ||
          run.cancelled ||
          generation.muted.contains(rule.id)) {
        return;
      }
      if (run.active == null) {
        unawaited(_startHit(generation, rule, const [], '', run));
      }
      _scheduleTimer(generation, rule, run);
    });
  }

  Future<void> finishTriggerInput() async {
    final generation = _triggers;
    if (generation == null) return;
    generation.timersClosed = true;
    generation.cancelCountdowns();
    for (final run in generation.runs.values) {
      run.cancelTimer();
    }
    while (identical(generation, _triggers)) {
      final tail = generation.matchTail;
      await tail;
      await Future.wait([
        for (final run in generation.runs.values) ?run.active,
      ]);
      if (identical(tail, generation.matchTail)) {
        break;
      }
    }
  }

  void _triggerLine(
    AutomationSource source,
    String line, {
    Map<String, String> fields = const {},
    String? rawText,
    String? localScope,
    Set<String> chain = const {},
  }) {
    final generation = _triggers;
    if (generation == null || !ready()) return;
    final stream = generation.stream(source);
    final position = (
      index: ++stream.index,
      epoch: stream.epoch,
      time: _clock.elapsedMilliseconds,
    );
    final candidates = [
      for (final rule in generation.bySource[source]!)
        if (localScope == null ||
            (rule.scriptScope == localScope &&
                rule.program != null &&
                !chain.contains(rule.id)))
          if (generation.runs[rule.id] case final run?
              when rule.following.isNotEmpty || rule.mayMatch(line))
            (rule: rule, run: run),
    ];
    if (candidates.isEmpty) return;
    final size = fields.values.fold(
      line.length + (rawText?.length ?? 0),
      (sum, value) => sum + value.length,
    );
    if (generation.pending >= SessionAutomation._queueLimit ||
        generation.pendingChars + size > maxMessageLength) {
      stream.epoch++;
      if (++generation.dropped == 1) {
        _record('触发回包过多，跳过超额消息并继续监听');
      }
      return;
    }
    // 队列共享原文字符串。入队时冻结行序，稍后执行的脚本也只读到触发当时。
    final history =
        rawText != null && candidates.any((item) => item.rule.program != null)
        ? List<String>.unmodifiable(_rawHistory)
        : null;
    generation.pending++;
    generation.pendingChars += size;
    generation.matchTail = generation.matchTail.then((_) async {
      if (!identical(_triggers, generation)) return;
      Future<void> dispatch(
        AutomationTrigger rule,
        _TriggerRun run,
        List<String?> groups,
      ) async {
        if (run.cancelled || generation.muted.contains(rule.id)) return;
        try {
          await _startHit(
            generation,
            rule,
            groups,
            line,
            run,
            fields: fields,
            rawText: rawText,
            history: history,
            chain: chain,
          );
        } catch (error) {
          if (!run.cancelled) _triggerFault(rule, error);
        }
      }

      try {
        for (var i = 0; i < candidates.length; i++) {
          final (:rule, :run) = candidates[i];
          if (run.cancelled || generation.muted.contains(rule.id)) continue;
          if (!_canExecute(rule)) {
            run.progress.remove(source);
            continue;
          }
          if (rule.staticRegex != null) {
            final start = i;
            final patterns = <RegExp>[rule.staticRegex!];
            for (var j = i + 1; j < candidates.length; j++) {
              final next = candidates[j];
              final pattern = next.rule.staticRegex;
              if (pattern == null ||
                  next.run.cancelled ||
                  generation.muted.contains(next.rule.id) ||
                  !_canExecute(next.rule)) {
                break;
              }
              patterns.add(pattern);
            }
            final hits = generation.regex.matches(
              patterns,
              line,
              onError: (index, error) {
                final current = candidates[start + index];
                if (!current.run.cancelled &&
                    !generation.muted.contains(current.rule.id)) {
                  _triggerFault(current.rule, error, matching: true);
                }
              },
            );
            await for (final hit in hits) {
              final current = candidates[start + hit.index];
              await dispatch(current.rule, current.run, hit.groups);
            }
            i += patterns.length - 1;
            continue;
          }
          try {
            final groups = await _matchTrigger(
              rule,
              source,
              line,
              position,
              run,
              generation.packages[rule.scriptScope]?.variables ??
                  _triggerData.variables,
              worker: generation.regex,
            );
            if (groups != null) {
              await dispatch(rule, run, groups);
            }
          } catch (error) {
            if (!run.cancelled) _triggerFault(rule, error, matching: true);
          }
        }
      } finally {
        generation.pending--;
        generation.pendingChars -= size;
        if (identical(_triggers, generation) &&
            generation.pending == 0 &&
            generation.dropped > 0) {
          final lost = generation.dropped;
          generation.dropped = 0;
          _record('积压已排空，丢弃 $lost 条超额回包');
        }
      }
    });
  }

  bool _canExecute(AutomationTrigger rule) =>
      ready() &&
      (rule.maxTimes == 0 || countFor(rule.id) < rule.maxTimes) &&
      _clock.elapsedMilliseconds - (_last[rule.id] ?? -3600000) >=
          rule.cooldownMs;

  void _triggerFault(
    AutomationTrigger rule,
    Object error, {
    bool matching = false,
  }) {
    final label = matching ? '${rule.name}匹配' : rule.name;
    final message = '$label：${SessionAutomation._error(error)}';
    _record(matching ? '$message，继续监听' : '$message，跳过本次并继续监听');
    _fault?.call(message);
  }

  Future<T> _withData<T>(
    _TriggerGeneration generation,
    _Run run,
    FutureOr<T> Function() action,
  ) {
    final result = generation.dataTail.then((_) {
      run.check();
      return action();
    });
    generation.dataTail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _startHit(
    _TriggerGeneration generation,
    AutomationTrigger rule,
    List<String?> groups,
    String line,
    _TriggerRun run, {
    Map<String, String> fields = const {},
    String? rawText,
    List<String>? history,
    Set<String> chain = const {},
  }) async {
    if (run.cancelled || !_canExecute(rule)) return;
    if (generation.pendingScripts >= SessionAutomation._queueLimit) {
      if (++generation.droppedScripts == 1) {
        _record(
          '${rule.name}：待执行脚本已达 ${SessionAutomation._queueLimit} 条，本次命中未入队',
        );
      }
      return;
    }
    generation.pendingScripts++;
    final context = {
      'line': line,
      'room': room().name,
      'player': player(),
      ...fields,
      'rawline': rawText ?? line,
    };
    final bound =
        _withData<AutomationData?>(generation, run, () async {
          if (!_canExecute(rule)) return null;
          if (rule.intervalMs > 0 &&
              rule.program != null &&
              _finishScriptTask != null &&
              !_timerReady(generation, rule)) {
            return null;
          }
          if (rule.captures.isNotEmpty) {
            final draft = _triggerData.copy();
            await _capture(rule, context, draft, run);
            run.check();
            if (!ready()) throw const _AutomationInputBlocked();
            _traceCaptures(_triggerData, draft);
            _triggerData = draft;
          }
          _counts[rule.id] = countFor(rule.id) + 1;
          _last[rule.id] = _clock.elapsedMilliseconds;
          return _triggerData;
        }).then<AutomationData?>(
          (data) => data,
          onError: (Object error) {
            if (!run.cancelled) _triggerFault(rule, error);
            return null;
          },
        );
    final prior = run.active;
    late final Future<void> finished;
    finished = () async {
      try {
        final data = await (prior == null
            ? bound
            : bound.whenComplete(() => prior));
        if (data == null) return;
        run.check();
        if (line.isNotEmpty && !running && chain.isEmpty) {
          lastReceipt = line.length > 160 ? line.substring(0, 160) : line;
        }
        _record('触发命中 · ${rule.name}');
        await _script(
          rule,
          groups,
          (fields: context, history: history),
          data,
          generation: generation,
          run: run,
          chain: chain,
        );
        if (!run.cancelled) {
          _refreshCursorTimers(generation, rule);
          if (run.cancelled) return;
          _record('触发 · ${rule.name}');
          _onScriptStep?.call();
        }
      } catch (error) {
        if (!run.cancelled && !(error is ScriptMissingValue && !rule.manual)) {
          _triggerFault(rule, error);
        }
      } finally {
        generation.pendingScripts--;
        if (identical(run.active, finished)) run.active = null;
        if (identical(_triggers, generation) &&
            generation.pendingScripts == 0 &&
            generation.droppedScripts > 0) {
          final lost = generation.droppedScripts;
          generation.droppedScripts = 0;
          _record('脚本积压已排空，$lost 次命中未入队');
        }
      }
    }();
    run.active = finished;
    await bound;
    // 同一行的下一条动态规则读取本次已提交的变量，不等待脚本延时或发令。
    await generation.dataTail;
  }

  Future<List<String>> _script(
    AutomationTrigger rule,
    List<String?> groups,
    _ScriptContext input,
    AutomationData data, {
    _TriggerGeneration? generation,
    _Run? run,
    ScriptStep? expiry,
    Set<String> chain = const {},
  }) async {
    final previews = <String, ScriptLuaRuntime>{};
    try {
      return await _scriptBody(
        rule,
        groups,
        input,
        data,
        generation: generation,
        run: run,
        expiry: expiry,
        chain: chain,
        previewLua: previews,
      );
    } finally {
      for (final runtime in previews.values) {
        runtime.close();
      }
    }
  }

  Future<List<String>> _scriptBody(
    AutomationTrigger rule,
    List<String?> groups,
    _ScriptContext input,
    AutomationData data, {
    _TriggerGeneration? generation,
    _Run? run,
    ScriptStep? expiry,
    Set<String> chain = const {},
    required Map<String, ScriptLuaRuntime> previewLua,
  }) async {
    final context = input.fields;
    final out = <String>[];
    if (rule.program case final program?) {
      void report(String message) {
        if (run == null) {
          out.add(message);
        } else {
          _trace?.call(message);
        }
      }

      final scope = rule.scriptScope;
      final current = generation ?? _triggers;
      final variables = {...(current?.packages[scope] ?? data).variables};
      final allowed = {...?current?.orders[scope]};
      final luaValues = <String, String>{};
      if (rule.intervalMs > 0) {
        program.checkVariableOrders(
          variables,
          allowed,
          rule.blockedScriptOrders,
        );
      }
      final execution = (expiry == null ? program : program.onExpiry(expiry))
          .evaluate(
            variables,
            groups,
            context['line']!,
            allowedVariables: allowed,
            blockedOrders: rule.blockedScriptOrders,
            // Only a manually started flow owns a resumable variable wait.
            // Receipt rules are event handlers: a missing optional state
            // variable must skip this hit instead of holding the whole task.
            waitForVariables: run != null && rule.manual,
            legacyValues: rule.legacyValues,
            rawLine: context['rawline'],
            luaValues: luaValues,
            rawHistory: input.history ?? const [],
          )
          .iterator;
      ScriptStep? advance() {
        final draft = run == null
            ? data
            : (generation!.packages[scope] ?? _triggerData).copy();
        if (generation != null) {
          allowed
            ..clear()
            ..addAll(generation.orders[scope] ?? const <String>{});
        }
        variables
          ..clear()
          ..addAll(draft.variables);
        ScriptStep? next;
        while (execution.moveNext()) {
          final action = execution.current;
          if (action.op == ScriptOp.set) {
            draft.set(action.name, action.value);
            if (action.literalOrder) {
              allowed.add(action.name);
            } else {
              allowed.remove(action.name);
            }
            variables[action.name] = action.value;
            report('变量 ${action.name} = ${action.value}');
          } else if (action.op == ScriptOp.clear) {
            for (final key
                in variables.keys
                    .where(
                      (key) =>
                          key == action.name ||
                          key.startsWith('${action.name}.'),
                    )
                    .toList()) {
              draft.clearVariable(key);
              allowed.remove(key);
              variables.remove(key);
            }
            report('清空 ${action.name}');
          } else {
            next = action;
            break;
          }
        }
        if (generation != null) {
          generation.orders[scope] = {...allowed};
          if (scope.isEmpty) {
            _triggerData = draft;
          } else {
            generation.packages[scope] = draft;
          }
        }
        return next;
      }

      while (true) {
        final action = run == null
            ? advance()
            : await _withData(generation!, run, advance);
        run?.check();
        if (action == null) break;
        if ((action.op != ScriptOp.wait || action.name.isEmpty) &&
            _scriptNote.startsWith('等待变量 · ')) {
          _scriptNote = '';
        }
        switch (action.op) {
          case ScriptOp.javascript:
            if (generation == null || run == null) {
              throw const FormatException('JavaScript只能在正式运行中启动');
            }
            await _executeJavaScript(rule, run, generation);
          case ScriptOp.luaCall:
            await _executeLua(
              rule,
              action,
              groups,
              input,
              data,
              variables,
              luaValues,
              generation: generation,
              run: run,
              out: out,
              previewLua: previewLua,
            );
          case ScriptOp.countdown:
            report('倒计时 ${action.name} · ${action.value} 毫秒');
            if (generation != null && run != null) {
              _scheduleCountdown(rule, action, generation, groups, input);
            }
          case ScriptOp.timerInterval:
          case ScriptOp.timerReset:
            final adjust = action.op == ScriptOp.timerInterval;
            if (generation != null) {
              final timers = rule
                  .targets(action, _rules.where((entry) => entry.enabled))
                  .toList();
              if (timers.isEmpty) {
                throw FormatException('未找到计时器：${action.name}');
              }
              for (final timer in timers) {
                if (adjust) {
                  generation.intervals[timer.id] = int.parse(action.value);
                }
                final current = generation.runs[timer.id];
                if (current != null && !generation.muted.contains(timer.id)) {
                  _scheduleTimer(
                    generation,
                    timer,
                    current,
                    keepElapsed: adjust,
                  );
                }
              }
            }
            final name = action.name.endsWith('::')
                ? '${action.name}空编号'
                : action.name;
            report(adjust ? '设置计时 $name 为 ${action.value} 毫秒' : '重置计时 $name');
          case ScriptOp.toggle:
            final timer = action.value.startsWith('ti');
            final enable = action.value.contains('+');
            final target = action.name;
            if (generation != null) {
              final targets = rule
                  .targets(action, _rules.where((entry) => entry.enabled))
                  .toList();
              if (enable && targets.isEmpty) {
                throw FormatException('请先启用依赖组：$target');
              }
              for (final entry in targets) {
                if (enable) {
                  if (generation.muted.remove(entry.id) &&
                      isTriggerGroupEnabled(entry.group)) {
                    final old = generation.runs.remove(entry.id);
                    if (!identical(old, run)) old?.cancel();
                    _startTrigger(generation, entry);
                  }
                } else if (generation.muted.add(entry.id)) {
                  final pending = generation.runs[entry.id];
                  if (!identical(pending, run)) {
                    generation.runs.remove(entry.id)?.cancel();
                  } else {
                    pending?.cancelTimer();
                  }
                }
              }
            }
            report('${enable ? '开启' : '暂停'}${timer ? '计时' : '触发'} $target');
          case ScriptOp.finish:
            if (run == null) {
              out.add(action.value.isEmpty ? '结束任务' : '结束任务：${action.value}');
            } else if (_finishScriptTask != null) {
              _scriptNote = action.value.isNotEmpty
                  ? action.value
                  : switch (action.name) {
                      'complete' => '本轮完成',
                      'timeout' => '回执超时',
                      _ => '原流程已要求结束，任务已停止',
                    };
              _record(_scriptNote);
              _finishScriptTask?.call(action.name);
            } else {
              _record('本段已结束');
            }
            return out;
          case ScriptOp.stop:
            report('停止本段');
            return out;
          case ScriptOp.note:
            if (run == null) {
              out.add(action.value);
            } else {
              _scriptNote = action.value;
              _record(action.value);
              if (generation != null &&
                  action.value.trim().isNotEmpty &&
                  chain.length < 8 &&
                  const {'echo', 'sh', 'show'}.contains(action.name)) {
                _triggerLine(
                  AutomationSource.text,
                  action.value.trim(),
                  localScope: scope,
                  chain: {...chain, rule.id},
                );
              }
            }
          case ScriptOp.wait:
            if (run != null && action.name.isNotEmpty) {
              final note = '等待变量 · ${action.name}';
              if (_scriptNote != note) {
                _scriptNote = note;
                _record(note);
              }
            }
            report('等待 ${action.value} 毫秒');
            if (run != null) await run.wait(int.parse(action.value));
          case ScriptOp.send:
            if (run == null) {
              out.add('发送 ${action.value}');
            } else {
              final order = _boundStartOrder(generation!, rule, action.value);
              if (!rule.manual && _onScriptContinuation?.call(order) == true) {
                return out;
              }
              await _send(order, run);
            }
          default:
            throw const FormatException('未知脚本步骤');
        }
      }
      return out;
    }
    for (final step in rule.instructions) {
      run?.check();
      if (step.action == ScriptAction.stop) {
        const action = '停止本段';
        if (run == null) {
          out.add(action);
        } else {
          _trace?.call(action);
        }
        break;
      }
      if (step.action == ScriptAction.wait) {
        final action = '等待 ${step.ms} 毫秒';
        if (run == null) {
          out.add(action);
        } else {
          _trace?.call(action);
          await run.wait(step.ms);
        }
        continue;
      }
      final value = rule.source == AutomationSource.structured
          ? data.expandEvent(step.value, groups, context)
          : data.expand(step.value, groups, context);
      if (step.action == ScriptAction.set) {
        if (run == null) {
          data.set(step.name, value);
          out.add('变量 ${step.name} = $value');
        } else {
          await _withData(generation!, run, () {
            _triggerData = _triggerData.copy()..set(step.name, value);
            _trace?.call('变量 ${step.name} = $value');
          });
        }
        context[step.name] = value;
      } else if (run == null) {
        if (!validAutomationCommand(value)) {
          throw const FormatException('展开后的指令不是有效单行文字');
        }
        out.add('发送 $value');
      } else {
        await _send(value, run);
      }
    }
    return out;
  }

  Future<void> _capture(
    AutomationTrigger rule,
    Map<String, String> context,
    AutomationData data,
    _Run? run,
  ) async {
    for (final capture in rule.captures) {
      if (capture.structured) {
        capture.applyStructured(data, context);
      } else {
        await capture.apply(data, context['line']!, context, check: run?.check);
      }
      run?.check();
    }
  }
}
