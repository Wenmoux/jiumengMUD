// [INPUT]: 已保存规则、脚本步骤编辑器、会话预演和方案库保存回调。
// [OUTPUT]: 触发条件、脚本步骤编排、命中行与捕获值诊断和限次规则的编辑表单。
// [POS]: 机枢触发器编辑页。预演不进入发送队列。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

String _triggerPreviewText(
  AutomationTrigger rule,
  TriggerPreview result,
  AutomationSource sampleSource,
) {
  final steps = result.steps;
  if (steps == null && !rule.acceptsSource(sampleSource)) {
    return '未匹配 · 规则监听${_sourceLabel(rule.source)}，样例来自${_sourceLabel(sampleSource)}';
  }
  final matched = result.hits.length;
  final conditions = [rule.pattern, ...rule.following];
  return [
    if (steps == null)
      '未匹配 · 等待第 ${matched + 1}/${conditions.length} 条条件「${conditions[matched]}」'
    else if (rule.manual || rule.intervalMs > 0)
      '模拟执行一次（未发送）'
    else
      '匹配成功（未发送）',
    for (final (index, hit) in result.hits.indexed)
      '条件 ${index + 1} · 第 ${hit.number} 行　${hit.text}',
    for (final (index, value) in result.captures.indexed)
      '%${index + 1} = ${value ?? '（未捕获）'}',
    if (steps != null && steps.isEmpty) '本次没有执行步骤',
    if (steps != null)
      for (final step in steps) step.startsWith('发送 ') ? '拟$step' : step,
  ].join('\n');
}

class _TriggerEditor extends StatefulWidget {
  const _TriggerEditor({
    required this.rule,
    required this.runtime,
    required this.save,
    this.remove,
  });
  final AutomationTrigger? rule;
  final SessionAutomation runtime;
  final Future<void> Function(AutomationTrigger) save;
  final Future<void> Function()? remove;
  @override
  State<_TriggerEditor> createState() => _TriggerEditorState();
}

class _TriggerEditorState extends State<_TriggerEditor> {
  late final existing = widget.rule;
  late final name = TextEditingController(text: existing?.name);
  late final pattern = TextEditingController(text: existing?.pattern);
  late final group = TextEditingController(text: existing?.group);
  late final following = TextEditingController(
    text: existing?.following.join('\n'),
  );
  late final script = TextEditingController(text: existing?.script);
  late final cooldown = TextEditingController(
    text: '${existing?.cooldownMs ?? 2000}',
  );
  late final interval = TextEditingController(
    text: '${existing?.intervalMs ?? 0}',
  );
  late final limit = TextEditingController(text: '${existing?.maxTimes ?? 0}');
  final sample = TextEditingController();
  final sampleFields = TextEditingController(text: '{}');
  late var source = existing?.source ?? AutomationSource.text;
  late var match = existing?.match ?? AutomationMatch.contains;
  late bool program = existing?.program != null;
  late var sampleSource = source == AutomationSource.all
      ? AutomationSource.text
      : source;
  late bool enabled = existing?.enabled ?? true;
  bool busy = false;
  String message = '';

  String get _module =>
      existing?.program == null ? 'main' : existing!.scriptModule;

  void _change(VoidCallback update) {
    setState(() {
      update();
      message = '';
    });
  }

  Future<void> _preview() async {
    final rule = _read();
    final fields = sampleSource == AutomationSource.structured
        ? jsonDecode(sampleFields.text)
        : const <String, Object?>{};
    if (fields is! Map<String, Object?>) {
      throw const FormatException('事件字段须为 JSON 对象');
    }
    final result = await widget.runtime.previewTrigger(
      rule,
      sample.text,
      sampleSource,
      fields: fields,
    );
    if (mounted) {
      setState(() => message = _triggerPreviewText(rule, result, sampleSource));
    }
  }

  Future<void> _editSteps() async {
    final result = await _automationSheet<String>(
      context,
      '编排执行步骤',
      (_) =>
          _ScriptBlockEditor(initial: script.text, module: _module, depth: 0),
    );
    if (!mounted || result == null || result == script.text) return;
    _change(() {
      script.text = result;
      program = true;
    });
  }

  AutomationTrigger _read() {
    final base =
        existing ??
        AutomationTrigger(name: '新触发器', pattern: '样例', script: 'look');
    int number(TextEditingController c) =>
        int.tryParse(c.text.trim()) ??
        (throw const FormatException('冷却、间隔及次数请填写整数'));
    return base.edited(
      standalone: existing?.program == null ? true : existing!.standalone,
      name: name.text.trim(),
      pattern: pattern.text,
      script: script.text,
      scriptModule: program ? _module : '',
      match: match,
      source: source,
      cooldownMs: number(cooldown),
      intervalMs: number(interval),
      maxTimes: number(limit),
      enabled: enabled,
      group: group.text.trim(),
      following: source == AutomationSource.structured || number(interval) != 0
          ? const []
          : following.text
                .split('\n')
                .map((line) => line.trim())
                .where((line) => line.isNotEmpty)
                .toList(),
    );
  }

  Future<void> _act(Future<void> Function() fn) async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => message = _automationError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    for (final c in [
      name,
      pattern,
      group,
      following,
      script,
      cooldown,
      interval,
      limit,
      sample,
      sampleFields,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(
    TextEditingController c,
    String label, {
    int lines = 1,
    bool numeric = false,
  }) => TextField(
    controller: c,
    enabled: !busy,
    maxLines: lines,
    onChanged: (_) {
      if (message.isNotEmpty) setState(() => message = '');
    },
    keyboardType: numeric ? TextInputType.number : null,
    decoration: InputDecoration(labelText: label),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _field(name, '名称'),
      _field(group, '分组（可留空）'),
      const SizedBox(height: 8),
      DropdownButtonFormField<AutomationMatch>(
        initialValue: match,
        decoration: const InputDecoration(labelText: '匹配方式'),
        items: const [
          DropdownMenuItem(value: AutomationMatch.contains, child: Text('包含')),
          DropdownMenuItem(value: AutomationMatch.exact, child: Text('完全一致')),
          DropdownMenuItem(value: AutomationMatch.regex, child: Text('正则')),
        ],
        onChanged: busy ? null : (next) => _change(() => match = next!),
      ),
      const SizedBox(height: 8),
      _source(
        source,
        '触发来源',
        (next) => _change(() {
          source = next!;
          sampleSource = source == AutomationSource.all
              ? AutomationSource.text
              : source;
        }),
      ),
      const SizedBox(height: 8),
      if (existing?.manual == true)
        const _Hint('手动步骤：仅在列表中点击运行时执行。')
      else
        _field(
          pattern,
          source == AutomationSource.structured ? '事件主题' : '首项匹配内容（定时可留空）',
        ),
      if (source != AutomationSource.structured && existing?.manual != true)
        _field(following, '后续有序条件（每行一项，最多七项）', lines: 3),
      const _Hint('包含、完全一致用 || 分开多个关键词。正则用 |。'),
      _field(cooldown, '冷却（毫秒）', numeric: true),
      const SizedBox(height: 8),
      if (existing?.manual != true)
        _field(interval, '定时间隔（毫秒；0 为消息触发）', numeric: true),
      const SizedBox(height: 8),
      _field(limit, '次数上限（0 为不限）', numeric: true),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('启用此规则'),
        value: enabled,
        onChanged: busy ? null : (next) => _change(() => enabled = next),
      ),
      if (existing?.program == null)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('条件脚本'),
          value: program,
          onChanged: busy
              ? null
              : (enabled) => _change(() => program = enabled),
        ),
      if (program || script.text.trim().isEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: busy ? null : _editSteps,
            icon: const Icon(Icons.format_list_numbered),
            label: const Text('编排执行步骤'),
          ),
        ),
      const SizedBox(height: 8),
      TextField(
        controller: script,
        enabled: !busy,
        maxLines: 5,
        onChanged: (_) => setState(() => message = ''),
        decoration: const InputDecoration(labelText: '执行步骤'),
      ),
      if (program)
        const _Hint(
          '用换行或分号分开指令。变量写作 @target，捕获组写作 %1。支持 #wa 1000、#var target 值、#if 条件 {指令} 和 #stop。',
        )
      else
        const _Hint(
          r'用换行或分号分开指令。支持 #wait 1000、#set target 值、#send 原样发送和 #stop。变量写作 ${target}，捕获组写作 $1 或 %1。',
        ),
      Wrap(
        spacing: 8,
        children: [
          FilledButton(
            onPressed: busy
                ? null
                : () => _act(() async {
                    await widget.save(_read());
                    _close();
                  }),
            child: const Text('保存规则'),
          ),
          if (widget.remove != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () => _act(() async {
                      if (await _confirmAutomationDelete(context, '删除触发器？')) {
                        await widget.remove!();
                        _close();
                      }
                    }),
              child: const Text('删除规则'),
            ),
        ],
      ),
      const Divider(height: 28),
      _source(
        sampleSource,
        '样例来源',
        (next) => _change(() => sampleSource = next!),
        allowAll: false,
      ),
      const SizedBox(height: 8),
      _field(sample, '样例文字', lines: 3),
      if (sampleSource == AutomationSource.structured)
        _field(sampleFields, '事件字段 JSON', lines: 3)
      else if (existing?.manual != true)
        const _Hint('可以粘贴多行回执，最多 32 行。显示首次匹配和拟执行的步骤。'),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: busy ? null : () => _act(_preview),
          child: const Text('预演，不发送'),
        ),
      ),
      if (message.isNotEmpty) SelectableText(message),
    ],
  );

  Widget _source(
    AutomationSource value,
    String label,
    ValueChanged<AutomationSource?> onChanged, {
    bool allowAll = true,
  }) => DropdownButtonFormField<AutomationSource>(
    key: ValueKey((label, value)),
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final option in AutomationSource.values)
        if (allowAll || option != AutomationSource.all)
          DropdownMenuItem(value: option, child: Text(_sourceLabel(option))),
    ],
    onChanged: busy ? null : onChanged,
  );
}
