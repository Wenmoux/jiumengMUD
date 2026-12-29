import 'package:flutter/material.dart';

import '../events.dart';
import '../protocol.dart';
import '../session.dart';

class MudV2Workspace extends StatelessWidget {
  const MudV2Workspace({
    super.key,
    required this.snapshot,
    this.profile,
    this.phase = MudSessionPhase.idle,
    this.mode = MudViewMode.workbench,
    this.theme = MudTerminalTheme.jiumeng,
    this.error,
    this.sessions = const [],
    this.onCommand,
    this.onConnect,
    this.onDisconnect,
    this.onModeChanged,
    this.onThemeChanged,
    this.onOpenPlugins,
    this.onOpenProfiles,
    this.onOpenSessions,
    this.onOpenRemote,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudViewMode mode;
  final MudTerminalTheme theme;
  final String? error;
  final List<MudWorkspaceSession> sessions;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onConnect;
  final VoidCallback? onDisconnect;
  final ValueChanged<MudViewMode>? onModeChanged;
  final ValueChanged<MudTerminalTheme>? onThemeChanged;
  final VoidCallback? onOpenPlugins;
  final VoidCallback? onOpenProfiles;
  final VoidCallback? onOpenSessions;
  final VoidCallback? onOpenRemote;

  @override
  Widget build(BuildContext context) {
    final layout = profile?.layout ?? const MudLayoutDefinition();
    final colorScheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colorScheme.surface,
      child: Column(
        children: [
          _WorkspaceToolbar(
            profile: profile,
            phase: phase,
            mode: mode,
            theme: theme,
            error: error,
            sessions: sessions,
            onConnect: onConnect,
            onDisconnect: onDisconnect,
            onModeChanged: onModeChanged,
            onThemeChanged: onThemeChanged,
            onOpenPlugins: onOpenPlugins,
            onOpenProfiles: onOpenProfiles,
            onOpenSessions: onOpenSessions,
            onOpenRemote: onOpenRemote,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final showPanels = mode == MudViewMode.workbench;
                if (!showPanels) {
                  return _TerminalColumn(
                    snapshot: snapshot,
                    profile: profile,
                    theme: theme,
                    showQuickCommands: layout.showQuickCommands,
                    onCommand: onCommand,
                  );
                }
                if (constraints.maxWidth < 820) {
                  return Column(
                    children: [
                      Expanded(
                        child: _TerminalColumn(
                          snapshot: snapshot,
                          profile: profile,
                          theme: theme,
                          showQuickCommands: layout.showQuickCommands,
                          onCommand: onCommand,
                        ),
                      ),
                      SizedBox(
                        height: 270,
                        child: _SidePanels(
                          snapshot: snapshot,
                          profile: profile,
                          layout: layout,
                          onCommand: onCommand,
                        ),
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(
                      child: _TerminalColumn(
                        snapshot: snapshot,
                        profile: profile,
                        theme: theme,
                        showQuickCommands: layout.showQuickCommands,
                        onCommand: onCommand,
                      ),
                    ),
                    SizedBox(
                      width: layout.rightPanelWidth.toDouble(),
                      child: _SidePanels(
                        snapshot: snapshot,
                        profile: profile,
                        layout: layout,
                        onCommand: onCommand,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class MudWorkspaceSession {
  const MudWorkspaceSession({
    required this.id,
    required this.name,
    required this.phase,
    this.active = false,
  });

  final String id;
  final String name;
  final MudSessionPhase phase;
  final bool active;
}

class _WorkspaceToolbar extends StatelessWidget {
  const _WorkspaceToolbar({
    required this.profile,
    required this.phase,
    required this.mode,
    required this.theme,
    required this.sessions,
    this.error,
    this.onConnect,
    this.onDisconnect,
    this.onModeChanged,
    this.onThemeChanged,
    this.onOpenPlugins,
    this.onOpenProfiles,
    this.onOpenSessions,
    this.onOpenRemote,
  });

  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudViewMode mode;
  final MudTerminalTheme theme;
  final List<MudWorkspaceSession> sessions;
  final String? error;
  final VoidCallback? onConnect;
  final VoidCallback? onDisconnect;
  final ValueChanged<MudViewMode>? onModeChanged;
  final ValueChanged<MudTerminalTheme>? onThemeChanged;
  final VoidCallback? onOpenPlugins;
  final VoidCallback? onOpenProfiles;
  final VoidCallback? onOpenSessions;
  final VoidCallback? onOpenRemote;

  @override
  Widget build(BuildContext context) {
    final connected = phase == MudSessionPhase.connected;
    final busy =
        phase == MudSessionPhase.connecting || phase == MudSessionPhase.closing;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Icon(
              connected ? Icons.circle : Icons.circle_outlined,
              size: 12,
              color: connected ? Colors.green : scheme.outline,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                profile?.name ?? '选择区服',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (error != null)
              Tooltip(
                message: error!,
                child: Semantics(
                  label: '查看连接错误',
                  child: Icon(Icons.error_outline, color: scheme.error),
                ),
              ),
            if (onOpenProfiles != null)
              IconButton(
                tooltip: '切换区服',
                onPressed: onOpenProfiles,
                icon: const Icon(Icons.storage_outlined),
              ),
            if (onOpenSessions != null)
              IconButton(
                tooltip: '切换会话',
                onPressed: onOpenSessions,
                icon: Badge(
                  isLabelVisible: sessions.length > 1,
                  label: Text('${sessions.length}'),
                  child: const Icon(Icons.layers_outlined),
                ),
              ),
            if (onOpenRemote != null)
              IconButton(
                tooltip: '开启远程',
                onPressed: onOpenRemote,
                icon: const Icon(Icons.public),
              ),
            if (onOpenPlugins != null)
              IconButton(
                tooltip: '打开自动化',
                onPressed: onOpenPlugins,
                icon: const Icon(Icons.extension_outlined),
              ),
            PopupMenuButton<MudTerminalTheme>(
              tooltip: '终端外观',
              initialValue: theme,
              onSelected: onThemeChanged,
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: MudTerminalTheme.jiumeng,
                  child: Text('旧梦宣纸'),
                ),
                PopupMenuItem(
                  value: MudTerminalTheme.jiumengDark,
                  child: Text('旧梦黑金'),
                ),
                PopupMenuItem(
                  value: MudTerminalTheme.classic,
                  child: Text('经典终端'),
                ),
                PopupMenuItem(
                  value: MudTerminalTheme.clean,
                  child: Text('简洁终端'),
                ),
                PopupMenuItem(
                  value: MudTerminalTheme.compact,
                  child: Text('紧凑终端'),
                ),
              ],
              icon: const Icon(Icons.palette_outlined),
            ),
            PopupMenuButton<MudViewMode>(
              tooltip: '显示模式',
              initialValue: mode,
              onSelected: onModeChanged,
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: MudViewMode.workbench,
                  child: Text('工作台模式'),
                ),
                PopupMenuItem(
                  value: MudViewMode.terminal,
                  child: Text('纯终端模式'),
                ),
              ],
              icon: const Icon(Icons.view_quilt_outlined),
            ),
            const SizedBox(width: 4),
            if (connected)
              OutlinedButton.icon(
                onPressed: busy ? null : onDisconnect,
                icon: const Icon(Icons.link_off, size: 18),
                label: Text(phase == MudSessionPhase.closing ? '断开中' : '断开'),
              )
            else
              FilledButton.icon(
                onPressed: busy || profile == null ? null : onConnect,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link, size: 18),
                label: Text(switch (phase) {
                  MudSessionPhase.connecting => '连接中',
                  MudSessionPhase.closing => '断开中',
                  _ => profile == null ? '选择区服' : '连接',
                }),
              ),
          ],
        ),
      ),
    );
  }
}

class _TerminalColumn extends StatelessWidget {
  const _TerminalColumn({
    required this.snapshot,
    required this.profile,
    required this.theme,
    required this.showQuickCommands,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudTerminalTheme theme;
  final bool showQuickCommands;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final commands =
        profile?.commands.where((item) => item.visible).toList() ??
        const <MudCommand>[];
    final terminalColor = switch (theme) {
      MudTerminalTheme.jiumeng => const Color(0xfffaf7f0),
      MudTerminalTheme.jiumengDark => const Color(0xff171816),
      MudTerminalTheme.classic => const Color(0xff101514),
      MudTerminalTheme.clean => Theme.of(context).colorScheme.surface,
      MudTerminalTheme.compact => const Color(0xff151719),
    };
    final textColor = switch (theme) {
      MudTerminalTheme.jiumeng => const Color(0xff30332e),
      MudTerminalTheme.jiumengDark => const Color(0xffe8e3d7),
      MudTerminalTheme.clean => Theme.of(context).colorScheme.onSurface,
      _ => const Color(0xffd7e5df),
    };
    return Column(
      children: [
        Expanded(
          child: ColoredBox(
            color: terminalColor,
            child: _TerminalOutput(
              snapshot: snapshot,
              textColor: textColor,
              compact: theme == MudTerminalTheme.compact,
            ),
          ),
        ),
        if (showQuickCommands && commands.isNotEmpty)
          _QuickCommandBar(commands: commands, onCommand: onCommand),
        _CommandInput(onCommand: onCommand),
      ],
    );
  }
}

class _TerminalOutput extends StatelessWidget {
  const _TerminalOutput({
    required this.snapshot,
    required this.textColor,
    required this.compact,
  });

  final MudSnapshot snapshot;
  final Color textColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final lines = snapshot.terminalLines;
    if (lines.isEmpty) {
      return Center(
        child: Text(
          '连接后显示服务器输出',
          style: TextStyle(color: textColor.withValues(alpha: .6)),
        ),
      );
    }
    return ListView.builder(
      reverse: true,
      padding: EdgeInsets.fromLTRB(12, compact ? 6 : 12, 12, 12),
      itemCount: lines.length,
      itemBuilder: (context, index) {
        final line = lines[lines.length - index - 1];
        return SelectableText(
          line.text,
          style: TextStyle(
            color: textColor,
            fontFamily: 'monospace',
            fontSize: compact ? 12 : 13,
            height: compact ? 1.18 : 1.35,
          ),
        );
      },
    );
  }
}

class _CommandInput extends StatefulWidget {
  const _CommandInput({this.onCommand});

  final ValueChanged<String>? onCommand;

  @override
  State<_CommandInput> createState() => _CommandInputState();
}

class _CommandInputState extends State<_CommandInput> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final command = _controller.text.trim();
    if (command.isEmpty) return;
    widget.onCommand?.call(command);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: TextField(
        controller: _controller,
        textInputAction: TextInputAction.send,
        decoration: InputDecoration(
          hintText: '输入命令',
          prefixIcon: const Icon(Icons.chevron_right),
          suffixIcon: IconButton(
            tooltip: '执行命令',
            onPressed: _submit,
            icon: const Icon(Icons.send),
          ),
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
      ),
    );
  }
}

class _QuickCommandBar extends StatelessWidget {
  const _QuickCommandBar({required this.commands, this.onCommand});

  final List<MudCommand> commands;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<MudCommand>>{};
    for (final command in commands) {
      groups.putIfAbsent(command.group, () => []).add(command);
    }
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final group in groups.entries) ...[
            if (groups.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
                child: Text(
                  group.key,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            for (final command in group.value)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: OutlinedButton(
                  onPressed: () => onCommand?.call(command.command),
                  child: Text(command.label),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _SidePanels extends StatelessWidget {
  const _SidePanels({
    required this.snapshot,
    required this.profile,
    required this.layout,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudLayoutDefinition layout;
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
      views.add(_AttributesView(snapshot: snapshot, profile: profile));
    }
    if (layout.showInventory && panelVisible('inventory', 'inventory')) {
      tabs.add(const Tab(text: '背包'));
      views.add(_InventoryView(snapshot: snapshot));
    }
    if (layout.showChat && panelVisible('chat', 'chat')) {
      tabs.add(const Tab(text: '聊天'));
      views.add(_ChatView(snapshot: snapshot));
    }
    if (layout.showRoom && panelVisible('room', 'room')) {
      tabs.add(const Tab(text: '房间'));
      views.add(_RoomView(snapshot: snapshot, onCommand: onCommand));
    }
    if (tabs.isEmpty) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: DefaultTabController(
        length: tabs.length,
        child: Column(
          children: [
            TabBar(tabs: tabs, isScrollable: true),
            Expanded(child: TabBarView(children: views)),
          ],
        ),
      ),
    );
  }
}

class _AttributesView extends StatelessWidget {
  const _AttributesView({required this.snapshot, required this.profile});

  final MudSnapshot snapshot;
  final MudServerProfile? profile;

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
    return ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(entry.key),
          trailing: Text(
            entry.value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        );
      },
    );
  }
}

class _InventoryView extends StatelessWidget {
  const _InventoryView({required this.snapshot});

  final MudSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    if (snapshot.inventory.isEmpty) return const _EmptyPanel(text: '等待背包解析');
    return ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: snapshot.inventory.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = snapshot.inventory[index];
        return ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(item.name),
          subtitle: item.category.isEmpty ? null : Text(item.category),
          trailing: Text('×${item.count}'),
        );
      },
    );
  }
}

class _ChatView extends StatelessWidget {
  const _ChatView({required this.snapshot});

  final MudSnapshot snapshot;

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
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text('[${message.channel}] $sender${message.text}'),
        );
      },
    );
  }
}

class _RoomView extends StatelessWidget {
  const _RoomView({required this.snapshot, this.onCommand});

  final MudSnapshot snapshot;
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
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(room.description),
        if (room.exits.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('出口', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final exit in room.exits)
                ActionChip(
                  label: Text(exit),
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
