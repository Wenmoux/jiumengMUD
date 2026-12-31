// [INPUT]: 主动查询的 ANSI 正文、同族命令声明、编号与价格行。
// [OUTPUT]: 共享目录、声明语法构建器、逐字段操作与购买确认。
// [POS]: ANSI 通用声明适配器；不推导玩法，不生成未声明的操作。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_rendition.dart';

typedef AnsiNumberedSource = ({
  String parameter,
  String catalogKey,
  String query,
});

class AnsiCatalog {
  static final _declaration = RegExp(r'^(\S.*?)\s{2,}(\S.+)$');
  static final _syntax = RegExp(
    r'^[a-z][a-z0-9_-]*(?: +(?:[A-Za-z0-9_\u3400-\u9fff-]+|<[A-Za-z0-9_\u3400-\u9fff]{1,24}>|\[[A-Za-z0-9_\u3400-\u9fff]{1,24}\]))*$',
  );
  static final _slots = RegExp(
    r'<([A-Za-z0-9_\u3400-\u9fff]{1,24})>|\[([A-Za-z0-9_\u3400-\u9fff]{1,24})\]',
  );
  static final _row = RegExp(
    r'^\[(\d{1,9})\]\s+(.+?)\s+Lv(\d{1,9})\s+(\S+)(?:\s+(.*))?$',
    caseSensitive: false,
  );

  static final _product = RegExp(
    r'^\[([1-9]\d{0,8})\]\s+(.{1,100}?)\s+(?:价格|售价)[：:]\s*(\d{1,9}\s*[^\s\d:：]{1,8})(?:\s+库存[：:]\s*(\d{1,9}))?$',
  );
  static final _buy = RegExp(
    r'^[a-z][a-z0-9_-]* buy <编号>(?: (?:<数量>|\[数量\]))?$',
  );

  static CatalogOperation? declaration(
    String order,
    String description, {
    required Iterable<String> roots,
    Map<String, AnsiNumberedSource> numberedSources = const {},
    bool? confirm,
  }) {
    if (order.length > 512 ||
        !_syntax.hasMatch(order) ||
        !roots.contains(order.split(' ').first)) {
      return null;
    }
    final label = description.replaceFirst(RegExp(r'\s*[（(].*$'), '').trim();
    if (label.isEmpty || label.runes.length > 32) return null;
    final fields = _slots.allMatches(order).toList();
    final note = RegExp(r'[（(]([^()（）]+)[）)]').firstMatch(description)?[1];
    final choices =
        fields.length == 1 &&
            note != null &&
            RegExp(
              r'^[A-Za-z0-9_\u3400-\u9fff-]+(?:/[A-Za-z0-9_\u3400-\u9fff-]+)+$',
            ).hasMatch(note)
        ? note.split('/').map((s) => CatalogEntry(name: s, id: s)).toList()
        : const <CatalogEntry>[];
    final purchase = _buy.hasMatch(order);
    if (order.startsWith('${order.split(' ').first} buy ') && !purchase) {
      return null;
    }
    final prefixes =
        numberedSources.keys
            .where((prefix) => order == prefix || order.startsWith('$prefix '))
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    final binding = prefixes.isEmpty ? null : numberedSources[prefixes.first];
    if (binding != null &&
        !fields.any((field) => (field[1] ?? field[2]) == binding.parameter)) {
      return null;
    }
    final names = <String>{};
    final parameters = <CatalogParameter>[];
    for (final field in fields) {
      final name = field[1] ?? field[2]!;
      if (!names.add(name)) continue;
      final source = name == binding?.parameter ? binding : null;
      final productId = purchase && name == '编号';
      parameters.add(
        CatalogParameter(
          name: name,
          optional: field[2] != null,
          source: choices.isEmpty && source == null && !productId
              ? CatalogSource.input
              : CatalogSource.server,
          kind: name == '数量' || name == '次数' || productId
              ? CatalogValue.integer
              : CatalogValue.identifier,
          choices: productId ? const [] : choices,
          catalogKey: source?.catalogKey,
          query: source?.query,
        ),
      );
    }
    return CatalogOperation(
      label: label,
      confirm: confirm ?? purchase,
      commandTemplate: order.replaceAllMapped(
        _slots,
        (m) => '{${m[1] ?? m[2]}}',
      ),
      parameters: parameters,
    );
  }

  static CatalogSnapshot read(
    String query,
    String title,
    String source, {
    Map<String, String> numberedSources = const {},
    String? framedRosterTitle,
  }) {
    final family = query.trim().split(' ').first;
    final copy = <String>[];
    final entries = <CatalogEntry>[];
    final operations = <CatalogOperation>[];
    final seen = <String>{};
    if (source.length > 1024 * 1024) {
      throw const FormatException('ANSI 目录超过 1 MiB，禁止生成操作');
    }
    final rows = source.split('\n');
    if (framedRosterTitle != null) {
      final visible = rows
          .map((row) => AnsiRendition.text(row).trim())
          .where((row) => row.isNotEmpty)
          .toList();
      final header = visible.indexWhere(
        RegExp('^={4,}\\s*${RegExp.escape(framedRosterTitle)}\\s*={4,}\$')
            .hasMatch,
      );
      if (header < 0 ||
          visible.length < header + 3 ||
          !RegExp(r'^={8,}$').hasMatch(visible.last) ||
          !visible
              .skip(header + 1)
              .take(visible.length - header - 2)
              .every(_row.hasMatch)) {
        return CatalogSnapshot(title: title, raw: source);
      }
      // 离线收益等前缀不属于本次名册。
      final before = visible.take(header);
      if (before.any((line) => line.startsWith('['))) {
        return CatalogSnapshot(title: title, raw: source);
      }
    }
    var productList = false, incompleteNumber = false;
    for (final raw in rows) {
      final line = AnsiRendition.text(raw).trim();
      if (RegExp(r'^\[\d').hasMatch(line)) {
        final product = line.length <= 512 ? _product.firstMatch(line) : null;
        final row = line.length <= 8192 ? _row.firstMatch(line) : null;
        if (product != null) {
          productList = true;
          entries.add(
            CatalogEntry(
              name: product[2]!,
              id: product[1],
              type: '商品',
              price: product[3]!,
              count: int.tryParse(product[4] ?? ''),
              detail: line,
            ),
          );
        } else if (row != null) {
          entries.add(
            CatalogEntry(
              name: row[2]!,
              id: row[1],
              level: int.parse(row[3]!),
              type: framedRosterTitle ?? '',
              status: row[4]!,
              detail: row[5] ?? '',
            ),
          );
        } else {
          incompleteNumber = true;
        }
        copy.add(raw);
        continue;
      }
      if (line.length > 8192) {
        copy.add(raw);
        continue;
      }
      final match = _declaration.firstMatch(line);
      final order = match?[1] ?? '';
      if (match == null) {
        copy.add(raw);
        continue;
      }
      final operation = declaration(
        order,
        match[2]!,
        roots: [family],
        numberedSources: {
          for (final source in numberedSources.entries)
            source.key: (
              parameter: '编号',
              catalogKey: source.value,
              query: source.value,
            ),
        },
      );
      if (operation == null || !seen.add(order)) {
        copy.add(raw);
        continue;
      }
      operations.add(operation);
    }
    final purchases = operations.where((op) => op.confirm).toList();
    if (productList || purchases.isNotEmpty) {
      if (incompleteNumber || entries.any((e) => e.type != '商品')) {
        return CatalogSnapshot(title: title, raw: source);
      }
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        if (entry.count == 0) continue;
        entries[i] = entry.withOperations([
          for (final op in purchases)
            CatalogOperation(
              label: op.label,
              confirm: true,
              commandTemplate: op.commandTemplate.replaceAll('{编号}', entry.id!),
              confirmationPrompt: '确认购买${entry.name}（单价 ${entry.price}）？',
              parameters: [
                for (final p in op.parameters)
                  if (p.name == '数量')
                    CatalogParameter(
                      name: p.name,
                      kind: CatalogValue.integer,
                      optional: p.optional,
                      maximum: entry.count,
                    ),
              ],
            ),
        ]);
      }
      // 有商品时由所选条目的库存约束数量；空货单不生成可提交候选。
      if (entries.isNotEmpty) operations.removeWhere((op) => op.confirm);
    }
    return CatalogSnapshot(
      title: title,
      raw: purchases.isNotEmpty && entries.isEmpty ? source : copy.join('\n'),
      entries: entries,
      operations: operations,
    );
  }
}
