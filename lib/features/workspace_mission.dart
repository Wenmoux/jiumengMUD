// [INPUT]: GameSession 的风云使命清单、定位结果和角色快捷组。
// [OUTPUT]: 横竖屏使命信笺、地区串查、单件找寻与自选名单。
// [POS]: task1 打开的风云专属信笺，沿用纸面与角色偏好。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _MissionPanel extends StatefulWidget {
  const _MissionPanel(this.session, {super.key});
  final GameSession session;

  @override
  State<_MissionPanel> createState() => _MissionPanelState();
}

class _MissionPanelState extends State<_MissionPanel> {
  GameSession get session => widget.session;
  late final scope = session.connectionIdentity!;
  late final GameEvent? panel;
  late int generation;
  var presets = MissionPreferences.defaults();
  var catalog = const MissionReply();
  final results = <(String, MissionReply)>[];
  bool busy = false, settings = false;
  String message = '';
  MissionMode? picking;
  int? slot;
  final selected = <String>{};
  final label = TextEditingController();
  String filter = '';

  @override
  void dispose() {
    label.dispose();
    super.dispose();
  }

  bool get current =>
      mounted &&
      identical(session.panel, panel) &&
      scope == session.connectionIdentity &&
      generation == session.missionGeneration;

  @override
  void initState() {
    super.initState();
    panel = session.panel;
    _load();
  }

  Future<void> _load() async {
    if (busy || scope != session.connectionIdentity) return;
    generation = session.missionGeneration;
    setState(() {
      busy = true;
      catalog = const MissionReply();
      results.clear();
      message = '正在读取使命清单…';
    });
    try {
      presets = await ClientPreferences.instance.loadMissions(scope);
      if (!current) return;
      catalog = await session.queryMission(MissionQuery(MissionMode.catalog));
      message = catalog.error ?? '';
    } on Object {
      message = '使命清单读取失败，请刷新。';
    } finally {
      _finish();
    }
  }

  void _finish() {
    if (!mounted) return;
    setState(() {
      busy = false;
      if (!current) {
        picking = null;
        settings = false;
        catalog = const MissionReply();
        results.clear();
        message = '连接已变更，请重新打开使命。';
      }
    });
  }

  void _pick(MissionMode mode, [int? index]) {
    setState(() {
      picking = mode;
      slot = index;
      message = '';
      filter = '';
      selected.clear();
      if (index != null) {
        final preset = _slots(mode)[index];
        label.text = preset.label;
        selected.addAll(preset.names);
      }
    });
  }

  List<MissionPreset> _slots(MissionMode mode) =>
      mode == MissionMode.area ? presets.areas : presets.items;

  Future<void> _save(MissionPreset preset, bool query) async {
    if (busy || !current) return;
    final mode = picking!;
    final index = slot!;
    final updated = [..._slots(mode)]..[index] = preset;
    final next = MissionPreferences(
      areas: mode == MissionMode.area ? updated : presets.areas,
      items: mode == MissionMode.selection ? updated : presets.items,
    );
    setState(() => busy = true);
    try {
      await ClientPreferences.instance.saveMissions(scope, next);
      if (!current) return;
      presets = next;
      picking = null;
      settings = false;
      message = '已保存「${preset.label}」';
    } on Object {
      message = '保存失败，请检查组名和存储空间。';
      return;
    } finally {
      _finish();
    }
    if (query && preset.names.isNotEmpty && current) {
      await _query(mode, preset.names);
    }
  }

  Future<void> _query(MissionMode mode, List<String> names) async {
    if (busy) return;
    if (!current) {
      _finish();
      return;
    }
    final area = mode == MissionMode.area;
    if (names.any(
      (name) => area
          ? !catalog.areas.containsKey(name)
          : !catalog.items.contains(name),
    )) {
      setState(() => message = '当前清单缺少组内项目，请在设置中重选。');
      return;
    }
    setState(() {
      picking = null;
      busy = true;
      results.clear();
    });
    try {
      final batches = area ? names.map((name) => [name]) : [names];
      for (final batch in batches) {
        if (!current) return;
        final title = mode == MissionMode.selection
            ? '自选 · ${batch.length} 件'
            : batch.single;
        setState(() => message = '正在查找：$title…');
        final reply = await session.queryMission(MissionQuery(mode, batch));
        if (!current) return;
        if (reply.error case final error?) {
          message = '$title · $error';
          return;
        }
        results.add((title, reply));
      }
      message = '';
    } finally {
      _finish();
    }
  }

  Widget _shortcut(MissionMode mode, int index) {
    final preset = _slots(mode)[index];
    return Tooltip(
      message: preset.names.isEmpty
          ? '设置${preset.label}'
          : preset.names.join('、'),
      child: _button(preset.label, () {
        if (preset.names.isEmpty) {
          _pick(mode, index);
        } else {
          _query(mode, preset.names);
        }
      }),
    );
  }

  Widget _button(String label, VoidCallback action) => OutlinedButton(
    style: _paperButtonStyle(context, narrow: true, compact: true).copyWith(
      alignment: Alignment.center,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 3),
      ),
    ),
    onPressed: busy ? null : action,
    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
  );

  Widget _footer(List<Widget> buttons) => Row(
    spacing: 4,
    children: [for (final button in buttons) Expanded(child: button)],
  );

  Widget _home() {
    final cost = results.fold(0, (total, entry) => total + entry.$2.cost);
    return Column(
      spacing: 4,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '共 ${catalog.items.length} 件使命 · ${catalog.areas.length} 个地区',
                    ),
                  ),
                  _button('刷新清单', _load),
                ],
              ),
              if (message.isNotEmpty)
                Text(message, style: TextStyle(color: Jianghu.gold(context))),
              if (catalog.items.isNotEmpty) ...[
                if (results.isEmpty)
                  const Text('点「区域」查一地，点「找寻」查单件。空白快捷组可多选，已存组合在设置中修改。'),
                for (final (title, reply) in results) ...[
                  const SizedBox(height: 6),
                  _PanelCaption('$title · ${reply.cost} 点心神'),
                  if (reply.rows.isEmpty) const Text('暂无已落地的使命。'),
                  for (final row in reply.rows) _location(row),
                ],
                if (results.isNotEmpty)
                  Text(
                    '本次共消耗 $cost 点心神',
                    style: TextStyle(color: Jianghu.gold(context)),
                  ),
              ],
            ],
          ),
        ),
        if (catalog.items.isNotEmpty) ...[
          const Text('已落地每件 5 点心神 · 多地区逐区扣费', style: TextStyle(fontSize: 11)),
          _footer([
            _button('区域', () => _pick(MissionMode.area)),
            for (final index in presets.areas.asMap().keys)
              _shortcut(MissionMode.area, index),
          ]),
          _footer([
            _button('找寻', () => _pick(MissionMode.find)),
            for (final index in presets.items.asMap().keys)
              _shortcut(MissionMode.selection, index),
            _button('设置', () => setState(() => settings = true)),
          ]),
        ],
      ],
    );
  }

  static final _distances = RegExp('极近|很近|比较近|不远|不近|比较远|很远|极远');
  Widget _location(MissionRow row) {
    final line = row.full.isNotEmpty ? row.full : row.brief;
    if (line.isEmpty) return Text('${row.name} · 尚未落地');
    final spans = <TextSpan>[];
    var start = 0;
    for (final match in _distances.allMatches(line)) {
      final distance = match[0]!;
      final color = switch (distance) {
        '极近' || '很近' => Jianghu.cinnabar(context),
        '比较近' || '不远' => Jianghu.gold(context),
        '不近' || '比较远' => Theme.of(context).colorScheme.primary,
        _ => Jianghu.muted(context),
      };
      spans.add(TextSpan(text: line.substring(start, match.start)));
      spans.add(
        TextSpan(
          text: distance,
          style: TextStyle(color: color, fontWeight: FontWeight.bold),
        ),
      );
      start = match.end;
    }
    spans.add(TextSpan(text: line.substring(start)));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Text.rich(TextSpan(children: spans)),
    );
  }

  Widget _picker(MissionMode mode) {
    final area = mode == MissionMode.area;
    final editing = slot != null;
    final limit = area
        ? MissionPreferences.areaLimit
        : MissionPreferences.itemLimit;
    final words = filter.trim().split(RegExp(r'\s+'));
    final source = area ? catalog.areas.keys : catalog.items;
    final names = source.where((name) => words.every(name.contains)).toList();
    final noun = area ? '地区' : '物品';
    void choose(String name) {
      if (!editing) {
        _query(mode, [name]);
        return;
      }
      setState(() {
        message = '';
        if (selected.remove(name)) return;
        if (selected.length >= limit) {
          message = '最多选 $limit 个$noun';
          return;
        }
        selected.add(name);
      });
    }

    void save(bool query) {
      final title = label.text.trim();
      final fallback = '${area ? "区域" : "自选"}${slot! + 1}';
      _save(
        MissionPreset(
          label: title.isEmpty ? fallback : title,
          names: selected.toList(),
        ),
        query,
      );
    }

    return Column(
      spacing: 4,
      children: [
        Row(
          spacing: 6,
          children: [
            if (editing)
              SizedBox(
                width: 82,
                child: TextField(
                  controller: label,
                  maxLength: 4,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '组名',
                    counterText: '',
                  ),
                ),
              ),
            Expanded(
              child: TextField(
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '筛选$noun，空格分词',
                ),
                onChanged: (value) => setState(() => filter = value),
              ),
            ),
          ],
        ),
        Expanded(
          child: ListView(
            children: [
              Text(
                editing
                    ? '已选 ${selected.length}/$limit · ${selected.join("、")}'
                    : '点选$noun即查询，已落地每件 5 点心神。',
              ),
              if (message.isNotEmpty)
                Text(
                  message,
                  style: TextStyle(color: Jianghu.cinnabar(context)),
                ),
              if (names.isEmpty) const Text('没有匹配的项目'),
              Wrap(
                spacing: 4,
                runSpacing: 2,
                children: [
                  for (final name in names)
                    OutlinedButton(
                      style:
                          _paperButtonStyle(
                            context,
                            narrow: true,
                            dense: true,
                          ).copyWith(
                            backgroundColor: selected.contains(name)
                                ? WidgetStatePropertyAll(
                                    Jianghu.bronzeTint(context),
                                  )
                                : null,
                          ),
                      onPressed: busy ? null : () => choose(name),
                      child: Text(selected.contains(name) ? '✓ $name' : name),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (editing)
          Text(
            area
                ? '按选择顺序逐区查询 · 每件 5 点心神'
                : '最多消耗 ${selected.length * MissionReply.costPerItem} 点心神',
            style: const TextStyle(fontSize: 11),
          ),
        _footer([
          _button(
            '取消',
            () => setState(() {
              picking = null;
              message = '';
            }),
          ),
          if (editing) ...[
            _button('清空', () => setState(selected.clear)),
            _button('保存', () => save(false)),
            if (selected.isNotEmpty) _button('保存并查', () => save(true)),
          ],
        ]),
      ],
    );
  }

  Widget _settings() => ListView(
    children: [
      _button('返回使命', () => setState(() => settings = false)),
      for (final mode in [MissionMode.area, MissionMode.selection]) ...[
        _PanelCaption(mode == MissionMode.area ? '地区组合' : '自选物品'),
        for (final (index, preset) in _slots(mode).indexed)
          ListTile(
            dense: true,
            title: Text(preset.label),
            subtitle: Text(
              preset.names.isEmpty ? '未设置' : preset.names.join('、'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _pick(mode, index),
          ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(6),
    child: LayoutBuilder(
      builder: (context, box) {
        final content = picking != null
            ? _picker(picking!)
            : settings
            ? _settings()
            : _home();
        if (box.maxHeight >= 180) return content;
        return SingleChildScrollView(
          child: SizedBox(height: 205, child: content),
        );
      },
    ),
  );
}
