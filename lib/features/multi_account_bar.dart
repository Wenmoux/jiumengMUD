// [INPUT]: MultiAccountController 名册与会话通知、主题色板与风格切换/加号回调。
// [OUTPUT]: PC 样式 A 玉签顶栏、悬停「浮玉窥境卡」、编队/群令浮窗及共享快照构建器。
// [POS]: PC 端清爽全宽视图；只保留玉签顶栏与悬停预览，不叠放右侧分屏与底部群令条。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:io' show File;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/session.dart';
import '../preferences/multi_account_preferences.dart';
import '../preferences/preferences.dart';
import 'jianghu_ui.dart';
import 'multi_account_controller.dart';

Widget buildAccountSnapshot(
  MultiAccountController controller,
  GameSession session,
  Widget Function(MultiAccountSnapshot snapshot) builder,
) {
  final changes = controller.changesFor(session);
  if (changes == null) return const SizedBox.shrink();
  return ListenableBuilder(
    key: ObjectKey(session),
    listenable: changes,
    builder: (context, _) {
      // 悬浮层可在账号关闭后独立存活到下一帧。
      if (!controller.hasSession(session)) return const SizedBox.shrink();
      return builder(controller.snapshotFor(session));
    },
  );
}

Color accountToneColor(BuildContext context, AccountRunTone tone) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (tone) {
    AccountRunTone.active =>
      dark ? const Color(0xff5fb89b) : const Color(0xff2c7a5b),
    AccountRunTone.calm =>
      dark ? const Color(0xff7d9b94) : const Color(0xff4a7870),
    AccountRunTone.combat =>
      dark ? const Color(0xffdda24f) : const Color(0xffb86b24),
    AccountRunTone.warning =>
      dark ? const Color(0xffe06b5f) : const Color(0xffa8382b),
    AccountRunTone.offline =>
      dark ? const Color(0xff82918d) : const Color(0xff787066),
  };
}

class MultiAccountAvatar extends StatelessWidget {
  const MultiAccountAvatar({
    super.key,
    required this.snapshot,
    this.size = 24,
    this.showStatusDot = true,
  });

  final MultiAccountSnapshot snapshot;
  final double size;
  final bool showStatusDot;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final toneColor = accountToneColor(context, snapshot.tone);
    final ringColor = snapshot.isAlert
        ? toneColor.withValues(alpha: .9)
        : snapshot.selected
        ? Jianghu.gold(context).withValues(alpha: .88)
        : Jianghu.line(context).withValues(alpha: dark ? .85 : .95);
    final initial = snapshot.displayName.characters.isEmpty
        ? '侠'
        : snapshot.displayName.characters.first;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Jianghu.well(context),
              border: Border.all(
                color: ringColor,
                width: snapshot.selected || snapshot.isAlert ? 1.4 : 1.0,
              ),
            ),
            child: ClipOval(
              child: _buildPortraitImage(context, initial),
            ),
          ),
          if (showStatusDot)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: (size * .32).clamp(6.0, 9.0),
                height: (size * .32).clamp(6.0, 9.0),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: toneColor,
                  border: Border.all(
                    color: Jianghu.raised(context),
                    width: 1.2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPortraitImage(BuildContext context, String initial) {
    Widget fallback() => Center(
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * .46,
          fontWeight: FontWeight.w700,
          color: Jianghu.gold(context),
          fontFamilyFallback: Jianghu.serif,
        ),
      ),
    );
    final custom = snapshot.playerAvatar;
    if (custom.startsWith('file:')) {
      final path = custom.substring(5).trim();
      final f = File(path);
      if (path.isNotEmpty && f.existsSync()) {
        return Image.file(
          f,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        );
      }
    } else if (custom != 'default' && custom.isNotEmpty) {
      return Image.asset(
        'assets/portraits/player/$custom.webp',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    if (snapshot.portraitAsset.isEmpty) return fallback();
    return Image.asset(
      snapshot.portraitAsset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback(),
    );
  }
}

class MultiAccountStyleToggle extends StatelessWidget {
  const MultiAccountStyleToggle({
    super.key,
    required this.style,
    required this.onChanged,
  });

  final PcMultiAccountStyle style;
  final ValueChanged<PcMultiAccountStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final accent = dark ? gold : Jianghu.cinnabar(context);
    return Container(
      height: 26,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Jianghu.well(context),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Jianghu.line(context).withValues(alpha: .9)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in PcMultiAccountStyle.values)
            _StylePillItem(
              key: ValueKey('multi-account-style-${item.name}'),
              label: item.shortLabel,
              selected: style == item,
              accent: accent,
              icon: item == PcMultiAccountStyle.tabs
                  ? Icons.tab_outlined
                  : Icons.vertical_split_outlined,
              onTap: () {
                if (style != item) onChanged(item);
              },
            ),
        ],
      ),
    );
  }
}

class _StylePillItem extends StatelessWidget {
  const _StylePillItem({
    super.key,
    required this.label,
    required this.selected,
    required this.accent,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: selected
              ? Color.alphaBlend(
                  accent.withValues(alpha: dark ? .22 : .13),
                  Jianghu.raised(context),
                )
              : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: selected
              ? Border.all(color: accent.withValues(alpha: dark ? .62 : .48))
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected ? accent : Jianghu.muted(context),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? accent : Jianghu.muted(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showMultiAccountSquadDialog(
  BuildContext context,
  MultiAccountController controller,
) async {
  await controller.refreshSavedProfiles();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => _MultiAccountSquadDialog(controller: controller),
  );
}

class _MultiAccountSquadDialog extends StatefulWidget {
  const _MultiAccountSquadDialog({required this.controller});

  final MultiAccountController controller;

  @override
  State<_MultiAccountSquadDialog> createState() =>
      _MultiAccountSquadDialogState();
}

class _MultiAccountSquadDialogState extends State<_MultiAccountSquadDialog> {
  final _command = TextEditingController();
  final _squadName = TextEditingController();
  final _selectedSessions = <GameSession>{};
  final _knownSessions = <GameSession>{};
  final _selectedProfileKeys = <String>{};
  bool _creatingSquad = false;
  String _feedback = '';

  @override
  void initState() {
    super.initState();
    for (final s in widget.controller.sessions.all) {
      _knownSessions.add(s);
      _selectedSessions.add(s);
    }
  }

  @override
  void dispose() {
    _command.dispose();
    _squadName.dispose();
    super.dispose();
  }

  List<MultiAccountSnapshot> _visibleSnapshots(List<MultiAccountSnapshot> all) {
    if (!widget.controller.config.sameRealmOnly) return all;
    final active = all.where((s) => s.selected).firstOrNull;
    if (active == null) return all;
    return all.where((s) => s.realmGroupKey == active.realmGroupKey).toList();
  }

  Future<void> _sendBroadcast([String? override]) async {
    final text = (override ?? _command.text).trim();
    if (text.isEmpty) return;
    final visible = _visibleSnapshots(widget.controller.snapshots);
    final targets = [
      for (final snap in visible)
        if (_selectedSessions.contains(snap.session)) snap.session,
    ];
    final count = await widget.controller.broadcastCommand(text, targets);
    if (!mounted) return;
    setState(() {
      _feedback = count > 0 ? '已向 $count 个在线角色下发「$text」' : '所选角色当前均不可发送指令';
      if (override == null && count > 0) _command.clear();
    });
  }

  Future<void> _saveSquad() async {
    final name = _squadName.text.trim();
    if (name.isEmpty || _selectedProfileKeys.isEmpty) {
      setState(() => _feedback = '请填写编队名称并至少勾选 1 个已存账号');
      return;
    }
    await widget.controller.saveSquad(name, _selectedProfileKeys.toList());
    if (!mounted) return;
    setState(() {
      _creatingSquad = false;
      _squadName.clear();
      _selectedProfileKeys.clear();
      _feedback = '已保存编队「$name」';
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final cinnabar = Jianghu.cinnabar(context);
    final accent = dark ? gold : cinnabar;

    return ListenableBuilder(
      listenable: widget.controller.overview,
      builder: (context, _) {
        final ctrl = widget.controller;
        final cfg = ctrl.config;
        final allSnaps = ctrl.snapshots;
        final visibleSnaps = _visibleSnapshots(allSnaps);
        for (final snap in allSnaps) {
          if (_knownSessions.add(snap.session)) {
            _selectedSessions.add(snap.session);
          }
        }
        _selectedSessions.removeWhere((s) => !ctrl.hasSession(s));
        _knownSessions.removeWhere((s) => !ctrl.hasSession(s));
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 20,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 580),
            child: DecoratedBox(
              decoration: Jianghu.panelDecoration(
                context,
                color: Jianghu.raised(context),
                radius: 10,
                borderColor: accent.withValues(alpha: dark ? .52 : .42),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const InkSeal('群令', size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '同心群令 · 江湖编队',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: dark ? gold : Jianghu.ink(context),
                                  fontFamilyFallback: Jianghu.serif,
                                ),
                              ),
                              Text(
                                '勾选同步下发指令，或一键拉起常用开黑编队',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Jianghu.muted(context),
                                ),
                              ),
                            ],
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
                    const SizedBox(height: 8),
                    Divider(height: 1, color: Jianghu.line(context)),
                    const SizedBox(height: 10),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.bolt, size: 15, color: accent),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    '同心群令（勾选同步下发）',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Jianghu.ink(context),
                                    ),
                                  ),
                                ),
                                FilterChip(
                                  label: const Text(
                                    '同服',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                  selected: cfg.sameRealmOnly,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: ctrl.setSameRealmOnly,
                                ),
                                const SizedBox(width: 6),
                                _StaggerMenuButton(
                                  staggerMs: cfg.staggerMs,
                                  onSelected: ctrl.setStaggerMs,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final snap in visibleSnaps)
                                  FilterChip(
                                    selected: _selectedSessions.contains(
                                      snap.session,
                                    ),
                                    label: Text(
                                      '${snap.displayName}·${snap.realmShort}',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (checked) {
                                      setState(() {
                                        if (checked) {
                                          _selectedSessions.add(snap.session);
                                        } else {
                                          _selectedSessions.remove(
                                            snap.session,
                                          );
                                        }
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final (label, cmd) in [
                                  ('全员打坐', 'dazuo 40'),
                                  ('全员回血', cfg.healCommand),
                                  ('全员查状态', 'hp'),
                                  ('全员停机', 'halt'),
                                ])
                                  ActionChip(
                                    label: Text(
                                      label,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => _sendBroadcast(cmd),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              spacing: 8,
                              children: [
                                Expanded(
                                  child: TextField(
                                    key: const ValueKey(
                                      'multi-account-popover-input',
                                    ),
                                    controller: _command,
                                    decoration: const InputDecoration(
                                      hintText: '输入群发指令，如 dazuo;recover',
                                      contentPadding: EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                    ),
                                    onSubmitted: (_) => _sendBroadcast(),
                                  ),
                                ),
                                FilledButton(
                                  key: const ValueKey(
                                    'multi-account-popover-send',
                                  ),
                                  onPressed: ctrl.broadcastRunning
                                      ? null
                                      : () => _sendBroadcast(),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: cinnabar,
                                    foregroundColor: Theme.of(context)
                                        .colorScheme
                                        .onPrimary,
                                    minimumSize: const Size(76, 36),
                                  ),
                                  child: const Text('立即群发'),
                                ),
                              ],
                            ),
                            if (_feedback.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                _feedback,
                                style: TextStyle(fontSize: 11.5, color: accent),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Divider(height: 1, color: Jianghu.line(context)),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '编队预设 · 一键批量上号',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Jianghu.ink(context),
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => setState(
                                    () => _creatingSquad = !_creatingSquad,
                                  ),
                                  icon: Icon(
                                    _creatingSquad ? Icons.close : Icons.add,
                                    size: 15,
                                  ),
                                  label: Text(
                                    _creatingSquad ? '取消新建' : '新建编队',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                            if (_creatingSquad) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: Jianghu.wellDecoration(context),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 8,
                                  children: [
                                    TextField(
                                      controller: _squadName,
                                      decoration: const InputDecoration(
                                        hintText: '编队名称，如：三开副本队',
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                      ),
                                    ),
                                    if (ctrl.savedProfiles.isEmpty)
                                      Text(
                                        '暂无已保存的自定义区服档案，请先在入境页连接并保存账号。',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Jianghu.muted(context),
                                        ),
                                      )
                                    else
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (final p in ctrl.savedProfiles)
                                            FilterChip(
                                              selected: _selectedProfileKeys
                                                  .contains(p.key),
                                              label: Text(
                                                '${p.account}·${defaultConnectionDisplayName(p.name, p.profile, p.host)}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                ),
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onSelected: (v) {
                                                setState(() {
                                                  if (v) {
                                                    _selectedProfileKeys.add(
                                                      p.key,
                                                    );
                                                  } else {
                                                    _selectedProfileKeys.remove(
                                                      p.key,
                                                    );
                                                  }
                                                });
                                              },
                                            ),
                                        ],
                                      ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: FilledButton(
                                        onPressed: _saveSquad,
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size(84, 32),
                                        ),
                                        child: const Text('保存编队'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            if (cfg.squads.isEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                decoration: Jianghu.wellDecoration(context),
                                child: Text(
                                  '尚未保存编队。点击「新建编队」组合多个区服档案，下次可一键批量上号。',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Jianghu.muted(context),
                                  ),
                                ),
                              )
                            else
                              Column(
                                spacing: 6,
                                children: [
                                  for (final squad in cfg.squads)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      decoration: Jianghu.tileDecoration(
                                        context,
                                        radius: 6,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  squad.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: Jianghu.ink(context),
                                                  ),
                                                ),
                                                Text(
                                                  '${squad.profileKeys.length} 个账号档',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: Jianghu.muted(
                                                      context,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          OutlinedButton(
                                            onPressed: () async {
                                              Navigator.pop(context);
                                              await ctrl.launchSquad(squad);
                                            },
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(70, 28),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                  ),
                                            ),
                                            child: const Text(
                                              '一键全上',
                                              style: TextStyle(fontSize: 11.5),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: '删除编队',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: () =>
                                                ctrl.deleteSquad(squad.id),
                                            icon: Icon(
                                              Icons.delete_outline,
                                              size: 16,
                                              color: Jianghu.muted(context),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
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
}

class _StaggerMenuButton extends StatelessWidget {
  const _StaggerMenuButton({required this.staggerMs, required this.onSelected});

  final int staggerMs;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: '错峰延迟间隔',
      initialValue: staggerMs,
      onSelected: onSelected,
      itemBuilder: (_) => const [
        PopupMenuItem(value: 0, child: Text('错峰 0ms（同时）')),
        PopupMenuItem(value: 200, child: Text('错峰 200ms')),
        PopupMenuItem(value: 300, child: Text('错峰 300ms')),
        PopupMenuItem(value: 500, child: Text('错峰 500ms')),
      ],
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: Jianghu.wellDecoration(context, radius: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '错峰 ${staggerMs}ms',
              style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              size: 15,
              color: Jianghu.muted(context),
            ),
          ],
        ),
      ),
    );
  }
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
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 5,
                          children: [
                            for (var i = 0; i < ordered.length; i++)
                              buildAccountSnapshot(
                                ctrl,
                                ordered[i],
                                (snap) => _buildDraggableTab(context, snap, i),
                              ),
                            Tooltip(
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
                                  child: Icon(Icons.add, size: 15, color: gold),
                                ),
                              ),
                            ),
                          ],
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
      key: _keyFor(snap.session),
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
    super.key,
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

class _HoverPeekCard extends StatelessWidget {
  const _HoverPeekCard({
    required this.snapshot,
    required this.controller,
    required this.pointerOffset,
    required this.onDismiss,
  });

  final MultiAccountSnapshot snapshot;
  final MultiAccountController controller;
  final double pointerOffset;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final toneColor = accountToneColor(context, snapshot.tone);
    final logs = snapshot.recentLogs.length <= 3
        ? snapshot.recentLogs
        : snapshot.recentLogs.sublist(snapshot.recentLogs.length - 3);
    final hpRatio = snapshot.hpRatio ?? (snapshot.online ? 1.0 : 0.0);
    final mpRatio = snapshot.mpRatio ?? (snapshot.online ? 1.0 : 0.0);

    return Material(
      key: const ValueKey('multi-account-peek-card'),
      color: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(left: pointerOffset - 6),
            child: CustomPaint(
              size: const Size(12, 6),
              painter: _CaretPainter(
                fill: Jianghu.elevated(context),
                border: gold.withValues(alpha: dark ? .58 : .45),
              ),
            ),
          ),
          DecoratedBox(
            decoration: Jianghu.panelDecoration(
              context,
              color: Jianghu.elevated(context),
              radius: 8,
              borderColor: snapshot.isAlert
                  ? toneColor.withValues(alpha: .82)
                  : gold.withValues(alpha: dark ? .56 : .44),
            ),
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      MultiAccountAvatar(snapshot: snapshot, size: 34),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${snapshot.displayName} · ${snapshot.realmName} (${snapshot.protocolTag})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Jianghu.ink(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${snapshot.statusLabel} · ${snapshot.room}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: toneColor),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _VitalLine(
                    label: '气血',
                    valueText: snapshot.hpText.isEmpty
                        ? '${(hpRatio * 100).round()}%'
                        : snapshot.hpText,
                    ratio: hpRatio,
                    color: const Color(0xffcc5e58),
                  ),
                  const SizedBox(height: 4),
                  _VitalLine(
                    label: '内力',
                    valueText: snapshot.mpText.isEmpty
                        ? '${(mpRatio * 100).round()}%'
                        : snapshot.mpText,
                    ratio: mpRatio,
                    color: const Color(0xff5b99c4),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: Jianghu.wellDecoration(context, radius: 5),
                    child: logs.isEmpty
                        ? Text(
                            '暂无最近见闻',
                            style: TextStyle(
                              fontSize: 11,
                              color: Jianghu.muted(context),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              for (final line in logs)
                                Text(
                                  line,
                                  maxLines: 1,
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
                  const SizedBox(height: 8),
                  Row(
                    spacing: 6,
                    children: [
                      if (!snapshot.online && snapshot.session.canReconnect)
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              controller.reconnectSession(snapshot.session);
                              onDismiss();
                            },
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 28),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                            ),
                            child: const Text(
                              '重连',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                        )
                      else ...[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: snapshot.session.canSend
                                ? () {
                                    controller.quickHeal(snapshot.session);
                                    onDismiss();
                                  }
                                : null,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 28),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                            ),
                            child: const Text(
                              '一键回血',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                        ),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: snapshot.session.canSend
                                ? () {
                                    controller.togglePauseBot(snapshot.session);
                                    onDismiss();
                                  }
                                : null,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 28),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                            ),
                            child: Text(
                              snapshot.robotRunning ? '暂停挂机' : '停机',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        ),
                      ],
                      FilledButton(
                        key: const ValueKey('peek-switch-btn'),
                        onPressed: () {
                          controller.selectSession(snapshot.session);
                          onDismiss();
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(82, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text(
                          '切入此号 →',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VitalLine extends StatelessWidget {
  const _VitalLine({
    required this.label,
    required this.valueText,
    required this.ratio,
    required this.color,
  });

  final String label;
  final String valueText;
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10.5, color: Jianghu.muted(context)),
            ),
            const Spacer(),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Jianghu.ink(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 4,
            backgroundColor: Jianghu.line(context).withValues(alpha: .45),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class _CaretPainter extends CustomPainter {
  const _CaretPainter({required this.fill, required this.border});

  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    final edge = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height);
    canvas.drawPath(
      edge,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(_CaretPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.border != border;
}
