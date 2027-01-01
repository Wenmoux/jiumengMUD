// [INPUT]: 机器人阶段图、启程参数范围、方案运行快照及会话任务占用状态。
// [OUTPUT]: 起点路线选择、参数、启停、回执、运行记录与流程编辑入口。
// [POS]: 机器人详情页按方案刷新进度与记录，共享队列占用只影响操作区。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _RobotDetails extends StatefulWidget {
  const _RobotDetails({
    required this.plan,
    required this.runtime,
    required this.edit,
    required this.flowEditor,
    required this.remove,
  });
  final AutomationRobot plan;
  final SessionAutomation runtime;
  final VoidCallback edit;
  final VoidCallback flowEditor;
  final Future<void> Function() remove;
  @override
  State<_RobotDetails> createState() => _RobotDetailsState();
}

class _RobotDetailsState extends State<_RobotDetails> {
  RobotReport get _report => widget.runtime.robotReport(widget.plan.id);
  late final _initial = _report;
  late final loops = TextEditingController(
    text: _initial.running ? '${_initial.limit}' : '1',
  );
  late bool retry = !_initial.running || _initial.retryTimeout;
  late final inputs = {
    for (final key in widget.plan.inputLabels.keys)
      key: TextEditingController(text: widget.plan.variables[key]),
  };
  String error = '';
  bool busy = false;
  late int _path = widget.plan.approaches.isEmpty ? -1 : 0;
  final _custom = TextEditingController();
  AutomationRobot _configured() {
    final plan = widget.plan.withInputs({
      for (final field in inputs.entries) field.key: field.value.text.trim(),
    });
    return plan.withApproaches(switch (_path) {
      -1 => const [],
      -2 => [parseApproach(_custom.text)],
      _ => [plan.approaches[_path]],
    });
  }

  @override
  void dispose() {
    loops.dispose();
    _custom.dispose();
    for (final controller in inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _act(Future<void> Function() fn) async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => error = _automationError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _watchAutomation(
    widget.runtime,
    () {
      final report = _report;
      return (running: report.running, hasLogs: report.logs.isNotEmpty);
    },
    (state) {
      final plan = widget.plan;
      final runtime = widget.runtime;
      final running = state.running;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (plan.description.isNotEmpty) Text(plan.description),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            key: const ValueKey('approach-select'),
            initialValue: _path,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: '启程路线',
              helperText: plan.route == null
                  ? '已在任务地点可选原地开始。'
                  : '多趟派送时，每趟先走所选路线。',
            ),
            items: [
              for (final (index, path) in plan.approaches.indexed)
                DropdownMenuItem(
                  value: index,
                  child: Text(
                    approachLabel(path),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const DropdownMenuItem(value: -1, child: Text('原地开始')),
              const DropdownMenuItem(value: -2, child: Text('自填路线')),
            ],
            onChanged: busy || running
                ? null
                : (v) => setState(() => _path = v ?? -1),
          ),
          if (_path == -2)
            TextField(
              controller: _custom,
              enabled: !busy && !running,
              decoration: const InputDecoration(
                labelText: '本次路线',
                hintText: '例如 fly xy;e;e',
              ),
            ),
          const SizedBox(height: 10),
          for (final field in plan.inputLabels.entries) ...[
            TextField(
              controller: inputs[field.key],
              enabled: !busy && !running,
              keyboardType: plan.inputMaximums.containsKey(field.key)
                  ? TextInputType.number
                  : TextInputType.text,
              decoration: InputDecoration(
                labelText: field.value,
                helperText: switch (plan.inputMaximums[field.key]) {
                  final maximum? => '1 至 $maximum',
                  null => null,
                },
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (plan.route case final route?)
            ExpansionTile(
              title: Text('查看 ${route.paths.length} 条路线'),
              children: [
                for (final path in route.paths.entries)
                  ListTile(
                    title: Text(path.key),
                    subtitle: Text(path.value.join(' → ')),
                  ),
              ],
            ),
          _RunOptions(
            controller: loops,
            enabled: !busy && !running,
            retry: retry,
            onRetry: (v) => setState(() => retry = v),
          ),
          const SizedBox(height: 10),
          if (running || state.hasLogs) _progress(),
          _watchAutomation(
            runtime,
            () => runtime.running || runtime.activeScriptTitle != null,
            (occupied) => _actions(running, occupied),
          ),
          ExpansionTile(
            title: Text('查看 ${plan.stages.length} 个阶段'),
            children: [
              for (final stage in plan.stages.values)
                ListTile(
                  dense: true,
                  title: Text(stage.label),
                  subtitle: Text(stage.command),
                ),
            ],
          ),
          if (state.hasLogs)
            ExpansionTile(
              title: const Text('运行记录'),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _watchAutomation(
                  runtime,
                  () => _report.logs,
                  (logs) => Text(
                    logs.join('\n'),
                    style: const TextStyle(height: 1.6),
                  ),
                ),
              ],
            ),
        ],
      );
    },
  );

  Widget _progress() => _watchAutomation(
    widget.runtime,
    () {
      final report = _report;
      return (
        status: report.status,
        completed: report.completed,
        limit: report.limit,
        restarts: report.restarts,
        lastCommand: report.lastCommand,
        lastReceipt: report.lastReceipt,
      );
    },
    (report) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          report.status,
          style: TextStyle(
            color: Jianghu.gold(context),
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          [
            '已完成 ${report.completed} / ${report.limit == 0 ? '∞' : report.limit}',
            if (report.restarts > 0) '超时重跑 ${report.restarts} 次',
          ].join(' · '),
        ),
        if (report.limit > 0)
          LinearProgressIndicator(
            value: (report.completed / report.limit).clamp(0.0, 1.0),
          ),
        if (report.lastCommand.isNotEmpty) Text('最近指令：${report.lastCommand}'),
        if (report.lastReceipt.isNotEmpty) Text('最近回执：${report.lastReceipt}'),
      ],
    ),
  );

  Widget _actions(bool running, bool occupied) {
    final runtime = widget.runtime;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (occupied && !running) const Text('请先结束正在运行的任务。'),
        if (error.isNotEmpty)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: busy || occupied
                  ? null
                  : () => _act(
                      () => runtime.startRobot(
                        _configured(),
                        _runLimit(loops.text),
                        retryOnTimeout: retry,
                      ),
                    ),
              child: const Text('启程'),
            ),
            if (running)
              OutlinedButton(
                onPressed: () {
                  if (_report.running) runtime.stopRobot('已手动停止');
                },
                child: const Text('停止'),
              ),
            TextButton.icon(
              onPressed: busy || running
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.flowEditor();
                    },
              icon: const Icon(Icons.account_tree_outlined, size: 16),
              label: const Text('编辑流程'),
            ),
            TextButton(
              onPressed: running
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.edit();
                    },
              child: const Text('编辑与分享'),
            ),
            TextButton(
              onPressed: busy || running
                  ? null
                  : () => _act(() async {
                      if (await _confirmAutomationDelete(context, '删除机器人？')) {
                        await widget.remove();
                        if (mounted) Navigator.of(context).pop();
                      }
                    }),
              child: const Text('删除方案'),
            ),
          ],
        ),
      ],
    );
  }
}
