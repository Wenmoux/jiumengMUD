// [INPUT]: GameSession 的已验证账号、区服名册、分页和连接状态。
// [OUTPUT]: 山河全景卷轴、含剑/竹/梅/亭/云/松水墨意象的直入式名帖网格与底部操作栏。
// [POS]: Entry 选区页。点击名帖直接入境，保留上次区服与页码高亮恢复，不展示原始地址端口。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/session.dart';
import '../preferences/preferences.dart';
import 'jianghu_ui.dart';

class EntryRealms extends StatefulWidget {
  const EntryRealms({
    super.key,
    required this.session,
    required this.waiting,
    required this.openCustom,
  });

  final GameSession session;
  final bool waiting;
  final VoidCallback openCustom;

  @override
  State<EntryRealms> createState() => _EntryRealmsState();
}

class _EntryRealmsState extends State<EntryRealms> {
  static const _mountains = AssetImage('assets/ink-mountains-fan-kuan.jpg');

  String? selectedRaw;
  bool lastPage = false;
  GameSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreSelection());
  }

  Future<void> _restoreSelection() async {
    final account = session.account;
    final initialPage = session.realmPage;
    final saved = await ClientPreferences.instance.loadSelectedRealm(account);
    if (!mounted ||
        selectedRaw != null ||
        saved == null ||
        widget.waiting ||
        session.account != account ||
        session.realmPage != initialPage) {
      return;
    }
    if (saved.page != initialPage) await session.changeRealmPage(saved.page);
    if (!mounted || selectedRaw != null || session.account != account) return;
    final match = session.realms
        .where((r) => r.host == saved.host && r.port == saved.port)
        .firstOrNull;
    if (match != null) setState(() => selectedRaw = match.raw);
  }

  void _enterRealm(Realm realm) {
    if (widget.waiting) return;
    setState(() => selectedRaw = realm.raw);
    unawaited(
      ClientPreferences.instance
          .saveSelectedRealm(session.account, realm, session.realmPage)
          .catchError((Object _) {}),
    );
    session.connectRealm(realm);
  }

  Future<void> _page(int page) async {
    await session.changeRealmPage(page);
    if (!mounted) return;
    setState(() {
      if (session.realmPage == page) lastPage = false;
      if (session.notice.contains('最后一页')) lastPage = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeRaw = selectedRaw ?? session.realm?.raw;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = Jianghu.paper(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: paper),
        Image(
          image: _mountains,
          fit: BoxFit.cover,
          alignment: const Alignment(0, .25),
          opacity: AlwaysStoppedAnimation(dark ? .24 : .28),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -.12),
              radius: 1.15,
              colors: [
                paper.withValues(alpha: dark ? .48 : .38),
                paper.withValues(alpha: dark ? .92 : .84),
              ],
            ),
          ),
        ),
        const IgnorePointer(
          child: InkWashBackdrop(subtle: false, child: SizedBox.expand()),
        ),
        LayoutBuilder(
          builder: (context, bounds) {
            final wide = bounds.maxWidth >= 680;
            final compactHeight = bounds.maxHeight < 540;
            final short = bounds.maxHeight < 410;
            final outerPad = EdgeInsets.symmetric(
              horizontal: wide ? 28 : 10,
              vertical: short ? 8 : (compactHeight ? 12 : 22),
            );
            final innerPad = wide ? 20.0 : 10.0;
            final frameWidth = math.min(
              1040.0,
              math.max(0.0, bounds.maxWidth - outerPad.horizontal),
            );
            final frameHeight = wide
                ? math.min(
                    compactHeight
                        ? bounds.maxHeight - outerPad.vertical
                        : 640.0,
                    math.max(0.0, bounds.maxHeight - outerPad.vertical),
                  )
                : math.max(0.0, bounds.maxHeight - outerPad.vertical);
            final rosterWidth = math.max(0.0, frameWidth - innerPad * 2 - 10);
            final columns = rosterWidth >= 720
                ? 3
                : rosterWidth >= 254
                ? 2
                : 1;
            final cardHeight = wide
                ? (compactHeight ? 84.0 : 108.0)
                : (bounds.maxHeight < 600 ? 74.0 : 86.0);

            Widget buildRoster({
              required bool includeChrome,
              bool shrinkWrap = false,
            }) => CustomScrollView(
              key: ValueKey(session.realmPage),
              shrinkWrap: shrinkWrap,
              slivers: [
                if (includeChrome)
                  SliverToBoxAdapter(child: _masthead(false, compact: true)),
                if (includeChrome)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: _rosterTools(),
                    ),
                  ),
                if (session.notice.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          session.notice,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (session.realms.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          '本卷暂无区服',
                          style: TextStyle(color: Jianghu.muted(context)),
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.only(bottom: compactHeight ? 8 : 14),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: wide ? 14 : 8,
                        mainAxisSpacing: wide ? 14 : 8,
                        mainAxisExtent: cardHeight,
                      ),
                      itemCount: session.realms.length,
                      itemBuilder: (context, index) {
                        final realm = session.realms[index];
                        return _realmCard(
                          realm,
                          index,
                          active: realm.raw == activeRaw,
                          compact: !wide || compactHeight,
                        );
                      },
                    ),
                  ),
                if (includeChrome)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: _footerBar(wide: false),
                    ),
                  ),
              ],
            );

            if (short) {
              return Padding(
                padding: outerPad,
                child: buildRoster(includeChrome: true),
              );
            }

            return Center(
              child: Padding(
                padding: outerPad,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: frameWidth,
                    maxHeight: frameHeight,
                  ),
                  child: SizedBox(
                    width: frameWidth,
                    child: ScrollSurface(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _masthead(wide, compact: compactHeight),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              innerPad,
                              compactHeight ? 8 : 14,
                              innerPad,
                              compactHeight ? 6 : 10,
                            ),
                            child: _rosterTools(),
                          ),
                          Flexible(
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: innerPad,
                              ),
                              child: buildRoster(
                                includeChrome: false,
                                shrinkWrap: true,
                              ),
                            ),
                          ),
                          _footerBar(wide: wide),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _masthead(bool wide, {bool compact = false}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final base = Jianghu.raised(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color.alphaBlend(gold.withValues(alpha: dark ? .15 : .12), base),
            Color.alphaBlend(gold.withValues(alpha: dark ? .05 : .04), base),
            Color.alphaBlend(gold.withValues(alpha: dark ? .12 : .08), base),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: gold.withValues(alpha: dark ? .38 : .38)),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: wide ? 22 : 12,
          vertical: compact ? 8 : (wide ? 14 : 10),
        ),
        child: Row(
          spacing: 12,
          children: [
            InkSeal('旧梦', size: compact ? 28 : (wide ? 36 : 28)),
            Expanded(
              child: Row(
                spacing: 12,
                children: [
                  Flexible(
                    child: Text(
                      '择一方江湖',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 21 : (wide ? 26 : 20),
                        fontWeight: FontWeight.w600,
                        letterSpacing: wide ? 4 : 2.2,
                        color: dark ? gold : Jianghu.ink(context),
                        fontFamilyFallback: Jianghu.serif,
                      ),
                    ),
                  ),
                  if (wide) ...[
                    Container(
                      width: 1,
                      height: 15,
                      color: gold.withValues(alpha: .35),
                    ),
                    Text(
                      '剑影竹风 · 点帖即入',
                      style: TextStyle(
                        fontSize: 12.5,
                        letterSpacing: 3,
                        color: Jianghu.muted(context),
                        fontFamilyFallback: Jianghu.serif,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.waiting)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: gold,
                    ),
                  ),
                  Text('正在入境…', style: TextStyle(fontSize: 12, color: gold)),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _rosterTools() {
    final gold = Jianghu.gold(context);
    return Row(
      children: [
        Text('◆', style: TextStyle(fontSize: 8.5, color: gold)),
        const SizedBox(width: 7),
        Text(
          '区服名册',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.5,
            color: gold,
            fontFamilyFallback: Jianghu.serif,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Divider(
            height: 1,
            color: Jianghu.line(context).withValues(alpha: .65),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: Jianghu.wellDecoration(context, radius: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _pageButton(
                Icons.chevron_left,
                '上一页',
                session.realmPage <= 1
                    ? null
                    : () => _page(session.realmPage - 1),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: Text(
                  '卷 ${session.realmPage}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Jianghu.ink(context),
                    fontFamilyFallback: Jianghu.serif,
                  ),
                ),
              ),
              _pageButton(
                Icons.chevron_right,
                '下一页',
                lastPage ? null : () => _page(session.realmPage + 1),
              ),
              Container(
                width: 1,
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: Jianghu.line(context).withValues(alpha: .7),
              ),
              _pageButton(Icons.refresh, '刷新', () => _page(session.realmPage)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pageButton(IconData icon, String tooltip, VoidCallback? action) =>
      IconButton(
        onPressed: widget.waiting ? null : action,
        tooltip: tooltip,
        icon: Icon(icon, size: 17),
        style: IconButton.styleFrom(
          minimumSize: const Size(26, 26),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );

  Widget _footerBar({required bool wide}) {
    final gold = Jianghu.gold(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Jianghu.well(context).withValues(alpha: .72),
        border: Border(
          top: BorderSide(color: Jianghu.line(context).withValues(alpha: .75)),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: wide ? 20 : 10,
          vertical: wide ? 8 : 5,
        ),
        child: Row(
          children: [
            if (wide)
              Expanded(
                child: Row(
                  spacing: 6,
                  children: [
                    Icon(
                      Icons.touch_app_outlined,
                      size: 14,
                      color: gold.withValues(alpha: .8),
                    ),
                    Text(
                      '点击区服名帖即可直接踏入江湖',
                      style: TextStyle(
                        fontSize: 12,
                        color: Jianghu.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              flex: wide ? 0 : 1,
              child: Wrap(
                alignment: wide ? WrapAlignment.end : WrapAlignment.spaceEvenly,
                spacing: wide ? 8 : 4,
                runSpacing: 2,
                children: [
                  if (widget.waiting &&
                      session.realm != null &&
                      session.notice.isEmpty)
                    OutlinedButton(
                      onPressed: session.disconnect,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Text('取消连接'),
                    )
                  else ...[
                    _footerAction(
                      '自定义区服',
                      Icons.tune_outlined,
                      widget.openCustom,
                    ),
                    _footerAction(
                      '切换账号',
                      Icons.swap_horiz_rounded,
                      session.returnToAccountLogin,
                    ),
                    _footerAction('离线体验', Icons.explore_outlined, session.demo),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footerAction(String label, IconData icon, VoidCallback action) =>
      TextButton.icon(
        onPressed: widget.waiting ? null : action,
        icon: Icon(icon, size: 14, color: Jianghu.gold(context)),
        label: Text(label),
        style: TextButton.styleFrom(
          foregroundColor: Jianghu.ink(context),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          minimumSize: const Size(0, 30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5),
            side: BorderSide(
              color: Jianghu.line(context).withValues(alpha: .72),
            ),
          ),
          backgroundColor: Jianghu.tile(context).withValues(alpha: .62),
          textStyle: Theme.of(context).textTheme.labelLarge
              ?.copyWith(fontSize: 12),
        ),
      );

  static const _motifTitles = ['剑', '竹', '梅', '亭', '云', '松'];

  Widget _realmCard(
    Realm realm,
    int index, {
    required bool active,
    required bool compact,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final accent = dark ? gold : Jianghu.cinnabar(context);
    final motif = index % _WuxiaMotif.values.length;
    final base = active
        ? Color.alphaBlend(
            accent.withValues(alpha: dark ? .17 : .10),
            Jianghu.tile(context),
          )
        : Jianghu.tile(context);
    final border = active
        ? accent.withValues(alpha: dark ? .88 : .82)
        : Jianghu.line(context).withValues(alpha: dark ? .92 : .95);
    return Semantics(
      selected: active,
      button: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: (active ? accent : Colors.black).withValues(
                alpha: active ? (dark ? .20 : .15) : (dark ? .26 : .06),
              ),
              blurRadius: active ? 14 : 6,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    (active ? accent : Colors.white).withValues(
                      alpha: dark ? (active ? .11 : .05) : .55,
                    ),
                    base,
                  ),
                  base,
                ],
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: border, width: active ? 1.35 : 1),
            ),
            child: InkWell(
              onTap: widget.waiting ? null : () => _enterRealm(realm),
              hoverColor: accent.withValues(alpha: .10),
              splashColor: accent.withValues(alpha: .18),
              child: CustomPaint(
                painter: _WuxiaRealmPainter(
                  motif: _WuxiaMotif.values[motif],
                  accent: accent,
                  secondary: Theme.of(context).colorScheme.secondary,
                  line: Jianghu.line(context),
                  active: active,
                  dark: dark,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 11 : 15,
                    compact ? 9 : 13,
                    compact ? 10 : 14,
                    compact ? 9 : 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          InkSeal(
                            active ? '续' : _motifTitles[motif],
                            size: compact ? 20 : 23,
                          ),
                          const SizedBox(width: 7),
                          if (active)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(
                                  alpha: dark ? .18 : .12,
                                ),
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(
                                  color: accent.withValues(alpha: .5),
                                  width: .8,
                                ),
                              ),
                              child: Text(
                                '上次入境',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        spacing: 6,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  realm.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: active
                                        ? accent
                                        : Jianghu.ink(context),
                                    fontSize: compact ? 15.5 : 18.5,
                                    letterSpacing: .8,
                                    height: 1.2,
                                    fontWeight: FontWeight.w700,
                                    fontFamilyFallback: Jianghu.serif,
                                  ),
                                ),
                                if (!compact) ...[
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 4,
                                    children: [
                                      Text(
                                        active ? '点帖再续前缘' : '点帖直入江湖',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: active
                                              ? accent.withValues(alpha: .88)
                                              : Jianghu.muted(context),
                                        ),
                                      ),
                                      Icon(
                                        Icons.east,
                                        size: 12,
                                        color: active
                                            ? accent
                                            : Jianghu.muted(context)
                                                  .withValues(alpha: .72),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _WuxiaMotif { sword, bamboo, plum, pavilion, cloud, pine }

class _WuxiaRealmPainter extends CustomPainter {
  const _WuxiaRealmPainter({
    required this.motif,
    required this.accent,
    required this.secondary,
    required this.line,
    required this.active,
    required this.dark,
  });

  final _WuxiaMotif motif;
  final Color accent;
  final Color secondary;
  final Color line;
  final bool active;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;

    // 1. 右侧极淡月晕与远山墨影，营造水墨景深
    final haloPaint = Paint()
      ..shader =
          RadialGradient(
            colors: [
              accent.withValues(
                alpha: dark ? (active ? .16 : .08) : (active ? .14 : .08),
              ),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromCircle(center: Offset(w * .82, h * .34), radius: h * .65),
          );
    canvas.drawCircle(Offset(w * .82, h * .34), h * .65, haloPaint);

    final ridge = Path()
      ..moveTo(w * .36, h)
      ..quadraticBezierTo(w * .68, h * .56, w, h * .76)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      ridge,
      Paint()
        ..color = (active ? accent : secondary).withValues(
          alpha: dark ? (active ? .10 : .08) : (active ? .09 : .10),
        ),
    );

    // 2. 右侧武侠水墨意象（长剑 / 翠竹 / 寒梅 / 飞檐 / 祥云 / 苍松）
    final artColor = active
        ? accent
        : (dark ? accent.withValues(alpha: .88) : secondary);
    final inkStroke = Paint()
      ..color = artColor.withValues(
        alpha: dark ? (active ? .56 : .38) : (active ? .40 : .32),
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final inkFill = Paint()
      ..color = artColor.withValues(
        alpha: dark ? (active ? .28 : .18) : (active ? .22 : .18),
      )
      ..style = PaintingStyle.fill;

    canvas.save();
    switch (motif) {
      case _WuxiaMotif.sword:
        _paintSword(canvas, w, h, inkStroke, inkFill);
      case _WuxiaMotif.bamboo:
        _paintBamboo(canvas, w, h, inkStroke, inkFill);
      case _WuxiaMotif.plum:
        _paintPlum(canvas, w, h, inkStroke, inkFill);
      case _WuxiaMotif.pavilion:
        _paintPavilion(canvas, w, h, inkStroke, inkFill);
      case _WuxiaMotif.cloud:
        _paintCloudEnso(canvas, w, h, inkStroke, inkFill);
      case _WuxiaMotif.pine:
        _paintPine(canvas, w, h, inkStroke, inkFill);
    }
    canvas.restore();

    // 3. 四隅古风窗棂角饰
    final corner = Paint()
      ..color = (active ? accent : line).withValues(
        alpha: active ? .68 : (dark ? .42 : .55),
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05;
    const m = 5.0;
    const l = 7.5;
    final frame = Path()
      ..moveTo(m, m + l)
      ..lineTo(m, m)
      ..lineTo(m + l, m)
      ..moveTo(w - m - l, m)
      ..lineTo(w - m, m)
      ..lineTo(w - m, m + l)
      ..moveTo(m, h - m - l)
      ..lineTo(m, h - m)
      ..lineTo(m + l, h - m)
      ..moveTo(w - m - l, h - m)
      ..lineTo(w - m, h - m)
      ..lineTo(w - m, h - m - l);
    canvas.drawPath(frame, corner);
  }

  void _paintSword(
    Canvas canvas,
    double w,
    double h,
    Paint stroke,
    Paint fill,
  ) {
    // 斜倚青锋古剑 + 剑气孤弧
    final cx = w * .82;
    final cy = h * .48;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: h * .34),
      -math.pi * .75,
      math.pi * 1.15,
      false,
      Paint()
        ..color = stroke.color.withValues(alpha: stroke.color.a * .55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    canvas.translate(cx, cy);
    canvas.rotate(-math.pi / 4.2);
    final len = h * .44;
    // 剑刃
    final blade = Path()
      ..moveTo(0, -len)
      ..lineTo(3.2, -len * .76)
      ..lineTo(2.6, len * .38)
      ..lineTo(-2.6, len * .38)
      ..lineTo(-3.2, -len * .76)
      ..close();
    canvas.drawPath(blade, fill);
    canvas.drawPath(blade, stroke);
    // 剑脊
    canvas.drawLine(Offset(0, -len * .85), Offset(0, len * .36), stroke);
    // 护手菱格
    final guard = Path()
      ..moveTo(-10, len * .38)
      ..lineTo(0, len * .28)
      ..lineTo(10, len * .38)
      ..lineTo(0, len * .48)
      ..close();
    canvas.drawPath(guard, fill);
    canvas.drawPath(guard, stroke);
    // 剑柄与剑首
    canvas.drawLine(Offset(0, len * .48), Offset(0, len * .82), stroke);
    canvas.drawCircle(Offset(0, len * .87), 2.8, fill);
    canvas.drawCircle(Offset(0, len * .87), 2.8, stroke);
    // 剑穗轻扬
    final tassel = Path()
      ..moveTo(0, len * .92)
      ..quadraticBezierTo(9, len * 1.04, 14, len * .95);
    canvas.drawPath(tassel, stroke);
  }

  void _paintBamboo(
    Canvas canvas,
    double w,
    double h,
    Paint stroke,
    Paint fill,
  ) {
    // 两竿修竹 + 撇捺竹叶
    void stalk(double x, double lean, double width) {
      final p = Paint()
        ..color = stroke.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x, h * .96), Offset(x + lean, h * .08), p);
      for (final t in const [.25, .48, .72]) {
        final nx = x + lean * (1 - t);
        final ny = h * (.08 + .88 * t);
        canvas.drawLine(
          Offset(nx - 3.5, ny),
          Offset(nx + 3.5, ny - .8),
          stroke,
        );
      }
    }

    void leaf(double x, double y, double angle, double len) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      final p = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(len * .45, -3.6, len, 0)
        ..quadraticBezierTo(len * .45, 3.2, 0, 0)
        ..close();
      canvas.drawPath(p, fill);
      canvas.drawPath(p, stroke);
      canvas.restore();
    }

    final x1 = w * .80;
    final x2 = w * .90;
    stalk(x1, -6, 2.0);
    stalk(x2, 4, 1.5);
    leaf(x1 - 3, h * .28, -2.55, 19);
    leaf(x1 - 3, h * .30, -2.15, 16);
    leaf(x1 - 1, h * .50, -.55, 18);
    leaf(x1 - 1, h * .52, -.15, 14);
    leaf(x2 + 2, h * .36, -2.65, 16);
    leaf(x2 + 2, h * .60, -2.35, 17);
  }

  void _paintPlum(Canvas canvas, double w, double h, Paint stroke, Paint fill) {
    // 虬曲寒梅枝 + 疏影梅花
    final branch = Path()
      ..moveTo(w * .98, h * .16)
      ..quadraticBezierTo(w * .84, h * .36, w * .68, h * .46)
      ..moveTo(w * .83, h * .34)
      ..quadraticBezierTo(w * .88, h * .54, w * .77, h * .74);
    canvas.drawPath(branch, stroke);

    void blossom(double cx, double cy, double r) {
      for (var i = 0; i < 5; i++) {
        final a = i * (2 * math.pi / 5) - math.pi / 2;
        final pos = Offset(cx + math.cos(a) * r, cy + math.sin(a) * r);
        canvas.drawCircle(pos, r * .62, fill);
        canvas.drawCircle(pos, r * .62, stroke);
      }
      canvas.drawCircle(Offset(cx, cy), r * .35, stroke);
    }

    blossom(w * .74, h * .41, 4.6);
    blossom(w * .86, h * .28, 3.8);
    blossom(w * .82, h * .64, 4.2);
    canvas.drawCircle(Offset(w * .69, h * .47), 2.2, fill);
  }

  void _paintPavilion(
    Canvas canvas,
    double w,
    double h,
    Paint stroke,
    Paint fill,
  ) {
    // 残月 + 宋式亭台飞檐剪影
    canvas.drawCircle(Offset(w * .85, h * .28), h * .16, fill);
    canvas.drawCircle(Offset(w * .85, h * .28), h * .16, stroke);
    final cx = w * .79;
    final roofY = h * .56;
    final roof = Path()
      ..moveTo(cx - 26, roofY)
      ..quadraticBezierTo(cx - 10, roofY - 5, cx, roofY - 17)
      ..quadraticBezierTo(cx + 10, roofY - 5, cx + 26, roofY)
      ..quadraticBezierTo(cx, roofY - 4, cx - 26, roofY)
      ..close();
    canvas.drawPath(roof, fill);
    canvas.drawPath(roof, stroke);
    // 二层檐与立柱
    canvas.drawLine(
      Offset(cx - 15, roofY + 3),
      Offset(cx + 15, roofY + 3),
      stroke,
    );
    canvas.drawLine(
      Offset(cx - 12, roofY + 3),
      Offset(cx - 12, h * .84),
      stroke,
    );
    canvas.drawLine(
      Offset(cx + 12, roofY + 3),
      Offset(cx + 12, h * .84),
      stroke,
    );
    canvas.drawLine(Offset(cx - 19, h * .84), Offset(cx + 19, h * .84), stroke);
  }

  void _paintCloudEnso(
    Canvas canvas,
    double w,
    double h,
    Paint stroke,
    Paint fill,
  ) {
    // 禅意墨圆 + 祥云卷舒
    final center = Offset(w * .81, h * .48);
    final r = h * .30;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -.4,
      math.pi * 1.72,
      false,
      Paint()
        ..color = stroke.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    final cloud = Path()
      ..moveTo(w * .62, h * .60)
      ..cubicTo(w * .68, h * .48, w * .77, h * .48, w * .80, h * .56)
      ..cubicTo(w * .84, h * .50, w * .92, h * .52, w * .94, h * .60)
      ..lineTo(w * .62, h * .60)
      ..close();
    canvas.drawPath(cloud, fill);
    canvas.drawPath(cloud, stroke);
  }

  void _paintPine(Canvas canvas, double w, double h, Paint stroke, Paint fill) {
    // 崖畔古松 + 层叠松针云冠
    final trunk = Path()
      ..moveTo(w * .83, h * .90)
      ..quadraticBezierTo(w * .80, h * .64, w * .84, h * .38)
      ..moveTo(w * .82, h * .58)
      ..quadraticBezierTo(w * .74, h * .54, w * .68, h * .56);
    canvas.drawPath(trunk, stroke);

    void canopy(double cx, double cy, double rx, double ry) {
      final oval = Rect.fromCenter(
        center: Offset(cx, cy),
        width: rx * 2,
        height: ry * 2,
      );
      canvas.drawOval(oval, fill);
      canvas.drawOval(oval, stroke);
    }

    canopy(w * .84, h * .32, 16, 6.5);
    canopy(w * .76, h * .44, 14, 5.5);
    canopy(w * .69, h * .54, 11, 4.8);
    canopy(w * .89, h * .48, 10, 4.5);
  }

  @override
  bool shouldRepaint(_WuxiaRealmPainter oldDelegate) =>
      oldDelegate.motif != motif ||
      oldDelegate.accent != accent ||
      oldDelegate.secondary != secondary ||
      oldDelegate.line != line ||
      oldDelegate.active != active ||
      oldDelegate.dark != dark;
}
