// [INPUT]: ANSI 共享事件、幻想國度行囊分类、交易分页与端点列表。
// [OUTPUT]: 信笺内容类型、正文与操作。可编辑列表分流本地任务、完整宏和游戏命令。
// [POS]: 所有列表复用正文、按钮网格、输入和固定分页组件，不新增专用窗口。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceAnsiPanels on _WorkspaceState {
  bool _openAnsiGroup(int index) {
    if (index < 0 || index >= ansiGroups.length) return false;
    final group = ansiGroups[index];
    if (group.tabs.isNotEmpty) {
      if (!_tryCommand(() => widget.session.openAnsiCommandTabs(group))) {
        return false;
      }
    } else {
      widget.session.showAnsiPanel(
        group.name,
        [
          for (final (label, order) in group.commands)
            GameAction(
              key: order,
              label: label,
              command: order,
              subtitle: ansiDangerCommands.contains(order) ? '危险区域' : null,
            ),
        ],
        copy: switch (group.id) {
          'tasks' => '任务由服务器执行；选择启动或停止。打开列表不会自动启动。',
          'flight' => '选择目的地，危险区域请谨慎前往。',
          _ => '选择操作',
        },
      );
    }
    _closeLocal();
    _closeSub();
    ansiPanelPage = 0;
    ansiEditableGroup = index;
    ansiEditablePanel = widget.session.panel;
    return true;
  }

  (String, Widget, _PaperKind) _ansiPanelContents(GameEvent panel) {
    final session = widget.session;
    if (session.allowsMissions &&
        panel.presentation?.kind == 'fengyun-mission') {
      return (
        '使命',
        _MissionPanel(session, key: ObjectKey(panel)),
        _PaperKind.directory,
      );
    }
    if (ansiPanelRevision != session.ansiPanels.revision) {
      ansiPanelRevision = session.ansiPanels.revision;
      ansiPanelPage = 0;
    }
    final events = session.panelOutput;
    final body = events.where((e) => e.panelPart == PanelPart.body).firstOrNull;
    // Text ANSI replies attach the structured inventory to the body event,
    // while AMP/ZJ replies may expose it on the active event. Always use the
    // body snapshot when present so container replies render the shared bag
    // panel instead of falling back to the raw receipt card.
    final inventoryItems = body?.inventory ?? panel.inventory;
    final title = session.ansiPanels.title.isEmpty
        ? '江湖互动'
        : session.ansiPanels.title;
    final rawCopy = (body?.text ?? '').replaceFirst('$title\n', '');
    final hasFields = body?.presentation?.fields.isNotEmpty == true;
    final hasEntries =
        body?.inventory?.isNotEmpty == true ||
        body?.catalog?.entries.isNotEmpty == true;
    final copy = rawCopy.trim().isEmpty && !hasFields && !hasEntries
        ? (session.ansiPanelReading ? '正在读取完整回包…' : '本次查询没有返回可显示的内容，请刷新重试。')
        : rawCopy;
    final ownCharacter =
        session.ansiPanels.type == AnsiPanelType.character &&
        AnsiActor.targetOf(session.ansiPanels.command, {'hp', 'score'}) == null;
    final character = ownCharacter ? _CharacterSheet(copy) : null;
    final actions = [for (final e in events) ...e.actions];
    final sections = events
        .where(
          (event) =>
              event.panelPart == PanelPart.primaryActions &&
              event.actions.isNotEmpty &&
              event.actions.every(AnsiPanels.isSection),
        )
        .firstOrNull
        ?.actions;
    final players =
        session.ansiPanels.type == AnsiPanelType.players &&
        session.ansiPanels.command
                ?.trim()
                .split(RegExp(r'\s+'))
                .first
                .toLowerCase() ==
            'who';
    final topics = events.any(
      (e) =>
          e.panelPart == PanelPart.primaryActions &&
          e.actions.any(
            (a) =>
                a.key == 'ask_manual' ||
                a.operation?.commandTemplate.startsWith('ask ') == true,
          ),
    );
    bool submit(List<String> orders) {
      if (orders.length != 1) return false;
      if (!identical(panel, session.panel)) {
        return _commandRejected('信笺已更新，旧按钮已失效。');
      }
      if (identical(panel, ansiEditablePanel) &&
          (orders.single.contains(';') || hasAnsiCommandMacro(orders.single))) {
        if (!session.canSend) return _commandRejected('连接不可用，指令未发送。');
        session.closePanel();
        return _sendCommand(orders.single);
      }
      if (ansiListTarget(orders.single) != null ||
          session.isMissionCommand(orders.single) ||
          isRobotMenuCommand(orders.single) ||
          orders.single == '_ansi_settings' ||
          orders.single == '_ansi_environment') {
        return _sendCommand(orders.single);
      }
      return _submitAction(orders, parent: panel);
    }

    List<Widget> navigation({List<GameAction> secondary = const []}) {
      final seen = <(String, String, String?, String?)>{};
      final bar = secondary.isEmpty
          ? session.ansiPanels.navigation
          : [
              for (final a in [...secondary, ...session.ansiPanels.navigation])
                if (seen.add((
                  a.key,
                  a.label,
                  a.entry?.id,
                  a.operation?.commandTemplate,
                )))
                  a,
            ];
      return [
        if (bar.isNotEmpty)
          _PaperPager(bar, submit, fit: secondary.isEmpty || bar.length <= 3),
        if (session.ansiPanels.paging)
          _PaperPager(
            const [
              GameAction(key: 'b', label: '上一页', command: 'b'),
              GameAction(key: 'n', label: '下一页', command: '_ansi_next_page'),
              GameAction(key: 'q', label: '结束', command: 'q'),
            ],
            submit,
            fit: true,
          ),
      ];
    }

    Widget content;
    if (panel.catalogOperation != null) {
      content = _CatalogForm(session, panel, key: ObjectKey(panel));
    } else if (panel.confirmation != null) {
      content = _ConfirmView.server(session, panel);
    } else if (inventoryItems != null) {
      final localDetails =
          session.ansiEquipmentInventory || _isStructuredTransport;
      final storageCategories = <String, GameAction>{
        for (final action in actions)
          if (const {
            '随身囊',
            '任务囊',
            '材料囊',
          }.contains(visibleText(action.label).trim()))
            visibleText(action.label): action,
      };
      // 行囊自身只保留分类和翻页。物品动作属于卡片详情，不能再复制到
      // 信笺底栏，否则 ANSI 会比 ZJ 多出一整排重复按钮。
      final footer = [
        for (final action in session.ansiPanels.navigation)
          if (!storageCategories.containsKey(visibleText(action.label))) action,
      ];
      content = _InventoryView(
        key: const ValueKey('ansi-inventory'),
        items: inventoryItems,
        summary: copy,
        submit: submit,
        openMenu: _openActionMenu,
        categoryActions: storageCategories,
        footerActions: footer,
        inspect:
            localDetails ||
                const {
                  'look bag',
                  'look medium bag',
                  'look big bag',
                  'look red bag',
                  'ulist',
                  'qlist',
                  'mlist',
                }.contains(session.ansiPanels.command?.trim().toLowerCase())
            ? null
            : (item) {
                final look = item.actions
                    .where((a) => a.key == 'look')
                    .firstOrNull;
                if (look == null) return;
                final command = look.command.isNotEmpty
                    ? look.command
                    : look.operation?.parameters.isEmpty == true
                    ? look.operation!.commandTemplate
                    : '';
                if (command.isNotEmpty) {
                  session.submitPanel(panel, [command]);
                }
              },
      );
    } else if (panel.panelPart == PanelPart.inputTemplate) {
      final input = _inputParts(panel.text);
      content = _InputTemplateView(
        input.$1,
        input.$2,
        (orders) => session.submitPanel(panel, orders),
      );
    } else if (sections != null && body?.catalog != null) {
      final request = panel.catalogRequest;
      if (request == null || !session.catalogLedger.current(request)) {
        content = const _Hint('目录已失效，请重新读取。');
      } else {
        final localGroup = ansiListTarget(request.query);
        final showRaw = localGroup == null;
        final count = sections.length + (showRaw ? 1 : 0);
        final previous = ansiSectionSelection;
        void remember(int index) => ansiSectionSelection = (request, index);
        content = DefaultTabController(
          key: ObjectKey(request),
          length: count,
          initialIndex: identical(previous?.$1, request)
              ? previous!.$2.clamp(0, count - 1)
              : 0,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      labelColor: Jianghu.gold(context),
                      unselectedLabelColor: Jianghu.muted(context),
                      onTap: remember,
                      tabs: [
                        for (final group in sections) Tab(text: group.label),
                        if (showRaw) const Tab(text: '完整原文'),
                      ],
                    ),
                  ),
                  if (localGroup != null)
                    IconButton(
                      tooltip: '编辑分页按钮',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () {
                        final index = ansiGroups.indexWhere(
                          (g) => g.id == localGroup,
                        );
                        if (index >= 0) _editAnsiGroups(groupIndex: index);
                      },
                    ),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    for (final (index, group) in sections.indexed)
                      Builder(
                        builder: (_) => _presentedBody(
                          [
                            GameEvent(
                              EventKind.panel,
                              '',
                              actions: group.menu,
                              presentation: group.presentation,
                              columns: group.presentation?.columns,
                            ),
                          ],
                          group.subtitle ?? '',
                          key: PageStorageKey((request, group.key)),
                          submit: (orders) {
                            final accepted = submit(orders);
                            if (accepted) remember(index);
                            return accepted;
                          },
                        ),
                      ),
                    if (showRaw)
                      ListView(
                        key: PageStorageKey((request, 'raw')),
                        padding: const EdgeInsets.all(10),
                        children: [
                          GameRichText(body!.catalog!.raw, ansiOnly: true),
                        ],
                      ),
                  ],
                ),
              ),
              ...navigation(
                secondary: [
                  for (final e in events)
                    if (e.panelPart == PanelPart.secondaryActions) ...e.actions,
                ],
              ),
            ],
          ),
        );
      }
    } else if (body?.presentation != null) {
      content = Column(
        children: [
          Expanded(
            child: _presentedBody(
              [
                body!,
                for (final e in events)
                  if (e.panelPart == PanelPart.primaryActions) e,
              ],
              copy,
              key: ObjectKey(panel),
              submit: submit,
            ),
          ),
          ...navigation(
            secondary: [
              for (final e in events)
                if (e.panelPart == PanelPart.secondaryActions) ...e.actions,
            ],
          ),
        ],
      );
    } else if (title == '自动小游戏' &&
        actions.any((action) => action.command.startsWith('_ansi_shooter'))) {
      content = Column(
        children: [
          Expanded(
            child: _interactionBody(
              const [],
              copy,
              topics: false,
              key: ValueKey('ansi-task-log-$title'),
              submit: submit,
            ),
          ),
          _PaperPager(actions, submit, fit: true),
        ],
      );
    } else {
      content = LayoutBuilder(
        builder: (context, box) {
          final layout = _actionPage(box, actions);
          final perPage =
              !topics && !session.ansiPanels.literal && actions.length > 8
              ? layout.capacity
              : math.max(1, actions.length);
          final pages = math.max(1, (actions.length / perPage).ceil());
          final page = ansiPanelPage.clamp(0, pages - 1);
          final subset = actions.skip(page * perPage).take(perPage).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _interactionBody(
                  topics || session.ansiPanels.literal
                      ? events
                      : [
                          if (subset.isNotEmpty)
                            GameEvent(
                              EventKind.panel,
                              '',
                              actions: subset,
                              columns: layout.columns,
                            ),
                        ],
                  copy,
                  topics: topics,
                  character:
                      character != null &&
                          (character.hasVitals || character.hasProfile)
                      ? character
                      : null,
                  literal: session.ansiPanels.literal,
                  ownCharacter: ownCharacter,
                  playerList: players,
                  monospace: session.ansiPanels.type == AnsiPanelType.map,
                  key: ValueKey((panel, session.ansiPanels.revision, page)),
                  submit: submit,
                ),
              ),
              if (pages > 1)
                _PaperPager(
                  [
                    GameAction(
                      key: 'prev',
                      label: '上一页',
                      command: page > 0 ? 'prev' : '',
                    ),
                    GameAction(
                      key: 'page',
                      label: '${page + 1}/$pages',
                      command: '',
                    ),
                    GameAction(
                      key: 'next',
                      label: '下一页',
                      command: page + 1 < pages ? 'next' : '',
                    ),
                  ],
                  (orders) {
                    _refresh(
                      () => ansiPanelPage =
                          page + (orders.single == 'prev' ? -1 : 1),
                    );
                    return true;
                  },
                  fit: true,
                ),
              ...navigation(),
            ],
          );
        },
      );
    }
    if (session.canUseAnsiRawPanel(panel)) {
      content = Column(
        children: [
          Expanded(child: content),
          Tooltip(
            message: '本次连接将在见闻显示后续原文，重连后恢复目录。',
            child: TextButton.icon(
              icon: const Icon(Icons.subject),
              label: const Text('改看原文'),
              onPressed: () {
                if (session.useAnsiRawPanel(panel)) {
                  ScaffoldMessenger.of(context).removeCurrentSnackBar();
                } else {
                  _commandRejected('当前信笺已更新，请查看新的回包。');
                }
              },
            ),
          ),
        ],
      );
    }
    return (
      title,
      content,
      panel.inventory != null || session.ansiPanels.type == AnsiPanelType.map
          ? _PaperKind.collection
          : players ||
                topics ||
                !session.ansiPanels.literal && actions.length > 8
          ? _PaperKind.directory
          : _PaperKind.detail,
    );
  }
}
