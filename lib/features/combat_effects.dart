// [INPUT]: Flutter Canvas、CombatAtmosphere 与 CombatFlash 偏好。
// [OUTPUT]: 水墨、雷霆、刀光、落花、气劲、闪光和震动的确定性逐帧绘制。
// [POS]: features 的战斗演出绘制器；不读取网络、不发送指令、不拦截触摸。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../preferences/visual_preferences.dart';

class CombatEffectPainter extends CustomPainter {
  const CombatEffectPainter({
    required this.progress,
    required this.atmosphere,
    required this.seed,
    required this.flash,
    required this.flashEnabled,
    required this.shakeEnabled,
    required this.reducedMotion,
  });

  final double progress;
  final CombatAtmosphere atmosphere;
  final int seed;
  final CombatFlash flash;
  final bool flashEnabled;
  final bool shakeEnabled;
  final bool reducedMotion;

  static double noise(int value) {
    final result = math.sin(value * 127.1 + 31.7) * 43758.5453;
    return result - result.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.clamp(0.0, 1.0);
    if (t <= 0 || t >= 1) return;
    final fade = t < .16 ? t / .16 : math.pow(1 - t, 1.7).toDouble();
    final center = Offset(size.width * .57, size.height * .48);
    final shake = reducedMotion || !shakeEnabled
        ? 0.0
        : math.sin(t * 73) * 5 * (1 - t);
    canvas.save();
    canvas.translate(shake, shake * .4);
    final ink = const Color(0xff222e2b).withValues(alpha: fade * .58);
    final light = const Color(0xffffedb0).withValues(alpha: fade);
    switch (atmosphere) {
      case CombatAtmosphere.ink:
        for (var i = 0; i < 30; i++) {
          final angle = noise(i + seed * 31) * math.pi * 2;
          final distance = (18 + noise(i + 67) * 190) * t;
          final point =
              center + Offset(math.cos(angle), math.sin(angle)) * distance;
          canvas.drawOval(
            Rect.fromCenter(
              center: point,
              width: 4 + noise(i + 3) * 28 * (1 - t),
              height: 2 + noise(i + 11) * 13 * (1 - t),
            ),
            Paint()..color = ink,
          );
        }
        _brush(
          canvas,
          [
            center + Offset(-size.width * .46, size.height * .17),
            center + Offset(-size.width * .12, -size.height * .08),
            center + Offset(size.width * .4, -size.height * .25),
          ],
          19 * (1 - t) + 1,
          ink,
        );
      case CombatAtmosphere.thunder:
        for (var bolt = 0; bolt < 3; bolt++) {
          final path = Path();
          final start = Offset(size.width * (.3 + bolt * .18), -10);
          path.moveTo(start.dx, start.dy);
          for (var part = 1; part <= 9; part++) {
            path.lineTo(
              start.dx + (noise(seed * 97 + bolt * 19 + part) - .5) * 85,
              center.dy * part / 8,
            );
          }
          canvas.drawPath(
            path,
            Paint()
              ..color = const Color(0xff98bfff).withValues(alpha: fade * .38)
              ..strokeWidth = 7
              ..style = PaintingStyle.stroke
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
          );
          canvas.drawPath(
            path,
            Paint()
              ..color = light
              ..strokeWidth = 1.7
              ..style = PaintingStyle.stroke,
          );
        }
      case CombatAtmosphere.blade:
        for (var cut = 0; cut < 3; cut++) {
          final rect = Rect.fromCircle(center: center, radius: 145 + cut * 14);
          final paint = Paint()
            ..color = cut == 1 ? ink : light
            ..style = PaintingStyle.stroke
            ..strokeWidth = cut == 1 ? 12 * (1 - t) : 2
            ..strokeCap = StrokeCap.round;
          canvas.drawArc(rect, -2.5 + cut * .38 + t * .9, 2.4, false, paint);
        }
      case CombatAtmosphere.petals:
        for (var i = 0; i < 24; i++) {
          final x = noise(seed * 67 + i * 11) * size.width;
          final y =
              (noise(i + 21) * size.height + t * size.height * .65) %
              size.height;
          canvas.save();
          canvas.translate(x + math.sin(t * 5 + i) * 22, y);
          canvas.rotate(noise(i + 5) * 6 + t * 4);
          final petal = Path()
            ..moveTo(0, -6)
            ..quadraticBezierTo(9, -4, 7, 3)
            ..quadraticBezierTo(0, 9, -5, 2)
            ..quadraticBezierTo(-7, -3, 0, -6);
          canvas.drawPath(
            petal,
            Paint()
              ..color = Color.lerp(
                const Color(0xffc16e78),
                const Color(0xffffc0b6),
                noise(i + 2),
              )!.withValues(alpha: fade * .85),
          );
          canvas.restore();
        }
      case CombatAtmosphere.shockwave:
        for (var ring = 0; ring < 3; ring++) {
          final radius = (t * 260 + ring * 22).clamp(1, 350).toDouble();
          canvas.drawOval(
            Rect.fromCenter(
              center: center,
              width: radius * 2.3,
              height: radius * .7,
            ),
            Paint()
              ..color = const Color(0xffe1bc71)
                  .withValues(alpha: fade * (1 - ring * .22))
              ..style = PaintingStyle.stroke
              ..strokeWidth = 6 * (1 - t) + .6,
          );
        }
    }
    canvas.restore();
    if (flashEnabled && !reducedMotion && t < .28) {
      final color = switch (flash) {
        CombatFlash.gentle => const Color(0xffffd78e),
        CombatFlash.white => Colors.white,
        CombatFlash.crimson => const Color(0xffcf493e),
        CombatFlash.cyan =>
          t < .14 ? const Color(0xff7fd4e7) : const Color(0xffa88de0),
      };
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = color.withValues(alpha: (1 - t / .28) * .16),
      );
    }
  }

  void _brush(Canvas canvas, List<Offset> points, double width, Color color) {
    if (points.length < 2) return;
    for (var pass = 0; pass < 4; pass++) {
      final path = Path()..moveTo(points[0].dx, points[0].dy);
      for (var i = 1; i < points.length; i++) {
        final jitter = (noise(seed + i + pass * 79) - .5) * width;
        path.lineTo(points[i].dx, points[i].dy + jitter);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: color.a * (pass == 0 ? .8 : .2))
          ..style = PaintingStyle.stroke
          ..strokeWidth = pass == 0 ? width : 1
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(CombatEffectPainter oldDelegate) =>
      progress != oldDelegate.progress ||
      atmosphere != oldDelegate.atmosphere ||
      seed != oldDelegate.seed ||
      flash != oldDelegate.flash ||
      flashEnabled != oldDelegate.flashEnabled ||
      shakeEnabled != oldDelegate.shakeEnabled ||
      reducedMotion != oldDelegate.reducedMotion;
}
