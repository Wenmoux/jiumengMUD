/*
 * [INPUT]: 入口页面色板、布局约束与旧梦山河背景资源。
 * [OUTPUT]: 登录入口共用的封面、卷面、印章和水墨背景控件。
 * [POS]: 入口视觉层。账号登录、注册、区服名册和自定义区服共用此层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

MudChromePalette _mudEntryPalette(BuildContext context) =>
    MudChromePalette.from(
      context,
      Theme.of(context).brightness == Brightness.dark
          ? MudTerminalTheme.jiumengDark
          : MudTerminalTheme.jiumeng,
    );

class MudEntrySeal extends StatelessWidget {
  const MudEntrySeal(this.text, {super.key, this.size = 38});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = _mudEntryPalette(context);
    final color = palette.isDark ? palette.gold : palette.accent;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color.withValues(alpha: .18), color.withValues(alpha: .05)],
        ),
        borderRadius: BorderRadius.circular(3.5),
        border: Border.all(color: color.withValues(alpha: .88), width: 1.2),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          border: Border.all(color: color.withValues(alpha: .28), width: .6),
        ),
        child: Center(
          child: Text(
            text,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: size * .31,
              fontWeight: FontWeight.w700,
              height: 1.08,
              fontFamilyFallback: MudChromePalette.serifFallback,
            ),
          ),
        ),
      ),
    );
  }
}

class MudEntryScrollSurface extends StatelessWidget {
  const MudEntryScrollSurface({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final palette = _mudEntryPalette(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.panel.withValues(alpha: palette.isDark ? .94 : .96),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: palette.gold.withValues(alpha: .55),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? .45 : .14),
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
            border: Border.all(color: palette.line.withValues(alpha: .72)),
          ),
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      ),
    );
  }
}

class MudEntryLandscape extends StatelessWidget {
  const MudEntryLandscape({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: _mudEntryPalette(context).shell),
      Image.asset(
        'assets/ink-mountains-fan-kuan.jpg',
        fit: BoxFit.cover,
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0x50000000)
            : const Color(0x88f5f0e5),
        colorBlendMode: BlendMode.srcATop,
      ),
      const CustomPaint(painter: _MudEntryMountainPainter()),
      child,
    ],
  );
}

class MudEntryCover extends StatelessWidget {
  const MudEntryCover({super.key, required this.wide, required this.page});

  final bool wide;
  final String page;

  @override
  Widget build(BuildContext context) {
    final palette = _mudEntryPalette(context);
    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MudEntrySeal('旧梦', size: wide ? 46 : 30),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            '旧梦江湖',
            style: TextStyle(
              color: palette.isDark ? palette.gold : palette.ink,
              fontSize: wide ? 48 : 26,
              height: 1.15,
              fontWeight: FontWeight.w600,
              letterSpacing: wide ? 7 : 3,
              fontFamilyFallback: MudChromePalette.serifFallback,
            ),
          ),
        ),
      ],
    );
    final label = Padding(
      padding: EdgeInsets.symmetric(horizontal: wide ? 40 : 18),
      child: Align(
        alignment: wide ? const Alignment(-1, -.18) : Alignment.centerLeft,
        child: wide
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  const SizedBox(height: 16),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 58,
                        height: 2,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              palette.accent,
                              palette.gold.withValues(alpha: .25),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '◆',
                        style: TextStyle(fontSize: 8, color: palette.gold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    switch (page) {
                      'register' => '初次留名 · 落籍江湖',
                      'custom' => '自赴江湖 · 择路直连',
                      _ => '水墨山河 · 文字江湖',
                    },
                    style: TextStyle(
                      fontSize: 14,
                      letterSpacing: 4.5,
                      color: palette.ink.withValues(alpha: .78),
                      fontFamilyFallback: MudChromePalette.serifFallback,
                    ),
                  ),
                ],
              )
            : heading,
      ),
    );
    if (wide) return label;
    return SizedBox(
      height: page == 'register' ? 62 : 104,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              palette.shell.withValues(alpha: .96),
              palette.shell.withValues(alpha: .84),
              palette.shell.withValues(alpha: .16),
            ],
          ),
          border: Border(
            bottom: BorderSide(color: palette.gold.withValues(alpha: .42)),
          ),
        ),
        child: label,
      ),
    );
  }
}

class _MudEntryMountainPainter extends CustomPainter {
  const _MudEntryMountainPainter();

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
