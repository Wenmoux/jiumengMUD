// [INPUT]: 适配包菜单资源、端点已保存的分类和 Flutter 资源包。
// [OUTPUT]: 按引用补全子列表，按列表编号标注危险命令。
// [POS]: 区服页、工作台编辑器和会话共用的本地资源解析入口。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart' show rootBundle;

import 'ansi_adapter_rules.dart';
import 'ansi_commands.dart';

class AnsiMenuAssets {
  const AnsiMenuAssets._(this.lists, this.warnings);
  final List<AnsiCommandGroup> lists;
  final Set<(String?, String)> warnings;

  static const empty = AnsiMenuAssets._([], {});

  static Future<AnsiMenuAssets> load(
    AnsiAdapterPackage adapter, {
    List<AnsiCommandGroup>? groups,
  }) async {
    if (adapter.menuAssets.isEmpty) return empty;
    final references = groups == null
        ? null
        : <String>{for (final group in groups) ...group.listTargets};
    final assets = adapter.menuAssets.entries.where(
      (entry) => references == null || references.contains(entry.key),
    );
    final warnings = <(String?, String)>{};
    final lists = await Future.wait(
      assets.map((entry) async {
        final id = entry.key;
        final asset = entry.value;
        final path = asset['asset']!;
        try {
          final source = await rootBundle.loadString(path);
          final rows = adapterList(jsonDecode(source), '菜单按钮', 256);
          for (final row in rows) {
            final item = adapterObject(row, {
              'name',
              'command',
              'danger',
            }, '菜单按钮');
            if (item.containsKey('danger') && item['danger'] is! bool) {
              throw const FormatException('danger 须为布尔值');
            }
            if (!validAnsiCommand(item['command']) ||
                ansiListTarget(item['command']) != null) {
              throw const FormatException('资源列表只能包含单行操作');
            }
            if (item['danger'] == true) {
              warnings.add((id, item['command'] as String));
            }
          }
          return AnsiCommandGroup.parse([
            {
              'id': id,
              'name': asset['title'],
              'listOnly': true,
              'commands': rows,
            },
          ]).single;
        } on FlutterError {
          throw FormatException('找不到菜单资源 $path');
        } on FormatException catch (e) {
          throw FormatException('菜单资源 $path 无效，${e.message}');
        }
      }),
    );
    return AnsiMenuAssets._(
      List.unmodifiable(lists),
      Set.unmodifiable(warnings),
    );
  }

  List<AnsiCommandGroup> resolve(List<AnsiCommandGroup> groups) {
    if (lists.isEmpty || groups.isEmpty) return groups;
    final references = <String>{
      for (final group in groups) ...group.listTargets,
    };
    final ids = groups.map((group) => group.id).toSet();
    final result = [
      ...groups,
      for (final list in lists)
        if (references.contains(list.id) && !ids.contains(list.id)) list,
    ];
    if (result.length > 64) throw const FormatException('分类和列表合计最多 64 个');
    return List.unmodifiable(result);
  }
}
