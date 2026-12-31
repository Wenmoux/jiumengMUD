// [INPUT]: GPS 当前城市、房间快照、人物物品条目与有向边。
// [OUTPUT]: 地点、备注、门派、人物、物品和连线编辑窗口。原路线保留机关条件。
// [POS]: GPS 面板的表单层，保存时交给会话校验并写入地图。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'gps_panel.dart';

String _edgeLabel(GpsEdge edge) => switch (edge.status) {
  'disabled' => '已停用',
  'map-only' => '地图标示，待核验',
  _ => edge.verified ? '已核验' : '待核验',
};

String _newId(String prefix, Map<String, Object> existing) {
  var value = DateTime.now().microsecondsSinceEpoch;
  while (existing.containsKey('$prefix-$value')) {
    value++;
  }
  return '$prefix-$value';
}

class _RoomEditor extends StatefulWidget {
  const _RoomEditor({
    required this.gps,
    required this.area,
    this.room,
    this.point,
    this.anchor,
  });

  final GpsController gps;
  final GpsRoom? room;
  final (int, int, int)? point;
  final GpsRoom? anchor;
  final String area;

  @override
  State<_RoomEditor> createState() => _RoomEditorState();
}

class _RoomEditorState extends State<_RoomEditor> {
  late final GpsRoom original;
  late final List<GpsEntry> people, items;
  final fields = <String, String>{};
  String? error;

  @override
  void initState() {
    super.initState();
    final atlas = widget.gps.atlas;
    final anchor = widget.anchor;
    final point = widget.point;
    var x = point?.$1 ?? anchor?.x ?? 0;
    final y = point?.$2 ?? anchor?.y ?? 0;
    final floor = point?.$3 ?? anchor?.floor ?? 0;
    final occupied = atlas.rooms.values
        .where(
          (room) =>
              room.area == widget.area && room.y == y && room.floor == floor,
        )
        .map((room) => room.x)
        .toSet();
    while (occupied.contains(x)) {
      x++;
    }
    original =
        widget.room ??
        GpsRoom(
          id: _newId('room', atlas.rooms),
          name: '',
          area: widget.area,
          x: x,
          y: y,
          floor: floor,
        );
    people = [...original.people];
    items = [...original.items];
    fields.addAll({
      '地点名称': original.name,
      '区域': original.area,
      '地点标注': original.note,
      '任务标注': original.taskMarkers
          .map((marker) => '${marker.id}\t${marker.name}\t${marker.note}')
          .join('\n'),
      '门派': original.sect,
      '横坐标': '${original.x}',
      '纵坐标': '${original.y}',
      '楼层': '${original.floor}',
      '描述关键词': original.fingerprint,
      '出口': original.exits?.join('、') ?? '',
    });
  }

  void _save() {
    try {
      final gps = widget.gps;
      if (gps.atlas.rooms[original.id] != widget.room) {
        throw const FormatException('地点已更新，请重新打开编辑。');
      }
      int number(String label) =>
          int.tryParse(fields[label]!.trim()) ??
          (throw FormatException('$label需填写整数'));
      final x = number('横坐标');
      final y = number('纵坐标');
      final floor = number('楼层');
      final area = fields['区域']!.trim();
      final taskMarkers = <GpsTaskMarker>[];
      final markerIds = <String>{};
      for (final (index, line) in fields['任务标注']!.split('\n').indexed) {
        if (line.trim().isEmpty) continue;
        final columns = line.split('\t');
        if (columns.length < 2 || columns.length > 3) {
          throw FormatException('任务标注第 ${index + 1} 行需用 Tab 分隔 ID、名称和备注');
        }
        final marker = GpsTaskMarker(
          id: columns[0].trim(),
          name: columns[1].trim(),
          note: columns.length == 3 ? columns[2].trim() : '',
        );
        if (marker.id.isEmpty || marker.name.isEmpty) {
          throw FormatException('任务标注第 ${index + 1} 行缺少 ID 或名称');
        }
        if (!markerIds.add(marker.id)) {
          throw FormatException('任务标注编号重复：${marker.id}');
        }
        if (gps.atlas.rooms.values.any(
          (room) =>
              room.id != original.id &&
              room.taskMarkers.any((item) => item.id == marker.id),
        )) {
          throw FormatException('任务标注编号已被其他地点使用：${marker.id}');
        }
        taskMarkers.add(marker);
      }
      if ((widget.room == null ||
              area != original.area ||
              x != original.x ||
              y != original.y ||
              floor != original.floor) &&
          gps.atlas.rooms.values.any(
            (room) =>
                room.area == area &&
                room.x == x &&
                room.y == y &&
                room.floor == floor,
          )) {
        throw const FormatException('该层坐标已有地点，请调整位置。');
      }
      final exits = fields['出口']!.trim();
      gps.putRoom(
        original.copyWith(
          name: fields['地点名称']!.trim(),
          area: area,
          note: fields['地点标注']!.trim(),
          taskMarkers: taskMarkers,
          sect: fields['门派']!.trim(),
          fingerprint: fields['描述关键词']!.trim(),
          x: x,
          y: y,
          floor: floor,
          exits: exits.isEmpty && original.exits?.isEmpty != true
              ? null
              : exits
                    .split(RegExp('[、,，]'))
                    .map((token) => token.trim())
                    .where((token) => token.isNotEmpty)
                    .toSet(),
          clearExits: exits.isEmpty && original.exits?.isEmpty != true,
          people: people,
          items: items,
        ),
      );
      Navigator.pop(context, original.id);
    } on FormatException catch (exception) {
      setState(() => error = exception.message);
    }
  }

  Widget _field(
    String label, {
    String? hint,
    bool numeric = false,
    int? maxLength,
    int maxLines = 1,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: TextFormField(
      initialValue: fields[label],
      maxLength: maxLength,
      maxLines: maxLines,
      decoration: InputDecoration(labelText: label, hintText: hint),
      onChanged: (value) => fields[label] = value,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(signed: true)
          : null,
    ),
  );

  Future<void> _entry(
    String label,
    List<GpsEntry> entries, [
    int? index,
  ]) async {
    final source = index == null ? const GpsEntry(name: '') : entries[index];
    var name = source.name;
    var id = source.id;
    var detail = source.detail;
    final entry = await showDialog<GpsEntry>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          constraints: const BoxConstraints(maxWidth: 356, maxHeight: 344),
          title: Text('${index == null ? '添加' : '编辑'}$label'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: name,
                decoration: const InputDecoration(labelText: '名称'),
                onChanged: (text) => update(() => name = text),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: id,
                decoration: const InputDecoration(labelText: '英文代号（选填）'),
                onChanged: (text) => id = text,
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: detail,
                decoration: const InputDecoration(labelText: '详情（选填）'),
                onChanged: (text) => detail = text,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: name.trim().isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      source.copyWith(
                        name: name.trim(),
                        id: id.trim(),
                        detail: detail.trim(),
                      ),
                    ),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || entry == null) return;
    setState(() {
      if (index == null) {
        entries.add(entry);
      } else {
        entries[index] = entry;
      }
    });
  }

  Widget _entries(String label, List<GpsEntry> entries) => Column(
    children: [
      for (final (index, entry) in entries.indexed)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text('$label · ${entry.name}'),
          subtitle: Text(
            [
              entry.id,
              entry.detail,
              if (entry.goods.isNotEmpty) '${entry.goods.length} 种货品',
            ].where((part) => part.isNotEmpty).join(' · '),
          ),
          onTap: () => _entry(label, entries, index),
          trailing: IconButton(
            tooltip: '移除${entry.name}',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: () => setState(() => entries.removeAt(index)),
          ),
        ),
      TextButton.icon(
        onPressed: () => _entry(label, entries),
        icon: const Icon(Icons.add),
        label: Text('添加$label'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    constraints: const BoxConstraints(maxWidth: 372, maxHeight: 360),
    title: Text(widget.room == null ? '新建地点' : '编辑地点'),
    scrollable: true,
    insetPadding: const EdgeInsets.all(16),
    content: SizedBox(
      width: 450,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _field('地点名称'),
          _field('区域'),
          _field('地点标注', hint: '例如：任务交付处'),
          _field('任务标注', hint: '每行：唯一ID<Tab>任务名<Tab>地点说明', maxLines: 4),
          _field('门派', hint: '留空移除门派标记', maxLength: GpsRoom.maxSectLength),
          Row(
            spacing: 6,
            children: [
              for (final label in ['横坐标', '纵坐标', '楼层'])
                Expanded(child: _field(label, numeric: true)),
            ],
          ),
          _field('描述关键词', hint: '用 | 隔开多个固定短语'),
          _field('出口', hint: '例如：east、south'),
          _entries('人物', people),
          _entries('物品', items),
        ],
      ),
    ),
    actions: [
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存')),
    ],
  );
}

class _EdgeEditor extends StatefulWidget {
  const _EdgeEditor({required this.gps, required this.source, this.edge});
  final GpsController gps;
  final GpsRoom source;
  final GpsEdge? edge;

  @override
  State<_EdgeEditor> createState() => _EdgeEditorState();
}

class _EdgeEditorState extends State<_EdgeEditor> {
  late String? target = widget.edge?.to;
  late String command = widget.edge?.command ?? '';
  late bool disabled = widget.edge?.status == 'disabled';
  String query = '';
  String? error;

  void _commit({bool remove = false}) {
    try {
      final gps = widget.gps;
      final edge = widget.edge;
      if (gps.atlas.rooms[widget.source.id] != widget.source ||
          gps.atlas.edges[edge?.id] != edge) {
        throw const FormatException('地图已更新，请重新核对连线。');
      }
      if (remove) {
        gps.deleteEdge(edge!.id);
      } else {
        final to = target;
        final direction = command.trim().toLowerCase();
        if (to == null || !gps.atlas.rooms.containsKey(to))
          throw const FormatException('请选择终点。');
        if (!GpsEdge.isDirection(direction))
          throw const FormatException('请输入方向词，例如 north。');
        if (!disabled &&
            gps.atlas.edges.values.any(
              (other) =>
                  other.id != edge?.id &&
                  other.from == widget.source.id &&
                  other.status != 'disabled' &&
                  GpsEdge.canonical(other.command) ==
                      GpsEdge.canonical(direction),
            )) {
          throw const FormatException('此方向已有连线，请先编辑或停用原连线。');
        }
        final sameRoute =
            edge != null && edge.to == to && edge.command == direction;
        final condition = sameRoute ? edge.condition : '';
        gps.putEdge(
          GpsEdge(
            id: edge?.id ?? _newId('edge', gps.atlas.edges),
            from: widget.source.id,
            to: to,
            command: direction,
            status: disabled
                ? 'disabled'
                : condition.isNotEmpty
                ? 'map-only'
                : sameRoute && edge.status != 'disabled'
                ? edge.status
                : 'manual',
            condition: condition,
            cost: edge?.cost ?? 1,
          ),
        );
      }
      Navigator.pop(context);
    } on FormatException catch (exception) {
      setState(() => error = exception.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final atlas = widget.gps.atlas;
    final selected = atlas.rooms[target];
    final hits = atlas
        .search(query, kind: GpsKind.room)
        .where((hit) => hit.room.id != widget.source.id)
        .take(12);
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 372, maxHeight: 360),
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text('${widget.source.name} · 单向连线'),
      content: SizedBox(
        width: 430,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: command,
              decoration: const InputDecoration(
                labelText: '方向指令',
                hintText: '例如 north',
              ),
              onChanged: (text) => command = text,
            ),
            const SizedBox(height: 12),
            if (selected == null) ...[
              TextField(
                decoration: const InputDecoration(
                  labelText: '搜索终点',
                  hintText: '名称、区域或地点编号',
                ),
                onChanged: (text) => setState(() => query = text),
              ),
              for (final result in hits)
                ListTile(
                  dense: true,
                  title: Text(_place(result.room)),
                  subtitle: Text(result.room.id),
                  onTap: () => setState(() => target = result.room.id),
                ),
              if (hits.isEmpty) const Text('没有匹配的终点'),
            ] else
              ListTile(
                title: Text('终点 · ${_place(selected)}'),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => setState(() {
                  target = null;
                  query = '';
                }),
              ),
            SwitchListTile(
              title: const Text('停用此路'),
              contentPadding: EdgeInsets.zero,
              value: disabled,
              onChanged: (value) => setState(() => disabled = value),
            ),
            const Text('新建或改道后仅供预览。开启在线采集，实际走通后可用于导航。'),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.edge != null)
          TextButton(
            onPressed: () => _commit(remove: true),
            child: const Text('删除连线'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: target == null ? null : _commit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
