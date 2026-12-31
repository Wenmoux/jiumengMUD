// [INPUT]: ANSI 端点配置、编辑器草稿与当前本地信笺身份。
// [OUTPUT]: 档案分类、端点自定义按钮、选中分类和编辑回调。
// [POS]: 为共享工作台提供本地指令槽。分类切换不发送命令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceAnsi on _WorkspaceState {
  List<AnsiCommandGroup> get _defaultAnsiGroups {
    if (_isFantatopia) return fantatopiaAnsiGroups;
    return _ansiRulesImported && widget.session.allowsXianlvTools
        ? defaultAnsiGroups
        : commonAnsiGroups;
  }

  bool get _ansiRulesImported => widget.session.ansiAdapter != null;

  Future<void> _loadAnsiGroups() async {
    final scope = widget.session.ansiShortcutScope();
    final loadedGroups = await ClientPreferences.instance.loadAnsiGroups(
      scope,
      fallback: _defaultAnsiGroups,
    );
    final builtInLists = <AnsiCommandGroup>[];
    final filters = await ClientPreferences.instance.loadAnsiFilters(scope);
    final lists = <AnsiCommandGroup>[];
    final warnings = <String>{};
    for (final (id, asset, title) in [
      if (widget.session.allowsXianlvTools) ...[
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
      if (_ansiRulesImported &&
          loadedGroups.isNotEmpty &&
          loadedGroups.every((g) => g.id == null) &&
          loadedGroups.length + lists.length < 64) {
        lists.add(builtIn);
      }
    }
    final groups = _ansiRulesImported || _isFantatopia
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
    if (!mounted || scope != widget.session.ansiShortcutScope()) return;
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
      ],
      scrollKey: PageStorageKey(
        'ansi-commands-${widget.session.ansiShortcutScope()}-$index',
      ),
      edit: () => _editAnsiGroups(groupIndex: index),
      send: _sendCommand,
      emptyLabel: active == null ? '添加分类和指令' : '长按分类或点击＋，自定义本类指令',
    );
  }

  Future<void> _editAnsiGroups({int? groupIndex}) async {
    final scope = widget.session.ansiShortcutScope();
    final selectedIndex = groupIndex ?? ansiGroupIndex;
    await _loadAnsiGroups();
    if (!mounted || scope != widget.session.ansiShortcutScope()) return;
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
        profile: widget.session.ansiProfile.name,
        adapter: widget.session.ansiAdapter,
        selected: selectedIndex,
        save: (groups, adapterSource) async {
          if (scope != widget.session.ansiShortcutScope())
            throw const FormatException('区服已改变，请重新打开编辑器');
          if (adapterSource == null) {
            await ClientPreferences.instance.saveAnsiGroups(scope, groups);
          } else {
            await widget.session.installAnsiAdapter(
              adapterSource,
              groups: groups,
            );
          }
          if (mounted && scope == widget.session.ansiShortcutScope()) {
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
