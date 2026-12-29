/*
 * [INPUT]: MudSnapshot、MudServerProfile 与工作区色板。
 * [OUTPUT]: 属性、背包、聊天和房间的统一右侧面板。
 * [POS]: 工作区右侧信息区域。所有协议数据先进入 MudSnapshot，再由此处渲染。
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
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final tabs = <Widget>[];
    final views = <Widget>[];
    bool panelVisible(String id, String kind) {
      final configured = profile?.panels ?? const <MudPanelDefinition>[];
      if (configured.isEmpty) return true;
      return configured.any((item) {
        if (!item.visible) return false;
        if (item.id == id || item.kind == kind) return true;
        return kind == 'attributes' &&
            (item.kind == 'fields' || item.kind == 'status');
      });
    }
    if (layout.showAttributes && panelVisible('attributes', 'attributes')) {
      tabs.add(const Tab(text: '属性'));
      views.add(
        _AttributesView(
          snapshot: snapshot,
          profile: profile,
          palette: palette,
        ),
      );
    }
    if (layout.showInventory && panelVisible('inventory', 'inventory')) {
      tabs.add(const Tab(text: '背包'));
      views.add(_InventoryView(snapshot: snapshot, palette: palette));
    }
    if (layout.showChat && panelVisible('chat', 'chat')) {
      tabs.add(const Tab(text: '聊天'));
      views.add(_ChatView(snapshot: snapshot, palette: palette));
    }
    if (layout.showRoom && panelVisible('room', 'room')) {
      tabs.add(const Tab(text: '房间'));
      views.add(
        _RoomView(
          snapshot: snapshot,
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
              height: 38,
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
                labelStyle: const TextStyle(fontSize: 12),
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
    required this.profile,
    required this.palette,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final _MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    final configured =
        profile?.panels
            .where((item) => item.kind == 'attributes' || item.kind == 'fields')
            .expand((item) => item.fields)
            .where((item) => item.visible)
            .toList() ??
        const <MudPanelField>[];
    final entries = configured.isEmpty
        ? snapshot.attributes.entries.toList()
        : [
            for (final field in configured)
              MapEntry(field.label, snapshot.attributes[field.key] ?? '—'),
          ];
    if (entries.isEmpty) return const _EmptyPanel(text: '等待属性解析');
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: entries.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 5,
        crossAxisSpacing: 5,
        childAspectRatio: 1.8,
      ),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            color: palette.terminal,
            border: Border.all(color: palette.line),
            borderRadius: const BorderRadius.all(Radius.circular(3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                entry.key,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.muted, fontSize: 11),
              ),
              const SizedBox(height: 2),
              Text(
                entry.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InventoryView extends StatelessWidget {
  const _InventoryView({required this.snapshot, required this.palette});

  final MudSnapshot snapshot;
  final _MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    if (snapshot.inventory.isEmpty) return const _EmptyPanel(text: '等待背包解析');
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: snapshot.inventory.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 5,
        crossAxisSpacing: 5,
        childAspectRatio: 1.9,
      ),
      itemBuilder: (context, index) {
        final item = snapshot.inventory[index];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            color: palette.terminal,
            border: Border.all(color: palette.line),
            borderRadius: const BorderRadius.all(Radius.circular(3)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.ink, fontSize: 12),
                    ),
                    if (item.category.isNotEmpty)
                      Text(
                        item.category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.muted, fontSize: 10),
                      ),
                  ],
                ),
              ),
              Text(
                '×${item.count}',
                style: TextStyle(
                  color: palette.secondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ChatView extends StatelessWidget {
  const _ChatView({required this.snapshot, required this.palette});

  final MudSnapshot snapshot;
  final _MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    if (snapshot.chats.isEmpty) return const _EmptyPanel(text: '等待聊天消息');
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(10),
      itemCount: snapshot.chats.length,
      itemBuilder: (context, index) {
        final message = snapshot.chats[snapshot.chats.length - index - 1];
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
    required this.palette,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final room = snapshot.room;
    if (room == null) return const _EmptyPanel(text: '等待房间解析');
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Text(
          room.name.isEmpty ? room.id : room.name,
          style: TextStyle(
            color: palette.accent,
            fontFamily: 'serif',
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          room.description,
          style: TextStyle(color: palette.ink, fontSize: 12, height: 1.5),
        ),
        if (room.exits.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            '出口',
            style: TextStyle(color: palette.muted, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final exit in room.exits)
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
        style: TextStyle(color: Theme.of(context).colorScheme.outline),
      ),
    );
  }
}
