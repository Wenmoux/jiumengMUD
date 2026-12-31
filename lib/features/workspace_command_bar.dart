// [INPUT]: 工作台提供的分类、指令槽、操作回调和可用视口。
// [OUTPUT]: 横竖屏等宽分类栏、固定功能键和两行五列指令格。
// [POS]: 分类横向滚动，指令纵向滚动。方向区与指令区共享高度。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _DockCategory {
  const _DockCategory({
    required this.key,
    required this.label,
    required this.select,
    required this.active,
    this.edit,
  });

  final String key, label;
  final VoidCallback select;
  final VoidCallback? edit;
  final bool active;
}

class _CommandSlots {
  const _CommandSlots(
    this.items, {
    this.extra,
    this.scrollKey,
    this.edit,
    this.send,
    this.emptyLabel,
  });

  final List<GameAction?> items;
  final GameAction? extra;
  final Key? scrollKey;
  final VoidCallback? edit;
  final ValueChanged<String>? send;
  final String? emptyLabel;
}

extension _WorkspaceCommandBar on _WorkspaceState {
  static const _gap = 3.0;
  static const _minimumSlotWidth = 34.0;
  static const _columns = customShortcutLimit ~/ 2;

  Widget _categoryBar({
    required double height,
    required List<Widget> categories,
    required List<Widget> trailing,
    Widget? leading,
    Key? scrollKey,
  }) {
    final edit = _editCategories;
    final fixed = [
      if (edit != null)
        IconButton(
          key: const ValueKey('ansi-edit-groups'),
          tooltip: '自定义分类与指令',
          padding: EdgeInsets.zero,
          onPressed: edit,
          icon: const Icon(Icons.add, size: 17),
        ),
      ...trailing,
    ];
    final fixedCount = fixed.length + (leading == null ? 0 : 1);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, box) {
          // 底栏的槽位基准与协议无关：横屏六格，竖屏八格。
          // ANSI 分类数量较少时也保留空槽，避免自定义按钮被拉宽，
          // 分类数量变多时只滚动中段，不重新分配按钮宽度。
          final baselineSlots = leading == null ? 6 : 8;
          final slotCount = math.max(baselineSlots, fixedCount);
          final width = math.max(
            _minimumSlotWidth,
            (box.maxWidth + _gap) / slotCount - _gap,
          );
          Widget slot(Widget child) =>
              SizedBox(width: width, height: height, child: child);
          return Row(
            spacing: _gap,
            children: [
              if (leading != null) slot(leading),
              if (categories.isNotEmpty)
                Expanded(
                  child: SingleChildScrollView(
                    key: scrollKey,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: _gap,
                      children: categories.map(slot).toList(),
                    ),
                  ),
                ),
              ...fixed.map(slot),
            ],
          );
        },
      ),
    );
  }

  Widget _roomCommandGrid(
    double height, {
    required bool portrait,
    double scale = 0.661,
  }) {
    if (_showingCustom) return _customCommandGrid(height, portrait: portrait);
    final slots = _commandSlots;
    final extra = slots.extra;
    final fontSize = portrait ? (14.8 * scale).clamp(9.2, 10.6) : 12.0;
    // ZJ 在右侧保留一个功能槽位；ANSI 没有服务端 b11 时也保留同宽空槽，
    // 让两种协议的底栏指令格保持同样的单格宽度。
    final reserveSide = portrait || widget.session.isAnsi || extra != null;
    return _commandRows(
      (index) {
        final action = slots.items.elementAtOrNull(index);
        if (action == null) return _emptySlotCell(height);
        return _portraitAction(
          action,
          height: height,
          fontSize: fontSize,
          send: slots.send,
          edit: slots.edit,
          dock: true,
        );
      },
      height: height,
      count: slots.items.length,
      scrollKey: slots.scrollKey,
      emptyLabel: slots.emptyLabel,
      side: reserveSide
          ? (row) => switch ((portrait, row, extra)) {
              (true, 0, _) => _portraitTile(
                '关闭',
                _closeRoomControls,
                height: height,
                fontSize: fontSize,
              ),
              (false, 0, final action?) || (true, 1, final action?) =>
                _portraitAction(action, height: height, fontSize: fontSize),
              (true, 1, null) => _portraitTile(
                '自定',
                _showCustom,
                height: height,
                fontSize: fontSize,
              ),
              _ => SizedBox(height: height),
            }
          : null,
    );
  }

  Widget _commandRows(
    Widget Function(int) cell, {
    required double height,
    int count = customShortcutLimit,
    Key? scrollKey,
    String? emptyLabel,
    Widget Function(int)? side,
  }) {
    return SizedBox(
      key: const ValueKey('two-row-command-grid'),
      height: height * 2 + _gap,
      child: Row(
        spacing: _gap,
        children: [
          Expanded(
            flex: _columns,
            child: count == 0 && emptyLabel != null
                ? Center(child: _Hint(emptyLabel))
                : GridView.builder(
                    key: scrollKey,
                    primary: false,
                    padding: EdgeInsets.zero,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: _columns,
                      mainAxisExtent: height,
                      crossAxisSpacing: _gap,
                      mainAxisSpacing: _gap,
                    ),
                    itemCount: math.max(customShortcutLimit, count),
                    itemBuilder: (context, index) => cell(index),
                  ),
          ),
          if (side != null)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: _gap,
                children: [side(0), side(1)],
              ),
            ),
        ],
      ),
    );
  }
}
