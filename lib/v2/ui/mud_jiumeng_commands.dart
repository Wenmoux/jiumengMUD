/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudCommand 与工作区色板。
 * [OUTPUT]: 旧梦工作台的行事指令、移动地图和功能入口。
 * [POS]: 旧梦工作台的中央操作区与右侧功能区。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _NativeCommandDeck extends StatefulWidget {
  const _NativeCommandDeck({
    required this.snapshot,
    required this.profile,
    required this.palette,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  State<_NativeCommandDeck> createState() => _NativeCommandDeckState();
}

class _NativeCommandDeckState extends State<_NativeCommandDeck> {
  String? _selectedGroup;

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final profile = widget.profile;
    final palette = widget.palette;
    final onCommand = widget.onCommand;
    final commands = _nativeCommands(snapshot, profile);
    final groups = <String, List<MudCommand>>{};
    for (final command in commands) {
      groups.putIfAbsent(command.group, () => []).add(command);
    }
    final selectedGroup = groups.containsKey(_selectedGroup)
        ? _selectedGroup
        : groups.isEmpty
        ? null
        : groups.keys.first;
    final visible = (selectedGroup == null ? commands : groups[selectedGroup]!)
        .toList(growable: false);
    return _NativePanel(
      palette: palette,
      title: _workbenchLabel(profile, 'commandTitle', '行事指令'),
      icon: Icons.bolt_outlined,
      trailing: Text(
        groups.isEmpty ? '暂无' : '${groups.length} 组',
        style: TextStyle(color: palette.muted, fontSize: 10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: visible.isEmpty
            ? const _NativeEmptyText(text: '等待服务端菜单或区服配置')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: GridView.builder(
                      padding: EdgeInsets.zero,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 5,
                            mainAxisSpacing: 4,
                            crossAxisSpacing: 4,
                            childAspectRatio: 1.55,
                          ),
                      itemCount: visible.length,
                      itemBuilder: (context, index) => _NativeCommandButton(
                        command: visible[index],
                        palette: palette,
                        onCommand: onCommand,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final group in groups.keys)
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: TextButton(
                              onPressed: () {
                                setState(() => _selectedGroup = group);
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: palette.muted,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              child: Text(
                                group,
                                style: const TextStyle(fontSize: 10),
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
  }
}

class _NativeCommandButton extends StatelessWidget {
  const _NativeCommandButton({
    required this.command,
    required this.palette,
    this.onCommand,
  });

  final MudCommand command;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: command.command.trim().isEmpty
          ? null
          : () => onCommand?.call(command.command),
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.ink,
        backgroundColor: palette.terminal,
        side: BorderSide(color: palette.line),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(3)),
        ),
      ),
      child: Text(
        command.label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 11, height: 1.15),
      ),
    );
  }
}

class _NativeMiniMap extends StatelessWidget {
  const _NativeMiniMap({
    required this.room,
    required this.profile,
    required this.palette,
    this.onCommand,
  });

  final MudRoomSnapshot? room;
  final MudServerProfile? profile;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final exits = room?.exits ?? const <String>[];
    final configured = profile?.workbench.directions
        .where((direction) => direction.visible)
        .toList(growable: false);
    final directions = configured == null || configured.isEmpty
        ? [
            for (final exit in exits)
              MudDirectionDefinition(id: exit, label: exit, command: exit),
          ]
        : configured;
    return _NativePanel(
      palette: palette,
      title: _workbenchLabel(profile, 'mapTitle', '移动地图'),
      icon: Icons.explore_outlined,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          children: [
            for (final direction in directions)
              _NativeMapCell(
                label: direction.label,
                enabled: exits.any(direction.matchesExit),
                palette: palette,
                onTap: () => onCommand?.call(direction.command),
              ),
          ],
        ),
      ),
    );
  }
}

class _NativeMapCell extends StatelessWidget {
  const _NativeMapCell({
    required this.label,
    required this.enabled,
    required this.palette,
    this.onTap,
  });

  final String label;
  final bool enabled;
  final _MudChromePalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: enabled ? onTap : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: enabled
            ? palette.ink
            : palette.muted.withValues(alpha: .45),
        backgroundColor: enabled ? palette.terminal : palette.shell,
        side: BorderSide(color: palette.line),
        padding: const EdgeInsets.all(2),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(3)),
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 10),
      ),
    );
  }
}

class _NativeTopActions extends StatelessWidget {
  const _NativeTopActions({
    required this.profile,
    required this.palette,
    this.onCommand,
  });

  final MudServerProfile? profile;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final configured = profile?.workbench.topActions ?? const <MudCommand>[];
    final visible = configured.take(6).toList();
    return _NativePanel(
      palette: palette,
      title: _workbenchLabel(profile, 'topActionsTitle', '功能入口'),
      icon: Icons.apps_outlined,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: GridView.builder(
          padding: EdgeInsets.zero,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 2.4,
          ),
          itemCount: visible.length,
          itemBuilder: (context, index) => _NativeCommandButton(
            command: visible[index],
            palette: palette,
            onCommand: onCommand,
          ),
        ),
      ),
    );
  }
}
