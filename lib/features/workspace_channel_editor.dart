// [INPUT]: 当前端点的个人分类、ZJ 已收到的频道或 ANSI 规则。
// [OUTPUT]: 频道草稿导入导出、精确和通配分类、恢复单条或全部默认值。
// [POS]: 机枢聊天设置的离线草稿，提交时校验当前端点。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _ChannelEditor extends StatefulWidget {
  const _ChannelEditor(this.session);
  final GameSession session;
  @override
  State<_ChannelEditor> createState() => _ChannelEditorState();
}

class _ChannelEditorState extends State<_ChannelEditor> {
  late final String _scope;
  @override
  void initState() {
    super.initState();
    _scope = widget.session.channelScope;
  }

  late final _draft = {...widget.session.channelOverrides};
  late final _defaults = widget.session.isAnsi
      ? builtinAnsiChannels
      : <String, ChatCategory>{
          for (final item in widget.session.chat)
            if (zjChannelName(item.text) case final name?
                when name.isNotEmpty && name.length <= 40)
              name: classifyChat(item.text),
        };
  final _search = TextEditingController();
  String _error = '';
  String _notice = '';
  bool _saving = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit(Future<void> Function() action) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = _notice = '';
    });
    try {
      if (_scope != widget.session.channelScope) {
        throw const FormatException('区服已切换，请重新打开设置');
      }
      await action();
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '频道配置读写失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    await widget.session.setChannelOverrides(_draft);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _import() async {
    final source = await _readAnsiJson(limit: 128 * 1024);
    if (source == null || !mounted) return;
    final merged = importAnsiChannels(source, _scope, _draft);
    _draft
      ..clear()
      ..addAll(merged);
    _search.clear();
    _notice = '已合并至草稿，同名分类已替换。保存后生效。';
  }

  Future<void> _export() async {
    if (await _saveAnsiJson(
      'channels.json',
      exportAnsiChannels(_scope, _draft),
    )) {
      _notice = '已导出 ${_draft.length} 条个人分类';
    }
  }

  static const _categories = {
    'system': '系统提示',
    'player': '玩家发言',
    'activity': '活动广播',
    'rumor': '江湖谣言',
    'log': '江湖见闻',
  };

  @override
  Widget build(BuildContext context) {
    final adapter =
        widget.session.activeAnsiAdapter?.channels ??
        const <String, ChatCategory?>{};
    final raw = _search.text.trim();
    final tag =
        RegExp(r'^[【〖『\[]([^】〗』\]]+)[】〗』\]]$').firstMatch(raw)?[1]?.trim() ??
        raw;
    final tags = {'*', ..._draft.keys, ...adapter.keys, ..._defaults.keys};
    final shown = [
      if (tag.isNotEmpty && !tags.contains(tag)) tag,
      for (final key in tags)
        if (key.contains(tag)) key,
    ];
    final values = {..._defaults, ...adapter, ..._draft};
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _search,
            maxLength: 40,
            onChanged: (_) => setState(() => _error = _notice = ''),
            decoration: InputDecoration(
              labelText: '搜索或新增频道规则',
              hintText: '例如 世界、系统*、*公告',
              helperText: '* 统一归类未分类的【频道】；单独分类优先。',
              helperMaxLines: 2,
              counterText: '',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: raw.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      onPressed: () => setState(_search.clear),
                      icon: const Icon(Icons.clear),
                    ),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: shown.length,
            itemBuilder: (_, index) {
              final key = shown[index];
              final own = _draft.containsKey(key);
              final source = key == '*'
                  ? '一条规则收纳未分类公频，保留已有频道分类'
                  : key.contains('*')
                  ? '通配规则 · * 匹配任意文字'
                  : own
                  ? '个人设置'
                  : adapter.containsKey(key)
                  ? '区服规则'
                  : tags.contains(key)
                  ? widget.session.isAnsi
                        ? '内置分类'
                        : '服务器频道'
                  : '新增频道';
              final label = key == '*' && !own && !adapter.containsKey(key)
                  ? widget.session.ansiCapability('capturePublicChat')
                        ? '默认归谣'
                        : '未启用'
                  : tags.contains(key)
                  ? _categories[values[key]?.name ?? 'log']!
                  : '选择归属';
              return ListTile(
                title: Text(
                  key == '*' ? '全部未分类频道' : '【$key】',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(source),
                trailing: PopupMenuButton<String>(
                  enabled: !_saving,
                  tooltip: '设置$key归属',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(label),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                  onSelected: (value) => setState(() {
                    _error = _notice = '';
                    if (value == 'reset') {
                      _draft.remove(key);
                      return;
                    }
                    try {
                      _draft.addAll(parseAnsiChannels({key: value}));
                    } on FormatException catch (e) {
                      _error = e.message;
                    }
                  }),
                  itemBuilder: (_) => [
                    for (final entry in _categories.entries)
                      PopupMenuItem(value: entry.key, child: Text(entry.value)),
                    if (own)
                      const PopupMenuItem(value: 'reset', child: Text('恢复默认')),
                  ],
                ),
              );
            },
          ),
        ),
        if (_notice.isNotEmpty) Text(_notice),
        if (_error.isNotEmpty)
          Text(
            _error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(
            spacing: 4,
            children: [
              IconButton(
                tooltip: '导入频道 JSON',
                onPressed: _saving ? null : () => _edit(_import),
                icon: const Icon(Icons.file_open_outlined),
              ),
              IconButton(
                tooltip: '导出频道 JSON',
                onPressed: _saving || _draft.isEmpty
                    ? null
                    : () => _edit(_export),
                icon: const Icon(Icons.save_alt),
              ),
              TextButton(
                onPressed: _saving || _draft.isEmpty
                    ? null
                    : () => setState(() {
                        _draft.clear();
                        _error = _notice = '';
                      }),
                child: const Text('全部恢复默认'),
              ),
              FilledButton(
                onPressed: _saving ? null : () => _edit(_save),
                child: const Text('保存分类'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
