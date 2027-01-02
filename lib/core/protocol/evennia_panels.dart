// [INPUT]: 适配包映射、结构化快照、场景动作和名册文字回包。
// [OUTPUT]: 按适配包选择的解析器将快照映射为共享信笺、目录和行囊。
// [POS]: 旧梦协议层的本地查询投影，目录代次与发令由会话绑定。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_actor.dart';
import 'ansi_rendition.dart';
import '../ansi_adapter_rules.dart';
import 'evennia_projection.dart';
import 'gmcp_protocol.dart';

class EvenniaPanels {
  EvenniaPanels(this.mapping);
  final EvenniaMapping mapping;
  List<GameEvent> project(String family, Map<String, dynamic> data) {
    try {
      return switch (family) {
        'inventory' => _inventory(data),
        'skills' => _skills(data),
        'status' => _stats(data),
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

  List<GameEvent> inspection(String name, String source, GameAction? actor) =>
      _panel(
        name,
        source,
        actions: [
          if (actor != null)
            for (final action in actor.menu)
              if (!action.command.startsWith('${mapping.inspect} ')) action,
        ],
      );

  static final _border = RegExp(r'^[─━═=\-\s]+$');
  bool rosterComplete(String text) => text
      .split('\n')
      .any(
        (line) =>
            line.length <= 1024 &&
            mapping.rosterEnd?.hasMatch(AnsiRendition.text(line).trim()) ==
                true,
      );

  List<GameEvent> roster(String source) {
    final actions = <GameAction>[];
    final copy = <String>[];
    for (final raw in source.split('\n')) {
      final line = AnsiRendition.text(raw).replaceAll('\u00a0', ' ').trim();
      if (line.isEmpty ||
          line.length <= 1024 && mapping.rosterHeader?.hasMatch(line) == true ||
          _border.hasMatch(line)) {
        continue;
      }
      final match = line.length <= 512
          ? mapping.rosterRow?.firstMatch(line)
          : null;
      if (match == null ||
          match
              .groups([1, 2, 3, 4, 5])
              .any((part) => part == null || part.trim().isEmpty) ||
          !mapping.allowed('${mapping.inspect} ${match[5]!.trim()}')) {
        copy.add(line);
        continue;
      }
      final id = match[5]!.trim();
      actions.add(
        GameAction(
          key: 'player-${actions.length}',
          label: '${match[4]} ($id)',
          subtitle: '${match[1]} · ${match[2]} · ${match[3]}',
          command: '${mapping.inspect} $id',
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

  List<GameEvent> _inventory(Map<String, dynamic> data) {
    final rows = data['items'];
    if (rows is! List || rows.length > 1200) return const [];
    final items = <InventoryItem>[];
    for (final raw in rows) {
      if (raw is! Map) return const [];
      final row = mapping.fields('item', raw);
      final name = _text(row['name']);
      final key = _text(row['key']);
      final ref = _text(row['ref']);
      final quantity = row['qty'];
      final category = mapping.categories[_text(row['category'])] ?? '其他';
      final detail = [
        if (row['equipped'] == true) '已装备',
        if (row['bound'] == true) '已绑定',
        _text(row['slot_zh']),
        _text(row['rarity_zh']),
        _text(row['effect']),
      ].where((part) => part.isNotEmpty).join(' · ');
      final actions = [
        for (final action in mapping.actionsFrom(row['actions']))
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
        '负重 ${data['load']} / ${data['load_max']} ${mapping.loadUnit}',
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

  List<GameEvent> _skills(Map<String, dynamic> data) {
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
      for (final raw in rows) {
        if (raw is! Map) return const [];
        final row = mapping.fields('skill', raw);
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
            if (!art && mapping.skillInfo != null)
              CatalogOperation(
                label: '技能详情',
                commandTemplate: '${mapping.skillInfo} $id',
                sendsOnly: true,
              ),
            if (art &&
                mapping.activate != null &&
                slot is String &&
                AnsiActor.validSkill(slot))
              CatalogOperation(
                label: enabled ? '停用' : '运起',
                commandTemplate: enabled
                    ? '${mapping.activate} $slot'
                    : '${mapping.activate} $slot $id',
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

  List<GameEvent> _stats(Map<String, dynamic> data) {
    final name = _text(data['name']);
    if (name.isEmpty) return const [];
    final identity = data['identity'];
    final equipment = data['equipment'];
    final slots = <(String, String)>[];
    if (equipment is List) {
      for (final raw in equipment.whereType<Map>().take(32)) {
        final slot = mapping.fields('equipment', raw);
        final item = slot['item'];
        if (item is! Map) continue;
        final label = _text(slot['slot_zh']);
        final piece = _text(mapping.fields('item', item)['name']);
        if (label.isNotEmpty && piece.isNotEmpty) slots.add((label, piece));
      }
    }
    final properties = identity is Map
        ? mapping.fields('identity', identity)
        : const <String, dynamic>{};
    final money = mapping.currency;
    final fields = <(String, String)>[];
    for (final field in mapping.attributes.entries) {
      if (field.key == 'name') continue;
      final value = data[field.key];
      if (money != null && money.field == field.key && value is int) {
        fields.add((
          money.name,
          '${value ~/ money.ratio} ${money.major} ${value % money.ratio} ${money.minor}',
        ));
      } else if (_text(value).isNotEmpty) {
        fields.add((field.value, _text(value)));
      }
    }
    for (final field in mapping.identity.entries) {
      final value = _text(properties[field.key]);
      if (value.isNotEmpty) fields.add((field.value, value));
    }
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
}
