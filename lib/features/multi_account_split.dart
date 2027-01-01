// [INPUT]: 多账号名册、单会话快照、PC 样式开关状态与主工作台子树。
// [OUTPUT]: 桌面统一外壳、PC 样式 B（极简顶栏 + 主副 7:3 非对称分屏 + 底部同心群令）与快捷键。
// [POS]: 保持 mainWorkspace 在 Widget 树中的结构槽位不变，确保玉签与分屏无损切换。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/session.dart';
import '../preferences/multi_account_preferences.dart';
import 'jianghu_ui.dart';
import 'multi_account_bar.dart';
import 'multi_account_controller.dart';

class MultiAccountDesktopShell extends StatefulWidget {
  const MultiAccountDesktopShell({
    super.key,
    required this.controller,
    required this.desktopMode,
    required this.dark,
    required this.onToggleTheme,
    required this.onEnterPortrait,
    required this.onOpenAccounts,
    required this.mainWorkspace,
  });

  final MultiAccountController controller;
  final bool desktopMode;
  final bool dark;
  final VoidCallback onToggleTheme;
  final VoidCallback onEnterPortrait;
  final VoidCallback onOpenAccounts;
  final Widget mainWorkspace;

  @override
  State<MultiAccountDesktopShell> createState() =>
      _MultiAccountDesktopShellState();
}

class _MultiAccountDesktopShellState extends State<MultiAccountDesktopShell> {
  static const _digitKeys = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  KeyEventResult _handleShortcut(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (!widget.desktopMode || widget.controller.workspaceOverlayActive) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isControlPressed || keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      widget.controller.cycleSession(reverse: keyboard.isShiftPressed);
      return KeyEventResult.handled;
    }
    final idx = _digitKeys.indexOf(event.logicalKey);
    if (idx >= 0 && idx < widget.controller.orderedSessions.length) {
      widget.controller.selectByIndex(idx);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onKeyEvent: _handleShortcut,
      child: ListenableBuilder(
        listenable: widget.controller.overview,
        builder: (context, _) {
          final ctrl = widget.controller;
          final showChrome = widget.desktopMode && !ctrl.workspaceOverlayActive;
          final isSplit = ctrl.config.pcStyle == PcMultiAccountStyle.split73;
          final framed = isSplit && showChrome;

          return Material(
            color: Jianghu.paper(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showChrome)
                  isSplit
                      ? _StyleBMinimalTopBar(
                          controller: ctrl,
                          dark: widget.dark,
                          onToggleTheme: widget.onToggleTheme,
                          onEnterPortrait: widget.onEnterPortrait,
                          onOpenAccounts: widget.onOpenAccounts,
                        )
                      : MultiAccountTopTabBar(
                          controller: ctrl,
                          dark: widget.dark,
                          onToggleTheme: widget.onToggleTheme,
                          onEnterPortrait: widget.onEnterPortrait,
                          onOpenAccounts: widget.onOpenAccounts,
                        ),
                Expanded(
                  key: const ValueKey('multi-account-shell-body'),
                  child: Padding(
                    padding: framed
                        ? const EdgeInsets.fromLTRB(8, 8, 8, 6)
                        : EdgeInsets.zero,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          key: const ValueKey('multi-account-main-pane'),
                          flex: 7,
                          child: _MainWorkspaceFrame(
                            ribbon: framed
                                ? buildAccountSnapshot(
                                    ctrl,
                                    ctrl.sessions.selected,
                                    (snap) => _ActiveRibbon(snapshot: snap),
                                  )
                                : null,
                            child: widget.mainWorkspace,
                          ),
                        ),
                        if (framed) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: _SecondaryMonitorColumn(
                              controller: ctrl,
                              onOpenAccounts: widget.onOpenAccounts,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (framed) _DockedBroadcastBar(controller: ctrl),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MainWorkspaceFrame extends StatelessWidget {
  const _MainWorkspaceFrame({required this.ribbon, required this.child});

  final Widget? ribbon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final framed = ribbon != null;
    final decoration = framed
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: gold.withValues(alpha: dark ? .52 : .42),
              width: 1.1,
            ),
          )
        : const BoxDecoration();

    return DecoratedBox(
      decoration: decoration,
      child: ClipRRect(
        borderRadius: framed ? BorderRadius.circular(7) : BorderRadius.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?ribbon,
            Expanded(
              key: const ValueKey('multi-account-main-slot'),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveRibbon extends StatelessWidget {
  const _ActiveRibbon({required this.snapshot});

  final MultiAccountSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final toneColor = accountToneColor(context, snapshot.tone);
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.alphaBlend(
              gold.withValues(alpha: dark ? .14 : .11),
              Jianghu.raised(context),
            ),
            Jianghu.raised(context),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: gold.withValues(alpha: dark ? .35 : .28)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(shape: BoxShape.circle, color: toneColor),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '主号 · ${snapshot.displayName} · ${snapshot.realmName} (${snapshot.protocolTag})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: dark ? gold : Jianghu.ink(context),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${snapshot.statusLabel} · ${snapshot.room}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
          ),
        ],
      ),
    );
  }
}

class _StyleBMinimalTopBar extends StatelessWidget {
  const _StyleBMinimalTopBar({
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
  Widget build(BuildContext context) {
    final gold = Jianghu.gold(context);
    final totalCount = controller.sessions.all.length;
    final onlineCount = controller.onlineCount;
    final alertCount = controller.alertCount;
    final summaryText = alertCount > 0
        ? '$onlineCount/$totalCount 在线 · $alertCount 告警'
        : totalCount <= 1
        ? '$onlineCount 号在线 · 可点右侧加号多开'
        : '$onlineCount 号同运 · 均在线';
    final summaryColor = alertCount > 0
        ? accountToneColor(context, AccountRunTone.warning)
        : accountToneColor(context, AccountRunTone.active);

    return DecoratedBox(
      key: const ValueKey('multi-account-split-topbar'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.alphaBlend(
              gold.withValues(alpha: dark ? .07 : .06),
              Jianghu.raised(context),
            ),
            Jianghu.raised(context),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: gold.withValues(alpha: dark ? .28 : .32)),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: SizedBox(
          height: 38,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                const InkSeal('旧梦', size: 24),
                const SizedBox(width: 8),
                Text(
                  '旧梦泥巴',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 3,
                    color: dark ? gold : Jianghu.ink(context),
                    fontFamilyFallback: Jianghu.serif,
                  ),
                ),
                const SizedBox(width: 12),
                MultiAccountStyleToggle(
                  style: controller.config.pcStyle,
                  onChanged: controller.setPcStyle,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Jianghu.well(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: alertCount > 0
                            ? summaryColor.withValues(alpha: .55)
                            : Jianghu.line(context).withValues(alpha: .85),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: summaryColor,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            summaryText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: alertCount > 0
                                  ? summaryColor
                                  : Jianghu.muted(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const ValueKey('split-add-btn'),
                  onPressed: onOpenAccounts,
                  icon: Icon(Icons.add, size: 14, color: gold),
                  label: const Text(
                    '编队上号',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                const SizedBox(width: 6),
                if (controller.canOpenActiveSettings) ...[
                  OutlinedButton.icon(
                    onPressed: controller.openActiveSettings,
                    icon: Icon(
                      Icons.tune_outlined,
                      size: 14,
                      color: Jianghu.muted(context),
                    ),
                    label: const Text('机枢设置', style: TextStyle(fontSize: 11.5)),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 26),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
                Container(
                  width: 1,
                  height: 16,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: Jianghu.line(context).withValues(alpha: .75),
                ),
                IconButton(
                  tooltip: dark ? '宣纸明色' : '玄墨深色',
                  onPressed: onToggleTheme,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(28, 28),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: Icon(
                    dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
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
  }
}

class _SecondaryMonitorColumn extends StatelessWidget {
  const _SecondaryMonitorColumn({
    required this.controller,
    required this.onOpenAccounts,
  });

  final MultiAccountController controller;
  final VoidCallback onOpenAccounts;

  @override
  Widget build(BuildContext context) {
    final monitors = controller.secondarySnapshots;
    if (monitors.isEmpty) {
      return _EmptySecondaryState(
        controller: controller,
        onOpenAccounts: onOpenAccounts,
      );
    }
    Widget monitor(int index) => buildAccountSnapshot(
      controller,
      monitors[index].session,
      (snap) => _SecondaryMonitorCard(
        index: index,
        snapshot: snap,
        controller: controller,
      ),
    );

    return LayoutBuilder(
      key: const ValueKey('multi-account-split-monitors'),
      builder: (context, bounds) {
        if (monitors.length <= 2 && bounds.maxHeight >= 360) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              for (var i = 0; i < monitors.length; i++)
                Expanded(
                  key: ObjectKey(monitors[i].session),
                  child: monitor(i),
                ),
            ],
          );
        }
        return ListView.separated(
          itemCount: monitors.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) => SizedBox(
            height: 236,
            key: ObjectKey(monitors[i].session),
            child: monitor(i),
          ),
        );
      },
    );
  }
}

class _EmptySecondaryState extends StatelessWidget {
  const _EmptySecondaryState({
    required this.controller,
    required this.onOpenAccounts,
  });

  final MultiAccountController controller;
  final VoidCallback onOpenAccounts;

  @override
  Widget build(BuildContext context) {
    final gold = Jianghu.gold(context);
    final squads = controller.config.squads;
    return DecoratedBox(
      key: const ValueKey('multi-account-split-monitors'),
      decoration: Jianghu.panelDecoration(context, radius: 8),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const InkSeal('同游', size: 38),
                const SizedBox(height: 12),
                Text(
                  '副号监看席暂空',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Jianghu.ink(context),
                    fontFamilyFallback: Jianghu.serif,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '加开小号或另一区服角色后，此处将实时显示气血、见闻流与快捷急救，并可一键与主号互换。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: Jianghu.muted(context),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: onOpenAccounts,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('添加 / 多开角色'),
                ),
                if (squads.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Divider(color: Jianghu.line(context)),
                  const SizedBox(height: 6),
                  Text(
                    '或拉起已保存编队：',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Jianghu.muted(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final sq in squads)
                        OutlinedButton.icon(
                          onPressed: () => controller.launchSquad(sq),
                          icon: Icon(Icons.group_add, size: 14, color: gold),
                          label: Text(
                            sq.name,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryMonitorCard extends StatefulWidget {
  const _SecondaryMonitorCard({
    required this.index,
    required this.snapshot,
    required this.controller,
  });

  final int index;
  final MultiAccountSnapshot snapshot;
  final MultiAccountController controller;

  @override
  State<_SecondaryMonitorCard> createState() => _SecondaryMonitorCardState();
}

class _SecondaryMonitorCardState extends State<_SecondaryMonitorCard> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submitCommand() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    if (widget.controller.sendDirectCommand(widget.snapshot.session, text)) {
      _input.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = widget.snapshot;
    final ctrl = widget.controller;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final toneColor = accountToneColor(context, snap.tone);
    final hpRatio = snap.hpRatio ?? (snap.online ? 1.0 : 0.0);
    final mpRatio = snap.mpRatio ?? (snap.online ? 1.0 : 0.0);
    final logs = snap.recentLogs;

    return DecoratedBox(
      key: ValueKey('split-monitor-${widget.index}'),
      decoration: Jianghu.panelDecoration(
        context,
        radius: 8,
        borderColor: snap.isAlert
            ? toneColor.withValues(alpha: .78)
            : snap.pinned
            ? gold.withValues(alpha: .62)
            : Jianghu.line(context),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '副号${widget.index + 1} · ${snap.displayName} · ${snap.realmShort}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: dark ? gold : Jianghu.ink(context),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: toneColor.withValues(alpha: dark ? .22 : .13),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: toneColor.withValues(alpha: .48),
                      width: .7,
                    ),
                  ),
                  child: Text(
                    snap.statusLabel,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: toneColor,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                InkWell(
                  onTap: () => ctrl.togglePinMonitor(snap.session),
                  borderRadius: BorderRadius.circular(4),
                  child: Tooltip(
                    message: snap.pinned ? '取消置顶' : '置顶此微窗',
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        snap.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                        size: 13.5,
                        color: snap.pinned ? gold : Jianghu.muted(context),
                      ),
                    ),
                  ),
                ),
                InkWell(
                  key: ValueKey('split-swap-${widget.index}'),
                  onTap: () => ctrl.selectSession(snap.session),
                  borderRadius: BorderRadius.circular(4),
                  child: Tooltip(
                    message: '与主号互换',
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(Icons.open_in_full, size: 14, color: gold),
                    ),
                  ),
                ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                MultiAccountAvatar(snapshot: snap, size: 30),
                Expanded(
                  child: Column(
                    spacing: 4,
                    children: [
                      _LabeledBar(
                        label: '气血 ${(hpRatio * 100).round()}%',
                        ratio: hpRatio,
                        color: const Color(0xffcc5e58),
                      ),
                      _LabeledBar(
                        label: '内力 ${(mpRatio * 100).round()}%',
                        ratio: mpRatio,
                        color: const Color(0xff5b99c4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: Jianghu.wellDecoration(context, radius: 5),
                child: logs.isEmpty
                    ? Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          '${snap.room} · 等待见闻…',
                          style: TextStyle(
                            fontSize: 11,
                            color: Jianghu.muted(context),
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        reverse: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            for (final line in logs)
                              Text(
                                line,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.32,
                                  color: Jianghu.ink(context),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
            Row(spacing: 4, children: _buildQuickActions(context, ctrl, snap)),
            SizedBox(
              height: 28,
              child: TextField(
                controller: _input,
                style: const TextStyle(fontSize: 11.5),
                decoration: InputDecoration(
                  prefixText: '> ',
                  prefixStyle: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: gold,
                  ),
                  hintText: '直接向 ${snap.displayName} 发令…',
                  hintStyle: TextStyle(
                    fontSize: 11,
                    color: Jianghu.muted(context),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                onSubmitted: (_) => _submitCommand(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildQuickActions(
    BuildContext context,
    MultiAccountController ctrl,
    MultiAccountSnapshot snap,
  ) {
    final cinnabar = Jianghu.cinnabar(context);
    Widget btn(
      String label,
      VoidCallback? onPressed, {
      bool highlight = false,
    }) => Expanded(
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 26),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: highlight ? cinnabar : Jianghu.ink(context),
          side: highlight
              ? BorderSide(color: cinnabar.withValues(alpha: .72))
              : null,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 10.5),
        ),
      ),
    );

    if (!snap.online) {
      return [
        btn(
          '重连',
          snap.session.canReconnect
              ? () => ctrl.reconnectSession(snap.session)
              : null,
          highlight: true,
        ),
        btn('切主屏', () => ctrl.selectSession(snap.session)),
        btn(
          '回血',
          snap.session.canSend ? () => ctrl.quickHeal(snap.session) : null,
        ),
        btn(
          '关闭',
          ctrl.sessions.all.length > 1
              ? () => ctrl.closeSession(snap.session)
              : null,
        ),
      ];
    }
    if (snap.lowHp) {
      return [
        btn('急救回血', () => ctrl.quickHeal(snap.session), highlight: true),
        btn('逃跑', () => ctrl.sendDirectCommand(snap.session, 'surrender')),
        btn('切主屏', () => ctrl.selectSession(snap.session)),
        btn('停机', () => ctrl.togglePauseBot(snap.session)),
      ];
    }
    return [
      btn('打坐', () => ctrl.sendDirectCommand(snap.session, 'dazuo 40')),
      btn('回血', () => ctrl.quickHeal(snap.session)),
      btn('切主屏', () => ctrl.selectSession(snap.session)),
      btn(
        snap.robotRunning ? '暂停' : '停机',
        () => ctrl.togglePauseBot(snap.session),
      ),
    ];
  }
}

class _LabeledBar extends StatelessWidget {
  const _LabeledBar({
    required this.label,
    required this.ratio,
    required this.color,
  });

  final String label;
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 6,
      children: [
        SizedBox(
          width: 60,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, color: Jianghu.muted(context)),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 4.5,
              backgroundColor: Jianghu.line(context).withValues(alpha: .42),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
      ],
    );
  }
}

class _DockedBroadcastBar extends StatefulWidget {
  const _DockedBroadcastBar({required this.controller});

  final MultiAccountController controller;

  @override
  State<_DockedBroadcastBar> createState() => _DockedBroadcastBarState();
}

class _DockedBroadcastBarState extends State<_DockedBroadcastBar> {
  final _command = TextEditingController();
  final _selected = <GameSession>{};
  final _known = <GameSession>{};
  String _statusNote = '';

  @override
  void initState() {
    super.initState();
    for (final s in widget.controller.sessions.all) {
      _known.add(s);
      _selected.add(s);
    }
  }

  @override
  void dispose() {
    _command.dispose();
    super.dispose();
  }

  List<MultiAccountSnapshot> _visibleTargets(MultiAccountController ctrl) {
    final all = ctrl.snapshots;
    if (!ctrl.config.sameRealmOnly) return all;
    final active = all.where((s) => s.selected).firstOrNull;
    if (active == null) return all;
    return all.where((s) => s.realmGroupKey == active.realmGroupKey).toList();
  }

  Future<void> _send([String? override]) async {
    final text = (override ?? _command.text).trim();
    if (text.isEmpty) return;
    final ctrl = widget.controller;
    final visible = _visibleTargets(ctrl);
    final targets = [
      for (final snap in visible)
        if (_selected.contains(snap.session)) snap.session,
    ];
    final sent = await ctrl.broadcastCommand(text, targets);
    if (!mounted) return;
    setState(() {
      _statusNote = sent > 0 ? '已群发 $sent 号' : '无可用目标';
      if (override == null && sent > 0) _command.clear();
    });
  }

  void _cycleStagger() {
    const steps = [0, 200, 300, 500];
    final current = widget.controller.config.staggerMs;
    final idx = steps.indexOf(current);
    final next = steps[(idx + 1) % steps.length];
    widget.controller.setStaggerMs(next);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final cfg = ctrl.config;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final cinnabar = Jianghu.cinnabar(context);
    final visible = _visibleTargets(ctrl);

    for (final s in ctrl.sessions.all) {
      if (_known.add(s)) _selected.add(s);
    }
    _selected.removeWhere((s) => !ctrl.hasSession(s));
    _known.removeWhere((s) => !ctrl.hasSession(s));

    if (!cfg.broadcastExpanded) {
      return Container(
        key: const ValueKey('multi-account-broadcast-bar'),
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: Jianghu.raised(context),
          border: Border(
            top: BorderSide(color: gold.withValues(alpha: dark ? .28 : .32)),
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.bolt, size: 14, color: dark ? gold : cinnabar),
            const SizedBox(width: 5),
            Text(
              '同心群令（已收起 · 错峰 ${cfg.staggerMs}ms）',
              style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => ctrl.setBroadcastExpanded(true),
              icon: const Icon(Icons.expand_less, size: 15),
              label: const Text('展开群令条', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('multi-account-broadcast-bar'),
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Jianghu.raised(context),
        border: Border(
          top: BorderSide(color: gold.withValues(alpha: dark ? .30 : .34)),
        ),
      ),
      child: Row(
        spacing: 6,
        children: [
          InkWell(
            onTap: () => ctrl.setBroadcastExpanded(false),
            borderRadius: BorderRadius.circular(4),
            child: Tooltip(
              message: '收起同心群令条',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.bolt, size: 15, color: dark ? gold : cinnabar),
                    const SizedBox(width: 3),
                    Text(
                      '同心群令',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: dark ? gold : Jianghu.ink(context),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.expand_more,
                      size: 14,
                      color: Jianghu.muted(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 4,
                children: [
                  for (var i = 0; i < visible.length; i++)
                    FilterChip(
                      key: ValueKey('broadcast-target-$i'),
                      selected: _selected.contains(visible[i].session),
                      label: Text(
                        visible[i].displayName,
                        style: const TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _selected.add(visible[i].session);
                          } else {
                            _selected.remove(visible[i].session);
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
          FilterChip(
            label: const Text('同服', style: TextStyle(fontSize: 10.5)),
            selected: cfg.sameRealmOnly,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: ctrl.setSameRealmOnly,
          ),
          InkWell(
            onTap: _cycleStagger,
            borderRadius: BorderRadius.circular(5),
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              alignment: Alignment.center,
              decoration: Jianghu.wellDecoration(context, radius: 5),
              child: Text(
                '错峰 ${cfg.staggerMs}ms',
                style: TextStyle(fontSize: 10.5, color: Jianghu.muted(context)),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '快捷群发宏',
            onSelected: (cmd) => _send(cmd),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'dazuo 40', child: Text('全员打坐')),
              PopupMenuItem(value: cfg.healCommand, child: const Text('全员回血')),
              const PopupMenuItem(value: 'hp', child: Text('全员查状态')),
              const PopupMenuItem(value: 'halt', child: Text('全员停机')),
            ],
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              alignment: Alignment.center,
              decoration: Jianghu.wellDecoration(context, radius: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '快捷宏',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: Jianghu.muted(context),
                    ),
                  ),
                  Icon(
                    Icons.arrow_drop_down,
                    size: 14,
                    color: Jianghu.muted(context),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 28,
              child: TextField(
                key: const ValueKey('split-broadcast-input'),
                controller: _command,
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  hintText: _statusNote.isNotEmpty
                      ? _statusNote
                      : '输入同步群发指令，如 dazuo 500 或 exert recover',
                  hintStyle: TextStyle(
                    fontSize: 11,
                    color: Jianghu.muted(context),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
          ),
          FilledButton(
            key: const ValueKey('split-broadcast-send'),
            onPressed: ctrl.broadcastRunning ? null : () => _send(),
            style: FilledButton.styleFrom(
              backgroundColor: cinnabar,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(64, 28),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('群发', style: TextStyle(fontSize: 11.5)),
          ),
        ],
      ),
    );
  }
}
