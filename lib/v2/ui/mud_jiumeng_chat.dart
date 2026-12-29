/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudSessionPhase、MudUiSettings 与工作区色板。
 * [OUTPUT]: 旧梦右侧江湖传音面板（频道筛选、方印徽章、时间戳、频道选择发送与离线态保护）。
 * [POS]: 旧梦原生工作台的右卷传音投影。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _NativeChatPanel extends StatefulWidget {
  const _NativeChatPanel({
    required this.snapshot,
    required this.profile,
    required this.phase,
    required this.palette,
    required this.settings,
    this.onCommand,
    this.onOpenChat,
    this.onClearChat,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenChat;
  final VoidCallback? onClearChat;

  @override
  State<_NativeChatPanel> createState() => _NativeChatPanelState();
}

class _NativeChatPanelState extends State<_NativeChatPanel> {
  final _controller = TextEditingController();
  String? _selectedChannel;
  String? _sendChannelId;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    if (widget.phase != MudSessionPhase.connected) return;
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final channels = _visibleChannels(widget.profile);
    final chosenId = _sendChannelId ?? _selectedChannel;
    final channel = channels.cast<MudChatChannelDefinition?>().firstWhere(
      (item) => item?.id == chosenId,
      orElse: () => null,
    );
    final template =
        channel?.sendCommand ??
        widget.profile?.workbench.command('chat', 'say {text}') ??
        'say {text}';
    final command = _expandWorkbenchCommand(template, {
      'text': text,
      'channel': channel?.id ?? '',
    }).trim();
    if (command.isNotEmpty) widget.onCommand?.call(command);
    _controller.clear();
  }

  Color _badgeColor(String channel, MudChromePalette palette) {
    final lower = channel.toLowerCase();
    if (lower.contains('系') || lower.contains('sys')) return palette.accent;
    if (lower.contains('谣') || lower.contains('rumor')) return palette.warning;
    if (lower.contains('活') || lower.contains('life')) return palette.gold;
    return palette.secondary;
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final connected = widget.phase == MudSessionPhase.connected;
    final channels = _visibleChannels(widget.profile);
    final blocked = widget.settings.blockedSenders.toSet();
    final selected = channels.any((channel) => channel.id == _selectedChannel)
        ? _selectedChannel
        : (channels.isNotEmpty ? channels.first.id : null);
    final sendableChannels = channels.where((c) => !c.includeAll).toList();
    final currentSendChannel = sendableChannels
        .cast<MudChatChannelDefinition?>()
        .firstWhere(
          (c) => c?.id == _sendChannelId,
          orElse: () =>
              sendableChannels.isEmpty ? null : sendableChannels.first,
        );

    final chats = widget.snapshot.chats
        .where((chat) {
          if (chat.sender != null && blocked.contains(chat.sender)) {
            return false;
          }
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
        widget.profile?.panelById('chat')?.title ?? '江湖传音',
      ),
      icon: Icons.fiber_manual_record,
      trailing: PopupMenuButton<String>(
        tooltip: '聊天操作',
        padding: EdgeInsets.zero,
        icon: Icon(Icons.more_horiz, color: palette.muted, size: 17),
        onSelected: (value) {
          if (value == 'open') widget.onOpenChat?.call();
          if (value == 'clear') widget.onClearChat?.call();
          if (value == 'export') {
            final content = chats
                .map(
                  (c) =>
                      '[${c.channel}] ${c.sender == null ? '' : '${c.sender}: '}${c.text}',
                )
                .join('\n');
            Clipboard.setData(ClipboardData(text: content));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('已复制当前频道聊天记录'),
                duration: Duration(seconds: 1),
              ),
            );
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(value: 'open', child: Text('打开完整聊天页 / 过滤')),
          const PopupMenuItem(value: 'export', child: Text('复制聊天记录')),
          if (widget.onClearChat != null)
            const PopupMenuItem(value: 'clear', child: Text('清空本地消息')),
        ],
      ),
      child: Column(
        children: [
          if (channels.isNotEmpty)
            Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: palette.panel,
                border: Border(bottom: BorderSide(color: palette.line)),
              ),
              child: Row(
                children: [
                  for (final channel in channels)
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() {
                          _selectedChannel = channel.id;
                          if (!channel.includeAll) _sendChannelId = channel.id;
                        }),
                        borderRadius: BorderRadius.circular(3),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: channel.id == selected
                                ? palette.sunken
                                : Colors.transparent,
                            border: channel.id == selected
                                ? Border.all(color: palette.lineStrong)
                                : null,
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            channel.label,
                            style: TextStyle(
                              color: channel.id == selected
                                  ? palette.accent
                                  : palette.muted,
                              fontSize: 11.5,
                              fontWeight: channel.id == selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: chats.isEmpty
                ? _NativeEmptyText(
                    text: _workbenchLabel(
                      widget.profile,
                      'chatEmpty',
                      '暂无聊天消息',
                    ),
                  )
                : SelectionArea(
                    child: ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                      itemCount: chats.length,
                      itemBuilder: (context, index) {
                        final chat = chats[chats.length - index - 1];
                        final chLabel = _chatChannelLabel(
                          channels,
                          chat.channel,
                        );
                        final shortBadge = chLabel.isEmpty
                            ? '综'
                            : chLabel.substring(0, 1);
                        final badgeColor = _badgeColor(chLabel, palette);
                        final ts = _formatChatTime(chat.receivedAt);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 17,
                                height: 17,
                                margin: const EdgeInsets.only(top: 1, right: 5),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.14),
                                  border: Border.all(
                                    color: badgeColor.withValues(alpha: 0.55),
                                  ),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                                child: Text(
                                  shortBadge,
                                  style: TextStyle(
                                    color: badgeColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    style: TextStyle(
                                      color: palette.ink,
                                      fontSize: 11.5,
                                      height: 1.38,
                                    ),
                                    children: [
                                      if (chat.sender != null &&
                                          chat.sender!.isNotEmpty)
                                        TextSpan(
                                          text: '${chat.sender}：',
                                          style: TextStyle(
                                            color: palette.secondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      TextSpan(text: chat.text),
                                    ],
                                  ),
                                ),
                              ),
                              if (ts.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 4,
                                    top: 1,
                                  ),
                                  child: Text(
                                    ts,
                                    style: TextStyle(
                                      color: palette.faint,
                                      fontFamily: 'monospace',
                                      fontSize: 9.5,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
          // 底部发信区（未连接时禁用并显示“连接后可以发送消息”）
          Container(
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 6),
            decoration: BoxDecoration(
              color: palette.panelHeader,
              border: Border(top: BorderSide(color: palette.line)),
            ),
            child: Row(
              children: [
                if (sendableChannels.isNotEmpty) ...[
                  PopupMenuButton<String>(
                    tooltip: '选择发言频道',
                    enabled: connected,
                    onSelected: (id) => setState(() => _sendChannelId = id),
                    itemBuilder: (context) => [
                      for (final ch in sendableChannels)
                        PopupMenuItem(value: ch.id, child: Text(ch.label)),
                    ],
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: palette.terminal,
                        border: Border.all(color: palette.line),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            currentSendChannel?.label ?? '世',
                            style: TextStyle(
                              color: connected ? palette.ink : palette.faint,
                              fontSize: 11.5,
                            ),
                          ),
                          Icon(
                            Icons.arrow_drop_down,
                            size: 15,
                            color: palette.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: SizedBox(
                    height: 32,
                    child: TextField(
                      controller: _controller,
                      enabled: connected,
                      onSubmitted: (_) => _send(),
                      style: TextStyle(color: palette.ink, fontSize: 11.5),
                      decoration: InputDecoration(
                        hintText: connected
                            ? _workbenchLabel(
                                widget.profile,
                                'chatInputHint',
                                '写下一句江湖传音',
                              )
                            : '连接后可以发送消息',
                        hintStyle: TextStyle(
                          color: palette.faint,
                          fontSize: 11,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 7,
                        ),
                        filled: true,
                        fillColor: connected
                            ? palette.terminal
                            : palette.sunken,
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: palette.line),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: palette.accent),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        disabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(
                            color: palette.line.withValues(alpha: 0.6),
                          ),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                FilledButton(
                  onPressed: connected ? _send : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accent,
                    foregroundColor: palette.toolbar,
                    minimumSize: const Size(48, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  child: Text(
                    _workbenchLabel(widget.profile, 'chatSendLabel', '传音'),
                    style: const TextStyle(fontSize: 11.5),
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

String _formatChatTime(DateTime? dt) {
  if (dt == null) return '';
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

String _workbenchLabel(MudServerProfile? profile, String key, String fallback) {
  return profile?.workbench.label(key, fallback) ?? fallback;
}

Color _nativeFieldColor(String? name, MudChromePalette palette) {
  return switch (name?.trim().toLowerCase()) {
    'secondary' || 'jade' || 'green' => palette.secondary,
    'gold' => palette.gold,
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
