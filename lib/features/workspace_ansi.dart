// [INPUT]: ANSI 连接代次、端点分类、适配包默认菜单与编辑器草稿。
// [OUTPUT]: 档案分类、端点自定义按钮、编辑回调与适配包入境指令确认。
// [POS]: 为共享工作台提供本地指令槽。分类切换不发送命令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceAnsi on _WorkspaceState {
  Future<void> _loadAnsiGroups() async {
    final session = widget.session;
    final endpoint = session.ansiAdapterContext;
    final scope = endpoint.scope;
    final menus = session.ansiAdapterMenus;
    final imported = session.ansiAdapterImported;
    final profile = session.ansiProfile;
    final original = ansiGroups;
    // 端点已保存的分类（包括空列表）优先，随包菜单不写入偏好。
    final fallback = switch (profile) {
      AnsiProfile.fantatopia => fantatopiaAnsiGroups,
      _ when menus.isNotEmpty => menus,
      AnsiProfile.xianlv when imported => defaultAnsiGroups,
      _ => commonAnsiGroups,
    };
    final loadedGroups = await ClientPreferences.instance.loadAnsiGroups(
      scope,
      fallback: fallback,
    );
    final builtInLists = <AnsiCommandGroup>[];
    final filters = await ClientPreferences.instance.loadAnsiFilters(scope);
    final lists = <AnsiCommandGroup>[];
    final warnings = <String>{};
    for (final (id, asset, title) in [
      if (profile == AnsiProfile.xianlv) ...[
        ('flight', 'assets/ansi-flight.json', '飞行'),
        ('tasks', 'assets/ansi-tasks.json', '自动任务'),
      ],
    ]) {
      final data = jsonDecode(await rootBundle.loadString(asset)) as List;
      final builtIn = AnsiCommandGroup(
        title,
        [
          for (final item in data.whereType<Map>())
            (item['name'] as String, item['command'] as String),
        ],
        id: id,
        listOnly: true,
      );
      builtInLists.add(builtIn);
      for (final item in data.whereType<Map>()) {
        if (item['danger'] == true) warnings.add(item['command'] as String);
      }
      if (imported &&
          loadedGroups.isNotEmpty &&
          loadedGroups.every((g) => g.id == null) &&
          loadedGroups.length + lists.length < 64) {
        lists.add(builtIn);
      }
    }
    if (!mounted ||
        !identical(session, widget.session) ||
        endpoint != session.ansiAdapterContext ||
        !identical(original, ansiGroups)) {
      return;
    }
    if (!identical(menus, session.ansiAdapterMenus)) {
      return _loadAnsiGroups();
    }
    final groups = imported || _isFantatopia || menus.isNotEmpty
        ? loadedGroups
        : [
            for (final group in loadedGroups)
              if (group.commands.isNotEmpty &&
                      group.commands.every(ansiRobotButtons.contains) ||
                  !isBuiltinAnsiGroup(group) &&
                      !builtInLists.any(
                        (candidate) => sameAnsiGroupContents(candidate, group),
                      ))
                group
              else
                for (final common in commonAnsiGroups)
                  if (common.name == currentAnsiDefaultName(group.name))
                    common.copyWith(
                      id: group.id,
                      commands: [
                        ...withoutDefaultRobotButtons(common).commands,
                        ...group.commands.where(ansiRobotButtons.contains),
                      ],
                    ),
          ];
    _refresh(() {
      final selected = ansiGroupIndex >= 0 && ansiGroupIndex < ansiGroups.length
          ? ansiGroups[ansiGroupIndex]
          : null;
      ansiGroups = [...groups, ...lists];
      ansiDangerCommands = warnings;
      ansiFilters = filters;
      ansiGroupIndex = ansiGroups.indexWhere(
        (g) =>
            !g.listOnly &&
            (selected?.id == null
                ? g.name == selected?.name
                : g.id == selected?.id),
      );
      if (ansiGroupIndex < 0)
        ansiGroupIndex = ansiGroups.indexWhere((g) => !g.listOnly);
    });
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
    final originalAdapter = session.ansiAdapter;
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
                !identical(originalAdapter, session.ansiAdapter) ||
                !identical(originalGroups, ansiGroups)) {
              throw const FormatException('适配包或本地分类已变化，请重新打开编辑器');
            }
            await session.installAnsiAdapter(adapterSource, groups: groups);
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
