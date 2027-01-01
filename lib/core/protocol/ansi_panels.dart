// [INPUT]: ANSI 查询、本人标识、会话频道分类、房间代次与服务端声明的操作。
// [OUTPUT]: 共享面板与目录。询问和选物过滤前置提示，询问另过滤单独回显。
// [POS]: ANSI 收包与通用适配；已迁移命令族的完整回包保留原文。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import '../ansi_adapter_rules.dart';
import 'ansi_rendition.dart';
import '../ansi_filters.dart';
import 'ansi_chat.dart';
import 'ansi_environment.dart';
import 'ansi_actor.dart';
import 'ansi_inquiry.dart';
import 'ansi_items.dart';
import 'ansi_map.dart';
import 'ansi_commerce.dart';
import 'ansi_skills.dart';
import 'ansi_players.dart';
import 'ansi_declared_actions.dart';
import 'ansi_dongtian.dart';

enum AnsiPanelType {
  text,
  environment,
  inventory,
  character,
  skills,
  players,
  map,
  commerce,
  activation,
}

class AnsiPanels {
  ChatCategory? Function(String) channelOf = ansiChatCategory;
  List<GameAction> Function(String target, bool vendor)? actorActions;
  List<AnsiStorageDefinition> storageDefinitions = const [];
  static bool isSection(GameAction action) => action.key.startsWith('section-');

  static const _notifications = AnsiFilterOptions(
    rewards: true,
    questions: true,
    battle: true,
  );
  var _messages = AnsiMessageFilter(_notifications);
  String? command;
  String title = '';
  AnsiPanelType type = AnsiPanelType.text;
  final lines = <String>[];
  bool waiting = false;
  bool requireBody = false;
  int revision = 0;
  bool literal = true;
  String tail = '';
  bool paging = false;
  String? failure;
  String? _confirmationPrompt;
  String? get confirmationPrompt => _confirmationPrompt;
  bool _confirmationIncomplete = false;
  bool get canAnswerConfirmation =>
      confirmationPrompt != null && !_confirmationIncomplete;
  int _characters = 0;
  int sourceRoomRevision = 0;
  List<GameAction> relatedActions = const [];
  List<GameAction> navigation = const [];
  static final _sgr = RegExp(r'\x1b\[[0-9;]*m');
  static final _id = RegExp(
    r'^\s*(?:[\d]+[.、)]\s*)?(.{1,100}?)\s*[(（]([A-Za-z][A-Za-z0-9_ -]{0,79})[)）]\s*(?:\S.*)?$',
  );
  static final _dataRow = RegExp(
    r'^[┃║│｜┏┓┗┛┌┐└┘╔╗╚╝]|'
    r'^(?:第[一二三四五六七八九十百\d]+条|[0-9]+[.、)])\s*[:：]?|'
    r'^[〖【](?:姓名|名字|气血|体力|内力|精神|精力|法力|潜能|经验|武学|修为|道行|修炼)[〗】]|'
    r'^[^()（）\n]{1,100}[(（][A-Za-z][A-Za-z0-9_ -]{0,79}[)）]\s*(?:$|[:：┃║│｜×\d])',
  );

  // 名册身份与线路命令分开。携带目标的查询保留完整参数。
  static String catalogKey(String order) =>
      switch (order.trim().toLowerCase()) {
        'i' || 'i2' || 'inv' || 'inventory' || 'jsoninv full' => 'inventory',
        'skills' => 'skills',
        'enable ?' => 'enable ?',
        _ => order,
      };

  static AnsiPanelType? classify(String order) {
    if (_storageCommand(order) != null) {
      return AnsiPanelType.inventory;
    }
    return switch (order.trim().split(RegExp(r'\s+')).first.toLowerCase()) {
      'set' || 'unset' => AnsiPanelType.environment,
      'inventory' ||
      'inv' ||
      'i' ||
      'i2' ||
      'jsoninv' ||
      'ulist' ||
      'qlist' ||
      'mlist' => AnsiPanelType.inventory,
      'score' || 'hp' => AnsiPanelType.character,
      'skills' => AnsiPanelType.skills,
      'who' || 'look' => order.trim() == 'look' ? null : AnsiPanelType.players,
      'map' || 'maphere' => AnsiPanelType.map,
      'shop' || 'list' || 'buy' => AnsiPanelType.commerce,
      'enable' || 'prepare' || 'bei' => AnsiPanelType.activation,
      'chskill' => AnsiPanelType.skills,
      'ask' || 'apprentice' => AnsiPanelType.text,
      _ =>
        AnsiDeclaredActions.titleOf(order) != null ? AnsiPanelType.text : null,
    };
  }

  static String? _storageCommand(String? order) {
    final command = order == null ? null : AnsiItems.containerCommand(order);
    return command?.substring('look '.length);
  }

  AnsiStorageDefinition? _configuredStorage(String? order) {
    if (order == null) return null;
    final normalized = normalizeAdapterCommand(order);
    return storageDefinitions
        .where(
          (storage) => normalizeAdapterCommand(storage.command) == normalized,
        )
        .firstOrNull;
  }

  String? _storageKind(String? order) =>
      _configuredStorage(order)?.kind ?? _storageCommand(order);

  void begin(
    String order, {
    String? heading,
    int roomRevision = 0,
    List<GameAction> related = const [],
    Iterable<String> selfNames = const [],
  }) {
    _messages = AnsiMessageFilter(
      _notifications.copyWith(selfNames: selfNames.join(',')),
    );
    command = order;
    type = classify(order) ?? AnsiPanelType.text;
    title =
        heading ??
        switch (type) {
          AnsiPanelType.environment => '环境变量',
          AnsiPanelType.inventory =>
            _configuredStorage(order)?.name ??
                (_storageKind(order) != null
                    ? AnsiItems.containerTitle(_storageKind(order)!)
                    : '行囊'),
          AnsiPanelType.character => '人物属性',
          AnsiPanelType.skills => '技能列表',
          AnsiPanelType.players => order.startsWith('look ') ? '查看' : '江湖道友',
          AnsiPanelType.map => '舆图',
          AnsiPanelType.activation =>
            order.startsWith('enable') ? '当前激发' : '当前备招',
          AnsiPanelType.commerce =>
            order.startsWith('list')
                ? '商人物品'
                : order.startsWith('buy ')
                ? '购买回执'
                : '随身商店',
          _ => AnsiDeclaredActions.titleOf(order) ?? '江湖互动',
        };
    lines.clear();
    failure = null;
    _confirmationPrompt = null;
    _confirmationIncomplete = false;
    _characters = 0;
    tail = '';
    paging = false;
    waiting = true;
    requireBody = false;
    literal = true;
    revision++;
    sourceRoomRevision = roomRevision;
    relatedActions = related;
    navigation = const [];
  }

  String get source {
    if (tail.isEmpty || isPrompt(tail)) return lines.join('\n');
    return lines.isEmpty ? tail : '${lines.join('\n')}\n$tail';
  }

  static final _confirmation = RegExp(
    r'^(?:确定|确实|确认|是否|你(?:确定|是否|想|要)|要不要|真的).{0,800}'
    r'[（(\[]\s*y\s*[/／]\s*n\s*[)）\]]\s*[:：]?$',
    caseSensitive: false,
  );

  static String? _question(String raw) {
    var last = raw.trim();
    final newline = last.lastIndexOf('\n');
    if (newline >= 0) last = last.substring(newline + 1).trim();
    return _confirmation.hasMatch(last) ? last : null;
  }

  bool followConfirmation(String plain, {required bool tail}) {
    if (confirmationPrompt == null) return false;
    final text = plain.trim();
    if (text.isEmpty) return false;
    if (text == '>') {
      _confirmationPrompt = null;
      this.tail = '';
      failure = '服务端已撤回问询，确认指令未发送。';
    } else {
      final question = _question(
        text.startsWith('>') ? text.substring(1) : text,
      );
      _confirmationIncomplete =
          tail && question == null && channelOf(text) == null;
      if (question == null || question == confirmationPrompt) return false;
      _confirmationPrompt = question;
      this.tail = question;
    }
    revision++;
    return true;
  }

  bool get documentQuery => command != null && type == AnsiPanelType.text;

  bool get characterInspection =>
      AnsiActor.targetOf(command, {'look', 'hp', 'score'}) != null &&
      AnsiActor.living(source);

  String? _queryText(
    String raw, {
    String? visible,
    required bool commit,
    required bool finishPrompt,
  }) {
    var plain = (visible ?? AnsiRendition.text(raw)).trimLeft();
    if (plain.startsWith('>') &&
        (requireBody &&
                lines.every((row) => AnsiRendition.text(row).trim().isEmpty) ||
            command?.startsWith('ask ') == true &&
                AnsiInquiry.awaitingBody(command, lines.join('\n')))) {
      do {
        plain = plain.substring(1).trimLeft();
        raw = raw.replaceFirst('>', '');
      } while (plain.startsWith('>'));
      if (plain.isEmpty) return null;
    }
    if (plain.startsWith('>') && plain.trimRight() != '>') {
      if (lines.any((line) => AnsiRendition.text(line).trim().isNotEmpty)) {
        if (finishPrompt) waiting = false;
        return null;
      }
      raw = raw.replaceFirst('>', '');
      plain = plain.substring(1).trimLeft();
    }
    // 表格、可靠技能行和查看介绍不是战斗叙述，名称可以包含“一剑”。
    final channel = channelOf(plain);
    if (channel == null &&
        (_dataRow.hasMatch(plain) ||
            type == AnsiPanelType.skills && AnsiActor.skill(raw) != null ||
            command?.startsWith('look ') == true &&
                RegExp(r'^(?:[他她它这那此该]|使用|装备|穿戴|佩戴|持有|修炼|说明|效果)')
                    .hasMatch(plain))) {
      if (commit) _messages.clear();
      return raw;
    }
    final accepted = _messages.accepts(plain, commit: commit);
    return accepted && channel == null ? raw : null;
  }

  bool line(String raw, {String? visible, bool finishPrompt = true}) {
    if (!waiting) return false;
    final text = _queryText(
      raw,
      visible: visible,
      commit: true,
      finishPrompt: finishPrompt,
    );
    tail = '';
    if (text == null) return false;
    if (isPrompt(text)) {
      if (finishPrompt) waiting = false;
      return true;
    }
    if (lines.length >= 1200 || _characters + text.length > 1024 * 1024) {
      failure = '回包超过 1200 行或 1 MiB，原文仍保留在见闻。';
      waiting = false;
      return false;
    }
    lines.add(text);
    _characters += text.length;
    _confirmationPrompt = _question(AnsiRendition.text(text));
    if (confirmationPrompt != null) waiting = false;
    if (isPager(text)) {
      paging = true;
      waiting = false;
    }
    return true;
  }

  bool updateTail(String raw, {bool finishPrompt = true}) {
    if (!waiting) return false;
    final text = _queryText(raw, commit: false, finishPrompt: finishPrompt);
    tail = text == null || isPrompt(text) ? '' : text;
    if (text == null) return false;
    _confirmationPrompt = _question(AnsiRendition.text(tail));
    if ((isPrompt(text) && finishPrompt) ||
        isPager(text) ||
        confirmationPrompt != null) {
      paging = isPager(text);
      waiting = false;
    }
    return true;
  }

  bool isPrompt(String raw) => raw.replaceAll(_sgr, '').trim() == '>';
  bool isPager(String raw) =>
      RegExp(r'未完继续|q 离开.*前一页').hasMatch(raw.replaceAll(_sgr, ''));

  List<CatalogEntry> get overviewFacts =>
      command == 'dongtian' ? AnsiDongtian.overview(lines) : const [];

  List<GameEvent> snapshot({
    AnsiEnvironment? environment,
    bool overviewOnly = false,
    List<GameAction> exits = const [],
    AnsiSkills? skills,
    Set<String> vendors = const {},
    List<GameAction> inquiries = const [],
  }) {
    navigation = const [];
    final source = this.source;
    if (failure != null) {
      return [
        GameEvent(
          EventKind.panel,
          '$title\n$source\n读取失败：$failure',
          panelPart: PanelPart.body,
        ),
      ];
    }
    if (waiting) {
      if (command == 'dongtian' && lines.isNotEmpty) {
        final preview = AnsiDongtian.preview(title, source, lines);
        if (preview != null) return preview;
      }
      return [
        GameEvent(
          EventKind.panel,
          '$title\n${source.isEmpty ? '正在读取…' : source}',
          panelPart: PanelPart.body,
        ),
      ];
    }
    try {
      return _completed(
        source,
        environment,
        exits,
        skills,
        vendors,
        inquiries,
        overviewOnly,
      );
    } on FormatException catch (error) {
      failure = error.message;
      return [
        GameEvent(
          EventKind.panel,
          '$title\n$source\n目录不可操作：${error.message}',
          panelPart: PanelPart.body,
        ),
      ];
    }
  }

  List<GameEvent> _completed(
    String source,
    AnsiEnvironment? environment,
    List<GameAction> exits,
    AnsiSkills? skills,
    Set<String> vendors,
    List<GameAction> inquiries,
    bool overviewOnly,
  ) {
    if (confirmationPrompt case final question?) {
      return [
        GameEvent(
          EventKind.panel,
          question,
          panelPart: PanelPart.body,
          confirmation: GameConfirmation(
            question,
            ['_ansi_confirm $revision y'],
            '_ansi_confirm $revision n',
            false,
            '',
          ),
        ),
      ];
    }
    if (command != null && AnsiDeclaredActions.requiresAdapter(command!)) {
      if (command == 'dongtian' && paging) {
        final preview = AnsiDongtian.preview(title, source, lines);
        if (preview != null) return preview;
      }
      return [
        GameEvent(
          EventKind.panel,
          '$title\n$source',
          panelPart: PanelPart.body,
        ),
      ];
    }
    if (type == AnsiPanelType.players &&
        command!.trim().split(RegExp(r'\s+')).first.toLowerCase() == 'who') {
      final players = AnsiPlayers.events(
        source.split('\n').where((line) => !isPager(line)).join('\n'),
        title,
        progress: RegExp(r'未完继续\s*(\d{1,3}%)')
            .firstMatch(AnsiRendition.text(source))?[1],
      );
      if (players != null) return players;
    }
    {
      final inquiry = AnsiInquiry.events(
        command ?? '',
        source,
        sourceRoomRevision,
      );
      if (inquiry != null) {
        title = inquiry.first.text.split('\n').first;
        return inquiry;
      }
    }
    if (type == AnsiPanelType.activation && skills != null) {
      final events = skills.enableEvents(command!, source);
      if (events != null) {
        title = events.first.text.split('\n').first;
        return events;
      }
    }
    if (type == AnsiPanelType.commerce) {
      final catalog = AnsiCommerce.read(command!, source);
      if (catalog != null) {
        title = catalog.title;
        navigation = catalog.navigation;
        return catalog.events;
      }
    }
    if (type == AnsiPanelType.environment &&
        environment != null &&
        !environment.waiting &&
        environment.error == null) {
      literal = false;
      return [
        GameEvent(
          EventKind.panel,
          '环境变量\n选择变量查看或修改。',
          panelPart: PanelPart.body,
        ),
        GameEvent(
          EventKind.panel,
          '',
          panelPart: PanelPart.primaryActions,
          columns: 3,
          actions: [
            for (final e in environment.values.entries)
              GameAction(
                key: e.key,
                label: e.key,
                subtitle: e.value,
                command: '_ansi_env_item ${e.key}',
              ),
            const GameAction(
              key: 'add',
              label: '新增变量',
              command: '_ansi_env_add',
            ),
            const GameAction(key: 'refresh', label: '刷新列表', command: 'set'),
          ],
        ),
      ];
    }
    final actions = <GameAction>[...relatedActions];
    if (type == AnsiPanelType.skills) {
      actions.addAll(const [
        GameAction(key: 'enable', label: '查看激发', command: 'enable'),
        GameAction(key: 'prepare', label: '查看准备', command: 'prepare'),
      ]);
    }
    if (type == AnsiPanelType.activation) {
      actions.addAll(const [
        GameAction(key: 'enable', label: '查看激发', command: 'enable'),
        GameAction(key: 'available', label: '可用激发', command: 'enable ?'),
        GameAction(key: 'prepare', label: '查看准备', command: 'prepare'),
        GameAction(key: 'skills', label: '返回技能列表', command: 'skills'),
      ]);
    }
    final person = AnsiActor.targetOf(command, {'look', 'hp', 'score'});
    final itemInspection =
        AnsiActor.targetOf(command, {'look'}) != null &&
        !characterInspection &&
        AnsiItems.hasHeading(source, person!);
    if (!itemInspection) {
      actions.removeWhere((action) => action.key == 'get');
    }
    if (person != null &&
        itemInspection &&
        !actions.any((action) => action.entry?.id == person)) {
      final ground = actions.any((action) => action.key == 'get');
      final operations = AnsiItems.operations(person, 0);
      for (final (index, operation) in operations.indexed) {
        if (ground && index != 0) continue;
        if (actions.any((action) => action.label == operation.label)) continue;
        actions.add(
          GameAction(
            key: operation.commandTemplate.split(RegExp(r'\s+')).first,
            label: operation.label,
            command: '',
            operation: operation,
          ),
        );
      }
      if (!actions.any(
        (action) => action.key == 'back' || action.label == '返回行囊',
      )) {
        actions.add(
          const GameAction(key: 'back', label: '返回行囊', command: 'inventory'),
        );
      }
    }
    if (person != null && characterInspection) {
      actions.addAll(
        actorActions?.call(person, vendors.contains(person)) ??
            AnsiActor.actions(
              person,
              sourceRoomRevision,
              vendor: vendors.contains(person),
            ),
      );
    }
    final learn = RegExp(
      r'^learn ([A-Za-z][A-Za-z0-9_-]*) from (.+?)(?: for [0-9]+)?$',
    ).firstMatch(command ?? '');
    if (learn != null &&
        AnsiActor.validTarget(learn[2]!) &&
        source.replaceAll(_sgr, '').contains('请用learnnew这个指令学习')) {
      actions.removeWhere((a) => a.key == 'continue');
      final subject = relatedActions
          .map((a) => a.entry)
          .whereType<CatalogEntry>()
          .firstOrNull;
      final operation = AnsiActor.learning(
        learn[1]!,
        subject?.name ?? learn[1]!,
        learn[2]!,
        'learnnew',
      );
      actions.add(
        GameAction(
          key: 'learnnew',
          label: '改用研习',
          command: '',
          operation: operation,
          entry: subject?.withOperations([
            for (final op in subject.operations)
              if (op.commandTemplate == 'learn ${learn[1]} from ${learn[2]}')
                operation
              else
                op,
          ]),
        ),
      );
    }
    final inventory = <InventoryItem>[];
    final entries = <CatalogEntry>[];
    if (person != null && characterInspection) {
      entries.add(
        CatalogEntry(
          name: AnsiRendition.text(title.split(' · ').first),
          id: person,
          type: '人物',
          detail: source,
          operations: [for (final action in actions) ?action.operation],
        ),
      );
    }
    CatalogSnapshot? catalog;
    if (type == AnsiPanelType.map &&
        const {'map', 'map here', 'maphere', 'maphere -m'}.contains(command)) {
      actions.addAll(exits);
    }
    final copyLines = <String>[];
    final storage = _configuredStorage(command)?.kind;
    final ownInventory =
        type == AnsiPanelType.inventory && _storageKind(command) == null;
    if (storage != null) {
      final bag = AnsiItems.readStorage(source, storage);
      inventory.addAll(bag.items);
      entries.addAll(bag.items.map((item) => item.entry!));
      copyLines.addAll(bag.copy);
    } else if (_storageKind(command) != null) {
      final bag = AnsiItems.readStorage(source, 'bag');
      inventory.addAll(bag.items);
      entries.addAll(bag.items.map((item) => item.entry!));
      copyLines.addAll(bag.copy);
      actions.addAll([
        for (final storage in storageDefinitions)
          GameAction(
            key: storage.id,
            label: storage.name,
            command: storage.command,
          ),
      ]);
    } else if (ownInventory) {
      final bag = AnsiItems.read(source);
      inventory.addAll(bag.items);
      entries.addAll(bag.items.map((item) => item.entry!));
      copyLines.addAll(bag.copy);
    } else if (type == AnsiPanelType.skills &&
            !command!.startsWith('chskill ') ||
        type == AnsiPanelType.players && !command!.startsWith('look ')) {
      final teacher = AnsiActor.skillTeacher(command, source);
      final rows = type == AnsiPanelType.skills
          ? [
              for (final line in AnsiActor.skillLines(source))
                (line, AnsiActor.skill(line)),
            ]
          : [for (final line in source.split('\n')) (line, null)];
      final seen = <String>{}, duplicate = <String>{};
      for (final (_, row) in rows) {
        if (row != null && !seen.add(row.id.toLowerCase())) {
          duplicate.add(row.id.toLowerCase());
        }
      }
      for (final (line, row) in rows) {
        if (type == AnsiPanelType.skills) {
          if (row == null || duplicate.contains(row.id.toLowerCase())) {
            final copy = AnsiActor.skillCopy(line);
            if (copy.isNotEmpty) copyLines.add(copy);
          } else {
            final action = AnsiActor.skillAction(row, teacher);
            entries.add(action.entry!);
            actions.add(action);
          }
          continue;
        }
        final clean = line
            .replaceAll(_sgr, '')
            .replaceAll(RegExp(r'^[┃║│]\s*|\s*[┃║│]$'), '');
        final match = _id.firstMatch(clean);
        if (match == null) {
          copyLines.add(line);
          continue;
        }
        final id = match.group(2)!.trim();
        actions.add(
          GameAction(
            key: '$id-${actions.length}',
            label: match.group(1)!.trim(),
            subtitle: id,
            command: 'look $id',
          ),
        );
      }
    } else if (type == AnsiPanelType.map) {
      catalog = AnsiMap.read(source, title);
      final marked = catalog?.entries
          .where((room) => room.status == '当前位置')
          .toList();
      if (marked != null && marked.length == 1) {
        copyLines.add('当前位置：${marked.single.name}');
      }
      copyLines.add(source);
    } else if (documentQuery) {
      final menu = AnsiDeclaredActions.read(command!, source);
      copyLines.add(menu.body);
      actions.addAll(menu.actions);
      if (menu.catalog.entries.isNotEmpty ||
          menu.catalog.operations.isNotEmpty) {
        catalog = menu.catalog;
      }
    } else {
      copyLines.add(source);
    }
    final structuredInventory =
        ownInventory || storage != null || _storageCommand(command) != null;
    if (catalog == null &&
        (structuredInventory ||
            entries.isNotEmpty ||
            actions.any((a) => a.operation != null))) {
      catalog = CatalogSnapshot(
        title: title,
        raw: source,
        entries: entries,
        operations: [for (final action in actions) ?action.operation],
      );
    }
    if (person != null &&
        !characterInspection &&
        relatedActions.any((a) => a.key == 'wear') &&
        source.trim().isNotEmpty) {
      copyLines
        ..clear()
        ..add(AnsiItems.detail(source, title, person));
    }
    // 只用回包中的可靠技能代号。自身武学不补请教师长。
    return [
      GameEvent(
        EventKind.panel,
        '$title\n${copyLines.join('\n')}',
        panelPart: PanelPart.body,
        catalog: catalog,
        inventory: structuredInventory ? inventory : null,
      ),
      if (person != null && characterInspection)
        GameEvent(
          EventKind.panel,
          '',
          panelPart: PanelPart.primaryActions,
          columns: 1,
          actions: [
            ...inquiries,
            GameAction(
              key: 'ask_manual',
              label: '自定话题',
              command: '',
              operation: CatalogOperation(
                label: '自定话题',
                commandTemplate: 'ask $person about {话题}',
                parameters: [CatalogParameter(name: '话题')],
              ),
            ),
          ],
        ),
      if (actions.isNotEmpty)
        GameEvent(
          EventKind.panel,
          '',
          panelPart: person != null && characterInspection
              ? PanelPart.secondaryActions
              : PanelPart.primaryActions,
          columns: type == AnsiPanelType.skills ? 2 : 4,
          actions: actions,
        ),
      if (type == AnsiPanelType.skills)
        const GameEvent(
          EventKind.panel,
          '',
          columns: 2,
          panelPart: PanelPart.secondaryActions,
          actions: [
            GameAction(key: 'auto', label: '自动招式', command: '_ansi_skill_auto'),
          ],
        ),
    ];
  }

  void clear() {
    failure = null;
    _confirmationPrompt = null;
    _confirmationIncomplete = false;
    _characters = 0;
    command = null;
    title = '';
    type = AnsiPanelType.text;
    literal = true;
    lines.clear();
    tail = '';
    paging = false;
    waiting = false;
    relatedActions = const [];
    navigation = const [];
    sourceRoomRevision = 0;
    revision++;
  }
}
