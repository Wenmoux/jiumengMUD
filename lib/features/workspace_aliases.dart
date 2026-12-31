// [INPUT]: 当前角色别名库、规则分组和命令展开器。
// [OUTPUT]: 别名编辑、预检、启停与分享入口。
// [POS]: 机枢自动化的输入别名视图，共用账号方案库。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _AliasSettings extends StatefulWidget {
  const _AliasSettings({required this.session});
  final GameSession session;

  @override
  State<_AliasSettings> createState() => _AliasSettingsState();
}

class _AliasSettingsState extends State<_AliasSettings> {
  late final scope = widget.session.automationScope;
  late final storage = AutomationStorage(scope ?? 'demo');
  List<AutomationAlias> aliases = const [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await storage.readAliases();
      if (mounted) setState(() => aliases = saved);
    } catch (failure) {
      if (mounted) setState(() => error = _automationError(failure));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _save(List<AutomationAlias> next) async {
    if (scope != widget.session.automationScope) {
      throw const FormatException('角色已切换，请重新打开别名页');
    }
    await storage.saveAliases(next);
    if (scope != widget.session.automationScope) return;
    widget.session.updateAutomationAliases(next);
    if (mounted) setState(() => aliases = List.unmodifiable(next));
  }

  void _edit([AutomationAlias? existing]) => _automationSheet<void>(
    context,
    existing == null ? '新建别名' : '编辑别名',
    (_) => _AliasEditor(
      alias: existing,
      variables: widget.session.automation.aliasVariables,
      save: (alias) =>
          _save([...aliases.where((item) => item.id != alias.id), alias]),
      remove: existing == null
          ? null
          : () => _save([...aliases.where((item) => item.id != existing.id)]),
    ),
  );

  Future<void> _transfer() => _automationSheet<void>(
    context,
    '别名导入与导出',
    (_) => _AutomationTransfer(
      robots: false,
      aliases: true,
      availableRules: 0,
      initial: encodeAutomationAliases(aliases),
      save: (text) async {
        if (scope != widget.session.automationScope) {
          throw const FormatException('角色已切换，请重新打开别名页');
        }
        await storage.mergeImported(
          aliases: decodeAutomationAliases(text)
              .map((alias) => alias.edited(enabled: false)),
        );
        final saved = await storage.readAliases();
        if (scope != widget.session.automationScope) return;
        widget.session.updateAutomationAliases(saved);
        if (mounted) setState(() => aliases = saved);
      },
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Wrap(
        spacing: 8,
        children: [
          FilledButton.tonal(
            onPressed: loading ? null : () => _edit(),
            child: const Text('新建别名'),
          ),
          TextButton(
            onPressed: loading ? null : _transfer,
            child: const Text('导入与导出'),
          ),
        ],
      ),
      const _Hint('别名先展开为游戏命令，再经共享队列发送。导入后逐项启用。'),
      if (loading) const LinearProgressIndicator(),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      for (final alias in aliases)
        ListTile(
          title: Text(alias.name),
          subtitle: Text(
            '${alias.enabled ? '启用' : '停用'} · ${alias.pattern}'
            '${alias.group.isEmpty ? '' : ' · ${alias.group}'}',
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => _edit(alias),
        ),
      if (!loading && aliases.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('暂无别名'),
        ),
    ],
  );
}

class _AliasEditor extends StatefulWidget {
  const _AliasEditor({
    required this.alias,
    required this.variables,
    required this.save,
    this.remove,
  });
  final AutomationAlias? alias;
  final Map<String, String> variables;
  final Future<void> Function(AutomationAlias) save;
  final Future<void> Function()? remove;

  @override
  State<_AliasEditor> createState() => _AliasEditorState();
}

class _AliasEditorState extends State<_AliasEditor> {
  late final name = TextEditingController(text: widget.alias?.name);
  late final pattern = TextEditingController(text: widget.alias?.pattern);
  late final group = TextEditingController(text: widget.alias?.group);
  late final commands = TextEditingController(
    text: widget.alias?.commands.join('\n'),
  );
  final sample = TextEditingController();
  late var match = widget.alias?.match ?? AutomationMatch.exact;
  late bool enabled = widget.alias?.enabled ?? true;
  bool busy = false;
  String message = '';

  AutomationAlias _read() => AutomationAlias(
    id: widget.alias?.id,
    name: name.text.trim(),
    pattern: pattern.text,
    group: group.text.trim(),
    match: match,
    enabled: enabled,
    commands: commands.text
        .split('\n')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty),
  );

  Future<void> _act(Future<void> Function() action) async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => message = _automationError(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [name, pattern, group, commands, sample]) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int lines = 1,
  }) => TextField(
    controller: controller,
    enabled: !busy,
    maxLines: lines,
    decoration: InputDecoration(labelText: label),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _field(name, '名称'),
      _field(group, '分组（可留空）'),
      DropdownButtonFormField<AutomationMatch>(
        initialValue: match,
        decoration: const InputDecoration(labelText: '匹配方式'),
        items: const [
          DropdownMenuItem(value: AutomationMatch.exact, child: Text('完全一致')),
          DropdownMenuItem(value: AutomationMatch.regex, child: Text('正则')),
        ],
        onChanged: busy ? null : (value) => setState(() => match = value!),
      ),
      _field(pattern, '输入匹配'),
      _field(commands, '展开命令（一行一条）', lines: 5),
      const _Hint(r'正则可捕获参数。例如 ^查看 (.+)$ 对应 look $1。命令可读取 ${room} 和已抓取变量。'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('启用别名'),
        value: enabled,
        onChanged: busy ? null : (value) => setState(() => enabled = value),
      ),
      Wrap(
        spacing: 8,
        children: [
          FilledButton(
            onPressed: busy
                ? null
                : () => _act(() async {
                    await widget.save(_read());
                    if (mounted) Navigator.pop(this.context);
                  }),
            child: const Text('保存别名'),
          ),
          if (widget.remove != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () => _act(() async {
                      if (await _confirmAutomationDelete(context, '删除别名？')) {
                        await widget.remove!();
                        if (mounted) Navigator.pop(this.context);
                      }
                    }),
              child: const Text('删除别名'),
            ),
        ],
      ),
      const Divider(height: 28),
      _field(sample, '样例输入'),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: busy
              ? null
              : () => _act(() async {
                  final result = await expandAutomationAliases(
                    [_read().edited(enabled: true)],
                    sample.text,
                    variables: widget.variables,
                  );
                  if (mounted) {
                    setState(
                      () => message = result == null
                          ? '未匹配'
                          : '展开成功（未发送）\n${result.join('\n')}',
                    );
                  }
                }),
          child: const Text('预演，不发送'),
        ),
      ),
      if (message.isNotEmpty) SelectableText(message),
    ],
  );
}
