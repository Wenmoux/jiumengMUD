// [INPUT]: Flutter Material 主题与水墨卷首图片。
// [OUTPUT]: 共享阅读字体、面板层次、旧江湖线描图标、字段与山河纸底。
// [POS]: features 的共享古风基础控件；页面保留自身业务与交互。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'game_text.dart' as game;

abstract final class Jianghu {
  static const serif = ['KaiTi', 'Noto Serif CJK SC', 'SimSun'];
  static const reading = [
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans CJK SC',
  ];

  static Color paper(BuildContext context) =>
      Theme.of(context).scaffoldBackgroundColor;

  static Color well(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerLowest;

  static Color raised(BuildContext context) =>
      Theme.of(context).colorScheme.surface;

  static Color recessed(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerLow;

  static Color tile(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerLow;

  static Color elevated(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerHigh;

  static Color ink(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;

  static Color muted(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;

  static Color gold(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).colorScheme.primary
      : Theme.of(context).colorScheme.secondary;

  static Color cinnabar(BuildContext context) =>
      Theme.of(context).colorScheme.primary;

  static Color line(BuildContext context) =>
      Theme.of(context).colorScheme.outlineVariant;

  static Color bronzeTint(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Color.alphaBlend(
      gold(context).withValues(alpha: dark ? .15 : .11),
      raised(context),
    );
  }

  static BoxDecoration panelDecoration(
    BuildContext context, {
    Color? color,
    double radius = 6,
    Color? borderColor,
    double borderWidth = 1,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = color ?? raised(context);
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.alphaBlend(
            (dark ? Colors.white : Colors.white).withValues(
              alpha: dark ? .038 : .42,
            ),
            base,
          ),
          base,
        ],
      ),
      border: Border.all(
        color: borderColor ?? line(context),
        width: borderWidth,
      ),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? .24 : .06),
          offset: const Offset(0, 2),
          blurRadius: dark ? 6 : 4,
        ),
      ],
    );
  }

  static BoxDecoration wellDecoration(
    BuildContext context, {
    double radius = 6,
    Color? borderColor,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: well(context),
      border: Border.all(
        color: borderColor ?? line(context).withValues(alpha: dark ? .72 : .85),
      ),
      borderRadius: BorderRadius.circular(radius),
    );
  }

  static BoxDecoration tileDecoration(
    BuildContext context, {
    bool selected = false,
    double radius = 5,
    Color? color,
    Color? borderColor,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final base =
        color ?? (selected ? scheme.secondaryContainer : tile(context));
    final topSheen = selected
        ? gold(context).withValues(alpha: dark ? .16 : .14)
        : (dark ? Colors.white : Colors.white).withValues(
            alpha: dark ? .05 : .55,
          );
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color.alphaBlend(topSheen, base), base],
      ),
      border: Border.all(
        color:
            borderColor ??
            (selected
                ? gold(context).withValues(alpha: .88)
                : line(context).withValues(alpha: dark ? .92 : .95)),
        width: selected ? 1.15 : 1,
      ),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        if (selected)
          BoxShadow(
            color: gold(context).withValues(alpha: dark ? .14 : .12),
            blurRadius: 6,
          )
        else
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .18 : .04),
            offset: const Offset(0, 1),
            blurRadius: 2,
          ),
      ],
    );
  }

  static BoxDecoration plaqueHeaderDecoration(
    BuildContext context, {
    double radius = 6,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = raised(context);
    final edge = Color.alphaBlend(
      gold(context).withValues(alpha: dark ? .07 : .06),
      base,
    );
    final center = Color.alphaBlend(
      gold(context).withValues(alpha: dark ? .18 : .14),
      base,
    );
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [edge, center, edge],
        stops: const [0, .5, 1],
      ),
      border: Border.all(
        color: gold(context).withValues(alpha: dark ? .42 : .38),
      ),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? .26 : .06),
          offset: const Offset(0, 2),
          blurRadius: 5,
        ),
      ],
    );
  }
}

enum JianghuUtility { friends, mail, map, news, winds, settings }

class JianghuUtilityIcon extends StatelessWidget {
  const JianghuUtilityIcon(this.kind, {super.key, this.size = 18, this.color});
  final JianghuUtility kind;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _UtilityIconPainter(
        kind,
        color ?? IconTheme.of(context).color ?? Jianghu.ink(context),
      ),
    ),
  );
}

class _UtilityIconPainter extends CustomPainter {
  const _UtilityIconPainter(this.kind, this.color);
  final JianghuUtility kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // 沿用旧 PC 的 24×24 SVG 笔画；原生绘制保持缩放清晰，无需图片依赖。
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    switch (kind) {
      case JianghuUtility.friends:
        canvas.drawCircle(const Offset(10, 8), 3.2, stroke);
        path
          ..moveTo(4, 19)
          ..lineTo(4, 17.5)
          ..cubicTo(4, 15.6, 5.6, 14, 7.5, 14)
          ..lineTo(12.5, 14)
          ..cubicTo(14.4, 14, 16, 15.6, 16, 17.5)
          ..lineTo(16, 19)
          ..moveTo(20, 19)
          ..lineTo(20, 17.8)
          ..cubicTo(20, 16.3, 19, 15, 17.6, 14.7)
          ..moveTo(15.5, 5.2)
          ..cubicTo(18.1, 6.7, 18.1, 9.3, 15.5, 10.8);
      case JianghuUtility.mail:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 5.5, 17, 13),
            const Radius.circular(1),
          ),
          stroke,
        );
        path
          ..moveTo(4, 7)
          ..lineTo(12, 13)
          ..lineTo(20, 7);
      case JianghuUtility.map:
        path
          ..moveTo(3.5, 6.5)
          ..lineTo(8.5, 4.5)
          ..lineTo(15.5, 6.5)
          ..lineTo(20.5, 4.5)
          ..lineTo(20.5, 17.5)
          ..lineTo(15.5, 19.5)
          ..lineTo(8.5, 17.5)
          ..lineTo(3.5, 19.5)
          ..close()
          ..moveTo(8.5, 4.5)
          ..lineTo(8.5, 17.5)
          ..moveTo(15.5, 6.5)
          ..lineTo(15.5, 19.5);
      case JianghuUtility.news:
        path
          ..addRect(const Rect.fromLTWH(5, 4.5, 14, 15))
          ..moveTo(8, 8)
          ..lineTo(16, 8)
          ..moveTo(8, 11.5)
          ..lineTo(16, 11.5)
          ..moveTo(8, 15)
          ..lineTo(13, 15);
      case JianghuUtility.winds:
        path
          ..moveTo(3, 8)
          ..lineTo(14, 8)
          ..cubicTo(18, 8, 18, 2, 14, 2)
          ..cubicTo(12.3, 2, 11, 3.3, 11, 5)
          ..moveTo(3, 12)
          ..lineTo(18, 12)
          ..cubicTo(22, 12, 22, 18, 18, 18)
          ..cubicTo(16.3, 18, 15, 16.7, 15, 15)
          ..moveTo(3, 16)
          ..lineTo(10, 16);
      case JianghuUtility.settings:
        canvas.drawCircle(const Offset(12, 12), 3.2, stroke);
        for (final (a, b) in const [
          (Offset(12, 2.8), Offset(12, 5.2)),
          (Offset(12, 18.8), Offset(12, 21.2)),
          (Offset(2.8, 12), Offset(5.2, 12)),
          (Offset(18.8, 12), Offset(21.2, 12)),
          (Offset(5.5, 5.5), Offset(7.2, 7.2)),
          (Offset(16.8, 16.8), Offset(18.5, 18.5)),
          (Offset(18.5, 5.5), Offset(16.8, 7.2)),
          (Offset(7.2, 16.8), Offset(5.5, 18.5)),
        ]) {
          path
            ..moveTo(a.dx, a.dy)
            ..lineTo(b.dx, b.dy);
        }
    }
    canvas.drawPath(path, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_UtilityIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}

class InkSeal extends StatelessWidget {
  const InkSeal(this.text, {super.key, this.size = 38});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final sealColor = dark ? Jianghu.gold(context) : Jianghu.cinnabar(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            sealColor.withValues(alpha: dark ? .20 : .13),
            sealColor.withValues(alpha: dark ? .07 : .05),
          ],
        ),
        borderRadius: BorderRadius.circular(3.5),
        border: Border.all(color: sealColor.withValues(alpha: .88), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: sealColor.withValues(alpha: dark ? .14 : .08),
            blurRadius: 4,
          ),
        ],
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          border: Border.all(
            color: sealColor.withValues(alpha: .28),
            width: .6,
          ),
        ),
        child: Center(
          child: Text(
            text,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: sealColor,
              fontSize: size * .31,
              fontWeight: FontWeight.w700,
              height: 1.08,
              fontFamilyFallback: Jianghu.serif,
            ),
          ),
        ),
      ),
    );
  }
}

class ScrollSurface extends StatelessWidget {
  const ScrollSurface({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Jianghu.raised(context).withValues(alpha: dark ? .92 : .94),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Jianghu.gold(context).withValues(alpha: dark ? .52 : .55),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .48 : .14),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: Jianghu.line(context).withValues(alpha: dark ? .55 : .7),
            ),
          ),
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      ),
    );
  }
}

class InkWashBackdrop extends StatelessWidget {
  const InkWashBackdrop({super.key, required this.child, this.subtle = true});
  final Widget child;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: _InkWashPainter(
              dark: dark,
              accent: Jianghu.gold(context),
              subtle: subtle,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _InkWashPainter extends CustomPainter {
  const _InkWashPainter({
    required this.dark,
    required this.accent,
    required this.subtle,
  });
  final bool dark;
  final Color accent;
  final bool subtle;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = subtle ? 1.0 : 1.7;
    void ridge(List<double> heights, Color color) {
      final path = Path()..moveTo(0, size.height);
      final step = size.width / (heights.length - 1);
      for (var i = 0; i < heights.length; i++) {
        final x = i * step;
        final y = size.height * heights[i];
        if (i == 0) {
          path.lineTo(x, y);
        } else {
          final midX = (x - step + x) / 2;
          path.cubicTo(midX, size.height * heights[i - 1], midX, y, x, y);
        }
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    // 淡月松烟远山轮廓：只提供纸墨景深，绝不干扰阅读对比度。
    final moonPaint = Paint()
      ..shader =
          RadialGradient(
            colors: [
              accent.withValues(alpha: (dark ? .055 : .07) * scale),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromCircle(
              center: Offset(size.width * .78, size.height * .22),
              radius: size.shortestSide * .34,
            ),
          );
    canvas.drawCircle(
      Offset(size.width * .78, size.height * .22),
      size.shortestSide * .34,
      moonPaint,
    );
    ridge(
      const [.74, .63, .69, .54, .66, .58, .72],
      (dark ? const Color(0xff526b67) : const Color(0xff786d58)).withValues(
        alpha: (dark ? .07 : .06) * scale,
      ),
    );
    ridge(
      const [.86, .75, .82, .68, .79, .73, .85],
      (dark ? const Color(0xff2c3d3b) : const Color(0xff5d5342)).withValues(
        alpha: (dark ? .11 : .075) * scale,
      ),
    );
  }

  @override
  bool shouldRepaint(_InkWashPainter oldDelegate) =>
      oldDelegate.dark != dark ||
      oldDelegate.accent != accent ||
      oldDelegate.subtle != subtle;
}

class JianghuHeading extends StatelessWidget {
  const JianghuHeading(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.seal,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final String? seal;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      if (seal != null) ...[
        InkSeal(seal!, size: 36),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 25,
                height: 1.2,
                fontWeight: FontWeight.w600,
                letterSpacing: 2,
                color: Jianghu.ink(context),
                fontFamilyFallback: Jianghu.serif,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 5),
              Text(
                subtitle!,
                style: TextStyle(fontSize: 12, color: Jianghu.muted(context)),
              ),
            ],
          ],
        ),
      ),
      ?trailing,
    ],
  );
}

class CinnabarButton extends StatelessWidget {
  const CinnabarButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return FilledButton.icon(
      onPressed: onPressed,
      icon: busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xfffff5e4),
              ),
            )
          : const Icon(Icons.east, size: 18),
      iconAlignment: IconAlignment.end,
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        minimumSize: const Size.fromHeight(46),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: colors.primary.withValues(alpha: .85)),
        ),
        textStyle: theme.textTheme.labelLarge?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: 2.5,
        ),
      ),
    );
  }
}

class JianghuField extends StatelessWidget {
  const JianghuField({
    super.key,
    required this.label,
    required this.value,
    this.onCommand,
    this.vital = false,
  });

  final String label;
  final String value;
  final ValueChanged<String>? onCommand;
  final bool vital;

  static const vitalLabels = {'气血', '体力', '内力', '法力', '精神', '精力', '食物', '饮水'};

  static bool isVitalLabel(String label) => vitalLabels.contains(label);

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: vital ? 1 : 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          SizedBox(
            width: vital ? 32 : 58,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                height: 1.55,
                color: Jianghu.muted(context),
                fontFamilyFallback: Jianghu.serif,
              ),
            ),
          ),
          Expanded(
            child: game.GameRichText(
              value,
              onCommand: onCommand,
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
          ),
        ],
      ),
    );
    if (vital) return row;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Jianghu.line(context))),
      ),
      child: row,
    );
  }
}

class InkLandscape extends StatelessWidget {
  const InkLandscape({super.key, required this.child, this.image = false});
  final Widget child;
  final bool image;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: Jianghu.paper(context)),
      if (image)
        Image.asset(
          'assets/ink-mountains-fan-kuan.jpg',
          fit: BoxFit.cover,
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0x50000000)
              : const Color(0x88f5f0e5),
          colorBlendMode: BlendMode.srcATop,
        ),
      const CustomPaint(painter: _MountainPainter()),
      child,
    ],
  );
}

class _MountainPainter extends CustomPainter {
  const _MountainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    void ridge(List<double> heights, Color color) {
      final path = Path()..moveTo(0, size.height);
      final step = size.width / (heights.length - 1);
      for (var i = 0; i < heights.length; i++) {
        final x = i * step;
        final y = size.height * heights[i];
        if (i == 0) {
          path.lineTo(x, y);
        } else {
          final midX = (x - step + x) / 2;
          path.cubicTo(midX, size.height * heights[i - 1], midX, y, x, y);
        }
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    canvas.drawCircle(
      Offset(size.width * .8, size.height * .20),
      size.shortestSide * .1,
      Paint()..color = const Color(0x129f3f31),
    );
    ridge(const [.55, .38, .5, .32, .49, .36, .54], const Color(0x13596551));
    ridge(const [.74, .54, .67, .46, .64, .53, .7], const Color(0x18433e32));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
