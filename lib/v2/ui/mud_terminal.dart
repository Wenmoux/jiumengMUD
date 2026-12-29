/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudCommand 与工作区色板。
 * [OUTPUT]: 原文终端、快捷命令栏和底部命令输入组件。
 * [POS]: 工作区中央终端区域。它只发送命令和显示快照，不保存会话状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _TerminalColumn extends StatelessWidget {
  const _TerminalColumn({
    required this.snapshot,
    required this.profile,
    required this.theme,
    required this.palette,
    required this.showQuickCommands,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudTerminalTheme theme;
  final _MudChromePalette palette;
  final bool showQuickCommands;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final commands = <MudCommand>[];
    final commandIds = <String>{};
    for (final command in [...snapshot.quickCommands, ...?profile?.commands]) {
      if (!command.visible || !commandIds.add(command.id)) continue;
      commands.add(command);
    }
    return Column(
      children: [
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.terminal,
              border: Border.all(color: palette.line),
              borderRadius: const BorderRadius.all(Radius.circular(3)),
            ),
            child: Column(
              children: [
                _TerminalHeader(palette: palette, profile: profile),
                Expanded(
                  child: _TerminalOutput(
                    snapshot: snapshot,
                    textColor: palette.ink,
                    compact: theme == MudTerminalTheme.compact,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (showQuickCommands && commands.isNotEmpty)
          _QuickCommandBar(
            commands: commands,
            palette: palette,
            onCommand: onCommand,
          ),
        _CommandInput(palette: palette, onCommand: onCommand),
      ],
    );
  }
}

class _TerminalHeader extends StatelessWidget {
  const _TerminalHeader({required this.palette, required this.profile});

  final _MudChromePalette palette;
  final MudServerProfile? profile;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 29,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: palette.terminalHeader,
        border: Border(bottom: BorderSide(color: palette.line)),
      ),
      child: Row(
        children: [
          Text(
            '原文终端',
            style: TextStyle(
              color: palette.accent,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            profile == null
                ? '等待区服'
                : '${profile!.protocol.name.toUpperCase()} · ${profile!.encoding.name.toUpperCase()}',
            style: TextStyle(color: palette.muted, fontSize: 10),
          ),
          const Spacer(),
          Icon(Icons.keyboard_alt_outlined, size: 14, color: palette.muted),
          const SizedBox(width: 4),
          Text('快捷命令', style: TextStyle(color: palette.muted, fontSize: 10)),
        ],
      ),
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
    return SelectionArea(
      child: ListView.builder(
        reverse: true,
        cacheExtent: 240,
        padding: EdgeInsets.fromLTRB(12, compact ? 6 : 12, 12, 12),
        itemCount: lines.length,
        itemBuilder: (context, index) {
          final line = lines[lines.length - index - 1];
          return RepaintBoundary(
            child: Text(
              line.text,
              style: TextStyle(
                color: textColor,
                fontFamily: 'monospace',
                fontSize: compact ? 12 : 13,
                height: compact ? 1.18 : 1.35,
              ),
            ),
          ),
        },
      ),
    );
  }
}

class _CommandInput extends StatefulWidget {
  const _CommandInput({required this.palette, this.onCommand});

  final _MudChromePalette palette;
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
    final palette = widget.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 7),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border(top: BorderSide(color: palette.line)),
      ),
      child: TextField(
        controller: _controller,
        textInputAction: TextInputAction.send,
        style: TextStyle(color: palette.ink, fontSize: 13),
        cursorColor: palette.accent,
        decoration: InputDecoration(
          hintText: '输入命令，按 Enter 执行',
          hintStyle: TextStyle(color: palette.muted, fontSize: 12),
          prefixIcon: Icon(Icons.chevron_right, color: palette.accent),
          suffixIcon: IconButton(
            tooltip: '执行命令',
            color: palette.accent,
            onPressed: _submit,
            icon: const Icon(Icons.send),
          ),
          isDense: true,
          filled: true,
          fillColor: palette.terminal,
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: palette.line),
            borderRadius: const BorderRadius.all(Radius.circular(3)),
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: palette.accent),
            borderRadius: const BorderRadius.all(Radius.circular(3)),
          ),
        ),
        onSubmitted: (_) => _submit(),
      ),
    );
  }
}

class _QuickCommandBar extends StatelessWidget {
  const _QuickCommandBar({
    required this.commands,
    required this.palette,
    this.onCommand,
  });

  final List<MudCommand> commands;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<MudCommand>>{};
    for (final command in commands) {
      groups.putIfAbsent(command.group, () => []).add(command);
    }
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border(top: BorderSide(color: palette.line)),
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
                  style: TextStyle(color: palette.muted, fontSize: 10),
                ),
              ),
            for (final command in group.value)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: OutlinedButton(
                  onPressed: () => onCommand?.call(command.command),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.ink,
                    side: BorderSide(color: palette.line),
                    backgroundColor: palette.terminal,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 34),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(Radius.circular(3)),
                    ),
                  ),
                  child: Text(
                    command.label,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
