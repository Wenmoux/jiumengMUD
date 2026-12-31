// [INPUT]: 青竹经卷数据模型、CultivationController 门派立绘与当前明暗主题。
// [OUTPUT]: 青竹经卷古籍视觉组件：线装书脊、朱丝栏双线竹影框、书耳分栏、水墨雷达图、脉象条、五行灵抗与兵甲铭文卡。
// [POS]: 方案三「青竹经卷 · 烟雨行记」纯 UI 渲染组件库，完整适配宣纸明色与玄墨暗色双主题。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:io';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'character_folio_models.dart';
import 'cultivation_models.dart';
import 'jianghu_ui.dart';

/// 青竹经卷双主题色板（宣纸听雪明色 / 玄墨鎏金暗色）。
class FolioPalette {
  const FolioPalette({
    required this.dark,
    required this.cover,
    required this.coverBorder,
    required this.page,
    required this.pageTint,
    required this.card,
    required this.vermilion,
    required this.bamboo,
    required this.bambooSoft,
    required this.ink,
    required this.muted,
    required this.line,
    required this.tabInactive,
    required this.tabActive,
    required this.sealRed,
    required this.gold,
  });

  final bool dark;
  final Color cover;
  final Color coverBorder;
  final Color page;
  final Color pageTint;
  final Color card;
  final Color vermilion;
  final Color bamboo;
  final Color bambooSoft;
  final Color ink;
  final Color muted;
  final Color line;
  final Color tabInactive;
  final Color tabActive;
  final Color sealRed;
  final Color gold;

  static FolioPalette of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark) {
      return const FolioPalette(
        dark: true,
        cover: Color(0xff0d1618),
        coverBorder: Color(0xff273b3a),
        page: Color(0xff172023),
        pageTint: Color(0xff11191b),
        card: Color(0xff1d282c),
        vermilion: Color(0xffc79658),
        bamboo: Color(0xff5eb59d),
        bambooSoft: Color(0xff1b3430),
        ink: Color(0xffece5d6),
        muted: Color(0xff9ba6a2),
        line: Color(0xff2d3e41),
        tabInactive: Color(0xff141e21),
        tabActive: Color(0xff1f2c30),
        sealRed: Color(0xffc95346),
        gold: Color(0xffd7b46e),
      );
    }
    return const FolioPalette(
      dark: false,
      cover: Color(0xff2b403b),
      coverBorder: Color(0xff1e2f2b),
      page: Color(0xfff5efe2),
      pageTint: Color(0xffebe1ce),
      card: Color(0xfffaf6ec),
      vermilion: Color(0xffb55447),
      bamboo: Color(0xff3e7363),
      bambooSoft: Color(0xffe2eee9),
      ink: Color(0xff25221e),
      muted: Color(0xff6b6356),
      line: Color(0xffd5cab5),
      tabInactive: Color(0xffe3d9c5),
      tabActive: Color(0xfffaf6ec),
      sealRed: Color(0xffa93f34),
      gold: Color(0xff9c7432),
    );
  }
}

/// 古籍中缝线装书脊（带书页折痕阴影与四道古线装订）。
class FolioSpineWidget extends StatelessWidget {
  const FolioSpineWidget({super.key, required this.palette});

  final FolioPalette palette;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 26,
    child: CustomPaint(painter: _FolioSpinePainter(palette)),
  );
}

class _FolioSpinePainter extends CustomPainter {
  const _FolioSpinePainter(this.p);

  final FolioPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final gutter = LinearGradient(
      colors: [
        p.page,
        p.pageTint,
        Colors.black.withValues(alpha: p.dark ? .46 : .22),
        p.pageTint,
        p.page,
      ],
      stops: const [0.0, 0.34, 0.5, 0.66, 1.0],
    );
    canvas.drawRect(rect, Paint()..shader = gutter.createShader(rect));

    final centerX = size.width / 2;
    canvas.drawLine(
      Offset(centerX, 0),
      Offset(centerX, size.height),
      Paint()
        ..color = Colors.black.withValues(alpha: p.dark ? .55 : .28)
        ..strokeWidth = 1.2,
    );

    // 四道古典线装麻线装订
    final cordPaint = Paint()
      ..color = p.dark ? const Color(0xff9d8356) : const Color(0xff72614b)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final holePaint = Paint()
      ..color = Colors.black.withValues(alpha: p.dark ? .65 : .42);
    for (final ratio in [0.16, 0.38, 0.62, 0.84]) {
      final y = size.height * ratio;
      canvas.drawCircle(Offset(centerX - 6.5, y), 1.6, holePaint);
      canvas.drawCircle(Offset(centerX + 6.5, y), 1.6, holePaint);
      canvas.drawLine(
        Offset(centerX - 6.5, y),
        Offset(centerX + 6.5, y),
        cordPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FolioSpinePainter old) =>
      old.p.dark != p.dark;
}

/// 朱丝栏双线边框 + 顶部双角水墨青竹枝叶装饰。
class FolioVermilionFrame extends StatelessWidget {
  const FolioVermilionFrame({
    super.key,
    required this.palette,
    required this.child,
    this.showBambooCorners = true,
    this.padding = const EdgeInsets.all(14),
  });

  final FolioPalette palette;
  final Widget child;
  final bool showBambooCorners;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: palette.page,
      border: Border.all(
        color: palette.vermilion.withValues(alpha: palette.dark ? .62 : .72),
        width: 1.4,
      ),
    ),
    padding: const EdgeInsets.all(3),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(
          color: palette.vermilion.withValues(alpha: palette.dark ? .35 : .42),
          width: 0.8,
        ),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (showBambooCorners)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _BambooCornerPainter(palette)),
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    ),
  );
}

class _BambooCornerPainter extends CustomPainter {
  const _BambooCornerPainter(this.p);

  final FolioPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    final stemPaint = Paint()
      ..color = p.bamboo.withValues(alpha: p.dark ? .20 : .16)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final leafPaint = Paint()
      ..color = p.bamboo.withValues(alpha: p.dark ? .18 : .14)
      ..style = PaintingStyle.fill;

    void drawLeaf(Offset origin, double angle, double length, double width) {
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      canvas.rotate(angle);
      final path = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(length * .45, -width, length, 0)
        ..quadraticBezierTo(length * .45, width, 0, 0)
        ..close();
      canvas.drawPath(path, leafPaint);
      canvas.restore();
    }

    // 左上角竹影
    canvas.drawLine(const Offset(10, 0), const Offset(20, 44), stemPaint);
    canvas.drawLine(const Offset(24, 0), const Offset(30, 32), stemPaint);
    drawLeaf(const Offset(16, 16), 0.35, 28, 3.6);
    drawLeaf(const Offset(18, 22), 0.78, 24, 3.2);
    drawLeaf(const Offset(27, 14), 0.15, 22, 3.0);

    // 右上角竹影
    final r = size.width;
    canvas.drawLine(Offset(r - 10, 0), Offset(r - 20, 44), stemPaint);
    canvas.drawLine(Offset(r - 24, 0), Offset(r - 30, 32), stemPaint);
    drawLeaf(Offset(r - 16, 16), math.pi - 0.35, 28, 3.6);
    drawLeaf(Offset(r - 18, 22), math.pi - 0.78, 24, 3.2);
    drawLeaf(Offset(r - 27, 14), math.pi - 0.15, 22, 3.0);
  }

  @override
  bool shouldRepaint(covariant _BambooCornerPainter old) =>
      old.p.dark != p.dark;
}

/// 竖排朱印（如「旧梦」篆印）。
class FolioVerticalSeal extends StatelessWidget {
  const FolioVerticalSeal({
    super.key,
    required this.text,
    required this.palette,
  });

  final String text;
  final FolioPalette palette;

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
    decoration: BoxDecoration(
      color: palette.sealRed,
      borderRadius: BorderRadius.circular(3),
      border: Border.all(
        color: palette.sealRed.withValues(alpha: .85),
        width: 1,
      ),
      boxShadow: [
        BoxShadow(
          color: palette.sealRed.withValues(alpha: .24),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ],
    ),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(
          color: const Color(0xfff7efe0).withValues(alpha: .65),
          width: 0.7,
        ),
        borderRadius: BorderRadius.circular(1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final ch in text.characters)
            Text(
              ch,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.08,
                fontWeight: FontWeight.w700,
                color: Color(0xfffaf3e6),
                fontFamilyFallback: Jianghu.serif,
              ),
            ),
        ],
      ),
    ),
  );
}

/// 竖排书法名题（如「江湖人物志 · 温某某」）。
class FolioVerticalTitle extends StatelessWidget {
  const FolioVerticalTitle({
    super.key,
    required this.text,
    required this.palette,
    this.fontSize = 15.5,
  });

  final String text;
  final FolioPalette palette;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final chars = text.characters.take(12).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final ch in chars)
          Text(
            ch,
            style: TextStyle(
              fontSize: fontSize,
              height: 1.12,
              fontWeight: FontWeight.w600,
              color: palette.ink,
              fontFamilyFallback: Jianghu.serif,
            ),
          ),
      ],
    );
  }
}

/// 左页竖幅侠客小像框（优先使用用户自选或本地自定义头像，未选时回退默认雅致立绘）。
class FolioStandingPortrait extends StatelessWidget {
  const FolioStandingPortrait({
    super.key,
    required this.sect,
    required this.gender,
    required this.pose,
    required this.palette,
    this.playerAvatar = 'default',
    this.customFilePath,
    this.onTap,
  });

  final SectProfile sect;
  final String gender;
  final CultivationPose pose;
  final FolioPalette palette;
  final String playerAvatar;
  final String? customFilePath;
  final VoidCallback? onTap;

  Widget _image() {
    Widget fallbackChain() => Image.asset(
      SectProfile.common.assetPath(gender, CultivationPose.idle),
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => _InkFigureFallback(sect: sect, palette: palette),
    );
    if (playerAvatar.startsWith('file:')) {
      final path = playerAvatar.substring(5).trim();
      if (path.isNotEmpty && File(path).existsSync()) {
        return Image.file(
          File(path),
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => fallbackChain(),
        );
      }
    } else if (playerAvatar != 'default' && playerAvatar.isNotEmpty) {
      return Image.asset(
        'assets/portraits/player/$playerAvatar.webp',
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallbackChain(),
      );
    }
    final custom = customFilePath?.trim();
    if (custom != null && custom.isNotEmpty && File(custom).existsSync()) {
      return Image.file(
        File(custom),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallbackChain(),
      );
    }
    return fallbackChain();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: palette.card,
        border: Border.all(
          color: palette.bamboo.withValues(alpha: palette.dark ? .38 : .32),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.dark ? .28 : .08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            child: SizedBox.expand(
              key: ValueKey('$playerAvatar:${sect.id}:$gender:$customFilePath'),
              child: _image(),
            ),
          ),
          // 四周宣纸/玄墨柔边晕染，让立绘自然融入古籍页底
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    palette.page.withValues(alpha: .16),
                    Colors.transparent,
                    Colors.transparent,
                    palette.page.withValues(alpha: palette.dark ? .52 : .38),
                  ],
                  stops: const [0.0, 0.14, 0.76, 1.0],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _InkFigureFallback extends StatelessWidget {
  const _InkFigureFallback({required this.sect, required this.palette});

  final SectProfile sect;
  final FolioPalette palette;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        colors: [
          sect.primaryColor.withValues(alpha: .28),
          palette.pageTint,
        ],
      ),
    ),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.self_improvement,
            size: 46,
            color: palette.bamboo.withValues(alpha: .72),
          ),
          const SizedBox(height: 6),
          Text(
            sect.name,
            style: TextStyle(
              fontSize: 12,
              color: palette.muted,
              fontFamilyFallback: Jianghu.serif,
            ),
          ),
        ],
      ),
    ),
  );
}

/// 顶部凸起式古籍书耳分栏条（支持滚动与「+ 添卷」）。
class FolioBookEarTabs extends StatelessWidget {
  const FolioBookEarTabs({
    super.key,
    required this.tabs,
    required this.activeId,
    required this.palette,
    required this.onSelect,
    required this.onOpenEditor,
    this.compact = false,
  });

  final List<CharacterFolioTab> tabs;
  final String activeId;
  final FolioPalette palette;
  final ValueChanged<String> onSelect;
  final VoidCallback onOpenEditor;
  final bool compact;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: compact ? 4 : 6,
      children: [
        for (final tab in tabs)
          _BookEarTabButton(
            key: ValueKey('folio-tab-${tab.id}'),
            label: tab.label,
            subtitle: tab.subtitle,
            active: tab.id == activeId,
            palette: palette,
            compact: compact,
            onTap: () => onSelect(tab.id),
          ),
        _BookEarAddButton(
          key: const ValueKey('folio-tab-add'),
          palette: palette,
          compact: compact,
          onTap: onOpenEditor,
        ),
      ],
    ),
  );
}

class _BookEarTabButton extends StatelessWidget {
  const _BookEarTabButton({
    super.key,
    required this.label,
    required this.subtitle,
    required this.active,
    required this.palette,
    required this.compact,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final bool active;
  final FolioPalette palette;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = compact
        ? const BorderRadius.vertical(top: Radius.circular(6))
        : const BorderRadius.vertical(top: Radius.circular(7));
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 14,
            vertical: active ? (compact ? 6 : 7) : (compact ? 4.5 : 5.5),
          ),
          decoration: BoxDecoration(
            color: active ? palette.tabActive : palette.tabInactive,
            borderRadius: radius,
            border: Border.all(
              color: active
                  ? palette.bamboo.withValues(alpha: .85)
                  : palette.line.withValues(alpha: .82),
              width: active ? 1.3 : 0.9,
            ),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: palette.dark ? .35 : .10,
                      ),
                      blurRadius: 5,
                      offset: const Offset(0, -1),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 12 : 13,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? palette.ink : palette.muted,
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 9 : 9.5,
                    color: active ? palette.bamboo : palette.muted,
                    height: 1.1,
                  ),
                ),
              if (active) ...[
                const SizedBox(height: 2),
                Container(
                  width: compact ? 22 : 28,
                  height: 2,
                  decoration: BoxDecoration(
                    color: palette.bamboo,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BookEarAddButton extends StatelessWidget {
  const _BookEarAddButton({
    super.key,
    required this.palette,
    required this.compact,
    required this.onTap,
  });

  final FolioPalette palette;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 11,
          vertical: compact ? 8 : 10,
        ),
        decoration: BoxDecoration(
          color: palette.tabInactive.withValues(alpha: .9),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          border: Border.all(
            color: palette.bamboo.withValues(alpha: .42),
            width: 0.9,
          ),
        ),
        child: Text(
          compact ? '+' : '+ 添卷',
          style: TextStyle(
            fontSize: compact ? 12 : 11.5,
            fontWeight: FontWeight.w600,
            color: palette.bamboo,
            fontFamilyFallback: Jianghu.serif,
          ),
        ),
      ),
    ),
  );
}

/// 双层古籍脉象进度条（含当前值、有效上限与百分比）。
class FolioVitalBar extends StatelessWidget {
  const FolioVitalBar({
    super.key,
    required this.vital,
    required this.palette,
    this.compact = false,
  });

  final FolioVital vital;
  final FolioPalette palette;
  final bool compact;

  Color _barColor() => switch (vital.name) {
    '气血' || '体力' || '气' => palette.dark
        ? const Color(0xff5eb59d)
        : const Color(0xff3e7d6c),
    '内力' || '法力' || '灵力' => palette.dark
        ? const Color(0xff5a9fc7)
        : const Color(0xff467c9b),
    '精神' || '精气' || '精' => palette.dark
        ? const Color(0xffcfa65e)
        : const Color(0xff9e8747),
    _ => palette.bamboo,
  };

  @override
  Widget build(BuildContext context) {
    final fill = _barColor();
    final curRatio = vital.currentRatio ?? 0.0;
    final effRatio = vital.effectiveRatio;
    final summary = vital.current != null && vital.maximum != null
        ? '${vital.current} / ${vital.maximum}${vital.percent != null ? ' · ${vital.percent}%' : ''}'
        : vital.raw;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: compact ? 30 : 36,
          child: Text(
            vital.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 10.5 : 12,
              fontWeight: FontWeight.w600,
              color: palette.ink,
              fontFamilyFallback: Jianghu.serif,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: compact ? 2 : 3,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 9.5 : 10.5,
                        color: palette.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (vital.bonus != null && vital.bonus!.isNotEmpty)
                    Text(
                      ' ${vital.bonus}',
                      style: TextStyle(
                        fontSize: compact ? 9 : 10,
                        fontWeight: FontWeight.w600,
                        color: palette.vermilion,
                      ),
                    ),
                ],
              ),
              Container(
                height: compact ? 6 : 8,
                decoration: BoxDecoration(
                  color: palette.pageTint,
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(
                    color: palette.line.withValues(alpha: .9),
                    width: 0.8,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: LayoutBuilder(
                  builder: (_, box) => Stack(
                    children: [
                      if (effRatio != null && effRatio < 0.995)
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: box.maxWidth * effRatio,
                          child: ColoredBox(
                            color: fill.withValues(alpha: .26),
                          ),
                        ),
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: box.maxWidth * curRatio,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                fill.withValues(alpha: .86),
                                fill,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 水墨多维雷达图（自动适配四维/六维/八维/十维核心属性，双层展示先天与后天）。
class FolioInkRadarChart extends StatelessWidget {
  const FolioInkRadarChart({
    super.key,
    required this.stats,
    required this.palette,
    this.size = 188,
  });

  final List<FolioCoreStat> stats;
  final FolioPalette palette;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (stats.length < 3) return const SizedBox.shrink();
    final fontFamily = DefaultTextStyle.of(context).style.fontFamily;
    return SizedBox(
      height: size,
      child: Center(
        child: AspectRatio(
          aspectRatio: 1.35,
          child: CustomPaint(
            painter: _FolioRadarPainter(
              stats: stats,
              p: palette,
              fontFamily: fontFamily,
            ),
          ),
        ),
      ),
    );
  }
}

class _FolioRadarPainter extends CustomPainter {
  const _FolioRadarPainter({
    required this.stats,
    required this.p,
    this.fontFamily,
  });

  final List<FolioCoreStat> stats;
  final FolioPalette p;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.34;
    final n = stats.length;
    final maxVal = math.max(
      40.0,
      stats.fold<double>(
        0,
        (acc, s) => math.max(acc, math.max(s.innate.toDouble(), s.effective.toDouble())),
      ) * 1.12,
    );

    Offset pointAt(int index, double ratio) {
      final angle = -math.pi / 2 + (2 * math.pi * index / n);
      return Offset(
        center.dx + math.cos(angle) * radius * ratio,
        center.dy + math.sin(angle) * radius * ratio,
      );
    }

    // 1. 同心蛛网层
    final gridPaint = Paint()
      ..color = p.line.withValues(alpha: p.dark ? .65 : .82)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;
    for (final ring in [0.33, 0.66, 1.0]) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final pt = pointAt(i, ring);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, gridPaint);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(center, pointAt(i, 1.0), gridPaint);
    }

    // 2. 后天有效值外层（青竹青）
    final effPath = Path();
    for (var i = 0; i < n; i++) {
      final r = (stats[i].effective / maxVal).clamp(0.12, 1.0);
      final pt = pointAt(i, r);
      if (i == 0) {
        effPath.moveTo(pt.dx, pt.dy);
      } else {
        effPath.lineTo(pt.dx, pt.dy);
      }
    }
    effPath.close();
    canvas.drawPath(
      effPath,
      Paint()
        ..color = p.bamboo.withValues(alpha: p.dark ? .26 : .20)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      effPath,
      Paint()
        ..color = p.bamboo
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // 3. 先天根基内层（鎏金/淡墨）
    final innatePath = Path();
    for (var i = 0; i < n; i++) {
      final r = (stats[i].innate / maxVal).clamp(0.08, 1.0);
      final pt = pointAt(i, r);
      if (i == 0) {
        innatePath.moveTo(pt.dx, pt.dy);
      } else {
        innatePath.lineTo(pt.dx, pt.dy);
      }
    }
    innatePath.close();
    canvas.drawPath(
      innatePath,
      Paint()
        ..color = p.gold.withValues(alpha: p.dark ? .22 : .24)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      innatePath,
      Paint()
        ..color = p.gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // 4. 顶点刻度与中文字标
    final dotPaint = Paint()..color = p.bamboo;
    for (var i = 0; i < n; i++) {
      final stat = stats[i];
      final effRatio = (stat.effective / maxVal).clamp(0.12, 1.0);
      canvas.drawCircle(pointAt(i, effRatio), 2.7, dotPaint);

      final labelPt = pointAt(i, 1.32);
      final valText = stat.innate == stat.effective
          ? '${stat.effective}'
          : '${stat.innate}/${stat.effective}';
      final tp = TextPainter(
        text: TextSpan(
          children: [
            TextSpan(
              text: '${stat.name}\n',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: p.ink,
                fontFamily: fontFamily,
                fontFamilyFallback: Jianghu.serif,
                height: 1.15,
              ),
            ),
            TextSpan(
              text: valText,
              style: TextStyle(
                fontSize: 9.2,
                color: p.bamboo,
                fontWeight: FontWeight.w600,
                fontFamily: fontFamily,
                height: 1.1,
              ),
            ),
          ],
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (labelPt.dx - tp.width / 2).clamp(2.0, size.width - tp.width - 2.0);
      final dy = (labelPt.dy - tp.height / 2).clamp(0.0, size.height - tp.height);
      tp.paint(canvas, Offset(dx, dy));
    }
  }

  @override
  bool shouldRepaint(covariant _FolioRadarPainter old) =>
      old.stats != stats ||
      old.p.dark != p.dark ||
      old.fontFamily != fontFamily;
}

/// 古籍分组属性卡片（含五行灵抗着色徽章与双列朱丝排版）。
class FolioAttrGroupCard extends StatelessWidget {
  const FolioAttrGroupCard({
    super.key,
    required this.group,
    required this.palette,
    this.compact = false,
  });

  final FolioAttrGroup group;
  final FolioPalette palette;
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(
      compact ? 10 : 12,
      compact ? 8 : 9,
      compact ? 10 : 12,
      compact ? 9 : 10,
    ),
    decoration: BoxDecoration(
      color: palette.card,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(
        color: palette.line.withValues(alpha: palette.dark ? .85 : .95),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
      children: [
        Row(
          children: [
            Container(
              width: 3,
              height: 12,
              decoration: BoxDecoration(
                color: palette.vermilion,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              group.title,
              style: TextStyle(
                fontSize: compact ? 12 : 12.5,
                fontWeight: FontWeight.w700,
                color: palette.ink,
                fontFamilyFallback: Jianghu.serif,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
        Divider(
          height: 1,
          thickness: 0.8,
          color: palette.line.withValues(alpha: .72),
        ),
        if (group.isElements)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final item in group.items)
                FolioElementBadge(pair: item, palette: palette),
            ],
          )
        else
          LayoutBuilder(
            builder: (_, box) {
              final cols = box.maxWidth >= 250 ? 2 : 1;
              final itemWidth = cols == 2
                  ? (box.maxWidth - 12) / 2
                  : box.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  for (final item in group.items)
                    SizedBox(
                      width: item.value.length > 14 ? box.maxWidth : itemWidth,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            item.label,
                            style: TextStyle(
                              fontSize: compact ? 11 : 11.5,
                              color: palette.muted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.value,
                              textAlign: TextAlign.right,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: compact ? 11.5 : 12,
                                fontWeight: FontWeight.w600,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    ),
  );
}

/// 五行灵抗彩色徽章（金/木/水/火/土/冰/雷/毒）。
class FolioElementBadge extends StatelessWidget {
  const FolioElementBadge({
    super.key,
    required this.pair,
    required this.palette,
  });

  final FolioAttrPair pair;
  final FolioPalette palette;

  (Color bg, Color fg, Color border) _elementColors() {
    final k = pair.label;
    final dark = palette.dark;
    if (k.startsWith('金')) {
      return dark
          ? (const Color(0xff332b18), const Color(0xffe7c574), const Color(0xff70592a))
          : (const Color(0xfff4ebd4), const Color(0xff7d5c1c), const Color(0xffd2b87e));
    }
    if (k.startsWith('木')) {
      return dark
          ? (const Color(0xff193026), const Color(0xff79cfa9), const Color(0xff336954))
          : (const Color(0xffe1f0e6), const Color(0xff2b6948), const Color(0xff9dc4ab));
    }
    if (k.startsWith('水') || k.startsWith('冰')) {
      return dark
          ? (const Color(0xff172a36), const Color(0xff7cc3e8), const Color(0xff325d78))
          : (const Color(0xffdfeefa), const Color(0xff245d82), const Color(0xff9bc2dd));
    }
    if (k.startsWith('火')) {
      return dark
          ? (const Color(0xff381e1c), const Color(0xffec8c80), const Color(0xff7d3b34))
          : (const Color(0xfff8e2df), const Color(0xff9b382c), const Color(0xffd89e96));
    }
    if (k.startsWith('土')) {
      return dark
          ? (const Color(0xff2f251c), const Color(0xffd3ad85), const Color(0xff6b5239))
          : (const Color(0xffefe4d4), const Color(0xff6f4f2c), const Color(0xffcbb192));
    }
    if (k.startsWith('雷') || k.startsWith('电') || k.startsWith('毒')) {
      return dark
          ? (const Color(0xff291f36), const Color(0xffc39ee8), const Color(0xff5b4278))
          : (const Color(0xffece4f5), const Color(0xff5d3c82), const Color(0xffbba6d4));
    }
    return (palette.bambooSoft, palette.bamboo, palette.line);
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = _elementColors();
    final shortLabel = pair.label.replaceFirst(RegExp(r'抗性?$'), '');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border, width: 0.9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(
            shortLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
              fontFamilyFallback: Jianghu.serif,
            ),
          ),
          Text(
            pair.value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// 兵甲披挂视图：分部槽位网格（兵器/防具/灵饰/奇珍）+ 选中件可折叠铭文详情卡。
class FolioEquipmentView extends StatefulWidget {
  const FolioEquipmentView({
    super.key,
    required this.items,
    required this.suitSummary,
    required this.selectedSlotKey,
    required this.palette,
    required this.onSelectSlot,
    required this.onRunAction,
    this.compact = false,
  });

  final List<FolioEquipItem> items;
  final String suitSummary;
  final String? selectedSlotKey;
  final FolioPalette palette;
  final ValueChanged<String> onSelectSlot;
  final ValueChanged<String> onRunAction;
  final bool compact;

  @override
  State<FolioEquipmentView> createState() => _FolioEquipmentViewState();
}

class _FolioEquipmentViewState extends State<FolioEquipmentView> {
  static const _collapsedPropLimit = 6;
  bool _expandedDetail = false;

  FolioPalette get palette => widget.palette;

  @override
  void didUpdateWidget(covariant FolioEquipmentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedSlotKey != widget.selectedSlotKey) {
      _expandedDetail = false;
    }
  }

  Color _rarityColor(FolioEquipRarity rarity) => switch (rarity) {
    FolioEquipRarity.darkGold => palette.dark
        ? const Color(0xffe6b655)
        : const Color(0xffb57718),
    FolioEquipRarity.legendary => palette.dark
        ? const Color(0xffe07b53)
        : const Color(0xffb84c24),
    FolioEquipRarity.epic => palette.dark
        ? const Color(0xffb48ce0)
        : const Color(0xff6f489e),
    FolioEquipRarity.rare => palette.dark
        ? const Color(0xff64a9d8)
        : const Color(0xff2c6f9c),
    FolioEquipRarity.fine => palette.bamboo,
    FolioEquipRarity.common => palette.muted,
  };

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final selected =
        items.where((e) => e.slotKey == widget.selectedSlotKey).firstOrNull ??
        items.firstOrNull;
    final grouped = <FolioEquipCategory, List<FolioEquipItem>>{};
    for (final item in items) {
      (grouped[item.category] ??= []).add(item);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (widget.suitSummary.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: palette.bambooSoft,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: palette.bamboo.withValues(alpha: .42),
              ),
            ),
            child: Row(
              spacing: 6,
              children: [
                Icon(Icons.auto_awesome, size: 14, color: palette.bamboo),
                Expanded(
                  child: Text(
                    '套装共鸣 · ${widget.suitSummary}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (selected != null) _inscriptionCard(selected),
        for (final cat in FolioEquipCategory.values)
          if (grouped[cat]?.isNotEmpty == true) ...[
            Row(
              children: [
                Container(
                  width: 3,
                  height: 11,
                  decoration: BoxDecoration(
                    color: cat == FolioEquipCategory.spirit
                        ? palette.gold
                        : palette.vermilion,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  cat.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                    fontFamilyFallback: Jianghu.serif,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${grouped[cat]!.length} 件',
                  style: TextStyle(fontSize: 10, color: palette.muted),
                ),
              ],
            ),
            LayoutBuilder(
              builder: (_, box) {
                final cols = box.maxWidth >= 340 ? 2 : 1;
                final w = cols == 2 ? (box.maxWidth - 7) / 2 : box.maxWidth;
                return Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (final eq in grouped[cat]!)
                      _equipTile(
                        eq,
                        width: w,
                        selected: eq.slotKey == selected?.slotKey,
                      ),
                  ],
                );
              },
            ),
          ],
      ],
    );
  }

  Widget _equipTile(
    FolioEquipItem eq, {
    required double width,
    required bool selected,
  }) {
    final accent = _rarityColor(eq.rarity);
    return SizedBox(
      width: width,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('folio-equip-${eq.slotKey}'),
          onTap: () => widget.onSelectSlot(eq.slotKey),
          borderRadius: BorderRadius.circular(5),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: selected
                  ? Color.alphaBlend(
                      accent.withValues(alpha: palette.dark ? .18 : .11),
                      palette.card,
                    )
                  : palette.card,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: selected ? accent : accent.withValues(alpha: .42),
                width: selected ? 1.4 : 0.9,
              ),
            ),
            child: Row(
              spacing: 8,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: palette.dark ? .20 : .12),
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: accent.withValues(alpha: .55)),
                  ),
                  child: Text(
                    eq.slotLabel,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                      fontFamilyFallback: Jianghu.serif,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 1,
                    children: [
                      Text(
                        eq.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.ink,
                        ),
                      ),
                      Text(
                        [
                          if (eq.gradeTag.isNotEmpty) eq.gradeTag,
                          if (eq.forgeStars != null) '+${eq.forgeStars}星',
                          if (eq.suitName.isNotEmpty) eq.suitName,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 9.5, color: palette.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _inscriptionCard(FolioEquipItem eq) {
    final accent = _rarityColor(eq.rarity);
    return Container(
      key: const ValueKey('folio-equip-detail'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: palette.dark ? .10 : .06),
          palette.card,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: accent.withValues(alpha: .65), width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      '${eq.name}  ·  ${eq.slotLabel}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: accent,
                        fontFamilyFallback: Jianghu.serif,
                      ),
                    ),
                    if (eq.gradeTag.isNotEmpty ||
                        eq.forgeStars != null ||
                        eq.suitName.isNotEmpty)
                      Text(
                        [
                          if (eq.gradeTag.isNotEmpty) eq.gradeTag,
                          if (eq.forgeStars != null) '锻造 ${eq.forgeStars} 星',
                          if (eq.suitName.isNotEmpty)
                            '${eq.suitName}${eq.suitCount.isNotEmpty ? ' (${eq.suitCount})' : ''}',
                        ].join('  |  '),
                        style: TextStyle(fontSize: 10.5, color: palette.muted),
                      ),
                  ],
                ),
              ),
              for (final act in eq.actions.take(2))
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: OutlinedButton(
                    onPressed: act.command.isEmpty
                        ? null
                        : () => widget.onRunAction(act.command),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.ink,
                      side: BorderSide(color: accent.withValues(alpha: .62)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 26),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    child: Text(
                      act.label,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (eq.properties.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final prop in (_expandedDetail
                    ? eq.properties
                    : eq.properties.take(_collapsedPropLimit)))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: palette.pageTint.withValues(alpha: .8),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                        color: palette.line.withValues(alpha: .75),
                        width: 0.7,
                      ),
                    ),
                    child: Text(
                      '${prop.label} ${prop.value}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                  ),
                if (eq.properties.length > _collapsedPropLimit)
                  InkWell(
                    key: const ValueKey('folio-equip-expand'),
                    onTap: () =>
                        setState(() => _expandedDetail = !_expandedDetail),
                    borderRadius: BorderRadius.circular(3),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.bambooSoft,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: palette.bamboo.withValues(alpha: .55),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        _expandedDetail
                            ? '收起词条'
                            : '展开全部 (${eq.properties.length}条)',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: palette.bamboo,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          if (eq.description.isNotEmpty)
            Text(
              eq.description,
              maxLines: _expandedDetail ? null : 2,
              overflow: _expandedDetail ? null : TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: palette.muted,
              ),
            ),
        ],
      ),
    );
  }
}

/// 底部古籍角饰按钮（刷新本页 / 切换原文 / 增改分栏）。
class FolioFooterButton extends StatelessWidget {
  const FolioFooterButton({
    super.key,
    required this.icon,
    required this.label,
    required this.palette,
    required this.onTap,
    this.active = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final FolioPalette palette;
  final VoidCallback onTap;
  final bool active;
  final bool compact;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 11,
          vertical: compact ? 5 : 6,
        ),
        decoration: BoxDecoration(
          color: active ? palette.bambooSoft : palette.card,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: active
                ? palette.bamboo
                : palette.bamboo.withValues(alpha: palette.dark ? .48 : .42),
            width: active ? 1.2 : 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Icon(
              icon,
              size: compact ? 13 : 14,
              color: active ? palette.bamboo : palette.ink,
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: compact ? 11 : 11.5,
                fontWeight: FontWeight.w600,
                color: active ? palette.bamboo : palette.ink,
                fontFamilyFallback: Jianghu.serif,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
