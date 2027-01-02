// [INPUT]: GameSession 的互动区段、原始命令及当前视口。
// [OUTPUT]: 按内容选择信笺宽度、ZJ 正文和共享操作网格。
// [POS]: ZJ 与 ANSI 复用正文和操作网格；ANSI 本地目录动作直接路由会话以保留新面板。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

enum _PaperKind { detail, directory, collection }

extension _WorkspaceInteraction on _WorkspaceState {
  Widget _serverCard({required bool narrow}) {
    final session = widget.session;
    final panel = session.panel!;
    final form =
        panel.confirmation != null ||
        panel.panelPart == PanelPart.inputTemplate;
    final (title, content, kind) = session.isAnsi
        ? _ansiPanelContents(panel)
        : _zjPanelContents(panel);
    return _paperCard(
      key: const ValueKey('server-interaction-card'),
      title: title,
      content: content,
      width: form
          ? 470
          : switch (kind) {
              _PaperKind.detail => 640,
              _PaperKind.directory => 760,
              _PaperKind.collection => 820,
            },
      close: session.dismissPanel,
      form: form,
      narrow: narrow,
      expanded: panelExpanded,
      onExpand: narrow
          ? null
          : () => _refresh(() => panelExpanded = !panelExpanded),
    );
  }

  (String, Widget, _PaperKind) _zjPanelContents(GameEvent panel) {
    final session = widget.session;
    final events = session.panelOutput;
    final body = events
        .where((event) => event.panelPart == PanelPart.body)
        .firstOrNull;
    final topics = events.any(
      (event) =>
          event.panelPart == PanelPart.primaryActions &&
          event.actions.any(
            (action) =>
                action.command.startsWith('ask ') &&
                action.command.contains(' about '),
          ),
    );
    final bag =
        panel.inventory != null ||
        events.any((event) => event.panelPart == PanelPart.inventoryCategories);
    final titleCategories = events
        .where(
          (event) =>
              event.code == 8 &&
              event.actions.isNotEmpty &&
              event.actions.every(
                (action) => action.command.startsWith('querytitles category '),
              ),
        )
        .firstOrNull;
    final titles = titleCategories != null;
    final origin = session.panelCommand ?? '';
    final inspecting = RegExp(r'^look\s+(.+)$').firstMatch(origin);
    final selfProfile = session.isOwnCharacterQuery(origin);
    final target = inspecting?.group(1)?.trim() ?? '';
    final targetIsPlayer = target.startsWith('/clone/user/');
    final npc = inspecting != null && !targetIsPlayer;
    final sheet = selfProfile || targetIsPlayer
        ? _CharacterSheet(body?.text ?? '')
        : null;
    final characterSheet =
        sheet != null &&
            (sheet.hasProfile ||
                sheet.hasVitals ||
                targetIsPlayer && sheet.name != null)
        ? sheet
        : null;
    final (heading, panelCopy) = _splitInteractionHeading(
      body?.text ?? '',
      keepProse: topics,
    );
    final meridians = panel.meridians;
    final input = panel.panelPart == PanelPart.inputTemplate
        ? _inputParts(panel.text)
        : ('', '');
    final (inputHeading, inputCopy) = _splitInteractionHeading(input.$1);
    final title = switch (panel.kind) {
      EventKind.equipment => '装备',
      EventKind.meridians => '经脉',
      _ => switch (panel.panelPart) {
        PanelPart.inputTemplate => inputHeading ?? '江湖问答',
        PanelPart.scroll => '江湖长卷',
        PanelPart.map => '舆图',
        _ when titles => heading ?? '称号',
        _ when bag => '行囊',
        _ when panel.confirmation != null => '确认行事',
        _ when panel.code == 20 => '选择操作',
        _ when characterSheet != null =>
          characterSheet.hasVitals && !characterSheet.hasProfile
              ? '健康状态'
              : '综合属性',
        _ when npc =>
          _npcHeading(target, body?.text ?? '') ?? heading ?? '查看人物',
        _ => heading ?? (topics ? '人物互动' : '互动'),
      },
    };
    final copy = meridians == null && panel.kind == EventKind.equipment
        ? _equipmentDescription(body?.text ?? panel.text)
        : !npc && heading == title
        ? panelCopy
        : body?.text ?? '';
    final kind = bag || titles || panel.panelPart == PanelPart.map
        ? _PaperKind.collection
        : topics
        ? _PaperKind.directory
        : _PaperKind.detail;
    bool activate(List<String> orders) => _submitAction(orders, parent: panel);
    final Widget content = switch (panel.panelPart) {
      PanelPart.inputTemplate => _InputTemplateView(
        inputCopy,
        input.$2,
        (orders) => session.submitPanel(
          panel,
          orders,
          echo: !_sensitivePrompt('${input.$1} ${input.$2}'),
        ),
        sensitive: _sensitivePrompt('${input.$1} ${input.$2}'),
        key: ObjectKey(panel),
      ),
      PanelPart.map => _RegionMapView(session, panel, key: ObjectKey(panel)),
      PanelPart.scroll => _readingCard(panel),
      _ when titleCategories != null => _TitleSheet(
        categories: titleCategories,
        entries: events.where((event) => event.code == 9).toList(),
        copy: copy,
        submit: activate,
        openMenu: _openActionMenu,
      ),
      _ when panel.inventory != null => _InventoryView(
        key: ObjectKey(panel.inventory),
        items: panel.inventory!,
        submit: activate,
        openMenu: _openActionMenu,
      ),
      _ when panel.confirmation != null => _ConfirmView.server(session, panel),
      _ when bag => _ServerBag(events, activate, openMenu: _openActionMenu),
      _ when meridians != null => _MeridianSheet(meridians),
      _ when panel.kind == EventKind.equipment => _EquipmentSheet(
        events,
        activate,
      ),
      _ => _interactionBody(
        events,
        copy,
        topics: topics,
        character: characterSheet,
        ownCharacter: selfProfile,
        key: ObjectKey(panel),
        submit: activate,
        openMenu: _openActionMenu,
      ),
    };
    return (title, content, kind);
  }

  String? _npcHeading(String target, String raw) {
    final replyName = RegExp(r'^\s*([^/\n(（<>]{1,24})\s*[(（][\w -]+[)）]')
        .firstMatch(visibleText(raw))
        ?.group(1)
        ?.trim();
    if (replyName != null && replyName.isNotEmpty) return replyName;
    final label = widget.session.objects
        .where((object) {
          final command = object.command;
          return object.key == target ||
              command.trim() == target ||
              widget.session.ansiActorTarget(command) == target;
        })
        .firstOrNull
        ?.label;
    final name = visibleText(label ?? '').trim();
    return name.isNotEmpty && !name.startsWith('/') ? name : null;
  }

  // 只提升短题名。含标点、字段或富文本控件的说明保留在正文。
  (String?, String) _splitInteractionHeading(
    String raw, {
    bool keepProse = false,
  }) {
    final lines = raw.replaceAll(r'$br#', '\n').split(RegExp(r'\r?\n'));
    final index = lines.indexWhere(
      (line) => visibleText(line).trim().isNotEmpty,
    );
    if (index < 0) return (null, raw);
    final first = lines[index];
    final plain = visibleText(first).trim();
    // 区服商店用疏排方括号做匾额。金额、属性字段和链接仍留在正文。
    final plaque = RegExp(
      r'^【\s{2,}([\p{L}\s]+?)\s{2,}】$',
      unicode: true,
    ).firstMatch(plain)?[1];
    final title = plaque == null
        ? plain.replaceFirst(RegExp(r'[：:]$'), '')
        : plaque.replaceAll(RegExp(r'\s+'), '');
    if (title.characters.length > 22 ||
        title.isEmpty ||
        keepProse ||
        _PanelCopy._rule.hasMatch(title) ||
        RegExp(r'[。！？，、；：,.!?;<【〖]|^[/\[]').hasMatch(title) ||
        RegExp(
          r'!\[|\x1b\[(?:u:|p:|img:|&)',
          caseSensitive: false,
        ).hasMatch(first)) {
      return (null, raw);
    }
    return (
      title,
      lines.skip(index + 1).skipWhile((line) => line.trim().isEmpty).join('\n'),
    );
  }

  Widget _readingCard(GameEvent panel) {
    final session = widget.session;
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: ObjectKey(panel),
            padding: const EdgeInsets.all(12),
            children: [_rich(panel.text)],
          ),
        ),
        const Divider(height: 1),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 4,
          children: [
            for (final action in session.scrollActions)
              TextButton(
                onPressed: () => session.turnPage(panel, action.command),
                child: Text(action.label),
              ),
            TextButton(
              onPressed: session.dismissPanel,
              child: const Text('结束'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _interactionBody(
    List<GameEvent> events,
    String copy, {
    required bool topics,
    bool literal = false,
    bool monospace = false,
    _CharacterSheet? character,
    bool ownCharacter = false,
    bool playerList = false,
    Key? key,
    required _SubmitOrders submit,
    void Function(GameAction)? openMenu,
  }) {
    final session = widget.session;
    final shown = events.where((event) => event.actions.isNotEmpty).toList()
      ..sort(
        (a, b) => (a.panelPart == PanelPart.secondaryActions ? 1 : 0).compareTo(
          b.panelPart == PanelPart.secondaryActions ? 1 : 0,
        ),
      );
    Widget section(GameEvent event, {int? columns, String? title}) {
      final sectionTitle =
          title ??
          (event.actions.any(
                (action) => const {'kill', 'fight'}.contains(action.key),
              )
              ? '人物操作'
              : null);
      final labels = event.actions.map(
        (action) => visibleText(action.label).trim(),
      );
      final shortActions =
          event.presentation == null &&
          event.actions.length >= 3 &&
          event.actions.every((action) => action.subtitle == null) &&
          labels.every(
            (label) => !label.contains('\n') && label.characters.length <= 6,
          );
      final brief =
          shortActions && labels.every((label) => label.characters.length <= 3);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          if (sectionTitle != null) _PanelCaption(sectionTitle),
          _InteractionGrid(
            event,
            submit,
            openMenu: openMenu,
            columns: columns ?? (shortActions ? 4 : event.columns),
            compact: shortActions,
            minCellWidth: topics
                ? 72
                : brief
                ? 52
                : shortActions
                ? 62
                : playerList
                ? 180
                : 86,
          ),
        ],
      );
    }

    if (character != null) {
      final statusOnly = character.hasVitals && !character.hasProfile;
      final ownName = ownCharacter
          ? widget.session.statusValues
                .where(
                  (item) => const {'姓名', '名字', '角色名'}.any(item.name.startsWith),
                )
                .firstOrNull
                ?.value
          : null;
      return ListView(
        key: key,
        padding: EdgeInsets.zero,
        children: [
          _CharacterHeading(
            name:
                character.name ??
                (ownName == null ? '行者' : visibleText(ownName)),
            portrait: ownCharacter
                ? _avatar(size: 36)
                : Icon(
                    Icons.person_outline,
                    size: 36,
                    color: Jianghu.muted(context),
                  ),
            onOpenFolio: ownCharacter
                ? () {
                    widget.session.dismissPanel();
                    final template = statusOnly
                        ? FolioTabTemplate.vitals
                        : FolioTabTemplate.profile;
                    final tab = characterFolio.visibleTabs
                        .where((item) => item.template == template)
                        .firstOrNull;
                    if (tab == null) {
                      characterFolio.open(refresh: false);
                    } else {
                      characterFolio.openFromPanel(
                        command: tab.command,
                        rawText: copy,
                      );
                    }
                  }
                : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
            child: _CharacterSections(
              character,
              vitals: statusOnly,
              onCommand: (order) => submit([order]),
            ),
          ),
          if (shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Column(
                spacing: 6,
                children: [for (final event in shown) section(event)],
              ),
            ),
        ],
      );
    }
    // 技能与激发目录是完整的主内容，不再套用人物互动的左窄栏。
    // 左栏会把门类卡片压成单列，并留下大块空白，窄窗和横屏都会失真。
    final skillPanel =
        session.isAnsi &&
        const {
          AnsiPanelType.skills,
          AnsiPanelType.activation,
        }.contains(session.ansiPanels.type);
    if (skillPanel) {
      return ListView(
        key: key,
        padding: const EdgeInsets.fromLTRB(8, 7, 8, 10),
        children: [
          if (visibleText(copy).trim().isNotEmpty) ...[
            _PanelCopy(copy, onCommand: (order) => submit([order])),
            if (shown.isNotEmpty) const SizedBox(height: 10),
          ],
          if (shown.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                for (final event in shown)
                  section(
                    event,
                    columns: event.panelPart == PanelPart.secondaryActions
                        ? 2
                        : 4,
                  ),
              ],
            ),
        ],
      );
    }
    final primaryEvents = shown
        .where((event) => event.panelPart == PanelPart.primaryActions)
        .toList();
    final secondaryEvents = shown
        .where((event) => event.panelPart != PanelPart.primaryActions)
        .toList();
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final event in primaryEvents)
          section(
            event,
            columns: event.columns ?? 1,
            title: topics ? '问答话题' : null,
          ),
      ],
    );
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [for (final event in secondaryEvents) section(event)],
    );
    final actions = primaryEvents.isNotEmpty && secondaryEvents.isNotEmpty
        ? _PanelColumns(side: side, main: main)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [for (final event in shown) section(event)],
          );
    return ListView(
      key: key,
      padding: const EdgeInsets.fromLTRB(8, 7, 8, 10),
      children: [
        if (visibleText(copy).trim().isNotEmpty) ...[
          if (literal)
            if (monospace)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: GameRichText(
                  copy,
                  ansiOnly: true,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    fontFamily: 'monospace',
                  ),
                ),
              )
            else
              _PanelCopy(copy, ansiOnly: true)
          else
            _PanelCopy(copy, onCommand: (order) => submit([order])),
          if (shown.isNotEmpty) const SizedBox(height: 10),
        ],
        if (shown.isNotEmpty) actions,
      ],
    );
  }

  void _openActionMenu(GameAction action) {
    final session = widget.session;
    final parent = session.panel;
    if (parent == null) return;
    final menu = GameEvent(EventKind.panel, '', actions: action.menu);
    _refresh(() {
      subPanel = (
        title: '选择操作',
        width: 640,
        content: _interactionBody(
          [menu],
          '',
          topics: false,
          submit: (orders) {
            _closeSub();
            return _submitAction(orders, parent: parent);
          },
        ),
      );
    });
  }

  bool _submitAction(List<String> orders, {GameEvent? parent}) {
    final session = widget.session;
    if (!identical(parent, session.panel)) {
      return _commandRejected('信笺已更新，旧按钮已失效。');
    }
    if (!session.canSend) return _commandRejected('连接不可用，指令未发送。');
    bool send(List<String> lines, {bool echo = true}) => _tryCommand(
      () => parent == null
          ? lines.length == 1 && session.send(lines.single, echo: echo)
          : session.submitPanel(parent, lines, echo: echo),
    );
    if (session.isAnsi &&
        orders.length == 1 &&
        orders.single.startsWith('_ansi_env_')) {
      return _tryCommand(() => session.handleAnsiPanelAction(orders.single));
    }
    // 本地数据可能含下一层购买模板，先分发再判断输入占位符。
    if (session.isAnsi &&
        orders.length == 1 &&
        (orders.single.startsWith('_ansi_') ||
            orders.single.startsWith('_catalog_'))) {
      return _tryCommand(() => session.send(orders.single));
    }
    if (orders case [final template] when template.contains(r'$txt#')) {
      final sensitive = _sensitivePrompt(template);
      _refresh(() {
        subPanel = (
          title: '输入内容',
          width: 470,
          content: _InputTemplateView('', template, (resolved) {
            if (!identical(parent, session.panel)) {
              return _commandRejected('信笺已更新，旧输入已失效。');
            }
            final accepted = send(resolved, echo: !sensitive);
            if (accepted) _closeSub();
            return accepted;
          }, sensitive: sensitive),
        );
      });
      return true;
    }
    return send(orders);
  }

  String _equipmentDescription(String fallback) {
    final title = visibleText(fallback).trim();
    final name = RegExp(r'[\[【](.+?)[\]】]\s*装备了下列物品').firstMatch(title);
    return name == null ? title : '${name.group(1)} 的装备';
  }
}

class _MeridianSheet extends StatelessWidget {
  const _MeridianSheet(this.profile);
  final MeridianProfile profile;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      if (profile.bonuses.isNotEmpty) ...[
        const Text('奇经八脉属性'),
        const SizedBox(height: 10),
        for (final item in profile.bonuses)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(item.$1),
            subtitle: Text(item.$2),
          ),
      ],
      for (final channel in profile.channels) ...[
        Text('[${channel.$1}] 共 ${channel.$2.length} 个穴道'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (name, opened) in channel.$2)
              Chip(
                avatar: Icon(
                  opened ? Icons.check_circle_outline : Icons.circle_outlined,
                  size: 16,
                ),
                label: Text(name),
                backgroundColor: opened
                    ? Theme.of(context).colorScheme.secondaryContainer
                    : Theme.of(context).colorScheme.surfaceContainerLow,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text('已经冲开 ${channel.$3} 个穴道'),
        if (channel.$4.isNotEmpty) ...[
          const SizedBox(height: 8),
          GameRichText(channel.$4),
        ],
      ],
    ],
  );
}

class _EquipmentSheet extends StatelessWidget {
  const _EquipmentSheet(this.events, this.activate);
  final List<GameEvent> events;
  final ValueChanged<List<String>> activate;

  @override
  Widget build(BuildContext context) {
    final slots = <(String, String, GameAction)>[];
    final loose = <GameAction>[];
    final slotLabel = RegExp(r'^[\[【]([^\]】]+)[\]】][：:]\s*(.*)$');
    for (final action in events.expand((e) => e.actions)) {
      final match = slotLabel.firstMatch(visibleText(action.label).trim());
      if (match == null) {
        loose.add(action);
      } else {
        slots.add((match[1]!, match[2]!, action));
      }
    }
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (slots.isNotEmpty)
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (part, item, action) in slots)
                  SizedBox(
                    width: box.maxWidth < 360
                        ? box.maxWidth
                        : (box.maxWidth - 8) / 2,
                    child: OutlinedButton(
                      onPressed: action.command.isEmpty
                          ? null
                          : () => activate([action.command]),
                      child: Column(
                        children: [
                          Text(part),
                          Text(
                            item.isEmpty ? '空' : item,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        for (final action in loose)
          OutlinedButton(
            onPressed: action.command.isEmpty
                ? null
                : () => activate([action.command]),
            child: Text(visibleText(action.label)),
          ),
      ],
    );
  }
}

class _InteractionGrid extends StatelessWidget {
  const _InteractionGrid(
    this.event,
    this.submit, {
    this.columns,
    this.openMenu,
    this.minCellWidth = 110,
    this.compact = false,
  });
  final GameEvent event;
  final _SubmitOrders submit;
  final int? columns;
  final double minCellWidth;
  final bool compact;
  final void Function(GameAction)? openMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final effectiveCompact = compact || box.maxWidth < 340;
        final spacing = effectiveCompact ? 4.0 : 5.0;
        final columns = (this.columns ?? event.columns ?? 2).clamp(
          1,
          ((box.maxWidth + spacing) ~/ (minCellWidth + spacing)).clamp(1, 4),
        );
        final width = (box.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final action in event.actions)
              SizedBox(
                width: width,
                child: OutlinedButton(
                  style: _paperButtonStyle(
                    context,
                    narrow: box.maxWidth < 480,
                    dense: width < 110,
                    compact: effectiveCompact,
                  ),
                  onPressed:
                      action.menu.isNotEmpty &&
                          !action.command.startsWith('_catalog_action ')
                      ? openMenu == null
                            ? null
                            : () => openMenu!(action)
                      : action.command.isEmpty
                      ? null
                      : () => submit([action.command]),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(gameTextSpan(action.label, theme.brightness)),
                      if (action.subtitle case final subtitle?)
                        Text.rich(
                          gameTextSpan(subtitle, theme.brightness),
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

(String, String) _inputParts(String input) {
  final split = input.indexOf(r'$zj#');
  return split < 0
      ? (input, r'$txt#')
      : (input.substring(0, split), input.substring(split + 4));
}

bool _sensitivePrompt(String input) => RegExp(
  r'密码|口令|password|passphrase',
  caseSensitive: false,
).hasMatch(visibleText(input));

String _resolveInputTemplate(String template, String value) {
  if (template.isEmpty) return value;
  return template.contains(r'$txt#')
      ? template.replaceAll(r'$txt#', value)
      : '$template $value';
}

class _InputTemplateView extends StatefulWidget {
  const _InputTemplateView(
    this.prompt,
    this.template,
    this.submit, {
    this.sensitive = false,
    super.key,
  });
  final String prompt, template;
  final bool sensitive;
  final _SubmitOrders submit;

  @override
  State<_InputTemplateView> createState() => _InputTemplateViewState();
}

class _InputTemplateViewState extends State<_InputTemplateView> {
  final input = TextEditingController();

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: input,
      autofocus: true,
      obscureText: widget.sensitive,
      maxLines: 1,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => send(),
      decoration: InputDecoration(
        labelText: widget.sensitive ? '口令' : '输入内容',
        border: const OutlineInputBorder(),
      ),
    );
    final confirm = FilledButton.icon(
      onPressed: send,
      icon: const Icon(Icons.send_outlined),
      label: const Text('确认'),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxHeight < 150;
        return ListView(
          shrinkWrap: true,
          padding: EdgeInsets.all(compact ? 4 : 16),
          children: [
            if (widget.prompt.trim().isNotEmpty) ...[
              Text.rich(
                gameTextSpan(widget.prompt, Theme.of(context).brightness),
              ),
              const SizedBox(height: 12),
            ],
            if (compact)
              Row(
                spacing: 6,
                children: [
                  Expanded(child: field),
                  confirm,
                ],
              )
            else ...[
              field,
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: confirm,
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  void send() {
    final value = input.text;
    if (value.trim().isEmpty || RegExp(r'[\r\n\x00]').hasMatch(value)) return;
    final command = _resolveInputTemplate(widget.template, value);
    if (widget.submit([command])) input.clear();
  }
}
