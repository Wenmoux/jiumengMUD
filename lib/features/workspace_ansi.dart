// [INPUT]: ANSI 连接代次、端点分类、适配包默认菜单与编辑器草稿。
// [OUTPUT]: 档案分类、引用的列表资源、端点自定义按钮、编辑回调与适配包入境指令确认。
// [POS]: 为共享工作台提供本地指令槽。分类切换不发送命令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceAnsi on _WorkspaceState {
  void _resetAnsiMenu() {
    _menuAdapter = null;
    _menuScope = null;
    _menuLoadRevision++;
    ansiGroups = commonAnsiGroups;
    ansiGroupIndex = 0;
    ansiDangerCommands = {};
    ansiEditableGroup = null;
    ansiEditablePanel = null;
  }

  void _syncAnsiMenu() {
    final session = widget.session;
    final scope = session.isAnsi ? session.ansiShortcutScope() : null;
    final adapter = session.activeAnsiAdapter;
    if (_menuScope == scope && identical(adapter, _menuAdapter)) return;
    if (_menuScope != scope) _resetAnsiMenu();
    if (scope == null) return;
    _menuScope = scope;
    _menuAdapter = adapter;
    unawaited(_loadAnsiGroups());
  }

  Future<void> _loadAnsiGroups() async {
    final revision = ++_menuLoadRevision;
    final session = widget.session;
    final scope = session.ansiShortcutScope();
    final adapter = session.activeAnsiAdapter;
    final menus = session.ansiAdapterMenus;
    final original = ansiGroups;
    bool current() =>
        mounted &&
        revision == _menuLoadRevision &&
        identical(original, ansiGroups) &&
        identical(session, widget.session) &&
        scope == session.ansiShortcutScope() &&
        identical(adapter, session.activeAnsiAdapter);
    // 用户明确保存的空数组也属于端点配置。
    final fallback = menus.isNotEmpty ? menus : commonAnsiGroups;
    var groups = await ClientPreferences.instance.loadAnsiGroups(
      scope,
      fallback: fallback,
    );
    final filters = await ClientPreferences.instance.loadAnsiFilters(scope);
    if (!current()) return;
    var resources = AnsiMenuAssets.empty;
    try {
      if (adapter != null && adapter.menuAssets.isNotEmpty) {
        resources = await AnsiMenuAssets.load(adapter, groups: groups);
        groups = resources.resolve(groups);
      } else if (adapter != null &&
          !session.ansiAdapterImported &&
          menus.isEmpty &&
          !identical(groups, fallback) &&
          groups.isNotEmpty) {
        groups = await _migrateAnsiGroups(groups);
      }
    } on FormatException catch (e) {
      if (current()) _commandRejected(e.message);
    }
    if (!current()) return;
    _refresh(() {
      final selected = ansiGroupIndex >= 0 && ansiGroupIndex < ansiGroups.length
          ? ansiGroups[ansiGroupIndex]
          : null;
      ansiGroups = groups;
      ansiDangerCommands = resources.warnings;
      ansiFilters = filters;
      ansiGroupIndex = ansiGroups.indexWhere(
        (g) =>
            !g.listOnly &&
            (selected?.id == null
                ? g.name == selected?.name
                : g.id == selected?.id),
      );
      if (ansiGroupIndex < 0) {
        ansiGroupIndex = ansiGroups.indexWhere((g) => !g.listOnly);
      }
    });
  }

  Future<List<AnsiCommandGroup>> _migrateAnsiGroups(
    List<AnsiCommandGroup> saved,
  ) async {
    final source = await rootBundle.loadString(
      'assets/ansi-menu-migration.json',
    );
    final historical = AnsiCommandGroup.parse(jsonDecode(source));
    final references = {for (final group in saved) ...group.listTargets};
    final positional = references.any((target) => int.tryParse(target) != null);
    final result = <AnsiCommandGroup>[];
    for (final group in saved) {
      if (group.commands.every(ansiRobotButtons.contains) ||
          !isBuiltinAnsiGroup(group, historical: historical)) {
        result.add(group);
        continue;
      }
      final name = currentAnsiDefaultName(group.name);
      final common = commonAnsiGroups.where((g) => g.name == name).firstOrNull;
      if (common == null) {
        if (positional ||
            references.contains(group.id) ||
            references.contains(group.name)) {
          result.add(group);
        }
        continue;
      }
      result.add(
        common.copyWith(
          id: group.id,
          commands: [
            ...withoutDefaultRobotButtons(common).commands,
            ...group.commands.where(ansiRobotButtons.contains),
          ],
        ),
      );
    }
    return result;
  }

  void _selectLocalGroup(int index) {
    final key = 'ansi-category-$index';
    if (_collapseGroup(key)) return;
    _refresh(() {
      widget.session.dismissPanel();
      localPanel = null;
      subPanel = null;
      portraitGroup = key;
      ansiGroupIndex = index;
      commandOpen = true;
      editingCustomShortcut = null;
    });
  }

  _CommandSlots get _localCommandSlots {
    final index = ansiGroupIndex;
    final active = index >= 0 && index < ansiGroups.length
        ? ansiGroups[index]
        : null;
    return _CommandSlots(
      [
        if (active != null)
          for (final (label, order) in active.commands)
            GameAction(key: order, label: label, command: order),
        ...widget.session.shortcuts,
      ],
      scrollKey: PageStorageKey(
        'ansi-commands-${widget.session.ansiShortcutScope()}-$index',
      ),
      edit: () => _editAnsiGroups(groupIndex: index),
      send: _sendCommand,
      emptyLabel: active == null ? '添加分类和指令' : '长按分类或点击＋，自定义本类指令',
    );
  }

  Future<({String? binding, String? groups})> _adapterImportBaseline(
    String scope,
  ) async {
    final prefs = ClientPreferences.instance;
    final missing = <AnsiCommandGroup>[];
    final saved = await prefs.loadAnsiGroups(scope, fallback: missing);
    return (
      binding: await prefs.loadAnsiAdapterBinding(scope),
      groups: identical(saved, missing) ? null : jsonEncode(saved),
    );
  }

  Future<void> _confirmAdapterImport(
    BuildContext editorContext,
    AnsiAdapterPackage adapter,
  ) async {
    final session = widget.session;
    final host = session.connectionAddress;
    final port = session.connectionPort;
    if (adapter.connection != null && !adapter.declaresEndpoint(host, port)) {
      throw const FormatException('适配包声明的主机或端口与当前区服不符，请切换区服后导入。');
    }
    final commands = (adapter.json['connectCommands'] as List?)?.cast<String>();
    if (commands == null || commands.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: editorContext,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('确认入境指令'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text('「${adapter.name}」\n$host:$port'),
            const Text('此端点的所有账号共用该适配包。'),
            Text('每次入境后将依次自动执行以下 ${commands.length} 条指令'),
            for (final (index, command) in commands.indexed)
              Text('${index + 1}. $command'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('保存并绑定'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      throw const FormatException('已取消绑定，草稿已保留。');
    }
  }

  Future<void> _editAnsiGroups({int? groupIndex}) async {
    final session = widget.session;
    final endpoint = session.ansiAdapterContext;
    bool sameEndpoint() =>
        identical(session, widget.session) &&
        endpoint == session.ansiAdapterContext;
    final selectedIndex = groupIndex ?? ansiGroupIndex;
    final baseline = await _adapterImportBaseline(endpoint.scope);
    if (!mounted || !sameEndpoint()) return;
    await _loadAnsiGroups();
    if (!mounted || !sameEndpoint()) return;
    final originalAdapter = session.activeAnsiAdapter;
    final originalGroups = ansiGroups;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final draft = [
      for (final (index, group) in ansiGroups.indexed)
        group.id == null ? group.copyWith(id: 'group_${stamp}_$index') : group,
    ];
    final openPanel = widget.session.panel;
    final edited = ansiEditableGroup;
    final localId = ansiListTarget(openPanel?.catalogRequest?.query ?? '');
    final editedId =
        localId ??
        (identical(ansiEditablePanel, openPanel) &&
                edited != null &&
                edited < draft.length
            ? draft[edited].id
            : null);
    await showDialog<void>(
      context: context,
      builder: (context) => _AnsiGroupsEditor(
        groups: draft,
        profile: session.ansiProfile.name,
        adapter: originalAdapter,
        selected: selectedIndex,
        save: (groups, adapterSource) async {
          if (!mounted || !sameEndpoint()) {
            throw const FormatException('区服已改变，请重新打开编辑器');
          }
          if (adapterSource == null) {
            await ClientPreferences.instance.saveAnsiGroups(
              endpoint.scope,
              groups,
            );
          } else {
            final adapter = AnsiAdapterPackage.decode(adapterSource);
            await _confirmAdapterImport(context, adapter);
            final current = await _adapterImportBaseline(endpoint.scope);
            if (!mounted || !context.mounted || !sameEndpoint()) {
              throw const FormatException('区服已改变，请重新打开编辑器');
            }
            if (baseline != current ||
                !identical(originalAdapter, session.activeAnsiAdapter) ||
                !identical(originalGroups, ansiGroups)) {
              throw const FormatException('适配包或本地分类已变化，请重新打开编辑器');
            }
            await session.installAnsiAdapter(adapterSource, groups: groups);
            return;
          }
          if (mounted && sameEndpoint()) {
            _refresh(() {
              ansiGroups = groups;
              ansiGroupIndex = ansiGroupIndex.clamp(
                0,
                math.max(0, groups.length - 1),
              );
              if (groups.isEmpty || groups[ansiGroupIndex].listOnly) {
                ansiGroupIndex = groups.indexWhere((g) => !g.listOnly);
              }
            });
            if (editedId != null &&
                identical(openPanel, widget.session.panel)) {
              final index = groups.indexWhere((g) => g.id == editedId);
              if (index >= 0) {
                _openAnsiGroup(index);
              } else {
                widget.session.dismissPanel();
              }
            }
          }
        },
      ),
    );
  }
}
