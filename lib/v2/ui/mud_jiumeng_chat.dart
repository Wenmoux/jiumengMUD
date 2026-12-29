/*
 * [INPUT]: MudSnapshot、MudServerProfile 与工作区色板。
 * [OUTPUT]: 配置驱动的聊天频道、消息筛选和发送输入区。
 * [POS]: 旧梦工作台的右侧聊天投影。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _NativeChatPanel extends StatefulWidget {
  const _NativeChatPanel({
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
  State<_NativeChatPanel> createState() => _NativeChatPanelState();
}

class _NativeChatPanelState extends State<_NativeChatPanel> {
  final _controller = TextEditingController();
  String? _selectedChannel;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final channels = _visibleChannels(widget.profile);
    final channel = channels.cast<MudChatChannelDefinition?>().firstWhere(
      (item) => item?.id == _selectedChannel,
      orElse: () => null,
    );
    final template =
        channel?.sendCommand ??
        widget.profile?.workbench.command('chat', '') ??
        '';
    final command = _expandWorkbenchCommand(template, {
      'text': text,
      'channel': channel?.id ?? '',
    }).trim();
    if (command.isNotEmpty) widget.onCommand?.call(command);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final channels = _visibleChannels(widget.profile);
    final selected = channels.any((channel) => channel.id == _selectedChannel)
        ? _selectedChannel
        : null;
    final chats = widget.snapshot.chats
        .where((chat) {
          if (selected == null) return true;
          final channel = channels.firstWhere(
            (item) => item.id == selected,
            orElse: () => channels.first,
          );
          if (channel.includeAll) return true;
          return channel.matchesChannel(chat.channel);
        })
        .toList(growable: false);
    return _NativePanel(
      palette: palette,
      title: _workbenchLabel(
        widget.profile,
        'chatTitle',
        widget.profile?.panelById('chat')?.title ?? '聊天',
      ),
      icon: Icons.forum_outlined,
      trailing: Icon(Icons.more_horiz, color: palette.muted, size: 17),
      child: Column(
        children: [
          if (channels.isNotEmpty) ...[
            SizedBox(
              height: 33,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final channel in channels)
                      TextButton(
                        onPressed: () {
                          setState(() => _selectedChannel = channel.id);
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: channel.id == selected
                              ? palette.accent
                              : palette.muted,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(channel.label),
                      ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: palette.line),
          ],
          Expanded(
            child: chats.isEmpty
                ? _NativeEmptyText(
                    text: _workbenchLabel(widget.profile, 'chatEmpty', '暂无消息'),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
                    itemCount: chats.length,
                    itemBuilder: (context, index) {
                      final chat = chats[chats.length - index - 1];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: RichText(
                          text: TextSpan(
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 11,
                              height: 1.35,
                            ),
                            children: [
                              TextSpan(
                                text:
                                    '[${_chatChannelLabel(channels, chat.channel)}] ',
                                style: TextStyle(color: palette.secondary),
                              ),
                              if (chat.sender != null)
                                TextSpan(
                                  text: '${chat.sender}：',
                                  style: TextStyle(color: palette.accent),
                                ),
                              TextSpan(text: chat.text),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 6),
            decoration: BoxDecoration(
              color: palette.panelHeader,
              border: Border(top: BorderSide(color: palette.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    onSubmitted: (_) => _send(),
                    style: TextStyle(color: palette.ink, fontSize: 11),
                    decoration: InputDecoration(
                      hintText: _workbenchLabel(
                        widget.profile,
                        'chatInputHint',
                        '输入消息',
                      ),
                      hintStyle: TextStyle(color: palette.muted, fontSize: 11),
                      isDense: true,
                      filled: true,
                      fillColor: palette.terminal,
                      border: OutlineInputBorder(
                        borderSide: BorderSide(color: palette.line),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                FilledButton(
                  onPressed: _send,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accent,
                    foregroundColor: palette.toolbar,
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    _workbenchLabel(widget.profile, 'chatSendLabel', '传音'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

List<MudCommand> _nativeCommands(
  MudSnapshot snapshot,
  MudServerProfile? profile,
) {
  final commands = <MudCommand>[];
  final ids = <String>{};
  for (final command in [...snapshot.quickCommands, ...?profile?.commands]) {
    if (!command.visible || !ids.add(command.id)) continue;
    commands.add(command);
  }
  return commands;
}

double? _nativeRatio(String? value, String? max) {
  if (value == null || max == null) return null;
  final current = double.tryParse(value.replaceAll(',', '').trim());
  final maximum = double.tryParse(max.replaceAll(',', '').trim());
  if (current == null || maximum == null || maximum <= 0) return null;
  return (current / maximum).clamp(0, 1).toDouble();
}

String _workbenchLabel(MudServerProfile? profile, String key, String fallback) {
  return profile?.workbench.label(key, fallback) ?? fallback;
}

Color _nativeFieldColor(String? name, _MudChromePalette palette) {
  return switch (name?.trim().toLowerCase()) {
    'secondary' || 'gold' => palette.secondary,
    'muted' || 'grey' || 'gray' => palette.muted,
    _ => palette.accent,
  };
}

List<MudChatChannelDefinition> _visibleChannels(MudServerProfile? profile) {
  return [
    for (final channel
        in profile?.workbench.chatChannels ??
            const <MudChatChannelDefinition>[])
      if (channel.visible) channel,
  ];
}

String _chatChannelLabel(
  List<MudChatChannelDefinition> channels,
  String channel,
) {
  for (final item in channels) {
    if (item.matchesChannel(channel)) return item.label;
  }
  return channel;
}

String _expandWorkbenchCommand(String template, Map<String, String> values) {
  var result = template;
  for (final entry in values.entries) {
    result = result.replaceAll('{${entry.key}}', entry.value);
  }
  return result;
}
