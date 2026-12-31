// [INPUT]: 场景说明与观察动作、舞台宽高、Flutter 主题及关闭回调。
// [OUTPUT]: 横竖屏共用舞台、场景说明与纸面信笺。
// [POS]: 所有信笺覆盖阅读页，未遮住的见闻继续显示和刷新。控制区与信笺切换均保留阅读页挂载层级。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceStage on _WorkspaceState {
  Widget _roomPaperSlot({
    required bool narrow,
    Widget? description,
    Widget? roomControls,
  }) {
    final panel = _activeRoomPanel(narrow: narrow);
    final journal = _sceneJournal(narrow: narrow, description: description);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      key: const ValueKey('room-paper-slot'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: panel != null,
            child: Column(
              spacing: 3,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: journal),
                ?roomControls,
              ],
            ),
          ),
          if (panel != null)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: dark ? .38 : .15),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ?panel,
        ],
      ),
    );
  }

  Widget _sceneJournal({required bool narrow, Widget? description}) =>
      DecoratedBox(
        decoration: Jianghu.wellDecoration(context),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: InkWashBackdrop(
            child: LayoutBuilder(
              builder: (context, bounds) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (description != null && bounds.maxHeight >= 124)
                    KeyedSubtree(
                      key: const ValueKey('room-scene-description'),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: bounds.maxHeight * (narrow ? .56 : .64),
                        ),
                        child: description,
                      ),
                    ),
                  if (bounds.maxHeight >= 152)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        narrow ? 6 : 12,
                        narrow ? 2 : 5,
                        narrow ? 6 : 12,
                        narrow ? 1 : 2,
                      ),
                      child: _sectionHeading(
                        '江湖见闻',
                        Icons.auto_stories_outlined,
                        compact: narrow,
                      ),
                    ),
                  Expanded(child: _eventLog(portrait: narrow)),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _sceneDescription(bool short, {bool desktop = false}) {
    final text = widget.session.description;
    final hasText = text.isNotEmpty && !descriptionHidden;
    final sceneAction = desktop
        ? null
        : _observation?.command == 'look'
        ? null
        : _observation;
    final mainAction = sceneAction == null
        ? null
        : _portraitLink(
            sceneAction.label,
            () => _sendCommand(sceneAction.command),
            compact: !desktop,
          );
    final expand = hasText
        ? _portraitLink(
            descriptionExpanded ? '收起' : '展开',
            () => _refresh(() => descriptionExpanded = !descriptionExpanded),
            compact: !desktop,
          )
        : null;
    final display = _portraitLink(
      descriptionHidden ? '显示' : '隐藏',
      () => _refresh(() => descriptionHidden = !descriptionHidden),
      compact: !desktop,
    );
    final gold = Jianghu.gold(context);
    final muted = Jianghu.muted(context);
    final bodySize = desktop
        ? 12.5
        : ((MediaQuery.sizeOf(context).width * 17.2) / 590.0).clamp(
            short ? 10.6 : 11.0,
            12.2,
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Jianghu.raised(context).withValues(alpha: .86),
        border: Border(
          left: BorderSide(color: gold.withValues(alpha: .65), width: 2.5),
          bottom: BorderSide(
            color: Jianghu.line(context).withValues(alpha: .78),
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          desktop ? 10 : 6,
          1,
          desktop ? 6 : 5,
          hasText ? (desktop ? 5 : 3.5) : 1,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child:
                        mainAction ??
                        _portraitText(
                          descriptionHidden ? '场景介绍已隐藏' : '场景',
                          size: desktop ? 11.5 : 10.5,
                          bold: !descriptionHidden,
                          color: descriptionHidden ? muted : gold,
                        ),
                  ),
                ),
                ?expand,
                display,
              ],
            ),
            if (hasText)
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: descriptionExpanded
                        ? (desktop ? 120 : 108)
                        : (desktop ? 44 : (short ? 34 : 40)),
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    child: GameRichText(
                      text,
                      onCommand: _activateServerAction,
                      selectable: false,
                      maxLines: descriptionExpanded ? null : (short ? 2 : 3),
                      style: TextStyle(
                        fontSize: bodySize,
                        height: desktop ? 1.35 : 1.30,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _paperCard({
    required String title,
    required Widget content,
    required VoidCallback close,
    required bool narrow,
    required double width,
    bool expanded = false,
    bool form = false,
    Key? key,
    VoidCallback? onExpand,
  }) {
    final panelWidth = narrow || expanded ? double.infinity : width;
    final paperBg = Jianghu.raised(context);
    final paperBorder = Jianghu.gold(context).withValues(alpha: .68);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, stage) {
        final availableWidth = math.max(0.0, stage.maxWidth);
        final availableHeight = math.max(0.0, stage.maxHeight);
        final fillStage = !form && stage.maxHeight.isFinite;
        final maxHeight = stage.maxHeight.isFinite
            ? availableHeight
            : MediaQuery.sizeOf(context).height *
                  (expanded
                      ? .92
                      : form
                      ? .58
                      : .88);
        return Align(
          alignment: fillStage ? Alignment.topCenter : Alignment.center,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: availableWidth,
              maxHeight: maxHeight,
            ),
            child: SizedBox(
              width: panelWidth.clamp(0, availableWidth),
              height: fillStage ? maxHeight : null,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): close,
                },
                child: Focus(
                  autofocus: !form,
                  child: DecoratedBox(
                    key: key,
                    decoration: BoxDecoration(
                      color: paperBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: paperBorder, width: 1.25),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: dark ? 0.52 : 0.16,
                          ),
                          blurRadius: 22,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: Material(
                        color: Colors.transparent,
                        child: Column(
                          mainAxisSize: fillStage
                              ? MainAxisSize.max
                              : MainAxisSize.min,
                          children: [
                            _panelHeader(
                              title,
                              close,
                              compact: narrow,
                              expanded: expanded,
                              onExpand: onExpand,
                            ),
                            if (fillStage)
                              Expanded(
                                child: Material(
                                  color: Jianghu.well(context),
                                  child: content,
                                ),
                              )
                            else
                              Flexible(
                                child: Material(
                                  color: Jianghu.well(context),
                                  child: content,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
