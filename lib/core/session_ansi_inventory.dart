// [INPUT]: 背包指令、装备操作、服务端 AMP 标识与请求代次。
// [OUTPUT]: 文字行囊直接显示回执，结构行囊在单次回读时传递原选择操作。
// [POS]: ANSI 查询适配；装备操作接收新快照，再复用行囊弹窗。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAnsiInventory on GameSession {
  bool _isAnsiEquipmentChange(String order) =>
      matchAnsiAdapter(order)?.rule.hasEffect('equipment-change') == true;

  bool _beginAnsiEquipmentChange(String order, {required bool background}) {
    final state = _ansiRefresh;
    final root = state.catalogRootRequest;
    final equipmentChange =
        !background &&
        state.ampCatalog &&
        _isAnsiEquipmentChange(order) &&
        ansiPanelType(root?.query ?? '') == AnsiPanelType.inventory;
    state.waitingEquipmentChange = equipmentChange;
    if (!equipmentChange) return false;
    state.ampInventoryQuery = true;
    state.inventoryFallback = ansiInventoryCommand();
    state.ampDrain = false;
    state.inventory.begin();
    return true;
  }

  bool _refreshEmptyAnsiEquipmentReceipt() {
    final state = _ansiRefresh;
    final root = state.catalogRootRequest;
    if (!state.waitingEquipmentChange ||
        root == null ||
        !catalogLedger.current(root) ||
        root.result != CatalogResult.complete) {
      return false;
    }
    state.waitingEquipmentChange = false;
    state.ampInventoryQuery = false;
    state.ampDrain = false;
    state.inventory.waiting = false;
    state.inventory.clear();
    state.equipmentReceiptTimer?.cancel();
    state.equipmentReceiptTimer = null;
    return requestAnsiPanel(
      ansiInventoryCommand(),
      title: '行囊',
      textInventory: true,
    );
  }

  bool _completeAnsiEquipmentUpdate(List<GameEvent>? events) {
    final state = _ansiRefresh;
    if (!state.waitingEquipmentChange) return false;
    if (events == null || events.isEmpty) return false;
    state.waitingEquipmentChange = false;
    ansiPanels.waiting = false;
    state.recoveringQuery = false;
    state.panelTimeout?.cancel();
    state.equipmentReceiptTimer?.cancel();
    state.equipmentReceiptTimer = null;
    state.ampInventoryQuery = true;
    state.ampDrain = false;
    state.inventory.waiting = false;
    ansiPanels.title = '行囊';
    ansiPanels.command = ansiInventoryCommand();
    ansiPanels.literal = false;
    state.ruleMatch = null;
    state.ruleParseRevision = -1;
    state.catalogSubject = null;
    state.catalogActions.clear();
    state.catalogVersions = const {};
    state.catalogRequest = state.catalogRootRequest;
    final root = state.catalogRootRequest!;
    catalogLedger.releaseReceipt(root);
    for (final event in _bindCatalogEvents(events)) {
      _mergePanel(event);
    }
    state.anchor = panel;
    _notify();
    return true;
  }

  void _waitForAnsiEquipmentUpdate() {
    final state = _ansiRefresh;
    if (!state.waitingEquipmentChange) return;
    state.equipmentReceiptTimer?.cancel();
    final generation = _generation;
    final request = state.catalogRequest;
    state.equipmentReceiptTimer = Timer(const Duration(milliseconds: 500), () {
      state.equipmentReceiptTimer = null;
      if (_disposed ||
          generation != _generation ||
          !identical(request, state.catalogRequest) ||
          !state.waitingEquipmentChange) {
        return;
      }
      if (state.inventory.inFrame) {
        _waitForAnsiEquipmentUpdate();
      } else {
        state.ampDrain = false;
        state.inventory.waiting = false;
        final snapshot = state.inventory.snapshot;
        if (snapshot != null) {
          _completeAnsiEquipmentUpdate(snapshot.events);
        } else {
          _refreshEmptyAnsiEquipmentReceipt();
        }
      }
    });
  }

  bool _requestAnsiOperationPanel(String order, {bool manual = false}) {
    if (order.contains(r'$txt#')) {
      _ansiActorInput('操作参数', '请填写指令参数后确认。', '_ansi_panel $order');
      return true;
    }
    if (_ansiRefresh.manualRaw) {
      return _validLine(order) && _writeAnsiCommand(order, manual: true);
    }
    return requestAnsiPanel(
      order,
      manual: manual,
      relatedActions: [
        if (ansiEquipmentInventory ||
            matchAnsiAdapter(order)?.rule.hasEffect('inventory-operation') ==
                true)
          GameAction(
            key: 'back',
            label: '返回行囊',
            command: ansiInventoryCommand(),
          ),
      ],
    );
  }

  bool get ansiEquipmentInventory =>
      isAnsi &&
      _ansiRefresh.ampInventoryQuery &&
      _ansiRefresh.inventory.snapshot != null;

  String _ansiInventoryOrder(
    String order, {
    required bool background,
    bool textOnly = false,
  }) {
    final state = _ansiRefresh;
    final inventoryMatch = matchAnsiAdapter(order);
    final ordinary =
        inventoryMatch?.rule.family == 'inventory' ||
        order.trim() == ansiCommand('inventory');
    final ampCommand = ansiCommand('ampInventory');
    final requestAmpInventory =
        ordinary &&
        ampCommand != null &&
        state.ampAdvertised &&
        !state.ampInventoryUnavailable &&
        !background &&
        !textOnly;
    final equipmentChange = _beginAnsiEquipmentChange(
      order,
      background: background,
    );
    state.ampInventoryQuery =
        equipmentChange ||
        !textOnly && (order == ampCommand || requestAmpInventory);
    // 仅替换过文字命令时才回退，直接请求 AMP 可能只返回武器门类。
    state.inventoryFallback = requestAmpInventory && order != ampCommand
        ? order
        : null;
    if (!state.ampInventoryQuery) return order;
    // Starting a new equipment read takes ownership of the next AMP frame.
    state.ampDrain = false;
    state.inventory.begin();
    return requestAmpInventory ? ampCommand : order;
  }

  List<GameEvent>? _ansiInventoryEvents() {
    final state = _ansiRefresh;
    if (!state.ampInventoryQuery ||
        ansiPanels.waiting && !state.waitingEquipmentChange) {
      return null;
    }
    final snapshot = state.inventory.snapshot;
    if (snapshot != null) {
      state.ampAdvertised = true;
      return snapshot.events;
    }
    final fallback = state.inventoryFallback;
    if (fallback == null) return null;
    final revision = ansiPanels.revision, generation = _generation;
    state.ampInventoryUnavailable = RegExp(
      r'没有这个指令|未知(?:命令|指令)|^什么[？?]|^你要做什么[？?]',
      multiLine: true,
    ).hasMatch(visibleText(ansiPanels.source));
    scheduleMicrotask(() {
      if (!_disposed &&
          canSend &&
          generation == _generation &&
          revision == ansiPanels.revision) {
        final request = state.catalogRequest;
        requestAnsiPanel(
          fallback,
          textInventory: true,
          origin: request?.selection == null ? null : request,
          selection: request?.selection,
        );
      }
    });
    // 回退期间沿用原加载正文，不闪出探测失败文字。
    return const [];
  }
}
