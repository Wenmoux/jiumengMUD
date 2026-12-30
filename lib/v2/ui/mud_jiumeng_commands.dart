/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudUiSettings、MudGpsState 与工作区色板。
 * [OUTPUT]: 旧梦工作台的分组行事指令（合并服务端/区服/自定义命令）、3×3 经典移动地图与右上 6 入口。
 * [POS]: 旧梦原生工作台的中央操作区与右卷顶部快捷区。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _NativeCommandDeck extends StatefulWidget {
  const _NativeCommandDeck({
    required this.snapshot,
    required this.profile,
    required this.palette,
    required this.settings,
    this.onCommand,
    this.onSettingsChanged,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final ValueChanged<String>? onCommand;
  final ValueChanged<MudUiSettings>? onSettingsChanged;

  @override
  State<_NativeCommandDeck> createState() => _NativeCommandDeckState();
}

class _NativeCommandDeckState extends State<_NativeCommandDeck> {
  String? _selectedGroup;
  String? _busyCommandId;
  bool _collapsed = false;

  Future<void> _runCommand(MudCommand command) async {
    final trimmed = command.command.trim();
    if (trimmed.isEmpty) return;
    if (_busyCommandId == command.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('正在查询，请稍候'),
          duration: Duration(milliseconds: 900),
        ),
      );
      return;
    }
    if (command.confirm) {
      final ok = await showMudConfirmDialog(
        context,
        palette: widget.palette,
        title: '确认执行「${command.label}」',
        message: '将向当前区服发送指令：$trimmed',
        confirmLabel: '执行指令',
        danger: true,
      );
      if (!ok) return;
    }
    setState(() => _busyCommandId = command.id);
    widget.onCommand?.call(trimmed);
    Future<void>.delayed(const Duration(milliseconds: 450), () {
      if (mounted && _busyCommandId == command.id) {
        setState(() => _busyCommandId = null);
      }
    });
  }

  Future<void> _addCustomCommand() async {
    final created = await showMudCommandEditorDialog(
      context,
      palette: widget.palette,
      title: '新增行事指令',
      defaultGroup: _selectedGroup ?? '自定',
    );
    if (created == null) return;
    final next = [...widget.settings.customCommands, created];
    widget.onSettingsChanged?.call(
      widget.settings.copyWith(customCommands: next),
    );
    setState(() => _selectedGroup = created.group);
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final commands = _mergedNativeCommands(
      widget.snapshot,
      widget.profile,
      widget.settings,
    );
    final groups = _groupNativeCommands(commands);
    final groupKeys = groups.keys.toList();
    final selectedGroup = groups.containsKey(_selectedGroup)
        ? _selectedGroup
        : (groupKeys.isEmpty ? null : groupKeys.first);
    final visible = (selectedGroup == null ? commands : groups[selectedGroup]!)
        .toList(growable: false);

    return _NativePanel(
      palette: palette,
      title: _workbenchLabel(widget.profile, 'commandTitle', '行事指令'),
      icon: Icons.bolt_outlined,
      compactHeader: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: _addCustomCommand,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Text(
                '编辑',
                style: TextStyle(color: palette.muted, fontSize: 10.5),
              ),
            ),
          ),
          InkWell(
            onTap: () => setState(() => _collapsed = !_collapsed),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                _collapsed ? '展开' : '收起',
                style: TextStyle(color: palette.muted, fontSize: 10.5),
              ),
            ),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 5, 6, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_collapsed)
              Expanded(
                child: visible.isEmpty
                    ? _NativeEmptyText(
                        text: '等待服务端菜单或区服配置',
                        actionLabel: '添加自定义指令',
                        onAction: _addCustomCommand,
                      )
                    : LayoutBuilder(
                        builder: (context, bounds) {
                          final cols = bounds.maxWidth >= 420
                              ? 5
                              : bounds.maxWidth >= 290
                              ? 4
                              : 3;
                          final tileHeight = ((bounds.maxHeight - 4) / 2).clamp(
                            34.0,
                            44.0,
                          );
                          return GridView.builder(
                            padding: EdgeInsets.zero,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  mainAxisSpacing: 4,
                                  crossAxisSpacing: 4,
                                  mainAxisExtent: tileHeight,
                                ),
                            itemCount: visible.length,
                            itemBuilder: (context, index) {
                              final cmd = visible[index];
                              return _NativeCommandButton(
                                command: cmd,
                                palette: palette,
                                loading: _busyCommandId == cmd.id,
                                stackFourChars: true,
                                onTapOverride: () => _runCommand(cmd),
                              );
                            },
                          );
                        },
                      ),
              ),
            if (!_collapsed) const SizedBox(height: 4),
            // 底部固定分类条（4字两排紧凑，含 + 与 自定）
            SizedBox(
              height: 32,
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final group in groupKeys)
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: InkWell(
                                onTap: () => setState(() {
                                  _collapsed = false;
                                  _selectedGroup = group;
                                }),
                                borderRadius: BorderRadius.circular(3),
                                child: Container(
                                  height: 30,
                                  constraints: const BoxConstraints(
                                    minWidth: 42,
                                  ),
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: group == selectedGroup
                                        ? palette.accentSoft
                                        : palette.sunken,
                                    border: Border.all(
                                      color: group == selectedGroup
                                          ? palette.accent
                                          : palette.line,
                                    ),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    _compactTwoLineLabel(group),
                                    maxLines: 2,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: group == selectedGroup
                                          ? palette.accent
                                          : palette.muted,
                                      fontSize: 10,
                                      height: 1.08,
                                      fontWeight: group == selectedGroup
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
                  ),
                  Tooltip(
                    message: '新增自定义指令',
                    child: InkWell(
                      onTap: _addCustomCommand,
                      borderRadius: BorderRadius.circular(3),
                      child: Container(
                        width: 28,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: palette.sunken,
                          border: Border.all(color: palette.line),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Icon(Icons.add, size: 15, color: palette.muted),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: _addCustomCommand,
                    borderRadius: BorderRadius.circular(3),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: palette.sunken,
                        border: Border.all(color: palette.line),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        '自定',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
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
  }
}

class _NativeCommandButton extends StatelessWidget {
  const _NativeCommandButton({
    required this.command,
    required this.palette,
    this.onCommand,
    this.onTapOverride,
    this.loading = false,
    this.stackFourChars = false,
    this.fontSize = 11,
  });

  final MudCommand command;
  final MudChromePalette palette;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onTapOverride;
  final bool loading;
  final bool stackFourChars;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final enabled = command.command.trim().isNotEmpty;
    final display = loading
        ? '查询中'
        : (stackFourChars
              ? _compactTwoLineLabel(command.label)
              : command.label);
    return Tooltip(
      message: '${command.label} (${command.command})',
      child: OutlinedButton(
        onPressed: !enabled
            ? null
            : (onTapOverride ?? () => onCommand?.call(command.command)),
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.ink,
          backgroundColor: loading ? palette.accentSoft : palette.terminal,
          side: BorderSide(color: loading ? palette.accent : palette.line),
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
          minimumSize: const Size(0, 26),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        ),
        child: Text(
          display,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: fontSize,
            height: 1.12,
            color: loading ? palette.accent : palette.ink,
          ),
        ),
      ),
    );
  }
}

/// 4字中文标签拆分为 2+2 两排紧凑排版（还原旧梦原版按钮与分类视觉节奏）。
String _compactTwoLineLabel(String raw) {
  final text = raw.trim();
  if (text.contains('\n')) return text;
  if (text.length == 4 && RegExp(r'^[\u4e00-\u9fff]{4}$').hasMatch(text)) {
    return '${text.substring(0, 2)}\n${text.substring(2)}';
  }
  return text;
}

/// 经典 3×3 九宫移动地图（中心高亮当前房间，四周显示八方出口，未开放方向显示淡点 ·）。
class _NativeMiniMap extends StatelessWidget {
  const _NativeMiniMap({
    required this.room,
    required this.profile,
    required this.palette,
    required this.gps,
    this.compact = false,
    this.showHeader = true,
    this.onCommand,
    this.onOpenMap,
    this.onGpsStop,
  });

  final MudRoomSnapshot? room;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final MudGpsState gps;
  final bool compact;
  final bool showHeader;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenMap;
  final VoidCallback? onGpsStop;

  static const _compassSlots = [
    ('northwest', '西北', ['nw', 'northwest', '西北']),
    ('north', '北', ['n', 'north', '北']),
    ('northeast', '东北', ['ne', 'northeast', '东北']),
    ('west', '西', ['w', 'west', '西']),
    ('center', '当前位置', <String>[]),
    ('east', '东', ['e', 'east', '东']),
    ('southwest', '西南', ['sw', 'southwest', '西南']),
    ('south', '南', ['s', 'south', '南']),
    ('southeast', '东南', ['se', 'southeast', '东南']),
  ];

  static const _verticalSlots = [
    ('up', '上', ['u', 'up', '上']),
    ('down', '下', ['d', 'down', '下']),
    ('in', '入', ['in', 'enter', '入']),
    ('out', '出', ['out', 'leave', '出']),
  ];

  String? _matchExit(List<String> exits, List<String> aliases) {
    for (final exit in exits) {
      final lower = exit.trim().toLowerCase();
      if (aliases.any((alias) => alias.trim().toLowerCase() == lower)) {
        return exit;
      }
    }
    return null;
  }

  List<MudDirectionDefinition> _directions() {
    final rawConfigured =
        profile?.workbench.directions ?? const <MudDirectionDefinition>[];
    if (rawConfigured.isNotEmpty) {
      return [
        for (final direction in rawConfigured)
          if (direction.visible) direction,
      ];
    }
    return const [
      MudDirectionDefinition(
        id: 'north',
        label: '北',
        command: 'north',
        matches: ['n', 'north', '北'],
        order: 10,
      ),
      MudDirectionDefinition(
        id: 'south',
        label: '南',
        command: 'south',
        matches: ['s', 'south', '南'],
        order: 20,
      ),
      MudDirectionDefinition(
        id: 'east',
        label: '东',
        command: 'east',
        matches: ['e', 'east', '东'],
        order: 30,
      ),
      MudDirectionDefinition(
        id: 'west',
        label: '西',
        command: 'west',
        matches: ['w', 'west', '西'],
        order: 40,
      ),
      MudDirectionDefinition(
        id: 'northeast',
        label: '东北',
        command: 'northeast',
        matches: ['ne', 'northeast', '东北'],
        order: 50,
      ),
      MudDirectionDefinition(
        id: 'northwest',
        label: '西北',
        command: 'northwest',
        matches: ['nw', 'northwest', '西北'],
        order: 60,
      ),
      MudDirectionDefinition(
        id: 'southeast',
        label: '东南',
        command: 'southeast',
        matches: ['se', 'southeast', '东南'],
        order: 70,
      ),
      MudDirectionDefinition(
        id: 'southwest',
        label: '西南',
        command: 'southwest',
        matches: ['sw', 'southwest', '西南'],
        order: 80,
      ),
      MudDirectionDefinition(
        id: 'up',
        label: '上',
        command: 'up',
        matches: ['u', 'up', '上'],
        order: 90,
      ),
      MudDirectionDefinition(
        id: 'down',
        label: '下',
        command: 'down',
        matches: ['d', 'down', '下'],
        order: 100,
      ),
      MudDirectionDefinition(
        id: 'in',
        label: '入',
        command: 'in',
        matches: ['in', 'enter', '入'],
        order: 110,
      ),
      MudDirectionDefinition(
        id: 'out',
        label: '出',
        command: 'out',
        matches: ['out', 'leave', '出'],
        order: 120,
      ),
    ];
  }

  MudDirectionDefinition? _directionForExit(
    List<MudDirectionDefinition> directions,
    String exit,
  ) {
    return directions.cast<MudDirectionDefinition?>().firstWhere(
      (direction) => direction?.matchesExit(exit) == true,
      orElse: () => null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final exits = room?.exits ?? const <String>[];
    final centerLabel = room?.name.isNotEmpty == true ? room!.name : '未定位';
    final directions = _directions();
    final compassSlots = _compassSlots;
    final verticalActive = [
      for (final direction in directions)
        if (direction.id.toLowerCase() == 'up' ||
            direction.id.toLowerCase() == 'down' ||
            direction.id.toLowerCase() == 'in' ||
            direction.id.toLowerCase() == 'out')
          for (final exit in exits)
            if (direction.matchesExit(exit)) (direction.label, exit),
    ];
    final fixedAliases = {
      for (final slot in compassSlots) ...slot.$3,
      ..._verticalSlots.expand((slot) => slot.$3),
    };
    final customActive = [
      for (final direction in directions)
        if (![
          direction.id,
          direction.command,
          ...direction.matches,
        ].any((item) => fixedAliases.contains(item.trim().toLowerCase())))
          for (final exit in exits)
            if (direction.matchesExit(exit))
              (direction.label, direction.command),
    ];

    final body = Padding(
      padding: EdgeInsets.all(compact ? 4 : 5),
      child: Column(
        children: [
          Expanded(
            child: Column(
              children: [
                for (var row = 0; row < 3; row++) ...[
                  if (row > 0) const SizedBox(height: 3),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var col = 0; col < 3; col++) ...[
                          if (col > 0) const SizedBox(width: 3),
                          Expanded(
                            child: _buildSlot(
                              context,
                              compassSlots[row * 3 + col],
                              exits,
                              centerLabel,
                              directions,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (verticalActive.isNotEmpty) ...[
            const SizedBox(height: 3),
            SizedBox(
              height: compact ? 19 : 22,
              child: Row(
                children: [
                  for (var i = 0; i < verticalActive.length; i++) ...[
                    if (i > 0) const SizedBox(width: 3),
                    Expanded(
                      child: _NativeMapCell(
                        label: verticalActive[i].$1,
                        enabled: true,
                        palette: palette,
                        fontSize: compact ? 10 : 10.5,
                        onTap: () => onCommand?.call(verticalActive[i].$2),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (customActive.isNotEmpty) ...[
            const SizedBox(height: 3),
            SizedBox(
              height: compact ? 19 : 22,
              child: Row(
                children: [
                  for (var i = 0; i < customActive.length; i++) ...[
                    if (i > 0) const SizedBox(width: 3),
                    Expanded(
                      child: _NativeMapCell(
                        label: customActive[i].$1,
                        enabled: true,
                        palette: palette,
                        fontSize: compact ? 10 : 10.5,
                        onTap: () => onCommand?.call(customActive[i].$2),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );

    if (!showHeader) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: palette.panel,
          border: Border.all(color: palette.line),
          borderRadius: BorderRadius.circular(4),
        ),
        child: body,
      );
    }

    return _NativePanel(
      palette: palette,
      title: _workbenchLabel(profile, 'mapTitle', '移动地图'),
      icon: Icons.explore_outlined,
      compactHeader: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (gps.navigating && onGpsStop != null)
            InkWell(
              onTap: onGpsStop,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '停航',
                  style: TextStyle(color: palette.danger, fontSize: 10.5),
                ),
              ),
            ),
          if (onOpenMap != null)
            Tooltip(
              message: '打开完整地图',
              child: InkWell(
                onTap: onOpenMap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    Icons.open_in_full,
                    size: 13,
                    color: palette.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
      child: body,
    );
  }

  Widget _buildSlot(
    BuildContext context,
    (String, String, List<String>) slot,
    List<String> exits,
    String centerLabel,
    List<MudDirectionDefinition> directions,
  ) {
    if (slot.$1 == 'center') {
      return Tooltip(
        message: '长按查看当前房间详情，点击观察',
        child: InkWell(
          onTap: () => onCommand?.call(
            profile?.workbench.command('look', 'look') ?? 'look',
          ),
          onLongPress: () {
            showMudResultDialog(
              context,
              palette: palette,
              title: centerLabel,
              body:
                  '房间编号：${room?.id.isNotEmpty == true ? room!.id : '未知'}\n'
                  '可用出口：${exits.isEmpty ? '暂无' : exits.join('、')}\n\n'
                  '${room?.description.isNotEmpty == true ? room!.description : '暂无房间描述。'}',
            );
          },
          borderRadius: BorderRadius.circular(3),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: palette.accentSoft,
              border: Border.all(
                color: palette.accent.withValues(alpha: 0.78),
                width: 1.1,
              ),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              centerLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.ink,
                fontSize: compact ? 9.5 : 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    final configured = _directionForExit(
      directions,
      _matchExit(exits, slot.$3) ?? '',
    );
    final command = configured?.command;
    return _NativeMapCell(
      label: configured?.label ?? '·',
      tooltip: command == null
          ? null
          : '前往${configured?.label ?? slot.$2} ($command)',
      enabled: command != null,
      palette: palette,
      fontSize: compact ? 10 : 10.5,
      onTap: command == null ? null : () => onCommand?.call(command),
    );
  }
}

class _NativeMapCell extends StatelessWidget {
  const _NativeMapCell({
    required this.label,
    required this.enabled,
    required this.palette,
    this.tooltip,
    this.fontSize = 10.5,
    this.onTap,
  });

  final String label;
  final bool enabled;
  final MudChromePalette palette;
  final String? tooltip;
  final double fontSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: enabled
              ? palette.terminal
              : palette.sunken.withValues(alpha: 0.65),
          border: Border.all(
            color: enabled
                ? palette.lineStrong
                : palette.line.withValues(alpha: 0.65),
          ),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: enabled ? palette.ink : palette.faint,
            fontSize: fontSize,
            fontWeight: enabled ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
    return tooltip == null ? child : Tooltip(message: tooltip!, child: child);
  }
}

/// 右上 6 入口 3×2 网格（道友 / 信笺 / 舆图 / 邸报 / 听风 / 机枢）
class _NativeTopActions extends StatelessWidget {
  const _NativeTopActions({
    required this.profile,
    required this.palette,
    this.onCommand,
    this.onOpenInventory,
    this.onOpenMap,
    this.onOpenSettings,
    this.onOpenFunctionCenter,
  });

  final MudServerProfile? profile;
  final MudChromePalette palette;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenSettings;
  final ValueChanged<MudFunctionSection>? onOpenFunctionCenter;

  static const _fallbackActions = <MudCommand>[
    MudCommand(id: 'friends', label: '道友', command: 'who', group: '功能'),
    MudCommand(id: 'letters', label: '信笺', command: 'mail', group: '功能'),
    MudCommand(id: 'map', label: '舆图', command: 'map', group: '功能'),
    MudCommand(id: 'news', label: '邸报', command: 'news', group: '功能'),
    MudCommand(id: 'listen', label: '听风', command: 'listen', group: '功能'),
    MudCommand(id: 'settings', label: '机枢', command: 'settings', group: '功能'),
  ];

  IconData _iconFor(MudCommand cmd) {
    final text = '${cmd.id} ${cmd.label}'.toLowerCase();
    if (text.contains('friend') || text.contains('道友')) {
      return Icons.people_outline;
    }
    if (text.contains('letter') || text.contains('信笺')) {
      return Icons.mail_outline;
    }
    if (text.contains('map') || text.contains('舆图') || text.contains('跑图')) {
      return Icons.map_outlined;
    }
    if (text.contains('sleep') || text.contains('卧榻') || text.contains('邸报')) {
      return Icons.article_outlined;
    }
    if (text.contains('listen') || text.contains('听风')) {
      return Icons.graphic_eq;
    }
    if (text.contains('chance') || text.contains('机枢') || text.contains('机缘')) {
      return Icons.settings_suggest_outlined;
    }
    return Icons.apps_outlined;
  }

  void _handleAction(MudCommand cmd) {
    if (cmd.action != null) {
      onCommand?.call(cmd.command);
      return;
    }
    final id = cmd.id.toLowerCase();
    if ((id == 'map' || cmd.label == '舆图' || cmd.label == '跑图') &&
        onOpenMap != null) {
      onOpenMap!();
      return;
    }
    if ((id == 'settings' || cmd.label == '机枢') && onOpenSettings != null) {
      onOpenSettings!();
      return;
    }
    if ((id == 'inventory' || cmd.label == '行囊' || cmd.label == '背包') &&
        onOpenInventory != null) {
      onOpenInventory!();
      return;
    }
    if (cmd.label == '机缘' &&
        onOpenFunctionCenter != null &&
        cmd.command == 'chance') {
      onCommand?.call(cmd.command);
      return;
    }
    onCommand?.call(cmd.command);
  }

  @override
  Widget build(BuildContext context) {
    final configured = profile?.workbench.topActions ?? const <MudCommand>[];
    final items = (configured.isEmpty ? _fallbackActions : configured)
        .take(6)
        .toList(growable: false);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 2.75,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return Tooltip(
              message: '${item.label} (${item.command})',
              child: InkWell(
                onTap: () => _handleAction(item),
                borderRadius: BorderRadius.circular(3),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: palette.sunken,
                    border: Border.all(color: palette.line),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(_iconFor(item), size: 13, color: palette.gold),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.ink,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 合并三类命令来源（服务端下发 > 区服配置 > 用户自定义），确保服务端刷新不清空本地/自定义命令。
List<MudCommand> _mergedNativeCommands(
  MudSnapshot snapshot,
  MudServerProfile? profile,
  MudUiSettings settings,
) {
  final commands = <MudCommand>[];
  final ids = <String>{};
  void addAll(Iterable<MudCommand> source) {
    for (final command in source) {
      if (!command.visible || !ids.add(command.id)) continue;
      commands.add(command);
    }
  }

  if (settings.showServerMenu) addAll(snapshot.quickCommands);
  if (profile != null) addAll(profile.commands);
  addAll(settings.customCommands);
  return commands;
}

Map<String, List<MudCommand>> _groupNativeCommands(List<MudCommand> commands) {
  final groups = <String, List<MudCommand>>{};
  for (final command in commands) {
    final key = command.group.trim().isEmpty ? '常用指令' : command.group.trim();
    groups.putIfAbsent(key, () => []).add(command);
  }
  return groups;
}
