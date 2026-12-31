// [INPUT]: 启程参数、阶段方案、房间代次、文字与结构化回包、目录及战斗状态。
// [OUTPUT]: 单次启程路线与阶段循环分开执行，校验回执与场景，分派路线任务。
// [POS]: 只解释方案；先登记回包，采集与重试不提交半成品数据。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

extension AutomationRobotRun on SessionAutomation {
  Future<void> startRobot(
    AutomationRobot plan,
    int limit, {
    Object? owner,
    bool? retryOnTimeout,
  }) async {
    if (limit < 0 || limit > 10000) {
      throw const FormatException('运行次数须为 0 至 10000');
    }
    if (owner != null && running) {
      throw const FormatException('已有机器人运行，请先在自动化面板停止。');
    }
    plan = plan.withInputs(const {});
    if (plan.route != null && (!supportsPrompt || !ready())) {
      throw const FormatException('路线任务需在线启程并支持提示符');
    }
    if (activeScriptTitle != null) throw const FormatException('请先停止正在运行的脚本任务');
    stopRobot();
    if (running) return;
    _reports.remove(plan.id);
    final run = _robot = _Run(
      planId: plan.id,
      limit: limit,
      retryTimeout: retryOnTimeout ?? limit == 0,
    );
    _robotTitle = plan.name;
    _robotOwner = owner;
    _robotTriggers = plan.triggers
        .where((trigger) => trigger.enabled)
        .toList(growable: false);
    _robotTriggerCounts.clear();
    _robotTriggerLast.clear();
    _robotTriggerNext = null;
    _stopRobotOnCombat = plan.stopOnCombat;
    lastCommand = '';
    lastReceipt = '';
    completed = 0;
    if (!ready()) {
      _robotPendingStart = true;
      robotStatus = '已启用，等待连接';
      _record(robotStatus, run: run);
      unawaited(_startRobotWhenConnected(plan, limit, run));
      return;
    }
    await _launchRobot(plan, limit, run);
  }

  Future<void> _startRobotWhenConnected(
    AutomationRobot plan,
    int limit,
    _Run run,
  ) async {
    try {
      while (!ready()) {
        await run.wait(250);
      }
      run.check();
      _robotPendingStart = false;
      await _launchRobot(plan, limit, run);
    } catch (error) {
      if (!run.cancelled) _stopRobotRun(run, SessionAutomation._error(error));
    }
  }

  Future<void> _launchRobot(AutomationRobot plan, int limit, _Run run) async {
    run.check();
    final initial = room();
    robotStatus = '核对启程位置';
    _record(robotStatus, run: run);
    try {
      if (plan.approaches.isEmpty &&
          (plan.startRoom.isNotEmpty &&
                  !await _matches(plan.startRoom, initial.name) ||
              plan.startDescription.isNotEmpty &&
                  !await _matches(
                    plan.startDescription,
                    initial.description,
                  ))) {
        throw const FormatException('起点不符，请到指定房间观察后再启程');
      }
      run.check();
      _requireReady();
      if (initial.revision != room().revision) {
        throw const FormatException('核对起点时位置变化，请重新启程');
      }
      if (_fighting) _combatRoom = initial;
    } catch (error) {
      if (!run.cancelled) _stopRobotRun(run, SessionAutomation._error(error));
      rethrow;
    }
    if (limit > 0) {
      final timeout = Timer(
        const Duration(hours: 4),
        () => _stopRobotRun(run, '运行已达四小时，请重新确认'),
      );
      run.cleanup.add(timeout.cancel);
    }
    unawaited(_runRobot(plan, limit, run));
  }

  Future<({String next, bool succeeded, AutomationData data})> _runStage(
    AutomationRobot plan,
    AutomationStage step,
    AutomationData data,
    Map<String, String> fields,
    _Run run,
    AutomationSources itemOrigin,
  ) async {
    if (_robotTriggerNext case final interrupted?) {
      _robotTriggerNext = null;
      return (next: interrupted, succeeded: true, data: data);
    }
    var retries = 0;
    while (true) {
      if (!step.duringCombat) await _awaitPeace(plan, run);
      run.check();
      robotStatus = step.label;
      _record('阶段 · ${step.label}', run: run);
      final attempt = step.captures.isEmpty && step.clear.isEmpty
          ? data
          : data.copy();
      for (final name in step.clear) {
        attempt.clearTable(name);
      }
      final catalogCaptures = step.captures
          .where((capture) => capture.catalog)
          .toList();
      for (final capture in catalogCaptures) {
        if (capture.table.isNotEmpty) attempt.clearTable(capture.table);
        for (final name in capture.set.keys) {
          attempt.clearVariable(name);
        }
      }
      void checkItem() {
        if (!itemOrigin.current()) {
          throw const FormatException('遍历对象的目录来源已刷新或失效，未使用旧候选');
        }
      }

      checkItem();
      Map<String, String> context() => {
        'room': room().name,
        'player': player(),
        ...fields,
      };
      Future<bool> matches(String template, String text) async {
        if (template.isEmpty) return false;
        final resolved = attempt.resolve(template, context(), pattern: true);
        final hit = await _matches(resolved.value, text);
        run.check();
        if (!resolved.origin.current()) {
          throw const FormatException('回执依赖的目录来源已刷新或失效');
        }
        return hit;
      }

      final resolved = attempt.resolve(step.command, context());
      final confirmation = attempt.resolve(
        step.confirm,
        context(),
        pattern: true,
      );
      final command = resolved.value;
      if (step.query && beginQuery == null) {
        throw const FormatException('当前连接未提供完整目录查询，未发送命令');
      }
      if (step.prompt && !supportsPrompt) {
        throw const FormatException('当前协议未提供结束提示符，未发送命令');
      }
      var revision = room().revision;
      final originRoom = room();
      _Replies? inbox;
      Iterator<String>? document;
      bool Function()? queryCurrent;
      void Function()? releaseReceipt;
      Iterable<bool Function()> captureSources() => [
        ...itemOrigin.checks,
        ...resolved.origin.checks,
        ...confirmation.origin.checks,
        ?queryCurrent,
      ];
      var retry = false, succeeded = false, acknowledged = false;
      var eventAcknowledged = false, roomAcknowledged = false;
      var pendingRetry = false;
      var waitingForFinish = false;
      String? branchAfterReceipt;
      String? next;
      final hold = step.prompt || step.move || step.event != null
          ? Completer<void>()
          : null;
      void releaseHold() {
        if (hold != null && !hold.isCompleted) hold.complete();
      }

      if (hold != null) run.cleanup.add(releaseHold);
      void finishEventIfReady() {
        if (!eventAcknowledged || (step.room.isNotEmpty && !roomAcknowledged)) {
          return;
        }
        acknowledged = true;
        if (step.settleMs == 0) {
          succeeded = true;
          next = step.next;
        }
      }

      void finishReceipt() {
        if (pendingRetry) {
          retry = true;
        } else if (branchAfterReceipt != null) {
          next = branchAfterReceipt;
        } else if (acknowledged && (!step.combatEnd || !_fighting)) {
          next = step.next;
          succeeded = true;
        } else {
          throw FormatException(
            step.query ? '完整回包未匹配阶段回执，未提交抓取结果' : '提示符已返回，但阶段要求的回执未确认',
          );
        }
      }

      try {
        final sent = await _send(
          command,
          run,
          holdUntil: hold?.future,
          beforeTransmit: () {
            if (_combatRoom != null && !step.duringCombat) return false;
            if (run.catalogScene != null &&
                run.catalogScene != room().revision) {
              throw const FormatException('目录来源场景已变化，未发送旧候选命令');
            }
            checkItem();
            if (step.move &&
                !exits().any(
                  (exit) => exit.command == command || exit.key == command,
                )) {
              throw const FormatException('移动指令不属于当前场景返回的出口，未发送');
            }
            if (!resolved.origin.current()) {
              throw const FormatException('指令参数的目录来源已刷新或失效，未发送旧命令');
            }
            if (!confirmation.origin.current()) {
              throw const FormatException('确认条件的目录来源已刷新或失效，未发送旧命令');
            }
            revision = room().revision;
            if (!step.query) {
              inbox = _inbox = _Replies(eventTopic: step.event?.topic);
            }
            return true;
          },
          dispatch: !step.query
              ? null
              : (order) async {
                  final query = beginQuery!(
                    order,
                    step.timeoutMs,
                    confirmation: confirmation.value,
                    onReceipt: (text) {
                      run.check();
                      lastReceipt = text.length > 160
                          ? text.substring(0, 160)
                          : text;
                      _record('问询 · $lastReceipt', run: run);
                      run.check();
                      checkItem();
                      if (!resolved.origin.current() ||
                          !confirmation.origin.current()) {
                        throw const FormatException('确认所依赖的目录来源已刷新或失效，未答复确认');
                      }
                    },
                  );
                  if (step.captures.isEmpty) releaseReceipt = query.cancel;
                  run.cleanup.add(query.cancel);
                  lastCommand = order;
                  _record('查询已发送 · $order', run: run);
                  try {
                    final snapshot = await query.reply;
                    run.check();
                    if (step.captures.isNotEmpty) run.retainQuery(order, query);
                    if (!query.current()) {
                      throw const FormatException('完整目录已失效，未提交抓取结果');
                    }
                    run.catalogScene = revision;
                    queryCurrent = query.current;
                    checkItem();
                    if (catalogCaptures.isNotEmpty) {
                      if (!snapshot.entries.any((entry) => entry.id != null) &&
                          (step.empty.isEmpty ||
                              !await matches(
                                step.empty,
                                visibleText(snapshot.raw).trim(),
                              ))) {
                        throw const FormatException(
                          '完整目录没有可识别的编号候选，保留原文，未猜测对象',
                        );
                      }
                      run.check();
                      if (!query.current()) {
                        throw const FormatException('完整目录已失效，未提交空表');
                      }
                      for (final capture in catalogCaptures) {
                        if (capture.table.isNotEmpty) {
                          attempt.bindTable(capture.table, captureSources());
                        }
                      }
                      for (final entry in snapshot.entries) {
                        for (final capture in catalogCaptures) {
                          capture.applyEntry(
                            attempt,
                            entry,
                            context(),
                            sources: captureSources(),
                          );
                        }
                      }
                    }
                    document = visibleText(snapshot.raw).split('\n').iterator;
                    _record('完整回包 · $order', run: run);
                    return true;
                  } finally {
                    run.cleanup.remove(query.cancel);
                  }
                },
        );
        if (!sent) continue;
        final ends = _clock.elapsedMilliseconds + step.timeoutMs;
        while ((_combatRoom == null || step.duringCombat) &&
            next == null &&
            !retry) {
          run.check();
          if (step.query && room().revision != revision) {
            throw const FormatException('完整目录处理时位置变化，未提交抓取结果');
          }
          final remaining = ends - _clock.elapsedMilliseconds;
          final collecting = acknowledged && step.settleMs > 0;
          final _Reply? reply;
          if (document case final rows?) {
            if (!rows.moveNext()) {
              finishReceipt();
              break;
            }
            if (remaining <= 0) throw const AutomationReplyTimeout('完整回包处理超时');
            reply = (
              type: _ReplyType.text,
              text: rows.current.trim(),
              room: null,
              fields: null,
            );
          } else {
            reply = await inbox!.takeOrNull(
              collecting && remaining > step.settleMs
                  ? step.settleMs
                  : remaining,
            );
          }
          run.check();
          if (reply == null) {
            if (!collecting || _clock.elapsedMilliseconds >= ends) {
              throw const AutomationReplyTimeout();
            }
            // 静默窗口结束时仍要提交挂起的重试或分支。迟到的拒绝回执
            // 已经进入本阶段收包，不能被当成成功阶段的尾部而丢弃。
            finishReceipt();
            break;
          }
          if (reply.type == _ReplyType.robotTrigger) {
            if (_robotTriggerNext case final interrupted?) {
              _robotTriggerNext = null;
              next = interrupted;
              succeeded = true;
              break;
            }
            continue;
          }
          if (_combatRoom != null && !step.duringCombat) break;
          if (reply.type == _ReplyType.combat) {
            if (step.combatEnd && !_fighting) {
              _combatRoom = null;
              acknowledged = true;
              lastReceipt = '战斗结束回执';
              _record('回执 · $lastReceipt', run: run);
            }
            if (next != null) break;
            continue;
          }
          if (reply.type == _ReplyType.prompt) {
            if (step.prompt &&
                (!waitingForFinish ||
                    acknowledged ||
                    pendingRetry ||
                    branchAfterReceipt != null)) {
              finishReceipt();
            }
            continue;
          }
          if (reply.type == _ReplyType.structured) {
            final event = step.event;
            if (event == null ||
                eventAcknowledged ||
                reply.text != event.topic) {
              continue;
            }
            final eventContext = {...context(), ...reply.fields!};
            if (!event.matches(attempt, eventContext)) continue;
            for (final capture in step.captures) {
              if (capture.structured) {
                capture.applyStructured(
                  attempt,
                  eventContext,
                  sources: captureSources(),
                );
              }
            }
            lastReceipt = event.topic;
            _record('结构化回执 · $lastReceipt', run: run);
            run.check();
            eventAcknowledged = true;
            finishEventIfReady();
            continue;
          }
          if (reply.room case final arrived? when arrived.revision > revision) {
            if (step.move) {
              if (arrived.name == originRoom.name) {
                throw const FormatException('场景编号变化但地点未变，不能确认已经离开');
              }
              lastReceipt = '已到达 ${arrived.name}';
              _record('离场回执 · $lastReceipt', run: run);
              next = step.next;
              succeeded = true;
            } else if (step.room.isEmpty) {
              throw const FormatException('位置变化，机器人已停止');
            } else {
              final matchesRoom =
                  await matches(step.room, arrived.name) &&
                  (step.description.isEmpty ||
                      await matches(step.description, arrived.description));
              if (step.event != null) {
                roomAcknowledged = matchesRoom;
                if (!roomAcknowledged) acknowledged = false;
                finishEventIfReady();
              } else if (matchesRoom) {
                next = step.next;
                succeeded = true;
              }
            }
          } else if (reply.type == _ReplyType.text) {
            if (await matches(plan.stop, reply.text)) {
              lastReceipt = reply.text.length > 160
                  ? reply.text.substring(0, 160)
                  : reply.text;
              throw FormatException('江湖回音：$lastReceipt');
            }
            for (final branch in step.branches) {
              if (await matches(branch.pattern, reply.text)) {
                if (step.query || step.prompt) {
                  branchAfterReceipt ??= branch.next;
                } else {
                  next = branch.next;
                }
                break;
              }
            }
            if (next != null) break;
            if (branchAfterReceipt != null) continue;
            if (await matches(step.retry, reply.text)) {
              if (step.query || step.prompt) {
                pendingRetry = true;
              } else {
                retry = true;
              }
              lastReceipt = reply.text.length > 160
                  ? reply.text.substring(0, 160)
                  : reply.text;
              _record('重试回执 · $lastReceipt', run: run);
              continue;
            }
            if (await matches(step.pending, reply.text)) {
              waitingForFinish = true;
              lastReceipt = reply.text.length > 160
                  ? reply.text.substring(0, 160)
                  : reply.text;
              _record('等待完成 · $lastReceipt', run: run);
            }
            for (final capture in step.captures) {
              if (capture.catalog || capture.structured) continue;
              await capture.apply(
                attempt,
                reply.text,
                context(),
                check: run.check,
                sources: captureSources(),
              );
              run.check();
            }
            if (await matches(step.expect, reply.text)) {
              final text = reply.text;
              lastReceipt = text.length > 160 ? text.substring(0, 160) : text;
              _record('回执 · $lastReceipt', run: run);
              acknowledged = true;
              if (step.combatEnd) {
                _setCombat(false);
                _combatRoom = null;
              }
              if (step.settleMs == 0 &&
                  !step.query &&
                  !step.prompt &&
                  !step.move) {
                next = step.next;
                succeeded = true;
              }
            }
          }
        }
        if (queryCurrent case final current? when !current()) {
          throw const FormatException('操作回执所属请求已刷新或失效，未提交旧结果');
        }
      } finally {
        run.cleanup.remove(releaseHold);
        releaseHold();
        if (inbox != null) _closeInbox(inbox!);
        if (releaseReceipt != null) {
          releaseReceipt!();
          queryCurrent = null;
        }
      }
      run.check();
      if (_combatRoom != null && room().revision != revision) {
        throw const FormatException('战斗打断行路，请确认位置后重启');
      }
      if (retry && retries++ >= step.retries) {
        throw const FormatException('忙碌重试已达上限');
      }
      await run.wait(step.delayMs);
      if (!step.duringCombat) await _awaitPeace(plan, run);
      if (run.catalogScene != null && run.catalogScene != room().revision) {
        throw const FormatException('目录来源场景已变化，未提交旧候选');
      }
      checkItem();
      if (queryCurrent != null && !queryCurrent!()) {
        throw const FormatException('完整目录已刷新或失效，未提交旧候选');
      }
      if (next case final target?) {
        if (succeeded && !identical(attempt, data)) {
          _traceCaptures(data, attempt);
        }
        return (
          next: target,
          succeeded: succeeded,
          data: succeeded ? attempt : data,
        );
      }
    }
  }

  Future<void> _awaitPeace(AutomationRobot plan, _Run run) async {
    run.check();
    final saved = _combatRoom;
    if (saved == null) return;
    var inbox = _inbox = _Replies();
    try {
      final end = _clock.elapsedMilliseconds + 120000;
      while (_fighting) {
        await inbox.take(end - _clock.elapsedMilliseconds);
        run.check();
      }
      if (room().revision != saved.revision) {
        throw const FormatException('战斗期间位置变化，请确认后重启');
      }
      _closeInbox(inbox);
      inbox = _inbox = _Replies();
      robotStatus = '脱战，正在观察原地';
      _record(robotStatus, run: run);
      await _send('look', run);
      final deadline = _clock.elapsedMilliseconds + 8000;
      while (true) {
        final reply = await inbox.take(deadline - _clock.elapsedMilliseconds);
        run.check();
        if (_fighting || !identical(_combatRoom, saved)) {
          throw const FormatException('确认原地时再次遇袭，请确认后重启');
        }
        if (reply.type == _ReplyType.text &&
            await _matches(plan.stop, reply.text)) {
          throw const FormatException('战后收到停止回包');
        }
        if (reply.room case final found? when found.revision > saved.revision) {
          if (found.name != saved.name ||
              found.description != saved.description) {
            throw const FormatException('战后位置不一致，请确认后重启');
          }
          break;
        }
      }
      _combatRoom = null;
      _record('原地确认，继续行事', run: run);
    } finally {
      _closeInbox(inbox);
    }
  }

  void _closeInbox(_Replies inbox) {
    if (identical(_inbox, inbox)) _inbox = null;
    inbox.close();
  }

  Future<bool> _matches(String pattern, String input) async =>
      pattern.isNotEmpty &&
      await matchMessageRegex(pattern, visibleText(input)) != null;

  void _queueRobotTrigger(
    AutomationSource source,
    String line, {
    Map<String, String> fields = const {},
  }) {
    final run = _robot;
    final triggers = _robotTriggers;
    if (run == null || triggers.isEmpty || !ready()) return;
    _robotTriggerTail = _robotTriggerTail
        .then((_) async {
          if (!identical(_robot, run)) return;
          for (final trigger in triggers) {
            if (!trigger.accepts(source) || !trigger.matchesFields(fields)) {
              continue;
            }
            final count = _robotTriggerCounts[trigger.id] ?? 0;
            if (trigger.maxTimes != 0 && count >= trigger.maxTimes) continue;
            final now = _clock.elapsedMilliseconds;
            if (now - (_robotTriggerLast[trigger.id] ?? -3600000) <
                trigger.cooldownMs) {
              continue;
            }
            final matched = switch (trigger.match) {
              AutomationMatch.contains => line.contains(trigger.pattern),
              AutomationMatch.exact => line == trigger.pattern,
              AutomationMatch.regex =>
                await matchMessageRegex(trigger.pattern, line) != null,
            };
            if (!matched || !identical(_robot, run)) continue;
            _robotTriggerCounts[trigger.id] = count + 1;
            _robotTriggerLast[trigger.id] = now;
            final note = trigger.message.isEmpty
                ? '机器人触发器命中：${trigger.id}'
                : trigger.message;
            if (trigger.stop) {
              _stopRobotRun(run, note);
              return;
            }
            _robotTriggerNext = trigger.next;
            _record(note, run: run);
            _inbox?.push((
              type: _ReplyType.robotTrigger,
              text: line,
              room: null,
              fields: fields,
            ));
            return;
          }
        })
        .catchError((Object error) {
          if (identical(_robot, run)) {
            _stopRobotRun(run, SessionAutomation._error(error));
          }
        });
  }
}

enum _ReplyType { room, text, combat, prompt, structured, robotTrigger }

typedef _Reply = ({
  _ReplyType type,
  String text,
  AutomationRoom? room,
  Map<String, String>? fields,
});

class _Replies {
  _Replies({this.eventTopic});

  final String? eventTopic;
  final _queue = Queue<_Reply>();
  Completer<_Reply?>? _waiting;
  bool _closed = false;

  bool push(_Reply item) {
    if (_closed) return true;
    if (_waiting case final current? when !current.isCompleted) {
      current.complete(item);
    } else {
      if (_queue.length >= 512) return false;
      _queue.add(item);
    }
    return true;
  }

  Future<_Reply> take(int ms) async {
    return await takeOrNull(ms) ?? (throw const AutomationReplyTimeout());
  }

  Future<_Reply?> takeOrNull(int ms) async {
    if (_closed) throw const FormatException('行事已停止');
    if (ms <= 0) throw const AutomationReplyTimeout();
    if (_queue.isNotEmpty) return _queue.removeFirst();
    final waiter = _waiting = Completer<_Reply?>();
    final timer = Timer(
      Duration(milliseconds: ms),
      () => waiter.complete(null),
    );
    try {
      final reply = await waiter.future;
      if (_closed) throw const FormatException('行事已停止');
      return reply;
    } finally {
      timer.cancel();
      _waiting = null;
    }
  }

  void close() {
    _closed = true;
    _queue.clear();
    if (_waiting case final waiter? when !waiter.isCompleted) {
      waiter.complete(null);
    }
  }
}
