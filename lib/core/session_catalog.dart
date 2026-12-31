// [INPUT]: 服务器目录、本地指令页签、连接及场景代次。
// [OUTPUT]: 绑定选物表单与原始编号，结构化操作回到当前线路发令通道。
// [POS]: GameSession 的目录出口。本地菜单与服务器数据使用同一套对象失效检查。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionCatalog on GameSession {
  void _syncCatalogScope() {
    final state = _ansiRefresh;
    // 移动不撤销当前窗口已绑定的命令。分页与问询仍属于原会话回合。
    final open =
        panel != null &&
        identical(panel, state.anchor) &&
        !state.backgroundSkillQuery &&
        !ansiPanels.paging &&
        ansiPanels.confirmationPrompt == null;
    final bound = state.waitingEquipmentChange
        ? state.catalogRootRequest
        : state.catalogRequest;
    catalogLedger.synchronize(
      '$protocolId:$_generation',
      roomRevision,
      retain: open ? bound : null,
      formVersions: panel?.catalogOperation != null
          ? state.catalogVersions
          : const {},
    );
  }

  bool get _localCommandMenu =>
      ansiListTarget(_ansiRefresh.catalogRootRequest?.query ?? '') != null;

  bool openAnsiCommandTabs(AnsiCommandGroup group) {
    if (!isAnsi || !canSend || group.tabs.isEmpty || group.id == null) {
      notice = '请在已连接的 ANSI 区服打开有编号的本地页签菜单。';
      _notify();
      return false;
    }
    if (ansiPanels.paging ||
        ansiPanels.confirmationPrompt != null ||
        ansiPanels.waiting ||
        ansiEnvironment.waiting ||
        _ansiRefresh.actorProbe?.sent == true ||
        _ansiRefresh.queuedPanel != null) {
      notice = '请先结束当前分页、确认或读取，再打开本地指令菜单。';
      _notify();
      return false;
    }
    _cancelAnsiPanel();
    _syncCatalogScope();
    late final CatalogRequest request;
    try {
      request = catalogLedger.begin(group.entry);
    } on FormatException catch (error) {
      notice = error.message;
      _notify();
      return false;
    }
    _ansiRefresh.catalogRequest = request;
    ansiPanels.title = group.name;
    _rememberCommand(group.entry);
    final events = [
      GameEvent(
        EventKind.panel,
        group.name,
        panelPart: PanelPart.body,
        catalog: CatalogSnapshot(title: group.name, raw: ''),
      ),
      GameEvent(
        EventKind.panel,
        '',
        panelPart: PanelPart.primaryActions,
        actions: [
          for (final (index, tab) in group.tabs.indexed)
            GameAction(
              key: 'section-$index',
              label: tab.name,
              command: '',
              menu: [
                for (final (i, operation) in tab.operations.indexed)
                  GameAction(
                    key: 'local-$index-$i',
                    label: operation.label,
                    command: '',
                    operation: operation,
                  ),
              ],
            ),
        ],
      ),
    ];
    for (final event in _bindCatalogEvents(events)) {
      _mergePanel(event);
    }
    _ansiRefresh.anchor = panel;
    _notify();
    return true;
  }

  List<GameEvent> _bindCatalogEvents(List<GameEvent> events) {
    final request = _ansiRefresh.catalogRequest;
    if (ansiPanels.failure case final reason?) {
      if (request != null) catalogLedger.fail(request, reason);
      return events;
    }
    if (ansiPanels.waiting) return events;
    var snapshot = events
        .map((e) => e.catalog)
        .whereType<CatalogSnapshot>()
        .firstOrNull;
    if (request == null && snapshot == null) return events;
    _syncCatalogScope();
    if (request == null || !catalogLedger.current(request)) {
      return [
        GameEvent(
          EventKind.panel,
          '${snapshot?.title ?? ansiPanels.title}\n${snapshot?.raw ?? ansiPanels.source}\n目录已失效，请重新读取。',
          panelPart: PanelPart.body,
        ),
      ];
    }
    final selection = request.selection;
    final choosing =
        selection is AnsiGive &&
        !ansiPanels.paging &&
        ansiPanels.confirmationPrompt == null &&
        events.isNotEmpty;
    if (request.result == CatalogResult.reading) {
      try {
        if (choosing && (snapshot == null || snapshot.entries.isEmpty)) {
          // 纯文字背包只在选物时提取代号，普通查看仍按原文显示。
          final raw = ansiPanels.source;
          snapshot = CatalogSnapshot(
            title: '背包物品',
            raw: raw,
            entries: AnsiItems.read(raw).items.map((item) => item.entry!),
          );
        }
        catalogLedger.complete(request, snapshot);
      } on FormatException catch (error) {
        final reason = ansiPanels.command == null
            ? error.message
            : '${error.message} 指令已发送，执行结果以服务器原文为准。';
        catalogLedger.fail(request, reason);
        ansiPanels.failure = reason;
        return ansiPanels.snapshot();
      }
    }
    if (choosing) {
      final actor = objects
          .where((o) => o.command == 'look ${selection.recipient}')
          .firstOrNull;
      final name = actor == null
          ? selection.recipient
          : visibleText(actor.label);
      ansiPanels.title = '给予 · $name';
      ansiPanels.navigation = const [];
      _ansiRefresh.catalogActions.clear();
      _ansiRefresh.catalogVersions = catalogLedger.versions(['inventory']);
      return [
        GameEvent(
          EventKind.panel,
          snapshot?.raw ?? ansiPanels.source,
          panelPart: PanelPart.inputTemplate,
          catalogOperation: selection,
          catalog: snapshot,
          catalogRequest: request,
        ),
      ];
    }
    final navigation = ansiPanels.navigation;
    if (snapshot != null && request.rootQuery == request.query) {
      _ansiRefresh.ampCatalog = ansiEquipmentInventory;
      _ansiRefresh.catalogRootRequest = request;
      _ansiRefresh.catalogRootEvents = events;
      _ansiRefresh.catalogRootNavigation = navigation;
    }
    return _projectCatalogEvents(request, events, navigation: navigation);
  }

  List<GameEvent> _projectCatalogEvents(
    CatalogRequest request,
    List<GameEvent> events, {
    required List<GameAction> navigation,
  }) {
    _ansiRefresh.catalogActions.clear();
    final projected = [
      for (final event in events)
        GameEvent(
          event.kind,
          event.text,
          panelPart: event.panelPart,
          columns: event.columns,
          code: event.code,
          objectVitals: event.objectVitals,
          meridians: event.meridians,
          catalogRequest: request,
          catalog: event.catalog,
          catalogOperation: event.catalogOperation,
          presentation: event.presentation,
          confirmation: event.confirmation,
          actions: [
            for (final action in event.actions)
              _bindCatalogAction(request, action),
          ],
          inventory: event.inventory == null
              ? null
              : [
                  for (final item in event.inventory!)
                    InventoryItem(
                      item.name,
                      item.id,
                      item.category,
                      item.description,
                      item.count,
                      [
                        for (final action in item.actions)
                          _bindCatalogAction(
                            request,
                            GameAction(
                              key: action.key,
                              label: action.label,
                              command: action.command,
                              operation: action.operation,
                              entry: item.entry ?? action.entry,
                              menu: action.menu,
                              subtitle: action.subtitle,
                            ),
                          ),
                      ],
                      entry: item.entry,
                    ),
                ],
        ),
    ];
    ansiPanels.navigation = [
      for (final action in navigation) _bindCatalogAction(request, action),
    ];
    return projected;
  }

  GameAction _bindCatalogAction(CatalogRequest request, GameAction action) {
    if (action.command.isEmpty &&
        action.entry == null &&
        action.operation == null &&
        action.menu.isEmpty) {
      return action;
    }
    final index = ++_ansiRefresh.catalogActionSerial;
    _ansiRefresh.catalogActions[index] = action;
    return GameAction(
      key: action.key,
      label: action.label,
      command: '_catalog_action ${request.id} $index',
      subtitle: action.subtitle,
      operation: action.operation,
      entry: action.entry,
      presentation: action.presentation,
      menu: [
        for (final child in action.menu) _bindCatalogAction(request, child),
      ],
    );
  }

  bool _handleCatalogAction(String command) {
    _syncCatalogScope();
    if (command.startsWith('_catalog_back ')) {
      return '${_ansiRefresh.catalogRootRequest?.id}' ==
              command.substring('_catalog_back '.length) &&
          backToCatalog();
    }
    if (command.startsWith('_catalog_refresh ')) {
      final root = _ansiRefresh.catalogRootRequest;
      if (root == null ||
          '${root.id}' != command.substring('_catalog_refresh '.length) ||
          !catalogLedger.current(root) ||
          root.result != CatalogResult.complete) {
        notice = '返回目录已失效，请重新读取。';
        _notify();
        return false;
      }
      final snapshot = catalogLedger.snapshot(root);
      if (ansiListTarget(root.query) != null) return backToCatalog();
      return requestAnsiPanel(
        root.query,
        title: snapshot.title,
        relatedActions: _ansiRefresh.catalogRootNavigation,
      );
    }
    final match = RegExp(r'^_catalog_action ([0-9]+) ([0-9]+)$')
        .firstMatch(command);
    final request = _ansiRefresh.catalogRequest;
    if (match == null ||
        request == null ||
        '${request.id}' != match[1] ||
        !catalogLedger.current(request)) {
      notice = '连接或目录已更新，请从当前窗口重新选择。';
      _notify();
      return false;
    }
    final action = _ansiRefresh.catalogActions[int.tryParse(match[2]!)];
    if (action == null) {
      notice = '目录操作不存在，请重新读取名册。';
      _notify();
      return false;
    }
    _ansiRefresh.catalogFormEpoch++;
    if (action.menu.isNotEmpty) {
      _ansiRefresh.catalogActions.clear();
      showAnsiPanel(
        action.label,
        [
          for (final child in action.menu) _bindCatalogAction(request, child),
          GameAction(
            key: 'back',
            label: '返回全部',
            command:
                '_catalog_back ${_ansiRefresh.catalogRootRequest?.id ?? request.id}',
          ),
        ],
        copy: action.subtitle ?? '',
        preserveQuery: true,
      );
      ansiPanels.navigation = const [];
      _ansiRefresh.anchor = panel;
      return true;
    }
    final operation = action.operation;
    if (operation == null) {
      final entry = action.entry;
      if (entry == null) return send(action.command, manual: false);
      _ansiRefresh.catalogActions.clear();
      // 有编号但无操作声明时只显示详情，不能猜测执行命令。
      showAnsiPanel(
        entry.name,
        [
          for (final (index, op) in entry.operations.indexed)
            _bindCatalogAction(
              request,
              GameAction(
                key: 'operation-$index',
                label: op.label,
                command: '',
                operation: op,
                entry: entry,
              ),
            ),
          GameAction(
            key: 'back',
            label: catalogReturnLabel,
            command:
                '_catalog_back ${_ansiRefresh.catalogRootRequest?.id ?? request.id}',
          ),
        ],
        preserveQuery: true,
        copy:
            '${entry.detail.isEmpty ? '' : '${entry.detail}\n'}'
            '编号：${entry.id ?? '无法唯一定位'}\n'
            '${entry.level == null ? '' : '等级：${entry.level}\n'}'
            '${entry.type.isEmpty ? '' : '类型：${entry.type}\n'}'
            '${entry.status}',
      );
      ansiPanels.navigation = const [];
      _ansiRefresh.anchor = panel;
      return true;
    }
    if (operation is AnsiGive) {
      return requestAnsiPanel(
        'inventory',
        title: '读取背包',
        origin: request,
        selection: operation,
      );
    }
    if (operation.parameters.isEmpty && !operation.confirm) {
      return _executeCatalogOperation(
        request,
        operation,
        const {},
        subject: action.entry,
      );
    }
    if (operation.parameters.any(
      (p) => p.query != null && catalogCandidates(p).isEmpty,
    )) {
      unawaited(_prepareCatalogForm(request, operation, action.entry));
      return true;
    }
    _openCatalogForm(operation, action.entry);
    return true;
  }

  void _openCatalogForm(CatalogOperation operation, CatalogEntry? subject) {
    _ansiRefresh.formObjects =
        operation.parameters.any((p) => p.catalogKey == '_scene_objects')
        ? _sceneObjectEntries()
        : null;
    _ansiRefresh.catalogSubject = subject;
    _ansiRefresh.catalogActions.clear();
    _ansiRefresh.catalogVersions = catalogLedger.versions(
      operation.parameters
          .expand((p) => [p.query, p.catalogKey])
          .whereType<String>()
          .where(
            (key) =>
                key != '_scene_objects' && !key.startsWith('_skill_types:'),
          ),
    );
    ansiPanels.title = operation.label;
    _mergePanel(
      GameEvent(
        EventKind.panel,
        '${operation.label}${subject == null ? '' : '\n${subject.name}\n${subject.detail}'}',
        panelPart: PanelPart.inputTemplate,
        catalogOperation: operation,
      ),
    );
    _ansiRefresh.anchor = panel;
    _notify();
  }

  Future<void> _prepareCatalogForm(
    CatalogRequest request,
    CatalogOperation operation,
    CatalogEntry? subject,
  ) async {
    var epoch = _ansiRefresh.catalogFormEpoch;
    for (final query
        in operation.parameters
            .map((p) => p.query)
            .whereType<String>()
            .toSet()) {
      if (!await _readAnsiQuery(
        query,
        title: '读取${operation.label}候选',
        origin: request,
        onStarted: () => epoch = _ansiRefresh.catalogFormEpoch,
      )) {
        return;
      }
      _syncCatalogScope();
      if (!catalogLedger.current(request) ||
          epoch != _ansiRefresh.catalogFormEpoch) {
        return;
      }
    }
    if (operation.parameters.any(
      (p) => p.source == CatalogSource.server && catalogCandidates(p).isEmpty,
    )) {
      notice = '服务器未返回${operation.label}的可选对象，原文已保留。';
      _notify();
      return;
    }
    _openCatalogForm(operation, subject);
  }

  List<CatalogEntry> catalogCandidates(CatalogParameter parameter) {
    _syncCatalogScope();
    return parameter.catalogKey == null
        ? parameter.choices
        : _catalogEntries(parameter.catalogKey!);
  }

  bool refreshGiveItems(GameEvent expected) {
    final selection = expected.catalogOperation;
    final root = _ansiRefresh.catalogRootRequest;
    if (!identical(expected, panel) || selection is! AnsiGive || root == null) {
      return false;
    }
    return requestAnsiPanel(
      'inventory',
      title: '读取背包',
      origin: root,
      selection: selection,
    );
  }

  String get catalogReturnLabel =>
      _localCommandMenu &&
          catalogLedger.current(_ansiRefresh.catalogRootRequest!)
      ? '返回${catalogLedger.snapshot(_ansiRefresh.catalogRootRequest!).title}菜单'
      : switch (AnsiPanels.classify(
          _ansiRefresh.catalogRequest?.rootQuery ?? '',
        )) {
          AnsiPanelType.commerce => '返回货单',
          AnsiPanelType.inventory => '返回行囊',
          AnsiPanelType.skills => '返回技能列表',
          AnsiPanelType.players
              when _ansiRefresh.catalogRequest?.objectId != null =>
            '返回人物',
          _ => '返回目录',
        };

  List<CatalogEntry> _catalogEntries(String key) {
    if (key.startsWith('_skill_types:')) {
      final skill = key.substring('_skill_types:'.length);
      return [
        for (final entry in _ansiRefresh.skills.available.entries)
          if (entry.value.containsKey(skill))
            CatalogEntry(
              name: _ansiRefresh.skills.types[entry.key] ?? entry.key,
              id: entry.key,
            ),
      ];
    }
    if (key == '_scene_objects') {
      return _ansiRefresh.formObjects ?? _sceneObjectEntries();
    }
    return catalogLedger.entries(key);
  }

  List<CatalogEntry> _sceneObjectEntries() => [
    for (final object in objects)
      if (AnsiActor.targetOf(object.command, {'look'}) case final id?)
        CatalogEntry(name: visibleText(object.label), id: id),
  ];

  bool backToCatalog() {
    _syncCatalogScope();
    final request = _ansiRefresh.catalogRootRequest;
    if (request == null ||
        !catalogLedger.current(request) ||
        request.result != CatalogResult.complete) {
      notice = '目录已失效，请重新读取。';
      _notify();
      return false;
    }
    final active = _ansiRefresh.catalogRequest;
    if (ansiListTarget(request.query) != null && ansiPanels.command != null) {
      if (ansiPanels.paging) {
        if (!_writeAnsiCommand('q')) return false;
        ansiPanels.paging = false;
        _beginAnsiDrain();
      }
      if (ansiPanels.confirmationPrompt != null && !_cancelAnsiConfirmation()) {
        return false;
      }
      _cancelAnsiPanel(preserve: request);
    }
    if (active != null && !identical(active, request)) {
      catalogLedger.retire(active);
    }
    _ansiRefresh.catalogRequest = request;
    _ansiRefresh.formObjects = null;
    _ansiRefresh.catalogVersions = const {};
    final snapshot = catalogLedger.snapshot(request);
    ansiPanels.title = snapshot.title;
    for (final event in _projectCatalogEvents(
      request,
      _ansiRefresh.catalogRootEvents,
      navigation: _ansiRefresh.catalogRootNavigation,
    )) {
      _mergePanel(event);
    }
    _ansiRefresh.anchor = panel;
    _notify();
    return true;
  }

  bool submitCatalogOperation(
    GameEvent expected,
    Map<String, String> values, {
    bool confirmed = false,
  }) {
    _syncCatalogScope();
    final request = _ansiRefresh.catalogRequest;
    final operation = expected.catalogOperation;
    if (!isAnsi ||
        !canSend ||
        !identical(expected, panel) ||
        operation == null ||
        request == null ||
        !catalogLedger.current(request) ||
        !catalogLedger.unchanged(_ansiRefresh.catalogVersions)) {
      notice = '参数表单已失效，请重新打开目录。';
      _notify();
      return false;
    }
    if (operation.confirm && !confirmed) {
      notice = '请先确认本次操作。';
      _notify();
      return false;
    }
    try {
      return _executeCatalogOperation(
        request,
        operation,
        values,
        subject: _ansiRefresh.catalogSubject,
      );
    } on FormatException catch (error) {
      notice = error.message;
      _notify();
      return false;
    }
  }

  bool _executeCatalogOperation(
    CatalogRequest request,
    CatalogOperation operation,
    Map<String, String> values, {
    CatalogEntry? subject,
  }) {
    final command = operation.resolve(
      values,
      player: {
        for (final p in operation.parameters)
          if (p.source == CatalogSource.player) p.name: ansiPlayerAccount,
      },
      scene: {
        for (final p in operation.parameters)
          if (p.source == CatalogSource.scene) p.name: room,
      },
      directory: _catalogEntries,
    );
    if (usesEvennia) return send(command);
    final equipmentChange = _isAnsiEquipmentChange(command);
    if (operation.sendsOnly && !equipmentChange) {
      return _writeAnsiCommand(
        matchAnsiAdapter(command)?.wireCommand ?? command,
        manual: true,
      );
    }
    final local = ansiListTarget(request.rootQuery) != null;
    if (local &&
        !equipmentChange &&
        (_ansiRefresh.manualRaw ||
            AnsiPanels.classify(command) == null &&
                matchAnsiAdapter(command) == null)) {
      if (!send(command, manual: true)) return false;
      if (catalogLedger.current(request) &&
          _ansiRefresh.catalogRootRequest != null) {
        backToCatalog();
      }
      return true;
    }
    final label = catalogReturnLabel;
    final pickup = AnsiActor.targetOf(command, {'get'}) != null;
    final related = [
      if (!operation.opensCatalog && subject != null && !equipmentChange)
        for (final (index, op) in subject.operations.indexed)
          GameAction(
            key: 'operation-$index',
            label: identical(op, operation)
                ? op.continuationLabel ?? op.label
                : op.label,
            command: '',
            operation: op,
            entry: subject,
          ),
      if (pickup)
        const GameAction(key: 'back', label: '返回行囊', command: 'inventory')
      else if (!operation.opensCatalog &&
          _ansiRefresh.catalogRootRequest != null)
        GameAction(
          key: 'back',
          label: label,
          command:
              '${local ? '_catalog_back' : '_catalog_refresh'} ${_ansiRefresh.catalogRootRequest!.id}',
        ),
    ];
    if (operation.repetition case final repeat?) {
      return _requestAnsiRepeatedPanel(
        command,
        int.parse(values[repeat.parameter]!.trim()),
        title: operation.label,
        success: repeat.success,
        relatedActions: related,
        origin: request,
        objectId: subject?.id,
      );
    }
    final containerCommand = AnsiItems.containerCommand(command);
    final opensBag = containerCommand != null;
    return requestAnsiPanel(
      command,
      manual: local,
      title: opensBag
          ? AnsiItems.containerTitle(containerCommand.substring('look '.length))
          : '${operation.label} · 回执',
      origin: opensBag || operation.opensCatalog ? null : request,
      objectId: subject?.id,
      relatedActions: opensBag ? const [] : related,
    );
  }
}
