// [INPUT]: 完整 ANSI 随身物品清单、表格列及服务器代号。
// [OUTPUT]: 共享行囊、场景量词识别、物品数量和小写操作代号。
// [POS]: ANSI 行囊与物品详情共用适配器；未知行保留原文。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../chinese_number.dart';
import '../models.dart';

class AnsiItems {
  static bool isContainer(String name, String id) {
    final normalized = id.trim().toLowerCase();
    return name.contains('宝囊') ||
        name.contains('丝囊') ||
        const {'bag', 'medium bag', 'big bag', 'red bag'}.contains(normalized);
  }

  static String containerTitle(String id, {String fallback = '行囊'}) {
    return switch (id.trim().toLowerCase()) {
      'big bag' => '万宝囊',
      'red bag' => '红丝囊',
      'bag' || 'medium bag' => '百宝囊',
      _ => fallback,
    };
  }

  /// Returns the canonical command used to open a recognized storage item.
  ///
  /// Fengyun names the same action differently for the medium and large bag.
  /// Keeping that mapping here makes the parser and the UI share one contract.
  static String? containerCommand(String command) {
    final normalized = command.trim().toLowerCase();
    return switch (normalized) {
      'look bag' ||
      'look medium bag' ||
      'look big bag' ||
      'look red bag' => normalized,
      _ => null,
    };
  }

  static bool hasHeading(String source, String target) {
    final id = target.replaceFirst(RegExp(r' \d+$'), '').toLowerCase();
    return source.split('\n').any((line) {
      final plain = line.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '').trim();
      final heading = RegExp(
        r'^[^()（）\r\n]{1,100}[(（]([A-Za-z][A-Za-z0-9 _-]{0,79})[)）](?:\s|$)',
      ).firstMatch(plain);
      return heading?[1]?.trim().toLowerCase() == id;
    });
  }

  static final _cell = RegExp(
    r'^\s*(?:\d+[.、)]\s*)?([^()（）]{1,100}?)\s*[(（]([A-Za-z][A-Za-z0-9_-]*(?: [A-Za-z0-9_-]+){0,7})[)）](?:\s*[(（]LV\.?\s*\d{1,5}[)）])?(?:\s*[（(][^()（）\r\n]{0,40}[）)])*(?:\s*[×x]\s*([1-9]\d{0,8}))?\s*$',
    caseSensitive: false,
  );

  static final _itemMarker = RegExp(
    r'^[\s√✓✔☑]*(?:(?:普通|优秀|精良|稀有|史诗|传说|神话|完美|卓越)\s*)*',
  );

  static final _storageCell = RegExp(
    r'^\s*\[\s*(\d{1,4})\s*\]\s*(.+?)(?:\s*[×x]\s*([1-9]\d{0,8}))?\s*$',
  );

  static final _amount = RegExp(
    r'^([□○☆\s]*)([零〇一二两三四五六七八九十百千万亿]{1,20}|\d{1,9})\s*[两文锭枚颗粒瓶块个张份包只件碗串朵根本把袋盒条壶付副匹支滴丸片枝]\s*(?=\S)',
  );

  static bool hasQuantity(String label) =>
      _amount.hasMatch(label) ||
      RegExp(r'^(?:[一二三四五六七八九十两百]+|\d+)株').hasMatch(label);

  static int? _quantity(RegExpMatch? prefix) {
    final raw = prefix?[2];
    if (raw == null) return null;
    try {
      final count = int.tryParse(raw) ?? chineseNumber(raw);
      return count > 0 && count <= 999999999 ? count : null;
    } on FormatException {
      return null;
    }
  }

  static ({String name, int? count}) parseQuantity(
    String label,
    int? explicit,
  ) {
    final title = label.replaceFirst(_itemMarker, '').trim();
    final prefix = explicit == null ? _amount.firstMatch(title) : null;
    final count = explicit ?? _quantity(prefix);
    final name = prefix != null && count != null
        ? title.substring(prefix.end).replaceFirst(_itemMarker, '').trim()
        : title;
    return (name: name, count: count);
  }

  static ({List<InventoryItem> items, List<String> copy}) read(String source) {
    final items = <InventoryItem>[], copy = <String>[];
    final counts = <String, int>{}, targets = <String>{};
    for (final raw in source.split('\n')) {
      if (border(raw)) continue;
      final cells = raw
          .replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '')
          .split(RegExp(r'[┃║│｜|丨]'));
      var keep = false;
      for (final cell in cells) {
        if (cell.trim().isEmpty) continue;
        final row = _cell.firstMatch(cell);
        if (row == null) {
          keep = true;
          continue;
        }
        final id = row[2]!.toLowerCase();
        final (:name, :count) = parseQuantity(
          row[1]!,
          int.tryParse(row[3] ?? ''),
        );
        if (name.isEmpty) {
          keep = true;
          continue;
        }
        final seen = counts.update(
          id.toLowerCase(),
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        final target = seen == 1 ? id : '$id $seen';
        if (!targets.add(target.toLowerCase())) {
          throw const FormatException('行囊的物品编号与重复定位冲突，请核对原文');
        }
        final ops = operations(id, seen - 1, bag: isContainer(name, id));
        final entry = CatalogEntry(
          name: name,
          id: target,
          type: '随身物品',
          count: count,
          operations: ops,
        );
        items.add(
          InventoryItem(name, id, entry.type, '', entry.count, [
            for (final op in ops)
              GameAction(
                key: op.commandTemplate.split(RegExp(r'\s+')).first,
                label: op.label,
                command: '',
                operation: op,
              ),
          ], entry: entry),
        );
      }
      if (keep) copy.add(raw);
    }
    return (items: items, copy: copy);
  }

  static ({List<InventoryItem> items, List<String> copy}) readStorage(
    String source,
    String kind,
  ) {
    final items = <InventoryItem>[], copy = <String>[];
    var sequence = 0;
    var activeKind = kind == 'bag' ? 'u' : kind;
    var insideStorage = kind != 'bag';
    for (final raw in source.split('\n')) {
      final plain = raw.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
      final clean = plain
          .replaceAll(RegExp(r'^[\s｜|┃║]+|[\s｜|┃║]+$'), '')
          .trim();
      if (kind == 'bag') {
        final heading = RegExp(r'[+＋][─━\-=]{2,}\s*(任务|材料|随身)')
            .firstMatch(clean);
        if (heading != null) {
          sequence = 0;
          activeKind = switch (heading[1]) {
            '任务' => 'q',
            '材料' => 'm',
            _ => 'u',
          };
          insideStorage = true;
        } else if (RegExp(r'^[*＊〇○]\s*(?:额外效果|价值|重量)').hasMatch(clean)) {
          insideStorage = false;
        }
        if (heading != null || !insideStorage) {
          if (heading == null && clean.isNotEmpty) copy.add(raw);
          continue;
        }
      }
      final indexed = _storageCell.firstMatch(clean);
      final loose =
          indexed == null &&
              (kind != 'bag' || activeKind == 'm') &&
              !border(clean) &&
              !RegExp(r'^[（(]\s*空\s*[）)]$').hasMatch(clean)
          ? RegExp(
              kind == 'bag'
                  ? r'^\s*(.+?)(?:\s*[×x]\s*([1-9]\d{0,8}))?\s*$'
                  : r'^\s{1,8}([^\s].*?)(?:\s*[×x]\s*([1-9]\d{0,8}))?\s*$',
            ).firstMatch(kind == 'bag' ? clean : plain)
          : null;
      final number = indexed?[1] ?? (loose == null ? null : '${++sequence}');
      var name = indexed?[2]?.trim() ?? loose?[1]?.trim();
      if (name != null && indexed == null && activeKind == 'm') {
        name = name
            .replaceFirst(RegExp(r'\s*[（(][^（）()]*\/[^（）()]*[）)]\s*$'), '')
            .trim();
      }
      final amount = indexed?[3] ?? loose?[2];
      if (number == null || name == null) {
        if (clean.trim().isNotEmpty) copy.add(raw);
        continue;
      }
      if (indexed != null) sequence = int.parse(number);
      final count = int.tryParse(amount ?? '');
      final prefix = switch (activeKind) {
        'q' => '任务囊',
        'm' => '材料囊',
        _ => '百宝囊·随身',
      };
      final operation = CatalogOperation(
        label: '取出',
        commandTemplate: '${activeKind}get $number',
      );
      final entry = CatalogEntry(
        name: name,
        id: '$activeKind:$number',
        type: prefix,
        count: count,
        operations: [operation],
      );
      items.add(
        InventoryItem(name, '$activeKind:$number', prefix, '', count, [
          GameAction(
            key: '${activeKind}get',
            label: '取出',
            command: '',
            operation: operation,
          ),
        ], entry: entry),
      );
    }
    return (items: items, copy: copy);
  }

  static String detail(String source, String title, String id) {
    final rows = source.trim().split('\n');
    final first = rows.first.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
    final headed = first.toLowerCase().contains('(${id.toLowerCase()})');
    final heading = headed ? rows.removeAt(0) : '$title($id)';
    final stats = rows.indexWhere(
      (row) => RegExp(r'防御力|耐久度|伤害力|重量').hasMatch(row),
    );
    return [
      heading,
      '────────────',
      ...rows.take(stats < 0 ? rows.length : stats),
      if (stats >= 0) ...['────────────', ...rows.skip(stats)],
    ].join('\n');
  }

  static bool border(String line) {
    final plain = line.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
    return RegExp(r'^[\s─━═┄┈┉┅≡=+\-|丨┃║│┌┐└┘├┤┼╔╗╚╝╠╣╬·]*$').hasMatch(plain);
  }

  static const verbs = [
    'look',
    'wear',
    'wield',
    'use',
    'eat',
    'drink',
    'remove',
    'unwield',
    'drop',
    'give',
  ];

  static List<CatalogOperation> operations(
    String id,
    int duplicate, {
    bool bag = false,
  }) {
    final target =
        '${id.toLowerCase()}${duplicate == 0 ? '' : ' ${duplicate + 1}'}';
    return [
      for (final (verb, label) in const [
        ('look', '查看'),
        ('wear', '装备'),
        ('wield', '持握'),
        ('use', '使用'),
        ('eat', '吃'),
        ('drink', '喝'),
        ('remove', '脱下'),
        ('unwield', '收起'),
        ('drop', '丢弃'),
      ])
        CatalogOperation(label: label, commandTemplate: '$verb $target'),
      CatalogOperation(label: '存入随身格', commandTemplate: 'uput $target'),
      CatalogOperation(label: '存入任务囊', commandTemplate: 'qput $target'),
      CatalogOperation(label: '存入材料囊', commandTemplate: 'mput $target'),
      if (bag)
        CatalogOperation(
          label: '打开容器',
          commandTemplate: id.trim().toLowerCase() == 'medium bag'
              ? 'look bag'
              : 'look $target',
        ),
      CatalogOperation(
        label: '给予',
        commandTemplate: 'give $target to {人物}',
        parameters: [
          CatalogParameter(name: '人物', kind: CatalogValue.identifier),
        ],
      ),
    ];
  }
}
