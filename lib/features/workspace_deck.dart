// [INPUT]: 会话下发按钮、端点分类、本机快捷槽位和共享指令格。
// [OUTPUT]: 按当前协议生成的指令手册、自定双排和原位单槽编辑。
// [POS]: 复用服务端指令格。单击执行，空槽或长按进入编辑。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceDeck on _WorkspaceState {
  static const _customGroup = 'custom';

  bool get _showingCustom => commandOpen && portraitGroup == _customGroup;

  void _showCustom() => _refresh(() {
    final opening = !_showingCustom;
    if (opening) {
      widget.session.closePanel();
      localPanel = null;
      subPanel = null;
    }
    commandOpen = opening;
    portraitGroup = opening ? _customGroup : null;
    editingCustomShortcut = null;
  });

  (String, String) _shortcutAt(int index) =>
      index < customShortcuts.length ? customShortcuts[index] : ('', '');

  Widget _customCommandGrid(double height, {required bool portrait}) {
    if (editingCustomShortcut case final index?) {
      return _ShortcutSlotEditor(
        key: ValueKey(index),
        height: height,
        shortcut: _shortcutAt(index),
        close: () => _refresh(() => editingCustomShortcut = null),
        save: (shortcut) async {
          final values = [
            for (var i = 0; i < customShortcutLimit; i++)
              i == index ? shortcut : _shortcutAt(i),
          ];
          await ClientPreferences.instance.saveCustomShortcuts(
            values,
            scope: widget.session.ansiShortcutScope(),
          );
          if (!mounted) return;
          _refresh(() {
            customShortcuts = values;
            if (editingCustomShortcut == index) editingCustomShortcut = null;
          });
        },
      );
    }
    return _commandRows(
      (index) {
        final (label, command) = _shortcutAt(index);
        void edit() {
          Tooltip.dismissAllToolTips();
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => Tooltip.dismissAllToolTips(),
          );
          _refresh(() => editingCustomShortcut = index);
        }

        return Tooltip(
          message: command.isEmpty ? '添加指令 ${index + 1}' : '$label · 长按或右键编辑',
          child: _portraitTile(
            command.isEmpty ? '+' : _dockLabel(label),
            command.isEmpty
                ? edit
                : () => _sendCommand(command, keepCommandGrid: true),
            height: height,
            edit: command.isEmpty ? null : edit,
          ),
        );
      },
      height: height,
      side: portrait
          ? (row) => row == 0
                ? _portraitTile('关闭', _closeRoomControls, height: height)
                : const SizedBox.shrink()
          : null,
    );
  }

  void _openCommandDeck() {
    var query = '';
    _refresh(() {
      subPanel = null;
      localPanel = (
        title: '江湖指令',
        width: 640.0,
        form: false,
        content: () => StatefulBuilder(
          builder: (_, refresh) =>
              _commandDeck(query, (value) => refresh(() => query = value)),
        ),
      );
    });
  }

  Widget _commandDeck(String query, ValueChanged<String> onSearch) {
    final filter = query.trim().toLowerCase();
    final session = widget.session;
    Iterable<GameAction> local(List<(String, String)> buttons) sync* {
      for (final (label, order) in buttons) {
        if (order.isNotEmpty) {
          yield GameAction(key: order, label: label, command: order);
        }
      }
    }

    return LayoutBuilder(
      builder: (context, box) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: '查找指令',
                    prefixIcon: Icon(Icons.search, size: 19),
                  ),
                  onChanged: onSearch,
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _editCustomShortcuts,
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('自定'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (session.isAnsi)
            for (final group in ansiGroups.where((group) => !group.listOnly))
              _deckGroup(
                group.name,
                Icons.bolt_outlined,
                local(group.commands),
                filter,
                box.maxWidth,
              ),
          if (session.shortcuts.isNotEmpty)
            _deckGroup(
              '区服指令',
              Icons.dns_outlined,
              session.shortcuts,
              filter,
              box.maxWidth,
              server: true,
            ),
          if (customShortcuts.isNotEmpty)
            _deckGroup(
              '自定义',
              Icons.bolt_outlined,
              local(customShortcuts),
              filter,
              box.maxWidth,
            ),
          _deckGroup(
            '设置',
            Icons.settings_outlined,
            local(const [('机枢', '_settings'), ('状态小窗', '_mini')]),
            filter,
            box.maxWidth,
          ),
        ],
      ),
    );
  }

  Widget _deckGroup(
    String title,
    IconData icon,
    Iterable<GameAction> entries,
    String filter,
    double availableWidth, {
    bool server = false,
  }) {
    final actions = entries.where(
      (item) => item.command.isNotEmpty || item.menu.isNotEmpty,
    );
    final items = <(String, GameAction)>[];
    for (final action in actions) {
      final label = visibleText(action.label).replaceAll('\n', '').trim();
      if (label.isEmpty) continue;
      if (filter.isEmpty ||
          label.toLowerCase().contains(filter) ||
          action.command.toLowerCase().contains(filter)) {
        items.add((label, action));
      }
    }
    if (items.isEmpty) return const SizedBox.shrink();
    final columns = (availableWidth ~/ 124).clamp(2, 6);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeading(title, icon),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final (label, action) in items)
                SizedBox(
                  width: (availableWidth - 32 - 7 * (columns - 1)) / columns,
                  child: _deckButton(label, action, server: server),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _deckButton(String label, GameAction action, {required bool server}) =>
      OutlinedButton(
        onPressed: () {
          if (!server) {
            _closeLocal();
            _sendCommand(action.command);
            return;
          }
          final session = widget.session;
          if (!session.shortcuts.contains(action)) {
            _commandRejected('菜单已更新，请重新选择。');
            return;
          }
          final panel = localPanel;
          _selectGroup(action);
          if (identical(panel, localPanel)) _closeLocal();
        },
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(38),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          foregroundColor: Jianghu.ink(context),
          backgroundColor: Jianghu.raised(context),
          side: BorderSide(color: Jianghu.line(context)),
          shape: const RoundedRectangleBorder(),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  Future<void> _editCustomShortcuts() async {
    final fields = List.generate(customShortcutLimit, (index) {
      final previous = _shortcutAt(index);
      return (
        label: TextEditingController(text: previous.$1),
        command: TextEditingController(text: previous.$2),
      );
    });
    try {
      _open(
        '自定快捷行事',
        _ShortcutEditor(
          fields: fields,
          save: (values) async {
            await ClientPreferences.instance.saveCustomShortcuts(
              values,
              scope: widget.session.ansiShortcutScope(),
            );
            if (mounted) {
              _refresh(() {
                customShortcuts = values;
                localPanel = null;
              });
            }
          },
        ),
      );
    } finally {
      // 编辑器负责在关闭页面后释放输入控制器。
    }
  }
}

class _ShortcutSlotEditor extends StatefulWidget {
  const _ShortcutSlotEditor({
    super.key,
    required this.height,
    required this.shortcut,
    required this.close,
    required this.save,
  });
  final double height;
  final (String, String) shortcut;
  final VoidCallback close;
  final Future<void> Function((String, String)) save;

  @override
  State<_ShortcutSlotEditor> createState() => _ShortcutSlotEditorState();
}

class _ShortcutSlotEditorState extends State<_ShortcutSlotEditor> {
  late final original = widget.shortcut.$2.isEmpty
      ? ''
      : '${widget.shortcut.$1},${widget.shortcut.$2}';
  late final field = TextEditingController(text: original);
  String? error;
  bool saving = false;

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  Future<void> submit({bool clear = false}) async {
    if (saving) return;
    final input = field.text.trim();
    final comma = input.indexOf(RegExp('[,，]'));
    if (!clear && (input.isEmpty || (input != original && comma < 0))) {
      setState(() => error = '请填写名称,指令');
      return;
    }
    final shortcut = clear
        ? ('', '')
        : input == original
        ? widget.shortcut
        : (input.substring(0, comma).trim(), input.substring(comma + 1).trim());
    if (!clear && !isCustomShortcutValid(shortcut.$1, shortcut.$2)) {
      setState(() => error = '名称 ≤24 字，指令 ≤240 字且为单行');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save(shortcut);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = '保存失败，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    spacing: 3,
    children: [
      SizedBox(
        height: widget.height,
        child: TextField(
          controller: field,
          autofocus: true,
          enabled: !saving,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => submit(),
          onChanged: (_) {
            if (error != null) setState(() => error = null);
          },
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            hintText: '名称,指令',
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8),
          ),
        ),
      ),
      SizedBox(
        height: widget.height,
        child: Row(
          spacing: 4,
          children: [
            if (error case final message?)
              Expanded(
                child: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              )
            else
              const Spacer(),
            if (widget.shortcut.$2.isNotEmpty)
              _button('清空', () => submit(clear: true)),
            _button('取消', widget.close),
            _button('保存', submit),
          ],
        ),
      ),
    ],
  );

  Widget _button(String label, VoidCallback action) => TextButton(
    onPressed: saving ? null : action,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: const Size(34, 0),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    child: Text(label),
  );
}

class _ShortcutEditor extends StatefulWidget {
  const _ShortcutEditor({required this.fields, required this.save});
  final List<({TextEditingController label, TextEditingController command})>
  fields;
  final Future<void> Function(List<(String, String)>) save;

  @override
  State<_ShortcutEditor> createState() => _ShortcutEditorState();
}

class _ShortcutEditorState extends State<_ShortcutEditor> {
  String? error;
  bool saving = false;

  @override
  void dispose() {
    for (final field in widget.fields) {
      field.label.dispose();
      field.command.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    final values = <(String, String)>[];
    for (final field in widget.fields) {
      final label = field.label.text.trim();
      final command = field.command.text.trim();
      if ((label.isNotEmpty || command.isNotEmpty) &&
          !isCustomShortcutValid(label, command)) {
        setState(() => error = '每项须同时填写名称和单行指令');
        return;
      }
      values.add((label, command));
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save(values);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = '保存失败，请检查本机配置后重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ListView.separated(
          padding: const EdgeInsets.all(14),
          itemCount: widget.fields.length,
          separatorBuilder: (_, _) => const SizedBox(height: 7),
          itemBuilder: (context, index) => Row(
            children: [
              SizedBox(width: 24, child: Text('${index + 1}.')),
              Expanded(
                child: TextField(
                  controller: widget.fields[index].label,
                  maxLength: 24,
                  decoration: const InputDecoration(
                    labelText: '名称',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: widget.fields[index].command,
                  maxLength: 240,
                  decoration: const InputDecoration(
                    labelText: '单行指令',
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              error ?? '最多十项，留空可隐藏。',
              style: TextStyle(
                color: error == null
                    ? Jianghu.muted(context)
                    : Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: saving ? null : save,
              icon: saving
                  ? const SizedBox.square(
                      dimension: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(saving ? '正在保存' : '保存快捷行事'),
            ),
          ],
        ),
      ),
    ],
  );
}
