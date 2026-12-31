// [INPUT]: ANSI 分类、适配包和单行命令草稿。
// [OUTPUT]: 分类草稿、适配包预检、端点绑定与频道共用的 JSON 文件读写。
// [POS]: 保存时校验并写本机配置，不向服务器发送指令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

Future<bool> _saveAnsiJson(String name, String text) async {
  final bytes = utf8.encode(text);
  if (bytes.length > maxAnsiCommandImportBytes) {
    throw const FormatException('配置文件超过 16 MiB');
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return await const MethodChannel('jiumeng/automation')
            .invokeMethod<bool>('exportJson', {'name': name, 'text': text}) ==
        true;
  }
  final destination = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: const [
      XTypeGroup(label: 'JSON', extensions: ['json']),
    ],
  );
  if (destination == null) return false;
  await XFile.fromData(
    bytes,
    mimeType: 'application/json',
    name: name,
  ).saveTo(destination.path);
  return true;
}

Future<String?> _readAnsiJson({int limit = maxAnsiCommandImportBytes}) async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'JSON',
        extensions: ['json'],
        mimeTypes: ['application/json'],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > limit) {
    throw FormatException('配置文件超过 ${limit ~/ 1024} KiB');
  }
  return file.readAsString();
}

class _AnsiGroupsEditor extends StatefulWidget {
  const _AnsiGroupsEditor({
    required this.groups,
    required this.selected,
    required this.save,
    required this.profile,
    this.adapter,
  });
  final List<AnsiCommandGroup> groups;
  final int selected;
  final Future<void> Function(List<AnsiCommandGroup>, String?) save;
  final String profile;
  final AnsiAdapterPackage? adapter;
  @override
  State<_AnsiGroupsEditor> createState() => _AnsiGroupsEditorState();
}

class _AnsiGroupsEditorState extends State<_AnsiGroupsEditor> {
  late final groups = [...widget.groups];
  late int selected = widget.selected.clamp(0, math.max(0, groups.length - 1));
  final name = TextEditingController();
  final commands = TextEditingController();
  String? error;
  bool saving = false;
  bool popup = false;
  bool listOnly = false;
  String? transferMessage;
  String? adapterSource;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    popup = groups.isNotEmpty && groups[selected].popup;
    listOnly = groups.isNotEmpty && groups[selected].listOnly;
    name.text = groups.isEmpty ? '' : groups[selected].name;
    commands.text = groups.isEmpty
        ? ''
        : groups[selected].commands.map((c) => '${c.$1},${c.$2}').join('\n');
    error = null;
  }

  @override
  void dispose() {
    name.dispose();
    commands.dispose();
    super.dispose();
  }

  bool _apply() {
    if (groups.isEmpty) return true;
    if (!validAnsiName(name.text.trim())) {
      setState(() => error = '分类名为 1–24 字');
      return false;
    }
    late final List<(String, String)> cells;
    try {
      cells = parseAnsiCommandLines(commands.text);
    } on FormatException catch (exception) {
      setState(() => error = exception.message.toString());
      return false;
    }
    final previous = groups[selected];
    final ownedName = ansiCommandGroupIndex(groups, previous.name) == selected;
    groups[selected] = AnsiCommandGroup(
      name.text.trim(),
      List.unmodifiable(cells),
      popup: popup,
      listOnly: listOnly,
      id: previous.id,
      tabs: previous.tabs,
    );
    if (ownedName && previous.name != name.text.trim()) {
      for (var i = 0; i < groups.length; i++) {
        groups[i] = groups[i].copyWith(
          commands: [
            for (final (label, order) in groups[i].commands)
              (
                label,
                order == '_ansi_group ${previous.name}'
                    ? groups[selected].entry
                    : order,
              ),
          ],
        );
      }
    }
    return true;
  }

  Future<void> _save() async {
    if (!_apply()) return;
    setState(() => saving = true);
    try {
      await widget.save(List.unmodifiable(groups), adapterSource);
      if (mounted) Navigator.pop(context);
    } catch (failure) {
      if (mounted) {
        setState(() {
          saving = false;
          error = failure is FormatException
              ? failure.message.toString()
              : '保存失败，草稿已保留';
        });
      }
    }
  }

  void _add(bool asList) {
    if (!_apply()) return;
    setState(() {
      groups.add(
        AnsiCommandGroup(
          asList ? '新列表' : '新分类',
          [],
          listOnly: asList,
          id: 'list_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
        ),
      );
      selected = groups.length - 1;
      _load();
    });
  }

  Future<void> _addButton() async {
    if (!_apply()) return;
    final definition = await showDialog<AnsiCommandGroup>(
      context: context,
      builder: (_) => const _AnsiButtonEditor(),
    );
    if (!mounted || definition == null) return;
    if (groups[selected].commands.length >= 256 ||
        definition.listOnly && groups.length >= 64) {
      setState(() => error = '最多 64 个分类和列表，每个最多 256 条指令');
      return;
    }
    setState(() {
      var order = definition.commands.singleOrNull?.$2 ?? '';
      if (definition.listOnly) {
        final list = definition.copyWith(
          id: 'list_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
        );
        groups.add(list);
        order = list.entry;
      }
      groups[selected] = groups[selected].copyWith(
        commands: [...groups[selected].commands, (definition.name, order)],
      );
      _load();
      transferMessage = definition.listOnly
          ? '已添加列表入口；点击入口展开，选择条目才执行。保存后生效。'
          : '已添加指令按钮，保存后生效。';
    });
  }

  String get _json => jsonEncode([for (final group in groups) group.toJson()]);

  Future<void> _editTabs() async {
    if (!_apply()) return;
    final current = groups[selected];
    if (current.commands.isNotEmpty) {
      setState(() => error = '普通按钮与分页按钮各用一份列表。请新增弹窗列表，或先移走此处的普通按钮。');
      return;
    }
    final next = await showDialog<AnsiCommandGroup>(
      context: context,
      builder: (_) => _AnsiTabsEditor(current),
    );
    if (next == null || !mounted) return;
    setState(() {
      groups[selected] = next;
      _load();
      transferMessage = '已更新 ${next.tabs.length} 个页签，点击保存生效';
    });
  }

  Future<void> _transfer(Future<void> Function() action) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
      transferMessage = null;
    });
    try {
      await action();
    } catch (failure) {
      if (mounted)
        setState(
          () => error = failure is FormatException
              ? failure.message.toString()
              : '文件交换失败：$failure',
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _copyJson() async {
    if (!_apply()) return;
    await Clipboard.setData(ClipboardData(text: _json));
    if (mounted) setState(() => transferMessage = '已复制分类 JSON');
  }

  Future<void> _exportJson() async {
    if (!_apply()) return;
    if (!await _saveAnsiJson('ansi-groups.json', _json)) return;
    if (mounted) setState(() => transferMessage = '已导出 ansi-groups.json');
  }

  Future<void> _importJson() async {
    final source = await _readAnsiJson();
    if (source == null || !mounted) return;
    var wire = jsonDecode(source);
    if (wire is Map && wire['format'] == 'jiumeng-ansi-adapter') {
      if (!_apply()) return;
      final adapter = AnsiAdapterPackage.decode(source);
      if (!adapter.profiles.contains(widget.profile))
        throw const FormatException('适配包不支持当前区服');
      final restored = adapter.mergeMenus(groups, previous: widget.adapter);
      if (!mounted) return;
      setState(() {
        groups
          ..clear()
          ..addAll(restored);
        adapterSource = source;
        selected = groups
            .indexWhere((g) => g.id == adapter.menus.firstOrNull?.id)
            .clamp(0, groups.length - 1);
        _load();
        transferMessage =
            '预检通过：${adapter.name}，${adapter.rules.length} 条规则、${adapter.parsers.length} 个解析器、${adapter.menus.length} 个菜单。点击保存后绑定当前区服。';
      });
      return;
    }
    final conversion = isMuderButtonPanel(wire)
        ? convertMuderButtonPanel(wire)
        : null;
    if (conversion != null) wire = conversion.package;
    if (!mounted || wire is Map && !_apply()) return;
    final restored = importAnsiCommandGroups(wire, groups);
    if (wire is List &&
        widget.profile != AnsiProfile.fantatopia.name &&
        fantatopiaAnsiGroups.every(
          (preset) => restored.any((group) => group.id == preset.id),
        )) {
      throw const FormatException('请切换到幻想國度档案后导入这套指令。');
    }
    setState(() {
      groups
        ..clear()
        ..addAll(restored);
      final menuId = wire is Map ? wire['menu']['id'] : null;
      final index = menuId == null
          ? -1
          : groups.indexWhere((g) => g.id == menuId);
      selected = index >= 0
          ? index
          : selected.clamp(0, math.max(0, groups.length - 1));
      _load();
      transferMessage = index >= 0
          ? '已导入「${groups[index].name}」与入口，点击保存生效'
          : '已读取 ${groups.length} 个分类，点击保存生效';
      if (conversion != null && conversion.notices.isNotEmpty) {
        transferMessage = '$transferMessage\n${conversion.notices.join('\n')}';
      }
    });
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    child: SizedBox(
      width: 720,
      height: math.min(
        620,
        (MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom -
                24)
            .clamp(160, 620),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('自定义分类与指令', style: TextStyle(fontSize: 18)),
                ),
                IconButton(
                  onPressed: saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: saving ? null : () => _transfer(_copyJson),
                  icon: const Icon(Icons.copy, size: 15),
                  label: const Text('复制 JSON'),
                ),
                TextButton.icon(
                  onPressed: saving ? null : () => _transfer(_importJson),
                  icon: const Icon(Icons.file_open, size: 15),
                  label: const Text('导入 JSON'),
                ),
                TextButton.icon(
                  onPressed: saving ? null : () => _transfer(_exportJson),
                  icon: const Icon(Icons.save_alt, size: 15),
                  label: const Text('导出 JSON'),
                ),
              ],
            ),
            if (transferMessage != null)
              Text(
                transferMessage!,
                style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
              ),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 44,
                      child: ListView(
                        key: const ValueKey('ansi-editor-groups'),
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (var i = 0; i < groups.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: ChoiceChip(
                                label: Text(
                                  '${groups[i].listOnly ? '列表 · ' : ''}${groups[i].name}',
                                ),
                                selected: i == selected,
                                onSelected: saving
                                    ? null
                                    : (_) {
                                        if (_apply()) {
                                          setState(() {
                                            selected = i;
                                            _load();
                                          });
                                        }
                                      },
                              ),
                            ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 4,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('新增分类'),
                          onPressed: saving || groups.length >= 64
                              ? null
                              : () => _add(false),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.playlist_add, size: 16),
                          label: const Text('新增弹窗列表'),
                          onPressed: saving || groups.length >= 64
                              ? null
                              : () => _add(true),
                        ),
                        TextButton(
                          onPressed: saving || groups.isEmpty
                              ? null
                              : () => setState(() {
                                  final removed = groups[selected];
                                  final ownedName =
                                      ansiCommandGroupIndex(
                                        groups,
                                        removed.name,
                                      ) ==
                                      selected;
                                  groups.removeAt(selected);
                                  for (var i = 0; i < groups.length; i++) {
                                    groups[i] = groups[i].copyWith(
                                      commands: [
                                        for (final item in groups[i].commands)
                                          if (ansiListTarget(item.$2) == null ||
                                              (ansiListTarget(item.$2) !=
                                                      removed.id &&
                                                  (!ownedName ||
                                                      ansiListTarget(item.$2) !=
                                                          removed.name)))
                                            item,
                                      ],
                                    );
                                  }
                                  selected = selected.clamp(
                                    0,
                                    math.max(0, groups.length - 1),
                                  );
                                  _load();
                                }),
                          child: const Text('删除分类'),
                        ),
                        for (final delta in [-1, 1])
                          TextButton(
                            onPressed:
                                saving ||
                                    groups.isEmpty ||
                                    selected + delta < 0 ||
                                    selected + delta >= groups.length
                                ? null
                                : () {
                                    if (!_apply()) return;
                                    setState(() {
                                      final item = groups.removeAt(selected);
                                      selected += delta;
                                      groups.insert(selected, item);
                                      _load();
                                    });
                                  },
                            child: Text(delta < 0 ? '前移' : '后移'),
                          ),
                      ],
                    ),
                    if (groups.isNotEmpty) ...[
                      if (groups[selected].tabs.isEmpty)
                        TextButton.icon(
                          key: const ValueKey('ansi-add-button'),
                          icon: const Icon(Icons.add_circle_outline, size: 16),
                          label: const Text('添加指令或列表按钮'),
                          onPressed: saving ? null : _addButton,
                        ),
                      TextButton.icon(
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('复制本分类的子列表入口'),
                        onPressed: saving
                            ? null
                            : () async {
                                if (!_apply()) return;
                                await Clipboard.setData(
                                  ClipboardData(
                                    text:
                                        '${groups[selected].name},${groups[selected].entry}',
                                  ),
                                );
                                if (mounted) {
                                  setState(
                                    () =>
                                        transferMessage = '已复制，粘贴到上一级分类的指令列表即可',
                                  );
                                }
                              },
                      ),
                      SwitchListTile(
                        key: const ValueKey('ansi-group-list-only'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('仅作为弹窗列表'),
                        subtitle: const Text('开启后不占底部分类；复制入口到上一级指令即可打开'),
                        value: listOnly,
                        onChanged: saving || groups[selected].tabs.isNotEmpty
                            ? null
                            : (value) => setState(() => listOnly = value),
                      ),
                      TextField(
                        key: const ValueKey('ansi-group-name'),
                        controller: name,
                        enabled: !saving,
                        decoration: const InputDecoration(labelText: '分类名称'),
                      ),
                      const SizedBox(height: 10),
                      if (listOnly)
                        TextButton.icon(
                          key: const ValueKey('ansi-edit-tabs'),
                          icon: const Icon(Icons.tab, size: 16),
                          label: Text(
                            groups[selected].tabs.isEmpty
                                ? '添加分页按钮'
                                : '编辑页签与按钮（${groups[selected].tabs.length}）',
                          ),
                          onPressed: saving ? null : _editTabs,
                        ),
                      if (groups[selected].tabs.isEmpty)
                        SizedBox(
                          height: 180,
                          child: TextField(
                            key: const ValueKey('ansi-group-commands'),
                            controller: commands,
                            enabled: !saving,
                            expands: true,
                            minLines: null,
                            maxLines: null,
                            textAlignVertical: TextAlignVertical.top,
                            decoration: const InputDecoration(
                              labelText: '每行一条：名称,指令',
                              alignLabelWithHint: true,
                              hintText: '看环境,look\n在线玩家,who',
                            ),
                          ),
                        ),
                    ] else
                      const SizedBox(
                        height: 120,
                        child: Center(child: Text('点击“新增分类”开始配置')),
                      ),
                  ],
                ),
              ),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '分类只切换底部指令；复制子列表入口可自定层级。',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: saving ? null : _save,
                  child: Text(saving ? '请稍候…' : '保存'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _AnsiTabsEditor extends StatefulWidget {
  const _AnsiTabsEditor(this.group);
  final AnsiCommandGroup group;
  @override
  State<_AnsiTabsEditor> createState() => _AnsiTabsEditorState();
}

class _AnsiTabsEditorState extends State<_AnsiTabsEditor> {
  late final source = TextEditingController(
    text: const JsonEncoder.withIndent('  ')
        .convert(widget.group.toJson()['tabs'] ?? []),
  );
  String? error;
  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  void _apply() {
    try {
      final result = AnsiCommandGroup.parse([
        {
          ...widget.group.toJson(),
          'listOnly': true,
          'popup': false,
          'tabs': jsonDecode(source.text),
        },
      ]).single;
      Navigator.pop(context, result);
    } on FormatException catch (failure) {
      setState(() => error = failure.message.toString());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.group.name} · 分页按钮'),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('每个页签用 name 命名，commands 按顺序列出按钮。修改名称或指令时保留其余字段。'),
            const SizedBox(height: 6),
            const SelectableText(
              '[{"name":"总览","commands":[{"name":"查看状态","command":"score"}]}]',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('ansi-tabs-json'),
              controller: source,
              minLines: 4,
              maxLines: 10,
              decoration: const InputDecoration(
                labelText: '页签 JSON',
                alignLabelWithHint: true,
              ),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        key: const ValueKey('ansi-apply-tabs'),
        onPressed: _apply,
        child: const Text('应用页签'),
      ),
    ],
  );
}
