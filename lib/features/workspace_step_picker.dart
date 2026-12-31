// [INPUT]: 共享步骤类型、名称和脚本示例。
// [OUTPUT]: 分类或搜索后返回待新增的步骤类型。
// [POS]: 脚本任务和普通触发器共用的动作选择页。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _StepPicker extends StatefulWidget {
  const _StepPicker();

  @override
  State<_StepPicker> createState() => _StepPickerState();
}

class _StepPickerState extends State<_StepPicker> {
  String _query = '';

  (String, IconData) _group(_StepKind kind) => switch (kind) {
    _StepKind.order ||
    _StepKind.luaCall ||
    _StepKind.wait ||
    _StepKind.route ||
    _StepKind.invoke ||
    _StepKind.note => ('指令与路线', Icons.directions_walk),
    _StepKind.condition ||
    _StepKind.cases ||
    _StepKind.repeat ||
    _StepKind.whileLoop ||
    _StepKind.untilLoop ||
    _StepKind.breakLoop ||
    _StepKind.each => ('判断与循环', Icons.account_tree_outlined),
    _StepKind.input ||
    _StepKind.pick ||
    _StepKind.assign ||
    _StepKind.add ||
    _StepKind.math ||
    _StepKind.append ||
    _StepKind.clear => ('参数与变量', Icons.tune),
    _StepKind.toggle ||
    _StepKind.interval ||
    _StepKind.reset ||
    _StepKind.delay => ('监听与计时', Icons.timer_outlined),
    _StepKind.complete ||
    _StepKind.timeout ||
    _StepKind.stop ||
    _StepKind.finish => ('完成与停止', Icons.flag_outlined),
    _StepKind.raw => ('高级', Icons.code),
  };

  @override
  Widget build(BuildContext context) {
    final categories = <(String, IconData), List<_StepKind>>{};
    for (final kind in _StepKind.values) {
      final group = _group(kind);
      if ('${group.$1} ${kind.label} ${kind.example}'.toLowerCase().contains(
        _query,
      )) {
        (categories[group] ??= []).add(kind);
      }
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: '搜索操作或指令',
          ),
          onChanged: (text) =>
              setState(() => _query = text.trim().toLowerCase()),
        ),
        if (categories.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('没有找到对应操作')),
        for (final group in categories.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 8),
            child: Row(
              children: [
                Icon(group.key.$2, color: Jianghu.gold(context), size: 19),
                const SizedBox(width: 6),
                Text(
                  group.key.$1,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final kind in group.value)
                OutlinedButton(
                  onPressed: () => Navigator.pop(context, kind),
                  child: Text(kind.label),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
