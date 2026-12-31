// [INPUT]: 本次启程的次数、超时重跑选项及运行锁定状态。
// [OUTPUT]: 运行次数校验、单次与持续快捷选择、超时策略开关。
// [POS]: 阶段方案和脚本共用的本次运行设置。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

int _runLimit(String text) {
  final value = int.tryParse(text.trim(), radix: 10);
  if (value == null || value < 0 || value > 10000) {
    throw const FormatException('运行次数请填 0 至 10000 的整数');
  }
  return value;
}

class _RunOptions extends StatelessWidget {
  const _RunOptions({
    required this.controller,
    required this.enabled,
    required this.retry,
    required this.onRetry,
  });
  final TextEditingController controller;
  final bool enabled, retry;
  final ValueChanged<bool> onRetry;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: Jianghu.tileDecoration(context),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '运行次数',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder(
                valueListenable: controller,
                builder: (context, value, _) => Row(
                  children: [
                    for (final (count, label) in const [
                      ('1', '单次'),
                      ('0', '持续'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: ChoiceChip(
                          label: Text(label),
                          selected: value.text == count,
                          showCheckmark: false,
                          onSelected: enabled
                              ? (_) => controller.text = count
                              : null,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('超时重跑'),
            subtitle: const Text('0 次持续运行，超时不计次数'),
            value: retry,
            onChanged: enabled ? onRetry : null,
          ),
        ],
      ),
    ),
  );
}
