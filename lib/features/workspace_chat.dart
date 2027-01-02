// [INPUT]: 前台消息通知、聊天草稿、档案频道和 ANSI 消息过滤。
// [OUTPUT]: PC 聊天上方六入口、五类阅读与连续可点击消息流。
// [POS]: 聊天独立刷新。阅读频道不改变见闻跟随，跟随菜单可主动返回最新。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceChat on _WorkspaceState {
  Map<String, String> get _channels => _isStructuredTransport
      ? const {'世': 'chat', '说': 'say'}
      : const {'谣': 'rumor', '宗': 'ultra', '世': 'chat', '同': 'family'};

  JianghuUtility _chatUtilityIcon(int index) => switch (index) {
    0 => JianghuUtility.friends,
    1 => JianghuUtility.mail,
    2 => JianghuUtility.map,
    3 => JianghuUtility.news,
    4 => JianghuUtility.winds,
    _ => JianghuUtility.settings,
  };

  List<(String, String)> get _configuredChatUtilityButtons =>
      chatUtilityButtonsCustomized
      ? chatUtilityButtons
      : _isStructuredTransport
      ? _defaultStructuredChatUtilityButtons
      : _defaultChatUtilityButtons;

  Future<void> _editChatUtilityButtons() async {
    final fields = [
      for (final item in _configuredChatUtilityButtons)
        (
          label: TextEditingController(text: item.$1),
          command: TextEditingController(text: item.$2),
        ),
    ];
    _open(
      '聊天快捷按钮',
      _ShortcutEditor(
        fields: fields,
        save: (values) async {
          if (values.length != chatUtilityButtonLimit) return;
          await ClientPreferences.instance.saveChatUtilityButtons(
            values,
            scope: widget.session.ansiShortcutScope(),
          );
          if (mounted) {
            _refresh(() {
              chatUtilityButtons = values;
              chatUtilityButtonsCustomized = true;
              localPanel = null;
            });
          }
        },
      ),
    );
  }

  Widget _chatUtilities() {
    final entries = [
      for (final (index, item) in _configuredChatUtilityButtons.indexed)
        (item.$1, item.$2, _chatUtilityIcon(index)),
    ];
    final gold = Jianghu.gold(context);
    return DecoratedBox(
      decoration: Jianghu.panelDecoration(context),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          key: const ValueKey('desktop-chat-utilities'),
          spacing: 5,
          children: [
            for (var row = 0; row < 2; row++)
              Row(
                spacing: 5,
                children: [
                  for (final item in entries.skip(row * 3).take(3))
                    Expanded(
                      child: Tooltip(
                        message: item.$1,
                        child: OutlinedButton(
                          key: ValueKey('chat-utility-${item.$2}'),
                          onPressed: () => _sendCommand(item.$2),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Jianghu.ink(context),
                            backgroundColor: Jianghu.tile(context),
                            side: BorderSide(
                              color: Jianghu.line(context)
                                  .withValues(alpha: .9),
                            ),
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 4,
                            children: [
                              JianghuUtilityIcon(
                                item.$3,
                                size: 15,
                                color: gold,
                              ),
                              Text(
                                item.$1,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _chatPanel({required bool mobile, StateSetter? refresh}) {
    final content = Column(
      children: [
        if (!mobile)
          DecoratedBox(
            decoration: BoxDecoration(
              color: Jianghu.bronzeTint(context).withValues(alpha: .55),
              border: Border(
                bottom: BorderSide(
                  color: Jianghu.line(context).withValues(alpha: .75),
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 3, 4, 3),
              child: Row(
                children: [
                  Text(
                    '◆',
                    style: TextStyle(fontSize: 8, color: Jianghu.gold(context)),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '江湖传音',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        fontFamilyFallback: Jianghu.serif,
                        letterSpacing: 1.2,
                        color: Jianghu.gold(context),
                      ),
                    ),
                  ),
                  if (!widget.terminalMode) _chatTools(mobile: false),
                ],
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: mobile ? Jianghu.raised(context) : Colors.transparent,
          ),
          child: _chatCategories(refresh ?? _refresh, mobile: mobile),
        ),
        Divider(height: 1, color: Jianghu.gold(context).withValues(alpha: .28)),
        Expanded(
          child: ColoredBox(
            color: Jianghu.well(context),
            child: InkWashBackdrop(
              child: ListenableBuilder(
                listenable: widget.foregroundMessages ?? widget.session,
                builder: (context, _) {
                  final source = widget.session.isAnsi
                      ? _ansiVisible(widget.session.chat, (item) => item.text)
                      : widget.session.chat;
                  final items = source
                      .where(
                        (item) =>
                            (filter == ChatCategory.all ||
                                item.category == filter) &&
                            !widget.chatFilters.categories.contains(
                              item.category,
                            ) &&
                            !widget.chatFilters.words.any(
                              (word) => item.text.contains(word),
                            ),
                      )
                      .toList();
                  if (items.isEmpty) {
                    return Center(
                      child: Text(
                        '暂无传音',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Jianghu.muted(context).withValues(alpha: .75),
                        ),
                      ),
                    );
                  }
                  return Align(
                    alignment: Alignment.topCenter,
                    child: ListView.builder(
                      key: const ValueKey('chat-history'),
                      reverse: true,
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, reverseIndex) {
                        final item = items[items.length - 1 - reverseIndex];
                        return _chatMessage(item, compact: mobile);
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Jianghu.raised(context),
            border: Border(top: BorderSide(color: Jianghu.line(context))),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
            child: Row(
              spacing: 5,
              children: [
                Expanded(
                  child: Container(
                    height: 34,
                    padding: const EdgeInsets.only(left: 7, right: 6),
                    decoration: Jianghu.wellDecoration(context, radius: 5),
                    child: Row(
                      spacing: 4,
                      children: [
                        DropdownButton<String>(
                          value: sendChannel,
                          dropdownColor: Jianghu.elevated(context),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                          iconEnabledColor: Jianghu.gold(context),
                          iconSize: 16,
                          borderRadius: BorderRadius.circular(5),
                          underline: const SizedBox.shrink(),
                          isDense: true,
                          padding: EdgeInsets.zero,
                          items: _channels.keys
                              .map(
                                (c) =>
                                    DropdownMenuItem(value: c, child: Text(c)),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value == null) return;
                            (refresh ?? _refresh)(() => sendChannel = value);
                          },
                        ),
                        Container(
                          width: 1,
                          height: 15,
                          color: Jianghu.line(context),
                        ),
                        Expanded(
                          child: TextField(
                            controller: chatDraft,
                            enabled: widget.session.canSend,
                            onSubmitted: (_) => _sendChat(),
                            style: const TextStyle(fontSize: 12.5),
                            decoration: const InputDecoration(
                              hintText: '写下一句江湖传音',
                              hintStyle: TextStyle(fontSize: 12),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 8,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: widget.session.canSend ? _sendChat : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(46, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(Radius.circular(5)),
                    ),
                  ),
                  child: const Text('传音'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    if (mobile) return content;
    return DecoratedBox(
      decoration: Jianghu.panelDecoration(context),
      child: ClipRRect(borderRadius: BorderRadius.circular(5), child: content),
    );
  }

  Widget _chatTools({required bool mobile}) => PopupMenuButton<String>(
    tooltip: '传音选项',
    icon: const Icon(Icons.more_horiz, size: 19),
    constraints: const BoxConstraints(minWidth: 136),
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(
      minimumSize: const Size(34, 34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    itemBuilder: (context) => [
      const PopupMenuItem(value: 'titles', child: Text('称号')),
      const PopupMenuItem(value: 'rank', child: Text('头衔')),
      if (!mobile) ...[
        const PopupMenuItem(value: 'export', child: Text('导出见闻')),
        CheckedPopupMenuItem(
          value: 'follow',
          checked: follow,
          child: const Text('跟随最新'),
        ),
      ],
    ],
    onSelected: (value) {
      switch (value) {
        case 'titles':
          _sendCommand('querytitles');
        case 'rank':
          _sendCommand('jinjie ch');
        case 'export':
          _open(
            '消息记录',
            SelectableText(widget.session.log.map((e) => e.text).join('\n')),
          );
        case 'follow':
          _refresh(() {
            follow = !follow;
            if (follow) _followedEvent = null;
          });
      }
    },
  );

  Widget _chatCategories(StateSetter refresh, {required bool mobile}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
        child: Row(
          children: [
            ...ChatCategory.values.map((category) {
              final selected = filter == category;
              final theme = Theme.of(context);
              final accent = _categoryColor(category);
              final activeColor = category == ChatCategory.all
                  ? Jianghu.gold(context)
                  : accent;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: Semantics(
                    selected: selected,
                    child: TextButton(
                      onPressed: () => refresh(() {
                        filter = category;
                        chatHeadingTab = category.label;
                      }),
                      style: TextButton.styleFrom(
                        foregroundColor: selected
                            ? activeColor
                            : Jianghu.muted(context),
                        backgroundColor: selected
                            ? activeColor.withValues(alpha: .13)
                            : Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                          side: BorderSide(
                            color: selected
                                ? activeColor.withValues(alpha: .58)
                                : Colors.transparent,
                          ),
                        ),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: EdgeInsets.zero,
                        textStyle: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 12.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      child: Text(
                        category.label,
                        semanticsLabel: _categoryName(category),
                      ),
                    ),
                  ),
                ),
              );
            }),
            if (mobile) _chatTools(mobile: true),
          ],
        ),
      );

  String _categoryName(ChatCategory category) => switch (category) {
    ChatCategory.all => '全部消息',
    ChatCategory.system => '系统提示',
    ChatCategory.player => '玩家发言',
    ChatCategory.rumor => '江湖谣言',
    ChatCategory.activity => '活动广播',
  };

  void _sendChat() {
    final text = chatDraft.text.trim();
    if (text.isEmpty) return;
    if (text.length > 500 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请输入 500 字以内的单行消息')));
      return;
    }
    if (widget.session.send('${_channels[sendChannel]} $text')) {
      chronicle.recordChatSent();
      chatDraft.clear();
    }
  }

  void _onChatCommand(String command) {
    final answer = RegExp(r'^huida\s+(.+?)\s+\d+$').firstMatch(command);
    if (answer != null) {
      final question = answer.group(1)!.trim();
      final timestamp = RegExp(r'\s+(\d+)$').firstMatch(command)?.group(1);
      if (question.isEmpty ||
          question.length > 300 ||
          timestamp == null ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(question)) {
        return;
      }
      if (widget.session.send('huida $question $timestamp')) chatDraft.clear();
      return;
    }
    if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(command)) return;
    _activateServerAction(command);
  }

  Color _categoryColor(ChatCategory category) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (category) {
      ChatCategory.activity =>
        dark ? const Color(0xffd7b66d) : const Color(0xff8a652a),
      ChatCategory.rumor =>
        dark ? const Color(0xffc2a5cf) : const Color(0xff795787),
      ChatCategory.player =>
        dark ? const Color(0xff83b9a8) : const Color(0xff396c60),
      ChatCategory.system =>
        dark ? const Color(0xffe19c90) : const Color(0xff974239),
      ChatCategory.all => Jianghu.ink(context),
    };
  }

  Widget _chatMessage(ChatMessage message, {required bool compact}) {
    final category = message.category;
    final accent = _categoryColor(category);
    final receivedAt = message.receivedAt;
    final time =
        '${receivedAt.hour.toString().padLeft(2, '0')}:'
        '${receivedAt.minute.toString().padLeft(2, '0')}';
    final speaker = category == ChatCategory.player
        ? _chatSpeaker.firstMatch(visibleText(message.text))
        : null;
    return Padding(
      // 频道印记负责分组，消息保持连续阅读节奏。
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 5,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .09),
                border: Border.all(color: accent.withValues(alpha: .4)),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Text(
                category.label,
                semanticsLabel: _categoryName(category),
                style: TextStyle(
                  fontSize: 10,
                  height: 1,
                  color: accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Expanded(
            child: GameRichText(
              message.text,
              ansiOnly: widget.session.isAnsi,
              leading: speaker == null
                  ? null
                  : TextSpan(
                      children: [
                        TextSpan(
                          text: speaker.group(1),
                          style: TextStyle(color: Jianghu.muted(context)),
                        ),
                        TextSpan(
                          text: speaker.group(2),
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
              onCommand: _onChatCommand,
              style: TextStyle(fontSize: compact ? 11.5 : 13, height: 1.32),
            ),
          ),
          Text(
            time,
            style: TextStyle(
              fontSize: 10,
              height: 1.35,
              color: Jianghu.muted(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  static final _chatSpeaker = RegExp(
    r'^(\s*(?:【[^】\r\n]{1,16}】|\[[^\]\r\n]{1,16}\])[ \t]*)'
    r'([^：:\r\n]{1,40}[：:][ \t]*)',
  );
}
