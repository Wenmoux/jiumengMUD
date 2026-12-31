// [INPUT]: 工作台当前角色、GPS 面板与地图包交换窗口。
// [OUTPUT]: GPS 浮窗八向边框拉伸、拖动、放大还原、收起和导航停止键。
// [POS]: 工作台安全区内保存两种窗口的自由尺寸与位置。避让键盘与底栏。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceGps on _WorkspaceState {
  void _openGps() {
    if (!_gpsOpen) _refresh(() => _gpsOpen = true);
  }

  Widget _gpsFloatingLayer({required bool narrow}) {
    final session = widget.session;
    final gps = session.gps;
    return LayoutBuilder(
      builder: (context, bounds) {
        final viewport = bounds.biggest;
        final margin = narrow ? 6.0 : 10.0;
        const bottomBar = 54.0;
        final width = math.min(
          _gpsExpanded
              ? math.min(1080.0, viewport.width * (narrow ? .95 : .78))
              : narrow
              ? (viewport.width * .8).clamp(272.0, 308.0)
              : math.max(260.0, _rightRailWidth(viewport.width)),
          math.max(0.0, viewport.width - margin * 2),
        );
        final height = math.min(
          _gpsExpanded
              ? math.min(720.0, viewport.height * (narrow ? .72 : .76))
              : (viewport.height * (narrow ? .20 : .29)).clamp(
                  114.0,
                  narrow ? 164.0 : 196.0,
                ),
          math.max(0.0, viewport.height - margin - bottomBar),
        );
        final anchor = _gpsExpanded ? _gpsExpandedFrame : _gpsFrame;
        final available = Rect.fromLTRB(
          margin,
          margin,
          math.max(margin, viewport.width - margin),
          math.max(margin, viewport.height - bottomBar),
        );
        final minimum = Size(
          math.min(260.0, available.width),
          math.min(114.0, available.height),
        );
        final initialTop = switch (narrow) {
          true when viewport.height < 400 => margin,
          true =>
            _bulletinHeight(context, viewport.height < 570) +
                (viewport.height < 570 ? 45 : 51),
          false => widget.hideDesktopTopBar ? 181.0 : 219.0,
        };
        Rect bounded(Rect? frame) {
          final size = Size(
            (frame?.width ?? width).clamp(minimum.width, available.width),
            (frame?.height ?? height).clamp(minimum.height, available.height),
          );
          return Rect.fromLTWH(
            (frame?.left ?? available.right - size.width).clamp(
              available.left,
              available.right - size.width,
            ),
            (frame?.top ?? initialTop).clamp(
              available.top,
              available.bottom - size.height,
            ),
            size.width,
            size.height,
          );
        }

        return ValueListenableBuilder<Rect?>(
          valueListenable: anchor,
          child: DecoratedBox(
            key: const ValueKey('gps-dock'),
            decoration: Jianghu.panelDecoration(context),
            child: GpsPanel(
              key: ObjectKey(gps),
              gps: gps,
              expanded: _gpsExpanded,
              onToggleSize: () => _refresh(() => _gpsExpanded = !_gpsExpanded),
              onExit: (command) {
                if (session.activeGps == gps &&
                    session.canSend &&
                    !session.ansiLoginPending &&
                    gps.liveExits.contains(command) &&
                    session.exits
                            .where((exit) => exit.command == command)
                            .length ==
                        1) {
                  session.send(command);
                }
              },
              onDrag: (delta) {
                final origin = bounded(anchor.value);
                anchor.value = bounded(origin.shift(delta));
              },
              onClose: () => _refresh(() {
                _gpsOpen = false;
                _gpsExpanded = false;
              }),
              onTransfer: (context) => showGpsTransfer(context, gps),
              onRefresh: () {
                if (session.activeGps == gps &&
                    session.canSend &&
                    !session.ansiLoginPending) {
                  session.send('look');
                }
              },
            ),
          ),
          builder: (context, frame, panel) {
            final origin = bounded(frame);
            return Stack(
              children: [
                Positioned.fromRect(
                  rect: origin,
                  child: TextFieldTapRegion(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        panel!,
                        Positioned(
                          right: 1,
                          bottom: 1,
                          child: IgnorePointer(
                            child: Icon(
                              Icons.south_east,
                              size: 10,
                              color: Jianghu.gold(context),
                            ),
                          ),
                        ),
                        _GpsResizeEdges(
                          frame: origin,
                          available: available,
                          minimum: minimum,
                          onResize: (next) => anchor.value = next,
                        ),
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

  Widget _gpsButton() {
    final gps = _gpsOpen ? widget.session.gps : widget.session.activeGps;
    Widget chip() {
      final walking = gps?.navigating == true;
      final entry = Tooltip(
        message: 'GPS · 搜索、采集与标注',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _openGps,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Text(
                gps?.recording == true ? '录·GPS' : 'GPS',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: walking
                      ? Jianghu.cinnabar(context)
                      : Jianghu.gold(context),
                ),
              ),
            ),
          ),
        ),
      );
      if (!walking || _gpsOpen) return entry;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          entry,
          IconButton(
            tooltip: '停止导航',
            onPressed: gps!.stop,
            icon: const Icon(Icons.stop_circle_outlined),
            iconSize: 18,
            color: Jianghu.cinnabar(context),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 26),
          ),
        ],
      );
    }

    return gps == null
        ? chip()
        : ListenableBuilder(listenable: gps, builder: (_, _) => chip());
  }
}

class _GpsResizeEdges extends StatelessWidget {
  const _GpsResizeEdges({
    required this.frame,
    required this.available,
    required this.minimum,
    required this.onResize,
  });

  final Rect frame, available;
  final Size minimum;
  final ValueChanged<Rect> onResize;
  static const edgeWidth = 6.0;
  static const cornerWidth = 12.0;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      for (final (name, alignment, cursor) in [
        ('left', Alignment.centerLeft, SystemMouseCursors.resizeLeftRight),
        ('right', Alignment.centerRight, SystemMouseCursors.resizeLeftRight),
        ('top', Alignment.topCenter, SystemMouseCursors.resizeUpDown),
        ('bottom', Alignment.bottomCenter, SystemMouseCursors.resizeUpDown),
        (
          'top-left',
          Alignment.topLeft,
          SystemMouseCursors.resizeUpLeftDownRight,
        ),
        (
          'top-right',
          Alignment.topRight,
          SystemMouseCursors.resizeUpRightDownLeft,
        ),
        (
          'bottom-left',
          Alignment.bottomLeft,
          SystemMouseCursors.resizeUpRightDownLeft,
        ),
        (
          'bottom-right',
          Alignment.bottomRight,
          SystemMouseCursors.resizeUpLeftDownRight,
        ),
      ])
        Positioned(
          left: alignment.x < 0
              ? 0
              : alignment.x == 0
              ? cornerWidth
              : null,
          right: alignment.x > 0
              ? 0
              : alignment.x == 0
              ? cornerWidth
              : null,
          top: alignment.y < 0
              ? 0
              : alignment.y == 0
              ? cornerWidth
              : null,
          bottom: alignment.y > 0
              ? 0
              : alignment.y == 0
              ? cornerWidth
              : null,
          width: alignment.x == 0
              ? null
              : alignment.y == 0
              ? edgeWidth
              : cornerWidth,
          height: alignment.y == 0
              ? null
              : alignment.x == 0
              ? edgeWidth
              : cornerWidth,
          child: _GpsResizeHandle(
            key: ValueKey('gps-resize-$name'),
            frame: frame,
            available: available,
            minimum: minimum,
            alignment: alignment,
            cursor: cursor,
            onResize: onResize,
          ),
        ),
    ],
  );
}

class _GpsResizeHandle extends StatefulWidget {
  const _GpsResizeHandle({
    super.key,
    required this.frame,
    required this.available,
    required this.minimum,
    required this.alignment,
    required this.cursor,
    required this.onResize,
  });

  final Rect frame, available;
  final Size minimum;
  final Alignment alignment;
  final MouseCursor cursor;
  final ValueChanged<Rect> onResize;

  @override
  State<_GpsResizeHandle> createState() => _GpsResizeHandleState();
}

class _GpsResizeHandleState extends State<_GpsResizeHandle> {
  int? pointer;
  late Offset start;
  late Rect initial;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.cursor,
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (pointer != null || event.buttons != kPrimaryButton) return;
        pointer = event.pointer;
        start = event.position;
        initial = widget.frame;
      },
      onPointerMove: (event) {
        if (pointer != event.pointer) return;
        final delta = event.position - start;
        final bounds = widget.available;
        final min = widget.minimum;
        final alignment = widget.alignment;
        widget.onResize(
          Rect.fromLTRB(
            alignment.x < 0
                ? (initial.left + delta.dx).clamp(
                    bounds.left,
                    initial.right - min.width,
                  )
                : initial.left,
            alignment.y < 0
                ? (initial.top + delta.dy).clamp(
                    bounds.top,
                    initial.bottom - min.height,
                  )
                : initial.top,
            alignment.x > 0
                ? (initial.right + delta.dx).clamp(
                    initial.left + min.width,
                    bounds.right,
                  )
                : initial.right,
            alignment.y > 0
                ? (initial.bottom + delta.dy).clamp(
                    initial.top + min.height,
                    bounds.bottom,
                  )
                : initial.bottom,
          ),
        );
      },
      onPointerUp: (event) {
        if (pointer == event.pointer) pointer = null;
      },
      onPointerCancel: (event) {
        if (pointer == event.pointer) pointer = null;
      },
      child: const SizedBox.expand(),
    ),
  );
}
