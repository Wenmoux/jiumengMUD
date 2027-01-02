// [INPUT]: 本地页签来源、适配包字段规则和当前页的完整行。
// [OUTPUT]: 本地命令的只读字段预览、分页与回包代次核验。
// [POS]: 会话与解析工作线程之间的预览调度，完整回包由正式查询提交。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

class _AnsiOverview {
  int lines = 0;
  bool parsing = false;
  Map<String, String> fields = const {};
}

extension _AnsiOverviewSession on GameSession {
  void _showAnsiPartial(AnsiAdapterMatch match) {
    final presentation = match.rule.spec['presentation'] as Map;
    final preview = presentation['localOverview'] == true && _localCommandMenu;
    final overview = preview
        ? (_ansiRefresh.overview ??= _AnsiOverview())
        : null;
    final lines = ansiPanels.lines;
    final count =
        lines.isNotEmpty && ansiPanels.paging && ansiPanels.isPager(lines.last)
        ? lines.length - 1
        : lines.length;
    if (overview != null && count > overview.lines && !overview.parsing) {
      unawaited(_readOverview(overview, match, count));
    }
    if (overview?.parsing == true &&
        ansiPanels.waiting &&
        _ansiRefresh.anchor != null) {
      return;
    }
    final fields =
        overview != null && !overview.parsing && count == overview.lines
        ? overview.fields
        : const <String, String>{};
    if (ansiPanels.paging) {
      final request = _ansiRefresh.catalogRequest;
      final existing = request?.result == CatalogResult.complete;
      if (existing && fields.isEmpty) return;
      final raw = ansiPanels.source;
      final snapshot = CatalogSnapshot(
        title: match.rule.title,
        raw: raw,
        entries: [
          for (final field in fields.entries)
            CatalogEntry(
              name: field.key,
              detail: field.value,
              type: presentation['factType'] as String? ?? match.rule.title,
            ),
        ],
      );
      // 翻页和返回立即可用。异步字段只补入原页，不重签用户已经看到的按钮。
      if (existing) {
        if (!catalogLedger.attachPageFields(request!, snapshot)) return;
        panelOutput = [
          for (final item in panelOutput)
            if (item.panelPart == PanelPart.body)
              GameEvent(
                EventKind.panel,
                item.text,
                panelPart: PanelPart.body,
                catalog: snapshot,
                catalogRequest: request,
              )
            else
              item,
        ];
        panel = panelOutput.last;
      } else {
        for (final event in _bindCatalogEvents([
          GameEvent(
            EventKind.panel,
            '${match.rule.title}\n$raw\n本页尚未收齐，当前仅显示原文。',
            panelPart: PanelPart.body,
            catalog: snapshot,
          ),
          if (ansiPanels.relatedActions.isNotEmpty)
            GameEvent(
              EventKind.panel,
              '',
              panelPart: PanelPart.secondaryActions,
              actions: ansiPanels.relatedActions,
            ),
        ])) {
          _mergePanel(event);
        }
      }
    } else {
      final body = fields.isEmpty
          ? '正在读取完整回包…'
          : fields.entries.map((e) => '${e.key}　${e.value}').join('\n');
      final text = '${match.rule.title}\n$body';
      if (_ansiRefresh.anchor != null && panel?.text == text) return;
      _mergePanel(GameEvent(EventKind.panel, text, panelPart: PanelPart.body));
    }
    _ansiRefresh.anchor = panel;
    _notify();
  }

  Future<void> _readOverview(
    _AnsiOverview overview,
    AnsiAdapterMatch match,
    int count,
  ) async {
    final request = _ansiRefresh.catalogRequest;
    if (request == null) return;
    final revision = ansiPanels.revision;
    final generation = _generation;
    final scene = roomRevision;
    overview.parsing = true;
    final body = ansiPanels.lines.take(count).join('\n');
    try {
      overview.fields = await parseAnsiOverview(match, body);
    } on Exception {
      overview.fields = const {};
    } finally {
      overview.lines = count;
      overview.parsing = false;
    }
    if (_disposed ||
        generation != _generation ||
        scene != roomRevision ||
        revision != ansiPanels.revision ||
        !identical(overview, _ansiRefresh.overview) ||
        !identical(match, _ansiRefresh.ruleMatch) ||
        !identical(request, _ansiRefresh.catalogRequest) ||
        !catalogLedger.current(request) ||
        !identical(panel, _ansiRefresh.anchor) ||
        (!ansiPanels.waiting && !ansiPanels.paging)) {
      return;
    }
    _showAnsiPartial(match);
  }
}
