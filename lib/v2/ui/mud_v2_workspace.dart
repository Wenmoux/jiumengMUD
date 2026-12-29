import 'package:flutter/material.dart';

import '../events.dart';
import '../protocol.dart';

class MudV2Workspace extends StatelessWidget {
  const MudV2Workspace({
    super.key,
    required this.snapshot,
    this.mode = MudViewMode.workbench,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudViewMode mode;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    if (mode == MudViewMode.terminal) {
      return _TerminalView(snapshot: snapshot, onCommand: onCommand);
    }
    return Row(
      children: [
        Expanded(
          child: _TerminalView(snapshot: snapshot, onCommand: onCommand),
        ),
        SizedBox(width: 280, child: _StatusPanel(snapshot: snapshot)),
      ],
    );
  }
}

class _TerminalView extends StatefulWidget {
  const _TerminalView({required this.snapshot, this.onCommand});

  final MudSnapshot snapshot;
  final ValueChanged<String>? onCommand;

  @override
  State<_TerminalView> createState() => _TerminalViewState();
}

class _TerminalViewState extends State<_TerminalView> {
  final _command = TextEditingController();

  @override
  void dispose() {
    _command.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            reverse: true,
            padding: const EdgeInsets.all(12),
            itemCount: widget.snapshot.events.length,
            itemBuilder: (context, index) {
              final event = widget
                  .snapshot
                  .events[widget.snapshot.events.length - index - 1];
              return SelectableText(
                event.text,
                style: const TextStyle(fontFamily: 'monospace', height: 1.35),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: TextField(
            controller: _command,
            decoration: const InputDecoration(
              hintText: '输入命令',
              prefixIcon: Icon(Icons.chevron_right),
            ),
            onSubmitted: (value) {
              final command = value.trim();
              if (command.isEmpty) return;
              widget.onCommand?.call(command);
              _command.clear();
            },
          ),
        ),
      ],
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({required this.snapshot});

  final MudSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.all(8),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text('属性', style: Theme.of(context).textTheme.titleMedium),
          for (final entry in snapshot.attributes.entries)
            ListTile(
              dense: true,
              title: Text(entry.key),
              trailing: Text(entry.value),
            ),
          const Divider(),
          Text('背包', style: Theme.of(context).textTheme.titleMedium),
          for (final item in snapshot.inventory)
            ListTile(
              dense: true,
              title: Text(item.name),
              trailing: Text('×${item.count}'),
            ),
        ],
      ),
    );
  }
}
