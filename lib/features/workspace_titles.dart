// [INPUT]: 称号分类和详情回包、名册说明及原命令回调。
// [OUTPUT]: 称号分类侧栏、详情列表和固定分页。
// [POS]: 工作台称号面板。分类和详情独立滚动，共用纸面按钮和分页栏。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _TitleSheet extends StatelessWidget {
  const _TitleSheet({
    required this.categories,
    required this.entries,
    required this.copy,
    required this.submit,
    required this.openMenu,
  });

  final GameEvent categories;
  final List<GameEvent> entries;
  final String copy;
  final _SubmitOrders submit;
  final void Function(GameAction) openMenu;

  @override
  Widget build(BuildContext context) {
    final titles = <GameAction>[];
    final pages = <GameAction>[];
    for (final action in entries.expand((event) => event.actions)) {
      (action.command.startsWith('querytitles page ') ? pages : titles).add(
        action,
      );
    }
    final hasCopy = visibleText(copy).trim().isNotEmpty;
    final summary = _PanelCopy(copy, onCommand: (order) => submit([order]));
    return LayoutBuilder(
      builder: (context, box) {
        final fixedSummary = hasCopy && box.maxHeight >= 144;
        final compact = box.maxWidth < 335;
        final inset = compact ? 6.0 : 10.0;
        final width = (box.maxWidth * .28).clamp(58.0, 146.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (fixedSummary)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Jianghu.recessed(context),
                  border: Border(
                    bottom: BorderSide(color: Jianghu.line(context)),
                  ),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * .24),
                  child: SingleChildScrollView(
                    primary: false,
                    padding: EdgeInsets.all(inset),
                    child: summary,
                  ),
                ),
              ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: width,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Jianghu.recessed(context).withValues(alpha: .6),
                        border: Border(
                          right: BorderSide(color: Jianghu.line(context)),
                        ),
                      ),
                      child: ListView(
                        key: const ValueKey('title-categories'),
                        primary: false,
                        padding: EdgeInsets.all(inset),
                        children: [
                          if (width >= 104) ...[
                            const _PanelCaption('称号分类'),
                            const SizedBox(height: 7),
                          ],
                          _InteractionGrid(
                            categories,
                            submit,
                            columns: 1,
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      key: ObjectKey(entries.lastOrNull),
                      primary: false,
                      padding: EdgeInsets.all(inset),
                      children: [
                        if (hasCopy && !fixedSummary)
                          Padding(
                            padding: EdgeInsets.only(bottom: inset),
                            child: summary,
                          ),
                        if (titles.isEmpty)
                          const _Hint('本页暂无称号')
                        else
                          _InteractionGrid(
                            GameEvent(EventKind.panel, '', actions: titles),
                            submit,
                            columns: 1,
                            openMenu: openMenu,
                            compact: compact,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (pages.isNotEmpty && box.maxHeight >= 70)
              _PaperPager(pages, submit),
          ],
        );
      },
    );
  }
}
