/*
 * [INPUT]: 仙侣 JSON 命令动作、统一快照、工作台方向与唯一命令出口。
 * [OUTPUT]: 仙侣旧版工具入口的通用 Flutter 实现，覆盖计时、研习、激发、加点、
 * 逃跑、恢复、战斗入口、飞跃和自动学习。
 * [POS]: 工作台本地工具层。它只负责交互和调度，区服命令仍由统一发送出口执行。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class MudXianlvToolsController {
  Timer? _timer;
  Timer? _loop;

  void dispose() {
    _timer?.cancel();
    _loop?.cancel();
    _timer = null;
    _loop = null;
  }

  Future<void> handle({
    required BuildContext context,
    required MudChromePalette palette,
    required String action,
    required MudSnapshot snapshot,
    required MudServerProfile? profile,
    required ValueChanged<String> onCommand,
  }) async {
    switch (action) {
      case 'xianlv_enable':
        await _enable(context, palette, onCommand);
      case 'xianlv_auto_enable':
        await _autoEnable(context, palette, onCommand);
      case 'xianlv_attributes':
        await _attributes(context, palette, onCommand);
      case 'xianlv_fly':
        await _fly(context, palette, onCommand);
      case 'xianlv_timer':
        await _timerPanel(context, palette, onCommand);
      case 'xianlv_practice':
        await _repeat(context, palette, onCommand, study: false);
      case 'xianlv_study':
        await _repeat(context, palette, onCommand, study: true);
      case 'xianlv_autolearn':
        await _autoLearn(context, palette, onCommand);
      case 'xianlv_recover':
        await _recover(context, palette, onCommand);
      case 'xianlv_escape':
        await _escape(context, palette, snapshot, profile, onCommand);
      case 'xianlv_combat':
        await _combat(context, palette, onCommand);
      case 'xianlv_combat_settings':
        await _combatSettings(context, palette, onCommand);
    }
  }

  Future<void> _enable(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) => _commandMenu(
    context,
    palette,
    title: '激发武艺',
    commands: const [
      MudCommand(id: 'skills', label: '查看武学', command: 'skills'),
      MudCommand(id: 'enable', label: '当前激发', command: 'enable'),
      MudCommand(id: 'enable_available', label: '可用激发', command: 'enable ?'),
      MudCommand(id: 'practice', label: '练功', command: '_lian'),
      MudCommand(id: 'study', label: '读书', command: '_study'),
      MudCommand(id: 'auto_learn', label: '自动学习', command: '_autolearn'),
      MudCommand(id: 'auto_enable', label: '自动激发', command: '_auto_enable'),
    ],
    onCommand: onCommand,
  );

  Future<void> _autoEnable(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) async {
    var running = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => MudDialogShell(
          palette: palette,
          title: '自动激发',
          icon: Icons.auto_fix_high_outlined,
          content: Text(
            running ? '正在按武学列表尝试激发。' : '先查阅武学，再按区服返回内容执行激发。',
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
          actions: [
            OutlinedButton(
              onPressed: () {
                _loop?.cancel();
                setState(() => running = false);
              },
              child: const Text('停止'),
            ),
            FilledButton(
              onPressed: () {
                setState(() => running = true);
                onCommand('skills');
                Future<void>.delayed(
                  const Duration(milliseconds: 700),
                  () => onCommand('enable ?'),
                );
              },
              child: const Text('自动激发'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _attributes(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) async {
    const attributes = [
      ('力量', 'str', 5),
      ('根骨', 'con', 5),
      ('悟性', 'int', 1),
      ('福缘', 'kar', 1),
      ('灵性', 'spi', 5),
      ('定力', 'cps', 1),
      ('胆识', 'cor', 1),
    ];
    final selected = await showDialog<(String, String, int)?>(
      context: context,
      builder: (ctx) => MudDialogShell(
        palette: palette,
        title: '加点',
        icon: Icons.trending_up_outlined,
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in attributes)
              _xianlvButton(
                palette,
                label: '${item.$1} · ${item.$3}次',
                onPressed: () => Navigator.of(ctx).pop(item),
              ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('返回'),
          ),
        ],
      ),
    );
    if (selected == null || !context.mounted) return;
    final confirmed = await showMudConfirmDialog(
      context,
      palette: palette,
      title: '增加${selected.$1}',
      message: '将连续精进 ${selected.$3} 次，请核对当前潜能和等级。',
      confirmLabel: '确认加点',
      danger: true,
    );
    if (!confirmed) return;
    final command = selected.$3 > 1
        ? '#${selected.$3} {attribute ${selected.$2};y}'
        : '{attribute ${selected.$2};y}';
    onCommand(command);
  }

  Future<void> _fly(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) async {
    final controller = TextEditingController();
    try {
      final value = await showDialog<String>(
        context: context,
        builder: (ctx) => MudDialogShell(
          palette: palette,
          title: '飞跃',
          icon: Icons.flight_takeoff_outlined,
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '目的地',
              hintText: '填写区服支持的地点编号或名称',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('返回'),
            ),
            FilledButton(
              onPressed: () {
                final text = controller.text.trim();
                if (text.isNotEmpty) Navigator.of(ctx).pop(text);
              },
              child: const Text('飞跃'),
            ),
          ],
        ),
      );
      if (value != null && value.trim().isNotEmpty) {
        onCommand('fly ${value.trim()}');
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _timerPanel(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) async {
    final seconds = TextEditingController(text: '60');
    final command = TextEditingController(text: 'score');
    var status = _timer?.isActive == true ? '运行中' : '未启动';
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) => MudDialogShell(
            palette: palette,
            title: '计时存潜能',
            icon: Icons.timer_outlined,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: seconds,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '间隔秒数',
                    hintText: '5 至 86400',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: command,
                  decoration: const InputDecoration(
                    labelText: '周期命令',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(status, style: TextStyle(color: palette.muted)),
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () {
                  _timer?.cancel();
                  _timer = null;
                  setState(() => status = '已停止');
                },
                child: const Text('停止'),
              ),
              FilledButton(
                onPressed: () {
                  final interval = int.tryParse(seconds.text.trim());
                  final text = command.text.trim();
                  if (interval == null || interval < 5 || text.isEmpty) return;
                  _timer?.cancel();
                  _timer = Timer.periodic(
                    Duration(seconds: interval.clamp(5, 86400)),
                    (_) => onCommand(text),
                  );
                  setState(() => status = '运行中，每 $interval 秒执行一次');
                },
                child: const Text('启动'),
              ),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('收起'),
              ),
            ],
          ),
        ),
      );
    } finally {
      seconds.dispose();
      command.dispose();
    }
  }

  Future<void> _repeat(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand, {
    required bool study,
  }) async {
    final target = TextEditingController();
    final amount = TextEditingController(text: '10');
    final rounds = TextEditingController(text: '10');
    var status = '未启动';
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) => MudDialogShell(
            palette: palette,
            title: study ? '读书' : '练功',
            icon: study ? Icons.menu_book_outlined : Icons.fitness_center,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: target,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: study ? '书册编号' : '武功门类',
                    hintText: study ? '填写书册代号' : '填写武功门类',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: amount,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '每轮次数',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: rounds,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '轮数',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(status, style: TextStyle(color: palette.muted)),
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () {
                  _loop?.cancel();
                  _loop = null;
                  setState(() => status = '已停止');
                },
                child: const Text('停止'),
              ),
              FilledButton(
                onPressed: () {
                  final name = target.text.trim();
                  final perRound = int.tryParse(amount.text.trim());
                  final count = int.tryParse(rounds.text.trim());
                  if (name.isEmpty ||
                      perRound == null ||
                      count == null ||
                      perRound < 1 ||
                      perRound > 999 ||
                      count < 1 ||
                      count > 50) {
                    return;
                  }
                  final command =
                      '${study ? 'study' : 'lian'} $name for $perRound';
                  _startLoop(command, count, onCommand);
                  setState(() => status = '运行中，共 $count 轮');
                },
                child: Text(study ? '开始读书' : '开始练功'),
              ),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('收起'),
              ),
            ],
          ),
        ),
      );
    } finally {
      target.dispose();
      amount.dispose();
      rounds.dispose();
    }
  }

  Future<void> _autoLearn(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) async {
    final target = TextEditingController();
    try {
      final value = await showDialog<String>(
        context: context,
        builder: (ctx) => MudDialogShell(
          palette: palette,
          title: '自动学习',
          icon: Icons.school_outlined,
          content: TextField(
            controller: target,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '师长或目标编号',
              hintText: '填写眼前师长代号，也可以留空后手动输入命令',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('返回'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(target.text.trim()),
              child: const Text('查阅学习'),
            ),
          ],
        ),
      );
      onCommand('skills');
      if (value != null && value.isNotEmpty) onCommand('learn $value');
    } finally {
      target.dispose();
    }
  }

  Future<void> _recover(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) async {
    var status = '未启动';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => MudDialogShell(
          palette: palette,
          title: '运功恢复',
          icon: Icons.favorite_border,
          content: Text(status, style: TextStyle(color: palette.muted)),
          actions: [
            OutlinedButton(
              onPressed: () {
                _loop?.cancel();
                _loop = null;
                setState(() => status = '已停止');
              },
              child: const Text('停止'),
            ),
            OutlinedButton(
              onPressed: () => onCommand('hp'),
              child: const Text('查看气血'),
            ),
            FilledButton(
              onPressed: () {
                _startLoop('exert recover;exert recover1', 30, onCommand);
                setState(() => status = '恢复中');
              },
              child: const Text('开始恢复'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _escape(
    BuildContext context,
    MudChromePalette palette,
    MudSnapshot snapshot,
    MudServerProfile? profile,
    ValueChanged<String> onCommand,
  ) async {
    final directions = <(String, String)>[];
    for (final exit in snapshot.room?.exits ?? const <String>[]) {
      final configured =
          mudEffectiveDirections(
            profile?.workbench.directions ?? const <MudDirectionDefinition>[],
          ).cast<MudDirectionDefinition?>().firstWhere(
            (item) => item!.matchesExit(exit),
            orElse: () => null,
          );
      directions.add((exit, configured?.command ?? exit));
    }
    if (directions.isEmpty) {
      await _commandMenu(
        context,
        palette,
        title: '逃跑',
        commands: const [
          MudCommand(id: 'look', label: '观察此间', command: 'look'),
        ],
        onCommand: onCommand,
      );
      return;
    }
    var selected = '';
    var status = '请选择出口，或按当前出口依次尝试。';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => MudDialogShell(
          palette: palette,
          title: '逃跑',
          icon: Icons.directions_run_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selected.isEmpty ? null : selected,
                items: [
                  const DropdownMenuItem(value: '', child: Text('依当前出口依次尝试')),
                  for (final item in directions)
                    DropdownMenuItem(value: item.$2, child: Text(item.$1)),
                ],
                onChanged: (value) => setState(() => selected = value ?? ''),
                decoration: const InputDecoration(
                  labelText: '离开方向',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Text(status, style: TextStyle(color: palette.muted)),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () {
                _loop?.cancel();
                setState(() => status = '已停止');
              },
              child: const Text('停止'),
            ),
            OutlinedButton(
              onPressed: () => onCommand('look'),
              child: const Text('观察此间'),
            ),
            FilledButton(
              onPressed: () {
                final commands = selected.isEmpty
                    ? [for (final item in directions) item.$2]
                    : [selected];
                _startSequence(commands, onCommand);
                setState(() => status = '正在尝试离开');
              },
              child: const Text('尝试离开'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _combat(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) => _commandMenu(
    context,
    palette,
    title: '战斗相关',
    commands: const [
      MudCommand(id: 'skills', label: '查阅武学', command: 'skills'),
      MudCommand(id: 'enable', label: '当前激发', command: 'enable'),
      MudCommand(id: 'combat_status', label: '战斗状态', command: 'hp'),
      MudCommand(id: 'recover', label: '恢复', command: '_recover'),
      MudCommand(
        id: 'combat_settings',
        label: '战斗设置',
        command: '_combat_settings',
      ),
      MudCommand(id: 'combat_script', label: '战斗脚本', command: '_combat_script'),
    ],
    onCommand: onCommand,
  );

  Future<void> _combatSettings(
    BuildContext context,
    MudChromePalette palette,
    ValueChanged<String> onCommand,
  ) => _commandMenu(
    context,
    palette,
    title: '战斗设置',
    commands: const [
      MudCommand(id: 'combatd', label: '隐藏战斗描述', command: 'set combatd'),
      MudCommand(id: 'skills', label: '查阅武学', command: 'skills'),
      MudCommand(id: 'enable', label: '查阅激发', command: 'enable'),
      MudCommand(id: 'hp', label: '查看状态', command: 'hp'),
    ],
    onCommand: onCommand,
  );

  Future<void> _commandMenu(
    BuildContext context,
    MudChromePalette palette, {
    required String title,
    required List<MudCommand> commands,
    required ValueChanged<String> onCommand,
  }) => showDialog<void>(
    context: context,
    builder: (ctx) => MudDialogShell(
      palette: palette,
      title: title,
      icon: Icons.bolt_outlined,
      content: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final command in commands)
            _xianlvButton(
              palette,
              label: command.label,
              onPressed: () {
                Navigator.of(ctx).pop();
                onCommand(command.command);
              },
            ),
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('返回'),
        ),
      ],
    ),
  );

  void _startLoop(String command, int rounds, ValueChanged<String> onCommand) {
    _loop?.cancel();
    var remaining = rounds;
    onCommand(command);
    remaining--;
    if (remaining <= 0) return;
    _loop = Timer.periodic(const Duration(seconds: 2), (_) {
      onCommand(command);
      remaining--;
      if (remaining <= 0) {
        _loop?.cancel();
        _loop = null;
      }
    });
  }

  void _startSequence(List<String> commands, ValueChanged<String> onCommand) {
    _loop?.cancel();
    var index = 0;
    if (commands.isEmpty) return;
    onCommand(commands[index++]);
    if (index >= commands.length) return;
    _loop = Timer.periodic(const Duration(milliseconds: 700), (_) {
      onCommand(commands[index++]);
      if (index >= commands.length) {
        _loop?.cancel();
        _loop = null;
      }
    });
  }
}

Widget _xianlvButton(
  MudChromePalette palette, {
  required String label,
  required VoidCallback onPressed,
}) => SizedBox(
  width: 124,
  height: 38,
  child: OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: palette.ink,
      side: BorderSide(color: palette.lineStrong),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  ),
);
