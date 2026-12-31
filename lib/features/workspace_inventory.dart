// [INPUT]: 行囊快照、物品分类、摘要、筛选开关及可选服务端查看回调。
// [OUTPUT]: 分类侧栏、物品详情、可换行物品格、快照刷新重置和确认表单。
// [POS]: 共用左侧分类栏、物品网格和分页栏。正文跨键盘尺寸保留焦点。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

typedef _SubmitOrders = bool Function(List<String>);

// 行囊只使用这一套呈现契约。协议只负责提供数据，不参与布局计算。
// ZJ and ANSI use the same desktop inventory contract. The category rail is
// intentionally fixed so the item grid starts at the same x coordinate in
// both protocol paths.
const _inventoryDesktopSidebarWidth = 160.0;
const _inventoryCellMinWidth = 104.0;
const _inventoryCardMinHeight = 54.0;

class _InventoryView extends StatefulWidget {
  const _InventoryView({
    super.key,
    required this.items,
    required this.submit,
    required this.openMenu,
    this.summary = '',
    this.showCategoryNavigation = true,
    this.inspect,
    this.categoryActions = const {},
    this.footerActions = const [],
  });
  final List<InventoryItem> items;
  final _SubmitOrders submit;
  final void Function(GameAction) openMenu;
  final String summary;
  final bool showCategoryNavigation;
  final void Function(InventoryItem)? inspect;
  final Map<String, GameAction> categoryActions;
  final List<GameAction> footerActions;
  @override
  State<_InventoryView> createState() => _InventoryViewState();
}

class _InventoryViewState extends State<_InventoryView> {
  final search = TextEditingController();
  InventoryItem? selected;
  GameAction? quantityAction;
  String? category;
  String query = '';
  bool searchOpen = false;

  @override
  void didUpdateWidget(covariant _InventoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items)) {
      selected = null;
      quantityAction = null;
      if (!widget.items.any((item) => item.category == category)) {
        category = null;
      }
    }
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  bool _openContainer(InventoryItem item) {
    final action = item.actions
        .where((candidate) => visibleText(candidate.label).trim() == '打开容器')
        .firstOrNull;
    final command = action == null
        ? AnsiItems.containerCommand('look ${item.id}')
        : action.command.isNotEmpty
        ? action.command
        : action.operation?.parameters.isEmpty == true
        ? action.operation!.commandTemplate
        : '';
    if (command == null || command.isEmpty) return false;
    return widget.submit([command]);
  }

  @override
  Widget build(BuildContext context) {
    final item = selected;
    final action = quantityAction;
    if (item != null && action != null) {
      return _ConfirmView(
        prompt: GameConfirmation(
          '${visibleText(action.label)} · ${visibleText(item.name)}',
          [action.command],
          '',
          true,
          '1',
        ),
        maximum: item.count,
        submit: widget.submit,
        cancel: () => setState(() => quantityAction = null),
      );
    }
    if (item != null) {
      final storageItem = RegExp(r'^[qum]:\d+$').hasMatch(item.id);
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.arrow_back),
              label: const Text('返回行囊'),
              onPressed: () => setState(() => selected = null),
            ),
          ),
          Text(
            visibleText(item.name),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (storageItem)
            Text('编号 ${item.id.substring(item.id.indexOf(':') + 1)}')
          else if (item.id.isNotEmpty)
            Text(item.id),
          if (item.count != null) Text('持有 ${item.count} 件'),
          if (item.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text.rich(
                gameTextSpan(item.description, Theme.of(context).brightness),
              ),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final act in item.actions)
                OutlinedButton(
                  onPressed: () {
                    if (act.menu.isNotEmpty) {
                      widget.openMenu(act);
                    } else if (act.command.contains(r'$N')) {
                      setState(() => quantityAction = act);
                    } else {
                      final command = act.command.isNotEmpty
                          ? act.command
                          : act.operation?.parameters.isEmpty == true
                          ? act.operation!.commandTemplate
                          : '';
                      if (command.isNotEmpty) widget.submit([command]);
                    }
                  },
                  child: Text(visibleText(act.label)),
                ),
            ],
          ),
        ],
      );
    }
    final allAction = widget.categoryActions.entries
        .where((entry) => visibleText(entry.key).trim() == '全部')
        .map((entry) => entry.value)
        .firstOrNull;
    final categories =
        <String?>[
          null,
          for (final value in widget.categoryActions.keys)
            if (visibleText(value).trim() != '全部') value,
          for (final item in widget.items)
            if (item.category.trim().isNotEmpty &&
                visibleText(item.category).trim() != '全部')
              item.category,
        ].fold(<String?>[], (result, value) {
          if (!result.contains(value)) result.add(value);
          return result;
        });
    final needle = query.trim().toLowerCase();
    final filtered = widget.items
        .where(
          (item) =>
              (category == null ||
                  widget.categoryActions.isNotEmpty ||
                  item.category == category) &&
              '${visibleText(item.name)} ${item.id}'.toLowerCase().contains(
                needle,
              ),
        )
        .toList();
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide = bounds.maxWidth >= 520;
        final compact = bounds.maxWidth < 400;
        final currency = <String, String>{};
        final summaryLines = <String>[];
        for (final line
            in widget.summary.replaceAll(r'$br#', '\n').split('\n')) {
          final fields = _PanelBalance.readLine(line);
          if (fields.isEmpty) {
            if (line.trim().isNotEmpty) summaryLines.add(line);
          } else {
            currency.addAll(fields);
          }
        }
        // ZJ 行囊始终保留左侧分类栏，即使服务端只返回“其他”或没有分类。
        // 这样 ANSI、ZJ 和结构化行囊不会因数据字段不同而产生两套布局。
        final showCategories = widget.showCategoryNavigation;
        // ZJ 行囊的分类栏保持固定窄栏，主区按四列排布；窄屏再按视口收缩。
        final sideWidth = wide
            ? _inventoryDesktopSidebarWidth
            : (bounds.maxWidth * .18).clamp(54.0, 68.0);
        final sideBySide = showCategories && bounds.maxWidth >= 220;
        final sidebar = SizedBox(
          width: sideBySide ? sideWidth : null,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Jianghu.raised(context),
              border: Border(
                right: sideBySide
                    ? BorderSide(color: Jianghu.line(context))
                    : BorderSide.none,
              ),
            ),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.all(compact ? 3 : 6),
                    scrollDirection: sideBySide
                        ? Axis.vertical
                        : Axis.horizontal,
                    children: [
                      if (sideWidth >= 104)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(4, 2, 4, 8),
                          child: _PanelCaption('背包分类'),
                        ),
                      for (final c in categories)
                        Padding(
                          padding: EdgeInsets.only(
                            bottom: compact ? 2.5 : 4,
                            right: sideBySide ? 0 : 4,
                          ),
                          child: SizedBox(
                            height: compact ? 26 : 32,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.symmetric(
                                  horizontal: compact ? 4 : 8,
                                  vertical: 2,
                                ),
                                alignment: sideBySide
                                    ? Alignment.centerLeft
                                    : Alignment.center,
                                foregroundColor: c == category
                                    ? Jianghu.gold(context)
                                    : Jianghu.ink(context),
                                backgroundColor: c == category
                                    ? Theme.of(context)
                                          .colorScheme
                                          .secondaryContainer
                                    : Jianghu.tile(context)
                                          .withValues(alpha: .7),
                                side: BorderSide(
                                  color: c == category
                                      ? Jianghu.gold(context)
                                            .withValues(alpha: .78)
                                      : Jianghu.line(context)
                                            .withValues(alpha: .72),
                                ),
                                shape: const RoundedRectangleBorder(
                                  borderRadius: BorderRadius.all(
                                    Radius.circular(5),
                                  ),
                                ),
                              ),
                              onPressed: () {
                                final action = c == null
                                    ? allAction
                                    : widget.categoryActions[c];
                                if (action != null) {
                                  widget.submit([action.command]);
                                } else {
                                  setState(() => category = c);
                                }
                              },
                              child: Text(
                                c == null ? '全部' : visibleText(c),
                                maxLines: 2,
                                overflow: TextOverflow.clip,
                                style: TextStyle(
                                  fontSize: compact ? 10.5 : 12.0,
                                  height: 1.12,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (sideBySide)
                  SizedBox(
                    height: 32,
                    child: IconButton(
                      tooltip: searchOpen ? '收起查找' : '查找本页物品',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        searchOpen ? Icons.close : Icons.search,
                        size: 17,
                      ),
                      onPressed: () => setState(() {
                        searchOpen = !searchOpen;
                        if (!searchOpen) {
                          query = '';
                          search.clear();
                        }
                      }),
                    ),
                  ),
              ],
            ),
          ),
        );
        final main = Column(
          children: [
            if (currency.isNotEmpty) _PanelBalance(currency),
            if (summaryLines.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (bounds.maxHeight * .24).clamp(82.0, 150.0),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 5),
                  child: GameRichText(
                    summaryLines.join('\n'),
                    ansiOnly: true,
                    style: TextStyle(
                      fontSize: compact ? 11.5 : 12.5,
                      height: 1.28,
                    ),
                  ),
                ),
              ),
            if (searchOpen)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 6 : 10,
                  5,
                  compact ? 6 : 10,
                  5,
                ),
                child: TextField(
                  controller: search,
                  autofocus: true,
                  onChanged: (text) => setState(() => query = text),
                  decoration: const InputDecoration(
                    hintText: '查找本页物品',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 6 : 10,
                5,
                compact ? 6 : 10,
                5,
              ),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '${filtered.length} 件',
                  style: TextStyle(
                    color: Jianghu.muted(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(widget.items.isEmpty ? '行囊为空' : '没有符合条件的物品'),
                    )
                  : LayoutBuilder(
                      builder: (context, gridBox) {
                        final spacing = compact ? 4.0 : 6.0;
                        final inset = compact ? 8.0 : 12.0;
                        final available = gridBox.maxWidth - inset;
                        final columns = available < 160
                            ? 1
                            : ((available + spacing) /
                                      (_inventoryCellMinWidth + spacing))
                                  .floor()
                                  .clamp(2, 4);
                        final width =
                            (available - spacing * (columns - 1)) / columns;
                        return SingleChildScrollView(
                          key: const PageStorageKey('inventory-list'),
                          padding: EdgeInsets.all(compact ? 4 : 6),
                          child: Wrap(
                            spacing: spacing,
                            runSpacing: spacing,
                            children: [
                              for (final entry in filtered)
                                SizedBox(
                                  width: width,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minHeight: compact
                                          ? 44
                                          : _inventoryCardMinHeight,
                                    ),
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        alignment: Alignment.centerLeft,
                                        foregroundColor: Jianghu.ink(context),
                                        backgroundColor: Jianghu.tile(context),
                                        side: BorderSide(
                                          color: Jianghu.line(context),
                                        ),
                                        shape: const RoundedRectangleBorder(
                                          borderRadius: BorderRadius.all(
                                            Radius.circular(5),
                                          ),
                                        ),
                                        padding: EdgeInsets.fromLTRB(
                                          compact ? 6 : 8,
                                          6,
                                          compact ? 6 : 8,
                                          6,
                                        ),
                                        minimumSize: Size(
                                          0,
                                          compact
                                              ? 44
                                              : _inventoryCardMinHeight,
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () {
                                        // A storage item is an entry point, not
                                        // a normal item detail. Open it with
                                        // the same inventory panel used by ZJ.
                                        if (_openContainer(entry)) {
                                          return;
                                        }
                                        if (widget.inspect
                                            case final inspect?) {
                                          inspect(entry);
                                        } else {
                                          setState(() => selected = entry);
                                        }
                                      },
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 1,
                                            ),
                                            child: Icon(
                                              Icons.inventory_2_outlined,
                                              size: compact ? 14 : 16,
                                              color: Jianghu.muted(context),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              visibleText(entry.name),
                                              softWrap: true,
                                              style: TextStyle(
                                                fontSize: compact ? 11.0 : 12.0,
                                                height: 1.18,
                                              ),
                                            ),
                                          ),
                                          if (entry.count != null) ...[
                                            const SizedBox(width: 4),
                                            Text(
                                              '×${entry.count}',
                                              style: TextStyle(
                                                fontSize: compact ? 10.0 : 11,
                                                color: Jianghu.gold(context),
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
        final content = !showCategories
            ? main
            : sideBySide
            ? Row(
                children: [
                  sidebar,
                  Expanded(child: main),
                ],
              )
            : Column(
                children: [
                  SizedBox(height: 52, child: sidebar),
                  Expanded(child: main),
                ],
              );
        if (widget.footerActions.isEmpty) return content;
        return Column(
          children: [
            Expanded(child: content),
            _PaperPager(widget.footerActions, widget.submit),
          ],
        );
      },
    );
  }
}

class _ServerBag extends StatelessWidget {
  const _ServerBag(this.events, this.submit, {required this.openMenu});
  final List<GameEvent> events;
  final _SubmitOrders submit;
  final void Function(GameAction) openMenu;

  @override
  Widget build(BuildContext context) {
    final groups = events
        .where((e) => e.panelPart == PanelPart.inventoryCategories)
        .expand((e) => e.actions)
        .toList();
    final itemFrames = events
        .where((e) => e.panelPart == PanelPart.secondaryActions)
        .toList();
    final items = <InventoryItem>[], pagingActions = <GameAction>[];
    for (final action in itemFrames.expand((frame) => frame.actions)) {
      final label = visibleText(action.label);
      if (action.command.startsWith('inventory -list ') &&
          const {'上一页', '下一页'}.contains(label.trim())) {
        pagingActions.add(action);
      } else {
        items.add(InventoryItem(label, action.command, '', '', null, [action]));
      }
    }
    final bodyText = events
        .where((event) => event.panelPart == PanelPart.body)
        .map((event) => event.text.trim())
        .where((text) => text.isNotEmpty)
        .join('\n');
    return _InventoryView(
      key: ValueKey(itemFrames.lastOrNull),
      items: items,
      summary: bodyText,
      submit: submit,
      openMenu: openMenu,
      inspect: (item) {
        final action = item.actions.firstOrNull;
        final command = action?.command.isNotEmpty == true
            ? action!.command
            : action?.operation?.parameters.isEmpty == true
            ? action!.operation!.commandTemplate
            : '';
        if (command.isNotEmpty) submit([command]);
      },
      showCategoryNavigation: groups.isNotEmpty,
      categoryActions: {
        for (final action in groups) visibleText(action.label): action,
      },
      footerActions: pagingActions,
    );
  }
}

class _ConfirmView extends StatefulWidget {
  factory _ConfirmView.server(GameSession session, GameEvent panel) =>
      _ConfirmView(
        key: ObjectKey(panel.confirmation),
        prompt: panel.confirmation!,
        submit: (orders) => session.submitPanel(panel, orders),
        cancel: session.dismissPanel,
      );
  const _ConfirmView({
    super.key,
    required this.prompt,
    required this.submit,
    required this.cancel,
    this.maximum,
  });
  final GameConfirmation prompt;
  final _SubmitOrders submit;
  final VoidCallback cancel;
  final int? maximum;
  @override
  State<_ConfirmView> createState() => _ConfirmViewState();
}

class _ConfirmViewState extends State<_ConfirmView> {
  late String value = widget.prompt.initial;
  String? error;
  void confirm() {
    final p = widget.prompt;
    if (p.quantity &&
        (!RegExp(r'^[1-9]\d*$').hasMatch(value) ||
            int.tryParse(value) == null ||
            (widget.maximum != null && int.parse(value) > widget.maximum!))) {
      setState(
        () => error = widget.maximum == null
            ? '请输入大于零的整数'
            : '请输入 1 至 ${widget.maximum} 的整数',
      );
      return;
    }
    if (!widget.submit([
      for (final order in p.orders) order.replaceAll(r'$N', value),
    ])) {
      setState(() => error = '指令未发送，请检查连接');
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      Text.rich(
        gameTextSpan(widget.prompt.prompt, Theme.of(context).brightness),
      ),
      if (widget.prompt.quantity)
        TextFormField(
          initialValue: value,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: '数量', errorText: error),
          onChanged: (v) => value = v,
          onFieldSubmitted: (_) => confirm(),
        )
      else if (error != null)
        Semantics(liveRegion: true, child: Text(error!)),
      Wrap(
        spacing: 8,
        alignment: WrapAlignment.end,
        children: [
          TextButton(onPressed: widget.cancel, child: const Text('取消')),
          FilledButton(
            onPressed: widget.prompt.orders.isEmpty ? null : confirm,
            child: const Text('确认'),
          ),
        ],
      ),
    ],
  );
}
