// [INPUT]: 运行次数、超时策略、阶段图与可取消会话。
// [OUTPUT]: 执行启程、阶段和派送，按成功计数，超时丢弃本轮临时值。
// [POS]: 机器人轮次调度。普通循环保留阶段数据，重跑重新创建阶段数据。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

extension _RobotRounds on SessionAutomation {
  Future<void> _runRobot(AutomationRobot plan, int limit, _Run run) async {
    var approach = true;
    while (!run.cancelled) {
      final before = completed;
      final revision = room().revision;
      AutomationStage? stage;
      try {
        await _executeRound(plan, run, approach, (current) => stage = current);
        run.check();
        if (plan.loop.isEmpty || plan.route != null) completed++;
        if ((limit > 0 && completed >= limit) || completed == before) {
          final single = plan.loop.isEmpty && plan.route == null && limit == 1;
          _stopRobotRun(
            run,
            single || completed == 0 ? '流程完成' : '已完成 $completed 次',
          );
          return;
        }
        approach = plan.route != null;
        run.resetRound();
        await run.wait(300);
      } catch (error) {
        if (run.cancelled) return;
        final where = stage == null ? '' : '阶段 ${stage!.id}（${stage!.label}）：';
        // 路线包含接单、交付和奖励等不可盲重发动作。超时只代表客户端
        // 没拿到完整回执，不能假设游戏端没有执行；直接重跑会重复接单
        // 或重复领奖。路线必须由用户核对游戏状态后重新启动。
        if (plan.route != null && error is AutomationReplyTimeout) {
          _stopRobotRun(run, '$where路线回执超时，未自动重发；请核对游戏状态后重新启动');
          return;
        }
        if (!run.retryTimeout || error is! AutomationReplyTimeout) {
          _stopRobotRun(run, '$where${SessionAutomation._error(error)}');
          return;
        }
        run.restarts++;
        robotStatus = '等待回包超时 · 2 秒后重跑本轮';
        _record('$where$robotStatus', run: run);
        run.resetRound();
        try {
          await run.wait(2000);
          _requireReady();
          approach = stage == null || room().revision != revision;
        } catch (e) {
          if (!run.cancelled) _stopRobotRun(run, SessionAutomation._error(e));
          return;
        }
      }
    }
  }

  Future<void> _executeRound(
    AutomationRobot plan,
    _Run run,
    bool approach,
    ValueChanged<AutomationStage> current,
  ) async {
    var id = plan.start;
    var transitions = 0;

    var data = AutomationData(plan.variables);

    if (approach && plan.approaches.isNotEmpty) {
      await _approachTask(plan, run);
      run.check();
      final arrived = room();
      if (plan.startRoom.isNotEmpty &&
              !await _matches(plan.startRoom, arrived.name) ||
          plan.startDescription.isNotEmpty &&
              !await _matches(plan.startDescription, arrived.description) ||
          arrived.revision != room().revision) {
        throw const FormatException('未到达任务起点，请核对启程路线');
      }
    }
    if (plan.route case final route?) {
      await _followRoute(plan, route, run);
      run.check();

      id = '';
    }
    while (id.isNotEmpty) {
      run.check();
      if (++transitions > 50000) throw const FormatException('阶段执行次数已达上限');
      final step = plan.stages[id]!;
      current(step);
      final sequence = plan.sequence(step);
      final items = <({Map<String, String> fields, AutomationSources origin})>[
        (fields: {}, origin: AutomationSources(const [])),
      ];
      if (step.forEach case final each?) {
        final filter = data.resolve(each.keys, const {});
        final keys = filter.value
            .split(',')
            .map((key) => key.trim())
            .where((key) => key.isNotEmpty)
            .toSet();
        items.clear();
        for (final row in data.table(each.table).entries) {
          if (keys.isNotEmpty && !keys.contains(row.key)) continue;
          items.add((
            fields: {
              'key': row.key,
              'value': row.value.value,
              'score': row.value.score?.toString() ?? '',
            },
            origin: AutomationSources([
              ...filter.origin.checks,
              ...data.rowSources(each.table, row.key).checks,
            ]),
          ));
        }
        if (items.isEmpty) {
          if (!each.allowEmpty) {
            throw const FormatException('没有抓取到可执行的数据项');
          }
          _record('阶段 · ${step.label}：空表，按方案跳过', run: run);
        }
      }
      var next = sequence.last.next;
      var succeeded = items.isEmpty;
      iterations:
      for (final item in items) {
        for (final member in sequence) {
          current(member);
          final repeat = data.resolve(member.repeat, item.fields);
          final repeats = int.tryParse(repeat.value);
          if (repeats == null || repeats < 1 || repeats > 100) {
            throw const FormatException('展开后的阶段重复须为 1 至 100');
          }
          final origin = AutomationSources([
            ...item.origin.checks,
            ...repeat.origin.checks,
          ]);
          for (var count = 0; count < repeats; count++) {
            final result = await _runStage(
              plan,
              member,
              data,
              item.fields,
              run,
              origin,
            );
            run.check();
            data = result.data;
            run.releaseUnused(data, items.map((item) => item.origin));
            next = result.next;
            succeeded = result.succeeded;
            if (!succeeded) break iterations;
          }
        }
      }
      if (step.id == plan.loop && succeeded) {
        completed++;
        transitions = 0;
        if (run.limit > 0 && completed >= run.limit) break;
      }
      id = next;
    }
  }
}
