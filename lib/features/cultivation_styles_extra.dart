// [INPUT]: CultivationController、CultivationSector、动态立绘组件与主题色彩。
// [OUTPUT]: 竹影剑碑、山水玉屏、丹鼎星宿与青玉剑匣 4 套扩展古风交互面板组件。
// [POS]: 修行面板扩展外观形态，与飞剑阵/折扇/罗盘共用同一套交互、姿态、循环与设令协议。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'cultivation_models.dart';
import 'cultivation_stage.dart';
import 'cultivation_wheel.dart';
import 'jianghu_ui.dart';

const _gold = Color(0xffd4b56e);
const _goldBright = Color(0xfff5dfa4);
const _cinnabar = Color(0xffc94d41);
const _celadon = Color(0xff54a490);
const _celadonBright = Color(0xff8ee6cf);

String _shortCmd(String cmd) {
  final clean = cmd.trim();
  if (clean.isEmpty) return '静修切换';
  final single = clean.split(';').first.trim();
  return single.length > 14 ? '${single.substring(0, 13)}…' : single;
}

Widget _panelCenterStage(
  BuildContext context, {
  required CultivationController controller,
  required double stageSize,
  required bool reducedMotion,
  required bool animate,
  required Color accent,
  VoidCallback? onTapCenter,
}) {
  final identity = controller.identity;
  final pose = controller.effectivePose;
  final runningAny =
      controller.runningIndex != null || controller.combatOverrideActive;
  final ink = Jianghu.ink(context);
  return GestureDetector(
    key: const ValueKey('cultivation-center-stage'),
    onTap: onTapCenter,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CultivationPortraitStage(
          sect: identity.sect,
          gender: identity.gender,
          pose: pose,
          size: stageSize,
          reducedMotion: reducedMotion,
          animate: animate,
          hpRatio: controller.hpRatio,
          mpRatio: controller.mpRatio,
          showVitalArcs: controller.config.showVitalArcs,
          customFilePath: controller.config.customPoseFiles[pose.name],
          running: runningAny,
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Jianghu.well(context).withValues(alpha: .94),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: (runningAny ? _goldBright : accent).withValues(alpha: .52),
              width: 0.85,
            ),
          ),
          child: Text(
            '${identity.sect.name} · ${pose.verb}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: runningAny ? _goldBright : ink,
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _slotStopSeal() => Container(
  width: 16,
  height: 16,
  alignment: Alignment.center,
  decoration: BoxDecoration(
    color: _cinnabar,
    borderRadius: BorderRadius.circular(3),
    border: Border.all(color: _goldBright, width: 0.8),
  ),
  child: const Text(
    '停',
    style: TextStyle(
      fontSize: 9,
      fontWeight: FontWeight.w700,
      color: Colors.white,
      height: 1.05,
    ),
  ),
);

Widget _slotEditSeal(
  BuildContext context, {
  required int index,
  required bool selected,
  required VoidCallback onTap,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final border = selected
      ? _goldBright
      : _gold.withValues(alpha: dark ? .45 : .55);
  return Material(
    color: Colors.transparent,
    child: InkWell(
      key: ValueKey('cultivation-edit-$index'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        width: 19,
        height: 19,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: dark
              ? const Color(0xff182226).withValues(alpha: .94)
              : Jianghu.raised(context).withValues(alpha: .95),
          shape: BoxShape.circle,
          border: Border.all(color: border, width: selected ? 1.2 : 0.9),
        ),
        child: Text(
          '设',
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: selected
                ? _goldBright
                : (dark ? _gold : Jianghu.ink(context)),
            height: 1.05,
          ),
        ),
      ),
    ),
  );
}

// =============================================================================
// 形态三：竹影剑碑 · 青石碑刻硬派武侠台
// =============================================================================
class CultivationSteleWidget extends StatelessWidget {
  const CultivationSteleWidget({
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
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final sectors = controller.config.activeSectors;
        final n = sectors.length;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final themeFont = DefaultTextStyle.of(context).style.fontFamily;
        final calligraphyFont = themeFont ?? 'MaShanZheng';
        final safeW = width.clamp(310.0, 500.0);
        final steleGap = n >= 8 ? 5.0 : 7.0;
        final stageWidth = safeW * 0.31;
        final steleAreaW = safeW - stageWidth - 26;
        final steleW = ((steleAreaW - (n - 1) * steleGap) / n).clamp(
          26.0,
          48.0,
        );
        final steleH = 166.0;

        return Container(
          width: safeW,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? const [
                      Color(0xff101a1c),
                      Color(0xff162426),
                      Color(0xff0d1517),
                    ]
                  : const [Color(0xffe9e4d5), Color(0xffdfd9c7)],
            ),
            border: Border.all(
              color: (dark ? _celadon : Jianghu.gold(context)).withValues(
                alpha: .42,
              ),
              width: 1.15,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? .38 : .14),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: CustomPaint(
            painter: _BambooSteleBackdropPainter(
              color: (dark ? _celadon : const Color(0xff386457)).withValues(
                alpha: .16,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: stageWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _panelCenterStage(
                        context,
                        controller: controller,
                        stageSize: (stageWidth * 0.78).clamp(80.0, 108.0),
                        reducedMotion: reducedMotion,
                        animate: animate,
                        accent: _celadon,
                        onTapCenter: onTapCenter,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < n; i++)
                        _steleColumn(
                          context,
                          index: i,
                          sector: sectors[i],
                          width: steleW,
                          height: steleH - (i.isOdd ? 10.0 : 0.0),
                          active: controller.runningIndex == i,
                          selected: controller.selectedIndex == i,
                          progress: controller.runningIndex == i
                              ? controller.loopProgress
                              : 0.0,
                          fontFamily: calligraphyFont,
                          dark: dark,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _steleColumn(
    BuildContext context, {
    required int index,
    required CultivationSector sector,
    required double width,
    required double height,
    required bool active,
    required bool selected,
    required double progress,
    required String fontFamily,
    required bool dark,
  }) {
    final border = active
        ? _goldBright
        : (selected
              ? _celadonBright.withValues(alpha: .72)
              : (dark ? _celadon : Jianghu.gold(context)).withValues(
                  alpha: .36,
                ));
    final cmdText = sector.command.trim().isEmpty
        ? sector.pose.label
        : _shortCmd(sector.command);

    return GestureDetector(
      key: ValueKey('cultivation-slot-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (controller.runningIndex == index ||
            controller.config.tapOuterToggles ||
            sector.command.trim().isNotEmpty) {
          onToggleSector(index);
        } else {
          controller.selectSector(index);
        }
      },
      onLongPress: () => onEditSector(index),
      onSecondaryTap: () => onEditSector(index),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: width,
            height: height - 24,
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(6),
                bottom: Radius.circular(3),
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: active
                    ? const [Color(0xff332f22), Color(0xff1e2422)]
                    : (dark
                          ? const [Color(0xff1a2426), Color(0xff11191b)]
                          : const [Color(0xfff5f1e4), Color(0xffe4decc)]),
              ),
              border: Border.all(color: border, width: active ? 1.4 : 1.0),
              boxShadow: [
                if (active)
                  BoxShadow(
                    color: _gold.withValues(alpha: .32),
                    blurRadius: 10,
                  ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (active && progress > 0)
                  Positioned(
                    left: 2,
                    right: 2,
                    bottom: 2,
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 2.5,
                      backgroundColor: Colors.black26,
                      valueColor: const AlwaysStoppedAnimation(_celadonBright),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(2, active ? 18 : 6, 2, 6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        sector.label,
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: fontFamily,
                          fontFamilyFallback: const [
                            'MaShanZheng',
                            ...Jianghu.serif,
                            ...Jianghu.reading,
                          ],
                          fontSize: width >= 36 ? 20 : 16,
                          color: active
                              ? _goldBright
                              : (dark
                                    ? const Color(0xffe8e2d2)
                                    : Jianghu.ink(context)),
                          height: 1.05,
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: RotatedBox(
                            quarterTurns: 1,
                            child: Text(
                              cmdText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9,
                                letterSpacing: 0.4,
                                color: active
                                    ? _celadonBright
                                    : Jianghu.muted(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (active)
                  Positioned(top: 3, right: 3, child: _slotStopSeal()),
              ],
            ),
          ),
          const SizedBox(height: 5),
          _slotEditSeal(
            context,
            index: index,
            selected: selected,
            onTap: () => onEditSector(index),
          ),
        ],
      ),
    );
  }
}

class _BambooSteleBackdropPainter extends CustomPainter {
  const _BambooSteleBackdropPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width * .05, size.height),
      Offset(size.width * .11, size.height * .08),
      p,
    );
    canvas.drawLine(
      Offset(size.width * .92, size.height),
      Offset(size.width * .87, size.height * .05),
      p,
    );
  }

  @override
  bool shouldRepaint(_BambooSteleBackdropPainter old) => old.color != color;
}

// =============================================================================
// 形态四：山水玉屏 · 宋韵弧窗破框与青玉指令笺
// =============================================================================
class CultivationScreenWidget extends StatelessWidget {
  const CultivationScreenWidget({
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
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final sectors = controller.config.activeSectors;
        final n = sectors.length;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final themeFont = DefaultTextStyle.of(context).style.fontFamily;
        final calligraphyFont = themeFont ?? 'MaShanZheng';
        final safeW = width.clamp(300.0, 470.0);
        final stageW = safeW * 0.34;
        final twoCols = n >= 6;

        return Container(
          width: safeW,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? const [
                      Color(0xff132024),
                      Color(0xff18272b),
                      Color(0xff10191d),
                    ]
                  : const [Color(0xfff5f0e2), Color(0xffe7e0cc)],
            ),
            border: Border.all(
              color: (dark ? _gold : Jianghu.gold(context)).withValues(
                alpha: .46,
              ),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? .36 : .14),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: CustomPaint(
            painter: _MountainScreenPainter(
              mountainColor: (dark ? _celadon : const Color(0xff427566))
                  .withValues(alpha: .16),
              gold: (dark ? _gold : Jianghu.gold(context)).withValues(
                alpha: .28,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: stageW,
                  child: _panelCenterStage(
                    context,
                    controller: controller,
                    stageSize: (stageW * 0.80).clamp(80.0, 112.0),
                    reducedMotion: reducedMotion,
                    animate: animate,
                    accent: _gold,
                    onTapCenter: onTapCenter,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      const gap = 7.0;
                      final slipW = twoCols
                          ? (box.maxWidth - gap) / 2
                          : box.maxWidth;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (var i = 0; i < n; i++)
                            SizedBox(
                              width: slipW,
                              child: _jadeSlip(
                                context,
                                index: i,
                                sector: sectors[i],
                                active: controller.runningIndex == i,
                                selected: controller.selectedIndex == i,
                                progress: controller.runningIndex == i
                                    ? controller.loopProgress
                                    : 0.0,
                                compact: twoCols,
                                fontFamily: calligraphyFont,
                                dark: dark,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _jadeSlip(
    BuildContext context, {
    required int index,
    required CultivationSector sector,
    required bool active,
    required bool selected,
    required double progress,
    required bool compact,
    required String fontFamily,
    required bool dark,
  }) {
    final border = active
        ? _goldBright
        : (selected
              ? _celadonBright.withValues(alpha: .72)
              : (dark ? _celadon : Jianghu.gold(context)).withValues(
                  alpha: .35,
                ));
    return GestureDetector(
      key: ValueKey('cultivation-slot-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (controller.runningIndex == index ||
            controller.config.tapOuterToggles ||
            sector.command.trim().isNotEmpty) {
          onToggleSector(index);
        } else {
          controller.selectSector(index);
        }
      },
      onLongPress: () => onEditSector(index),
      onSecondaryTap: () => onEditSector(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: compact ? 6 : 7,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: LinearGradient(
            colors: active
                ? const [Color(0xff38301d), Color(0xff232a27)]
                : (dark
                      ? const [Color(0xff192529), Color(0xff141d21)]
                      : const [Color(0xfffaf6ec), Color(0xffece4d2)]),
          ),
          border: Border.all(color: border, width: active ? 1.3 : 0.9),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              spacing: 5,
              children: [
                Text(
                  sector.label,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: const [
                      'MaShanZheng',
                      ...Jianghu.serif,
                      ...Jianghu.reading,
                    ],
                    fontSize: compact ? 15 : 17,
                    color: active
                        ? _goldBright
                        : (dark
                              ? const Color(0xffe8e2d2)
                              : Jianghu.ink(context)),
                    height: 1.05,
                  ),
                ),
                if (!compact)
                  Expanded(
                    child: Text(
                      _shortCmd(sector.command),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: active ? _celadonBright : Jianghu.muted(context),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (active) _slotStopSeal(),
                _slotEditSeal(
                  context,
                  index: index,
                  selected: selected,
                  onTap: () => onEditSector(index),
                ),
              ],
            ),
            if (active && progress > 0) ...[
              const SizedBox(height: 3),
              LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: Colors.black26,
                valueColor: const AlwaysStoppedAnimation(_celadonBright),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MountainScreenPainter extends CustomPainter {
  const _MountainScreenPainter({
    required this.mountainColor,
    required this.gold,
  });

  final Color mountainColor;
  final Color gold;

  @override
  void paint(Canvas canvas, Size size) {
    final ridge = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * .72)
      ..quadraticBezierTo(
        size.width * .24,
        size.height * .46,
        size.width * .48,
        size.height * .72,
      )
      ..quadraticBezierTo(
        size.width * .76,
        size.height * .44,
        size.width,
        size.height * .66,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(ridge, Paint()..color = mountainColor);
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * .18, size.height * .5),
        width: size.height * .76,
        height: size.height * .76,
      ),
      -math.pi * .65,
      math.pi * 1.3,
      false,
      Paint()
        ..color = gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
  }

  @override
  bool shouldRepaint(_MountainScreenPainter old) =>
      old.mountainColor != mountainColor || old.gold != gold;
}

// =============================================================================
// 形态五：丹鼎星宿 · 无框青铜丹炉 + 头顶灵丹星宿弧阵
// =============================================================================
class CultivationCauldronWidget extends StatelessWidget {
  const CultivationCauldronWidget({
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
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final sectors = controller.config.activeSectors;
        final n = sectors.length;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final themeFont = DefaultTextStyle.of(context).style.fontFamily;
        final calligraphyFont = themeFont ?? 'MaShanZheng';
        final safeW = width.clamp(310.0, 440.0);
        final safeH = safeW * 0.78;
        final center = Offset(safeW / 2, safeH * 0.56);
        final arcRadius = safeW * 0.37;
        final orbSize = n >= 8 ? 38.0 : 44.0;

        // 顶部拱形灵丹星宿坐标（从 -162° 到 -18°）
        final orbPoints = <Offset>[];
        for (var i = 0; i < n; i++) {
          final t = n == 1 ? 0.5 : i / (n - 1);
          final angle = -math.pi * 0.90 + t * (math.pi * 0.80);
          orbPoints.add(
            Offset(
              center.dx + math.cos(angle) * arcRadius,
              center.dy + math.sin(angle) * (arcRadius * 0.96),
            ),
          );
        }

        return SizedBox(
          width: safeW,
          height: safeH,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _CauldronPainter(
                    center: center,
                    orbPoints: orbPoints,
                    runningIndex: controller.runningIndex,
                    dark: dark,
                  ),
                ),
              ),
              Positioned(
                left: center.dx - 76,
                top: center.dy - 46,
                width: 152,
                child: Center(
                  child: _panelCenterStage(
                    context,
                    controller: controller,
                    stageSize: (safeW * 0.27).clamp(80.0, 102.0),
                    reducedMotion: reducedMotion,
                    animate: animate,
                    accent: _gold,
                    onTapCenter: onTapCenter,
                  ),
                ),
              ),
              for (var i = 0; i < n; i++)
                _elixirNode(
                  context,
                  index: i,
                  sector: sectors[i],
                  pos: orbPoints[i],
                  orbSize: orbSize,
                  active: controller.runningIndex == i,
                  selected: controller.selectedIndex == i,
                  fontFamily: calligraphyFont,
                  dark: dark,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _elixirNode(
    BuildContext context, {
    required int index,
    required CultivationSector sector,
    required Offset pos,
    required double orbSize,
    required bool active,
    required bool selected,
    required String fontFamily,
    required bool dark,
  }) {
    final border = active
        ? _goldBright
        : (selected ? _celadonBright : _gold.withValues(alpha: .55));
    return Positioned(
      left: pos.dx - orbSize / 2 - 6,
      top: pos.dy - orbSize / 2 - 4,
      width: orbSize + 12,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            key: ValueKey('cultivation-slot-$index'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (controller.runningIndex == index ||
                  controller.config.tapOuterToggles ||
                  sector.command.trim().isNotEmpty) {
                onToggleSector(index);
              } else {
                controller.selectSector(index);
              }
            },
            onLongPress: () => onEditSector(index),
            onSecondaryTap: () => onEditSector(index),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: orbSize,
                  height: orbSize,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: active
                          ? const [Color(0xffe6933c), Color(0xff9c3529)]
                          : (dark
                                ? const [Color(0xff23363a), Color(0xff11191c)]
                                : const [Color(0xfffaf4e4), Color(0xffdfd3b8)]),
                    ),
                    border: Border.all(
                      color: border,
                      width: active ? 1.7 : 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (active ? _cinnabar : Colors.black).withValues(
                          alpha: active ? .52 : .24,
                        ),
                        blurRadius: active ? 12 : 6,
                      ),
                    ],
                  ),
                  child: Text(
                    sector.label,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontFamilyFallback: const [
                        'MaShanZheng',
                        ...Jianghu.serif,
                        ...Jianghu.reading,
                      ],
                      fontSize: orbSize >= 42 ? 19 : 16,
                      color: active
                          ? Colors.white
                          : (dark
                                ? const Color(0xffe8e2d2)
                                : Jianghu.ink(context)),
                    ),
                  ),
                ),
                if (active)
                  Positioned(top: -3, right: -4, child: _slotStopSeal()),
                Positioned(
                  right: -5,
                  bottom: -4,
                  child: _slotEditSeal(
                    context,
                    index: index,
                    selected: selected,
                    onTap: () => onEditSector(index),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CauldronPainter extends CustomPainter {
  const _CauldronPainter({
    required this.center,
    required this.orbPoints,
    required this.runningIndex,
    required this.dark,
  });

  final Offset center;
  final List<Offset> orbPoints;
  final int? runningIndex;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final starLine = Paint()
      ..color = _gold.withValues(alpha: dark ? .30 : .42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (var i = 0; i + 1 < orbPoints.length; i++) {
      canvas.drawLine(orbPoints[i], orbPoints[i + 1], starLine);
    }
    if (runningIndex != null && runningIndex! < orbPoints.length) {
      final p = orbPoints[runningIndex!];
      canvas.drawLine(
        p,
        center,
        Paint()
          ..color = _goldBright.withValues(alpha: .72)
          ..strokeWidth = 1.8,
      );
    }

    // 底部三足青铜丹炉剪影
    final bodyCenter = Offset(center.dx, size.height * 0.88);
    final bowl = RRect.fromRectAndRadius(
      Rect.fromCenter(center: bodyCenter, width: 112, height: 34),
      const Radius.circular(14),
    );
    canvas.drawRRect(
      bowl,
      Paint()
        ..color = (dark ? const Color(0xff232d2b) : const Color(0xff5e5340))
            .withValues(alpha: .88),
    );
    canvas.drawRRect(
      bowl,
      Paint()
        ..color = _gold.withValues(alpha: .55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    final flame = Paint()
      ..color = (runningIndex != null ? _cinnabar : _celadon).withValues(
        alpha: .75,
      );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(bodyCenter.dx, bodyCenter.dy + 2),
          width: 48,
          height: 8,
        ),
        const Radius.circular(4),
      ),
      flame,
    );
  }

  @override
  bool shouldRepaint(_CauldronPainter old) =>
      old.runningIndex != runningIndex || old.dark != dark;
}

// =============================================================================
// 形态六：青玉剑匣 · 古风剑匣收放卡槽台
// =============================================================================
class CultivationScabbardWidget extends StatelessWidget {
  const CultivationScabbardWidget({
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
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final sectors = controller.config.activeSectors;
        final n = sectors.length;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final themeFont = DefaultTextStyle.of(context).style.fontFamily;
        final calligraphyFont = themeFont ?? 'MaShanZheng';
        final safeW = width.clamp(300.0, 480.0);
        final stageW = safeW * 0.34;
        final twoCols = n >= 6;

        return Container(
          width: safeW,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark
                  ? const [Color(0xff141f21), Color(0xff0f1718)]
                  : const [Color(0xffece6d7), Color(0xffdfd6c1)],
            ),
            border: Border.all(
              color: (dark ? _gold : Jianghu.gold(context)).withValues(
                alpha: .50,
              ),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? .35 : .14),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: stageW,
                child: _panelCenterStage(
                  context,
                  controller: controller,
                  stageSize: (stageW * 0.78).clamp(80.0, 108.0),
                  reducedMotion: reducedMotion,
                  animate: animate,
                  accent: _celadon,
                  onTapCenter: onTapCenter,
                ),
              ),
              Container(
                width: 1.2,
                height: 120,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                color: (dark ? _gold : Jianghu.gold(context)).withValues(
                  alpha: .28,
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    const gap = 6.0;
                    final tileW = twoCols
                        ? (box.maxWidth - gap) / 2
                        : box.maxWidth;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (var i = 0; i < n; i++)
                          SizedBox(
                            width: tileW,
                            child: _scabbardSlot(
                              context,
                              index: i,
                              sector: sectors[i],
                              active: controller.runningIndex == i,
                              selected: controller.selectedIndex == i,
                              progress: controller.runningIndex == i
                                  ? controller.loopProgress
                                  : 0.0,
                              compact: twoCols,
                              fontFamily: calligraphyFont,
                              dark: dark,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _scabbardSlot(
    BuildContext context, {
    required int index,
    required CultivationSector sector,
    required bool active,
    required bool selected,
    required double progress,
    required bool compact,
    required String fontFamily,
    required bool dark,
  }) {
    final border = active
        ? _goldBright
        : (selected
              ? _celadonBright.withValues(alpha: .72)
              : (dark ? _gold : Jianghu.gold(context)).withValues(alpha: .32));
    return GestureDetector(
      key: ValueKey('cultivation-slot-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (controller.runningIndex == index ||
            controller.config.tapOuterToggles ||
            sector.command.trim().isNotEmpty) {
          onToggleSector(index);
        } else {
          controller.selectSector(index);
        }
      },
      onLongPress: () => onEditSector(index),
      onSecondaryTap: () => onEditSector(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        transform: Matrix4.translationValues(active ? 5 : 0, 0, 0),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 9,
          vertical: compact ? 5.5 : 6.5,
        ),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(4),
            right: Radius.circular(10),
          ),
          gradient: LinearGradient(
            colors: active
                ? const [Color(0xff3c321d), Color(0xff1d2d2a)]
                : (dark
                      ? const [Color(0xff1a2629), Color(0xff131c1e)]
                      : const [Color(0xfffaf6ec), Color(0xffebe2ce)]),
          ),
          border: Border.all(color: border, width: active ? 1.3 : 0.9),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 5,
              children: [
                Container(
                  width: 3,
                  height: 16,
                  decoration: BoxDecoration(
                    color: active ? _goldBright : _celadon,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Text(
                  sector.label,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: const [
                      'MaShanZheng',
                      ...Jianghu.serif,
                      ...Jianghu.reading,
                    ],
                    fontSize: compact ? 15 : 17,
                    color: active
                        ? _goldBright
                        : (dark
                              ? const Color(0xffe8e2d2)
                              : Jianghu.ink(context)),
                    height: 1.05,
                  ),
                ),
                if (!compact)
                  Expanded(
                    child: Text(
                      _shortCmd(sector.command),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: active ? _celadonBright : Jianghu.muted(context),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (active) _slotStopSeal(),
                _slotEditSeal(
                  context,
                  index: index,
                  selected: selected,
                  onTap: () => onEditSector(index),
                ),
              ],
            ),
            if (active && progress > 0) ...[
              const SizedBox(height: 3),
              LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: Colors.black26,
                valueColor: const AlwaysStoppedAnimation(_celadonBright),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
