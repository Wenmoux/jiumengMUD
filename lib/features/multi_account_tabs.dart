// [INPUT]: 名册顺序、角色标签变更、悬停预览与切换回调。
// [OUTPUT]: MultiAccountTopTabBar 按视口创建可拖动标签，独立更新状态。
// [POS]: 桌面玉签入口，编队弹窗与预览卡复用多账号组件。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'multi_account_bar.dart';

// 只有名册结构变化时才需要重新分配标签。状态和未读消息由各标签单独订阅。
class _AccountTabDelegate extends SliverChildBuilderDelegate {
  _AccountTabDelegate(this.order, IndexedWidgetBuilder builder)
    : super(
        builder,
        childCount: order.length + 1,
        findChildIndexCallback: (key) {
          if (key is! ObjectKey) return null;
          final index = order.indexOf(key.value as GameSession);
          return index < 0 ? null : index;
        },
      );
  final List<GameSession> order;

  @override
  bool shouldRebuild(covariant _AccountTabDelegate oldDelegate) =>
      !identical(oldDelegate.order, order);
}

/// PC 样式 A：玉签顶栏 + 悬停「浮玉窥境卡」+ 群令/编队入口（下方保持 100% 完整三栏工作台）。
class MultiAccountTopTabBar extends StatefulWidget {
  const MultiAccountTopTabBar({
    super.key,
    required this.controller,
    required this.dark,
    required this.onToggleTheme,
    required this.onEnterPortrait,
    required this.onOpenAccounts,
  });

  final MultiAccountController controller;
  final bool dark;
  final VoidCallback onToggleTheme;
  final VoidCallback onEnterPortrait;
  final VoidCallback onOpenAccounts;

  @override
  State<MultiAccountTopTabBar> createState() => _MultiAccountTopTabBarState();
}

class _MultiAccountTopTabBarState extends State<MultiAccountTopTabBar> {
  final Map<GameSession, GlobalKey> _tabKeys = {};
  OverlayEntry? _peekEntry;
  GameSession? _hoveredSession;
  Timer? _hoverOpenTimer;
  Timer? _hoverCloseTimer;

  GlobalKey _keyFor(GameSession s) => _tabKeys.putIfAbsent(s, GlobalKey.new);

  @override
  void deactivate() {
    _clearHover();
    super.deactivate();
  }

  @override
  void dispose() {
    _clearHover();
    super.dispose();
  }

  void _clearHover() {
    _hoverOpenTimer?.cancel();
    _hoverOpenTimer = null;
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = null;
    _hoveredSession = null;
    _peekEntry?.remove();
    _peekEntry = null;
  }

  void _onTabHoverEnter(MultiAccountSnapshot snap) {
    if (snap.selected) {
      _clearHover();
      return;
    }
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = null;
    if (_hoveredSession == snap.session && _peekEntry != null) {
      return;
    }
    _hoverOpenTimer?.cancel();
    _hoveredSession = snap.session;
    _hoverOpenTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted || _hoveredSession != snap.session) return;
      _showPeekOverlay(snap.session);
    });
  }

  void _onTabHoverExit(GameSession session) {
    if (_hoveredSession == session) {
      _hoverOpenTimer?.cancel();
      _hoverOpenTimer = null;
    }
    _scheduleClose();
  }

  void _scheduleClose() {
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      _clearHover();
    });
  }

  void _cancelClose() {
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = null;
  }

  void _showPeekOverlay(GameSession target) {
    _peekEntry?.remove();
    _peekEntry = null;
    final key = _tabKeys[target];
    final tabContext = key?.currentContext;
    final overlay = Overlay.maybeOf(context);
    if (tabContext == null || overlay == null) return;
    final box = tabContext.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final topLeft = box.localToGlobal(Offset.zero);
    final size = box.size;
    final screen = MediaQuery.sizeOf(context);
    const cardWidth = 312.0;
    final left = (topLeft.dx + size.width / 2 - cardWidth / 2).clamp(
      8.0,
      (screen.width - cardWidth - 8.0).clamp(8.0, screen.width),
    );
    final top = (topLeft.dy + size.height + 6).clamp(8.0, screen.height - 260);
    final pointerCenter = (topLeft.dx + size.width / 2) - left;

    _peekEntry = OverlayEntry(
      builder: (overlayContext) => Positioned(
        left: left,
        top: top,
        width: cardWidth,
        child: MouseRegion(
          onEnter: (_) => _cancelClose(),
          onExit: (_) => _scheduleClose(),
          child: buildAccountSnapshot(
            widget.controller,
            target,
            (snap) => _HoverPeekCard(
              snapshot: snap,
              controller: widget.controller,
              pointerOffset: pointerCenter.clamp(24.0, cardWidth - 24.0),
              onDismiss: _clearHover,
            ),
          ),
        ),
      ),
    );
    overlay.insert(_peekEntry!);
  }

  Future<void> _showTabContextMenu(
    BuildContext context,
    Offset globalPosition,
    MultiAccountSnapshot snap,
  ) async {
    _clearHover();
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(value: 'switch', child: Text('切入此号')),
        const PopupMenuItem(value: 'heal', child: Text('一键回血')),
        const PopupMenuItem(value: 'halt', child: Text('暂停挂机 / halt')),
        if (snap.session.canReconnect)
          const PopupMenuItem(value: 'reconnect', child: Text('重新连接')),
        if (widget.controller.sessions.all.length > 1)
          const PopupMenuItem(value: 'close', child: Text('关闭此会话')),
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case 'switch':
        widget.controller.selectSession(snap.session);
      case 'heal':
        widget.controller.quickHeal(snap.session);
      case 'halt':
        widget.controller.togglePauseBot(snap.session);
      case 'reconnect':
        await widget.controller.reconnectSession(snap.session);
      case 'close':
        widget.controller.closeSession(snap.session);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.dark;
    final gold = Jianghu.gold(context);
    return ListenableBuilder(
      listenable: widget.controller.overview,
      builder: (context, _) {
        final ctrl = widget.controller;
        final ordered = ctrl.orderedSessions;
        _tabKeys.removeWhere((s, _) => !ctrl.hasSession(s));

        return DecoratedBox(
          key: const ValueKey('multi-account-top-bar'),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.alphaBlend(
                  gold.withValues(alpha: dark ? .08 : .06),
                  Jianghu.raised(context),
                ),
                Jianghu.raised(context),
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: gold.withValues(alpha: dark ? .30 : .34),
              ),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: SizedBox(
              height: 36,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    const InkSeal('旧梦', size: 22),
                    const SizedBox(width: 7),
                    Expanded(
                      child: NotificationListener<ScrollStartNotification>(
                        onNotification: (_) {
                          _clearHover();
                          return false;
                        },
                        child: ListView.custom(
                          key: const ValueKey('account-tabs-scroll'),
                          scrollDirection: Axis.horizontal,
                          childrenDelegate: _AccountTabDelegate(ordered, (
                            context,
                            i,
                          ) {
                            if (i < ordered.length) {
                              final role = ordered[i];
                              return Padding(
                                key: ObjectKey(role),
                                padding: const EdgeInsets.only(right: 5),
                                child: Center(
                                  child: buildAccountSnapshot(
                                    ctrl,
                                    role,
                                    (snap) =>
                                        _buildDraggableTab(context, snap, i),
                                    tabOnly: true,
                                  ),
                                ),
                              );
                            }
                            return Center(
                              child: Tooltip(
                                message: '添加 / 多开角色',
                                child: InkWell(
                                  key: const ValueKey('multi-account-add-btn'),
                                  borderRadius: BorderRadius.circular(5),
                                  onTap: () {
                                    _clearHover();
                                    widget.onOpenAccounts();
                                  },
                                  child: Container(
                                    width: 26,
                                    height: 26,
                                    alignment: Alignment.center,
                                    decoration: Jianghu.wellDecoration(
                                      context,
                                      radius: 5,
                                    ),
                                    child: Icon(
                                      Icons.add,
                                      size: 15,
                                      color: Jianghu.gold(context),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    MultiAccountStyleToggle(
                      style: ctrl.config.pcStyle,
                      onChanged: (next) {
                        _clearHover();
                        ctrl.setPcStyle(next);
                      },
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      key: const ValueKey('multi-account-squad-btn'),
                      onPressed: () {
                        _clearHover();
                        showMultiAccountSquadDialog(context, ctrl);
                      },
                      icon: Icon(
                        Icons.bolt,
                        size: 13.5,
                        color: dark ? gold : Jianghu.cinnabar(context),
                      ),
                      label: const Text(
                        '群令/编队',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 26),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 16,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      color: Jianghu.line(context).withValues(alpha: .75),
                    ),
                    IconButton(
                      tooltip: dark ? '宣纸明色' : '玄墨深色',
                      onPressed: widget.onToggleTheme,
                      style: IconButton.styleFrom(
                        minimumSize: const Size(28, 28),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: Icon(
                        dark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        size: 16.5,
                        color: Jianghu.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDraggableTab(
    BuildContext context,
    MultiAccountSnapshot snap,
    int index,
  ) {
    final canClose = widget.controller.sessions.all.length > 1;
    final tab = _JadeAccountTab(
      tabKey: ValueKey('multi-account-tab-$index'),
      index: index,
      snapshot: snap,
      onTap: () {
        _clearHover();
        widget.controller.selectSession(snap.session);
      },
      onClose: canClose
          ? () {
              _clearHover();
              widget.controller.closeSession(snap.session);
            }
          : null,
      onSecondaryTapDown: (details) =>
          _showTabContextMenu(context, details.globalPosition, snap),
      onHoverEnter: () => _onTabHoverEnter(snap),
      onHoverExit: () => _onTabHoverExit(snap.session),
    );
    return DragTarget<int>(
      onAcceptWithDetails: (details) {
        final from = details.data;
        if (from != index) {
          final target = from < index ? index + 1 : index;
          widget.controller.reorderSession(from, target);
        }
      },
      builder: (context, candidate, _) => LongPressDraggable<int>(
        data: index,
        delay: const Duration(milliseconds: 280),
        feedback: Material(
          color: Colors.transparent,
          child: Opacity(opacity: .88, child: tab),
        ),
        child: Container(
          key: _keyFor(snap.session),
          decoration: candidate.isNotEmpty
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: Jianghu.gold(context), width: 1.3),
                )
              : null,
          child: tab,
        ),
      ),
    );
  }
}

class _JadeAccountTab extends StatefulWidget {
  const _JadeAccountTab({
    required this.tabKey,
    required this.index,
    required this.snapshot,
    required this.onTap,
    required this.onSecondaryTapDown,
    required this.onHoverEnter,
    required this.onHoverExit,
    this.onClose,
  });

  final Key tabKey;
  final int index;
  final MultiAccountSnapshot snapshot;
  final VoidCallback onTap;
  final VoidCallback? onClose;
  final GestureTapDownCallback onSecondaryTapDown;
  final VoidCallback onHoverEnter;
  final VoidCallback onHoverExit;

  @override
  State<_JadeAccountTab> createState() => _JadeAccountTabState();
}

class _JadeAccountTabState extends State<_JadeAccountTab> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final cinnabar = Jianghu.cinnabar(context);
    final toneColor = accountToneColor(context, snapshot.tone);
    final accent = dark ? gold : cinnabar;

    final Color bgColor;
    final Color borderColor;
    if (snapshot.isAlert) {
      bgColor = Color.alphaBlend(
        const Color(0xffa8382b).withValues(alpha: dark ? .20 : .10),
        snapshot.selected ? Jianghu.elevated(context) : Jianghu.tile(context),
      );
      borderColor = toneColor.withValues(alpha: .78);
    } else if (snapshot.selected) {
      bgColor = Jianghu.elevated(context);
      borderColor = accent.withValues(alpha: dark ? .75 : .62);
    } else {
      bgColor = Jianghu.recessed(context);
      borderColor = Jianghu.line(context).withValues(alpha: .92);
    }

    final realmText = snapshot.realmShort.trim();
    final shortcutHint = widget.index < 9 ? ' · Ctrl+${widget.index + 1}' : '';
    final showClose = widget.onClose != null && (_hovered || snapshot.selected);

    return Tooltip(
      message: '${snapshot.displayName} · ${snapshot.realmName}$shortcutHint',
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
          widget.onHoverEnter();
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
          widget.onHoverExit();
        },
        child: GestureDetector(
          key: widget.tabKey,
          onTap: widget.onTap,
          onSecondaryTapDown: widget.onSecondaryTapDown,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: 27,
            constraints: const BoxConstraints(minWidth: 64, maxWidth: 158),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: borderColor,
                width: snapshot.selected ? 1.15 : 0.9,
              ),
              boxShadow: [
                if (snapshot.selected)
                  BoxShadow(
                    color: accent.withValues(alpha: dark ? .16 : .08),
                    blurRadius: 4,
                  ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: EdgeInsets.only(left: 7, right: showClose ? 4 : 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 5.5,
                    height: 5.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: toneColor,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: snapshot.displayName,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: snapshot.selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: snapshot.selected
                                  ? Jianghu.ink(context)
                                  : Jianghu.muted(context),
                            ),
                          ),
                          if (realmText.isNotEmpty)
                            TextSpan(
                              text: '($realmText)',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w400,
                                color: Jianghu.muted(context).withValues(
                                  alpha: snapshot.selected ? .9 : .78,
                                ),
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (snapshot.unreadChat > 0 && !snapshot.selected) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 0.5,
                      ),
                      decoration: BoxDecoration(
                        color: cinnabar,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        snapshot.unreadChat > 9
                            ? '9+'
                            : '${snapshot.unreadChat}',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  ],
                  if (showClose) ...[
                    const SizedBox(width: 3),
                    InkWell(
                      key: ValueKey('multi-account-close-${widget.index}'),
                      onTap: widget.onClose,
                      borderRadius: BorderRadius.circular(3),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.close,
                          size: 11.5,
                          color: Jianghu.muted(context),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
