// [INPUT]: CultivationController、CultivationSector、动态立绘组件与主题色彩。
// [OUTPUT]: 青锋双翼（对称悬浮飞剑阵）、墨竹折扇（半开宣纸扇面与玉坠）及扇面极坐标碰撞引擎。
// [POS]: 修行面板多形态外观组件，复用同一套交互、姿态、循环与配置协议。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'cultivation_models.dart';
import 'cultivation_stage.dart';
import 'cultivation_wheel.dart';
import 'jianghu_ui.dart';

const _goldBright = Color(0xfff5dfa4);
const _cinnabar = Color(0xffc94d41);
const _celadon = Color(0xff54a490);
const _celadonLight = Color(0xff8ee6cf);

/// 半开折扇的极坐标命中判定：中心玉坠、中环竹骨（「设」/「启·停」）与外环扇面。
CultivationHit? fanHitTest(Offset local, Size size, int count) {
  if (size.width <= 0 || size.height <= 0 || count <= 0) return null;
  final pivot = Offset(size.width / 2, size.height * 0.84);
  final radius = math.min(size.width * 0.48, size.height * 0.78);
  final delta = local - pivot;
  final r = delta.distance;
  if (r <= radius * 0.34) {
    return (kind: CultivationHitKind.center, index: -1);
  }
  if (r > radius * 0.98) return null;

  const totalSweep = math.pi * 0.82;
  const origin = -math.pi / 2 - totalSweep / 2;
  final angle = math.atan2(delta.dy, delta.dx);
  if (angle < origin || angle > origin + totalSweep) return null;

  final step = totalSweep / count;
  final offsetAngle = angle - origin;
  final index = (offsetAngle / step).floor().clamp(0, count - 1);
  if (r < radius * 0.54) {
    final inLeaf = (offsetAngle - index * step) / step;
    return (
      kind: inLeaf < 0.5
          ? CultivationHitKind.setting
          : CultivationHitKind.toggle,
      index: index,
    );
  }
  return (kind: CultivationHitKind.outer, index: index);
}

// =============================================================================
// 形态一：青锋双翼 · 对称悬浮飞剑阵
// =============================================================================
class CultivationSwordArrayWidget extends StatelessWidget {
  const CultivationSwordArrayWidget({
    super.key,
    required this.controller,
    required this.reducedMotion,
    required this.animate,
    required this.onEditSector,
    required this.onToggleSector,
    this.onTapCenter,
  });

  final CultivationController controller;
  final bool reducedMotion;
  final bool animate;
  final ValueChanged<int> onEditSector;
  final ValueChanged<int> onToggleSector;
  final VoidCallback? onTapCenter;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final sectors = controller.config.activeSectors;
        final n = sectors.length;
        final leftCount = n ~/ 2;
        final rightCount = n - leftCount;
        final identity = controller.identity;
        final pose = controller.effectivePose;
        final runningAny =
            controller.runningIndex != null || controller.combatOverrideActive;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final gold = Jianghu.gold(context);
        final ink = Jianghu.ink(context);
        final themeFont = DefaultTextStyle.of(context).style.fontFamily;
        final calligraphyFont = themeFont ?? 'MaShanZheng';
        final slotWidth = n >= 7 ? 42.0 : 48.0;
        final portraitDiameter = n >= 7 ? 104.0 : 114.0;
        final arrayWidth = n >= 7 ? 566.0 : 520.0;

        double wingAngle(int pos, int wingTotal, bool isLeft) {
          if (wingTotal <= 1) return isLeft ? -0.10 : 0.10;
          final t = wingTotal == 1 ? 0.0 : pos / (wingTotal - 1);
          final maxRad = n >= 7 ? 0.23 : 0.20;
          const minRad = 0.04;
          return isLeft
              ? -(minRad + (maxRad - minRad) * (1 - t))
              : (minRad + (maxRad - minRad) * t);
        }

        double wingDrop(int pos, int wingTotal, bool isLeft, bool active) {
          if (active) return -16.0;
          final distFromCenter = isLeft ? (wingTotal - 1 - pos) : pos;
          return distFromCenter * 7.0;
        }

        Widget swordAt(int index, int pos, int wingTotal, bool isLeft) {
          final sector = sectors[index];
          final active = controller.runningIndex == index;
          final selected = controller.selectedIndex == index;
          return _InteractiveFlyingSword(
            key: ValueKey('cultivation-slot-$index'),
            editKey: ValueKey('cultivation-edit-$index'),
            sector: sector,
            width: slotWidth,
            angle: wingAngle(pos, wingTotal, isLeft),
            liftDy: wingDrop(pos, wingTotal, isLeft, active),
            active: active,
            selected: selected,
            loopProgress: active ? controller.loopProgress : 0,
            dark: dark,
            gold: gold,
            ink: ink,
            fontFamily: calligraphyFont,
            onTapBlade: () => onToggleSector(index),
            onEdit: () {
              controller.selectSector(index);
              onEditSector(index);
            },
          );
        }

        return SizedBox(
          width: arrayWidth,
          height: 294,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Positioned(
                bottom: 18,
                child: CustomPaint(
                  size: Size(arrayWidth * 0.94, 110),
                  painter: _SwordFormationMistPainter(gold: gold),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var pos = 0; pos < leftCount; pos++)
                    swordAt(pos, pos, leftCount, true),
                  const SizedBox(width: 8),
                  _swordCenterMedallion(
                    context: context,
                    diameter: portraitDiameter,
                    identity: identity,
                    pose: pose,
                    active: runningAny,
                    gold: gold,
                  ),
                  const SizedBox(width: 8),
                  for (var pos = 0; pos < rightCount; pos++)
                    swordAt(leftCount + pos, pos, rightCount, false),
                ],
              ),
              Positioned(
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color:
                        (dark
                                ? const Color(0xff0f171b)
                                : Jianghu.raised(context))
                            .withValues(alpha: .92),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: gold.withValues(alpha: .70)),
                    boxShadow: [
                      BoxShadow(
                        color: gold.withValues(alpha: .16),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Text(
                        '${identity.sect.name.replaceFirst('派', '')} · ${pose.verb}',
                        style: TextStyle(
                          fontFamily: calligraphyFont,
                          fontFamilyFallback: const [
                            'MaShanZheng',
                            ...Jianghu.serif,
                            ...Jianghu.reading,
                          ],
                          fontSize: 14.5,
                          color: dark ? _goldBright : gold,
                          letterSpacing: 1.4,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: _cinnabar,
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: const Text(
                          '剑',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _swordCenterMedallion({
    required BuildContext context,
    required double diameter,
    required ({String gender, SectProfile sect}) identity,
    required CultivationPose pose,
    required bool active,
    required Color gold,
  }) => InkWell(
    key: const ValueKey('cultivation-center-stage'),
    borderRadius: BorderRadius.circular(diameter),
    onTap: onTapCenter,
    child: Tooltip(
      message: controller.runningIndex != null ? '点击停止当前修行' : '切换形象与盘面设定',
      child: SizedBox(
        width: diameter + 34,
        height: diameter + 48,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (controller.config.showVitalArcs)
              CustomPaint(
                size: Size(diameter + 34, diameter + 48),
                painter: _CrescentVitalPainter(
                  hpRatio: controller.hpRatio ?? 0.9,
                  mpRatio: controller.mpRatio ?? 0.8,
                  gold: gold,
                ),
              ),
            Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: gold.withValues(alpha: .82),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (controller.effectiveAccentColor ?? _celadon)
                        .withValues(alpha: .28),
                    blurRadius: 16,
                  ),
                ],
              ),
              child: CultivationPortraitStage(
                sect: identity.sect,
                gender: identity.gender,
                pose: pose,
                size: diameter - 4,
                reducedMotion: reducedMotion,
                animate: animate && active,
                hpRatio: controller.hpRatio,
                mpRatio: controller.mpRatio,
                showVitalArcs: false,
                customFilePath: controller.config.customPoseFiles[pose.name],
                accentColor: controller.effectiveAccentColor,
                running: active,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _InteractiveFlyingSword extends StatefulWidget {
  const _InteractiveFlyingSword({
    super.key,
    required this.editKey,
    required this.sector,
    required this.width,
    required this.angle,
    required this.liftDy,
    required this.active,
    required this.selected,
    required this.loopProgress,
    required this.dark,
    required this.gold,
    required this.ink,
    required this.fontFamily,
    required this.onTapBlade,
    required this.onEdit,
  });

  final Key editKey;
  final CultivationSector sector;
  final double width;
  final double angle;
  final double liftDy;
  final bool active;
  final bool selected;
  final double loopProgress;
  final bool dark;
  final Color gold;
  final Color ink;
  final String fontFamily;
  final VoidCallback onTapBlade;
  final VoidCallback onEdit;

  @override
  State<_InteractiveFlyingSword> createState() =>
      _InteractiveFlyingSwordState();
}

class _InteractiveFlyingSwordState extends State<_InteractiveFlyingSword> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.sector;
    final active = widget.active;
    final accent = s.accentColor ?? (active ? _goldBright : widget.gold);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      transform: Matrix4.translationValues(0, widget.liftDy, 0),
      child: Transform.rotate(
        angle: widget.angle,
        child: SizedBox(
          width: widget.width,
          height: 220,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hover = true),
                onExit: (_) => setState(() => _hover = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTapBlade,
                  onSecondaryTap: widget.onEdit,
                  onLongPress: widget.onEdit,
                  child: Tooltip(
                    message:
                        '${s.label} · ${s.pose.label}（点击${active ? "停功" : "启动"} / 右键或点「设」配置）',
                    child: SizedBox(
                      width: widget.width,
                      height: 192,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: Size(widget.width, 192),
                            painter: _JadeSwordPainter(
                              active: active,
                              selected: widget.selected,
                              hovered: _hover,
                              loopProgress: widget.loopProgress,
                              dark: widget.dark,
                              gold: widget.gold,
                              accent: accent,
                            ),
                          ),
                          Positioned(
                            top: 40,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final ch in s.label.characters)
                                  Text(
                                    ch,
                                    style: TextStyle(
                                      fontFamily: widget.fontFamily,
                                      fontFamilyFallback: const [
                                        'MaShanZheng',
                                        ...Jianghu.serif,
                                        ...Jianghu.reading,
                                      ],
                                      fontSize: active
                                          ? 16
                                          : (s.label.characters.length > 1
                                                ? 13.5
                                                : 16),
                                      height: 1.12,
                                      fontWeight: FontWeight.w700,
                                      color: active
                                          ? _goldBright
                                          : (widget.dark
                                                ? widget.ink
                                                : widget.gold),
                                      shadows: [
                                        Shadow(
                                          color: Colors.black.withValues(
                                            alpha: .85,
                                          ),
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (active)
                            Positioned(
                              right: -2,
                              top: 24,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: _cinnabar,
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(
                                    color: _goldBright.withValues(alpha: .85),
                                    width: 0.6,
                                  ),
                                ),
                                child: const Text(
                                  '停',
                                  style: TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // 独立「设」按钮：挂在剑穗下方且居中命中，便于一键配置
              Positioned(
                bottom: 0,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: widget.editKey,
                    borderRadius: BorderRadius.circular(9),
                    onTap: widget.onEdit,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xff0f171b).withValues(alpha: .94),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: (active || _hover ? _goldBright : widget.gold)
                              .withValues(alpha: .72),
                          width: 0.75,
                        ),
                      ),
                      child: Text(
                        '设',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: active ? _goldBright : widget.gold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JadeSwordPainter extends CustomPainter {
  _JadeSwordPainter({
    required this.active,
    required this.selected,
    required this.hovered,
    required this.loopProgress,
    required this.dark,
    required this.gold,
    required this.accent,
  });

  final bool active;
  final bool selected;
  final bool hovered;
  final double loopProgress;
  final bool dark;
  final Color gold;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    if (active || hovered) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(cx, 78), width: 32, height: 136),
        Paint()
          ..color = (active ? _celadon : gold).withValues(
            alpha: active ? .30 : .16,
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }

    final blade = Path()
      ..moveTo(cx, 8)
      ..lineTo(cx + 11.5, 25)
      ..lineTo(cx + 10, 124)
      ..lineTo(cx - 10, 124)
      ..lineTo(cx - 11.5, 25)
      ..close();

    canvas.drawPath(
      blade,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: active
              ? const [Color(0xff498c7c), Color(0xff1e4542), Color(0xff14262b)]
              : selected || hovered
              ? const [Color(0xff335659), Color(0xff1b2e33), Color(0xff121d21)]
              : const [Color(0xff273f43), Color(0xff16262b), Color(0xff0f181c)],
        ).createShader(Rect.fromLTWH(cx - 12, 8, 24, 118)),
    );

    canvas.drawLine(
      Offset(cx, 13),
      Offset(cx, 122),
      Paint()
        ..color = (active ? accent : _celadon).withValues(alpha: .42)
        ..strokeWidth = 1.0,
    );

    if (active && loopProgress > 0) {
      final topY = 122 - 108 * loopProgress.clamp(0.0, 1.0);
      canvas.drawLine(
        Offset(cx, 122),
        Offset(cx, topY),
        Paint()
          ..color = _goldBright
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.drawPath(
      blade,
      Paint()
        ..color = (active ? _goldBright : gold).withValues(
          alpha: active ? .95 : (hovered ? .86 : .64),
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = active ? 1.35 : 0.95,
    );

    final guard = Path()
      ..moveTo(cx - 16, 122)
      ..quadraticBezierTo(cx - 8, 129, cx, 126)
      ..quadraticBezierTo(cx + 8, 129, cx + 16, 122)
      ..lineTo(cx + 10, 130)
      ..lineTo(cx, 133)
      ..lineTo(cx - 10, 130)
      ..close();
    canvas.drawPath(guard, Paint()..color = active ? _goldBright : gold);
    canvas.drawCircle(
      Offset(cx, 128),
      2.4,
      Paint()..color = active ? _cinnabar : _celadon,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, 143), width: 6, height: 19),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xff1e2d32),
    );
    canvas.drawCircle(
      Offset(cx, 155),
      4.0,
      Paint()..color = active ? _goldBright : gold,
    );
    final tassel = Path()
      ..moveTo(cx, 159)
      ..quadraticBezierTo(cx - 3.5, 169, cx - 2, 179)
      ..moveTo(cx, 159)
      ..quadraticBezierTo(cx + 3, 170, cx + 2, 180);
    canvas.drawPath(
      tassel,
      Paint()
        ..color = (active ? _celadonLight : _celadon).withValues(alpha: .72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant _JadeSwordPainter oldDelegate) =>
      oldDelegate.active != active ||
      oldDelegate.selected != selected ||
      oldDelegate.hovered != hovered ||
      oldDelegate.loopProgress != loopProgress;
}

class _SwordFormationMistPainter extends CustomPainter {
  _SwordFormationMistPainter({required this.gold});

  final Color gold;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height * 0.42),
        width: size.width * 0.92,
        height: size.height * 0.80,
      ),
      0.16,
      math.pi - 0.32,
      false,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            gold.withValues(alpha: .32),
            _celadon.withValues(alpha: .40),
            gold.withValues(alpha: .32),
            Colors.transparent,
          ],
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CrescentVitalPainter extends CustomPainter {
  _CrescentVitalPainter({
    required this.hpRatio,
    required this.mpRatio,
    required this.gold,
  });

  final double hpRatio;
  final double mpRatio;
  final Color gold;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.43;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      math.pi * 0.56,
      math.pi * 0.38 * hpRatio.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = _cinnabar
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.2,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      math.pi * 0.44,
      -math.pi * 0.38 * mpRatio.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = _celadonLight
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.2,
    );
    canvas.drawCircle(
      center,
      radius + 4,
      Paint()
        ..color = gold.withValues(alpha: .26)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant _CrescentVitalPainter oldDelegate) =>
      oldDelegate.hpRatio != hpRatio || oldDelegate.mpRatio != mpRatio;
}

// =============================================================================
// 形态二：墨竹折扇 · 半开宣纸扇面与人物玉坠
// =============================================================================
class CultivationFanWidget extends StatefulWidget {
  const CultivationFanWidget({
    super.key,
    required this.controller,
    required this.width,
    required this.reducedMotion,
    required this.animate,
    required this.onEditSector,
    required this.onToggleSector,
    this.onTapCenter,
  });

  final CultivationController controller;
  final double width;
  final bool reducedMotion;
  final bool animate;
  final ValueChanged<int> onEditSector;
  final ValueChanged<int> onToggleSector;
  final VoidCallback? onTapCenter;

  @override
  State<CultivationFanWidget> createState() => _CultivationFanWidgetState();
}

class _CultivationFanWidgetState extends State<CultivationFanWidget>
    with SingleTickerProviderStateMixin {
  CultivationHit? _hoverHit;
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  bool get _shouldAnimate => !widget.reducedMotion && widget.animate;

  @override
  void initState() {
    super.initState();
    if (_shouldAnimate) {
      _ambient.repeat();
    } else {
      _ambient.value = 0.25;
    }
  }

  @override
  void didUpdateWidget(covariant CultivationFanWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final was = !oldWidget.reducedMotion && oldWidget.animate;
    if (was != _shouldAnimate) {
      if (_shouldAnimate) {
        _ambient.repeat();
      } else {
        _ambient.stop();
        _ambient.value = 0.25;
      }
    }
  }

  @override
  void dispose() {
    _ambient.dispose();
    super.dispose();
  }

  void _handleTap(Offset local, Size box) {
    final hit = fanHitTest(
      local,
      box,
      widget.controller.config.activeSectors.length,
    );
    if (hit == null) return;
    switch (hit.kind) {
      case CultivationHitKind.center:
        widget.onTapCenter?.call();
      case CultivationHitKind.setting:
        widget.controller.selectSector(hit.index);
        widget.onEditSector(hit.index);
      case CultivationHitKind.toggle:
        widget.onToggleSector(hit.index);
      case CultivationHitKind.outer:
        if (widget.controller.config.tapOuterToggles) {
          widget.onToggleSector(hit.index);
        } else {
          widget.controller.selectSector(hit.index);
        }
    }
  }

  void _handleSecondary(Offset local, Size box) {
    final hit = fanHitTest(
      local,
      box,
      widget.controller.config.activeSectors.length,
    );
    if (hit != null && hit.index >= 0) {
      widget.controller.selectSector(hit.index);
      widget.onEditSector(hit.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width.clamp(280.0, 412.0);
    final h = w * 0.72;
    final canvasSize = Size(w, h);
    final ctrl = widget.controller;
    final identity = ctrl.identity;
    final pose = ctrl.effectivePose;
    final active = ctrl.runningIndex != null || ctrl.combatOverrideActive;
    final pendantSize = w * 0.24;

    return SizedBox(
      width: w,
      height: h + 18,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          MouseRegion(
            cursor: _hoverHit == null
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            onHover: (e) {
              final hit = fanHitTest(
                e.localPosition,
                canvasSize,
                ctrl.config.activeSectors.length,
              );
              if (hit != _hoverHit) setState(() => _hoverHit = hit);
            },
            onExit: (_) {
              if (_hoverHit != null) setState(() => _hoverHit = null);
            },
            child: GestureDetector(
              key: const ValueKey('cultivation-fan-surface'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _handleTap(d.localPosition, canvasSize),
              onSecondaryTapUp: (d) =>
                  _handleSecondary(d.localPosition, canvasSize),
              onLongPressStart: (d) =>
                  _handleSecondary(d.localPosition, canvasSize),
              child: AnimatedBuilder(
                animation: Listenable.merge([ctrl, _ambient]),
                builder: (context, _) => CustomPaint(
                  size: canvasSize,
                  painter: _BambooFanPainter(
                    sectors: ctrl.config.activeSectors,
                    selectedIndex: ctrl.selectedIndex,
                    runningIndex: ctrl.runningIndex,
                    hoverHit: _hoverHit,
                    loopProgress: ctrl.loopProgress,
                    ambient: _ambient.value,
                    dark: Theme.of(context).brightness == Brightness.dark,
                    raised: Jianghu.raised(context),
                    well: Jianghu.well(context),
                    ink: Jianghu.ink(context),
                    gold: Jianghu.gold(context),
                    fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                    calligraphyFont:
                        DefaultTextStyle.of(context).style.fontFamily ??
                        'MaShanZheng',
                  ),
                ),
              ),
            ),
          ),
          // 扇轴下方雕花玉坠人物舞台
          Positioned(
            left: w / 2 - pendantSize / 2,
            top: h * 0.84 - pendantSize * 0.56,
            child: InkWell(
              key: const ValueKey('cultivation-center-stage'),
              borderRadius: BorderRadius.circular(pendantSize),
              onTap: widget.onTapCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  Container(
                    width: pendantSize,
                    height: pendantSize,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xff0f171b),
                      border: Border.all(
                        color: Jianghu.gold(context).withValues(alpha: .88),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (ctrl.effectiveAccentColor ?? _celadon)
                              .withValues(alpha: .32),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                    child: CultivationPortraitStage(
                      sect: identity.sect,
                      gender: identity.gender,
                      pose: pose,
                      size: pendantSize - 6,
                      reducedMotion: widget.reducedMotion,
                      animate: widget.animate && active,
                      hpRatio: ctrl.hpRatio,
                      mpRatio: ctrl.mpRatio,
                      showVitalArcs: ctrl.config.showVitalArcs,
                      customFilePath: ctrl.config.customPoseFiles[pose.name],
                      accentColor: ctrl.effectiveAccentColor,
                      running: active,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xff0f171b).withValues(alpha: .92),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Jianghu.gold(context).withValues(alpha: .68),
                        width: 0.75,
                      ),
                    ),
                    child: Text(
                      '${identity.sect.name.replaceFirst('派', '')} · ${pose.verb}',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: Jianghu.gold(context),
                      ),
                    ),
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

class _BambooFanPainter extends CustomPainter {
  _BambooFanPainter({
    required this.sectors,
    required this.selectedIndex,
    required this.runningIndex,
    required this.hoverHit,
    required this.loopProgress,
    required this.ambient,
    required this.dark,
    required this.raised,
    required this.well,
    required this.ink,
    required this.gold,
    required this.fontFamily,
    required this.calligraphyFont,
  });

  final List<CultivationSector> sectors;
  final int selectedIndex;
  final int? runningIndex;
  final CultivationHit? hoverHit;
  final double loopProgress;
  final double ambient;
  final bool dark;
  final Color raised;
  final Color well;
  final Color ink;
  final Color gold;
  final String? fontFamily;
  final String calligraphyFont;

  @override
  void paint(Canvas canvas, Size size) {
    final n = sectors.length;
    if (n == 0) return;
    final pivot = Offset(size.width / 2, size.height * 0.84);
    final R = math.min(size.width * 0.48, size.height * 0.78);
    final rInner = R * 0.34;
    final rMid = R * 0.54;
    final rOuter = R * 0.96;
    const totalSweep = math.pi * 0.82;
    const origin = -math.pi / 2 - totalSweep / 2;
    final step = totalSweep / n;
    final halfStep = step / 2;

    // 1. 扇背柔光底影与竹丝背景纹
    final fullFan = _annulusSector(pivot, rInner, rOuter, origin, totalSweep);
    canvas.drawPath(
      fullFan,
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? .45 : .18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );

    // 2. 逐片扇骨画布
    for (var i = 0; i < n; i++) {
      final start = origin + i * step;
      final sector = sectors[i];
      final active = runningIndex == i;
      final selected = selectedIndex == i;
      final hovered =
          hoverHit?.kind == CultivationHitKind.outer && hoverHit?.index == i;
      final accent = sector.accentColor ?? gold;

      final leafPath = _annulusSector(pivot, rMid, rOuter, start, step);
      canvas.drawPath(
        leafPath,
        Paint()
          ..shader = RadialGradient(
            center: Alignment.bottomCenter,
            radius: 1.0,
            colors: active || selected
                ? [
                    Color.alphaBlend(
                      accent.withValues(alpha: active ? .44 : .24),
                      raised,
                    ),
                    Color.alphaBlend(
                      accent.withValues(alpha: active ? .18 : .08),
                      well,
                    ),
                  ]
                : [
                    hovered
                        ? Color.alphaBlend(
                            accent.withValues(alpha: .12),
                            raised,
                          )
                        : raised,
                    well,
                  ],
          ).createShader(Rect.fromCircle(center: pivot, radius: rOuter)),
      );

      // 淡墨竹叶斜扫丝影
      if (i.isEven) {
        final mid = start + step * 0.6;
        canvas.drawLine(
          pivot + Offset(math.cos(mid), math.sin(mid)) * (rMid + 6),
          pivot +
              Offset(math.cos(mid - 0.08), math.sin(mid - 0.08)) * (rOuter - 8),
          Paint()
            ..color = _celadon.withValues(alpha: .16)
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round,
        );
      }

      if (active &&
          sector.mode == CultivationRunMode.loop &&
          loopProgress > 0) {
        canvas.drawArc(
          Rect.fromCircle(center: pivot, radius: rOuter - 2),
          start,
          step * loopProgress.clamp(0.0, 1.0),
          false,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.8,
        );
      }

      // 中环「设」/「启·停」
      final hoverSet =
          hoverHit?.kind == CultivationHitKind.setting && hoverHit?.index == i;
      final hoverToggle =
          hoverHit?.kind == CultivationHitKind.toggle && hoverHit?.index == i;
      canvas.drawPath(
        _annulusSector(pivot, rInner, rMid, start, halfStep),
        Paint()
          ..color = hoverSet
              ? Color.alphaBlend(gold.withValues(alpha: .28), well)
              : Color.alphaBlend(gold.withValues(alpha: .07), well),
      );
      canvas.drawPath(
        _annulusSector(pivot, rInner, rMid, start + halfStep, halfStep),
        Paint()
          ..color = active
              ? Color.alphaBlend(_cinnabar.withValues(alpha: .40), well)
              : hoverToggle || selected
              ? Color.alphaBlend(accent.withValues(alpha: .24), well)
              : Color.alphaBlend(gold.withValues(alpha: .09), well),
      );

      // 乌木镀金扇骨线
      canvas.drawLine(
        pivot + Offset(math.cos(start), math.sin(start)) * rInner,
        pivot + Offset(math.cos(start), math.sin(start)) * rOuter,
        Paint()
          ..color = gold.withValues(alpha: .58)
          ..strokeWidth = 1.15,
      );
      canvas.drawLine(
        pivot +
            Offset(math.cos(start + halfStep), math.sin(start + halfStep)) *
                rInner,
        pivot +
            Offset(math.cos(start + halfStep), math.sin(start + halfStep)) *
                rMid,
        Paint()
          ..color = gold.withValues(alpha: .28)
          ..strokeWidth = 0.75,
      );

      // 扇面书法主字
      final labelScale = (R / 185.0).clamp(0.75, 1.1);
      final leafDensity = n >= 8 ? 0.76 : (n >= 6 ? 0.88 : 1.0);
      _drawVerticalRadial(
        canvas,
        pivot,
        (rMid + rOuter) * 0.50,
        start + halfStep,
        sector.label,
        TextStyle(
          fontFamily: calligraphyFont,
          fontFamilyFallback: const [
            'MaShanZheng',
            ...Jianghu.serif,
            ...Jianghu.reading,
          ],
          fontSize: (18 * labelScale * leafDensity).clamp(11.0, 19.0),
          height: 1.05,
          fontWeight: FontWeight.w700,
          color: active || selected ? (dark ? _goldBright : accent) : ink,
        ),
      );

      final ctrlFont = (9.5 * labelScale * leafDensity).clamp(6.8, 10.0);
      _drawSingle(
        canvas,
        pivot,
        (rInner + rMid) * 0.50,
        start + halfStep * 0.5,
        '设',
        TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: Jianghu.reading,
          fontSize: ctrlFont,
          fontWeight: FontWeight.w600,
          color: hoverSet ? gold : ink.withValues(alpha: .78),
        ),
      );
      _drawSingle(
        canvas,
        pivot,
        (rInner + rMid) * 0.50,
        start + halfStep * 1.5,
        active ? '停' : '启',
        TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: Jianghu.reading,
          fontSize: ctrlFont,
          fontWeight: FontWeight.w700,
          color: active
              ? (dark ? const Color(0xffffd2ca) : _cinnabar)
              : (selected || hoverToggle ? accent : ink.withValues(alpha: .88)),
        ),
      );

      // 激活扇叶点缀星点
      if (active) {
        final mid = start + halfStep;
        for (var p = 0; p < 4; p++) {
          final frac = (ambient + p * 0.25) % 1.0;
          final a = mid + (p - 1.5) * 0.08;
          final d = rOuter - 4 + frac * (R * 0.06);
          canvas.drawCircle(
            pivot + Offset(math.cos(a), math.sin(a)) * d,
            1.4 * (1 - frac) + 0.5,
            Paint()..color = accent.withValues(alpha: (1 - frac) * 0.8),
          );
        }
      }
    }

    // 3. 左右收边大扇骨 + 外圈金箔边弧
    for (final edgeAngle in [origin, origin + totalSweep]) {
      canvas.drawLine(
        pivot + Offset(math.cos(edgeAngle), math.sin(edgeAngle)) * rInner,
        pivot + Offset(math.cos(edgeAngle), math.sin(edgeAngle)) * rOuter,
        Paint()
          ..color = gold.withValues(alpha: .88)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }
    for (final (radius, width, alpha) in [
      (rOuter, 1.5, 0.78),
      (rMid, 1.1, 0.56),
      (rInner, 1.2, 0.68),
    ]) {
      canvas.drawArc(
        Rect.fromCircle(center: pivot, radius: radius),
        origin,
        totalSweep,
        false,
        Paint()
          ..color = gold.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
    }
  }

  Path _annulusSector(
    Offset center,
    double innerR,
    double outerR,
    double startAngle,
    double sweepAngle,
  ) => Path()
    ..arcTo(
      Rect.fromCircle(center: center, radius: outerR),
      startAngle,
      sweepAngle,
      false,
    )
    ..arcTo(
      Rect.fromCircle(center: center, radius: innerR),
      startAngle + sweepAngle,
      -sweepAngle,
      false,
    )
    ..close();

  void _drawVerticalRadial(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
    String text,
    TextStyle style,
  ) {
    final chars = text.characters.toList();
    final rendered = chars.length > 1 ? chars.take(2).join('\n') : text;
    final tp = TextPainter(
      text: TextSpan(text: rendered, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    final pos = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(angle + math.pi / 2);
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
    tp.dispose();
  }

  void _drawSingle(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
    String text,
    TextStyle style,
  ) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    final pos = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(covariant _BambooFanPainter oldDelegate) => true;
}
