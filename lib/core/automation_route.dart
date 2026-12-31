// [INPUT]: 启程指令、脚本等待、任务回执、派单路表与实时出口和对象。
// [OUTPUT]: 按脚本顺序发令和等待，接单后按派单回执推进。
// [POS]: 机器人阶段分支，复用有界收件箱和可取消的会话发送队列。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

extension _RouteExecution on SessionAutomation {
  Future<void> _approachTask(AutomationRobot plan, _Run run) async {
    final path = plan.approaches.first;
    for (final (i, order) in path.indexed) {
      run.check();
      final delay = approachWaitMs(order);
      robotStatus =
          '前往起点 · ${i + 1}/${path.length} · ${delay == null ? order : '等待 $delay 毫秒'}';
      _record(robotStatus, run: run);
      if (delay != null) {
        await run.wait(delay);
      } else {
        // 押镖/派送的接单命令不可在未到人物面前时盲发。路线启程逐步
        // 等待房间代次变化；普通脚本保持旧的“只发启程命令”兼容语义。
        if (plan.route == null) {
          await _send(order, run);
          continue;
        }
        final before = room().revision;
        final hold = Completer<void>();
        void release() {
          if (!hold.isCompleted) hold.complete();
        }

        final inbox = _Replies();
        run.cleanup.add(release);
        try {
          _inbox = inbox;
          await _send(order, run, holdUntil: hold.future);
          final deadline =
              _clock.elapsedMilliseconds + plan.stages[plan.start]!.timeoutMs;
          var arrived = room().revision > before;
          while (!arrived) {
            final reply = await inbox.take(
              deadline - _clock.elapsedMilliseconds,
            );
            run.check();
            if (reply.type == _ReplyType.room &&
                reply.room!.revision > before) {
              arrived = true;
            }
          }
          _record('已到达启程地点 · ${room().name}', run: run);
        } finally {
          run.cleanup.remove(release);
          release();
          _closeInbox(inbox);
        }
      }
    }
  }

  Future<void> _followRoute(
    AutomationRobot plan,
    AutomationRoute route,
    _Run run,
  ) async {
    final entry = plan.stages[plan.start]!;
    var scene = room().revision;
    String? target;
    var steps = const <String>[];
    var index = -1, retries = 0;
    while (index < steps.length) {
      run.check();
      final taking = index < 0;
      final step = taking ? entry.command : steps[index];
      final last = !taking && index == steps.length - 1;
      final giving = !taking && step.startsWith('give ');
      final flying = !taking && step.startsWith('fly ');
      final direction = !taking && !giving && !flying;
      final textMovement = direction && route.arrival.isNotEmpty;
      final command = direction ? '${route.prefix}$step' : step;
      robotStatus = taking
          ? entry.label
          : '$target · ${index + 1}/${steps.length} · $command';
      _record(robotStatus, run: run);
      final hold = Completer<void>();
      void release() {
        if (!hold.isCompleted) hold.complete();
      }

      run.cleanup.add(release);
      final inbox = _Replies();
      var retry = false;
      try {
        await _send(
          command,
          run,
          holdUntil: hold.future,
          beforeTransmit: () {
            if (taking || textMovement) scene = room().revision;
            if (_fighting || room().revision != scene) {
              throw const FormatException('战斗或位置变化，路线已停止');
            }
            if (direction &&
                !textMovement &&
                !exits().any((exit) => exit.command == step)) {
              throw FormatException('当前房间没有出口：$step');
            }
            if (giving) {
              final id = step.split(' to ').last;
              final present = objects().where(
                (item) =>
                    item.key.toLowerCase() == id ||
                    item.command.toLowerCase() == 'look $id',
              );
              if (present.length != 1 ||
                  !visibleText(present.single.label).contains(target!)) {
                throw FormatException('未确认收件人 $target 在场，未交付');
              }
            }
            _inbox = inbox;
            return true;
          },
        );
        final deadline = _clock.elapsedMilliseconds + entry.timeoutMs;
        var moved = false, arrived = false, reward = false;
        String? destination;
        while (true) {
          final reply = await inbox.take(deadline - _clock.elapsedMilliseconds);
          run.check();
          if (reply.type == _ReplyType.room) {
            final revision = reply.room!.revision;
            if (revision != scene) {
              if (!textMovement &&
                  (taking || giving || moved || revision != scene + 1)) {
                throw const FormatException('收到非预期的换房回执');
              }
              scene = revision;
              moved = true;
            }
          } else if (reply.type == _ReplyType.text) {
            final text = reply.text;
            if (await _matches(plan.stop, text)) {
              throw FormatException('江湖回音：$text');
            }
            if (taking) {
              final match = await matchMessageRegex(entry.expect, text);
              if (match == null) continue;
              if (destination != null ||
                  match.length != 2 ||
                  match[1] == null) {
                throw const FormatException('派单目标不唯一');
              }
              destination = route.resolve(match[1]!);
            } else {
              if (direction && await _matches(route.busy, text)) retry = true;
              if (direction && await _matches(route.arrival, text)) {
                arrived = true;
              }
              if (await _matches(route.reward, text)) {
                if (!last) {
                  throw const FormatException('提前收到完成提示，停止后续动作');
                }
                // 奖励回执是本轮最后一步的幂等完成票据。部分服会在奖励
                // 文本后丢失或延迟提示符；此时不能因为等不到尾提示而把
                // 已经结算的一轮整轮重跑，避免重复接单和重复领奖。
                reward = true;
                lastReceipt = '已确认完成：$target';
                break;
              }
            }
          } else if (reply.type == _ReplyType.prompt) {
            if (taking) {
              if (destination == null) {
                throw const FormatException('没有收到可识别的任务目的地');
              }
              target = destination;
              steps = route.paths[destination]!;
              lastReceipt = '目的地：$target';
            } else if (retry) {
              if (moved || arrived || reward || ++retries > 2) {
                throw const FormatException('忙碌重试次数已满或移动状态不明');
              }
            } else if (last) {
              if (!reward) throw const FormatException('未收到交付或奖励回执，未计完成');
              lastReceipt = '已确认完成：$target';
            } else {
              if (textMovement ? !moved || !arrived : !moved) {
                throw const FormatException('未确认移动到达，已停止');
              }
              lastReceipt = moved ? '已到达 ${room().name}' : '移动已确认 · $command';
            }
            break;
          }
        }
      } finally {
        run.cleanup.remove(release);
        release();
        _closeInbox(inbox);
      }
      if (!retry) {
        retries = 0;
        index++;
        _record(lastReceipt, run: run);
      }
      if (index < steps.length) await run.wait(retry ? 1000 : entry.delayMs);
    }
  }
}
