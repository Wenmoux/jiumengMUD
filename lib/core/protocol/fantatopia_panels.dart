// [INPUT]: 幻想國度结构化快照、场景动作和查看、在线名册文字回包。
// [OUTPUT]: FantatopiaPanels 将本服查询映射为共享信笺、目录和行囊。
// [POS]: 旧梦协议层的本地查询投影，目录代次与发令由会话绑定。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_actor.dart';
import 'ansi_rendition.dart';
import 'fantatopia_projection.dart'
    show fantatopiaActions, fantatopiaAttributes, fantatopiaIdentity;
import 'gmcp_protocol.dart';

abstract final class FantatopiaPanels {
  static String? topicFor(String order) => switch (order.trim().toLowerCase()) {
    'inventory' || 'inv' || 'i' || 'i2' => 'char_inventory',
    'skills' => 'char_skills',
    'score' || 'hp' => 'char_stats',
    'mission' => 'char_missions',
    _ => null,
  };

  static List<GameEvent> project(String topic, Map<String, dynamic> data) {
    try {
      return switch (topic) {
        'char_inventory' => _inventory(data),
        'char_skills' => _skills(data),
        'char_stats' => _stats(data),
        'char_missions' => _missions(data),
        _ => const [],
      };
    } on FormatException {
      return const [];
    }
  }

  static String _text(Object? value) => switch (value) {
    String text when text.length <= 256 => GmcpMessage.cleanText(text),
    num number when number.isFinite => number.toString(),
    _ => '',
  };

  static List<GameEvent> _panel(
    String title,
    String body, {
    String? raw,
    List<InventoryItem>? inventory,
    Iterable<CatalogEntry> entries = const [],
    List<GameAction> actions = const [],
    PanelPresentation? presentation,
  }) => [
    GameEvent(
      EventKind.panel,
      '$title\n$body',
      panelPart: PanelPart.body,
      catalog: CatalogSnapshot(
        title: title,
        raw: raw ?? body,
        entries: entries,
      ),
      inventory: inventory,
      presentation: presentation,
    ),
    if (actions.isNotEmpty)
      GameEvent(
        EventKind.panel,
        '',
        panelPart: PanelPart.primaryActions,
        actions: actions,
        columns: 2,
      ),
  ];

  static List<GameEvent> inspection(
    String name,
    String source,
    GameAction? actor,
  ) => _panel(
    name,
    source,
    actions: [
      if (actor != null)
        for (final action in actor.menu)
          if (!action.command.startsWith('look ')) action,
    ],
  );

  static final _rosterHeader = RegExp(r'^在[線线]\s*[門门]派\s*[帳账][號号]\s*角色');
  static final _border = RegExp(r'^[─━═=\-\s]+$');
  static final _rosterEnd = RegExp(r'^共\s*\d+\s*位玩家在[線线]');
  static final _player = RegExp(
    r'^(\d+(?:[時时]\d+)?分)\s+(\S+)\s+(\S+)\s+(.+?)\s*[(（]([A-Za-z0-9_ -]{1,64})[)）]$',
  );

  static bool rosterComplete(String text) => text
      .split('\n')
      .any((line) => _rosterEnd.hasMatch(AnsiRendition.text(line).trim()));

  static List<GameEvent> roster(String source) {
    final actions = <GameAction>[];
    final copy = <String>[];
    for (final raw in source.split('\n')) {
      final line = AnsiRendition.text(raw).replaceAll('\u00a0', ' ').trim();
      if (line.isEmpty ||
          _rosterHeader.hasMatch(line) ||
          _border.hasMatch(line)) {
        continue;
      }
      final match = line.length <= 512 ? _player.firstMatch(line) : null;
      if (match == null || match[5]!.trim().isEmpty) {
        copy.add(line);
        continue;
      }
      final id = match[5]!.trim();
      actions.add(
        GameAction(
          key: 'player-${actions.length}',
          label: '${match[4]} ($id)',
          subtitle: '${match[1]} · ${match[2]} · ${match[3]}',
          command: 'look $id',
        ),
      );
    }
    return _panel(
      '江湖道友',
      actions.isEmpty
          ? source
          : copy.isEmpty
          ? '在线 ${actions.length} 位'
          : copy.join('\n'),
      raw: source,
      actions: actions,
    );
  }

  static List<GameEvent> _inventory(Map<String, dynamic> data) {
    final rows = data['items'];
    if (rows is! List || rows.length > 1200) return const [];
    final items = <InventoryItem>[];
    for (final row in rows) {
      if (row is! Map) return const [];
      final name = _text(row['name']);
      final key = _text(row['key']);
      final ref = _text(row['ref']);
      final quantity = row['qty'];
      final category = switch (_text(row['category'])) {
        'weapon' => '武器',
        'armor' => '护甲',
        'food' => '食物',
        'medicine' => '药品',
        'book' => '书籍',
        'material' => '材料',
        'consumable' => '消耗品',
        _ => '其他',
      };
      final detail = [
        if (row['equipped'] == true) '已装备',
        if (row['bound'] == true) '已绑定',
        _text(row['slot_zh']),
        _text(row['rarity_zh']),
        _text(row['effect']),
      ].where((part) => part.isNotEmpty).join(' · ');
      final actions = [
        for (final action in fantatopiaActions(row['actions']))
          GameAction(
            key: action.key,
            label: action.label,
            command: '',
            operation: CatalogOperation(
              label: action.label,
              commandTemplate: action.command,
              sendsOnly: true,
            ),
          ),
      ];
      final entry = CatalogEntry(
        name: name,
        id: RegExp(r'^#[0-9]+$').hasMatch(ref) ? ref : key,
        count: quantity is int ? quantity : null,
        type: category,
        detail: detail,
        operations: actions.map((action) => action.operation!),
      );
      items.add(
        InventoryItem(
          name,
          key,
          category,
          detail,
          entry.count,
          actions,
          entry: entry,
        ),
      );
    }
    final summary = [
      items.isEmpty ? '行囊空空' : '${items.length} 种物品',
      if (data['load'] is int && data['load_max'] is int)
        '负重 ${data['load']} / ${data['load_max']} 克',
    ].join(' · ');
    return _panel(
      '行囊',
      summary,
      raw: [
        summary,
        for (final item in items) '${item.name} ${item.id} ${item.description}',
      ].join('\n'),
      inventory: items,
      entries: items.map((item) => item.entry!),
    );
  }

  static List<GameEvent> _skills(Map<String, dynamic> data) {
    final basics = data['basics'], arts = data['arts'];
    if (basics is! List ||
        arts is! List ||
        basics.length + arts.length > 1200) {
      return const [];
    }
    final entries = <CatalogEntry>[];
    final sections = <GameAction>[];
    for (final (title, rows, art) in [
      ('基础技能', basics, false),
      ('武学', arts, true),
    ]) {
      final menu = <GameAction>[];
      for (final row in rows) {
        if (row is! Map) return const [];
        final id = row['key'], level = row['level'];
        if (id is! String || !AnsiActor.validSkill(id) || level is! int) {
          return const [];
        }
        final enabled = row['enabled'] == true;
        final slot = row['main_skill'];
        final detail = [
          _text(row['tier']),
          if (row['max'] is int) '上限 ${row['max']}',
          _text(row['main_skill_zh']),
          _text(row['guild']),
          _text(row['rarity']),
        ].where((part) => part.isNotEmpty).join(' · ');
        final entry = CatalogEntry(
          id: id,
          name: _text(row['name']),
          level: level,
          detail: detail,
          status: enabled ? '已运起' : '',
          type: title,
          operations: [
            if (!art)
              CatalogOperation(
                label: '技能详情',
                commandTemplate: 'skills $id',
                sendsOnly: true,
              ),
            if (art && slot is String && AnsiActor.validSkill(slot))
              CatalogOperation(
                label: enabled ? '停用' : '运起',
                commandTemplate: enabled ? 'enable $slot' : 'enable $slot $id',
                sendsOnly: true,
              ),
          ],
        );
        entries.add(entry);
        menu.add(
          GameAction(
            key: id,
            label: '${entry.name} [$level级]',
            subtitle: enabled ? '已运起 · $detail' : detail,
            command: '',
            entry: entry,
          ),
        );
      }
      if (menu.isNotEmpty) {
        sections.add(
          GameAction(
            key: 'section-${sections.length}',
            label: '$title ${menu.length}',
            command: '',
            menu: menu,
            presentation: const PanelPresentation(kind: 'buttons', columns: 2),
          ),
        );
      }
    }
    return _panel(
      '技能与武学',
      entries.isEmpty ? '暂无已学技能或武学' : '',
      raw: entries
          .map(
            (entry) =>
                '${entry.name} (${entry.id}) Lv.${entry.level} ${entry.detail} ${entry.status}',
          )
          .join('\n'),
      entries: entries,
      actions: sections,
    );
  }

  static List<GameEvent> _stats(Map<String, dynamic> data) {
    final name = _text(data['name']);
    if (name.isEmpty) return const [];
    final identity = data['identity'], equipment = data['equipment'];
    final wealth = data['wealth'];
    final slots = [
      if (equipment is List)
        for (final slot in equipment.whereType<Map>().take(32))
          if (slot['item'] case final Map item)
            (_text(slot['slot_zh']), _text(item['name'])),
    ]..removeWhere((field) => field.$1.isEmpty || field.$2.isEmpty);
    final fields = <(String, String)>[
      ('英文名', _text(data['name_en'])),
      ('等级', _text(data['level'])),
      if (wealth is int) ('钱财', '${wealth ~/ 1000} 两 ${wealth % 1000} 铜'),
      ('学习潜能', _text(data['insight'])),
      for (final label in fantatopiaAttributes.entries)
        (label.value, _text(data[label.key])),
      if (identity is Map)
        for (final label in fantatopiaIdentity.entries)
          (label.value, _text(identity[label.key])),
    ]..removeWhere((field) => field.$1.isEmpty || field.$2.isEmpty);
    return _panel(
      '人物属性',
      name,
      raw: [
        '姓名：$name',
        for (final (label, value) in fields) '$label：$value',
        for (final (slot, item) in slots) '[$slot]：$item',
      ].join('\n'),
      presentation: PanelPresentation(
        kind: 'fields',
        columns: 2,
        fields: [...fields, ...slots],
      ),
    );
  }

  static List<GameEvent> _missions(Map<String, dynamic> data) {
    if (data['active'] == false) return _panel('差事', '当前没有进行中的差事');
    final text = data['text'];
    if (data['active'] != true || text is! String || text.trim().isEmpty) {
      return const [];
    }
    final source = _text(data['source']);
    return _panel(
      '差事',
      [
        if (source.isNotEmpty) '委托人：$source',
        ...text.split('\n').map(GmcpMessage.cleanText),
      ].join('\n'),
    );
  }
}
