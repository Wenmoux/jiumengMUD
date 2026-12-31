// [INPUT]: 机器人阶段图、启程参数范围与按方案编号归属的运行快照。
// [OUTPUT]: 起点路线选择、参数、启停、回执、运行记录与流程编辑入口。
// [POS]: 机器人详情页，共用会话发送队列，按方案显示进度与停止入口。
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
  late final _initial = widget.runtime.robotReport(widget.plan.id);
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime,
    builder: (context, _) {
      final plan = widget.plan;
      final runtime = widget.runtime;
      final report = runtime.robotReport(plan.id);
      final occupied = runtime.running || runtime.activeScriptTitle != null;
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
            onChanged: busy || report.running
                ? null
                : (v) => setState(() => _path = v ?? -1),
          ),
          if (_path == -2)
            TextField(
              controller: _custom,
              enabled: !busy && !report.running,
              decoration: const InputDecoration(
                labelText: '本次路线',
                hintText: '例如 fly xy;e;e',
              ),
            ),
          const SizedBox(height: 10),
          for (final field in plan.inputLabels.entries) ...[
            TextField(
              controller: inputs[field.key],
              enabled: !busy && !report.running,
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
            enabled: !busy && !report.running,
            retry: retry,
            onRetry: (v) => setState(() => retry = v),
          ),
          const SizedBox(height: 10),
          if (report.running || report.logs.isNotEmpty) ...[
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
          ],
          if (report.lastCommand.isNotEmpty) Text('最近指令：${report.lastCommand}'),
          if (report.lastReceipt.isNotEmpty) Text('最近回执：${report.lastReceipt}'),
          if (occupied && !report.running) const Text('请先结束正在运行的任务。'),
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
              if (report.running)
                OutlinedButton(
                  onPressed: report.running
                      ? () {
                          if (runtime.robotReport(plan.id).running) {
                            runtime.stopRobot('已手动停止');
                          }
                        }
                      : null,
                  child: const Text('停止'),
                ),
              TextButton.icon(
                onPressed: busy || report.running
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        widget.flowEditor();
                      },
                icon: const Icon(Icons.account_tree_outlined, size: 16),
                label: const Text('编辑流程'),
              ),
              TextButton(
                onPressed: report.running
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        widget.edit();
                      },
                child: const Text('编辑与分享'),
              ),
              TextButton(
                onPressed: busy || report.running
                    ? null
                    : () => _act(() async {
                        if (await _confirmAutomationDelete(context, '删除机器人？')) {
                          await widget.remove();
                          if (mounted) Navigator.of(this.context).pop();
                        }
                      }),
                child: const Text('删除方案'),
              ),
            ],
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
          if (report.logs.isNotEmpty)
            ExpansionTile(
              title: const Text('运行记录'),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  report.logs.join('\n'),
                  style: const TextStyle(height: 1.6),
                ),
              ],
            ),
        ],
      );
    },
  );
}
