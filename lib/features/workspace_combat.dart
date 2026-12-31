// [INPUT]: GameSession 的 ZJ 战斗事件序号与 VisualPreferences。
// [OUTPUT]: 场景透明战斗层、设置页实时预览和演出偏好控件。
// [POS]: 工作台演出边界；战斗结束后卸载动画控制器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _CombatEffectOverlay extends StatefulWidget {
  const _CombatEffectOverlay({
    required this.session,
    required this.preferences,
  });
  final GameSession session;
  final VisualPreferences preferences;

  @override
  State<_CombatEffectOverlay> createState() => _CombatEffectOverlayState();
}

class _CombatEffectOverlayState extends State<_CombatEffectOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );
  late int event = widget.session.combatRevision;
  CombatAtmosphere atmosphere = CombatAtmosphere.ink;
  bool visible = false;

  @override
  void initState() {
    super.initState();
    atmosphere = _nextEffect();
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => visible = false);
      }
    });
    widget.session.addListener(_onCombat);
    _onCombat();
  }

  @override
  void didUpdateWidget(covariant _CombatEffectOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_onCombat);
      widget.session.addListener(_onCombat);
      event = widget.session.combatRevision;
    }
  }

  CombatAtmosphere _nextEffect() {
    final options = widget.preferences.atmospheres.toList();
    if (options.isEmpty) return CombatAtmosphere.ink;
    return options[event % options.length];
  }

  void _onCombat() {
    if (widget.session.combatRevision == event ||
        !widget.preferences.combatEnabled ||
        widget.preferences.atmospheres.isEmpty) {
      return;
    }
    event = widget.session.combatRevision;
    if (widget.preferences.combineHits &&
        controller.isAnimating &&
        controller.value < 140 / controller.duration!.inMilliseconds) {
      return;
    }
    atmosphere = _nextEffect();
    if (!mounted) return;
    setState(() => visible = true);
    controller.forward(from: 0);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onCombat);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!visible || !widget.preferences.combatEnabled) {
      return const SizedBox.shrink();
    }
    final media = MediaQuery.of(context);
    final reduced = widget.preferences.reducedMotion || media.disableAnimations;
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: controller,
          builder: (_, _) => CustomPaint(
            painter: CombatEffectPainter(
              progress: reduced && controller.value < .8
                  ? .35
                  : controller.value,
              atmosphere: atmosphere,
              seed: event,
              flash: widget.preferences.flash,
              flashEnabled: widget.preferences.flashEnabled,
              shakeEnabled: widget.preferences.shakeEnabled,
              reducedMotion: reduced,
            ),
          ),
        ),
      ),
    );
  }
}

class _CombatEffectPreview extends StatefulWidget {
  const _CombatEffectPreview({required this.preferences});
  final VisualPreferences preferences;

  @override
  State<_CombatEffectPreview> createState() => _CombatEffectPreviewState();
}

class _CombatEffectPreviewState extends State<_CombatEffectPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  var seed = 1;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preferences = widget.preferences;
    final effects = preferences.atmospheres.toList();
    final effect = effects.isEmpty
        ? CombatAtmosphere.ink
        : effects[seed % effects.length];
    return InkWell(
      onTap: () {
        if (!preferences.combatEnabled || effects.isEmpty) return;
        setState(() => seed++);
        controller.forward(from: 0);
      },
      child: Container(
        height: 155,
        decoration: BoxDecoration(
          color: const Color(0xff11181b),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: Jianghu.gold(context).withValues(alpha: .62),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const CustomPaint(painter: _PreviewMountainPainter()),
            const Center(
              child: Text(
                '江\n湖',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0x48e7d6b2),
                  fontSize: 27,
                  height: 1.4,
                  letterSpacing: 9,
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
            ),
            if (preferences.combatEnabled && effects.isNotEmpty)
              AnimatedBuilder(
                animation: controller,
                builder: (_, _) => CustomPaint(
                  painter: CombatEffectPainter(
                    progress: controller.value,
                    atmosphere: effect,
                    seed: seed,
                    flash: preferences.flash,
                    flashEnabled: preferences.flashEnabled,
                    shakeEnabled: preferences.shakeEnabled,
                    reducedMotion:
                        preferences.reducedMotion ||
                        MediaQuery.of(context).disableAnimations,
                  ),
                ),
              ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 9,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xb80d1214),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0x66d4b56e),
                      width: .8,
                    ),
                  ),
                  child: Text(
                    !preferences.combatEnabled
                        ? '战斗演出已关闭'
                        : effects.isEmpty
                        ? '请选择至少一种氛围特效'
                        : '点击试演 · ${VisualPreferences.atmosphereNames[effect]}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xffe5d3ab),
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewMountainPainter extends CustomPainter {
  const _PreviewMountainPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final back = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * .64)
      ..quadraticBezierTo(
        size.width * .24,
        size.height * .30,
        size.width * .48,
        size.height * .62,
      )
      ..quadraticBezierTo(
        size.width * .74,
        size.height * .26,
        size.width,
        size.height * .66,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(back, Paint()..color = const Color(0xff1e2d2d));
    final front = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * .78)
      ..quadraticBezierTo(
        size.width * .32,
        size.height * .52,
        size.width * .62,
        size.height * .76,
      )
      ..quadraticBezierTo(
        size.width * .84,
        size.height * .58,
        size.width,
        size.height * .82,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(front, Paint()..color = const Color(0xff162223));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

extension _WorkspaceCombatSettings on _WorkspaceState {
  void _updateVisual(VisualPreferences next) {
    widget.updateVisualPreferences(next);
  }

  Widget _combatSettings() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '即时生效，预览区点击试演',
              style: TextStyle(fontSize: 12, color: Jianghu.muted(context)),
            ),
            const SizedBox(height: 12),
            _CombatEffectPreview(preferences: visualPreferences),
          ],
        ),
      ),
      SwitchListTile(
        title: const Text('启用战斗演出'),
        subtitle: const Text('收到 ZJ 战斗消息时，在场景上层播放'),
        value: visualPreferences.combatEnabled,
        onChanged: (value) =>
            _updateVisual(visualPreferences.copyWith(combatEnabled: value)),
      ),
      SwitchListTile(
        title: const Text('减弱战斗动态'),
        subtitle: const Text('取消震屏与闪光，保留短促命中反馈'),
        value: visualPreferences.reducedMotion,
        onChanged: (value) =>
            _updateVisual(visualPreferences.copyWith(reducedMotion: value)),
      ),
      SwitchListTile(
        title: const Text('连击抑制'),
        subtitle: const Text('合并 140 毫秒内的连续战斗消息，防止刷屏'),
        value: visualPreferences.combineHits,
        onChanged: (value) =>
            _updateVisual(visualPreferences.copyWith(combineHits: value)),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 5),
        child: Text('氛围特效 · 每次从中轮换一种；全不选则关闭氛围层'),
      ),
      for (final effect in CombatAtmosphere.values)
        CheckboxListTile(
          dense: true,
          title: Text(VisualPreferences.atmosphereNames[effect]!),
          value: visualPreferences.atmospheres.contains(effect),
          onChanged: (value) {
            final effects = {...visualPreferences.atmospheres};
            value == true ? effects.add(effect) : effects.remove(effect);
            _updateVisual(visualPreferences.copyWith(atmospheres: effects));
          },
        ),
      _settingRow(
        title: '命中闪光',
        subtitle: '短促色彩反馈，可关闭',
        leading: const Icon(Icons.flash_on_outlined),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: Jianghu.wellDecoration(context, radius: 6),
          child: DropdownButton<CombatFlash>(
            isExpanded: true,
            underline: const SizedBox.shrink(),
            dropdownColor: Jianghu.elevated(context),
            borderRadius: BorderRadius.circular(6),
            value: visualPreferences.flash,
            items: [
              for (final flash in CombatFlash.values)
                DropdownMenuItem(
                  value: flash,
                  child: Text(VisualPreferences.flashNames[flash]!),
                ),
            ],
            onChanged: (value) => value == null
                ? null
                : _updateVisual(visualPreferences.copyWith(flash: value)),
          ),
        ),
      ),
      SwitchListTile(
        title: const Text('启用命中闪光'),
        value: visualPreferences.flashEnabled,
        onChanged: (value) =>
            _updateVisual(visualPreferences.copyWith(flashEnabled: value)),
      ),
      SwitchListTile(
        title: const Text('命中震屏'),
        subtitle: const Text('小幅短震，不使用持续晃动'),
        value: visualPreferences.shakeEnabled,
        onChanged: (value) =>
            _updateVisual(visualPreferences.copyWith(shakeEnabled: value)),
      ),
    ],
  );
}
