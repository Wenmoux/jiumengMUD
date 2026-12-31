// [INPUT]: 步骤模型、脚本原文、模块、编译器语句边界和父级草稿回调。
// [OUTPUT]: 步骤时间线、增删排序、路线、扩展调用、嵌套循环和原文切换。
// [POS]: 规则编辑器的步骤分部。未知结构保留原文，提交使用运行时编译器预检。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

enum _StepKind {
  order('发送指令', 'look'),
  luaCall('扩展函数', '%%main::function("参数")'),
  route('设置路线', 'trip={"fly yz;#2 n;w"}'),
  invoke('执行变量', '#run @trip'),
  wait('等待时间', '#wa 1000'),
  condition('条件分支', '#if @count>0 {look} {}'),
  cases('多路分支', '#casedo @mode {1:look} {:hp}'),
  repeat('重复执行', '#loop 2 {look}'),
  whileLoop('条件循环', '#while @count<3 {#add count 1}'),
  untilLoop('循环直到', '#until @count>=3 {#add count 1}'),
  breakLoop('退出循环', '#break'),
  each('遍历列表', '#forall @items {look %i}'),
  assign('设置变量', '#var count 0'),
  add('累加变量', '#add count 1'),
  math('计算变量', '#math count @count+1'),
  append('追加列表', '#additem items %1'),
  clear('清空变量', '#unvar items'),
  input('启动参数', '#pr target 目标代号'),
  pick('选项列表', 'items = %pick("选择项目", 0, 第一项:one, 第二项:two)'),
  toggle('开关控制', '#t+ 任务'),
  interval('修改计时', '#ts 5 计时器'),
  reset('重置计时', '#tz 计时器'),
  delay('倒计时', '#buff 1 5 {look}'),
  note('显示提示', '#sh 任务开始'),
  stop('停止本段', '#stop'),
  complete('完成一轮', '#complete'),
  timeout('本轮超时', '#timeout'),
  finish('结束任务', '#finish'),
  raw('原文步骤', '');

  const _StepKind(this.label, this.example);
  final String label, example;
}

// scriptStatements 会消去注释并合并跨行块。只在可无损定位时拆分，
// 保留每个未编辑步骤的原始文本；不能定位的整段始终允许原文编辑。
List<String> _editableSteps(String source) {
  if (source.trim().isEmpty) return [];
  final statements = scriptStatements(source);
  if (statements.isEmpty) return [source];
  final rows = <String>[];
  final masked = source.replaceAllMapped(
    RegExp(r'/\*.*?\*/|//[^\r\n]*', dotAll: true),
    (match) => ' ' * (match.end - match.start),
  );
  void keepNotes(String gap) {
    final rest = gap.replaceFirst(RegExp(r'^[;\s]+'), '').trimRight();
    if (rest.isNotEmpty) rows.add(rest);
  }

  var from = 0;
  for (final statement in statements) {
    final start = masked.indexOf(statement, from);
    if (start < 0) return [source];
    final prefix = masked.substring(from, start);
    if (!RegExp(r'^[;\s]*$').hasMatch(prefix)) return [source];
    keepNotes(source.substring(from, start));
    rows.add(source.substring(start, start + statement.length));
    from = start + statement.length;
  }
  if (!RegExp(r'^[;\s]*$').hasMatch(masked.substring(from))) return [source];
  keepNotes(source.substring(from));
  if (!listEquals(scriptStatements(rows.join('\n')), statements))
    return [source];
  return rows;
}

class _ScriptStepList extends StatefulWidget {
  const _ScriptStepList({
    required this.controller,
    required this.module,
    required this.changed,
    this.depth = 0,
  });
  final TextEditingController controller;
  final String module;
  final VoidCallback changed;
  final int depth;

  @override
  State<_ScriptStepList> createState() => _ScriptStepListState();
}

class _ScriptStepListState extends State<_ScriptStepList> {
  List<String> _rows = [];
  bool _raw = false;
  final _undo = <String>[];
  final _redo = <String>[];
  String? _beforeRaw;
  String _error = '';
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _read() {
    try {
      _rows = _editableSteps(widget.controller.text);
      _raw = false;
      _error = '';
    } on FormatException catch (error) {
      _raw = true;
      _error = error.message;
    }
  }

  void _remember(String text) {
    _undo.add(text);
    if (_undo.length > 20) _undo.removeAt(0);
    _redo.clear();
  }

  void _history(bool undo) {
    setState(() {
      (undo ? _redo : _undo).add(widget.controller.text);
      widget.controller.text = (undo ? _undo : _redo).removeLast();
      _read();
    });
    widget.changed();
  }

  void _change(VoidCallback edit) {
    setState(() {
      _remember(widget.controller.text);
      edit();
      widget.controller.text = _rows.join('\n');
      _error = '';
    });
    widget.changed();
  }

  Future<void> _edit({int? index, _StepKind? kind}) async {
    final source = index == null ? kind!.example : _rows[index];
    final result = await _automationSheet<String>(
      context,
      index == null ? '新增${kind!.label}' : '编辑步骤 ${index + 1}',
      (_) => _StepFields(
        source: source,
        module: widget.module,
        depth: widget.depth,
        fresh: index == null,
      ),
    );
    if (!mounted || result == null || index != null && result == source) return;
    _change(() {
      if (index != null) _rows.removeAt(index);
      _rows.insertAll(index ?? _rows.length, _editableSteps(result));
    });
    if (index == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  Future<void> _action(int index, String action) async {
    switch (action) {
      case 'copy':
        _change(() => _rows.insert(index + 1, _rows[index]));
      case 'up':
        _move(index, index - 1);
      case 'down':
        _move(index, index + 1);
      case 'delete':
        final remove = await _confirmAutomationDelete(
          context,
          '删除第 ${index + 1} 步？',
        );
        if (mounted && remove) _change(() => _rows.removeAt(index));
    }
  }

  void _move(int from, int to) =>
      _change(() => _rows.insert(to, _rows.removeAt(from)));

  Widget _tile(int index) {
    final text = _rows[index];
    final draft = _StepDraft.parse(text);
    final kind = draft.kind;
    return Stack(
      key: ValueKey(index),
      children: [
        if (index < _rows.length - 1)
          Positioned(
            left: 27,
            top: 34,
            bottom: 0,
            child: Container(width: 1, color: Jianghu.line(context)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Tooltip(
                  message: '拖动调整第 ${index + 1} 步',
                  child: Container(
                    width: 34,
                    height: 34,
                    margin: const EdgeInsets.only(top: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Jianghu.bronzeTint(context),
                      shape: BoxShape.circle,
                      border: Border.all(color: Jianghu.line(context)),
                    ),
                    child: Text(
                      '${index + 1}',
                      style: TextStyle(color: Jianghu.gold(context)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DecoratedBox(
                  decoration: Jianghu.panelDecoration(context),
                  child: ListTile(
                    contentPadding: const EdgeInsets.only(left: 12, right: 2),
                    leading: Icon(
                      _stepIcon(kind),
                      size: 19,
                      color: Jianghu.gold(context),
                    ),
                    title: Text(kind.label),
                    subtitle: Text(
                      draft.summary,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _edit(index: index),
                    trailing: PopupMenuButton<String>(
                      tooltip: '步骤操作',
                      onSelected: (action) => _action(index, action),
                      itemBuilder: (_) => [
                        if (index > 0)
                          const PopupMenuItem(value: 'up', child: Text('上移一步')),
                        if (index < _rows.length - 1)
                          const PopupMenuItem(
                            value: 'down',
                            child: Text('下移一步'),
                          ),
                        const PopupMenuItem(value: 'copy', child: Text('复制步骤')),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('删除步骤'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!_raw)
              TextButton.icon(
                onPressed: () async {
                  final kind = await _automationSheet<_StepKind>(
                    context,
                    '新增步骤',
                    (_) => const _StepPicker(),
                  );
                  if (mounted && kind != null) await _edit(kind: kind);
                },
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新增步骤'),
              ),
            TextButton.icon(
              onPressed: () => setState(() {
                if (_raw) {
                  if (_beforeRaw case final old?
                      when old != widget.controller.text)
                    _remember(old);
                  _beforeRaw = null;
                  _read();
                } else {
                  _beforeRaw = widget.controller.text;
                  _raw = true;
                }
              }),
              icon: Icon(
                _raw ? Icons.format_list_numbered : Icons.code,
                size: 17,
              ),
              label: Text(_raw ? '步骤列表' : '编辑原文'),
            ),
            if (!_raw) ...[
              IconButton(
                tooltip: '撤销',
                visualDensity: VisualDensity.compact,
                onPressed: _undo.isEmpty ? null : () => _history(true),
                icon: const Icon(Icons.undo),
              ),
              IconButton(
                tooltip: '重做',
                visualDensity: VisualDensity.compact,
                onPressed: _redo.isEmpty ? null : () => _history(false),
                icon: const Icon(Icons.redo),
              ),
            ],
          ],
        ),
      ),
      if (_error.isNotEmpty) _scriptEditorError(_error),
      Expanded(
        child: _raw
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: TextField(
                  controller: widget.controller,
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => widget.changed(),
                  decoration: const InputDecoration(
                    labelText: '脚本原文',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              )
            : _rows.isEmpty
            ? const Center(child: Text('添加第一步，或粘贴脚本原文'))
            : ReorderableListView.builder(
                scrollController: _scroll,
                buildDefaultDragHandles: false,
                itemCount: _rows.length,
                itemBuilder: (_, index) => _tile(index),
                onReorderItem: _move,
              ),
      ),
    ],
  );
}

class _StepFields extends StatefulWidget {
  const _StepFields({
    required this.source,
    required this.module,
    required this.depth,
    required this.fresh,
  });
  final String source, module;
  final int depth;
  final bool fresh;

  @override
  State<_StepFields> createState() => _StepFieldsState();
}

class _StepFieldsState extends State<_StepFields> {
  late final _draft = _StepDraft.parse(widget.source);
  late final _kind = _draft.kind;
  late final _values = [
    for (final text in _draft.values) TextEditingController(text: text),
  ];
  late var _action = _draft.tag;
  late var _multiple = _draft.multiple;
  final _retired = <TextEditingController>[];
  String _error = '';

  @override
  void dispose() {
    for (final controller in [..._values, ..._retired]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _apply() {
    try {
      final values = [for (final c in _values) c.text];
      final unchanged =
          listEquals(values, _draft.values) &&
          _action == _draft.tag &&
          _multiple == _draft.multiple;
      final source = unchanged
          ? widget.source
          : _draft.write(values, _action, _multiple);
      if (source.trim().isEmpty) throw const FormatException('请填写步骤内容');
      if (_kind == _StepKind.pick && !unchanged) {
        if (values.skip(2).any((value) => value.trim().isEmpty)) {
          throw const FormatException('请填写每个选项的名称和值');
        }
        final pick = ScriptPick.parse(
          source.substring(source.indexOf('=') + 1).trim(),
        );
        if (pick == null || pick.choices.length != (values.length - 2) ~/ 2) {
          throw const FormatException('请检查选项名称和值');
        }
      }
      final steps = scriptStatements(source);
      if (_kind != _StepKind.raw && steps.length != 1) {
        throw const FormatException('请一次填写一个步骤，多条可用原文编辑');
      }
      // 内层 %i、方向和循环参数只有在原外层中才有意义，整条规则在应用时编译。
      if (widget.depth == 0 && widget.module.isNotEmpty && steps.isNotEmpty) {
        ScriptProgram.compile(widget.module, source);
      }
      Navigator.pop(context, source);
    } catch (error) {
      setState(() => _error = _automationError(error));
    }
  }

  Widget _field(int index, String label, {String? hint, int lines = 1}) =>
      TextField(
        key: ObjectKey(_values[index]),
        controller: _values[index],
        minLines: lines == 1 ? 1 : math.min(lines, 3),
        maxLines: lines,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: label,
          helperText: hint,
          helperMaxLines: 3,
          alignLabelWithHint: lines > 1,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      );

  Future<void> _nested(int index, String label) async {
    final value = await _automationSheet<String>(
      context,
      label,
      (_) => _ScriptBlockEditor(
        initial: _values[index].text,
        module: widget.module,
        depth: widget.depth + 1,
      ),
    );
    if (mounted && value != null) setState(() => _values[index].text = value);
  }

  Widget _body(int index, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      _field(index, label, lines: 5),
      if (widget.depth < 8)
        TextButton.icon(
          onPressed: () => _nested(index, label),
          icon: const Icon(Icons.format_list_numbered, size: 16),
          label: const Text('逐项编辑'),
        ),
    ],
  );

  void _movePair(int index, int target) {
    setState(() {
      final pair = _values.sublist(index, index + 2);
      _values.removeRange(index, index + 2);
      _values.insertAll(target, pair);
    });
  }

  List<Widget> _pairs({required bool options}) {
    final first = options ? 2 : 1;
    final noun = options ? '选项' : '分支';
    final count = (_values.length - first) ~/ 2;
    return [
      for (var i = first; i < _values.length; i += 2)
        DecoratedBox(
          key: ObjectKey(_values[i]),
          decoration: Jianghu.tileDecoration(context),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('$noun ${(i - first) ~/ 2 + 1}')),
                    if (i > first)
                      IconButton(
                        tooltip: '上移',
                        icon: const Icon(Icons.arrow_upward, size: 17),
                        onPressed: () => _movePair(i, i - 2),
                      ),
                    if (i + 2 < _values.length)
                      IconButton(
                        tooltip: '下移',
                        icon: const Icon(Icons.arrow_downward, size: 17),
                        onPressed: () => _movePair(i, i + 2),
                      ),
                    if (count > 1)
                      IconButton(
                        tooltip: '删除$noun',
                        icon: const Icon(Icons.remove_circle_outline, size: 17),
                        onPressed: () async {
                          final ok = await _confirmAutomationDelete(
                            context,
                            '删除$noun ${(i - first) ~/ 2 + 1}？',
                          );
                          if (!mounted || !ok) return;
                          setState(() {
                            _retired.addAll(_values.sublist(i, i + 2));
                            _values.removeRange(i, i + 2);
                          });
                        },
                      ),
                  ],
                ),
                _field(
                  i,
                  options ? '选项名称' : '匹配值',
                  hint: !options && i + 2 == _values.length && count > 1
                      ? '留空作为默认分支'
                      : null,
                ),
                if (options) _field(i + 1, '选项值') else _body(i + 1, '执行动作'),
              ],
            ),
          ),
        ),
      OutlinedButton.icon(
        onPressed: count >= (options ? 64 : 80)
            ? null
            : () {
                setState(() {
                  final insert =
                      !options &&
                          count > 1 &&
                          _values[_values.length - 2].text.trim().isEmpty
                      ? _values.length - 2
                      : _values.length;
                  _values.insertAll(insert, [
                    TextEditingController(),
                    TextEditingController(),
                  ]);
                });
              },
        icon: const Icon(Icons.add),
        label: Text('增加$noun'),
      ),
    ];
  }

  List<Widget> _fields() => switch (_kind) {
    _StepKind.route => [
      _field(0, '路线变量名'),
      _field(
        1,
        '路线内容',
        hint: '例如 fly yz;#2 n;#wa 500;w。设置后用「执行变量」调用。',
        lines: 3,
      ),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _values[1],
        builder: (_, value, _) {
          try {
            return Text(approachLabel(parseApproach(value.text)));
          } on FormatException catch (error) {
            return _scriptEditorError(error.message);
          }
        },
      ),
    ],
    _StepKind.invoke => [_field(0, '执行变量名', hint: '填写已设置的路线或指令变量名，例如 trip')],
    _StepKind.order => [_field(0, '游戏指令', hint: '填写一条指令，可引用 @变量 或 %1 等匹配结果')],
    _StepKind.luaCall => [
      _field(
        0,
        '函数调用',
        hint: '例如 %%main::calculate(@count)。参数可引用变量或匹配结果。',
        lines: 3,
      ),
    ],
    _StepKind.wait => [
      _field(0, '等待毫秒', hint: '留空等待 1 秒'),
      _field(1, '继续条件（可选）', hint: '等待结束时判断，例如 @ready=1。不成立时停止本段。'),
    ],
    _StepKind.condition => [
      _field(0, '判断条件', hint: '例如 @count>0 或 %1="成功"'),
      _body(1, '成立时执行'),
      _body(2, '否则执行（可留空）'),
    ],
    _StepKind.cases => [
      _field(0, '判断内容', hint: '填写变量或表达式，例如 @mode'),
      ..._pairs(options: false),
    ],
    _StepKind.repeat => [_field(0, '重复次数', hint: '1 至 50'), _body(1, '每次执行')],
    _StepKind.whileLoop => [
      _field(0, '继续循环的条件', hint: '例如 @count<3。每次执行前判断，不成立时继续后面的步骤。'),
      _body(1, '循环执行'),
    ],
    _StepKind.untilLoop => [
      _field(0, '结束循环的条件', hint: '例如 @count>=3。每次执行后判断，成立时继续后面的步骤。'),
      _body(1, '循环执行'),
    ],
    _StepKind.breakLoop => [const _Hint('结束所有循环，执行完本次动作后继续后面的步骤。')],
    _StepKind.each => [
      _field(0, '列表内容', hint: '例如 @items 或 apple|pear，用 %i 引用当前项'),
      _body(1, '逐项执行'),
    ],
    _StepKind.assign ||
    _StepKind.add ||
    _StepKind.math ||
    _StepKind.append ||
    _StepKind.input => [
      _field(0, '变量名称', hint: '不含 @，例如 count'),
      _field(1, switch (_kind) {
        _StepKind.input => '启程时显示的提示',
        _StepKind.math => '计算公式',
        _StepKind.append => '追加内容',
        _StepKind.add => '增加数值',
        _ => '变量值',
      }),
    ],
    _StepKind.clear => [_field(0, '变量名称')],
    _StepKind.pick => [
      _field(0, '变量名称'),
      _field(1, '选择提示'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('允许多选'),
        subtitle: Text(_multiple ? '按点选顺序组成列表' : '只选择一项'),
        value: _multiple,
        onChanged: (v) => setState(() => _multiple = v),
      ),
      ..._pairs(options: true),
    ],
    _StepKind.toggle => [
      DropdownButtonFormField<String>(
        initialValue: _action,
        decoration: const InputDecoration(labelText: '操作方式'),
        items: [
          for (final e in _StepDraft.controls.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) {
          if (v != null) setState(() => _action = v);
        },
      ),
      _field(0, '操作目标', hint: '填写相应的分组、规则名称、模块或计时编号'),
    ],
    _StepKind.interval => [_field(0, '间隔秒数'), _field(1, '计时编号')],
    _StepKind.reset => [_field(0, '计时编号')],
    _StepKind.delay => [
      _field(0, '倒计时编号'),
      _field(1, '倒计时秒数', hint: '设为 0 时取消同编号倒计时'),
      _body(2, '到期动作'),
    ],
    _StepKind.note => [_field(0, '提示文字')],
    _StepKind.complete => [_field(0, '完成提示（可留空）', hint: '本轮计一次，未达到运行次数时继续下一轮')],
    _StepKind.timeout => [
      _field(0, '超时提示（可留空）', hint: '本轮不计次数，按启程时的超时设置决定是否重跑'),
    ],
    _StepKind.finish => [_field(0, '结束原因（可留空）')],
    _StepKind.stop => [const _Hint('停止当前这段动作，其他监听继续运行。')],
    _StepKind.raw => [_field(0, '步骤原文', lines: 16)],
  };

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (!widget.fresh)
                Text(
                  _kind.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ..._fields(),
              if (!widget.fresh && _kind != _StepKind.raw)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('查看原文'),
                  expandedAlignment: Alignment.centerLeft,
                  children: [SelectableText(widget.source)],
                ),
            ],
          ),
        ),
      ),
      if (_error.isNotEmpty) _scriptEditorError(_error),
      Padding(
        padding: const EdgeInsets.all(8),
        child: FilledButton(onPressed: _apply, child: const Text('确认步骤')),
      ),
    ],
  );
}
