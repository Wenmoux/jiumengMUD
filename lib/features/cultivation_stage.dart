// [INPUT]: SectProfile、性别、6大动作姿态、气血内力比与动画开关。
// [OUTPUT]: 中心圆镜 2.5D 动态立绘舞台，含门派旋转阵纹、姿态粒子、水墨切态与气血内力微环。
// [POS]: 修行罗盘与迷你小窗共用的立绘渲染引擎；不发送游戏指令、不直接写磁盘。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:io';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'cultivation_models.dart';
import 'jianghu_ui.dart';

class CultivationPortraitStage extends StatefulWidget {
  const CultivationPortraitStage({
    super.key,
    required this.sect,
    required this.gender,
    required this.pose,
    this.size = 132,
    this.reducedMotion = false,
    this.animate = true,
    this.hpRatio,
    this.mpRatio,
    this.showVitalArcs = true,
    this.customFilePath,
    this.accentColor,
    this.running = false,
  });

  final SectProfile sect;
  final String gender;
  final CultivationPose pose;
  final double size;
  final bool reducedMotion;
  final bool animate;
  final double? hpRatio;
  final double? mpRatio;
  final bool showVitalArcs;
  final String? customFilePath;
  final Color? accentColor;
  final bool running;

  @override
  State<CultivationPortraitStage> createState() =>
      _CultivationPortraitStageState();
}

class _CultivationPortraitStageState extends State<CultivationPortraitStage>
    with TickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  bool get _shouldAnimate => !widget.reducedMotion && widget.animate;

  @override
  void initState() {
    super.initState();
    if (_shouldAnimate) {
      _clock.repeat();
    } else {
      _clock.value = 0.25;
    }
  }

  @override
  void didUpdateWidget(covariant CultivationPortraitStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasAnimating = !oldWidget.reducedMotion && oldWidget.animate;
    if (wasAnimating != _shouldAnimate) {
      if (!_shouldAnimate) {
        _clock.stop();
        _clock.value = 0.25;
      } else {
        _clock.repeat();
      }
    }
    if (oldWidget.pose != widget.pose ||
        oldWidget.sect.id != widget.sect.id ||
        oldWidget.gender != widget.gender) {
      if (!widget.reducedMotion) {
        _ripple.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _ripple.dispose();
    super.dispose();
  }

  Widget _buildImage({required bool ghost}) {
    final custom = widget.customFilePath?.trim();
    Widget fallbackChain() => Image.asset(
      widget.sect.assetPath(widget.gender, widget.pose),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => Image.asset(
        SectProfile.common.assetPath(widget.gender, widget.pose),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) =>
            _VectorSectFallback(sect: widget.sect, pose: widget.pose),
      ),
    );
    Widget img =
        custom != null && custom.isNotEmpty && File(custom).existsSync()
        ? Image.file(
            File(custom),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => fallbackChain(),
          )
        : fallbackChain();
    if (ghost) {
      img = Opacity(opacity: .24, child: img);
    }
    return KeyedSubtree(
      key: ValueKey(
        '${widget.sect.id}:${widget.gender}:${widget.pose.assetFallback.name}:$custom:$ghost',
      ),
      child: img,
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final accent = widget.accentColor ?? widget.sect.secondaryColor;
    final primary = widget.sect.primaryColor;
    return SizedBox(
      width: size,
      height: size,
      child: RepaintBoundary(
        child: Stack(
          alignment: Alignment.center,
          children: [
            ClipOval(
              child: SizedBox(
                width: size,
                height: size,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_clock, _ripple]),
                  builder: (context, child) {
                    final t = _clock.value * math.pi * 2;
                    final dy = switch (widget.pose) {
                      CultivationPose.meditate => math.sin(t * 2) * 2.4,
                      CultivationPose.enlighten => math.sin(t * 1.5) * 2.8,
                      CultivationPose.combat => math.sin(t * 5) * 1.2,
                      CultivationPose.practice => math.sin(t * 4) * 1.5,
                      _ => math.sin(t * 2) * 0.9,
                    };
                    final scaleY = switch (widget.pose) {
                      CultivationPose.idle => 1.0 + math.sin(t * 2) * 0.014,
                      CultivationPose.rest => 1.0 + math.sin(t * 1.3) * 0.009,
                      CultivationPose.combat => 1.03 + math.sin(t * 5) * 0.018,
                      CultivationPose.practice =>
                        1.02 + math.sin(t * 4) * 0.015,
                      _ => 1.0 + math.sin(t * 2) * 0.01,
                    };
                    final ghostDx = widget.pose == CultivationPose.practice
                        ? math.sin(t * 5) * (size * 0.045)
                        : 0.0;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        // Layer 0: 深墨玉径向衬底
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              colors: [
                                Color.alphaBlend(
                                  primary.withValues(alpha: .16),
                                  const Color(0xff131c20),
                                ),
                                const Color(0xff0d1417),
                              ],
                            ),
                          ),
                        ),
                        // Layer 1: 门派旋转阵纹层
                        CustomPaint(
                          painter: _SectFormationPainter(
                            formation: widget.sect.formation,
                            progress: _clock.value,
                            primary: primary,
                            secondary: accent,
                            boost: widget.running ? 1.25 : 0.85,
                          ),
                        ),
                        // Layer 2: 2.5D 微动态立绘层（练功附带淡金残影）
                        if (widget.pose == CultivationPose.practice &&
                            !widget.reducedMotion)
                          Transform.translate(
                            offset: Offset(ghostDx, dy),
                            child: child,
                          ),
                        Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.identity()
                            ..translateByDouble(0.0, dy, 0.0, 1.0)
                            ..scaleByDouble(1.02, scaleY * 1.02, 1.0, 1.0),
                          child: AnimatedSwitcher(
                            duration: widget.reducedMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 300),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: child!,
                          ),
                        ),
                        // Layer 3: 四周渐隐融合蒙版，衔接金属圆框
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                stops: const [0.68, 0.92, 1.0],
                                colors: [
                                  Colors.transparent,
                                  const Color(0xff11191d)
                                      .withValues(alpha: .55),
                                  const Color(0xff11191d)
                                      .withValues(alpha: .94),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Layer 4 & 5: 动作专属粒子光效 + 切态水墨波纹
                        CustomPaint(
                          painter: _PoseEffectPainter(
                            pose: widget.pose,
                            progress: _clock.value,
                            ripple: _ripple.value,
                            primary: primary,
                            secondary: accent,
                            running: widget.running,
                          ),
                        ),
                      ],
                    );
                  },
                  child: _buildImage(ghost: false),
                ),
              ),
            ),
            // Layer 6: 双细金边框 + 气血/内力弧形微环
            IgnorePointer(
              child: CustomPaint(
                size: Size.square(size),
                painter: _StageBezelPainter(
                  gold: Jianghu.gold(context),
                  accent: accent,
                  hpRatio: widget.showVitalArcs ? widget.hpRatio : null,
                  mpRatio: widget.showVitalArcs ? widget.mpRatio : null,
                  running: widget.running,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VectorSectFallback extends StatelessWidget {
  const _VectorSectFallback({required this.sect, required this.pose});

  final SectProfile sect;
  final CultivationPose pose;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xff131c20),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            sect.name.characters.first,
            style: TextStyle(
              fontSize: 34,
              fontFamilyFallback: Jianghu.serif,
              color: sect.secondaryColor.withValues(alpha: .88),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            pose.label,
            style: TextStyle(
              fontSize: 11,
              color: sect.primaryColor.withValues(alpha: .85),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectFormationPainter extends CustomPainter {
  const _SectFormationPainter({
    required this.formation,
    required this.progress,
    required this.primary,
    required this.secondary,
    required this.boost,
  });

  final SectFormation formation;
  final double progress;
  final Color primary;
  final Color secondary;
  final double boost;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.44;
    final angle = progress * math.pi * 2;
    final line = Paint()
      ..color = primary.withValues(alpha: (0.15 * boost).clamp(0.08, 0.34))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final gold = Paint()
      ..color = secondary.withValues(alpha: (0.14 * boost).clamp(0.08, 0.32))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle * 0.5);

    switch (formation) {
      case SectFormation.taiji:
        canvas.drawCircle(Offset.zero, radius * 0.86, gold);
        canvas.drawCircle(Offset.zero, radius * 0.58, line);
        canvas.drawArc(
          Rect.fromCircle(
            center: Offset(0, -radius * 0.29),
            radius: radius * 0.29,
          ),
          -math.pi / 2,
          math.pi,
          false,
          gold,
        );
        canvas.drawArc(
          Rect.fromCircle(
            center: Offset(0, radius * 0.29),
            radius: radius * 0.29,
          ),
          math.pi / 2,
          math.pi,
          false,
          gold,
        );
      case SectFormation.lotus:
        canvas.drawCircle(Offset.zero, radius * 0.85, gold);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          final tip = Offset(math.cos(a), math.sin(a)) * (radius * 0.88);
          final left =
              Offset(math.cos(a - 0.22), math.sin(a - 0.22)) * (radius * 0.48);
          final right =
              Offset(math.cos(a + 0.22), math.sin(a + 0.22)) * (radius * 0.48);
          final path = Path()
            ..moveTo(left.dx, left.dy)
            ..quadraticBezierTo(tip.dx, tip.dy, right.dx, right.dy);
          canvas.drawPath(path, gold);
        }
      case SectFormation.peakSword:
      case SectFormation.starBoard:
        canvas.drawCircle(Offset.zero, radius * 0.88, line);
        final pts = formation == SectFormation.peakSword ? 5 : 6;
        final poly = Path();
        for (var i = 0; i <= pts; i++) {
          final a = i * math.pi * 2 / pts;
          final p = Offset(math.cos(a), math.sin(a)) * (radius * 0.78);
          if (i == 0) {
            poly.moveTo(p.dx, p.dy);
          } else {
            poly.lineTo(p.dx, p.dy);
          }
        }
        canvas.drawPath(poly, gold);
      case SectFormation.moonPlum:
        canvas.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: radius * 0.76),
          0.4,
          4.5,
          false,
          line..strokeWidth = 2.0,
        );
        canvas.drawCircle(Offset.zero, radius * 0.9, gold);
      case SectFormation.coinWind:
      case SectFormation.mechGear:
        final teeth = formation == SectFormation.mechGear ? 12 : 8;
        canvas.drawCircle(Offset.zero, radius * 0.86, gold);
        canvas.drawCircle(Offset.zero, radius * 0.64, line);
        for (var i = 0; i < teeth; i++) {
          final a = i * math.pi * 2 / teeth;
          canvas.drawLine(
            Offset(math.cos(a), math.sin(a)) * (radius * 0.64),
            Offset(math.cos(a), math.sin(a)) * (radius * 0.88),
            gold,
          );
        }
      case SectFormation.sacredFlame:
        canvas.drawCircle(Offset.zero, radius * 0.82, gold);
        for (var i = 0; i < 6; i++) {
          final a = i * math.pi / 3;
          final p = Offset(math.cos(a), math.sin(a)) * (radius * 0.56);
          canvas.drawCircle(p, radius * 0.28, line);
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SectFormationPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.formation != formation ||
      oldDelegate.boost != boost ||
      oldDelegate.primary != primary;
}

class _PoseEffectPainter extends CustomPainter {
  const _PoseEffectPainter({
    required this.pose,
    required this.progress,
    required this.ripple,
    required this.primary,
    required this.secondary,
    required this.running,
  });

  final CultivationPose pose;
  final double progress;
  final double ripple;
  final Color primary;
  final Color secondary;
  final bool running;

  static double _hash(int i) {
    final s = math.sin(i * 127.1 + 19.3) * 43758.5453;
    return s - s.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = Offset(w / 2, h / 2);
    final t = progress * math.pi * 2;

    switch (pose) {
      case CultivationPose.meditate:
        // 双掌灵珠脉动 + 上升鎏金灵尘
        final pulse = 0.65 + 0.35 * math.sin(t * 3);
        for (final side in const [-1.0, 1.0]) {
          final orb = Offset(c.dx + side * w * 0.25, c.dy + h * 0.08);
          canvas.drawCircle(
            orb,
            w * 0.068 * pulse,
            Paint()
              ..color = primary.withValues(alpha: 0.36)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
          );
          canvas.drawCircle(
            orb,
            w * 0.026,
            Paint()..color = secondary.withValues(alpha: 0.85),
          );
        }
        _risingMotes(canvas, size, 12, secondary.withValues(alpha: 0.72));
      case CultivationPose.rest:
        // 暖灯柔晕 + 袅袅茶烟
        final warm = 0.55 + 0.45 * math.sin(t * 2);
        canvas.drawCircle(
          Offset(w * 0.24, h * 0.58),
          w * 0.14,
          Paint()
            ..color = const Color(0xfff0aa4c).withValues(alpha: 0.16 * warm)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
        );
        for (var i = 0; i < 3; i++) {
          final baseX = w * (0.64 + i * 0.03);
          final steam = Path()..moveTo(baseX, h * 0.60);
          final phase = progress * 6.28 + i * 1.4;
          steam.cubicTo(
            baseX + math.sin(phase) * 5,
            h * 0.50,
            baseX - math.cos(phase) * 5,
            h * 0.40,
            baseX + math.sin(phase + 1) * 4,
            h * 0.30,
          );
          canvas.drawPath(
            steam,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.22)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2,
          );
        }
      case CultivationPose.combat:
        // 周期剑气弧与墨点飞白
        final sweep = (progress * 3) % 1.0;
        final alpha = sweep < 0.2 ? sweep / 0.2 : math.pow(1 - sweep, 1.5);
        final rect = Rect.fromCircle(center: c, radius: w * 0.38);
        canvas.drawArc(
          rect,
          -2.4 + sweep * 1.1,
          2.2,
          false,
          Paint()
            ..color = primary.withValues(alpha: 0.48 * alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.2 * (1 - sweep)
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawArc(
          rect.deflate(4),
          -2.2 + sweep * 1.1,
          1.9,
          false,
          Paint()
            ..color = secondary.withValues(alpha: 0.72 * alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round,
        );
      case CultivationPose.practice:
        // 武道金星斜飞 + 锋芒扫光
        _risingMotes(canvas, size, 14, secondary.withValues(alpha: 0.78));
      case CultivationPose.enlighten:
        // 篆点环绕 + 柔和灵光
        for (var i = 0; i < 8; i++) {
          final a = t + i * math.pi / 4;
          final p = c + Offset(math.cos(a), math.sin(a)) * (w * 0.36);
          canvas.drawCircle(
            p,
            2.1,
            Paint()..color = secondary.withValues(alpha: 0.65),
          );
        }
        _risingMotes(canvas, size, 10, primary.withValues(alpha: 0.65));
      case CultivationPose.idle:
        _risingMotes(
          canvas,
          size,
          running ? 8 : 5,
          secondary.withValues(alpha: 0.45),
        );
    }

    // 状态切换水墨晕散波纹
    if (ripple > 0.01 && ripple < 0.99) {
      final r = w * (0.18 + ripple * 0.30);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = secondary.withValues(alpha: (1 - ripple) * 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0 * (1 - ripple),
      );
    }
  }

  void _risingMotes(Canvas canvas, Size size, int count, Color color) {
    final paint = Paint()..color = color;
    for (var i = 0; i < count; i++) {
      final x =
          (0.16 + _hash(i + 7) * 0.68) * size.width +
          math.sin(progress * math.pi * 2 + i) * 4;
      final y =
          size.height * (0.90 - ((progress + _hash(i * 3 + 1)) % 1.0) * 0.78);
      final r = 1.0 + _hash(i + 19) * 1.4;
      canvas.drawCircle(Offset(x, y), r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PoseEffectPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.ripple != ripple ||
      oldDelegate.pose != pose ||
      oldDelegate.running != running;
}

class _StageBezelPainter extends CustomPainter {
  const _StageBezelPainter({
    required this.gold,
    required this.accent,
    required this.hpRatio,
    required this.mpRatio,
    required this.running,
  });

  final Color gold;
  final Color accent;
  final double? hpRatio;
  final double? mpRatio;
  final bool running;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outer = size.width / 2 - 1;
    final inner = outer - 3.5;

    canvas.drawCircle(
      center,
      outer,
      Paint()
        ..color = (running ? accent : gold).withValues(
          alpha: running ? .92 : .68,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
    canvas.drawCircle(
      center,
      inner,
      Paint()
        ..color = gold.withValues(alpha: .36)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    final arcRect = Rect.fromCircle(center: center, radius: outer - 1.8);
    if (hpRatio case final hp?) {
      final v = hp.clamp(0.0, 1.0);
      canvas.drawArc(
        arcRect,
        math.pi * 0.62,
        math.pi * 0.76 * v,
        false,
        Paint()
          ..color = const Color(0xffcc5e58)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }
    if (mpRatio case final mp?) {
      final v = mp.clamp(0.0, 1.0);
      canvas.drawArc(
        arcRect,
        math.pi * 0.38,
        -math.pi * 0.76 * v,
        false,
        Paint()
          ..color = const Color(0xff5b99c4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StageBezelPainter oldDelegate) =>
      oldDelegate.hpRatio != hpRatio ||
      oldDelegate.mpRatio != mpRatio ||
      oldDelegate.running != running ||
      oldDelegate.gold != gold;
}
