// [INPUT]: GPS 城市、房间坐标、20 枚可扩展标记索引、连线、候选位置与路线。
// [OUTPUT]: 方案三「宋刻线装」（明色）与方案四「青绿金线」（暗色）分层路网画布、悬停摘要气泡、跨区路标与选点建房回调。
// [POS]: GPS 面板按可见网格创建地点控件。调整窗口与切换大小窗时保持视野中心和比例。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'gps_panel.dart';

const _cellWidth = 97.0;
const _cellHeight = 49.0;
const _nodeWidth = 78.0;
const _nodeHeight = 31.0;

class _Grid {
  _Grid(GpsAtlas atlas, String area, this.floor) {
    for (final room in atlas.rooms.values) {
      if (room.area != area) continue;
      (layers[room.floor] ??= []).add(room);
    }

    // 同层路与坡道在一张图中连续显示。仅投影连通地点，保留原始楼层和坐标。
    for (final edge in atlas.edges.values) {
      if (edge.status == 'disabled') continue;
      final from = atlas.rooms[edge.from]!;
      if (from.area != area) continue;
      final to = atlas.rooms[edge.to]!;
      if (to.area != area ||
          (from.floor != to.floor && !GpsEdge.isSlope(edge.command))) {
        cross.add(edge.from);
        continue;
      }
      (links[edge.from] ??= []).add(edge);
      (links[edge.to] ??= []).add(edge);
    }
    final queue = [for (final room in layers[floor] ?? <GpsRoom>[]) room.id];
    final projected = queue.toSet();
    for (var i = 0; i < queue.length; i++) {
      final id = queue[i];
      for (final edge in links[id] ?? const <GpsEdge>[]) {
        final neighbor = edge.from == id ? edge.to : edge.from;
        if (projected.add(neighbor)) queue.add(neighbor);
      }
    }
    final nextFree = <(int, int), (int, int)>{};
    for (final room in atlas.rooms.values) {
      if (!projected.contains(room.id)) continue;
      final original = (room.x, room.y);
      var cell = nextFree[original] ?? original;
      while (layer.containsKey(cell)) {
        cell = (cell.$1 + 1, cell.$2);
      }
      nextFree[original] = (cell.$1 + 1, cell.$2);
      layer[cell] = room;
      cells[room.id] = cell;
      left = math.min(left, cell.$1 - 2);
      top = math.min(top, cell.$2 - 2);
      right = math.max(right, cell.$1 + 2);
      bottom = math.max(bottom, cell.$2 + 2);
    }
  }

  final int floor;
  final layers = <int, List<GpsRoom>>{};
  final layer = <(int, int), GpsRoom>{};
  final cells = <String, (int, int)>{};
  final links = <String, List<GpsEdge>>{};
  final cross = <String>{};
  int left = -2, top = -2, right = 2, bottom = 2;

  Offset point(String? id) {
    final cell = cells[id] ?? (0, 0);
    return Offset((cell.$1 - left) * _cellWidth, (cell.$2 - top) * _cellHeight);
  }

  (int, int) cellAt(Offset point) => (
    left + (point.dx / _cellWidth).round(),
    top + (point.dy / _cellHeight).round(),
  );

  Iterable<GpsRoom> visible(Rect viewport) sync* {
    final start = cellAt(viewport.topLeft);
    final end = cellAt(viewport.bottomRight);
    for (var column = start.$1; column <= end.$1; column++) {
      for (var row = start.$2; row <= end.$2; row++) {
        final room = layer[(column, row)];
        if (room != null) yield room;
      }
    }
  }
}

class _GpsCanvas extends StatefulWidget {
  const _GpsCanvas({
    super.key,
    required this.atlas,
    required this.area,
    required this.onNote,
    required this.current,
    required this.selected,
    required this.candidates,
    required this.route,
    required this.focusRevision,
    required this.onSelect,
    required this.onAdd,
    required this.markerIndex,
    required this.enabledMarkers,
    required this.palette,
    this.showCardinals = false,
    this.highlightRooms = const {},
    this.showAllInferredEdges = false,
    this.onNavigate,
  });

  final GpsAtlas atlas;
  final String area;
  final ValueChanged<GpsRoom>? onNote;
  final GpsRoom? current;
  final GpsRoom? selected;
  final Set<String> candidates;
  final List<GpsEdge> route;
  final int focusRevision;
  final ValueChanged<String> onSelect;
  final ValueChanged<(int, int, int)>? onAdd;
  final GpsAtlasMarkerIndex markerIndex;
  final Set<String> enabledMarkers;
  final GpsMapPalette palette;
  final bool showCardinals;
  final Set<String> highlightRooms;
  final bool showAllInferredEdges;
  final ValueChanged<String>? onNavigate;

  @override
  State<_GpsCanvas> createState() => _GpsCanvasState();
}

class _GpsCanvasState extends State<_GpsCanvas> {
  late _Grid grid = _Grid(widget.atlas, widget.area, _target?.floor ?? 0);
  final camera = TransformationController();
  Size? viewport;
  String? _hoveredId;
  String? _lastTapId;
  DateTime? _lastTapAt;

  GpsRoom? get _target =>
      widget.selected ??
      (widget.current?.area == widget.area ? widget.current : null) ??
      widget.atlas.rooms.values
          .where((room) => room.area == widget.area)
          .firstOrNull;

  @override
  void didUpdateWidget(_GpsCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final refocus =
        oldWidget.focusRevision != widget.focusRevision ||
        oldWidget.area != widget.area ||
        oldWidget.selected?.id != widget.selected?.id ||
        widget.selected == null && oldWidget.current != widget.current ||
        oldWidget.atlas != widget.atlas &&
            !widget.atlas.rooms.values.any(
              (room) => room.area == widget.area && room.floor == grid.floor,
            );
    final floor = refocus ? _target?.floor ?? 0 : grid.floor;
    if (oldWidget.atlas != widget.atlas ||
        oldWidget.area != widget.area ||
        floor != grid.floor) {
      grid = _Grid(widget.atlas, widget.area, floor);
    }
    if (refocus) viewport = null;
  }

  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  void _center(Size size, Offset point, double scale) {
    final offset = size.center(Offset.zero) - point * scale;
    camera.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(offset.dx, offset.dy, 0);
  }

  void _zoom(double factor) {
    final size = viewport;
    if (size == null) return;
    _center(
      size,
      camera.toScene(size.center(Offset.zero)),
      (camera.value.entry(0, 0) * factor).clamp(.45, 2.5),
    );
  }

  void _fitArea() {
    final size = viewport;
    if (size == null || grid.cells.isEmpty) return;
    var minX = double.infinity;
    var maxX = -double.infinity;
    var minY = double.infinity;
    var maxY = -double.infinity;
    for (final id in grid.cells.keys) {
      final pt = grid.point(id);
      minX = math.min(minX, pt.dx - _nodeWidth / 2);
      maxX = math.max(maxX, pt.dx + _nodeWidth / 2);
      minY = math.min(minY, pt.dy - _nodeHeight / 2);
      maxY = math.max(maxY, pt.dy + _nodeHeight / 2);
    }
    final contentW = math.max(_nodeWidth * 2, maxX - minX + 48);
    final contentH = math.max(_nodeHeight * 2, maxY - minY + 72);
    final scale = math
        .min(size.width / contentW, size.height / contentH)
        .clamp(0.45, 1.35);
    _center(size, Offset((minX + maxX) / 2, (minY + maxY) / 2), scale);
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route.map((edge) => edge.id).toSet();
    final p = widget.palette;
    final hoveredRoom = _hoveredId == null
        ? null
        : widget.atlas.rooms[_hoveredId];

    return ColoredBox(
      color: p.paper,
      child: LayoutBuilder(
        builder: (context, bounds) {
          if (viewport != bounds.biggest) {
            final previous = viewport;
            viewport = bounds.biggest;
            final room = grid.floor == _target?.floor
                ? _target
                : grid.layers[grid.floor]?.firstOrNull;
            _center(
              viewport!,
              previous == null
                  ? grid.point(room?.id)
                  : camera.toScene(previous.center(Offset.zero)),
              previous == null
                  ? math
                        .min(bounds.maxHeight / 136, bounds.maxWidth / 284)
                        .clamp(.67, 1.0)
                  : camera.value.entry(0, 0),
            );
          }
          return Stack(
            children: [
              // 方案三「宋刻线装」淡云纹水纹 / 方案四「青绿金线」远山单线背景
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _GpsCanvasBackdropPainter(p)),
                ),
              ),
              InteractiveViewer.builder(
                transformationController: camera,
                minScale: .45,
                maxScale: 2.5,
                boundaryMargin: const EdgeInsets.all(double.infinity),
                builder: (context, quad) {
                  final rect = Rect.fromLTRB(
                    quad.point0.x,
                    quad.point0.y,
                    quad.point2.x,
                    quad.point2.y,
                  );
                  final rooms = grid.visible(rect.inflate(_cellWidth)).toList();
                  final lines = <GpsEdge>{
                    for (final room in rooms) ...?grid.links[room.id],
                  };
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPressStart: widget.onAdd == null
                        ? null
                        : (details) {
                            final cell = grid.cellAt(details.localPosition);
                            if (grid.layer[cell] == null) {
                              widget.onAdd!((cell.$1, cell.$2, grid.floor));
                            }
                          },
                    child: SizedBox(
                      width: (grid.right - grid.left) * _cellWidth,
                      height: (grid.bottom - grid.top) * _cellHeight,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _Lines(
                                grid,
                                lines,
                                route,
                                p,
                                focusRooms: {
                                  ?widget.selected?.id,
                                  ?_hoveredId,
                                  ?widget.current?.id,
                                  ...widget.highlightRooms,
                                },
                                showAllInferred: widget.showAllInferredEdges,
                              ),
                            ),
                          ),
                          for (final edge in lines)
                            if (GpsEdge.isSlope(edge.command))
                              _slopeLabel(edge, route.contains(edge.id), p),
                          for (final edge in lines)
                            if (edge.requiresManualConfirmation &&
                                widget.enabledMarkers.contains('mechanism'))
                              _mechanismBadge(edge, p),
                          for (final room in rooms) _node(room, p),
                        ],
                      ),
                    ),
                  );
                },
              ),
              if (widget.showCardinals) ...[
                _cardinal('北', Alignment.topCenter, p),
                _cardinal('南', Alignment.bottomCenter, p),
                _cardinal('西', Alignment.centerLeft, p),
                _cardinal('东', Alignment.centerRight, p),
                Positioned(
                  right: 10,
                  top: bounds.maxWidth < 500 ? 36 : 8,
                  child: _zoomHud(p),
                ),
              ],
              // 桌面悬停浮窗（对标剑三「驿站马 <交通>」轻浮窗）
              if (hoveredRoom != null && widget.showCardinals)
                Positioned(
                  left: 10,
                  top: 10,
                  child: IgnorePointer(
                    child: _HoverRoomCard(
                      room: hoveredRoom,
                      atlas: widget.atlas,
                      markerIndex: widget.markerIndex,
                      palette: p,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _zoomHud(GpsMapPalette p) => ValueListenableBuilder<Matrix4>(
    valueListenable: camera,
    builder: (_, matrix, _) {
      final pct = (matrix.entry(0, 0) * 100).round();
      return Container(
        key: const ValueKey('gps-zoom-hud'),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: p.surface.withValues(alpha: p.dark ? .90 : .94),
          borderRadius: BorderRadius.circular(p.isSongWoodblock ? 3 : 5),
          border: Border.all(color: p.line, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            Text(
              '$pct%',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: p.muted,
              ),
            ),
            InkWell(
              key: const ValueKey('gps-fit-area-btn'),
              onTap: _fitArea,
              borderRadius: BorderRadius.circular(3),
              child: Tooltip(
                message: '适配全图',
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.fit_screen_outlined,
                    size: 13.5,
                    color: p.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _cardinal(String text, Alignment alignment, GpsMapPalette p) =>
      Positioned.fill(
        child: IgnorePointer(
          child: Align(
            alignment: alignment,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.muted.withValues(alpha: .55),
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
            ),
          ),
        ),
      );

  void _changeFloor(int level) => setState(() {
    grid = _Grid(widget.atlas, widget.area, level);
    viewport = null;
  });

  Widget _slopeLabel(GpsEdge edge, bool active, GpsMapPalette p) {
    final from = grid.point(edge.from);
    final to = grid.point(edge.to);
    final middle = (from + to) / 2;
    final command = GpsEdge.canonical(edge.command);
    // 往返方向各占线的一侧，给线上的箭头留出空位。
    final side = command.endsWith('down') ? 1.0 : -1.0;
    final position =
        middle +
        (from.dy == to.dy ? Offset(0, side * 13) : Offset(side * 18, 0));
    return Positioned(
      left: position.dx - 12,
      top: position.dy - 7,
      width: 24,
      height: 14,
      child: IgnorePointer(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            ansiDirectionLabels[command] ?? command,
            style: TextStyle(
              fontSize: 11,
              height: 1,
              color: active ? p.route : p.ink,
            ),
          ),
        ),
      ),
    );
  }

  Widget _mechanismBadge(GpsEdge edge, GpsMapPalette p) {
    final middle = (grid.point(edge.from) + grid.point(edge.to)) / 2;
    return Positioned(
      left: middle.dx - 7,
      top: middle.dy - 7,
      width: 14,
      height: 14,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: p.paper,
            shape: BoxShape.circle,
            border: Border.all(color: p.gold, width: 0.9),
          ),
          alignment: Alignment.center,
          child: Icon(Icons.lock_outline, size: 9, color: p.gold),
        ),
      ),
    );
  }

  Widget _node(GpsRoom room, GpsMapPalette p) {
    final point = grid.point(room.id);
    final here = widget.current?.id == room.id;
    final selected = widget.selected?.id == room.id;
    final highlighted = widget.highlightRooms.contains(room.id);
    final candidate =
        widget.current == null && widget.candidates.contains(room.id);
    final mapOnly = room.status == 'map-only';

    // 1. 优先展示设施印记（驿/渡/店/派），保持既有交互与语义稳定；
    // 2. 再按启用滤镜附加扩展图标（草/矿/任/险/首/秘/功/信等，上限 2 枚避免遮字）。
    final activeFacilityDefs = <GpsMarkerDef>[];
    final extraDefs = <GpsMarkerDef>[];
    for (final def in widget.markerIndex.markersOf(room.id)) {
      if (!widget.enabledMarkers.contains(def.id)) continue;
      if (def.facility != null) {
        activeFacilityDefs.add(def);
      } else if (def.id != 'portal' && def.id != 'stairs' && extraDefs.length < 2) {
        extraDefs.add(def);
      }
    }

    final badges = <Widget>[
      if (here) Icon(Icons.my_location, size: 11, color: p.route),
      if (candidate) Icon(Icons.help_outline, size: 11, color: p.gold),
      for (final def in activeFacilityDefs)
        GpsMarkerBadge(def: def, palette: p, size: _FacilitySeal.size),
      for (final def in extraDefs)
        GpsMarkerBadge(
          def: def,
          palette: p,
          size: _FacilitySeal.size - 1,
          preferIcon: true,
        ),
    ];
    final badgeWidth = _FacilitySeal.size * (badges.length > 2 ? 2 : 1);

    final borderColor = here
        ? p.route
        : highlighted
        ? (p.isSongWoodblock ? p.vermilion : p.gold)
        : selected
        ? (p.isSongWoodblock ? p.vermilion : p.gold)
        : mapOnly
        ? p.roadMuted
        : (p.isSongWoodblock
              ? p.ink.withValues(alpha: .78)
              : p.frameOuter.withValues(alpha: .74));

    final fillColor = selected || highlighted
        ? Color.alphaBlend(
            (p.isSongWoodblock ? p.vermilion : p.gold).withValues(
              alpha: p.dark ? (highlighted ? .26 : .18) : (highlighted ? .16 : .10),
            ),
            p.surface,
          )
        : mapOnly
        ? p.paper.withValues(alpha: .88)
        : p.surface;

    return Positioned(
      left: point.dx - _nodeWidth / 2,
      top: point.dy - _nodeHeight / 2,
      width: _nodeWidth,
      height: _nodeHeight,
      child: MouseRegion(
        onEnter: (_) {
          if (widget.showCardinals && _hoveredId != room.id) {
            setState(() => _hoveredId = room.id);
          }
        },
        onExit: (_) {
          if (_hoveredId == room.id) setState(() => _hoveredId = null);
        },
        child: Semantics(
          button: true,
          selected: selected,
          label: [
            _place(room),
            for (final item in room.facilities)
              item == GpsFacility.sect
                  ? '${item.label} ${room.sect}'
                  : item.label,
            if (here) '当前位置',
            if (candidate) '候选',
          ].join('，'),
          child: Container(
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: BorderRadius.circular(p.isSongWoodblock ? 2 : 5),
              border: Border.all(
                color: borderColor,
                width: here || selected || highlighted ? 1.65 : 0.95,
              ),
              boxShadow: [
                if (here || selected || highlighted)
                  BoxShadow(
                    color: (here
                            ? p.route
                            : (p.isSongWoodblock ? p.vermilion : p.gold))
                        .withValues(alpha: p.dark ? .36 : .22),
                    blurRadius: highlighted ? 8 : 6,
                  )
                else if (!p.isSongWoodblock)
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .22),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
              ],
            ),
            // 方案三「宋刻线装」内细线双框效果
            padding: p.isSongWoodblock ? const EdgeInsets.all(1.5) : EdgeInsets.zero,
            child: DecoratedBox(
              decoration: p.isSongWoodblock
                  ? BoxDecoration(
                      border: Border.all(
                        color: borderColor.withValues(alpha: .30),
                        width: 0.6,
                      ),
                    )
                  : const BoxDecoration(),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: ValueKey('gps-room-${room.id}'),
                  onTap: () {
                    final now = DateTime.now();
                    final isDouble =
                        widget.onNavigate != null &&
                        _lastTapId == room.id &&
                        _lastTapAt != null &&
                        now.difference(_lastTapAt!) <
                            const Duration(milliseconds: 360);
                    _lastTapId = room.id;
                    _lastTapAt = now;
                    if (isDouble) {
                      widget.onNavigate!(room.id);
                    } else {
                      widget.onSelect(room.id);
                    }
                  },
                  onLongPress: widget.onNote == null
                      ? null
                      : () => widget.onNote!(room),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (badges.isNotEmpty)
                        Positioned(
                          left: 2,
                          top: 0,
                          bottom: 0,
                          width: badgeWidth,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                for (var i = 0; i < badges.length; i += 2)
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: badges.skip(i).take(2).toList(),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      Padding(
                        padding: EdgeInsets.only(
                          left: badges.isEmpty ? 4 : badgeWidth + 5,
                          right:
                              room.note.isNotEmpty || grid.cross.contains(room.id)
                              ? 12
                              : 4,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            room.name,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12,
                              color: mapOnly ? p.muted : p.ink,
                              fontFamilyFallback: Jianghu.serif,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (room.note.isNotEmpty)
                        Positioned(
                          right: 1,
                          top: 1,
                          child: Icon(
                            Icons.bookmark,
                            size: 10.5,
                            color: p.gold,
                          ),
                        ),
                      if (grid.cross.contains(room.id))
                        Positioned(
                          right: 1,
                          bottom: 1,
                          child: Icon(
                            widget.markerIndex.crossAreaRoomIds.contains(room.id)
                                ? Icons.signpost_outlined
                                : Icons.layers_outlined,
                            size: 10.5,
                            color: widget.markerIndex.crossAreaRoomIds
                                    .contains(room.id)
                                ? p.jade
                                : p.muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HoverRoomCard extends StatelessWidget {
  const _HoverRoomCard({
    required this.room,
    required this.atlas,
    required this.markerIndex,
    required this.palette,
  });

  final GpsRoom room;
  final GpsAtlas atlas;
  final GpsAtlasMarkerIndex markerIndex;
  final GpsMapPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final portals = markerIndex.crossAreaTargets[room.id];
    final markers = markerIndex.markersOf(room.id).take(4).toList();
    return Container(
      constraints: const BoxConstraints(maxWidth: 224),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: p.tooltipBg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: p.gold.withValues(alpha: .55), width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          Text(
            '${room.name} (${room.x}, ${room.y})',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: p.gold,
              fontFamilyFallback: Jianghu.serif,
            ),
          ),
          if (markers.isNotEmpty)
            Text(
              markers.map((m) => m.label).join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: p.jade),
            ),
          if (portals != null && portals.isNotEmpty)
            Text(
              '通往：${portals.join('、')}',
              style: TextStyle(fontSize: 10, color: p.tooltipInk),
            ),
          if (room.rides.isNotEmpty)
            Text(
              '驿站直达：${room.rides.map((id) => atlas.rooms[id]?.name ?? id).take(4).join('、')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: p.tooltipInk),
            ),
          if (room.people.isNotEmpty)
            Text(
              'NPC：${room.people.map((e) => e.name).take(3).join('、')}${room.people.length > 3 ? '…' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                color: p.tooltipInk.withValues(alpha: .88),
              ),
            ),
          if (room.items.isNotEmpty)
            Text(
              '资源/物品：${room.items.map((e) => e.name).take(3).join('、')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                color: p.tooltipInk.withValues(alpha: .88),
              ),
            ),
          if (room.hazard != null && room.hazard!.detail.isNotEmpty)
            Text(
              '险境：${room.hazard!.detail}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: p.vermilion),
            ),
          if (room.note.isNotEmpty)
            Text(
              '备注：${room.note}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: p.gold),
            ),
        ],
      ),
    );
  }
}

class _GpsCanvasBackdropPainter extends CustomPainter {
  const _GpsCanvasBackdropPainter(this.p);

  final GpsMapPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = p.line.withValues(alpha: p.dark ? .14 : .32)
      ..strokeWidth = 0.6;
    const step = 36.0;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (p.isSongWoodblock) {
      // 方案三「宋刻线装」左上/右下极淡古籍云纹线条
      final inkLine = Paint()
        ..color = p.ink.withValues(alpha: .10)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      final cloud = Path()
        ..moveTo(14, 24)
        ..quadraticBezierTo(24, 14, 34, 22)
        ..quadraticBezierTo(44, 16, 52, 24)
        ..quadraticBezierTo(34, 29, 14, 24);
      canvas.drawPath(cloud, inkLine);
      final wave = Path()
        ..moveTo(size.width - 68, size.height - 18)
        ..quadraticBezierTo(
          size.width - 52,
          size.height - 26,
          size.width - 36,
          size.height - 18,
        )
        ..quadraticBezierTo(
          size.width - 22,
          size.height - 12,
          size.width - 10,
          size.height - 20,
        );
      canvas.drawPath(wave, inkLine);
    } else {
      // 方案四「青绿金线」底缘两笔极淡青绿远山单线
      final mountain = Paint()
        ..color = p.jade.withValues(alpha: .14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      final ridge = Path()
        ..moveTo(0, size.height - 16)
        ..quadraticBezierTo(
          size.width * 0.18,
          size.height - 46,
          size.width * 0.36,
          size.height - 18,
        )
        ..quadraticBezierTo(
          size.width * 0.65,
          size.height - 6,
          size.width * 0.82,
          size.height - 38,
        )
        ..quadraticBezierTo(
          size.width * 0.92,
          size.height - 48,
          size.width,
          size.height - 20,
        );
      canvas.drawPath(ridge, mountain);
    }
  }

  @override
  bool shouldRepaint(covariant _GpsCanvasBackdropPainter old) =>
      old.p.dark != p.dark;
}

class _Lines extends CustomPainter {
  _Lines(
    this.grid,
    this.lines,
    this.route,
    this.p, {
    this.focusRooms = const {},
    this.showAllInferred = false,
  });

  final _Grid grid;
  final Set<GpsEdge> lines;
  final Set<String> route;
  final GpsMapPalette p;
  final Set<String> focusRooms;
  final bool showAllInferred;

  @override
  void paint(Canvas canvas, Size size) {
    final junctions = <Offset>{};
    for (final selected in [false, true]) {
      for (final edge in lines) {
        if (route.contains(edge.id) != selected) continue;
        // 避免未实走推演的跨多格长虚线交织成蛛网：跨距 > 3 格的未验证边默认仅在聚焦起点/终点或导航路线中绘出。
        if (!showAllInferred && !selected && !edge.verified) {
          final a = grid.cells[edge.from];
          final b = grid.cells[edge.to];
          if (a != null && b != null) {
            final gridDist = (a.$1 - b.$1).abs() + (a.$2 - b.$2).abs();
            if (gridDist > 3 &&
                !focusRooms.contains(edge.from) &&
                !focusRooms.contains(edge.to)) {
              continue;
            }
          }
        }
        final start = grid.point(edge.from);
        final delta = grid.point(edge.to) - start;
        if (delta.distance == 0) continue;
        final unit = delta / delta.distance;
        final inset =
            math.min(_nodeWidth / unit.dx.abs(), _nodeHeight / unit.dy.abs()) /
            2;
        final end = start + delta - unit * (inset + 2);
        final isCond = edge.requiresManualConfirmation;

        if (selected && p.isCeladonGold) {
          // 方案四：当前导航路线带微光晕
          final glow = Paint()
            ..color = p.route.withValues(alpha: .28)
            ..strokeWidth = 6.0
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(start, end, glow);
        }

        final color = selected
            ? p.route
            : isCond
            ? p.gold
            : edge.verified
            ? p.road.withValues(alpha: p.dark ? .72 : .64)
            : p.roadMuted.withValues(alpha: .65);
        final paint = Paint()
          ..color = color
          ..strokeWidth = selected
              ? 2.6
              : (p.isSongWoodblock ? 1.35 : 1.05);

        if (edge.verified && !isCond) {
          canvas.drawLine(start, end, paint);
        } else {
          final step = math.max(9.0, delta.distance / 100);
          for (
            var offset = inset;
            offset < delta.distance - inset;
            offset += step
          ) {
            canvas.drawLine(
              start + unit * offset,
              start + unit * (offset + step * .52),
              paint,
            );
          }
        }

        final side = Offset(-unit.dy, unit.dx) * (selected ? 4.2 : 3.4);
        canvas.drawLine(end, end - unit * 6.5 + side, paint);
        canvas.drawLine(end, end - unit * 6.5 - side, paint);

        if (p.isCeladonGold && !selected && delta.distance > 110) {
          junctions.add(start + delta * 0.5);
        }
      }
    }

    // 方案四「青绿金线」长连线中点小菱形点缀
    if (p.isCeladonGold && junctions.isNotEmpty) {
      final fill = Paint()..color = p.paper;
      final stroke = Paint()
        ..color = p.road.withValues(alpha: .78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      for (final c in junctions) {
        final d = Path()
          ..moveTo(c.dx, c.dy - 3.2)
          ..lineTo(c.dx + 3.2, c.dy)
          ..lineTo(c.dx, c.dy + 3.2)
          ..lineTo(c.dx - 3.2, c.dy)
          ..close();
        canvas.drawPath(d, fill);
        canvas.drawPath(d, stroke);
      }
    }
  }

  @override
  bool shouldRepaint(_Lines oldDelegate) => true;
}
