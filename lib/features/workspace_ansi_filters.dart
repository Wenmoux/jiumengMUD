// [INPUT]: ANSI 端点过滤选项、有序消息及已解析的本人角色名。
// [OUTPUT]: 连续段显示过滤、本人保护和三个可恢复显示的开关。
// [POS]: 仅过滤显示；保存成功后通知工作台，原始收包和 ZJ 不改变。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceAnsiFilters on _WorkspaceState {
  List<T> _ansiVisible<T>(List<T> messages, String Function(T) text) =>
      ansiFilters.hidesMessages
      ? ansiVisibleMessages(
          messages,
          text,
          ansiFilters,
          account: widget.session.ansiPlayerAccount,
          selfNames: widget.session.statusValues
              .where(
                (value) => const {'姓名', '名字', '角色名'}.any(value.name.startsWith),
              )
              .map((value) => visibleText(value.value)),
        )
      : messages;
  Widget _ansiFilterSettings() {
    final scope = widget.session.ansiShortcutScope();
    return _AnsiFilterSettings(
      initial: ansiFilters,
      save: (options) async {
        await ClientPreferences.instance.saveAnsiFilters(scope, options);
        if (mounted && scope == widget.session.ansiShortcutScope()) {
          _refresh(() => ansiFilters = options);
        }
      },
    );
  }
}

class _AnsiFilterSettings extends StatefulWidget {
  const _AnsiFilterSettings({required this.initial, required this.save});
  final AnsiFilterOptions initial;
  final Future<void> Function(AnsiFilterOptions) save;
  @override
  State<_AnsiFilterSettings> createState() => _AnsiFilterSettingsState();
}

class _AnsiFilterSettingsState extends State<_AnsiFilterSettings> {
  late AnsiFilterOptions options = widget.initial;
  late final names = TextEditingController(text: options.selfNames);
  bool saving = false;
  String? error;
  @override
  void dispose() {
    names.dispose();
    super.dispose();
  }

  Future<void> update(AnsiFilterOptions next) async {
    if (saving) return;
    next = next.copyWith(selfNames: names.text.trim());
    if (next.selfNames.length > 120 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(next.selfNames)) {
      setState(() => error = '角色名须为 120 字以内的单行文字');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save(next);
      if (mounted) setState(() => options = next);
    } on Object {
      if (mounted) setState(() => error = '保存失败，请重试');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('只隐藏本地显示，关闭开关可恢复当前保留的消息。'),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('ansi-self-names'),
          controller: names,
          enabled: !saving,
          maxLength: 120,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => update(options),
          decoration: const InputDecoration(
            labelText: '本人中文角色名',
            hintText: '多个名字用逗号分隔，避免误隐藏自己的消息',
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: saving ? null : () => update(options),
            child: const Text('保存角色名'),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('ansi-filter-rewards'),
          contentPadding: EdgeInsets.zero,
          title: const Text('隐藏他人奖励'),
          value: options.rewards,
          onChanged: saving
              ? null
              : (v) => update(options.copyWith(rewards: v)),
        ),
        SwitchListTile(
          key: const ValueKey('ansi-filter-questions'),
          contentPadding: EdgeInsets.zero,
          title: const Text('隐藏他人询问'),
          value: options.questions,
          onChanged: saving
              ? null
              : (v) => update(options.copyWith(questions: v)),
        ),
        SwitchListTile(
          key: const ValueKey('ansi-filter-battle'),
          contentPadding: EdgeInsets.zero,
          title: const Text('隐藏他人战斗、恢复信息'),
          value: options.battle,
          onChanged: saving ? null : (v) => update(options.copyWith(battle: v)),
        ),
        const Text(
          '以“你/您”称呼、账号或填写的角色名涉及的消息保留。未知句式保留；三项默认关闭，按区服保存。',
          style: TextStyle(fontSize: 12),
        ),
        if (saving) const Text('正在保存…'),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
  );
}
