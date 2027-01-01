// [INPUT]: 仙侣 AMP 已重组的 jsoninv，物品完整 ID 与装备槽。
// [OUTPUT]: 共享行囊、装备位置、中文词条和带对象的手选操作。
// [POS]: ANSI 数据边界；不执行回包携带的指令，不改 ZJ 模型。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import '../ansi_adapter_rules.dart';
import 'ansi_item_properties.dart';

class AnsiEquipment {
  AnsiEquipment._(this.items, this.summary, this.catalog);
  final List<InventoryItem> items;
  final String summary;
  final CatalogSnapshot catalog;
  static final _id = RegExp(r'^[A-Za-z][A-Za-z0-9_ /.-]{0,159}$');
  static const _categories = {
    'yihuo': '异火',
    'faxiang': '法相',
    'soulring': '魂环',
    'fabao': '法宝',
    'rune': '符文',
    'charm': '神符',
    'money': '金钱',
    'drug': '丹药',
    'gem': '宝石',
    'weapon': '武器',
    'armor': '护甲',
    'other': '其他',
  };
  static const _slots = {
    'weapon': '主手',
    'secondary_weapon': '副手',
    'faxiang': '法相',
    'yihuo': '异火',
    'armor_head': '头部',
    'armor_neck': '颈部',
    'armor_cloth': '衣衫',
    'armor_armor': '护甲',
    'armor_surcoat': '披风',
    'armor_amulet': '项链',
    'armor_wrists': '护腕',
    'armor_hands': '手部',
    'armor_finger': '戒指',
    'armor_boots': '足部',
    'armor_mask': '面部',
    'armor_shoulder': '肩部',
    'armor_bangle': '手镯',
    'armor_shield': '盾牌',
    'armor_waist': '腰部',
    'armor_xzhang': '勋章',
    'armor_star': '星标',
    'armor_dangler': '坠饰',
    'armor_fobao': '法宝',
    'armor_soul': '魂环',
    'armor_fan': '扇子',
  };
  static const _facts = {
    'weapon_type_name': '武器类型',
    'armor_type_name': '装备部位',
    'forge_star': '锻造星级',
    'suit': '套装',
    'suit_count': '套装件数',
    'yihuo_level': '异火等级',
    'yihuo_grade': '异火品阶',
    'yihuo_slot': '异火槽位',
    'faxiang_name': '法相',
    'faxiang_level': '法相等级',
    'fabao_name': '法宝',
    'fabao_level': '法宝等级',
    'soulring_level': '魂环等级',
    'rune_type': '符文类型',
    'gem_level': '宝石等级',
    'money_amount': '金额',
    'level': '等级',
    'grade': '品阶',
  };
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
  }) {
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
      final slotCategory = switch (row.slot) {
        'weapon' || 'secondary_weapon' => '武器',
        'faxiang' => '法相',
        'yihuo' => '异火',
        'armor_fobao' => '法宝',
        'armor_soul' => '魂环',
        final slot when slot.startsWith('armor_') => '护甲',
        _ => '其他',
      };
      final category =
          _categories[type] ??
          (type.isNotEmpty
              ? type
              : _categories.entries
                        .where(
                          (e) =>
                              flag(item['is_${e.key}']) ||
                              e.key == 'fabao' &&
                                  flag(item['is_traditional_fabao']),
                        )
                        .firstOrNull
                        ?.value ??
                    slotCategory);
      final desc = <String>[
        if (equipped) '装备状态：${item['equipped'] == 'wielded' ? '已持握' : '已装备'}',
        if (row.slot.isNotEmpty) '装备位置：${_slots[row.slot] ?? row.slot}',
        for (final fact in _facts.entries)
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
              '${ansiItemPropertyLabels[property.key] ?? scalar(property.key, 100)}：$value',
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
        if (flag(item['is_yihuo']) || category == '异火') {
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
        } else if (flag(item['is_soulring']) || category == '魂环') {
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
            [
              'is_weapon',
              'is_armor',
              'is_fabao',
              'is_traditional_fabao',
              'is_faxiang',
            ].any((key) => flag(item[key])) ||
            const ['法相', '法宝', '武器', '护甲'].contains(category)) {
          final weapon = flag(item['is_weapon']) || category == '武器';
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
            : flag(item['is_drug']) || flag(item['is_food']) || category == '丹药'
            ? 'eat'
            : flag(item['is_liquid'])
            ? 'drink'
            : '';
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
        if (flag(item['is_rune']) || category == '符文') {
          action('rune', '镶嵌技能符文', 'use $id for \$txt#');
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
