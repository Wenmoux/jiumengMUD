// [INPUT]: 适配包容器编号、分类、标题与存取指令模板。
// [OUTPUT]: AnsiStorageDefinition、容器查询匹配及同源配置的字段继承。
// [POS]: ANSI 规则编译分部，向行囊和目录查询提供绑定。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'ansi_adapter_rules.dart';

class AnsiStorageDefinition {
  const AnsiStorageDefinition({
    required this.id,
    required this.name,
    required this.command,
    required this.kind,
    required this.category,
    required this.items,
    required this.aliases,
    required this.heading,
    required this.end,
    required this.take,
    required this.put,
    required this.loose,
  });

  final String id, name, command, kind, category;
  final Set<String> items, aliases;
  final RegExp? heading, end;
  final String? take, put;
  final bool loose;
  bool get combined => kind == 'bag';
  bool accepts(String order) =>
      aliases.contains(normalizeAdapterCommand(order));
  bool containsItem(String id) => items.contains(id.trim().toLowerCase());
}

List<AnsiStorageDefinition> _storageDefinitions(dynamic raw) {
  final ids = <String>{}, orders = <String>{}, items = <String>{};
  final definitions = <AnsiStorageDefinition>[];
  for (final value in adapterList(raw ?? [], 'storage', 16)) {
    final item = adapterObject(value, {
      'id',
      'name',
      'command',
      'kind',
      'category',
      'itemIds',
      'aliases',
      'headingPattern',
      'endPattern',
      'takeCommand',
      'putCommand',
      'loose',
    }, 'storage');
    final id = _id(item['id'], 'storage id');
    final kind = _id(item['kind'], 'storage kind');
    if (!ids.add(id)) throw FormatException('storage id 重复 $id');
    final name = adapterString(item['name'], 'storage name', limit: 64);
    String command(dynamic raw, [String? slot]) {
      final text = adapterString(raw, 'storage command');
      final plain = slot == null ? text : text.replaceFirst('{$slot}', '');
      if (text.trim() != text ||
          text.startsWith('_') ||
          text.contains(';') ||
          hasAnsiCommandMacro(text) ||
          plain.contains('{') ||
          plain.contains('}') ||
          slot != null && plain == text) {
        throw FormatException('storage 指令或占位符无效 $id');
      }
      return text;
    }

    final open = command(item['command']);
    final aliases = <String>{};
    for (final order in [
      open,
      ...adapterList(item['aliases'] ?? [], 'storage.aliases', 16),
    ]) {
      final normalized = normalizeAdapterCommand(command(order));
      if (!orders.add(normalized)) {
        throw FormatException('storage 指令重复 $normalized');
      }
      aliases.add(normalized);
    }
    final itemIds = <String>{};
    for (final key in adapterList(
      item['itemIds'] ?? [],
      'storage.itemIds',
      32,
    )) {
      final itemId = adapterString(
        key,
        'storage itemId',
        limit: 120,
      ).trim().toLowerCase();
      if (itemId.isEmpty || !items.add(itemId)) {
        throw FormatException('容器编号为空或重复 $id');
      }
      itemIds.add(itemId);
    }
    final take = item['takeCommand'];
    if (kind == 'bag' && take != null) {
      throw const FormatException('汇总容器在分栏声明取出命令');
    }
    definitions.add(
      AnsiStorageDefinition(
        id: id,
        name: name,
        command: open,
        kind: kind,
        category: adapterString(
          item['category'] ?? name,
          'storage.category',
          limit: 64,
        ),
        items: Set.unmodifiable(itemIds),
        aliases: Set.unmodifiable(aliases),
        heading: AnsiLineRules._optional(item, 'headingPattern'),
        end: AnsiLineRules._optional(item, 'endPattern'),
        loose: item['loose'] as bool? ?? false,
        take: kind == 'bag'
            ? null
            : command(take ?? '${kind}get {index}', 'index'),
        put: item['putCommand'] == null
            ? null
            : command(item['putCommand'], 'target'),
      ),
    );
  }
  return definitions;
}

extension AnsiStorageInheritance on AnsiAdapterPackage {
  List<Map> inheritStorage(AnsiAdapterPackage defaults) {
    final original = (this.json['storage'] as List).cast<Map>();
    final preset = (defaults.json['storage'] as List).cast<Map>();
    final sections = {
      for (final item in preset)
        if (item['kind'] != 'bag') item['kind']: item,
    };
    final existingIds = storage.map((item) => item.id).toSet();
    final commands = storage.expand((item) => item.aliases).toSet();
    final itemIds = storage.expand((item) => item.items).toSet();
    return [
      for (final item in original) {...?sections[item['kind']], ...item},
      for (final (index, item) in defaults.storage.indexed)
        if (item.combined &&
            !existingIds.contains(item.id) &&
            !item.aliases.any(commands.contains) &&
            !item.items.any(itemIds.contains))
          preset[index],
    ];
  }
}
