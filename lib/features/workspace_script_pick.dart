// [INPUT]: 原包选项声明、已启动参数和表单保存回调。
// [OUTPUT]: 单选或按点击顺序编号的多选字段，以及运行中的只读选项。
// [POS]: 脚本任务详情和分组启动弹窗共用选择字段。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _ScriptPickField extends StatelessWidget {
  const _ScriptPickField({
    super.key,
    required this.pick,
    required this.title,
    required this.busy,
    required this.active,
    required this.current,
    required this.onSaved,
  });

  final ScriptPick pick;
  final String title;
  final bool busy, active;
  final String? current;
  final ValueChanged<String> onSaved;

  @override
  Widget build(BuildContext context) => FormField<List<String>>(
    initialValue: current?.split('|') ?? const [],
    enabled: !busy,
    validator: (items) => pick.validate(items?.join('|')),
    onSaved: (items) {
      if (items != null && items.isNotEmpty) onSaved(items.join('|'));
    },
    builder: (field) {
      final selected = field.value ?? const <String>[];
      void change(List<String> next) {
        field.didChange(next);
        if (field.hasError) field.validate();
      }

      Widget option(String label, String value) {
        final index = selected.indexOf(value);
        return FilterChip(
          label: Text(label),
          selected: index >= 0,
          showCheckmark: !pick.multiple,
          visualDensity: VisualDensity.compact,
          avatar: pick.multiple && index >= 0
              ? CircleAvatar(child: FittedBox(child: Text('${index + 1}')))
              : null,
          onSelected: busy
              ? null
              : (add) => change([
                  if (pick.multiple) ...selected.where((v) => v != value),
                  if (add) value,
                ]),
        );
      }

      final labels = {for (final e in pick.choices.entries) e.value: e.key};
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (!busy)
                TextButton(
                  onPressed: selected.isEmpty ? null : () => change(const []),
                  child: const Text('清空'),
                ),
            ],
          ),
          if (active)
            Text('本次选择：${selected.map((v) => labels[v] ?? v).join(' → ')}')
          else ...[
            _Hint(
              pick.multiple ? '按点选顺序执行 · 已选 ${selected.length} 项' : '请选择一项',
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final entry in pick.choices.entries)
                  option(entry.key, entry.value),
              ],
            ),
          ],
          if (field.errorText case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      );
    },
  );
}
