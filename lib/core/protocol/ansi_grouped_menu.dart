// [INPUT]: 有明确栏目的 ANSI 正文、各栏允许的服务端命令语法。
// [OUTPUT]: 带原文的共享目录与按栏目绑定的按钮。
// [POS]: 解析编号行、行内命令和帮助语法；实际表单由调用方提供。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_rendition.dart';

typedef AnsiMenuSection = ({String title, List<String> rows});

class AnsiGroupedMenu {
  static final _numbers = RegExp('[①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳]');
  static final _unsafe = RegExp(r'[;；\x00-\x08\x0a-\x1f\x7f{}$`\\]');
  static final _caption = RegExp(r'^(?:[\u3400-\u9fff]|\d+[\u3400-\u9fff])');

  static List<GameEvent> events(
    String title,
    String raw,
    List<AnsiMenuSection> sections, {
    required Iterable<String> Function(String section) allowed,
    required String Function(String section, String row) declarationText,
    required Iterable<CatalogOperation> Function(
      String syntax,
      String label,
      String source,
    )
    operations,
    required List<GameAction> related,
    List<CatalogEntry> entries = const [],
  }) {
    final groups = <GameAction>[], ops = <CatalogOperation>[];
    for (final section in sections) {
      final syntax = allowed(section.title).toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      final children = <GameAction>[], seen = <String>{};
      String? parent;
      for (final row in section.rows) {
        final plain = AnsiRendition.text(row).trim();
        final declaration = declarationText(section.title, plain);
        final nested = RegExp(r'^子命令[：:]\s*').matchAsPrefix(declaration);
        final owner = nested == null ? null : parent;
        parent = null;
        if (nested != null && owner == null) continue;
        final prefix = owner == null ? '' : '$owner ';
        final candidates = owner == null
            ? syntax
            : [
                for (final command in syntax)
                  if (command.startsWith(prefix))
                    command.substring(prefix.length),
              ];
        final pairs = declarations(
          declaration.substring(nested?.end ?? 0),
          candidates,
        ).toList();
        if (nested == null &&
            pairs.length == 1 &&
            !pairs.single.$1.contains(' ')) {
          parent = pairs.single.$1;
        }
        for (final (command, label) in pairs) {
          for (final op in operations('$prefix$command', label, plain)) {
            if (!seen.add(op.commandTemplate)) continue;
            children.add(
              GameAction(
                key: 'operation-${ops.length}',
                label: op.label,
                command: '',
                operation: op,
              ),
            );
            ops.add(op);
          }
        }
      }
      groups.add(
        GameAction(
          key: 'section-${groups.length}',
          label: section.title,
          command: '',
          subtitle: section.rows.join('\n').trim(),
          menu: children,
        ),
      );
    }
    return [
      GameEvent(
        EventKind.panel,
        '$title\n$raw',
        panelPart: PanelPart.body,
        catalog: CatalogSnapshot(
          title: title,
          raw: raw,
          entries: entries,
          operations: ops,
        ),
      ),
      GameEvent(
        EventKind.panel,
        '',
        panelPart: PanelPart.primaryActions,
        actions: groups,
      ),
      if (related.isNotEmpty)
        GameEvent(
          EventKind.panel,
          '',
          panelPart: PanelPart.secondaryActions,
          actions: related,
        ),
    ];
  }

  static Iterable<(String, String)> declarations(
    String row,
    List<String> allowed,
  ) sync* {
    if (row.isEmpty || row.length > 2048 || allowed.isEmpty) return;
    final directive = RegExp(
      r'^●\s*(.{1,32}?)已解锁[（(][^）)]{1,64}[)）]\s*指令[：:]\s*([a-z][a-z0-9_-]*)$',
    ).firstMatch(row);
    if (directive != null &&
        allowed.contains(directive[2]) &&
        !_unsafe.hasMatch(row)) {
      yield (directive[2]!, directive[1]!);
      return;
    }
    final instruction = RegExp(r'^使用\s+([a-z][a-z0-9_-]*)\s+(查看[^;；\n]{1,40})$')
        .firstMatch(row);
    if (instruction != null &&
        allowed.contains(instruction[1]) &&
        !_unsafe.hasMatch(row)) {
      yield (instruction[1]!, instruction[2]!);
      return;
    }
    final numbered = _numbers.matchAsPrefix(row) != null;
    for (final part in numbered ? row.split(_numbers) : [row]) {
      var cell = part.trim();
      if (cell.isEmpty || _unsafe.hasMatch(cell)) continue;
      final parsed = <(String, String)>[];
      while (cell.isNotEmpty) {
        final candidate = allowed
            .where(
              (syntax) =>
                  cell.startsWith(syntax) &&
                  cell.length > syntax.length &&
                  ' (（\t'.contains(cell[syntax.length]),
            )
            .firstOrNull;
        if (candidate == null) break;
        final rest = cell.substring(candidate.length).trimLeft();
        final inline = RegExp(r'^[(（]([^()（）]{1,64})[)）]').firstMatch(rest);
        if (inline != null) {
          parsed.add((candidate, inline[1]!));
          cell = rest.substring(inline.end).trimLeft();
          continue;
        }
        if (!_caption.hasMatch(rest)) break;
        // 完整的编号或帮助声明才接受无括号的说明。
        if (!numbered && !RegExp(r'^[^（(]* {2,}').hasMatch(cell)) break;
        final label = rest.split(RegExp(r'[（(]')).first.trim();
        if (label.isEmpty || label.length > 64) break;
        parsed.add((candidate, label));
        cell = '';
      }
      if (cell.isEmpty) yield* parsed;
    }
  }
}
