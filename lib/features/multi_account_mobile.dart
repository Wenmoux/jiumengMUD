// [INPUT]: 多账号名册、单会话快照与手机竖屏头像角标触发。
// [OUTPUT]: 手机端 M2 方案：左下角头像数字/告警角标与半屏「群侠名册」抽屉（含同心群令）。
// [POS]: 手机端零顶栏占地，不破坏 S1 圆形立绘与单击打开修行罗盘的既有交互。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/session.dart';
import 'jianghu_ui.dart';
import 'multi_account_bar.dart';
import 'multi_account_controller.dart';

/// 手机 M2 左下头像角标：单号显示轻量 `+`/数字，多号显示角色总数并在告警时朱砂高亮。
class MobileAvatarMultiBadge extends StatelessWidget {
  const MobileAvatarMultiBadge({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final MultiAccountController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.overview,
      builder: (context, _) {
        final count = controller.sessions.all.length;
        final alerts = controller.alertCount;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final gold = Jianghu.gold(context);
        final cinnabar = Jianghu.cinnabar(context);
        final hasMultiple = count > 1;
        final badgeColor = alerts > 0
            ? const Color(0xffb83227)
            : hasMultiple
            ? cinnabar
            : Color.alphaBlend(
                gold.withValues(alpha: dark ? .28 : .22),
                Jianghu.elevated(context),
              );
        final textColor = alerts > 0 || hasMultiple
            ? Theme.of(context).colorScheme.onPrimary
            : (dark ? gold : Jianghu.ink(context));

        return Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('mobile-multi-account-badge'),
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Tooltip(
              message: '群侠名册（$count 号）',
              child: Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: alerts > 0
                        ? const Color(0xffffd8b0)
                        : Jianghu.raised(context),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? .38 : .18),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Text(
                  hasMultiple ? '$count' : '+',
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1.05,
                    fontWeight: FontWeight.w700,
                    color: textColor,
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

/// 手机 M2 半屏「群侠名册」抽屉（纯 M2，无 M1 顶栏切换）。
Future<void> showMobileMultiAccountDrawer(
  BuildContext context,
  MultiAccountController controller,
) async {
  await controller.refreshSavedProfiles();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) =>
        _MobileMultiAccountDrawer(controller: controller),
  );
}

class _MobileMultiAccountDrawer extends StatefulWidget {
  const _MobileMultiAccountDrawer({required this.controller});

  final MultiAccountController controller;

  @override
  State<_MobileMultiAccountDrawer> createState() =>
      _MobileMultiAccountDrawerState();
}

class _MobileMultiAccountDrawerState extends State<_MobileMultiAccountDrawer> {
  final _command = TextEditingController();
  final _selected = <GameSession>{};
  final _known = <GameSession>{};
  String _feedback = '';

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

  Future<void> _sendBroadcast([String? override]) async {
    final text = (override ?? _command.text).trim();
    if (text.isEmpty) return;
    final targets = [
      for (final s in widget.controller.orderedSessions)
        if (_selected.contains(s)) s,
    ];
    final count = await widget.controller.broadcastCommand(text, targets);
    if (!mounted) return;
    setState(() {
      _feedback = count > 0 ? '已群发 $count 号' : '无可用在线目标';
      if (override == null && count > 0) _command.clear();
    });
  }

  void _cycleStagger() {
    const steps = [0, 200, 300, 500];
    final current = widget.controller.config.staggerMs;
    final next = steps[(steps.indexOf(current) + 1) % steps.length];
    widget.controller.setStaggerMs(next);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final cinnabar = Jianghu.cinnabar(context);
    final accent = dark ? gold : cinnabar;
    final screenH = MediaQuery.sizeOf(context).height;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (screenH * 0.62).clamp(320.0, 620.0),
        ),
        child: Material(
          key: const ValueKey('mobile-multi-account-drawer'),
          color: Jianghu.raised(context),
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            side: BorderSide(
              color: accent.withValues(alpha: dark ? .45 : .38),
              width: 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          elevation: 0,
          child: ListenableBuilder(
            listenable: widget.controller.overview,
            builder: (context, _) {
              final ctrl = widget.controller;
              final ordered = ctrl.orderedSessions;
              for (final s in ctrl.sessions.all) {
                if (_known.add(s)) _selected.add(s);
              }
              _selected.removeWhere((s) => !ctrl.hasSession(s));
              _known.removeWhere((s) => !ctrl.hasSession(s));

              final onlineCount = ctrl.onlineCount;
              final alertCount = ctrl.alertCount;
              final allSelected =
                  ordered.isNotEmpty && ordered.every(_selected.contains);

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 2,
                    color: accent.withValues(alpha: dark ? .65 : .55),
                  ),
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(top: 8, bottom: 6),
                      decoration: BoxDecoration(
                        color: Jianghu.line(context),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 8, 8),
                    child: Row(
                      children: [
                        const InkSeal('名册', size: 26),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '群侠名册',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: dark ? gold : Jianghu.ink(context),
                                  fontFamilyFallback: Jianghu.serif,
                                ),
                              ),
                              Text(
                                '$onlineCount号在线${alertCount > 0 ? ' · $alertCount告警' : ''}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: alertCount > 0
                                      ? accountToneColor(
                                          context,
                                          AccountRunTone.warning,
                                        )
                                      : Jianghu.muted(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            ctrl.openAccountsPicker?.call();
                          },
                          icon: Icon(Icons.add, size: 14, color: gold),
                          label: const Text(
                            '上号',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: dark ? gold : Jianghu.ink(context),
                            backgroundColor: Jianghu.bronzeTint(context),
                            side: BorderSide(
                              color: gold.withValues(alpha: dark ? .45 : .42),
                            ),
                            minimumSize: const Size(0, 28),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.pop(context),
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.close,
                            size: 18,
                            color: Jianghu.muted(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (ctrl.config.squads.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 6,
                          children: [
                            Text(
                              '编队：',
                              style: TextStyle(
                                fontSize: 11,
                                color: Jianghu.muted(context),
                              ),
                            ),
                            for (final sq in ctrl.config.squads)
                              ActionChip(
                                avatar: Icon(
                                  Icons.group_add,
                                  size: 14,
                                  color: gold,
                                ),
                                label: Text(
                                  sq.name,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  Navigator.pop(context);
                                  ctrl.launchSquad(sq);
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                  Divider(height: 1, color: Jianghu.line(context)),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      itemCount: ordered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 7),
                      itemBuilder: (context, index) => buildAccountSnapshot(
                        ctrl,
                        ordered[index],
                        (snap) => _MobileAccountCard(
                          index: index,
                          snapshot: snap,
                          controller: ctrl,
                          onSwitch: () {
                            ctrl.selectSession(snap.session);
                            Navigator.pop(context);
                          },
                        ),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: Jianghu.line(context)),
                  Container(
                    color: Jianghu.well(context),
                    padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            spacing: 6,
                            children: [
                              Icon(
                                Icons.bolt,
                                size: 14,
                                color: dark ? gold : cinnabar,
                              ),
                              Text(
                                '同心群令',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Jianghu.ink(context),
                                ),
                              ),
                              FilterChip(
                                label: const Text(
                                  '全选',
                                  style: TextStyle(fontSize: 10.5),
                                ),
                                selected: allSelected,
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                onSelected: (v) {
                                  setState(() {
                                    if (v) {
                                      _selected.addAll(ordered);
                                    } else {
                                      _selected.clear();
                                    }
                                  });
                                },
                              ),
                              InkWell(
                                onTap: _cycleStagger,
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  height: 24,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: Jianghu.tileDecoration(
                                    context,
                                    radius: 5,
                                  ),
                                  child: Text(
                                    '${ctrl.config.staggerMs}ms',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Jianghu.muted(context),
                                    ),
                                  ),
                                ),
                              ),
                              for (final (label, cmd) in [
                                ('打坐', 'dazuo 40'),
                                ('回血', ctrl.config.healCommand),
                                ('停机', 'halt'),
                              ])
                                ActionChip(
                                  label: Text(
                                    label,
                                    style: const TextStyle(fontSize: 10.5),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onPressed: () => _sendBroadcast(cmd),
                                ),
                            ],
                          ),
                        ),
                        Row(
                          spacing: 6,
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 34,
                                child: TextField(
                                  key: const ValueKey('mobile-broadcast-input'),
                                  controller: _command,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: InputDecoration(
                                    hintText: _feedback.isNotEmpty
                                        ? _feedback
                                        : '输入全号群发指令…',
                                    hintStyle: TextStyle(
                                      fontSize: 11.5,
                                      color: Jianghu.muted(context),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                  onSubmitted: (_) => _sendBroadcast(),
                                ),
                              ),
                            ),
                            FilledButton(
                              key: const ValueKey('mobile-broadcast-send'),
                              onPressed: ctrl.broadcastRunning
                                  ? null
                                  : () => _sendBroadcast(),
                              style: FilledButton.styleFrom(
                                backgroundColor: cinnabar,
                                foregroundColor: Theme.of(context)
                                    .colorScheme
                                    .onPrimary,
                                minimumSize: const Size(60, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              child: const Text(
                                '群发',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MobileAccountCard extends StatelessWidget {
  const _MobileAccountCard({
    required this.index,
    required this.snapshot,
    required this.controller,
    required this.onSwitch,
  });

  final int index;
  final MultiAccountSnapshot snapshot;
  final MultiAccountController controller;
  final VoidCallback onSwitch;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final cinnabar = Jianghu.cinnabar(context);
    final toneColor = accountToneColor(context, snapshot.tone);
    final hpRatio = snapshot.hpRatio ?? (snapshot.online ? 1.0 : 0.0);
    final mpRatio = snapshot.mpRatio ?? (snapshot.online ? 1.0 : 0.0);

    final Color bg;
    final Color border;
    if (snapshot.isAlert) {
      bg = Color.alphaBlend(
        const Color(0xffa8382b).withValues(alpha: dark ? .18 : .09),
        Jianghu.tile(context),
      );
      border = toneColor.withValues(alpha: .72);
    } else if (snapshot.selected) {
      bg = Jianghu.elevated(context);
      border = gold.withValues(alpha: dark ? .68 : .56);
    } else {
      bg = Jianghu.tile(context);
      border = Jianghu.line(context);
    }

    return Container(
      key: ValueKey('mobile-account-card-$index'),
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border, width: snapshot.selected ? 1.2 : 1.0),
      ),
      child: Row(
        spacing: 9,
        children: [
          MultiAccountAvatar(snapshot: snapshot, size: 40),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Row(
                  spacing: 5,
                  children: [
                    Flexible(
                      child: Text(
                        snapshot.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Jianghu.ink(context),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Jianghu.bronzeTint(context),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: gold.withValues(alpha: .32),
                          width: .7,
                        ),
                      ),
                      child: Text(
                        '${snapshot.realmShort} · ${snapshot.protocolTag}',
                        style: TextStyle(
                          fontSize: 9.5,
                          color: Jianghu.muted(context),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: toneColor.withValues(alpha: dark ? .22 : .14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        snapshot.statusLabel,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: toneColor,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  snapshot.room,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
                ),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: _MobileVitalMeter(
                        label: 'HP ${(hpRatio * 100).round()}%',
                        ratio: hpRatio,
                        color: const Color(0xffcc5e58),
                      ),
                    ),
                    Expanded(
                      child: _MobileVitalMeter(
                        label: 'MP ${(mpRatio * 100).round()}%',
                        ratio: mpRatio,
                        color: const Color(0xff5b99c4),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 4,
            children: [
              if (snapshot.selected)
                OutlinedButton(
                  onPressed: null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(52, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('当前', style: TextStyle(fontSize: 11)),
                )
              else
                FilledButton(
                  key: ValueKey('mobile-switch-$index'),
                  onPressed: onSwitch,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(52, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('切入', style: TextStyle(fontSize: 11)),
                ),
              if (snapshot.lowHp && snapshot.session.canSend)
                OutlinedButton(
                  key: ValueKey('mobile-heal-$index'),
                  onPressed: () => controller.quickHeal(snapshot.session),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: cinnabar,
                    side: BorderSide(color: cinnabar.withValues(alpha: .78)),
                    minimumSize: const Size(52, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('急救', style: TextStyle(fontSize: 11)),
                )
              else if (!snapshot.online && snapshot.session.canReconnect)
                OutlinedButton(
                  onPressed: () =>
                      controller.reconnectSession(snapshot.session),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(52, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('重连', style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MobileVitalMeter extends StatelessWidget {
  const _MobileVitalMeter({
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
      spacing: 4,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 9.5, color: Jianghu.muted(context)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: Jianghu.line(context).withValues(alpha: .42),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
      ],
    );
  }
}
