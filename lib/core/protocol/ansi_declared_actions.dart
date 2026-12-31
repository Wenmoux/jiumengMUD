// [INPUT]: 通用 ANSI 命令声明、任务与适配包命令族标题。
// [OUTPUT]: 通用目录按钮、任务事实与适配包查询分类。
// [POS]: 通用声明入口；已迁移命令族只保留标题与原文。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_catalog.dart';
import 'ansi_dongtian.dart';
import 'ansi_tasks.dart';

class AnsiDeclaredActions {
  static const _titles = {'shenguo': '神国', 'sgshop': '神国商店'};

  static String? titleOf(String query) =>
      AnsiDongtian.titleOf(query) ??
      AnsiTasks.titleOf(query.trim()) ??
      _titles[query.trim().split(RegExp(r'\s+')).first.toLowerCase()];

  static bool requiresAdapter(String query) =>
      AnsiDongtian.titleOf(query) != null ||
      _titles.containsKey(
        query.trim().split(RegExp(r'\s+')).first.toLowerCase(),
      );

  static ({String body, List<GameAction> actions, CatalogSnapshot catalog})
  read(String query, String source) {
    final title = titleOf(query) ?? '江湖互动';
    final catalog = requiresAdapter(query)
        ? CatalogSnapshot(title: title, raw: source)
        : AnsiTasks.titleOf(query) != null
        ? CatalogSnapshot(
            title: title,
            raw: source,
            entries: AnsiTasks.read(query, source),
          )
        : AnsiCatalog.read(query, title, source);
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
