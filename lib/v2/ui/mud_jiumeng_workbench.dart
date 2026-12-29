/*
 * [INPUT]: MudSnapshot、MudServerProfile 与工作区色板。
 * [OUTPUT]: 旧梦三卷工作台，显示人物、场景、行事指令、地图和聊天面板。
 * [POS]: V2 的非终端投影。ZJ 结构化事件与 ANSI JSON 解析事件都只通过快照进入这里。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _JiumengWorkbench extends StatelessWidget {
  const _JiumengWorkbench({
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
  Widget build(BuildContext context) {
    final layout = profile?.layout ?? const MudLayoutDefinition();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 860) {
          return _JiumengNarrowLayout(
            snapshot: snapshot,
            profile: profile,
            palette: palette,
            onCommand: onCommand,
          );
        }
        final leftWidth = layout.leftPanelWidth
            .toDouble()
            .clamp(220, 300)
            .toDouble();
        final rightWidth = layout.rightPanelWidth
            .toDouble()
            .clamp(280, 360)
            .toDouble();
        return Padding(
          padding: const EdgeInsets.all(6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: leftWidth,
                child: _NativeLeftRail(
                  snapshot: snapshot,
                  profile: profile,
                  palette: palette,
                  onCommand: onCommand,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _NativeCenterColumn(
                  snapshot: snapshot,
                  profile: profile,
                  palette: palette,
                  onCommand: onCommand,
                ),
              ),
              const SizedBox(width: 7),
              SizedBox(
                width: rightWidth,
                child: _NativeRightRail(
                  snapshot: snapshot,
                  profile: profile,
                  palette: palette,
                  onCommand: onCommand,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _JiumengNarrowLayout extends StatelessWidget {
  const _JiumengNarrowLayout({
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
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Material(
            color: palette.toolbar,
            child: TabBar(
              labelColor: palette.accent,
              unselectedLabelColor: palette.muted,
              indicatorColor: palette.accent,
              tabs: const [
                Tab(text: '江湖'),
                Tab(text: '人物'),
                Tab(text: '传音'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _NativeCenterColumn(
                  snapshot: snapshot,
                  profile: profile,
                  palette: palette,
                  onCommand: onCommand,
                ),
                _NativeLeftRail(
                  snapshot: snapshot,
                  profile: profile,
                  palette: palette,
                  onCommand: onCommand,
                ),
                _NativeRightRail(
                  snapshot: snapshot,
                  profile: profile,
                  palette: palette,
                  onCommand: onCommand,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NativeLeftRail extends StatelessWidget {
  const _NativeLeftRail({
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
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: _NativePanel(
            palette: palette,
            title: _workbenchLabel(profile, 'peopleTitle', '此处人物与物件'),
            icon: Icons.people_alt_outlined,
            child: _NativeEmptyText(
              text: _workbenchLabel(profile, 'peopleEmpty', '此间无人'),
            ),
          ),
        ),
        const SizedBox(height: 7),
        SizedBox(
          height: 118,
          child: _NativeActionPanel(
            snapshot: snapshot,
            profile: profile,
            palette: palette,
            onCommand: onCommand,
          ),
        ),
        const SizedBox(height: 7),
        SizedBox(
          height: 198,
          child: _NativeCharacterCard(
            attributes: snapshot.attributes,
            profile: profile,
            palette: palette,
          ),
        ),
      ],
    );
  }
}

class _NativeCenterColumn extends StatelessWidget {
  const _NativeCenterColumn({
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
  Widget build(BuildContext context) {
    return Column(
      children: [
        _NativeGpsHeader(
          room: snapshot.room,
          profile: profile,
          palette: palette,
          onCommand: onCommand,
        ),
        const SizedBox(height: 7),
        _NativeRoomSummary(
          room: snapshot.room,
          profile: profile,
          palette: palette,
        ),
        const SizedBox(height: 7),
        Expanded(
          child: _NativeStory(
            snapshot: snapshot,
            profile: profile,
            palette: palette,
          ),
        ),
        const SizedBox(height: 7),
        SizedBox(
          height: 176,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _NativeCommandDeck(
                  snapshot: snapshot,
                  profile: profile,
                  palette: palette,
                  onCommand: onCommand,
                ),
              ),
              const SizedBox(width: 7),
              SizedBox(
                width: 230,
                child: _NativeMiniMap(
                  room: snapshot.room,
                  profile: profile,
                  palette: palette,
                  onCommand: onCommand,
                ),
              ),
            ],
          ),
        ),
        _CommandInput(palette: palette, onCommand: onCommand),
      ],
    );
  }
}

class _NativeRightRail extends StatelessWidget {
  const _NativeRightRail({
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
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 82,
          child: _NativeTopActions(
            profile: profile,
            palette: palette,
            onCommand: onCommand,
          ),
        ),
        const SizedBox(height: 7),
        Expanded(
          child: _NativeChatPanel(
            snapshot: snapshot,
            profile: profile,
            palette: palette,
            onCommand: onCommand,
          ),
        ),
      ],
    );
  }
}

class _NativePanel extends StatelessWidget {
  const _NativePanel({
    required this.palette,
    required this.title,
    required this.child,
    this.icon,
    this.trailing,
  });

  final _MudChromePalette palette;
  final String title;
  final Widget child;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: palette.line),
        borderRadius: const BorderRadius.all(Radius.circular(4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: palette.panelHeader,
              border: Border(bottom: BorderSide(color: palette.line)),
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: palette.accent),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                trailing ?? const SizedBox.shrink(),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _NativeEmptyText extends StatelessWidget {
  const _NativeEmptyText({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
        child: Text(
          text,
          style: TextStyle(
            color: Theme.of(context).colorScheme.outline,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _NativeActionPanel extends StatelessWidget {
  const _NativeActionPanel({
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
  Widget build(BuildContext context) {
    final commands = _nativeCommands(snapshot, profile);
    return _NativePanel(
      palette: palette,
      title: '快捷操作',
      icon: Icons.bolt_outlined,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: GridView.count(
          crossAxisCount: 2,
          childAspectRatio: 3.4,
          mainAxisSpacing: 5,
          crossAxisSpacing: 5,
          children: [
            for (final command in commands.take(4))
              _NativeCommandButton(
                command: command,
                palette: palette,
                onCommand: onCommand,
              ),
            if (commands.isEmpty) const _NativeEmptyText(text: '暂无快捷操作'),
          ],
        ),
      ),
    );
  }
}
