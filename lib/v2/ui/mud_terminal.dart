/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudUiSettings、MudSessionRuntimeView 与工作区色板。
 * [OUTPUT]: LS/ZMUD 传统终端正文（ANSI 着色/搜索/复制/跟随）、状态条、单行快捷命令与带历史/多行切换的底部输入。
 * [POS]: 终端模式与通用工作台中央区域，以及全局共享命令行输入组件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _TerminalColumn extends StatefulWidget {
  const _TerminalColumn({
    required this.snapshot,
    required this.profile,
    required this.phase,
    required this.theme,
    required this.palette,
    required this.settings,
    required this.runtime,
    required this.actions,
    required this.showQuickCommands,
    this.stagePanel,
    this.stageExpanded = false,
    this.onCloseStagePanel,
    this.onToggleStageExpand,
    this.onOpenFolio,
    this.onCommand,
    this.onClearTerminal,
    this.onOpenFunctionCenter,
    this.onOpenMap,
    this.onOpenInventory,
    this.onOpenAttributes,
    this.onStopRobots,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudTerminalTheme theme;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final MudSessionRuntimeView runtime;
  final MudWorkspaceActions actions;
  final bool showQuickCommands;
  final _StagePanelRequest? stagePanel;
  final bool stageExpanded;
  final VoidCallback? onCloseStagePanel;
  final VoidCallback? onToggleStageExpand;
  final VoidCallback? onOpenFolio;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onClearTerminal;
  final ValueChanged<MudFunctionSection>? onOpenFunctionCenter;
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenAttributes;
  final VoidCallback? onStopRobots;

  @override
  State<_TerminalColumn> createState() => _TerminalColumnState();
}

class _TerminalColumnState extends State<_TerminalColumn> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  bool _follow = true;
  bool _showSearch = false;
  String _searchQuery = '';

  static const _defaultTerminalShortcuts = <MudCommand>[
    MudCommand(id: 'term_look', label: '看', command: 'look', group: '终端'),
    MudCommand(id: 'term_score', label: '状态', command: 'score', group: '终端'),
    MudCommand(id: 'term_inv', label: '背包', command: 'i', group: '终端'),
    MudCommand(id: 'term_eq', label: '装备', command: 'equip', group: '终端'),
    MudCommand(id: 'term_map', label: '地图', command: 'map', group: '终端'),
    MudCommand(id: 'term_stop', label: '停止', command: 'halt', group: '终端'),
  ];

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _jumpToLatest() {
    setState(() => _follow = true);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final settings = widget.settings;
    final compact =
        widget.theme == MudTerminalTheme.compact ||
        settings.density == MudPanelDensity.compact;
    final commands = _mergedNativeCommands(
      widget.snapshot,
      widget.profile,
      settings,
    );
    final effectiveCommands = commands.isEmpty
        ? _defaultTerminalShortcuts
        : commands;
    final allLines = widget.snapshot.displayTerminalLines;
    final visibleLines = _searchQuery.trim().isEmpty
        ? allLines
        : [
            for (final line in allLines)
              if (line.text.toLowerCase().contains(
                _searchQuery.trim().toLowerCase(),
              ))
                line,
          ];

    return SafeArea(
      top: false,
      child: Column(
        children: [
          // 1. 终端主输出区
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.terminal,
                border: Border.all(color: palette.line),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Column(
                children: [
                  _TerminalHeader(
                    palette: palette,
                    profile: widget.profile,
                    follow: _follow,
                    showSearch: _showSearch,
                    onToggleSearch: () => setState(() {
                      _showSearch = !_showSearch;
                      if (!_showSearch) {
                        _searchQuery = '';
                        _searchController.clear();
                      }
                    }),
                    onCopy: () {
                      final text = visibleLines.map((l) => l.text).join('\n');
                      if (text.isEmpty) return;
                      Clipboard.setData(ClipboardData(text: text));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('已复制终端正文'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    },
                    onClear: widget.onClearTerminal,
                  ),
                  if (_showSearch)
                    Container(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                      decoration: BoxDecoration(
                        color: palette.panelHeader,
                        border: Border(bottom: BorderSide(color: palette.line)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 28,
                              child: TextField(
                                controller: _searchController,
                                onChanged: (v) =>
                                    setState(() => _searchQuery = v),
                                style: TextStyle(
                                  color: palette.ink,
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                                decoration: InputDecoration(
                                  hintText: '搜索终端输出...',
                                  hintStyle: TextStyle(
                                    color: palette.muted,
                                    fontSize: 11,
                                  ),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  filled: true,
                                  fillColor: palette.terminal,
                                  border: OutlineInputBorder(
                                    borderSide: BorderSide(color: palette.line),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '命中 ${visibleLines.length} 行',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, bounds) => _StagePaperHost(
                        palette: palette,
                        snapshot: widget.snapshot,
                        profile: widget.profile,
                        phase: widget.phase,
                        settings: settings,
                        runtime: widget.runtime,
                        actions: widget.actions,
                        panel: widget.stagePanel,
                        narrow: bounds.maxWidth < 560,
                        expanded: widget.stageExpanded,
                        onToggleExpand: widget.onToggleStageExpand,
                        onClose: widget.onCloseStagePanel,
                        onOpenFolio: widget.onOpenFolio,
                        onCommand: widget.onCommand,
                        child: Stack(
                          children: [
                            if (visibleLines.isEmpty)
                              Center(
                                child: Text(
                                  allLines.isEmpty
                                      ? '当前没有输出，连接后显示服务端正文'
                                      : '未找到包含“$_searchQuery”的终端行',
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 12.5,
                                  ),
                                ),
                              )
                            else
                              NotificationListener<ScrollNotification>(
                                onNotification: (notification) {
                                  if (notification.depth == 0 &&
                                      _scrollController.hasClients) {
                                    final atBottom =
                                        _scrollController.offset <= 6;
                                    if (atBottom != _follow) {
                                      setState(() => _follow = atBottom);
                                    }
                                  }
                                  return false;
                                },
                                child: SelectionArea(
                                  child: ListView.builder(
                                    controller: _scrollController,
                                    reverse: true,
                                    padding: EdgeInsets.fromLTRB(
                                      12,
                                      compact ? 6 : 10,
                                      12,
                                      compact ? 8 : 12,
                                    ),
                                    itemCount: visibleLines.length,
                                    itemBuilder: (context, index) {
                                      final line =
                                          visibleLines[visibleLines.length -
                                              index -
                                              1];
                                      final baseStyle = TextStyle(
                                        color: palette.ink,
                                        fontFamily: settings.fontFamily,
                                        fontFamilyFallback:
                                            MudChromePalette.monoFallback,
                                        fontSize: compact
                                            ? (settings.fontSize - 1).clamp(
                                                11.0,
                                                20.0,
                                              )
                                            : settings.fontSize,
                                        height: compact
                                            ? (settings.lineHeight - 0.16)
                                                  .clamp(1.12, 1.8)
                                            : settings.lineHeight,
                                      );
                                      return RepaintBoundary(
                                        child: Text.rich(
                                          MudAnsiSpanBuilder.build(
                                            line,
                                            baseStyle: baseStyle,
                                            isDark: palette.isDark,
                                            contrastBoost:
                                                settings.ansiContrastBoost,
                                            searchQuery: _searchQuery,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            if (!_follow && visibleLines.isNotEmpty)
                              Positioned(
                                right: 12,
                                bottom: 10,
                                child: FilledButton.icon(
                                  onPressed: _jumpToLatest,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: palette.accent,
                                    foregroundColor: palette.toolbar,
                                    minimumSize: const Size(0, 30),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.arrow_downward,
                                    size: 14,
                                  ),
                                  label: const Text(
                                    '回到最新',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 2. 轻量终端状态条（连接、延迟、触发器、机器人、插件、跟随状态）
          _TerminalStatusStrip(
            phase: widget.phase,
            palette: palette,
            runtime: widget.runtime,
            follow: _follow,
            onOpenFunctionCenter: widget.onOpenFunctionCenter,
            onStopRobots: widget.onStopRobots,
          ),
          // 3. 底部单行快捷命令条（含清屏与“更多命令”）
          if (widget.showQuickCommands)
            _QuickCommandBar(
              commands: effectiveCommands,
              palette: palette,
              onCommand: widget.onCommand,
              onClear: widget.onClearTerminal,
              onOpenMap: widget.onOpenMap,
              onOpenInventory: widget.onOpenInventory,
              onOpenAttributes: widget.onOpenAttributes,
            ),
          // 4. 固定底部命令输入（带历史、多行切换与失败保字提示）
          _CommandInput(
            palette: palette,
            settings: settings,
            history: widget.runtime.commandHistory,
            sendError: widget.runtime.lastSendError,
            onCommand: widget.onCommand,
          ),
        ],
      ),
    );
  }
}

class _TerminalHeader extends StatelessWidget {
  const _TerminalHeader({
    required this.palette,
    required this.profile,
    required this.follow,
    required this.showSearch,
    required this.onToggleSearch,
    required this.onCopy,
    this.onClear,
  });

  final MudChromePalette palette;
  final MudServerProfile? profile;
  final bool follow;
  final bool showSearch;
  final VoidCallback onToggleSearch;
  final VoidCallback onCopy;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: palette.terminalHeader,
        border: Border(bottom: BorderSide(color: palette.line)),
      ),
      child: Row(
        children: [
          Icon(Icons.terminal_outlined, size: 14, color: palette.accent),
          const SizedBox(width: 6),
          Text(
            '原文终端',
            style: TextStyle(
              color: palette.accent,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              profile == null
                  ? '等待区服'
                  : '${profile!.protocol.name.toUpperCase()} · ${profile!.encoding.name.toUpperCase()}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.muted, fontSize: 10.5),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            follow ? '跟随' : '暂停',
            style: TextStyle(
              color: follow ? palette.secondary : palette.warning,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(width: 4),
          _headerMiniIcon(
            tooltip: '搜索终端正文',
            icon: Icons.search,
            color: showSearch ? palette.accent : palette.muted,
            onTap: onToggleSearch,
          ),
          _headerMiniIcon(
            tooltip: '复制终端正文',
            icon: Icons.copy_outlined,
            color: palette.muted,
            onTap: onCopy,
          ),
          if (onClear != null)
            _headerMiniIcon(
              tooltip: '清屏',
              icon: Icons.cleaning_services_outlined,
              color: palette.muted,
              onTap: onClear!,
            ),
        ],
      ),
    );
  }

  Widget _headerMiniIcon({
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }
}

class _TerminalStatusStrip extends StatelessWidget {
  const _TerminalStatusStrip({
    required this.phase,
    required this.palette,
    required this.runtime,
    required this.follow,
    this.onOpenFunctionCenter,
    this.onStopRobots,
  });

  final MudSessionPhase phase;
  final MudChromePalette palette;
  final MudSessionRuntimeView runtime;
  final bool follow;
  final ValueChanged<MudFunctionSection>? onOpenFunctionCenter;
  final VoidCallback? onStopRobots;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, {Color? color, VoidCallback? onTap}) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(2),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              label,
              style: TextStyle(
                color: color ?? palette.muted,
                fontSize: 10.5,
                fontWeight: color != null ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: palette.panelHeader,
        border: Border(top: BorderSide(color: palette.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip(
              '连接：${_phaseText(phase)}'
              '${runtime.latencyMs == null ? '' : ' (${runtime.latencyMs}ms)'}',
              color: phase == MudSessionPhase.connected
                  ? palette.secondary
                  : palette.muted,
            ),
            chip(
              '触发器 ${runtime.activeTriggerCount}',
              color: runtime.activeTriggerCount > 0 ? palette.ink : null,
              onTap: () =>
                  onOpenFunctionCenter?.call(MudFunctionSection.triggers),
            ),
            chip(
              runtime.activeRobotCount > 0
                  ? '机器人 运行中(${runtime.activeRobotCount})'
                  : '机器人 空闲',
              color: runtime.activeRobotCount > 0 ? palette.accent : null,
              onTap: () =>
                  onOpenFunctionCenter?.call(MudFunctionSection.robots),
            ),
            chip(
              'Lua 插件 ${runtime.activePluginCount}',
              onTap: () =>
                  onOpenFunctionCenter?.call(MudFunctionSection.plugins),
            ),
            if (!follow) chip('已暂停跟随', color: palette.warning),
            if (runtime.activeRobotCount > 0 && onStopRobots != null)
              chip('停止全部机器人', color: palette.danger, onTap: onStopRobots),
          ],
        ),
      ),
    );
  }
}

class _QuickCommandBar extends StatelessWidget {
  const _QuickCommandBar({
    required this.commands,
    required this.palette,
    this.onCommand,
    this.onClear,
    this.onOpenMap,
    this.onOpenInventory,
    this.onOpenAttributes,
  });

  final List<MudCommand> commands;
  final MudChromePalette palette;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onClear;
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenAttributes;

  @override
  Widget build(BuildContext context) {
    final primary = commands.take(8).toList(growable: false);
    final overflow = commands.skip(8).toList(growable: false);
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border(top: BorderSide(color: palette.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final command in primary)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: OutlinedButton(
                      onPressed: () => onCommand?.call(command.command),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.line),
                        backgroundColor: palette.terminal,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(42, 34),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      child: Text(
                        command.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                if (onOpenAttributes != null)
                  _utilityQuickBtn('属性', onOpenAttributes!),
                if (onOpenInventory != null)
                  _utilityQuickBtn('背包', onOpenInventory!),
                if (onOpenMap != null) _utilityQuickBtn('地图', onOpenMap!),
                if (onClear != null) _utilityQuickBtn('清屏', onClear!),
              ],
            ),
          ),
          if (overflow.isNotEmpty)
            PopupMenuButton<MudCommand>(
              tooltip: '更多命令',
              onSelected: (cmd) => onCommand?.call(cmd.command),
              itemBuilder: (context) => [
                for (final cmd in overflow)
                  PopupMenuItem(
                    value: cmd,
                    child: Text('${cmd.label} (${cmd.command})'),
                  ),
              ],
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.sunken,
                  border: Border.all(color: palette.line),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  '更多命令',
                  style: TextStyle(color: palette.accent, fontSize: 11.5),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _utilityQuickBtn(String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.accent,
          side: BorderSide(color: palette.lineStrong),
          backgroundColor: palette.sunken,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          minimumSize: const Size(42, 34),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        ),
        child: Text(label, style: const TextStyle(fontSize: 11.5)),
      ),
    );
  }
}

class _CommandInput extends StatefulWidget {
  const _CommandInput({
    required this.palette,
    required this.settings,
    this.history = const [],
    this.sendError,
    this.placeholder = '输入命令',
    this.framed = false,
    this.onCommand,
  });

  final MudChromePalette palette;
  final MudUiSettings settings;
  final List<String> history;
  final String? sendError;
  final String placeholder;
  final bool framed;
  final ValueChanged<String>? onCommand;

  @override
  State<_CommandInput> createState() => _CommandInputState();
}

class _CommandInputState extends State<_CommandInput> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _multiline = false;
  int _historyOffset = -1;
  String? _localHint;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text;
    final lines = raw
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;
    setState(() {
      _localHint = null;
      _historyOffset = -1;
    });
    for (final cmd in lines) {
      widget.onCommand?.call(cmd);
    }
    // 仅在未立即报错时清空；若外部回传 sendError 则保留提示
    _controller.clear();
  }

  void _browseHistory(int delta) {
    final list = widget.history;
    if (list.isEmpty) return;
    final next = (_historyOffset + delta).clamp(-1, list.length - 1);
    setState(() => _historyOffset = next);
    if (next < 0) {
      _controller.clear();
      return;
    }
    final command = list[list.length - 1 - next];
    _controller.value = TextEditingValue(
      text: command,
      selection: TextSelection.collapsed(offset: command.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final lines = _multiline ? 3 : widget.settings.inputLines.clamp(1, 3);
    final errorBanner = widget.sendError ?? _localHint;
    final box = Container(
      padding: EdgeInsets.fromLTRB(
        widget.framed ? 6 : 8,
        5,
        widget.framed ? 6 : 8,
        6,
      ),
      decoration: BoxDecoration(
        color: palette.panel,
        border: widget.framed
            ? Border.all(color: palette.line)
            : Border(top: BorderSide(color: palette.line)),
        borderRadius: widget.framed ? BorderRadius.circular(4) : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (errorBanner != null && errorBanner.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 13, color: palette.danger),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      errorBanner,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.danger, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.history.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: '历史命令',
                  onSelected: (cmd) {
                    _controller.value = TextEditingValue(
                      text: cmd,
                      selection: TextSelection.collapsed(offset: cmd.length),
                    );
                    _focusNode.requestFocus();
                  },
                  itemBuilder: (context) => [
                    for (final cmd in widget.history.reversed.take(15))
                      PopupMenuItem(
                        value: cmd,
                        child: Text(
                          cmd,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      ),
                  ],
                  child: Container(
                    width: 32,
                    height: 36,
                    alignment: Alignment.center,
                    child: Icon(Icons.history, size: 16, color: palette.muted),
                  ),
                ),
              Expanded(
                child: Focus(
                  onKeyEvent: (node, event) {
                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                    if (!_multiline &&
                        event.logicalKey == LogicalKeyboardKey.arrowUp) {
                      _browseHistory(1);
                      return KeyEventResult.handled;
                    }
                    if (!_multiline &&
                        event.logicalKey == LogicalKeyboardKey.arrowDown) {
                      _browseHistory(-1);
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    minLines: lines,
                    maxLines: _multiline ? 5 : lines,
                    textInputAction: _multiline
                        ? TextInputAction.newline
                        : TextInputAction.send,
                    style: TextStyle(
                      color: palette.ink,
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                    cursorColor: palette.accent,
                    decoration: InputDecoration(
                      hintText: widget.placeholder,
                      hintStyle: TextStyle(color: palette.faint, fontSize: 12),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 9,
                      ),
                      filled: true,
                      fillColor: palette.terminal,
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: palette.line),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color: palette.accent,
                          width: 1.3,
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    onSubmitted: _multiline ? null : (_) => _submit(),
                  ),
                ),
              ),
              if (!widget.framed)
                IconButton(
                  tooltip: _multiline ? '切换为单行输入' : '切换为多行输入',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 36,
                  ),
                  onPressed: () => setState(() => _multiline = !_multiline),
                  icon: Icon(
                    _multiline ? Icons.short_text : Icons.notes,
                    size: 16,
                    color: _multiline ? palette.accent : palette.muted,
                  ),
                ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.toolbar,
                  minimumSize: Size(widget.framed ? 36 : 56, 36),
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.framed ? 8 : 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                child: widget.framed
                    ? const Icon(Icons.send, size: 15)
                    : const Text('发送', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
        ],
      ),
    );
    return box;
  }
}
