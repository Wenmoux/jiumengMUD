/*
 * [INPUT]: MudTerminalTheme、MudUiSettings 与 Flutter ColorScheme。
 * [OUTPUT]: 旧梦宣纸、旧梦黑金、经典终端、简洁终端、紧凑终端语义令牌及水墨底纹绘制器。
 * [POS]: V2 全局视觉语言边界。所有工作台、终端、功能中心与弹窗统一消费此色板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class MudChromePalette {
  const MudChromePalette({
    required this.isDark,
    required this.shell,
    required this.toolbar,
    required this.terminal,
    required this.terminalHeader,
    required this.panel,
    required this.panelHeader,
    required this.sunken,
    required this.line,
    required this.lineStrong,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.accentSoft,
    required this.secondary,
    required this.secondarySoft,
    required this.gold,
    required this.warning,
    required this.danger,
    required this.hpBar,
    required this.mpBar,
    required this.spiritBar,
    required this.energyBar,
  });

  final bool isDark;
  final Color shell;
  final Color toolbar;
  final Color terminal;
  final Color terminalHeader;
  final Color panel;
  final Color panelHeader;
  final Color sunken;
  final Color line;
  final Color lineStrong;
  final Color ink;
  final Color muted;
  final Color faint;
  final Color accent;
  final Color accentSoft;
  final Color secondary;
  final Color secondarySoft;
  final Color gold;
  final Color warning;
  final Color danger;
  final Color hpBar;
  final Color mpBar;
  final Color spiritBar;
  final Color energyBar;

  static const serifFallback = <String>[
    'STKaiti',
    'KaiTi',
    'Noto Serif SC',
    'Songti SC',
    'serif',
  ];

  static const monoFallback = <String>[
    'JetBrains Mono',
    'Cascadia Mono',
    'Consolas',
    'monospace',
  ];

  factory MudChromePalette.from(BuildContext context, MudTerminalTheme theme) {
    final scheme = Theme.of(context).colorScheme;
    return switch (theme) {
      MudTerminalTheme.jiumeng => const MudChromePalette(
        isDark: false,
        shell: Color(0xfff1ebe0),
        toolbar: Color(0xfff8f3e9),
        terminal: Color(0xfffcf9f2),
        terminalHeader: Color(0xfff3ecdf),
        panel: Color(0xfffbf7ee),
        panelHeader: Color(0xfff3ecdf),
        sunken: Color(0xffebe3d4),
        line: Color(0xffd8cebc),
        lineStrong: Color(0xffbba98d),
        ink: Color(0xff2a2622),
        muted: Color(0xff786f62),
        faint: Color(0xffa79d8c),
        accent: Color(0xffb33a2b),
        accentSoft: Color(0xfff2e0db),
        secondary: Color(0xff47765e),
        secondarySoft: Color(0xffe1ece5),
        gold: Color(0xff9f7a38),
        warning: Color(0xffb8792e),
        danger: Color(0xffa83228),
        hpBar: Color(0xffb33a2b),
        mpBar: Color(0xff3e7b84),
        spiritBar: Color(0xff7b5a8e),
        energyBar: Color(0xff4e7a63),
      ),
      MudTerminalTheme.jiumengDark => const MudChromePalette(
        isDark: true,
        shell: Color(0xff121311),
        toolbar: Color(0xff1b1d19),
        terminal: Color(0xff171916),
        terminalHeader: Color(0xff22251f),
        panel: Color(0xff1c1e1a),
        panelHeader: Color(0xff252721),
        sunken: Color(0xff10110f),
        line: Color(0xff3b3a31),
        lineStrong: Color(0xff5c5342),
        ink: Color(0xffe8e0d2),
        muted: Color(0xff9d9483),
        faint: Color(0xff6b6357),
        accent: Color(0xffcfa85d),
        accentSoft: Color(0xff372e1f),
        secondary: Color(0xff6b967c),
        secondarySoft: Color(0xff213028),
        gold: Color(0xffcfa85d),
        warning: Color(0xffd29a45),
        danger: Color(0xffc95240),
        hpBar: Color(0xffc95240),
        mpBar: Color(0xff4f94a8),
        spiritBar: Color(0xff9b7cb8),
        energyBar: Color(0xff5fa37d),
      ),
      MudTerminalTheme.classic => const MudChromePalette(
        isDark: true,
        shell: Color(0xff090d0c),
        toolbar: Color(0xff0f1514),
        terminal: Color(0xff0c1110),
        terminalHeader: Color(0xff151e1c),
        panel: Color(0xff111917),
        panelHeader: Color(0xff182421),
        sunken: Color(0xff080b0a),
        line: Color(0xff2e443e),
        lineStrong: Color(0xff4d7268),
        ink: Color(0xffd7e6e0),
        muted: Color(0xff84a197),
        faint: Color(0xff526b63),
        accent: Color(0xff74c4ab),
        accentSoft: Color(0xff1b332d),
        secondary: Color(0xffb4d284),
        secondarySoft: Color(0xff24301d),
        gold: Color(0xffd2b872),
        warning: Color(0xffd6a250),
        danger: Color(0xffd96459),
        hpBar: Color(0xffd96459),
        mpBar: Color(0xff58a6c4),
        spiritBar: Color(0xff9a85c9),
        energyBar: Color(0xff74c4ab),
      ),
      MudTerminalTheme.compact => const MudChromePalette(
        isDark: true,
        shell: Color(0xff0d0f11),
        toolbar: Color(0xff14171a),
        terminal: Color(0xff121518),
        terminalHeader: Color(0xff1d2126),
        panel: Color(0xff171a1e),
        panelHeader: Color(0xff21262c),
        sunken: Color(0xff0c0e10),
        line: Color(0xff353c44),
        lineStrong: Color(0xff55606d),
        ink: Color(0xffdce3e8),
        muted: Color(0xff94a1ab),
        faint: Color(0xff606c75),
        accent: Color(0xff82c3b0),
        accentSoft: Color(0xff1f312d),
        secondary: Color(0xffd4b272),
        secondarySoft: Color(0xff2e291e),
        gold: Color(0xffd4b272),
        warning: Color(0xffd9a14a),
        danger: Color(0xffd96057),
        hpBar: Color(0xffd96057),
        mpBar: Color(0xff5a9fc7),
        spiritBar: Color(0xff9881c4),
        energyBar: Color(0xff6bb58e),
      ),
      MudTerminalTheme.clean => MudChromePalette(
        isDark: scheme.brightness == Brightness.dark,
        shell: scheme.surfaceContainerLow,
        toolbar: scheme.surfaceContainer,
        terminal: scheme.surface,
        terminalHeader: scheme.surfaceContainerHigh,
        panel: scheme.surface,
        panelHeader: scheme.surfaceContainerLow,
        sunken: scheme.surfaceContainerHighest,
        line: scheme.outlineVariant,
        lineStrong: scheme.outline,
        ink: scheme.onSurface,
        muted: scheme.onSurfaceVariant,
        faint: scheme.outline,
        accent: scheme.primary,
        accentSoft: scheme.primaryContainer,
        secondary: scheme.secondary,
        secondarySoft: scheme.secondaryContainer,
        gold: scheme.tertiary,
        warning: const Color(0xffb8792e),
        danger: scheme.error,
        hpBar: const Color(0xffc04038),
        mpBar: scheme.primary,
        spiritBar: scheme.tertiary,
        energyBar: scheme.secondary,
      ),
    };
  }
}

typedef _MudChromePalette = MudChromePalette;

/// Subtle ink-wash mountain silhouette rendered behind story/panel bottoms
/// without reducing text contrast (opacity capped <= 0.12).
class _InkMountainBackdrop extends StatelessWidget {
  const _InkMountainBackdrop({
    required this.palette,
    required this.opacity,
    required this.style,
    required this.child,
  });

  final MudChromePalette palette;
  final double opacity;
  final String style;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (style == 'none' || opacity <= 0.005) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: _InkMountainPainter(
              color: palette.isDark ? palette.gold : palette.muted,
              opacity: opacity.clamp(0.0, 0.14),
              style: style,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _InkMountainPainter extends CustomPainter {
  const _InkMountainPainter({
    required this.color,
    required this.opacity,
    required this.style,
  });

  final Color color;
  final double opacity;
  final String style;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    if (style == 'grid') {
      final paint = Paint()
        ..color = color.withValues(alpha: opacity * 0.45)
        ..strokeWidth = 0.6;
      const step = 28.0;
      for (var x = step; x < size.width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      }
      for (var y = step; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      }
      return;
    }

    final backPaint = Paint()
      ..color = color.withValues(alpha: opacity * 0.55)
      ..style = PaintingStyle.fill;
    final frontPaint = Paint()
      ..color = color.withValues(alpha: opacity * 0.85)
      ..style = PaintingStyle.fill;

    final h = size.height;
    final w = size.width;
    final back = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.84)
      ..quadraticBezierTo(w * 0.18, h * 0.72, w * 0.36, h * 0.82)
      ..quadraticBezierTo(w * 0.58, h * 0.90, w * 0.78, h * 0.74)
      ..quadraticBezierTo(w * 0.90, h * 0.68, w, h * 0.78)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(back, backPaint);

    final front = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.92)
      ..quadraticBezierTo(w * 0.26, h * 0.81, w * 0.52, h * 0.91)
      ..quadraticBezierTo(w * 0.76, h * 0.97, w, h * 0.86)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(front, frontPaint);
  }

  @override
  bool shouldRepaint(covariant _InkMountainPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.opacity != opacity ||
      oldDelegate.style != style;
}
