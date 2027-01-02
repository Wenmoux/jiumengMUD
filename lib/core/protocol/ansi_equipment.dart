// [INPUT]: 仙侣 AMP 已重组的 jsoninv，物品完整 ID 与装备槽。
// [OUTPUT]: 共享行囊、装备位置、中文词条和带对象的手选操作。
// [POS]: ANSI 数据边界；不执行回包携带的指令，不改 ZJ 模型。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import '../ansi_adapter_rules.dart';

class AnsiEquipment {
  AnsiEquipment._(this.items, this.summary, this.catalog);
  final List<InventoryItem> items;
  final String summary;
  final CatalogSnapshot catalog;
  static final _id = RegExp(r'^[A-Za-z][A-Za-z0-9_ /.-]{0,159}$');
  static bool flag(Object? value) =>
      value == true || value == 1 || value == '1';
  static String scalar(Object? value, [int limit = 2048]) {
    if (value is! String && value is! num && value is! bool) return '';
    final text = value.toString();
    return text.length > limit ? text.substring(0, limit) : text;
  }

  static AnsiEquipment? read(
    Map data, {
    AnsiEquipmentActions? equipmentActions,
    AnsiEquipmentRules? equipmentRules,
  }) {
    final rules = equipmentRules ?? AnsiEquipmentRules.empty;
    if (data['bag'] is! List || data['equipped'] is! Map) return null;
    final bag = data['bag'] as List, worn = data['equipped'] as Map;
    if (bag.length > 512 || worn.length > 64) return null;
    final rows = <({Map item, String slot, bool worn})>[];
    for (final entry in worn.entries) {
      final values = entry.value is List ? entry.value as List : [entry.value];
      if (values.length > 32) return null;
      for (final item in values) {
        if (item is Map) {
          rows.add((item: item, slot: '${entry.key}', worn: true));
        }
      }
    }
    for (final item in bag) {
      if (item is Map) rows.add((item: item, slot: '', worn: false));
    }
    if (rows.length > 768) return null;
    final counts = <String, int>{};
    for (final row in rows) {
      final id = scalar(row.item['id'], 200).trim().toLowerCase();
      counts[id] = (counts[id] ?? 0) + 1;
    }
    final items = <InventoryItem>[];
    final entries = <CatalogEntry>[];
    for (final row in rows) {
      final item = row.item;
      final id = scalar(item['id'], 200).trim();
      final name = scalar(item['name'] ?? item['short'] ?? id, 200);
      final equipped =
          row.worn ||
          flag(item['equipped']) ||
          const ['wielded', 'worn', 'equipped'].contains(item['equipped']);
      final type = scalar(item['category'], 40);
      final slotCategory = rules.slotCategories[row.slot] ?? '其他';
      final category =
          rules.categories[type] ??
          (type.isNotEmpty
              ? type
              : rules.flags.entries
                        .where(
                          (e) =>
                              e.value.any((flagName) => flag(item[flagName])),
                        )
                        .map((e) => rules.categories[e.key] ?? e.key)
                        .firstOrNull ??
                    slotCategory);
      final desc = <String>[
        if (equipped) '装备状态：${item['equipped'] == 'wielded' ? '已持握' : '已装备'}',
        if (row.slot.isNotEmpty) '装备位置：${rules.slots[row.slot] ?? row.slot}',
        for (final fact in rules.facts.entries)
          if (scalar(item[fact.key]).isNotEmpty)
            '${fact.value}：${scalar(item[fact.key])}',
        if (item['faxiang_integrated'] != null)
          '法相融合：${flag(item['faxiang_integrated']) ? '已融合' : '未融合'}',
        if (flag(item['two_handed'])) '持握方式：双手',
        if (flag(item['shensheng'])) '神圣装备：是',
        scalar(item['desc'], 10000),
      ];
      if (item['diablo_prop'] case final Map properties) {
        for (final property in properties.entries.take(256)) {
          final value = scalar(property.value);
          if (value.isNotEmpty) {
            desc.add(
              '${rules.propertyLabels[property.key] ?? scalar(property.key, 100)}：$value',
            );
          }
        }
      }
      final actions = <GameAction>[];
      void action(String verb, String label, String command) => actions.add(
        GameAction(
          key: verb,
          label: label,
          command: '',
          operation: CatalogOperation(
            label: label,
            commandTemplate: command.replaceAll(r'$txt#', '{技能}'),
            parameters: command.contains(r'$txt#')
                ? [CatalogParameter(name: '技能', kind: CatalogValue.identifier)]
                : const [],
          ),
        ),
      );
      String expandCommand(String template, {Object? slot}) => template
          .replaceAll('{id}', id)
          .replaceAll('{slot}', '${slot ?? row.slot}');
      if (_id.hasMatch(id) && counts[id.toLowerCase()] == 1) {
        if (_hasFlag(item, rules, 'yihuo') || category == '异火') {
          final slot = int.tryParse('${item['yihuo_slot']}');
          if (!equipped || slot != null && slot > 0 && slot <= 32) {
            final command = equipmentActions?.command(
              'yihuo',
              equipped ? 'unequip' : 'equip',
            );
            if (command != null) {
              action(
                'equip',
                equipped ? '卸下异火' : '装备异火',
                expandCommand(command, slot: slot ?? ''),
              );
            }
          }
        } else if (_hasFlag(item, rules, 'soulring') || category == '魂环') {
          final command = equipmentActions?.command(
            'soulring',
            equipped ? 'unequip' : 'equip',
          );
          if (command != null) {
            action(
              'equip',
              equipped ? '卸下魂环' : '装备魂环',
              expandCommand(command, slot: ''),
            );
          }
        } else if (equipped ||
            rules.flags.entries.any(
              (entry) =>
                  rules.equipmentCategories.contains(
                    rules.categories[entry.key],
                  ) &&
                  entry.value.any((key) => flag(item[key])),
            ) ||
            rules.equipmentCategories.contains(category)) {
          final weapon = _hasFlag(item, rules, 'weapon') || category == '武器';
          final equipmentCategory = switch (category) {
            '法相' => 'faxiang',
            '法宝' => 'fabao',
            '武器' => 'weapon',
            '护甲' => 'armor',
            _ => null,
          };
          final operation = equipped ? 'unequip' : 'equip';
          final fallback =
              '${weapon
                  ? equipped
                        ? 'unwield'
                        : 'wield'
                  : equipped
                  ? 'remove'
                  : 'wear'} $id';
          final configured = equipmentCategory == null
              ? null
              : equipmentActions?.command(equipmentCategory, operation);
          action(
            'equip',
            equipped
                ? '卸下'
                : weapon
                ? '持握'
                : '穿戴',
            configured == null ? fallback : expandCommand(configured),
          );
        }
        final plain = visibleText(scalar(item['desc'], 10000));
        final hint = RegExp(
          r'(?:赶紧|可以|请|使用|服用|饮用|吃|喝)[^。！？\r\n]{0,32}[（(](show|eat|drink|use)[）)]',
          caseSensitive: false,
        ).firstMatch(plain);
        final denied = RegExp(
          r'(?:不要|不能|禁止)[^。！？\r\n]{0,32}[（(](?:show|eat|drink|use)[）)]',
          caseSensitive: false,
        ).hasMatch(plain);
        final consume = hint != null && !denied
            ? hint[1]!.toLowerCase()
            : rules.consumeVerbs.entries
                      .where(
                        (entry) => entry.value
                            .split(',')
                            .any((flagName) => flag(item[flagName])),
                      )
                      .map((entry) => entry.key)
                      .firstOrNull ??
                  '';
        if (consume.isNotEmpty) {
          action(
            'consume',
            consume == 'eat'
                ? '服用'
                : consume == 'drink'
                ? '饮用'
                : '使用',
            '$consume $id',
          );
        }
        if (_hasFlag(item, rules, 'rune') || category == '符文') {
          final command = rules.runeCommand;
          if (command != null) {
            action('rune', '镶嵌技能符文', command.replaceAll('{id}', id));
          }
        }
        action('look', '查看原文', 'look $id');
      } else {
        desc.add('对象代号不唯一或格式无效，请从文字背包核对。');
      }
      final amount = int.tryParse('${item['amount']}');
      final entry = CatalogEntry(
        name: visibleText(name),
        id: _id.hasMatch(id) && counts[id.toLowerCase()] == 1 ? id : null,
        type: '${equipped ? '已装备·' : ''}$category',
        detail: desc.where((line) => line.isNotEmpty).join('\n'),
        level: int.tryParse('${item['level']}'),
        status: equipped ? '已装备' : '',
        count: amount != null && amount > 0 ? amount : null,
        operations: [for (final action in actions) ?action.operation],
      );
      entries.add(entry);
      items.add(
        InventoryItem(
          name,
          id,
          '${equipped ? '已装备·' : ''}$category',
          desc.where((line) => line.isNotEmpty).join('\n'),
          amount != null && amount > 0 ? amount : null,
          actions,
          entry: entry,
        ),
      );
    }
    final player = data['player'] is Map ? data['player'] as Map : const {};
    final summary = [
      if (scalar(player['name'], 100).isNotEmpty) scalar(player['name'], 100),
      if (player['encumbrance_pct'] != null)
        '负重 ${scalar(player['encumbrance_pct'], 30)}%',
      '装备 ${rows.where((row) => row.worn).length} · 行囊 ${bag.length}',
    ].join(' · ');
    return AnsiEquipment._(
      List.unmodifiable(items),
      summary,
      CatalogSnapshot(title: '行囊', raw: summary, entries: entries),
    );
  }

  static bool _hasFlag(Map item, AnsiEquipmentRules rules, String category) =>
      (rules.flags[category] ?? const []).any((name) => flag(item[name]));

  List<GameEvent> get events => [
    GameEvent(
      EventKind.panel,
      '行囊\n$summary',
      panelPart: PanelPart.body,
      inventory: items,
      catalog: catalog,
    ),
  ];
}
