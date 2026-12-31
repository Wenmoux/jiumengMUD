// [INPUT]: 共享会话的 011 地图、房间代次与当前 003 出口。
// [OUTPUT]: 方框房间、正交连线、当前位置首屏定位和可点击路线。
// [POS]: 互动信笺的地图正文；只画服务端给出的拓扑，不猜测可走方向。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _RegionMapView extends StatefulWidget {
  const _RegionMapView(this.session, this.event, {super.key});

  final GameSession session;
  final GameEvent event;

  @override
  State<_RegionMapView> createState() => _RegionMapViewState();
}

class _RegionMapViewState extends State<_RegionMapView> {
  late final map = parseZjRegionMap(widget.event.text);
  TransformationController? camera;
  RegionRoom? selected;

  @override
  void dispose() {
    camera?.dispose();
    super.dispose();
  }

  bool get fresh =>
      widget.session.roomRevision == widget.session.mapRoomRevision &&
      identical(widget.event, widget.session.panel);

  void send(String command) {
    if (!fresh) return;
    if (widget.session.send(command)) widget.session.dismissPanel();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final region = map;
    final current = region?.current;
    if (region == null || current == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: GameRichText(
            widget.event.text,
            onCommand: fresh ? send : null,
            softWrap: false,
            selectable: false,
          ),
        ),
      );
    }

    final minX = region.rooms.map((room) => room.x).reduce(math.min);
    final maxX = region.rooms.map((room) => room.x).reduce(math.max);
    final minY = region.rooms.map((room) => room.y).reduce(math.min);
    final maxY = region.rooms.map((room) => room.y).reduce(math.max);
    const cellWidth = 116.0, cellHeight = 70.0, roomHeight = 40.0;
    const roomWidth = 108.0;
    final width = (maxX - minX) * cellWidth / 2 + roomWidth + 32;
    final height = (maxY - minY + 1) * cellHeight + 24;
    Offset point(RegionRoom room) => Offset(
      16 + (room.x - minX) * cellWidth / 2 + roomWidth / 2,
      12 + (room.y - minY) * cellHeight + roomHeight / 2,
    );
    final target = selected;
    final route = target == null ? null : region.route(target);
    final next = fresh && route != null && route.unique && route.path.length > 1
        ? route.path[1]
        : null;
    final exit = next == null
        ? null
        : region.exitTo(next, widget.session.room, widget.session.exits);
    final graph = SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RegionLinks([
                for (final (a, b) in region.edges)
                  (point(a), point(b), roomWidth, roomHeight),
              ], Jianghu.gold(context).withValues(alpha: .55)),
            ),
          ),
          for (final room in region.rooms)
            Positioned(
              left: point(room).dx - roomWidth / 2,
              top: point(room).dy - roomHeight / 2,
              width: roomWidth,
              height: roomHeight,
              child: Semantics(
                button: true,
                selected: room == target,
                label: '${room.name}${room.here ? '，当前位置' : ''}',
                child: Material(
                  color: room == target
                      ? scheme.secondaryContainer
                      : room.here
                      ? Jianghu.cinnabar(context).withValues(alpha: .14)
                      : Jianghu.raised(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3),
                    side: BorderSide(
                      color: room.here
                          ? Jianghu.cinnabar(context)
                          : room == target
                          ? scheme.secondary
                          : Jianghu.line(context),
                      width: room.here || room == target ? 1.5 : 1,
                    ),
                  ),
                  child: InkWell(
                    onTap: () => setState(() => selected = room),
                    borderRadius: BorderRadius.circular(3),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: room.here ? 13 : 6,
                            ),
                            child: Text(
                              room.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: room.here || room == target
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: room.special && !room.here
                                    ? Jianghu.gold(context)
                                    : Jianghu.ink(context),
                                fontFamilyFallback: Jianghu.serif,
                              ),
                            ),
                          ),
                        ),
                        if (room.here)
                          Positioned(
                            right: 3,
                            top: 3,
                            child: Container(
                              width: 5,
                              height: 5,
                              color: Jianghu.cinnabar(context),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, bounds) {
              if (bounds.maxWidth <= 0 || bounds.maxHeight <= 0) {
                return const SizedBox.shrink();
              }
              final fit = math.min(
                bounds.maxWidth / width,
                bounds.maxHeight / height,
              );
              final scale = fit.clamp(.8, 1.0);
              final here = point(current);
              double offset(double view, double mapSize, double position) {
                final spare = view - mapSize * scale;
                return spare >= 0
                    ? spare / 2
                    : (view / 2 - position * scale).clamp(spare, 0.0);
              }

              camera ??= TransformationController(
                Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(
                  offset(bounds.maxWidth, width, here.dx),
                  offset(bounds.maxHeight, height, here.dy),
                  0,
                ),
              );
              return InteractiveViewer(
                transformationController: camera,
                constrained: false,
                minScale: .45,
                maxScale: 2.5,
                boundaryMargin: const EdgeInsets.all(48),
                child: graph,
              );
            },
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Jianghu.recessed(context),
            border: Border(top: BorderSide(color: Jianghu.line(context))),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(
                  Icons.near_me_outlined,
                  size: 16,
                  color: Jianghu.gold(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    !fresh
                        ? '位置已改变，请重新打开舆图。'
                        : target == null
                        ? '双指或滚轮缩放 · 点击地名查看路线'
                        : target.here
                        ? '${target.name} · 你在这里'
                        : route == null
                        ? '${target.name} · 地图未显示相连路线'
                        : '${route.path.map((room) => room.name).join(' → ')}'
                              '${route.unique ? '' : ' · 有多条近路'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (exit != null)
                  Flexible(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final latest = region.exitTo(
                          next!,
                          widget.session.room,
                          widget.session.exits,
                        );
                        if (latest?.command == exit.command) send(exit.command);
                      },
                      icon: const Icon(Icons.east, size: 16),
                      label: Text(
                        next == target ? '前往此处' : '先往${next!.name}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RegionLinks extends CustomPainter {
  const _RegionLinks(this.edges, this.color);
  final List<(Offset, Offset, double, double)> edges;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1.15
      ..style = PaintingStyle.stroke;
    for (final (a, b, width, height) in edges) {
      final dx = (a.dx - b.dx).abs(), dy = (a.dy - b.dy).abs();
      final start = Offset(
        a.dx + (b.dx - a.dx).sign * (dx > 0 ? width / 2 : 0),
        a.dy + (b.dy - a.dy).sign * (dy > 0 ? height / 2 : 0),
      );
      final end = Offset(
        b.dx - (b.dx - a.dx).sign * (dx > 0 ? width / 2 : 0),
        b.dy - (b.dy - a.dy).sign * (dy > 0 ? height / 2 : 0),
      );
      if (dx == 0 || dy == 0) {
        canvas.drawLine(start, end, pen);
      } else {
        final middle = Offset(end.dx, start.dy);
        canvas.drawPath(
          Path()
            ..moveTo(start.dx, start.dy)
            ..lineTo(middle.dx, middle.dy)
            ..lineTo(end.dx, end.dy),
          pen,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_RegionLinks oldDelegate) =>
      oldDelegate.color != color || !listEquals(oldDelegate.edges, edges);
}
