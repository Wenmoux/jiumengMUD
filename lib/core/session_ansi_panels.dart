// [INPUT]: ANSI 查询、结构化快照、使命占用状态、环境变量与共享目录绑定。
// [OUTPUT]: 具名布局的本地信笺、查询分页、装备、物品候选和 GPS 货单。
// [POS]: GameSession 的 ANSI 查询职责；收字节留在 session_ansi。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAnsiPanels on GameSession {
  String? get _ansiPanelCancelCommand =>
      isAnsi && !_ansiRefresh.backgroundSkillQuery && ansiPanels.paging
      ? 'q'
      : null;

  void _cancelAnsiPanel({
    CatalogRequest? preserve,
    bool continuingPage = false,
  }) {
    _ansiRefresh.catalogFormEpoch++;
    final hasQueuedPanel = _ansiRefresh.queuedPanel != null;
    if ((ansiPanels.waiting ||
                ansiPanels.paging && !continuingPage ||
                ansiPanels.confirmationPrompt != null && preserve == null) &&
            ansiPanels.command != null ||
        _ansiRefresh.actorProbe?.sent == true) {
      _beginAnsiDrain();
    }
    final request = _ansiRefresh.catalogRequest;
    if (request != null && !identical(request, preserve)) {
      if (request.result == CatalogResult.reading) {
        catalogLedger.fail(request, '查询已关闭或被后续查询替换');
      } else {
        catalogLedger.releaseReceipt(request);
      }
    }
    _ansiRefresh.catalogRequest = null;
    _ansiRefresh.catalogActions.clear();
    if (preserve == null && !hasQueuedPanel) {
      final root = _ansiRefresh.catalogRootRequest;
      if (root != null && ansiListTarget(root.query) != null) {
        catalogLedger.retire(root);
      }
      _ansiRefresh.catalogRootRequest = null;
      _ansiRefresh.ampCatalog = false;
      _ansiRefresh.catalogRootEvents = const [];
      _ansiRefresh.catalogRootNavigation = const [];
    }
    _ansiRefresh.catalogSubject = null;
    _ansiRefresh.formObjects = null;
    _ansiRefresh.ruleMatch = null;
    _ansiRefresh.ruleParseRevision = -1;
    _ansiRefresh.catalogVersions = const {};
    _ansiRefresh.roomCandidate.clear();
    _ansiRefresh.queryRoom = false;
    final keepEquipmentUpdate =
        _ansiRefresh.waitingEquipmentChange && preserve != null;
    final discardEquipmentUpdate =
        _ansiRefresh.waitingEquipmentChange &&
        preserve == null &&
        request?.result != CatalogResult.complete;
    _ansiRefresh.ampDrain = discardEquipmentUpdate
        ? false
        : _ansiRefresh.ampInventoryQuery && _ansiRefresh.inventory.waiting ||
              keepEquipmentUpdate;
    if (discardEquipmentUpdate) {
      _ansiRefresh.inventory.waiting = false;
      _ansiRefresh.equipmentReceiptTimer?.cancel();
      _ansiRefresh.equipmentReceiptTimer = null;
      _ansiRefresh.waitingEquipmentChange = false;
    }
    ansiPanels.clear();
    if (!_ansiRefresh.ampDrain) _ansiRefresh.inventory.waiting = false;
    _ansiRefresh.ampInventoryQuery = false;
    _ansiRefresh.inventoryFallback = null;
    _ansiRefresh.backgroundSkillQuery = false;
    _ansiRefresh.anchor = null;
    _ansiRefresh.panelTimeout?.cancel();
    _ansiRefresh.environmentTimeout?.cancel();
    if (ansiEnvironment.waiting) ansiEnvironment.fail('已关闭查询');
    _activatePendingAnsiAdapter();
  }

  AnsiPanels get ansiPanels => _ansiRefresh.panels;

  void showAnsiPanel(
    String title,
    List<GameAction> actions, {
    String copy = '',
    bool preserveQuery = false,
    PanelPresentation? presentation,
  }) {
    if (!preserveQuery) _cancelAnsiPanel();
    ansiPanels.title = title;
    ansiPanels.literal = false;
    _rememberCommand('_ansi_local');
    _mergePanel(
      GameEvent(
        EventKind.panel,
        '$title\n$copy',
        panelPart: PanelPart.body,
        presentation: presentation,
      ),
    );
    if (actions.isNotEmpty) {
      _mergePanel(
        GameEvent(
          EventKind.panel,
          '',
          actions: actions,
          columns: 4,
          panelPart: PanelPart.primaryActions,
        ),
      );
    }
    _notify();
  }

  bool requestAnsiPanel(
    String order, {
    String? title,
    bool page = false,
    bool background = false,
    bool textInventory = false,
    bool manual = false,
    bool Function(String)? dispatch,
    List<GameAction> relatedActions = const [],
    CatalogRequest? origin,
    CatalogOperation? selection,
    String? objectId,
    AnsiAdapterMatch? adapterMatch,
  }) {
    if (usesStructuredTransport) {
      return !background && !page && send(order, manual: manual);
    }
    _activatePendingAnsiAdapter();
    if (_ansiRefresh.adapterActivationPending) {
      notice = '适配包等待当前查询结束，完成切换后再读取。';
      _notify();
      return false;
    }
    if (_ansiRefresh.manualRaw) return false;
    if (!isAnsi ||
        !canSend ||
        _ansiRefresh.automationQuery != null ||
        (!page && !_validLine(order)) ||
        (page && !{'', 'b'}.contains(order)) ||
        order.startsWith('_ansi_') ||
        order.startsWith('_catalog_')) {
      return false;
    }
    if (ansiPanels.confirmationPrompt != null && dispatch == null) {
      notice = '请先确认或取消当前问询，再读取其他目录。';
      _notify();
      return false;
    }
    if (ansiRawMode &&
        !page &&
        !background &&
        origin == null &&
        dispatch == null) {
      _endAnsiFallback();
    }
    if (ansiRawMode) return false;
    _syncCatalogScope();
    final pageFrom = page ? _ansiRefresh.catalogRequest : null;
    if (page &&
        (!ansiPanels.paging ||
            pageFrom == null ||
            ansiPanels.sourceRoomRevision != roomRevision ||
            pageFrom.result != CatalogResult.complete ||
            !catalogLedger.current(pageFrom))) {
      notice = '此分页已失效，请重新打开目录。';
      _notify();
      return false;
    }
    final sourceRequest = pageFrom ?? origin;
    final route =
        adapterMatch ??
        (page
            ? _ansiRefresh.ruleMatch
            : background
            ? null
            : matchAnsiAdapter(order));
    final matchedRule = route?.rule.builtin == true ? null : route;
    if (title == null && matchedRule != null) {
      title = matchedRule.rule.title;
    }
    if (matchedRule != null && !matchedRule.rule.panel && selection == null) {
      return _writeAnsiCommand(matchedRule.wireCommand, manual: manual);
    }
    if (sourceRequest != null && !catalogLedger.current(sourceRequest)) {
      notice = '来源目录已刷新或场景已改变，请重新选择。';
      _notify();
      return false;
    }
    bool queue(String message) {
      if (_ansiRefresh.queuedPanel != null) {
        notice = '已有查询等待回包结束，请完成后再选择下一项。';
        _notify();
        return false;
      }
      final generation = _generation;
      _ansiRefresh.queuedReadOnly =
          dispatch == null &&
          (origin == null || selection != null) &&
          !background &&
          !page &&
          (matchedRule?.rule.panel == true ||
              matchedRule?.rule.builtin == true);
      _ansiRefresh.queuedPanel = () {
        if (_disposed || _generation != generation) {
          return;
        }
        requestAnsiPanel(
          order,
          title: title,
          background: background,
          textInventory: textInventory,
          manual: manual,
          dispatch: dispatch,
          relatedActions: relatedActions,
          origin: origin,
          selection: selection,
          objectId: objectId,
          adapterMatch: matchedRule,
        );
      };
      final heading = title ?? '正在读取';
      ansiPanels.title = heading;
      _mergePanel(
        GameEvent(
          EventKind.panel,
          '$heading\n$message',
          panelPart: PanelPart.body,
        ),
      );
      _ansiRefresh.anchor = panel;
      notice = message;
      _notify();
      return true;
    }

    if (_ansiRefresh.actorProbe?.sent == true && !page) {
      return queue('查询已排队，等待人物补查回包结束。');
    }
    if (ansiPanels.waiting || _ansiRefresh.queryDraining) {
      notice = _ansiRefresh.queryDraining
          ? '正在排空上次查询回包，请等提示符后重试。'
          : '上次查询尚未结束，请稍后重试。';
      _notify();
      return false;
    }
    if (!page && ansiPanels.paging) {
      if (!_writeAnsiCommand('q')) return false;
      ansiPanels.paging = false;
      _beginAnsiDrain();
      return queue('正在退出旧分页，完成后读取新目录。');
    }
    if (matchedRule == null &&
        ansiPanelType(order) == AnsiPanelType.environment &&
        order == 'set') {
      return requestAnsiEnvironment(manual: manual);
    }
    final source = page ? ansiPanels.command ?? order : order;
    if (RegExp(r'^(?:enable\s+(?!\?)|abandon\s+)').hasMatch(order) &&
        ansiAutoMovesRunning) {
      automation.auxiliary.pauseTriggers();
    }
    final sourceRevision = page ? ansiPanels.sourceRoomRevision : roomRevision;
    var related = page ? ansiPanels.relatedActions : relatedActions;
    final person = ansiActorTarget(source);
    if (title == null && person != null) {
      final subject = objects
          .where((a) => a.command == 'look $person')
          .firstOrNull;
      final name = subject?.label ?? person;
      title =
          '$name · ${source.startsWith('hp ')
              ? '状态'
              : source.startsWith('score ')
              ? '属性'
              : '查看'}';
    }
    _cancelAnsiPanel(preserve: sourceRequest, continuingPage: page);
    try {
      _ansiRefresh.catalogRequest = catalogLedger.begin(
        source,
        objectId: objectId ?? person,
        origin: sourceRequest,
        selection: selection ?? pageFrom?.selection,
      );
      _ansiRefresh.ruleOrigins.removeWhere(
        (request, _) => !catalogLedger.current(request),
      );
      _ansiRefresh.ruleOrigins[_ansiRefresh.catalogRequest!] =
          sourceRequest != null
          ? _ansiRefresh.ruleOrigins[sourceRequest] ??
                (ansiCatalogKey(sourceRequest.rootQuery) == 'inventory'
                    ? 'inventory'
                    : 'query')
          : ansiCatalogKey(source) == 'inventory'
          ? 'inventory'
          : person != null && objects.any((a) => a.command == 'look $person')
          ? 'scene'
          : 'query';
    } on FormatException catch (error) {
      notice = error.message;
      _notify();
      return false;
    } on StateError catch (error) {
      notice = error.message;
      _notify();
      return false;
    }
    ansiPanels.begin(
      source,
      heading: title,
      rule: matchedRule?.rule,
      roomRevision: sourceRevision,
      related: related,
      selfNames: _ansiReplyNames,
    );
    _ansiRefresh.ruleMatch = matchedRule;
    if (matchedRule != null) {
      ansiPanels.type = switch (matchedRule.rule.presentationKind) {
        'inventory' => AnsiPanelType.inventory,
        'fields' => AnsiPanelType.character,
        'list' => AnsiPanelType.players,
        _ when matchedRule.rule.family == 'inventory' =>
          AnsiPanelType.inventory,
        _ when matchedRule.rule.family == 'status' => AnsiPanelType.character,
        _ when matchedRule.rule.family == 'skills' => AnsiPanelType.skills,
        _ => AnsiPanelType.text,
      };
    }
    final wireOrder = page
        ? order
        : matchedRule?.wireCommand ??
              _ansiInventoryOrder(
                order,
                background: background,
                textOnly: textInventory,
              );
    if (!page && matchedRule != null) {
      _beginAnsiEquipmentChange(order, background: background);
    }
    // AMP 的完整快照可以没有文字；文字选物则须等物品或空包说明。
    ansiPanels.requireBody =
        _ansiRefresh.catalogRequest?.selection is AnsiGive &&
        !_ansiRefresh.ampInventoryQuery;
    _ansiRefresh.backgroundSkillQuery = background;
    _ansiRefresh.look?.cancel();
    _rememberCommand(order);
    _ansiTerminal?.finishInput();
    var sent = false;
    _ansiRefresh.queryDispatch = true;
    try {
      sent = dispatch != null
          ? dispatch(wireOrder)
          : _writeAnsiCommand(wireOrder, manual: manual);
    } finally {
      _ansiRefresh.queryDispatch = false;
    }
    if (!sent) {
      catalogLedger.fail(_ansiRefresh.catalogRequest!, '指令发送失败');
      ansiPanels.clear();
      return false;
    }
    _publishAnsiPanel();
    _ansiRefresh.panelTimeout?.cancel();
    final generation = _generation;
    final timeoutMs = matchedRule?.rule.timeoutMs ?? 5000;
    _ansiRefresh.panelTimeout = Timer(Duration(milliseconds: timeoutMs), () {
      if (_generation != generation || _disposed || !ansiPanels.waiting) return;
      final reason = '等待回包超时（$timeoutMs 毫秒），已撤销本次操作。';
      if (matchedRule?.rule.fallbackToText == true &&
          identical(_ansiRefresh.anchor, panel)) {
        _fallbackAnsiQuery(reason);
        return;
      }
      _enterAnsiRawMode(reason);
    });
    return true;
  }

  void _fallbackAnsiQuery(String reason) {
    final request = _ansiRefresh.catalogRequest;
    if (request != null) catalogLedger.fail(request, reason);
    // 查询期间每行已写入正文，关闭面板只追加一次失败原因。
    notice = reason;
    _appendLog(GameEvent(EventKind.text, reason));
    closePanel();
  }

  void _publishAnsiPanel({bool linesArrived = false}) {
    if (ansiPanels.command == null) return;
    if (!ansiPanels.waiting) _ansiRefresh.recoveringQuery = false;
    if (_ansiRefresh.waitingEquipmentChange &&
        _completeAnsiEquipmentUpdate(_ansiInventoryEvents())) {
      return;
    }
    if (_ansiRefresh.waitingEquipmentChange) {
      // 在提交按钮返回前接管窗口，避免关闭旧行囊时连带取消这次回执。
      if (_ansiRefresh.anchor == null && ansiPanels.waiting) {
        for (final event in ansiPanels.snapshot()) {
          _mergePanel(event);
        }
        _ansiRefresh.anchor = panel;
        _notify();
      }
      _waitForAnsiEquipmentUpdate();
      return;
    }
    if (_ansiRefresh.anchor != null && !identical(panel, _ansiRefresh.anchor)) {
      ansiPanels.clear();
      return;
    }
    if (!ansiPanels.waiting &&
        !ansiPanels.paging &&
        ansiPanels.confirmationPrompt == null &&
        _refreshEmptyAnsiEquipmentReceipt()) {
      return;
    }
    if (_publishAnsiAdapterPanel()) return;
    // 查询以结束符提交一次；原始增量继续进入见闻与触发通道。
    if (ansiPanels.waiting && _ansiRefresh.anchor != null) {
      if (linesArrived &&
          _localCommandMenu &&
          !_ansiRefresh.backgroundSkillQuery) {
        final facts = ansiPanels.overviewFacts;
        if (facts.isNotEmpty) {
          final text =
              '${ansiPanels.title}\n${facts.map((e) => '${e.name}　${e.detail}').join('\n')}';
          if (panel?.text != text) {
            _mergePanel(
              GameEvent(EventKind.panel, text, panelPart: PanelPart.body),
            );
            _ansiRefresh.anchor = panel;
          }
        }
      }
      _notify();
      return;
    }
    if (!ansiPanels.waiting && ansiPanels.failure == null) {
      _ansiRefresh.skills.observe(ansiPanels.command!, ansiPanels.source);
      if (!ansiPanels.paging && _gps?.recording == true) {
        _gpsGoods(
          ansiPanels.command!,
          ansiPanels.source,
          ansiPanels.sourceRoomRevision,
        );
      }
    }
    if (_ansiRefresh.backgroundSkillQuery) {
      _notify();
      return;
    }
    for (final event in _bindCatalogEvents(
      (ansiPanels.failure == null ? _ansiInventoryEvents() : null) ??
          ansiPanels.snapshot(
            environment: ansiEnvironment,
            overviewOnly: _localCommandMenu,
            exits: exits,
            skills: _ansiRefresh.skills,
            vendors: _ansiRefresh.actorFactsRevision == roomRevision
                ? _ansiRefresh.actorVendors.entries
                      .where((e) => e.value)
                      .map((e) => e.key)
                      .toSet()
                : const {},
            inquiries: _ansiRefresh.actorFactsRevision == roomRevision
                ? _ansiRefresh.actorTopics[ansiActorTarget(
                        ansiPanels.command,
                      )] ??
                      const []
                : const [],
          ),
    )) {
      _mergePanel(event);
    }
    _ansiRefresh.anchor = panel;
    _updateAnsiRepeat();
    final source = AnsiSkills.plain(ansiPanels.source);
    final book = _ansiRefresh.skills;
    String? followUp;
    if (!ansiPanels.waiting &&
        ansiPanels.command == 'enable' &&
        !book.probing &&
        AnsiSkills.isCurrentReply(source)) {
      followUp = 'enable ?';
    } else if (!ansiPanels.waiting &&
        RegExp(r'^enable [A-Za-z][A-Za-z0-9_-]* [A-Za-z][A-Za-z0-9_-]*$')
            .hasMatch(ansiPanels.command ?? '') &&
        source.startsWith('Ok.')) {
      book.lastEnableReply = source;
      followUp = 'enable';
    }
    if (followUp != null) {
      final order = followUp;
      final expected = panel;
      scheduleMicrotask(() {
        if (!_disposed && isAnsi && canSend && identical(panel, expected)) {
          requestAnsiPanel(order, title: '当前激发');
        }
      });
    }
    _activatePendingAnsiAdapter();
    _notify();
    _probeAnsiActorFacts();
  }

  bool handleAnsiPanelAction(String order) {
    if (order.startsWith('_ansi_env_item ')) {
      final key = order.substring('_ansi_env_item '.length);
      if (!ansiEnvironment.values.containsKey(key)) return false;
      showAnsiPanel('环境变量 · $key', [
        GameAction(key: 'edit', label: '修改变量', command: 'set $key \$txt#'),
        GameAction(key: 'remove', label: '删除变量', command: 'unset $key'),
        const GameAction(key: 'back', label: '返回列表', command: 'set'),
      ], copy: '当前值：${ansiEnvironment.values[key]}');
      return true;
    }
    if (order == '_ansi_env_add') {
      _cancelAnsiPanel();
      ansiPanels.title = '新增环境变量';
      _mergePanel(
        const GameEvent(
          EventKind.panel,
          '新增环境变量\n填写 变量名 值\$zj#set \$txt#',
          panelPart: PanelPart.inputTemplate,
        ),
      );
      _notify();
      return true;
    }
    return false;
  }

  AnsiEnvironment get ansiEnvironment => _ansiRefresh.environment;

  bool requestAnsiEnvironment({bool manual = false}) {
    if (_ansiRefresh.manualRaw) return _writeAnsiCommand('set', manual: manual);
    _endAnsiFallback();
    if (_ansiRefresh.actorProbe?.sent == true) {
      return requestAnsiPanel('set', title: '环境变量', manual: manual);
    }
    if (ansiPanels.paging) {
      return requestAnsiPanel('set', title: '环境变量', manual: manual);
    }
    if (!isAnsi ||
        !canSend ||
        ansiEnvironment.waiting ||
        ansiPanels.waiting ||
        ansiPanels.confirmationPrompt != null ||
        _ansiRefresh.automationQuery != null ||
        _ansiRefresh.queryDraining) {
      return false;
    }
    _cancelAnsiPanel();
    ansiEnvironment.request();
    _ansiRefresh.anchor = null;
    ansiPanels.begin('set', selfNames: _ansiReplyNames);
    ansiPanels.type = AnsiPanelType.environment;
    _ansiRefresh.look?.cancel();
    _rememberCommand('set');
    _ansiTerminal?.finishInput();
    _ansiRefresh.queryDispatch = true;
    final sent = _writeAnsiCommand('set', manual: manual);
    _ansiRefresh.queryDispatch = false;
    if (!sent) {
      ansiEnvironment.fail('读取失败，请检查连接');
      _notify();
      return false;
    }
    _ansiRefresh.environmentTimeout?.cancel();
    _ansiRefresh.environmentTimeout = Timer(const Duration(seconds: 5), () {
      if (!ansiEnvironment.waiting || _disposed) return;
      ansiEnvironment.fail('未收到完整环境变量列表，可刷新重试；原回包保留在见闻');
      ansiPanels.failure = ansiEnvironment.error;
      _beginAnsiDrain();
      ansiPanels.waiting = false;
      _publishAnsiPanel();
      _notify();
    });
    _publishAnsiPanel();
    return true;
  }

  bool changeAnsiEnvironment(String key, String? value, {bool manual = false}) {
    if (!isAnsi ||
        !canSend ||
        _ansiQueryBusy ||
        !validAnsiEnvironmentKey(key) ||
        (value != null && !validAnsiEnvironmentValue(value))) {
      return false;
    }
    if (!_writeAnsiCommand(
      value == null
          ? 'unset $key'
          : value.isEmpty
          ? 'set $key'
          : 'set $key $value',
      manual: manual,
    )) {
      return false;
    }
    _ansiTerminal?.finishInput();
    _beginAnsiDrain();
    _ansiRefresh.queuedPanel = requestAnsiEnvironment;
    _ansiRefresh.queuedReadOnly = true;
    notice = '修改已发送，收到服务端提示后刷新环境变量。';
    _mergePanel(
      GameEvent(EventKind.panel, '环境变量\n$notice', panelPart: PanelPart.body),
    );
    _ansiRefresh.anchor = panel;
    _notify();
    return true;
  }
}
