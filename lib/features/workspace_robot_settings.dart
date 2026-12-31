// [INPUT]: 当前任务的独立副本、阶段名与路线表。
// [OUTPUT]: 路线、起点、计次、输入参数、终止条件和接单路表表单。
// [POS]: 阶段流程编辑器的全局设置页。确认后只写回外层草稿。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _RobotSettingsEditor extends StatefulWidget {
  const _RobotSettingsEditor(this.data);
  final Map<String, dynamic> data;
  @override
  State<_RobotSettingsEditor> createState() => _RobotSettingsEditorState();
}

class _RobotSettingsEditorState extends State<_RobotSettingsEditor> {
  Map<String, dynamic> get data => widget.data;
  late final paths = <Map<String, String>>[
    for (final path in data['approaches'] as List? ?? [])
      {'value': (path as List).join(';')},
  ];
  late final fields = <Map<String, String>>[
    for (final entry in (data['variables'] as Map? ?? {}).entries)
      {
        'key': entry.key,
        'value': '${entry.value}',
        'label': data['inputLabels']?[entry.key] ?? '',
        'maximum': '${data['inputMaximums']?[entry.key] ?? ''}',
      },
  ];
  late final destinations = <Map<String, String>>[
    for (final e in (data['route']?['paths'] as Map? ?? {}).entries)
      {'name': e.key, 'steps': (e.value as List).join(';')},
  ];
  String error = '';
  Widget _text(
    Map row,
    String key,
    String label, {
    String? hint,
    int lines = 1,
  }) => TextFormField(
    key: ValueKey((row, key)),
    initialValue: '${row[key] ?? ''}',
    minLines: 1,
    maxLines: lines,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      border: const OutlineInputBorder(),
    ),
    onChanged: (text) => row[key] = text,
  );
  Widget _group(String title, List<Widget> content, {bool open = false}) =>
      ExpansionTile(
        key: PageStorageKey(title),
        initiallyExpanded: open,
        title: Text(title),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: content,
          ),
        ],
      );
  Widget _row(
    List<Map<String, String>> list,
    Map<String, String> row,
    List<Widget> items,
  ) => Row(
    key: ObjectKey(row),
    children: [
      Expanded(child: Column(spacing: 8, children: items)),
      IconButton(
        tooltip: '移除此行',
        onPressed: () => setState(() => list.remove(row)),
        icon: const Icon(Icons.remove_circle_outline, size: 19),
      ),
    ],
  );
  Widget _add(String title, List<Map<String, String>> list) => TextButton.icon(
    onPressed: () => setState(() => list.add({})),
    icon: const Icon(Icons.add),
    label: Text(title),
  );
  Widget _target(String key, String label, {bool optional = false}) =>
      DropdownButtonFormField<String>(
        decoration: InputDecoration(labelText: label, isDense: true),
        isExpanded: true,
        initialValue: data[key] ?? '',
        items: [
          if (optional) const DropdownMenuItem(value: '', child: Text('不计次')),
          for (final s in data['steps'])
            DropdownMenuItem<String>(
              value: s['id'],
              child: Text(s['label'], overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => data[key] = v,
      );
  void _apply() {
    try {
      final out = {...data};
      out['name'] = (out['name'] as String).trim();
      out['approaches'] = [
        for (final item in paths) parseApproach(item['value'] ?? ''),
      ];
      final parameters = <String, String>{}, labels = <String, String>{};
      final limits = <String, int>{};
      for (final row in fields) {
        final name = (row['key'] ?? '').trim();
        if (name.isEmpty || parameters.containsKey(name))
          throw const FormatException('变量名不能为空或重复');
        parameters[name] = row['value'] ?? '';
        if ((row['label'] ?? '').trim().isNotEmpty)
          labels[name] = row['label']!.trim();
        final maximum = (row['maximum'] ?? '').trim();
        if (maximum.isNotEmpty) limits[name] = int.tryParse(maximum) ?? 0;
      }
      if (fields.isNotEmpty || out.containsKey('variables'))
        out['variables'] = parameters;
      if (labels.isNotEmpty || out.containsKey('inputLabels'))
        out['inputLabels'] = labels;
      if (limits.isNotEmpty || out.containsKey('inputMaximums'))
        out['inputMaximums'] = limits;
      if (out['route'] case final Map<String, dynamic> route) {
        final table = <String, List<String>>{};
        for (final row in destinations) {
          final name = (row['name'] ?? '').trim();
          if (name.isEmpty || table.containsKey(name))
            throw const FormatException('目标名不能为空或重复');
          table[name] = (row['steps'] ?? '')
              .split(';')
              .map((s) => s.trim())
              .toList();
        }
        out['route'] = {...route, 'paths': table};
      }
      AutomationRobot.fromJson(out);
      Navigator.pop(context, out);
    } catch (e) {
      setState(() => error = _automationError(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _text(data, 'name', '方案名称'),
            const SizedBox(height: 12),
            _text(data, 'description', '任务说明', lines: 4),
            _group('启程路线', [
              const _Hint('每行一条可选路线，第一条为默认。用分号分开方向，如 fly xy;e;e。清空所有路线即原地开始。'),
              for (final (i, row) in paths.indexed)
                _row(paths, row, [
                  _text(row, 'value', '路线 ${i + 1}', lines: 3),
                ]),
              _add('添加路线', paths),
            ], open: true),
            _group('起点与计次', [
              _target('start', '第一个阶段'),
              if (data['route'] == null)
                _target('loop', '哪个阶段成功算一次', optional: true),
              const _Hint('在阶段里把下一步指回起点即可循环，启程路线只走一次。'),
              _text(data, 'startRoom', '起点房间匹配（可选）'),
              _text(data, 'startDescription', '起点描述匹配（可选）'),
            ]),
            _group('启动参数', [
              const _Hint(r'指令里用 ${skill} 引用变量。填写显示名称后，可在启程前修改。'),
              for (final row in fields)
                _row(fields, row, [
                  Row(
                    children: [
                      Expanded(child: _text(row, 'key', '变量名')),
                      const SizedBox(width: 8),
                      Expanded(child: _text(row, 'value', '默认值')),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(child: _text(row, 'label', '显示名称')),
                      const SizedBox(width: 8),
                      Expanded(child: _text(row, 'maximum', '整数上限')),
                    ],
                  ),
                ]),
              _add('添加参数', fields),
            ]),
            _group('停止条件', [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('遇到战斗即停止'),
                value: data['stopOnCombat'] == true,
                onChanged: data['route'] != null
                    ? null
                    : (v) => setState(() => data['stopOnCombat'] = v),
              ),
              _text(data, 'stop', '停止消息（正则）', lines: 5),
            ]),
            if (data['route'] case final Map<String, dynamic> route)
              _group('接单后的路线表', [
                _text(route, 'reward', '完成回执', lines: 2),
                _text(route, 'arrival', '到达回执', lines: 2),
                _text(route, 'busy', '忙碌回执'),
                _text(route, 'prefix', '移动前缀'),
                SwitchListTile(
                  title: const Text('按名称结尾匹配目标'),
                  value: route['suffix'] == true,
                  onChanged: (v) => setState(() => route['suffix'] = v),
                ),
                for (final row in destinations)
                  _row(destinations, row, [
                    _text(row, 'name', '目标名称'),
                    _text(row, 'steps', '分号分隔的路线', lines: 4),
                  ]),
                _add('添加目标', destinations),
              ]),
          ],
        ),
      ),
      if (error.isNotEmpty)
        Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      Padding(
        padding: const EdgeInsets.all(10),
        child: FilledButton(onPressed: _apply, child: const Text('应用设置')),
      ),
    ],
  );
}
