// [INPUT]: 仙侣洞天的已换行首屏、分页状态与查询标题。
// [OUTPUT]: 无编号概况事实与只读分页预览。
// [POS]: 宿主增量预览；完整目录和操作由适配包解析。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_rendition.dart';

class AnsiDongtian {
  static final _border = RegExp(r'^={8,}$');
  static final _divider = RegExp(r'^-{8,}$');
  static final _heading = RegExp(r'^【([^】]{1,32})】(?:\s+(.+))?$');
  static final _field = RegExp(r'^([^：:]{1,20})\s*[：:]\s*(\S.{0,255})$');
  static final _building = RegExp(
    r'^[●○]\s*(炼丹炉|锻造台|灵兽圈)\s*((?:已解锁|未解锁)(?:\s*[（(][^（）()]{1,48}[)）])?)(?:\s+指令[：:]\s*[a-z][a-z0-9_-]*)?$',
  );
  static const _fields = {'境界', '等级', '灵脉恢复加成', '灵草储量', '灵田', '自动升级'};
  static String? titleOf(String query) => switch (query.trim()) {
    'help dongtian' || 'dongtian help' => '洞天帮助',
    final q when q == 'dongtian' || q.startsWith('dongtian ') => '洞天福地',
    _ => null,
  };

  // 仅读指向洞天福地的第一页；等级、数量和中文数字保持服务器原值。
  static List<CatalogEntry> overview(Iterable<String> rows) {
    final facts = <String, String>{}, conflicts = <String>{};
    var started = false, dungeon = false;
    for (final row in rows) {
      final text = AnsiRendition.text(row).trim();
      if (text.isEmpty || _border.hasMatch(text) || _divider.hasMatch(text)) {
        continue;
      }
      final heading = _heading.firstMatch(text)?[1];
      if (!started) {
        if (heading != '洞天福地') return const [];
        started = true;
        continue;
      }
      if (heading != null) {
        if (heading != '副本' || dungeon) break;
        dungeon = true;
        continue;
      }
      final field = _field.firstMatch(text);
      final building = dungeon ? null : _building.firstMatch(text);
      final name = building?[1] ?? field?[1]?.replaceAll(RegExp(r'[\s　]+'), '');
      final value = building?[2] ?? field?[2];
      if (name == null ||
          value == null ||
          building == null && !_fields.contains(name) ||
          dungeon && name != '自动升级') {
        continue;
      }
      if (facts.containsKey(name) && facts[name] != value) conflicts.add(name);
      facts[name] = value;
    }
    return [
      for (final f in facts.entries)
        if (!conflicts.contains(f.key))
          CatalogEntry(name: f.key, type: '洞天概况', detail: f.value),
    ];
  }

  static List<GameEvent> _overviewPage(
    String title,
    String raw,
    List<CatalogEntry> facts,
  ) => [
    GameEvent(
      EventKind.panel,
      '$title\n$raw',
      panelPart: PanelPart.body,
      catalog: CatalogSnapshot(title: title, raw: raw, entries: facts),
    ),
    GameEvent(
      EventKind.panel,
      '',
      panelPart: PanelPart.primaryActions,
      actions: [
        GameAction(
          key: 'section-0',
          label: '洞天概况',
          command: '',
          subtitle: facts
              .map((entry) => '${entry.name}　${entry.detail}')
              .join('\n'),
        ),
      ],
    ),
  ];

  static List<GameEvent>? preview(
    String title,
    String raw,
    Iterable<String> completedRows,
  ) {
    if (raw.length > 1024 * 1024) return null;
    final facts = overview(completedRows);
    return facts.isEmpty ? null : _overviewPage(title, raw, facts);
  }
}
