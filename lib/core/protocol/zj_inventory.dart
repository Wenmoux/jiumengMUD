// [INPUT]: 区服的行囊 JSON、分类命令与确认帧。
// [OUTPUT]: 物品快照、分类识别和待确认命令。
// [POS]: ZJ 适配器读取线路字段，界面只消费共享模型。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'game_protocol.dart';

final _inventoryPage = RegExp(r'^inventory -list \S+ \S+ \d+$');

List<InventoryItem>? _decodeBag(String text) {
  Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    return null;
  }
  if (json is! Map || (json['code'] ?? json['type']) != 'beibao_system') {
    return null;
  }
  final data = json['data'];
  if (data is! Map) return null;
  final nested = data['data'];
  final rows = (nested is Map ? nested['context'] : null) ?? data['context'];
  if (rows is! List) return null;
  final items = <InventoryItem>[];
  for (final row in rows.whereType<Map>()) {
    String field(List<String> keys, [String fallback = '']) {
      for (final key in keys) {
        final value = row[key];
        if ((value is String || value is num) && '$value'.trim().isNotEmpty) {
          return '$value';
        }
      }
      return fallback;
    }

    final name = field(['name', 'text']);
    if (name.isEmpty) continue;
    final commands = row['cmds'] ?? row['actions'];
    final actions = <GameAction>[];
    if (commands is List) {
      for (final action in commands.whereType<Map>()) {
        final label = action['text'] ?? action['label'];
        final cmd = action['cmd'] ?? action['command'];
        if (label is String &&
            cmd is String &&
            cmd.isNotEmpty &&
            !cmd.contains(RegExp(r'[\r\n\x00]'))) {
          actions.add(GameAction(key: cmd, label: label, command: cmd));
        }
      }
    }
    items.add(
      InventoryItem(
        name,
        field(['id', 'item_id']),
        field(['classify', 'category', 'item_type', 'type'], '其他'),
        field(['description', 'desc', 'long']),
        int.tryParse(field(['amount', 'count'])),
        List.unmodifiable(actions),
      ),
    );
  }
  return List.unmodifiable(items);
}

GameConfirmation _decodeConfirmation(String body) {
  final orders = <String>[];
  final prompt = <String>[];
  var cancel = '', initial = '1', quantity = false;
  if (body.contains(r'$dh#')) {
    for (final part in body.split(r'$dh#')) {
      if (part.startsWith('ok11.')) {
        if (part.length > 5) orders.add(part.substring(5));
      } else if (part.startsWith('no11.')) {
        cancel = part.substring(5);
      } else if (part.startsWith('numb.')) {
        quantity = true;
      } else {
        prompt.add(
          part
              .replaceAll(r'$exp#', '经验：')
              .replaceAll(r'$god#', '金钱：')
              .replaceAll(r'$obj#', '物品：'),
        );
      }
    }
  } else {
    final fields = body.split(r'$zj#');
    prompt.add(fields.first);
    if (fields.length > 1 && fields[1].isNotEmpty) orders.add(fields[1]);
    if (fields.length > 2 && RegExp(r'^[1-9]\d*$').hasMatch(fields[2])) {
      initial = fields[2];
    }
    cancel = 'no11';
  }
  return GameConfirmation(
    prompt.join('\n'),
    List.unmodifiable(orders),
    cancel,
    quantity || orders.any((c) => c.contains(r'$N')),
    initial,
  );
}
