// [INPUT]: 通用 ANSI 查询、窗口标题和完整回包。
// [OUTPUT]: 从声明目录生成参数按钮与可选条目。
// [POS]: ANSI 文本目录入口，具体规则由查询适配包处理。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_catalog.dart';

class AnsiDeclaredActions {
  static ({String body, List<GameAction> actions, CatalogSnapshot catalog})
  read(String query, String source, {String title = '江湖互动'}) {
    final catalog = AnsiCatalog.read(query, title, source);
    final actions = <GameAction>[
      for (final (index, operation) in catalog.operations.indexed)
        GameAction(
          key: 'declared-$index',
          label: operation.label,
          command: operation.parameters.isEmpty
              ? operation.commandTemplate
              : '_ansi_panel ${operation.commandTemplate.replaceFirst(RegExp(r'\{[^}]+\}(?: +\{[^}]+\})*'), r'$txt#')}',
          subtitle: operation.parameters.isEmpty
              ? null
              : '填写：${operation.parameters.map((p) => p.name).join(' ')}',
          operation: operation,
        ),
      for (var index = 0; index < catalog.entries.length; index++)
        GameAction(
          key: 'entry-$index',
          label: catalog.entries[index].name,
          command: '_catalog_entry $index',
          entry: catalog.entries[index],
          subtitle: [
            if (catalog.entries[index].level case final level?) 'Lv$level',
            if (catalog.entries[index].price.isNotEmpty)
              catalog.entries[index].price,
            if (catalog.entries[index].status.isNotEmpty)
              catalog.entries[index].status,
          ].join(' · '),
        ),
    ];
    return (body: catalog.raw, actions: actions, catalog: catalog);
  }
}
