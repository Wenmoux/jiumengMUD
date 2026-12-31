// [INPUT]: 单个阶段原始字段、阶段编号与名称索引、AutomationStage 校验。
// [OUTPUT]: 编辑动作、回执、分支、计时、抓取和循环后返回独立阶段草稿。
// [POS]: 机器人流程编辑器的阶段详情页；保存只返回草稿，不发送指令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

Future<Map<String, dynamic>?> _editRobotStage(
  BuildContext context,
  Map<String, dynamic> stage,
  Map<String, String> stageLabels,
) => _automationSheet<Map<String, dynamic>>(
  context,
  '编辑阶段',
  (_) => _RobotStageEditor(stage, stageLabels),
);

typedef _StageData = Map<String, dynamic>;

class _RobotStageEditor extends StatefulWidget {
  const _RobotStageEditor(this.stage, this.labels);
  final _StageData stage;
  final Map<String, String> labels;

  @override
  State<_RobotStageEditor> createState() => _RobotStageEditorState();
}

class _RobotStageEditorState extends State<_RobotStageEditor> {
  // 表单只写副本，关闭、取消和校验失败都不会修改原步骤。
  late final _draft = jsonDecode(jsonEncode(widget.stage)) as _StageData;
  late final _branches = _rows('branches');
  late final _captures = _rows('captures');
  late final _event = _draft['event'] as _StageData? ?? <String, dynamic>{};
  late final _each = _draft['forEach'] as _StageData? ?? <String, dynamic>{};
  late String _clear = (_draft['clear'] as List? ?? []).join('、');
  final _sets = Map<_StageData, List<_StageData>>.identity();
  final _conditions = Map<_StageData, String>.identity();
  String _error = '';

  List<_StageData> _rows(String field) => [
    for (final row in _draft[field] as List? ?? []) row as _StageData,
  ];

  List<_StageData> _assignments(_StageData capture) => _sets.putIfAbsent(
    capture,
    () => [
      for (final e in (capture['set'] as Map? ?? {}).entries)
        {'key': e.key, 'value': e.value},
    ],
  );

  String _text(_StageData data, String key) => '${data[key] ?? ''}'.trim();

  void _target(String id, String label) {
    if (id.isEmpty || !widget.labels.containsKey(id)) {
      throw FormatException('$label：请选择已有阶段');
    }
  }

  _StageData _withCondition(_StageData data, String label) {
    final copy = {...data};
    if (_conditions[data] case final raw?) {
      copy.remove('when');
      if (raw.trim().isNotEmpty) {
        try {
          final value = jsonDecode(raw);
          if (value is! _StageData) throw const FormatException();
          copy['when'] = value;
        } on FormatException {
          throw FormatException('$label：筛选条件须为 JSON 对象');
        }
      }
    }
    return copy;
  }

  _StageData _captureData(_StageData row, int index) {
    final label = '抓取 ${index + 1}';
    final copy = _withCondition(row, label)..remove('set');
    final values = <String, String>{};
    for (final item in _assignments(row)) {
      final name = _text(item, 'key');
      if (name.isEmpty) throw FormatException('$label：请填写变量名');
      if (values.containsKey(name)) throw FormatException('$label：变量名重复');
      values[name] = item['value'] as String? ?? '';
    }
    if (values.isNotEmpty) copy['set'] = values;
    try {
      AutomationCapture.read([copy]);
    } on FormatException catch (e) {
      throw FormatException('$label：${e.message}');
    }
    return copy;
  }

  _StageData _read() {
    final result = {..._draft, 'id': widget.stage['id']};
    result['label'] = _text(_draft, 'label');
    result['command'] = _text(_draft, 'command');
    if (result['label'] == '') throw const FormatException('请填写阶段名称');
    if (result['command'] == '') throw const FormatException('请填写执行指令');
    for (final e in const {
      'timeoutMs': '等待超时',
      'delayMs': '执行间隔',
      'settleMs': '收集静默',
      'retries': '重试次数',
    }.entries) {
      if (result[e.key] == null) continue;
      final n = int.tryParse(_text(result, e.key));
      if (n == null) throw FormatException('${e.value}须填写整数');
      result[e.key] = n;
    }
    if (result['repeat'] != null) {
      final repeat = _text(result, 'repeat');
      result['repeat'] = int.tryParse(repeat) ?? repeat;
    }
    if (_text(result, 'next').isNotEmpty) _target(result['next'], '下一阶段');
    for (final (index, branch) in _branches.indexed) {
      final title = '分支 ${index + 1}';
      if (_text(branch, 'pattern').isEmpty) {
        throw FormatException('$title：请填写匹配条件');
      }
      _target(_text(branch, 'next'), title);
    }
    result.remove('branches');
    if (_branches.isNotEmpty) result['branches'] = _branches;
    result.remove('captures');
    if (_captures.isNotEmpty) {
      result['captures'] = [
        for (final (i, row) in _captures.indexed) _captureData(row, i),
      ];
    }
    result.remove('event');
    if (_text(_event, 'topic').isNotEmpty) {
      result['event'] = _withCondition(_event, '结构化事件');
    } else if (_conditions[_event]?.trim().isNotEmpty == true) {
      throw const FormatException('请填写事件主题或清空筛选条件');
    }
    final tables = _clear
        .split(RegExp(r'[、,，\s]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    result.remove('clear');
    if (tables.isNotEmpty) result['clear'] = tables;
    result.remove('forEach');
    if (_text(_each, 'table').isNotEmpty) {
      final each = {..._each};
      final end = _text(each, 'through');
      if (end.isEmpty) {
        each.remove('through');
      } else {
        _target(end, '遍历终点');
      }
      result['forEach'] = each;
    }
    AutomationStage.fromJson(result);
    return result;
  }

  void _save() {
    try {
      Navigator.of(context).pop(_read());
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Widget _field(
    String key,
    String label, {
    _StageData? row,
    String? hint,
    String? initial,
    bool numeric = false,
    int lines = 1,
    ValueChanged<String>? changed,
  }) {
    final data = row ?? _draft;
    return TextFormField(
      key: row == null ? ValueKey('stage-$key') : ValueKey((row, key)),
      initialValue: '${data[key] ?? initial ?? ''}',
      onChanged: changed ?? (value) => data[key] = value,
      minLines: 1,
      maxLines: lines,
      keyboardType: numeric ? TextInputType.number : null,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
      ),
    );
  }

  Widget _destination(
    _StageData item,
    String label, {
    String key = 'next',
    String? empty,
  }) {
    final destination = _text(item, key);
    final missing =
        destination.isNotEmpty && !widget.labels.containsKey(destination);
    return DropdownButtonFormField<String>(
      key: identical(item, _draft) ? const ValueKey('stage-next') : null,
      initialValue: destination.isEmpty && empty == null ? null : destination,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: [
        if (empty != null) DropdownMenuItem(value: '', child: Text(empty)),
        if (missing)
          DropdownMenuItem(
            value: destination,
            child: Text('已移除 · $destination'),
          ),
        for (final e in widget.labels.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(
              '${e.value} · ${e.key == widget.stage['id'] ? '本阶段' : e.key}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) => item[key] = value ?? '',
    );
  }

  Widget _toggle(String key, String title, {_StageData? row, String? hint}) {
    final data = row ?? _draft;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(title),
      subtitle: hint == null ? null : Text(hint),
      value: data[key] == true,
      onChanged: (enabled) => setState(() {
        data[key] = enabled;
        if (identical(data, _draft)) {
          if (enabled && (key == 'move' || key == 'combatEnd')) {
            data['duringCombat'] = true;
          }
          if (enabled && key == 'combatEnd') data['prompt'] = true;
        }
      }),
    );
  }

  Widget _section(String title, List<Widget> children, {bool open = false}) =>
      ExpansionTile(
        title: Text(title),
        initiallyExpanded: open,
        maintainState: true,
        tilePadding: EdgeInsets.zero,
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final child in children)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
        ],
      );

  Widget _add(String label, VoidCallback? onAdd) => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton.icon(
      icon: const Icon(Icons.add, size: 17),
      label: Text(label),
      onPressed: onAdd == null ? null : () => setState(onAdd),
    ),
  );

  Widget _rowCard(
    _StageData row,
    String label,
    List<Widget> children,
    VoidCallback remove,
  ) => Container(
    key: ObjectKey(row),
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
    decoration: Jianghu.panelDecoration(context, radius: 7),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.titleSmall),
            ),
            IconButton(
              tooltip: '移除$label',
              icon: const Icon(Icons.delete_outline, size: 18),
              onPressed: () => setState(remove),
            ),
          ],
        ),
        ...children,
      ],
    ),
  );

  Widget _condition(_StageData data) => _field(
    'conditionJson',
    '筛选条件（可选 JSON）',
    row: data,
    initial: data['when'] == null ? '' : jsonEncode(data['when']),
    hint: r'{"left":"$1","op":"gt","right":"0"}',
    lines: 4,
    changed: (value) => _conditions[data] = value,
  );

  Widget _capture(int index, _StageData row) {
    final sets = _assignments(row);
    final source = row['source'] as String? ?? 'text';
    return _rowCard(
      row,
      '抓取 ${index + 1}',
      [
        DropdownButtonFormField<String>(
          initialValue: source,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '抓取来源'),
          items: const [
            DropdownMenuItem(value: 'text', child: Text('文字回执')),
            DropdownMenuItem(value: 'catalog', child: Text('查询目录')),
            DropdownMenuItem(value: 'structured', child: Text('结构化事件')),
          ],
          onChanged: (value) => setState(() {
            row['source'] = value;
            if (value != 'text') row.remove('pattern');
            if (value != 'catalog') row.remove('choices');
          }),
        ),
        if (source == 'text')
          _field('pattern', '抓取表达式', row: row, hint: r'经验：(\d+)', lines: 3),
        if (source == 'catalog') _field('choices', '候选参数名（可选）', row: row),
        for (final (i, pair) in sets.indexed)
          _rowCard(pair, '赋值 ${i + 1}', [
            _field('key', '变量名', row: pair, hint: 'exp'),
            _field('value', '变量值', row: pair, hint: r'$1'),
          ], () => sets.remove(pair)),
        _add('添加赋值', sets.length < 64 ? () => sets.add({}) : null),
        _section('数据表与筛选', [
          _field('table', '写入数据表', row: row),
          _field('key', '表键', row: row),
          _field('value', '抓取值', row: row),
          _field('max', '择优比较值', row: row),
          _condition(row),
          _toggle('optional', '缺少变量时略过本条', row: row),
        ], open: row.containsKey('table') || row.containsKey('when')),
      ],
      () {
        _captures.remove(row);
        _sets.remove(row);
        _conditions.remove(row);
      },
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _field('label', '阶段名称'),
              _field('command', '执行指令', hint: '每个阶段填写一条游戏指令'),
              _field('expect', '成功回执', hint: '填写文字或正则表达式', lines: 3),
              _destination(_draft, '下一阶段', empty: '结束任务'),
              _section('条件分支', [
                const _Hint('按顺序匹配回执。命中第一条时跳转，否则按成功回执继续。'),
                for (final (i, branch) in _branches.indexed)
                  _rowCard(branch, '分支 ${i + 1}', [
                    _field('pattern', '匹配条件', row: branch, lines: 3),
                    _destination(branch, '跳转阶段'),
                  ], () => _branches.remove(branch)),
                _add(
                  '添加分支',
                  _branches.length < 8 ? () => _branches.add({}) : null,
                ),
              ], open: _branches.isNotEmpty),
              _section('等待与重试', [
                _field('timeoutMs', '等待超时（毫秒）', initial: '8000', numeric: true),
                _field('delayMs', '执行间隔（毫秒）', initial: '500', numeric: true),
                _field('settleMs', '收集静默（毫秒）', initial: '0', numeric: true),
                _field('retry', '重试回执', lines: 3),
                _field(
                  'retries',
                  '重试次数',
                  initial: '0',
                  hint: '0 至 10',
                  numeric: true,
                ),
              ]),
              _section('移动与战斗', [
                _field('room', '到达房间', hint: '房间名称或正则表达式'),
                _field('description', '房间描述', lines: 3),
                _toggle('move', '按出口移动', hint: '核对当前出口，并等待地点变化。与指定到达房间二选一。'),
                _toggle('duringCombat', '战斗期间可执行'),
                _toggle('combatEnd', '等待战斗结束'),
              ]),
              _section('查询与回执', [
                _toggle('prompt', '等待结束提示符'),
                _field('pending', '进行中回执', lines: 3),
                _toggle('query', '读取完整目录', hint: '与移动、战斗和等待提示符互斥。'),
                _field('empty', '空目录回执', lines: 3),
                _field('confirm', '确认提示匹配', lines: 3),
                _field('topic', '结构化事件主题', row: _event),
                _condition(_event),
              ]),
              _section('抓取与赋值', [
                const _Hint(r'抓取回执后写入变量或数据表。$1 表示第一组匹配结果，后续指令可用 ${变量名} 读取。'),
                for (final (index, row) in _captures.indexed)
                  _capture(index, row),
                _add(
                  '添加抓取',
                  _captures.length < 16 ? () => _captures.add({}) : null,
                ),
              ]),
              _section('循环与遍历', [
                _field(
                  'repeat',
                  '重复次数',
                  initial: '1',
                  hint: r'1 至 100 或 ${次数变量}',
                ),
                TextFormField(
                  initialValue: _clear,
                  onChanged: (s) => _clear = s,
                  decoration: const InputDecoration(
                    labelText: '开始时清空的数据表',
                    hintText: '多个表名用顿号分隔',
                  ),
                ),
                _field('table', '遍历数据表', row: _each, hint: '留空不遍历'),
                _field('keys', '遍历表键', row: _each, hint: '多个键用英文逗号分隔'),
                _destination(_each, '遍历终点', key: 'through', empty: '仅本阶段'),
                _toggle('allowEmpty', '允许跳过空表', row: _each),
              ]),
            ],
          ),
        ),
      ),
      if (_error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            _error,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 10,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('stage-save'),
              onPressed: _save,
              child: const Text('保存阶段'),
            ),
          ],
        ),
      ),
    ],
  );
}
