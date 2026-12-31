// [INPUT]: GameSession、CultivationConfig、VisualPreferences 与当前主题皮肤。
// [OUTPUT]: CultivationController、极坐标三环修行罗盘与 PC/竖屏悬浮承载层。
// [POS]: 罗盘交互核心与极坐标碰撞引擎；通过最小回调钩子触发发送或打开编辑器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/automation.dart';
import '../core/session.dart';
import '../preferences/automation_storage.dart';
import 'cultivation_models.dart';
import 'cultivation_stage.dart';
import 'cultivation_styles.dart';
import 'cultivation_styles_extra.dart';
import 'jianghu_ui.dart';

enum CultivationHitKind { center, setting, toggle, outer }

typedef CultivationHit = ({CultivationHitKind kind, int index});

class CultivationController extends ChangeNotifier {
  CultivationController({required this.session, this.onSaveError})
    : _lastCombatRevision = session.combatRevision {
    session.addListener(_onSessionChanged);
  }

  final GameSession session;
  final ValueChanged<String>? onSaveError;

  CultivationConfig config = const CultivationConfig();
  int selectedIndex = 0;
  int? runningIndex;
  double loopProgress = 0;
  bool combatOverrideActive = false;
  bool isOpen = false;
  bool orbVisible = false;

  String? _loadedScope;
  int _lastCombatRevision;
  Timer? _combatTimer;
  Timer? _loopTimer;
  Timer? _progressTicker;
  DateTime? _loopCycleStart;
  ({SessionAutomation runtime, Object owner})? _robotRun;
  CultivationSector? _startedSector;
  int? _startingIndex;
  int _runRevision = 0;
  int _configRevision = 0;
  bool _disposed = false;

  Future<void> load(String? scope) async {
    final revision = ++_configRevision;
    _loadedScope = scope;
    final loaded = await CultivationStorage.instance.load(scope);
    if (_disposed || revision != _configRevision) return;
    config = loaded;
    if (selectedIndex >= config.sectorCount) selectedIndex = 0;
    notifyListeners();
  }

  Future<void> save() async {
    final revision = ++_configRevision;
    try {
      await CultivationStorage.instance.save(_loadedScope, config);
    } on FileSystemException catch (error) {
      if (!_disposed && revision == _configRevision) {
        onSaveError?.call(
          '修行罗盘保存失败，请检查配置目录（系统错误 ${error.osError?.errorCode ?? '未知'}）。',
        );
      }
    } on FormatException {
      if (!_disposed && revision == _configRevision) {
        onSaveError?.call('修行罗盘配置损坏，原文件已保留。');
      }
    }
  }

  void _onSessionChanged() {
    if (!session.canSend && (runningIndex != null || _startingIndex != null)) {
      _clearRun();
    }
    if (session.combatRevision != _lastCombatRevision) {
      _lastCombatRevision = session.combatRevision;
      if (config.autoCombatPose) {
        combatOverrideActive = true;
        _combatTimer?.cancel();
        _combatTimer = Timer(const Duration(milliseconds: 3500), () {
          combatOverrideActive = false;
          notifyListeners();
        });
        notifyListeners();
        return;
      }
    }
    notifyListeners();
  }

  ({SectProfile sect, String gender}) get identity {
    final detected = SectProfile.detectFromStatus(session.statusValues);
    final sect = config.overrideSect != null
        ? SectProfile.byId(config.overrideSect)
        : detected.sect;
    final gender = config.overrideGender ?? detected.gender;
    return (sect: sect, gender: gender);
  }

  CultivationSector? get runningSector {
    final idx = runningIndex;
    final list = config.activeSectors;
    if (idx == null || idx < 0 || idx >= list.length) return null;
    return list[idx];
  }

  CultivationPose get effectivePose {
    if (combatOverrideActive) return CultivationPose.combat;
    return runningSector?.pose ?? CultivationPose.idle;
  }

  Color? get effectiveAccentColor {
    if (combatOverrideActive) return null;
    return runningSector?.accentColor;
  }

  double? _ratioFor(List<String> keys) {
    for (final item in session.primaryPlayerStatus) {
      if (keys.contains(item.name)) {
        final max = item.maximum;
        final cur = item.current;
        if (max != null && max > 0 && cur != null) {
          return (cur / max).clamp(0.0, 1.0);
        }
      }
    }
    return null;
  }

  double? get hpRatio => _ratioFor(const ['气血', '体力']);
  double? get mpRatio => _ratioFor(const ['内力', '法力']);

  PcCultivationDisplay get pcDisplay => config.pcDisplay;
  CultivationStyle get style => config.style;
  bool get isAnimating =>
      runningIndex != null || combatOverrideActive || isOpen;

  void setStyle(CultivationStyle next) {
    if (config.style == next) return;
    config = config.copyWith(style: next);
    notifyListeners();
    unawaited(save());
  }

  void cycleStyle() => setStyle(style.next);

  void setPcDisplay(PcCultivationDisplay mode) {
    config = config.copyWith(pcDisplay: mode);
    isOpen = false;
    orbVisible = mode == PcCultivationDisplay.orb;
    notifyListeners();
    unawaited(save());
  }

  void togglePcDisplay() {
    setPcDisplay(
      pcDisplay == PcCultivationDisplay.docked
          ? PcCultivationDisplay.orb
          : PcCultivationDisplay.docked,
    );
  }

  void toggleOpen() {
    isOpen = !isOpen;
    if (!isOpen && pcDisplay == PcCultivationDisplay.orb) {
      orbVisible = true;
    }
    notifyListeners();
  }

  void open() {
    if (isOpen) return;
    isOpen = true;
    notifyListeners();
  }

  void close({bool keepOrb = false}) {
    isOpen = false;
    orbVisible = keepOrb || pcDisplay == PcCultivationDisplay.orb;
    notifyListeners();
  }

  void minimizeToOrb() {
    config = config.copyWith(pcDisplay: PcCultivationDisplay.orb);
    isOpen = false;
    orbVisible = true;
    notifyListeners();
    unawaited(save());
  }

  void selectSector(int index) {
    if (index < 0 || index >= config.sectorCount) return;
    selectedIndex = index;
    notifyListeners();
  }

  void updateConfig(CultivationConfig next) {
    config = next;
    if (selectedIndex >= config.sectorCount) selectedIndex = 0;
    if ((runningIndex ?? _startingIndex ?? 0) >= config.sectorCount) {
      _clearRun();
    }
    notifyListeners();
    unawaited(save());
  }

  void updateSector(int index, CultivationSector updated) {
    if (index < 0 || index >= config.sectors.length) return;
    final list = [...config.sectors];
    list[index] = updated;
    updateConfig(config.copyWith(sectors: List.unmodifiable(list)));
  }

  void setOrbPosition(Offset normalized) {
    config = config.copyWith(
      orbX: normalized.dx.clamp(0.0, 1.0),
      orbY: normalized.dy.clamp(0.0, 1.0),
    );
    unawaited(save());
  }

  void _clearRun({bool stopRobot = false}) {
    _runRevision++;
    _startingIndex = runningIndex = null;
    _startedSector = null;
    _loopTimer?.cancel();
    _loopTimer = null;
    _progressTicker?.cancel();
    _progressTicker = null;
    _loopCycleStart = null;
    loopProgress = 0;
    final run = _robotRun;
    _robotRun = null;
    if (run != null) {
      run.runtime.removeListener(_onRobotChanged);
      if (stopRobot && run.runtime.ownsRobot(run.owner)) {
        run.runtime.stopRobot('修行罗盘已收功停止');
      }
    }
  }

  void _onRobotChanged() {
    final run = _robotRun;
    if (run != null && !run.runtime.ownsRobot(run.owner)) {
      _clearRun();
      notifyListeners();
    }
  }

  bool _dispatchCommands(String raw, bool Function(String) sendCommand) {
    for (final part in raw.split(RegExp(r'[;\n]+'))) {
      final command = part.trim();
      if (command.isNotEmpty && !sendCommand(command)) return false;
    }
    return true;
  }

  bool stopRunning({required bool Function(String) sendCommand}) {
    final previous = _startedSector;
    _clearRun(stopRobot: true);
    final stopped =
        previous == null ||
        !session.canSend ||
        session.automation.running ||
        _dispatchCommands(previous.stopCommand, sendCommand);
    notifyListeners();
    return stopped;
  }

  Future<void> toggleSector(
    int index, {
    required bool Function(String) sendCommand,
    ValueChanged<String>? onNotice,
  }) async {
    final sectors = config.activeSectors;
    if (index < 0 || index >= sectors.length) return;
    selectedIndex = index;
    if (runningIndex == index || _startingIndex == index) {
      stopRunning(sendCommand: sendCommand);
      return;
    }
    final target = sectors[index];
    if (!stopRunning(sendCommand: sendCommand)) return;
    final hasCommand = target.command
        .split(RegExp(r'[;\n]+'))
        .any((part) => part.trim().isNotEmpty);
    if (target.mode != CultivationRunMode.automation && !hasCommand) {
      runningIndex = index;
      notifyListeners();
      onNotice?.call('已切换至「${target.pose.label}」姿态，点「设」可绑定区服指令');
      return;
    }
    if (!session.canSend || session.automation.running) {
      onNotice?.call(
        session.canSend ? '已有机器人运行，请先在自动化面板停止。' : '连接不可用，修行指令未发送。',
      );
      return;
    }
    if (target.mode == CultivationRunMode.automation) {
      await _startRobot(index, target, onNotice);
      return;
    }
    if (!_dispatchCommands(target.command, sendCommand)) return;
    _startedSector = target;
    runningIndex = index;
    if (target.mode == CultivationRunMode.loop) {
      final interval = Duration(seconds: target.intervalSeconds.clamp(2, 300));
      _loopCycleStart = DateTime.now();
      _loopTimer = Timer.periodic(interval, (_) {
        if (session.automation.running ||
            !_dispatchCommands(target.command, sendCommand)) {
          _clearRun();
          notifyListeners();
          return;
        }
        _loopCycleStart = DateTime.now();
      });
      _progressTicker = Timer.periodic(const Duration(milliseconds: 120), (_) {
        final elapsed = DateTime.now()
            .difference(_loopCycleStart!)
            .inMilliseconds;
        loopProgress = (elapsed / interval.inMilliseconds).clamp(0.0, 1.0);
        notifyListeners();
      });
    }
    notifyListeners();
  }

  Future<void> _startRobot(
    int index,
    CultivationSector sector,
    ValueChanged<String>? notice,
  ) async {
    final id = sector.automationId;
    final scope = session.automationScope;
    if (id == null || id.trim().isEmpty || scope == null) {
      notice?.call('尚未绑定自动化方案，点「设」可选择本机机器人');
      return;
    }
    final revision = ++_runRevision;
    _startingIndex = index;
    try {
      final library = await AutomationStorage(scope).read();
      if (_disposed ||
          revision != _runRevision ||
          !session.canSend ||
          scope != session.automationScope) {
        return;
      }
      final robot = library.robots.where((item) => item.id == id).firstOrNull;
      if (robot == null) throw const FormatException('此修行格绑定的机器人已不存在，请重新选择。');
      final run = (runtime: session.automation, owner: Object());
      _robotRun = run;
      await run.runtime.startRobot(robot, 999, owner: run.owner);
      if (_disposed || revision != _runRevision) return;
      _startingIndex = null;
      if (!run.runtime.ownsRobot(run.owner)) {
        _clearRun();
        return;
      }
      run.runtime.addListener(_onRobotChanged);
      _startedSector = sector;
      runningIndex = index;
      notifyListeners();
    } catch (error) {
      if (_disposed || revision != _runRevision) return;
      _clearRun(stopRobot: true);
      notice?.call(
        error is FormatException ? error.message : '启动修行机器人失败：$error',
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSessionChanged);
    _combatTimer?.cancel();
    _clearRun();
    super.dispose();
  }
}

class CultivationWheelWidget extends StatefulWidget {
  const CultivationWheelWidget({
    super.key,
    required this.controller,
    this.size = 304,
    this.reducedMotion = false,
    this.animate = true,
    this.showPill = true,
    required this.onEditSector,
    required this.onToggleSector,
    this.onTapCenter,
  });

  final CultivationController controller;
  final double size;
  final bool reducedMotion;
  final bool animate;
  final bool showPill;
  final ValueChanged<int> onEditSector;
  final ValueChanged<int> onToggleSector;
  final VoidCallback? onTapCenter;

  static CultivationHit? polarHitTest(Offset local, double size, int count) {
    if (size <= 0 || count <= 0) return null;
    final radius = size / 2;
    final center = Offset(radius, radius);
    final delta = local - center;
    final r = delta.distance;
    if (r < radius * 0.45) {
      return (kind: CultivationHitKind.center, index: -1);
    }
    if (r > radius * 0.98) return null;

    final step = 2 * math.pi / count;
    final origin = -math.pi / 2 - step / 2;
    var angle = math.atan2(delta.dy, delta.dx) - origin;
    while (angle < 0) {
      angle += 2 * math.pi;
    }
    while (angle >= 2 * math.pi) {
      angle -= 2 * math.pi;
    }
    final index = (angle / step).floor().clamp(0, count - 1);
    final localFrac = (angle - index * step) / step;

    if (r < radius * 0.68) {
      return (
        kind: localFrac < 0.5
            ? CultivationHitKind.setting
            : CultivationHitKind.toggle,
        index: index,
      );
    }
    return (kind: CultivationHitKind.outer, index: index);
  }

  @override
  State<CultivationWheelWidget> createState() => _CultivationWheelWidgetState();
}

class _CultivationWheelWidgetState extends State<CultivationWheelWidget>
    with SingleTickerProviderStateMixin {
  CultivationHit? _hoverHit;
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  bool get _shouldAnimate => !widget.reducedMotion && widget.animate;

  @override
  void initState() {
    super.initState();
    if (_shouldAnimate) {
      _ambient.repeat();
    } else {
      _ambient.value = 0.2;
    }
  }

  @override
  void didUpdateWidget(covariant CultivationWheelWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasAnimating = !oldWidget.reducedMotion && oldWidget.animate;
    if (wasAnimating != _shouldAnimate) {
      if (!_shouldAnimate) {
        _ambient.stop();
        _ambient.value = 0.2;
      } else {
        _ambient.repeat();
      }
    }
  }

  @override
  void dispose() {
    _ambient.dispose();
    super.dispose();
  }

  void _handleTap(TapUpDetails details) {
    final sectors = widget.controller.config.activeSectors;
    final hit = CultivationWheelWidget.polarHitTest(
      details.localPosition,
      widget.size,
      sectors.length,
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

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        switch (ctrl.style) {
          case CultivationStyle.sword:
            return KeyedSubtree(
              key: const ValueKey('cultivation-wheel'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: CultivationSwordArrayWidget(
                  controller: ctrl,
                  reducedMotion: widget.reducedMotion,
                  animate: widget.animate,
                  onEditSector: widget.onEditSector,
                  onToggleSector: widget.onToggleSector,
                  onTapCenter: widget.onTapCenter,
                ),
              ),
            );
          case CultivationStyle.fan:
            return KeyedSubtree(
              key: const ValueKey('cultivation-wheel'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: CultivationFanWidget(
                  controller: ctrl,
                  width: math.max(size, 332),
                  reducedMotion: widget.reducedMotion,
                  animate: widget.animate,
                  onEditSector: widget.onEditSector,
                  onToggleSector: widget.onToggleSector,
                  onTapCenter: widget.onTapCenter,
                ),
              ),
            );
          case CultivationStyle.stele:
            return KeyedSubtree(
              key: const ValueKey('cultivation-wheel'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: CultivationSteleWidget(
                  controller: ctrl,
                  width: math.max(size, 360),
                  reducedMotion: widget.reducedMotion,
                  animate: widget.animate,
                  onEditSector: widget.onEditSector,
                  onToggleSector: widget.onToggleSector,
                  onTapCenter: widget.onTapCenter,
                ),
              ),
            );
          case CultivationStyle.screen:
            return KeyedSubtree(
              key: const ValueKey('cultivation-wheel'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: CultivationScreenWidget(
                  controller: ctrl,
                  width: math.max(size, 350),
                  reducedMotion: widget.reducedMotion,
                  animate: widget.animate,
                  onEditSector: widget.onEditSector,
                  onToggleSector: widget.onToggleSector,
                  onTapCenter: widget.onTapCenter,
                ),
              ),
            );
          case CultivationStyle.cauldron:
            return KeyedSubtree(
              key: const ValueKey('cultivation-wheel'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: CultivationCauldronWidget(
                  controller: ctrl,
                  width: math.max(size, 340),
                  reducedMotion: widget.reducedMotion,
                  animate: widget.animate,
                  onEditSector: widget.onEditSector,
                  onToggleSector: widget.onToggleSector,
                  onTapCenter: widget.onTapCenter,
                ),
              ),
            );
          case CultivationStyle.scabbard:
            return KeyedSubtree(
              key: const ValueKey('cultivation-wheel'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: CultivationScabbardWidget(
                  controller: ctrl,
                  width: math.max(size, 350),
                  reducedMotion: widget.reducedMotion,
                  animate: widget.animate,
                  onEditSector: widget.onEditSector,
                  onToggleSector: widget.onToggleSector,
                  onTapCenter: widget.onTapCenter,
                ),
              ),
            );
          case CultivationStyle.wheel:
            break;
        }
        final sectors = ctrl.config.activeSectors;
        final identity = ctrl.identity;
        final pose = ctrl.effectivePose;
        final stageSize = size * 0.43;

        return SizedBox(
          key: const ValueKey('cultivation-wheel'),
          width: size,
          height: size,
          child: MouseRegion(
            cursor: _hoverHit == null
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            onHover: (event) {
              final hit = CultivationWheelWidget.polarHitTest(
                event.localPosition,
                size,
                sectors.length,
              );
              if (hit != _hoverHit) setState(() => _hoverHit = hit);
            },
            onExit: (_) {
              if (_hoverHit != null) setState(() => _hoverHit = null);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: _handleTap,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: Listenable.merge([ctrl, _ambient]),
                    builder: (context, _) {
                      final inheritedFont = DefaultTextStyle.of(context)
                          .style
                          .fontFamily;
                      return CustomPaint(
                        size: Size.square(size),
                        painter: _CultivationWheelPainter(
                          sectors: sectors,
                          selectedIndex: ctrl.selectedIndex,
                          runningIndex: ctrl.runningIndex,
                          hoverHit: _hoverHit,
                          loopProgress: ctrl.loopProgress,
                          ambient: _ambient.value,
                          dark: Theme.of(context).brightness == Brightness.dark,
                          raised: Jianghu.raised(context),
                          well: Jianghu.well(context),
                          tile: Jianghu.tile(context),
                          ink: Jianghu.ink(context),
                          gold: Jianghu.gold(context),
                          cinnabar: const Color(0xffc94d41),
                          line: Jianghu.line(context),
                          fontFamily: inheritedFont,
                        ),
                      );
                    },
                  ),
                  IgnorePointer(
                    child: CultivationPortraitStage(
                      sect: identity.sect,
                      gender: identity.gender,
                      pose: pose,
                      size: stageSize,
                      reducedMotion: widget.reducedMotion,
                      animate: widget.animate,
                      hpRatio: ctrl.hpRatio,
                      mpRatio: ctrl.mpRatio,
                      showVitalArcs: ctrl.config.showVitalArcs,
                      customFilePath: ctrl.config.customPoseFiles[pose.name],
                      accentColor: ctrl.effectiveAccentColor,
                      running:
                          ctrl.runningIndex != null ||
                          ctrl.combatOverrideActive,
                    ),
                  ),
                  if (widget.showPill)
                    Positioned(
                      bottom: size * (size <= 176 ? 0.255 : 0.272),
                      child: IgnorePointer(
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: size <= 176 ? 5 : 7,
                            vertical: size <= 176 ? 1 : 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xff0f171b)
                                .withValues(alpha: .86),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Jianghu.gold(context)
                                  .withValues(alpha: .65),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            '${identity.sect.name.replaceFirst('派', '')} · ${pose.verb}',
                            style: TextStyle(
                              fontSize: size <= 176 ? 8.0 : 9.5,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                              color: Jianghu.gold(context),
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
      },
    );
  }
}

class _CultivationWheelPainter extends CustomPainter {
  const _CultivationWheelPainter({
    required this.sectors,
    required this.selectedIndex,
    required this.runningIndex,
    required this.hoverHit,
    required this.loopProgress,
    required this.ambient,
    required this.dark,
    required this.raised,
    required this.well,
    required this.tile,
    required this.ink,
    required this.gold,
    required this.cinnabar,
    required this.line,
    this.fontFamily,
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
  final Color tile;
  final Color ink;
  final Color gold;
  final Color cinnabar;
  final Color line;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    final n = sectors.length;
    if (n == 0) return;
    final R = size.width / 2;
    final center = Offset(R, R);
    final rInner = R * 0.45;
    final rMid = R * 0.68;
    final rOuter = R * 0.96;
    final step = 2 * math.pi / n;
    final origin = -math.pi / 2 - step / 2;

    // 1. 外盘柔光阴影
    canvas.drawCircle(
      center,
      rOuter,
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? .48 : .20)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );

    // 2. 逐格绘制外环扇区
    for (var i = 0; i < n; i++) {
      final start = origin + i * step;
      final sector = sectors[i];
      final active = runningIndex == i;
      final selected = selectedIndex == i;
      final hovered =
          hoverHit?.kind == CultivationHitKind.outer && hoverHit?.index == i;
      final accent = sector.accentColor ?? gold;

      final outerPath = _annulusSector(center, rMid, rOuter, start, step);
      if (active || selected) {
        canvas.drawPath(
          outerPath,
          Paint()
            ..shader = RadialGradient(
              colors: [
                Color.alphaBlend(
                  accent.withValues(alpha: active ? .44 : .26),
                  raised,
                ),
                Color.alphaBlend(
                  accent.withValues(alpha: active ? .22 : .10),
                  well,
                ),
              ],
            ).createShader(Rect.fromCircle(center: center, radius: rOuter)),
        );
      } else {
        canvas.drawPath(
          outerPath,
          Paint()
            ..color = hovered
                ? Color.alphaBlend(accent.withValues(alpha: .12), tile)
                : raised,
        );
      }

      // 外环循环进度弧
      if (active &&
          sector.mode == CultivationRunMode.loop &&
          loopProgress > 0) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: rOuter - 2.2),
          start,
          step * loopProgress,
          false,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.8
            ..strokeCap = StrokeCap.round,
        );
      }

      // 3. 严谨 2*N 中环配对子扇区：「设」与「启 / 停」
      final halfStep = step / 2;
      final midPathSet = _annulusSector(center, rInner, rMid, start, halfStep);
      final midPathToggle = _annulusSector(
        center,
        rInner,
        rMid,
        start + halfStep,
        halfStep,
      );

      final hoverSet =
          hoverHit?.kind == CultivationHitKind.setting && hoverHit?.index == i;
      final hoverToggle =
          hoverHit?.kind == CultivationHitKind.toggle && hoverHit?.index == i;

      canvas.drawPath(
        midPathSet,
        Paint()
          ..color = hoverSet
              ? Color.alphaBlend(gold.withValues(alpha: .20), tile)
              : Color.alphaBlend(gold.withValues(alpha: .06), well),
      );
      canvas.drawPath(
        midPathToggle,
        Paint()
          ..color = active
              ? Color.alphaBlend(cinnabar.withValues(alpha: .42), well)
              : hoverToggle || selected
              ? Color.alphaBlend(accent.withValues(alpha: .22), tile)
              : Color.alphaBlend(gold.withValues(alpha: .08), well),
      );

      // 分隔金线
      final borderPaint = Paint()
        ..color = gold.withValues(alpha: dark ? .52 : .44)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.05;
      canvas.drawLine(
        center + Offset(math.cos(start), math.sin(start)) * rInner,
        center + Offset(math.cos(start), math.sin(start)) * rOuter,
        borderPaint,
      );
      final midSplit = start + halfStep;
      canvas.drawLine(
        center + Offset(math.cos(midSplit), math.sin(midSplit)) * rInner,
        center + Offset(math.cos(midSplit), math.sin(midSplit)) * rMid,
        Paint()
          ..color = gold.withValues(alpha: .32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85,
      );

      // 激活外环星尘溢散
      if (active) {
        final midAngle = start + step / 2;
        for (var p = 0; p < 5; p++) {
          final frac = (ambient + p * 0.2) % 1.0;
          final a = midAngle + (p - 2) * 0.14;
          final dist = rOuter - 4 + frac * (R * 0.08);
          canvas.drawCircle(
            center + Offset(math.cos(a), math.sin(a)) * dist,
            1.6 * (1 - frac) + 0.5,
            Paint()..color = accent.withValues(alpha: (1 - frac) * 0.85),
          );
        }
      }

      // 文字标注：按盘面半径与格数比例自适应外环主字与中环「设」「启/停」
      final scale = (R / 150.0).clamp(0.52, 1.05);
      final density = n >= 8 ? 0.78 : (n >= 6 ? 0.90 : 1.0);
      final outerFont =
          ((sector.label.characters.length > 1 ? 14.5 : 20.5) *
                  scale *
                  (n >= 8 ? 0.86 : 1.0))
              .clamp(9.5, 21.0);
      final setFont = (11.0 * scale * density).clamp(6.8, 11.5);
      final toggleFont = (11.5 * scale * density).clamp(7.2, 12.0);
      _drawRadialText(
        canvas,
        center,
        (rMid + rOuter) / 2,
        start + step / 2,
        sector.label,
        TextStyle(
          fontSize: outerFont,
          height: 1.05,
          fontWeight: FontWeight.w700,
          fontFamily: fontFamily,
          fontFamilyFallback: const [...Jianghu.serif, ...Jianghu.reading],
          color: active || selected
              ? (dark ? const Color(0xffffeab8) : accent)
              : ink,
        ),
      );
      _drawRadialText(
        canvas,
        center,
        (rInner + rMid) / 2,
        start + halfStep / 2,
        '设',
        TextStyle(
          fontSize: setFont,
          fontWeight: FontWeight.w600,
          fontFamily: fontFamily,
          fontFamilyFallback: Jianghu.reading,
          color: hoverSet ? gold : ink.withValues(alpha: .78),
        ),
      );
      _drawRadialText(
        canvas,
        center,
        (rInner + rMid) / 2,
        start + halfStep * 1.5,
        active ? '停' : '启',
        TextStyle(
          fontSize: toggleFont,
          fontWeight: FontWeight.w700,
          fontFamily: fontFamily,
          fontFamilyFallback: Jianghu.reading,
          color: active
              ? (dark ? const Color(0xffffd2ca) : cinnabar)
              : (selected || hoverToggle ? accent : ink.withValues(alpha: .88)),
        ),
      );
    }

    // 4. 三圈同心镀金轮线
    final strokeScale = (R / 140.0).clamp(0.75, 1.0);
    for (final (radius, width, alpha) in [
      (rOuter, 1.6 * strokeScale, 0.72),
      (rMid, 1.3 * strokeScale, 0.64),
      (rInner, 1.5 * strokeScale, 0.78),
    ]) {
      canvas.drawCircle(
        center,
        radius,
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
  ) {
    return Path()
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
  }

  void _drawRadialText(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
    String text,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    final pos = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    painter.paint(canvas, pos - Offset(painter.width / 2, painter.height / 2));
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant _CultivationWheelPainter oldDelegate) => true;
}

class CultivationFloatingLayer extends StatefulWidget {
  const CultivationFloatingLayer({
    super.key,
    required this.controller,
    required this.narrow,
    required this.reducedMotion,
    this.dockedInLeftRail = false,
    required this.onEditSector,
    required this.onOpenProfile,
    required this.onToggleSector,
    required this.onStopRunning,
  });

  final CultivationController controller;
  final bool narrow;
  final bool reducedMotion;
  final bool dockedInLeftRail;
  final ValueChanged<int> onEditSector;
  final VoidCallback onOpenProfile;
  final ValueChanged<int> onToggleSector;
  final VoidCallback onStopRunning;

  @override
  State<CultivationFloatingLayer> createState() =>
      _CultivationFloatingLayerState();
}

class _CultivationFloatingLayerState extends State<CultivationFloatingLayer> {
  double? _dragX;
  double? _dragY;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        if (widget.narrow) {
          if (!ctrl.isOpen) return const SizedBox.shrink();
        } else {
          final showOrb =
              ctrl.pcDisplay == PcCultivationDisplay.orb || ctrl.orbVisible;
          if (!ctrl.isOpen && !showOrb) {
            return const SizedBox.shrink();
          }
        }
        return LayoutBuilder(
          builder: (context, bounds) {
            final maxW = bounds.maxWidth;
            final maxH = bounds.maxHeight;

            // 1. PC 方案 D 折叠状态：边缘可拖动太极玉珠
            if (!widget.narrow &&
                !ctrl.isOpen &&
                (ctrl.pcDisplay == PcCultivationDisplay.orb ||
                    ctrl.orbVisible)) {
              const orbSize = 56.0;
              final defaultX = (maxW - orbSize - 296 - 16).clamp(
                8.0,
                maxW - orbSize,
              );
              final defaultY = (maxH * 0.56).clamp(72.0, maxH - orbSize - 24);
              final double left =
                  (_dragX ??
                          (ctrl.config.orbX != null
                              ? ctrl.config.orbX! * (maxW - orbSize)
                              : defaultX))
                      .clamp(8.0, math.max(8.0, maxW - orbSize - 8))
                      .toDouble();
              final double top =
                  (_dragY ??
                          (ctrl.config.orbY != null
                              ? ctrl.config.orbY! * (maxH - orbSize)
                              : defaultY))
                      .clamp(8.0, math.max(8.0, maxH - orbSize - 24))
                      .toDouble();
              final identity = ctrl.identity;
              final pose = ctrl.effectivePose;
              final active =
                  ctrl.runningIndex != null || ctrl.combatOverrideActive;
              final gold = Jianghu.gold(context);
              return Stack(
                children: [
                  Positioned(
                    left: left,
                    top: top,
                    child: GestureDetector(
                      key: const ValueKey('cultivation-floating-orb'),
                      onPanUpdate: (details) {
                        setState(() {
                          _dragX = (left + details.delta.dx).clamp(
                            8.0,
                            math.max(8.0, maxW - orbSize - 8),
                          );
                          _dragY = (top + details.delta.dy).clamp(
                            8.0,
                            math.max(8.0, maxH - orbSize - 24),
                          );
                        });
                      },
                      onPanEnd: (_) {
                        final denomW = math.max(1.0, maxW - orbSize);
                        final denomH = math.max(1.0, maxH - orbSize);
                        ctrl.setOrbPosition(
                          Offset(
                            (_dragX ?? left) / denomW,
                            (_dragY ?? top) / denomH,
                          ),
                        );
                      },
                      onTap: ctrl.open,
                      child: Tooltip(
                        message: '修行罗盘 · ${identity.sect.name}（${pose.verb}）',
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 3,
                          children: [
                            Container(
                              width: orbSize,
                              height: orbSize,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: .38),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: CultivationPortraitStage(
                                sect: identity.sect,
                                gender: identity.gender,
                                pose: pose,
                                size: orbSize,
                                reducedMotion: widget.reducedMotion,
                                animate: active,
                                hpRatio: ctrl.hpRatio,
                                mpRatio: ctrl.mpRatio,
                                showVitalArcs: ctrl.config.showVitalArcs,
                                customFilePath:
                                    ctrl.config.customPoseFiles[pose.name],
                                running: active,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xff0f171b)
                                    .withValues(alpha: .88),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: gold.withValues(alpha: .62),
                                  width: 0.7,
                                ),
                              ),
                              child: Text(
                                pose.verb,
                                style: TextStyle(fontSize: 9, color: gold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            // 2. 手机 / 竖屏展开：居中模态水墨遮罩（点 S1 头像触发）
            if (widget.narrow) {
              final wheelSize = switch (ctrl.style) {
                CultivationStyle.sword => (maxW - 14).clamp(260.0, 520.0),
                CultivationStyle.fan => (maxW - 18).clamp(260.0, 384.0),
                CultivationStyle.stele => (maxW - 16).clamp(280.0, 440.0),
                CultivationStyle.screen ||
                CultivationStyle.scabbard => (maxW - 16).clamp(280.0, 430.0),
                CultivationStyle.cauldron => (maxW - 20).clamp(260.0, 380.0),
                CultivationStyle.wheel =>
                  math.min(maxW - 28, maxH - 120).clamp(220.0, 292.0),
              };
              return Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    onTap: () => ctrl.close(keepOrb: false),
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: .54),
                    ),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 10,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.max(240.0, maxW - 12),
                            maxHeight: math.max(200.0, maxH - 88),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: CultivationWheelWidget(
                              controller: ctrl,
                              size: wheelSize,
                              reducedMotion: widget.reducedMotion,
                              animate: true,
                              onEditSector: widget.onEditSector,
                              onToggleSector: widget.onToggleSector,
                              onTapCenter: ctrl.runningIndex != null
                                  ? widget.onStopRunning
                                  : widget.onOpenProfile,
                            ),
                          ),
                        ),
                        _controlCapsule(
                          context,
                          ctrl,
                          compact: true,
                          canDock: false,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }

            // 3. PC 宽屏展开：可拖动悬浮修行台（青锋剑阵 / 墨竹折扇 / 太极罗盘）
            final (wheelSize, panelW, panelH) = switch (ctrl.style) {
              CultivationStyle.sword => (
                math.min(520.0, maxW - 316).clamp(320.0, 520.0),
                math.min(520.0, maxW - 316).clamp(320.0, 520.0),
                342.0,
              ),
              CultivationStyle.fan => (
                math.min(384.0, maxW - 316).clamp(290.0, 384.0),
                math.min(384.0, maxW - 316).clamp(290.0, 384.0),
                math.min(384.0, maxW - 316).clamp(290.0, 384.0) * 0.72 + 64.0,
              ),
              CultivationStyle.stele => (
                math.min(460.0, maxW - 316).clamp(320.0, 460.0),
                math.min(460.0, maxW - 316).clamp(320.0, 460.0),
                245.0,
              ),
              CultivationStyle.screen || CultivationStyle.scabbard => (
                math.min(440.0, maxW - 316).clamp(320.0, 440.0),
                math.min(440.0, maxW - 316).clamp(320.0, 440.0),
                245.0,
              ),
              CultivationStyle.cauldron => (
                math.min(390.0, maxW - 316).clamp(300.0, 390.0),
                math.min(390.0, maxW - 316).clamp(300.0, 390.0),
                320.0,
              ),
              CultivationStyle.wheel => (
                math.min(304.0, maxH - 76).clamp(240.0, 304.0),
                math.min(304.0, maxH - 76).clamp(240.0, 304.0),
                math.min(304.0, maxH - 76).clamp(240.0, 304.0) + 44.0,
              ),
            };
            final double left = (_dragX ?? (maxW - panelW - 296 - 16))
                .clamp(12.0, math.max(12.0, maxW - panelW - 12))
                .toDouble();
            final double top = (_dragY ?? (maxH - panelH) * 0.42)
                .clamp(12.0, math.max(12.0, maxH - panelH - 12))
                .toDouble();
            return Stack(
              children: [
                Positioned(
                  left: left,
                  top: top,
                  child: GestureDetector(
                    onPanUpdate: (details) {
                      setState(() {
                        _dragX = (left + details.delta.dx).clamp(
                          12.0,
                          math.max(12.0, maxW - panelW - 12),
                        );
                        _dragY = (top + details.delta.dy).clamp(
                          12.0,
                          math.max(12.0, maxH - panelH - 12),
                        );
                      });
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.max(240.0, maxW - 312),
                          ),
                          child: CultivationWheelWidget(
                            controller: ctrl,
                            size: wheelSize,
                            reducedMotion: widget.reducedMotion,
                            animate: true,
                            onEditSector: widget.onEditSector,
                            onToggleSector: widget.onToggleSector,
                            onTapCenter: ctrl.runningIndex != null
                                ? widget.onStopRunning
                                : widget.onOpenProfile,
                          ),
                        ),
                        _controlCapsule(context, ctrl, compact: false),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _controlCapsule(
    BuildContext context,
    CultivationController ctrl, {
    required bool compact,
    bool canDock = true,
  }) {
    final gold = Jianghu.gold(context);
    final running = ctrl.runningIndex != null;
    Widget item(
      IconData icon,
      String label,
      VoidCallback onTap, {
      Color? tint,
    }) => InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Icon(icon, size: 14, color: tint ?? gold),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tint ?? Jianghu.ink(context),
              ),
            ),
          ],
        ),
      ),
    );
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: Jianghu.raised(context).withValues(alpha: .94),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: gold.withValues(alpha: .55)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .28),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            item(Icons.auto_awesome_outlined, '形象', widget.onOpenProfile),
            KeyedSubtree(
              key: const ValueKey('cultivation-style-switch'),
              child: item(
                Icons.swap_horiz,
                '换${ctrl.style.next.shortLabel}',
                ctrl.cycleStyle,
              ),
            ),
            if (running)
              item(
                Icons.stop_circle_outlined,
                '停功',
                widget.onStopRunning,
                tint: const Color(0xffc94d41),
              ),
            if (!compact)
              ctrl.pcDisplay == PcCultivationDisplay.orb
                  ? item(
                      Icons.dock_outlined,
                      '左下小图',
                      () => ctrl.setPcDisplay(PcCultivationDisplay.docked),
                    )
                  : item(
                      Icons.brightness_2_outlined,
                      '悬浮玉珠',
                      ctrl.minimizeToOrb,
                    ),
            item(
              Icons.close,
              '收起',
              () => ctrl.close(
                keepOrb: ctrl.pcDisplay == PcCultivationDisplay.orb,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
