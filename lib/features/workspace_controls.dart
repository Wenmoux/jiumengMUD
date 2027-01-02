// [INPUT]: 工作台偏好、媒体持久化、会话状态和阅读行的布局上下文。
// [OUTPUT]: 自适应设置字段、媒体表单与共用面板、清晰阅读标题。
// [POS]: 共用设置控件。背景与音乐分组，共用直链草稿和导入状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceControls on _WorkspaceState {
  Widget _settingRow({
    required String title,
    String? subtitle,
    required Widget leading,
    required Widget child,
  }) => LayoutBuilder(
    builder: (context, box) {
      // 按字段实际栏宽切换，避免整页设置的双列布局挤压标题。
      final narrow = box.maxWidth < 270;
      final caption = Row(
        children: [
          IconTheme(
            data: IconThemeData(color: Jianghu.gold(context), size: 19),
            child: leading,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: Jianghu.gold(context).withValues(alpha: .85),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: narrow
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [caption, const SizedBox(height: 8), child],
              )
            : Row(
                children: [
                  Expanded(child: caption),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: ((box.maxWidth - 24) * .46).clamp(110.0, 210.0),
                    child: child,
                  ),
                ],
              ),
      );
    },
  );

  Widget _chatFilterSettings() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 1, 12, 0),
        child: Wrap(
          spacing: 6,
          runSpacing: 2,
          children: [
            for (final category in ChatCategory.values.skip(1))
              FilterChip(
                label: Text(_categoryName(category)),
                selected: widget.chatFilters.categories.contains(category),
                onSelected: (value) {
                  final next = {...widget.chatFilters.categories};
                  value ? next.add(category) : next.remove(category);
                  widget.updateChatFilters(next, widget.chatFilters.words);
                },
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: chatFilterController,
                decoration: const InputDecoration(labelText: '屏蔽关键词'),
                onSubmitted: (_) => _addChatFilter(),
              ),
            ),
            IconButton(
              tooltip: '添加关键词',
              onPressed: _addChatFilter,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final word in widget.chatFilters.words)
              InputChip(
                label: Text(word),
                onDeleted: () => widget.updateChatFilters(
                  widget.chatFilters.categories,
                  widget.chatFilters.words
                      .where((item) => item != word)
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  void _addChatFilter() {
    final word = chatFilterController.text.trim();
    if (word.isEmpty ||
        widget.chatFilters.words.contains(word) ||
        widget.chatFilters.words.length >= 50) {
      return;
    }
    widget.updateChatFilters(widget.chatFilters.categories, [
      ...widget.chatFilters.words,
      word,
    ]);
    chatFilterController.clear();
  }

  Widget _sectionHeading(String title, IconData icon, {bool compact = false}) =>
      Row(
        children: [
          Icon(icon, size: compact ? 13 : 15, color: Jianghu.gold(context)),
          SizedBox(width: compact ? 4 : 6),
          Text(
            title,
            style: TextStyle(
              fontSize: compact ? 11 : 13,
              color: Jianghu.gold(context),
              fontWeight: FontWeight.w500,
              letterSpacing: .3,
            ),
          ),
          SizedBox(width: compact ? 5 : 7),
          Expanded(
            child: Divider(
              height: compact ? 1 : null,
              color: Jianghu.line(context).withValues(alpha: .55),
            ),
          ),
        ],
      );

  Widget _surface(Widget child, {Color? color}) => DecoratedBox(
    decoration: Jianghu.panelDecoration(context, color: color),
    child: child,
  );

  Widget _rich(
    String text, {
    bool portrait = false,
    BuildContext? textContext,
  }) {
    final fontSize = portrait
        ? ((MediaQuery.sizeOf(textContext ?? context).width * 17.8) / 590.0)
              .clamp(11.0, 12.6)
        : 13.5;
    return GameRichText(
      text,
      onCommand: _activateServerAction,
      ansiOnly: widget.session.isAnsi,
      style: TextStyle(fontSize: fontSize, height: portrait ? 1.34 : 1.38),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

class _MediaSettings extends StatefulWidget {
  const _MediaSettings({required this.effects, required this.changed});
  final Widget effects;
  final VoidCallback changed;
  @override
  State<_MediaSettings> createState() => _MediaSettingsState();
}

class _MediaSettingsState extends State<_MediaSettings> {
  final imageUrl = TextEditingController();
  final musicUrl = TextEditingController();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    AppearanceMedia.instance.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> choose(String kind, {String? url}) async {
    setState(() => busy = true);
    try {
      await AppearanceMedia.instance.choose(kind, url: url);
      widget.changed();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppearanceMedia.instance.error ?? '$error')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    AppearanceMedia.instance.removeListener(_refresh);
    imageUrl.dispose();
    musicUrl.dispose();
    super.dispose();
  }

  Widget _sourceField({
    required String source,
    required TextEditingController controller,
    required String hint,
    required String applyLabel,
    required String resetLabel,
    required VoidCallback pick,
    required VoidCallback reset,
    required VoidCallback apply,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        source,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: controller,
        enabled: !busy,
        decoration: InputDecoration(
          labelText: hint,
          suffixIcon: IconButton(
            tooltip: applyLabel,
            onPressed: busy ? null : apply,
            icon: const Icon(Icons.check, size: 19),
          ),
        ),
        onSubmitted: (_) => apply(),
      ),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: 4,
        children: [
          TextButton.icon(
            onPressed: busy ? null : pick,
            icon: const Icon(Icons.file_open_outlined, size: 16),
            label: const Text('导入'),
          ),
          TextButton(
            onPressed: busy || source == '默认' || source == '未设置' ? null : reset,
            child: Text(resetLabel),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final media = AppearanceMedia.instance;
    Widget group(String title, List<Widget> children) => _SettingsGroup(title, [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ]);
    return Column(
      spacing: 14,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _settingsGroups([
          group('游戏背景', [
            _sourceField(
              source: media.imageSource.isEmpty ? '默认' : media.imageSource,
              controller: imageUrl,
              hint: '图片 HTTP/HTTPS 直链',
              applyLabel: '应用背景链接',
              resetLabel: '恢复默认',
              pick: () => choose('image'),
              reset: () async {
                await media.reset('image');
                widget.changed();
              },
              apply: () => choose('image', url: imageUrl.text.trim()),
            ),
            _mediaHint('图片限 12MB，直链需直接返回图片。'),
          ]),
          group('背景音乐', [
            _sourceField(
              source: media.musicSource.isEmpty ? '未设置' : media.musicSource,
              controller: musicUrl,
              hint: '音频 HTTP/HTTPS 直链',
              applyLabel: '应用音乐链接',
              resetLabel: '移除音乐',
              pick: () => choose('music'),
              reset: () async {
                await media.reset('music');
                widget.changed();
              },
              apply: () => choose('music', url: musicUrl.text.trim()),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('循环播放背景音乐'),
              subtitle: Text(media.playing ? '正在播放' : '已暂停'),
              value: media.enabled,
              onChanged: media.musicSource.isEmpty
                  ? null
                  : (value) async {
                      await media.setEnabled(value);
                      widget.changed();
                    },
            ),
            Row(
              children: [
                const Text('音量'),
                Expanded(
                  child: Slider(
                    value: media.volume,
                    onChanged: (value) =>
                        media.setVolume(value).then((_) => widget.changed()),
                  ),
                ),
              ],
            ),
            _mediaHint('音频限 30MB，直链需直接返回音频。'),
          ]),
        ]),
        widget.effects,
      ],
    );
  }

  Widget _mediaHint(String text) =>
      Text(text, style: TextStyle(fontSize: 11, color: Jianghu.muted(context)));
}
