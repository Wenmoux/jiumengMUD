/*
 * [INPUT]: MudSnapshot、MudServerProfile 与工作区色板。
 * [OUTPUT]: 属性、统一背包（搜索/分类/操作）、聊天与房间的共享面板视图。
 * [POS]: 通用工作台右侧面板，同时被平板双卷和独立背包/属性/聊天页复用，确保 ANSI/ZJ/GMCP 结构一致。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _SidePanels extends StatelessWidget {
  const _SidePanels({
    required this.snapshot,
    required this.profile,
    required this.layout,
    required this.palette,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudLayoutDefinition layout;
  final MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final tabs = <Widget>[];
    final views = <Widget>[];
    MudPanelDefinition? panelFor(String id, String kind) => _panelFor(
      profile,
      region: 'right',
      ids: {id},
      kinds: kind == 'attributes' ? {'attributes', 'fields', 'status'} : {kind},
    );

    bool panelVisible(String id, String kind) {
      final configured = profile?.panels ?? const <MudPanelDefinition>[];
      if (configured.isEmpty) return true;
      if (panelFor(id, kind) != null) return true;
      return kind == 'room' &&
          !configured.any((item) => item.id == 'room' || item.kind == 'room');
    }

    if (layout.showAttributes && panelVisible('attributes', 'attributes')) {
      final panel = panelFor('attributes', 'attributes');
      tabs.add(Tab(text: panel?.title ?? '属性'));
      views.add(
        _AttributesView(snapshot: snapshot, config: panel, palette: palette),
      );
    }
    if (layout.showInventory && panelVisible('inventory', 'inventory')) {
      final panel = panelFor('inventory', 'inventory');
      tabs.add(Tab(text: panel?.title ?? '背包'));
      views.add(
        _InventoryView(
          snapshot: snapshot,
          config: panel,
          palette: palette,
          onCommand: onCommand,
        ),
      );
    }
    if (layout.showChat && panelVisible('chat', 'chat')) {
      final panel = panelFor('chat', 'chat');
      tabs.add(Tab(text: panel?.title ?? '聊天'));
      views.add(_ChatView(snapshot: snapshot, config: panel, palette: palette));
    }
    if (layout.showRoom && panelVisible('room', 'room')) {
      final panel = panelFor('room', 'room');
      tabs.add(Tab(text: panel?.title ?? '房间'));
      views.add(
        _RoomView(
          snapshot: snapshot,
          config: panel,
          palette: palette,
          onCommand: onCommand,
        ),
      );
    }
    if (tabs.isEmpty) return const SizedBox.shrink();
    return Material(
      color: palette.panel,
      child: DefaultTabController(
        length: tabs.length,
        child: Column(
          children: [
            Container(
              height: 36,
              decoration: BoxDecoration(
                color: palette.panelHeader,
                border: Border(
                  bottom: BorderSide(color: palette.line),
                  left: BorderSide(color: palette.line),
                ),
              ),
              child: TabBar(
                tabs: tabs,
                isScrollable: true,
                labelColor: palette.accent,
                unselectedLabelColor: palette.muted,
                indicatorColor: palette.accent,
                dividerColor: Colors.transparent,
                labelStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(child: TabBarView(children: views)),
          ],
        ),
      ),
    );
  }
}

class _AttributesView extends StatelessWidget {
  const _AttributesView({
    required this.snapshot,
    required this.config,
    required this.palette,
    this.shrinkWrap = false,
  });

  final MudSnapshot snapshot;
  final MudPanelDefinition? config;
  final MudChromePalette palette;
  final bool shrinkWrap;

  static const _friendlyLabels = <String, String>{
    'name': '角色姓名',
    'level': '当前等级',
    'sect': '所属门派',
    'title': '江湖称号',
    'hp': '气血',
    'hpMax': '最大气血',
    'mp': '内力',
    'mpMax': '最大内力',
    'spirit': '精神',
    'spiritMax': '最大精神',
    'energy': '精力',
    'energyMax': '最大精力',
    'exp': '修为',
    'pot': '潜能',
    'gold': '银两',
  };

  @override
  Widget build(BuildContext context) {
    final configured =
        config?.fields.where((item) => item.visible).toList() ??
        const <MudPanelField>[];
    final entries = configured.isEmpty
        ? snapshot.attributes.entries
              .take(config?.maxItems ?? 200)
              .map((e) => MapEntry(_friendlyLabels[e.key] ?? e.key, e.value))
              .toList()
        : [
            for (final field in configured)
              MapEntry(
                field.label,
                _attributeValue(snapshot.attributes, field.key).isEmpty
                    ? '等待数据'
                    : _attributeValue(snapshot.attributes, field.key),
              ),
          ];
    if (entries.isEmpty) return const _EmptyPanel(text: '等待属性解析');
    return LayoutBuilder(
      builder: (context, bounds) {
        final columns = bounds.maxWidth >= 780
            ? 4
            : bounds.maxWidth >= 500
            ? 3
            : 2;
        return GridView.builder(
          shrinkWrap: shrinkWrap,
          physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
          padding: EdgeInsets.all(shrinkWrap ? 0 : 6),
          itemCount: entries.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            mainAxisExtent: 26,
          ),
          itemBuilder: (context, index) {
            final entry = entries[index];
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: palette.panel,
                border: Border.all(color: palette.line),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Row(
                children: [
                  Text(
                    entry.key,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.muted, fontSize: 10.5),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      entry.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: palette.ink,
                        fontFamilyFallback: MudChromePalette.monoFallback,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// 统一背包视图：ANSI / ZJ / GMCP 共用同一分类、搜索、网格密度与物品操作表。
class _InventoryView extends StatefulWidget {
  const _InventoryView({
    required this.snapshot,
    required this.config,
    required this.palette,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudPanelDefinition? config;
  final MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  State<_InventoryView> createState() => _InventoryViewState();
}

class _InventoryViewState extends State<_InventoryView> {
  final _searchCtrl = TextEditingController();
  String _selectedCategory = '全部';
  String _query = '';
  bool _searchOpen = false;
  MudInventoryItem? _selectedItem;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _executeItemAction(
    MudInventoryItem item,
    MudCommand action,
  ) async {
    if (action.confirm) {
      final ok = await showMudConfirmDialog(
        context,
        palette: widget.palette,
        title: '确认${action.label}物品',
        message: '确定要对「${item.name}」执行：${action.command}？此操作可能不可恢复。',
        confirmLabel: '确认${action.label}',
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    if (action.opensInteraction) {
      final commands = await showMudCommandInteractionDialog(
        context,
        palette: widget.palette,
        command: action,
        snapshot: widget.snapshot,
      );
      for (final command in commands) {
        if (command.command.trim().isNotEmpty) {
          widget.onCommand?.call(command.command);
        }
      }
    } else {
      widget.onCommand?.call(action.command);
    }
    if (mounted) setState(() => _selectedItem = null);
  }

  Widget _buildInlineItemDetail(MudInventoryItem item) {
    final palette = widget.palette;
    final configuredActions = [
      for (final action in item.actions)
        if (action.visible && action.command.trim().isNotEmpty) action,
    ];
    final actions = configuredActions.isEmpty
        ? <MudCommand>[
            MudCommand(
              id: 'look_${item.id}',
              label: '查看',
              command: 'look ${item.id}',
            ),
            MudCommand(
              id: 'use_${item.id}',
              label: '使用',
              command: 'use ${item.id}',
            ),
            MudCommand(
              id: 'wear_${item.id}',
              label: '装备',
              command: 'wear ${item.id}',
            ),
            MudCommand(
              id: 'drop_${item.id}',
              label: '丢弃',
              command: 'drop ${item.id}',
              confirm: true,
            ),
          ]
        : configuredActions;
    return Positioned.fill(
      child: Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _selectedItem = null),
            child: ColoredBox(
              color: Colors.black.withValues(
                alpha: palette.isDark ? 0.45 : 0.2,
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.panel,
                    border: Border.all(color: palette.gold, width: 1.15),
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                        decoration: BoxDecoration(
                          color: palette.panelHeader,
                          border: Border(
                            bottom: BorderSide(color: palette.line),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    style: TextStyle(
                                      color: palette.accent,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '编号：${item.id} · 数量 ×${item.count}'
                                    '${item.category.isEmpty ? '' : ' · ${item.category}'}',
                                    style: TextStyle(
                                      color: palette.muted,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭物品操作',
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  setState(() => _selectedItem = null),
                              icon: Icon(
                                Icons.close,
                                size: 16,
                                color: palette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (item.fields.isNotEmpty) ...[
                              for (final entry in item.fields.entries.take(6))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Row(
                                    children: [
                                      Text(
                                        '${entry.key}：',
                                        style: TextStyle(
                                          color: palette.muted,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          entry.value,
                                          style: TextStyle(
                                            color: palette.ink,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 8),
                            ],
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final act in actions)
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: act.confirm
                                          ? palette.danger
                                          : palette.ink,
                                      backgroundColor: palette.terminal,
                                      side: BorderSide(
                                        color: act.confirm
                                            ? palette.danger
                                            : palette.line,
                                      ),
                                      minimumSize: const Size(0, 30),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                    ),
                                    onPressed: () =>
                                        _executeItemAction(item, act),
                                    child: Text(
                                      act.label,
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final raw = widget.snapshot.inventory
        .take(widget.config?.maxItems ?? 5000)
        .toList();
    final categories = <String>{
      '全部',
      for (final item in raw)
        if (item.category.trim().isNotEmpty) item.category.trim(),
    }.toList();
    if (!categories.contains(_selectedCategory)) _selectedCategory = '全部';
    final filtered = [
      for (final item in raw)
        if ((_selectedCategory == '全部' ||
                item.category.trim() == _selectedCategory) &&
            (_query.isEmpty ||
                item.name.toLowerCase().contains(_query.toLowerCase()) ||
                item.id.toLowerCase().contains(_query.toLowerCase())))
          item,
    ];

    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, bounds) {
            final compact = bounds.maxWidth < 440;
            final sideWidth = bounds.maxWidth >= 560
                ? 96.0
                : (bounds.maxWidth * 0.2).clamp(52.0, 68.0);
            final sideBySide = bounds.maxWidth >= 220;
            final sidebar = SizedBox(
              width: sideBySide ? sideWidth : null,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.panel,
                  border: Border(
                    right: sideBySide
                        ? BorderSide(color: palette.line)
                        : BorderSide.none,
                  ),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.all(compact ? 3 : 5),
                        children: [
                          for (final cat in categories)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: InkWell(
                                onTap: () =>
                                    setState(() => _selectedCategory = cat),
                                borderRadius: BorderRadius.circular(3),
                                child: Container(
                                  height: compact ? 26 : 28,
                                  alignment: Alignment.centerLeft,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: compact ? 5 : 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _selectedCategory == cat
                                        ? palette.accentSoft
                                        : palette.terminal,
                                    border: Border.all(
                                      color: _selectedCategory == cat
                                          ? palette.accent
                                          : palette.line,
                                    ),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    cat,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _selectedCategory == cat
                                          ? palette.accent
                                          : palette.ink,
                                      fontSize: compact ? 10.5 : 11.5,
                                      fontWeight: _selectedCategory == cat
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: palette.line),
                    SizedBox(
                      height: 28,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Tooltip(
                            message: _searchOpen ? '收起查找' : '查找物品',
                            child: InkWell(
                              onTap: () => setState(() {
                                _searchOpen = !_searchOpen;
                                if (!_searchOpen) {
                                  _query = '';
                                  _searchCtrl.clear();
                                }
                              }),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  _searchOpen ? Icons.close : Icons.search,
                                  size: 14,
                                  color: _searchOpen
                                      ? palette.accent
                                      : palette.muted,
                                ),
                              ),
                            ),
                          ),
                          Tooltip(
                            message: '刷新行囊',
                            child: InkWell(
                              onTap: () => widget.onCommand?.call('inventory'),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.refresh,
                                  size: 14,
                                  color: palette.muted,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );

            final mainArea = Column(
              children: [
                if (_searchOpen)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 5, 6, 3),
                    child: SizedBox(
                      height: 28,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _query = v.trim()),
                        style: TextStyle(color: palette.ink, fontSize: 11.5),
                        decoration: InputDecoration(
                          hintText: '搜索物品名称或编号...',
                          hintStyle: TextStyle(
                            color: palette.faint,
                            fontSize: 10.5,
                          ),
                          prefixIcon: Icon(
                            Icons.search,
                            size: 14,
                            color: palette.muted,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          filled: true,
                          fillColor: palette.panel,
                          border: OutlineInputBorder(
                            borderSide: BorderSide(color: palette.line),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
                Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: palette.panel.withValues(alpha: 0.6),
                    border: Border(bottom: BorderSide(color: palette.line)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        _selectedCategory,
                        style: TextStyle(
                          color: palette.gold,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '共 ${filtered.length} 件',
                        style: TextStyle(color: palette.muted, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? const _EmptyPanel(text: '暂无背包数据')
                      : LayoutBuilder(
                          builder: (context, gridBounds) {
                            final cols = gridBounds.maxWidth >= 520
                                ? 4
                                : gridBounds.maxWidth >= 340
                                ? 3
                                : 2;
                            return GridView.builder(
                              padding: EdgeInsets.all(compact ? 4 : 6),
                              itemCount: filtered.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: cols,
                                    mainAxisSpacing: 4,
                                    crossAxisSpacing: 4,
                                    mainAxisExtent: compact ? 31 : 34,
                                  ),
                              itemBuilder: (context, index) {
                                final item = filtered[index];
                                return InkWell(
                                  onTap: () =>
                                      setState(() => _selectedItem = item),
                                  borderRadius: BorderRadius.circular(3),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.panel,
                                      border: Border.all(color: palette.line),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: palette.ink,
                                              fontSize: compact ? 10.5 : 11.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          '×${item.count}',
                                          style: TextStyle(
                                            color: palette.gold,
                                            fontFamily: 'monospace',
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                ),
              ],
            );

            if (!sideBySide) return mainArea;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sidebar,
                Expanded(child: mainArea),
              ],
            );
          },
        ),
        if (_selectedItem != null) _buildInlineItemDetail(_selectedItem!),
      ],
    );
  }
}

class _ChatView extends StatelessWidget {
  const _ChatView({
    required this.snapshot,
    required this.config,
    required this.palette,
  });

  final MudSnapshot snapshot;
  final MudPanelDefinition? config;
  final MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    final messages = snapshot.chats.take(config?.maxItems ?? 200).toList();
    if (messages.isEmpty) return const _EmptyPanel(text: '暂无聊天消息');
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(10),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final message = messages[messages.length - index - 1];
        final sender = message.sender == null ? '' : '${message.sender}：';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.line)),
          ),
          child: Text(
            '[${message.channel}] $sender${message.text}',
            style: TextStyle(color: palette.ink, fontSize: 12, height: 1.45),
          ),
        );
      },
    );
  }
}

class _RoomView extends StatelessWidget {
  const _RoomView({
    required this.snapshot,
    required this.config,
    required this.palette,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudPanelDefinition? config;
  final MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final room = snapshot.room;
    if (room == null) return const _EmptyPanel(text: '当前区服没有地图数据');
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Text(
          room.name.isEmpty ? room.id : room.name,
          style: TextStyle(
            color: palette.accent,
            fontFamilyFallback: MudChromePalette.serifFallback,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          room.description.isEmpty ? '暂无房间描述。' : room.description,
          style: TextStyle(color: palette.ink, fontSize: 12, height: 1.5),
        ),
        if (room.exits.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('可用出口', style: TextStyle(color: palette.muted, fontSize: 11)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final exit in room.exits.take(config?.maxItems ?? 12))
                ActionChip(
                  label: Text(exit),
                  backgroundColor: palette.terminal,
                  side: BorderSide(color: palette.line),
                  labelStyle: TextStyle(color: palette.ink, fontSize: 11),
                  onPressed: () => onCommand?.call(exit),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        text,
        style: TextStyle(
          color: Theme.of(context).colorScheme.outline,
          fontSize: 12.5,
        ),
      ),
    );
  }
}
