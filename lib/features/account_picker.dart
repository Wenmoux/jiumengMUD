// [INPUT]: 当前会话、ANSI 档案短签、已保存的端点角色和显式选择。
// [OUTPUT]: 角色会话与已存名册按行构建，支持切换、关闭、添加、直连和多选。
// [POS]: 共用入境与机枢入口；只有选中档案后才读取安全存储。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/client_sessions.dart';
import '../core/protocol/ansi_profile.dart';
import '../core/session.dart';
import '../preferences/preferences.dart';
import 'jianghu_ui.dart';

Future<List<String>?> chooseAccountSessions(
  BuildContext context,
  ClientSessions sessions,
) async {
  final saved = await ClientPreferences.instance.savedConnectionProfiles();
  if (!context.mounted) return null;
  final selected = <String>{};
  return showDialog<List<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        final gold = Jianghu.gold(context);
        final cinnabar = Jianghu.cinnabar(context);
        final accent = dark ? gold : cinnabar;
        final colors = Theme.of(context).colorScheme;
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 20,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540, maxHeight: 620),
            child: DecoratedBox(
              decoration: Jianghu.panelDecoration(
                context,
                color: Jianghu.raised(context),
                radius: 10,
                borderColor: accent.withValues(alpha: dark ? .52 : .42),
                borderWidth: 1.2,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      spacing: 10,
                      children: [
                        const InkSeal('名册', size: 28),
                        Expanded(
                          child: Row(
                            spacing: 8,
                            children: [
                              Flexible(
                                child: Text(
                                  '角色会话',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 1.8,
                                    fontFamilyFallback: Jianghu.serif,
                                    color: dark ? gold : Jianghu.ink(context),
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: .12),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '${sessions.all.length} 存续 · ${saved.length} 已存',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: accent,
                                  ),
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
                    const SizedBox(height: 10),
                    Divider(height: 1, color: Jianghu.line(context)),
                    const SizedBox(height: 10),
                    Flexible(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final active = sessions.all;
                          final columns =
                              box.maxWidth >= 420 && active.length > 1 ? 2 : 1;
                          const gap = 8.0;
                          final width =
                              (box.maxWidth - gap * (columns - 1)) / columns;
                          return CustomScrollView(
                            shrinkWrap: true,
                            slivers: [
                              SliverToBoxAdapter(
                                child: _sectionHeader(
                                  context,
                                  '当前存续会话',
                                  trailing: '点击即刻切换',
                                  accent: accent,
                                ),
                              ),
                              SliverList.builder(
                                itemCount: (active.length / columns).ceil(),
                                itemBuilder: (context, row) {
                                  final first = row * columns;
                                  return Padding(
                                    padding: EdgeInsets.only(
                                      top: row == 0 ? 6 : gap,
                                    ),
                                    child: Row(
                                      spacing: gap,
                                      children: [
                                        for (
                                          int i = first;
                                          i < first + columns &&
                                              i < active.length;
                                          i++
                                        )
                                          SizedBox(
                                            width: width,
                                            child: _activeSessionCard(
                                              context,
                                              sessions: sessions,
                                              session: active[i],
                                              index: i,
                                              accent: accent,
                                              cinnabar: cinnabar,
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                              if (saved.isNotEmpty) ...[
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      top: 12,
                                      bottom: 6,
                                    ),
                                    child: _sectionHeader(
                                      context,
                                      '已存角色名册 · 勾选可批量多开',
                                      trailing: selected.isEmpty
                                          ? '共 ${saved.length} 席'
                                          : '已选 ${selected.length} 席',
                                      trailingColor: selected.isNotEmpty
                                          ? accent
                                          : null,
                                      accent: accent,
                                    ),
                                  ),
                                ),
                                SliverList.builder(
                                  itemCount: saved.length,
                                  itemBuilder: (context, index) {
                                    final profile = saved[index];
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: _savedProfileRow(
                                        context,
                                        profile: profile,
                                        checked: selected.contains(profile.key),
                                        accent: accent,
                                        dark: dark,
                                        onToggle: (yes) => update(() {
                                          if (yes) {
                                            selected.add(profile.key);
                                          } else {
                                            selected.remove(profile.key);
                                          }
                                        }),
                                        onDirectConnect: () => Navigator.pop(
                                          context,
                                          [profile.key],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: Jianghu.line(context)),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('返回'),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton(
                              onPressed: () =>
                                  Navigator.pop(context, <String>[]),
                              child: const Text('添加账号'),
                            ),
                            if (saved.isNotEmpty)
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: accent,
                                  foregroundColor: colors.onPrimary,
                                ),
                                onPressed: selected.isEmpty
                                    ? null
                                    : () => Navigator.pop(
                                        context,
                                        selected.toList(),
                                      ),
                                child: Text(
                                  selected.isEmpty
                                      ? '连接所选角色'
                                      : '连接所选角色 (${selected.length})',
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

Widget _sectionHeader(
  BuildContext context,
  String title, {
  required String trailing,
  Color? trailingColor,
  required Color accent,
}) => Row(
  children: [
    Text(
      title,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: accent,
        letterSpacing: 0.5,
      ),
    ),
    const Spacer(),
    Text(
      trailing,
      style: TextStyle(
        fontSize: 11,
        fontWeight: trailingColor != null ? FontWeight.w600 : FontWeight.w400,
        color: trailingColor ?? Jianghu.muted(context),
      ),
    ),
  ],
);

Widget _activeSessionCard(
  BuildContext context, {
  required ClientSessions sessions,
  required GameSession session,
  required int index,
  required Color accent,
  required Color cinnabar,
}) {
  final current = identical(sessions.selected, session);
  final beaconColor = session.maintainsConnection
      ? const Color(0xff2d9d78)
      : (session.phase == SessionPhase.demo
            ? Jianghu.muted(context)
            : const Color(0xffc98632));
  final title = session.connectionAccount.isEmpty
      ? '会话 ${index + 1}'
      : session.connectionAccount;
  final subtitle = session.connectionAddress.isEmpty
      ? (session.phase == SessionPhase.demo ? '离线体验' : '待入境')
      : '${session.protocolId.toUpperCase()} · ${session.realm?.displayName ?? session.connectionAddress}';
  return DecoratedBox(
    decoration: Jianghu.tileDecoration(context, selected: current, radius: 7),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.pop(context);
          sessions.select(session);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          child: Row(
            spacing: 8,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: beaconColor,
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      spacing: 5,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (current)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 0.5,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: .15),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              '当前',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Jianghu.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '关闭此会话',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close,
                  size: 16,
                  color: current ? accent : Jianghu.muted(context),
                ),
                onPressed: () async {
                  final close = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('断开并关闭此会话？'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: cinnabar,
                          ),
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('关闭会话'),
                        ),
                      ],
                    ),
                  );
                  if (close == true && context.mounted) {
                    Navigator.pop(context);
                    sessions.close(session);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _savedProfileRow(
  BuildContext context, {
  required SavedConnectionProfile profile,
  required bool checked,
  required Color accent,
  required bool dark,
  required ValueChanged<bool> onToggle,
  required VoidCallback onDirectConnect,
}) {
  final displayRealm = defaultConnectionDisplayName(
    profile.name,
    profile.profile,
    profile.host,
  );
  final tagText = profile.mode == 'zj'
      ? (profile.webSocket ? 'ZJ · WS' : 'ZJ · Telnet')
      : AnsiProfile.badge(profile.profile);
  final address =
      '${profile.host}${profile.port == 0 ? '' : ':${profile.port}'}';
  return DecoratedBox(
    decoration: Jianghu.tileDecoration(context, selected: checked, radius: 7),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onToggle(!checked),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            spacing: 8,
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: Checkbox(
                  value: checked,
                  onChanged: (v) => onToggle(v ?? false),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Flexible(
                          child: Text(
                            '${profile.account} · $displayRealm',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xff2f6657)
                                .withValues(alpha: dark ? .24 : .12),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            tagText,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: dark
                                  ? const Color(0xff79cfc0)
                                  : const Color(0xff245b4c),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: Jianghu.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onDirectConnect,
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  '直连',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
