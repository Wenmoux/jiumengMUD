// [INPUT]: GpsAtlas 全图谱、标记索引、当前所在区域与双主题色板。
// [OUTPUT]: 「山河总览 · 世界拓扑图」：按 area 自动聚合区域竖匾、跨区驿道/渡船曲线、剑三式悬停区域摘要浮窗与图例。
// [POS]: 通用世界总览视图；零手绘贴图，适配任意 MUD 地图包与玩家从零实采的区域。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/gps_atlas.dart';
import 'gps_markers.dart';
import 'jianghu_ui.dart';

enum GpsWorldZoneType {
  safe('主城安全区'),
  sect('门派领地'),
  wild('野外区域'),
  hazard('险境警示'),
  reference('参考未采');

  const GpsWorldZoneType(this.label);
  final String label;

  Color colorFor(GpsMapPalette p) => switch (this) {
    GpsWorldZoneType.safe => p.indigo,
    GpsWorldZoneType.sect => p.jade,
    GpsWorldZoneType.wild => p.dark
        ? const Color(0xff79b879)
        : const Color(0xff4e7f52),
    GpsWorldZoneType.hazard => p.vermilion,
    GpsWorldZoneType.reference => p.gold,
  };
}

class GpsAreaSummary {
  const GpsAreaSummary({
    required this.area,
    required this.displayName,
    required this.zoneType,
    required this.totalRooms,
    required this.observedRooms,
    required this.stationCount,
    required this.ferryCount,
    required this.shopCount,
    required this.hazardCount,
    required this.taskNames,
    required this.resourceNames,
    required this.sectNames,
    required this.highlightShops,
    required this.bossCount,
    required this.dungeonCount,
    required this.sampleRoomId,
  });

  final String area;
  final String displayName;
  final GpsWorldZoneType zoneType;
  final int totalRooms;
  final int observedRooms;
  final int stationCount;
  final int ferryCount;
  final int shopCount;
  final int hazardCount;
  final List<String> taskNames;
  final List<String> resourceNames;
  final List<String> sectNames;
  final List<String> highlightShops;
  final int bossCount;
  final int dungeonCount;
  final String sampleRoomId;

  double get observedRatio =>
      totalRooms == 0 ? 0 : (observedRooms / totalRooms).clamp(0.0, 1.0);
}

class GpsWorldLink {
  const GpsWorldLink({
    required this.fromArea,
    required this.toArea,
    required this.isRide,
    required this.verified,
  });

  final String fromArea;
  final String toArea;
  final bool isRide;
  final bool verified;
}

class GpsWorldGraph {
  const GpsWorldGraph({
    required this.areas,
    required this.links,
    required this.positions,
  });

  final Map<String, GpsAreaSummary> areas;
  final List<GpsWorldLink> links;
  final Map<String, Offset> positions;

  static GpsWorldGraph build(
    GpsAtlas atlas,
    GpsAtlasMarkerIndex index, {
    String? focusArea,
  }) {
    final grouped = <String, List<GpsRoom>>{};
    for (final room in atlas.rooms.values) {
      (grouped[room.area] ??= []).add(room);
    }

    // 预统计每个区域的任务列表
    final tasksByArea = <String, Set<String>>{};
    for (final task in atlas.tasks) {
      for (final c in task.candidates) {
        final room = atlas.rooms[c.$1];
        final area = room?.area ?? c.$3;
        if (area.isNotEmpty || grouped.containsKey('')) {
          (tasksByArea[area] ??= {}).add(task.name);
        }
      }
    }

    final summaries = <String, GpsAreaSummary>{};
    for (final entry in grouped.entries) {
      final area = entry.key;
      final rooms = entry.value;
      var observed = 0;
      var stations = 0;
      var ferries = 0;
      var shops = 0;
      var hazards = 0;
      var bosses = 0;
      var dungeons = 0;
      final sects = <String>{};
      final shopPlaces = <String>{};
      final resources = <String>{};
      final taskSet = <String>{...?tasksByArea[area]};

      for (final room in rooms) {
        if (room.status == 'observed' || room.status == 'verified') {
          observed++;
        }
        if (room.facilities.contains(GpsFacility.station)) stations++;
        if (room.facilities.contains(GpsFacility.ferry)) ferries++;
        if (room.facilities.contains(GpsFacility.shop)) {
          shops++;
          if (shopPlaces.length < 5) shopPlaces.add(room.name);
        }
        if (room.sect.isNotEmpty) sects.add(room.sect);
        if (room.hazard != null && room.hazard!.detail.isNotEmpty) hazards++;
        for (final ref in room.researchRefs) {
          if (taskSet.length < 6) taskSet.add(ref.name);
        }
        for (final item in room.items) {
          if (resources.length < 6) resources.add(item.name);
        }
        final markers = index.markersOf(room.id);
        for (final m in markers) {
          if (m.id == 'boss') bosses++;
          if (m.id == 'dungeon') dungeons++;
          if ((m.id == 'herb' || m.id == 'ore' || m.id == 'gather') &&
              resources.length < 6) {
            resources.add(room.name);
          }
        }
      }

      final zoneType = observed == 0
          ? GpsWorldZoneType.reference
          : hazards > 0 || bosses > 0 || dungeons > 0
          ? GpsWorldZoneType.hazard
          : sects.isNotEmpty && shops <= 2
          ? GpsWorldZoneType.sect
          : (stations > 0 || shops >= 2 || rooms.length >= 16)
          ? GpsWorldZoneType.safe
          : GpsWorldZoneType.wild;

      summaries[area] = GpsAreaSummary(
        area: area,
        displayName: area.isEmpty ? '未分区' : area,
        zoneType: zoneType,
        totalRooms: rooms.length,
        observedRooms: observed,
        stationCount: stations,
        ferryCount: ferries,
        shopCount: shops,
        hazardCount: hazards,
        taskNames: taskSet.take(5).toList(),
        resourceNames: resources.take(6).toList(),
        sectNames: sects.take(4).toList(),
        highlightShops: shopPlaces.take(4).toList(),
        bossCount: bosses,
        dungeonCount: dungeons,
        sampleRoomId: rooms.first.id,
      );
    }

    // 聚合跨区连线（步行边界 + 驿站直达）
    final linkMap = <(String, String, bool), GpsWorldLink>{};
    void addLink(String a, String b, {required bool isRide, required bool verified}) {
      if (a == b || !summaries.containsKey(a) || !summaries.containsKey(b)) return;
      final ordered = a.compareTo(b) <= 0 ? (a, b) : (b, a);
      final key = (ordered.$1, ordered.$2, isRide);
      final prev = linkMap[key];
      if (prev == null || (!prev.verified && verified)) {
        linkMap[key] = GpsWorldLink(
          fromArea: ordered.$1,
          toArea: ordered.$2,
          isRide: isRide,
          verified: verified,
        );
      }
    }

    for (final edge in atlas.edges.values) {
      if (edge.status == 'disabled') continue;
      final from = atlas.rooms[edge.from];
      final to = atlas.rooms[edge.to];
      if (from != null && to != null && from.area != to.area) {
        addLink(from.area, to.area, isRide: edge.isRide, verified: edge.verified);
      }
    }
    for (final room in atlas.rooms.values) {
      for (final targetId in room.rides) {
        final target = atlas.rooms[targetId];
        if (target != null && target.area != room.area) {
          addLink(room.area, target.area, isRide: true, verified: true);
        }
      }
    }

    // 确定性同心环布局：中心放置当前所在区（或房间数最多的主城），外环按连通度有序排布。
    final orderedAreas = summaries.keys.toList()
      ..sort((a, b) {
        if (a == focusArea) return -1;
        if (b == focusArea) return 1;
        final cmp = summaries[b]!.totalRooms.compareTo(summaries[a]!.totalRooms);
        return cmp != 0 ? cmp : a.compareTo(b);
      });

    final positions = <String, Offset>{};
    if (orderedAreas.isNotEmpty) {
      positions[orderedAreas.first] = Offset.zero;
      var ring = 1;
      var cursor = 1;
      while (cursor < orderedAreas.length) {
        final capacity = ring == 1 ? 6 : ring * 6 + 2;
        final batch = orderedAreas.skip(cursor).take(capacity).toList();
        final rx = ring * 158.0;
        final ry = ring * 116.0;
        for (var i = 0; i < batch.length; i++) {
          final angle = -math.pi * 0.72 + (2 * math.pi * i / batch.length);
          positions[batch[i]] = Offset(
            math.cos(angle) * rx,
            math.sin(angle) * ry,
          );
        }
        cursor += batch.length;
        ring++;
      }
    }

    return GpsWorldGraph(
      areas: summaries,
      links: linkMap.values.toList(),
      positions: positions,
    );
  }
}

class GpsWorldView extends StatefulWidget {
  const GpsWorldView({
    super.key,
    required this.atlas,
    required this.markerIndex,
    required this.currentArea,
    required this.viewingArea,
    required this.palette,
    required this.onEnterArea,
  });

  final GpsAtlas atlas;
  final GpsAtlasMarkerIndex markerIndex;
  final String currentArea;
  final String viewingArea;
  final GpsMapPalette palette;
  final ValueChanged<String> onEnterArea;

  @override
  State<GpsWorldView> createState() => _GpsWorldViewState();
}

class _GpsWorldViewState extends State<GpsWorldView> {
  final _camera = TransformationController();
  String? _hoveredArea;
  String? _selectedArea;
  Size? _lastViewport;
  late GpsWorldGraph _graph = GpsWorldGraph.build(
    widget.atlas,
    widget.markerIndex,
    focusArea: widget.currentArea.isNotEmpty
        ? widget.currentArea
        : widget.viewingArea,
  );

  @override
  void didUpdateWidget(covariant GpsWorldView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.atlas != widget.atlas ||
        oldWidget.markerIndex != widget.markerIndex ||
        oldWidget.currentArea != widget.currentArea) {
      _graph = GpsWorldGraph.build(
        widget.atlas,
        widget.markerIndex,
        focusArea: widget.currentArea.isNotEmpty
            ? widget.currentArea
            : widget.viewingArea,
      );
      _lastViewport = null;
    }
  }

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _centerOn(Size viewport, Offset sceneCenter, double scale) {
    final offset = viewport.center(Offset.zero) - sceneCenter * scale;
    _camera.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(offset.dx, offset.dy, 0);
  }

  void _zoom(double factor) {
    final size = _lastViewport;
    if (size == null) return;
    final currentScale = _camera.value.entry(0, 0);
    final center = _camera.toScene(size.center(Offset.zero));
    _centerOn(size, center, (currentScale * factor).clamp(0.45, 2.0));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    if (_graph.areas.isEmpty) {
      return Center(
        child: Text(
          '尚无已收录区域，请导入地图包或开启在线采集。',
          style: TextStyle(fontSize: 12.5, color: p.muted),
        ),
      );
    }

    // 计算画布边界
    var minX = -220.0;
    var maxX = 220.0;
    var minY = -170.0;
    var maxY = 170.0;
    for (final pos in _graph.positions.values) {
      minX = math.min(minX, pos.dx - 140);
      maxX = math.max(maxX, pos.dx + 140);
      minY = math.min(minY, pos.dy - 110);
      maxY = math.max(maxY, pos.dy + 110);
    }
    final canvasW = maxX - minX;
    final canvasH = maxY - minY;
    final origin = Offset(-minX, -minY);

    final activeKey = _hoveredArea ?? _selectedArea;
    final activeSummary = activeKey == null ? null : _graph.areas[activeKey];

    return Container(
      key: const ValueKey('gps-world-view'),
      color: p.paper,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final viewport = bounds.biggest;
          if (_lastViewport != viewport) {
            _lastViewport = viewport;
            final fitScale = math
                .min(viewport.width / canvasW, viewport.height / canvasH)
                .clamp(0.58, 1.05);
            final focusPos =
                _graph.positions[widget.viewingArea] ??
                _graph.positions[widget.currentArea] ??
                Offset.zero;
            _centerOn(viewport, origin + focusPos, fitScale);
          }

          return Stack(
            children: [
              // 极简山河等高线 + 罗盘水印底纹
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _WorldBackdropPainter(p)),
                ),
              ),
              InteractiveViewer(
                transformationController: _camera,
                minScale: 0.45,
                maxScale: 2.0,
                boundaryMargin: const EdgeInsets.all(140),
                constrained: false,
                child: SizedBox(
                  width: canvasW,
                  height: canvasH,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _WorldLinksPainter(
                            graph: _graph,
                            origin: origin,
                            palette: p,
                            activeArea: activeKey,
                          ),
                        ),
                      ),
                      for (final entry in _graph.areas.entries)
                        _buildAreaPlaque(
                          entry.value,
                          origin + _graph.positions[entry.key]!,
                          p,
                        ),
                    ],
                  ),
                ),
              ),
              // 剑三同款半透明悬停/选中区域摘要浮窗
              if (activeSummary != null)
                Positioned(
                  left: 12,
                  top: 12,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(264, bounds.maxWidth - 24),
                      maxHeight: math.max(120, bounds.maxHeight - 24),
                    ),
                    child: _AreaSummaryTooltip(
                      summary: activeSummary,
                      palette: p,
                      isCurrent: activeSummary.area == widget.currentArea,
                      onEnter: () => widget.onEnterArea(activeSummary.area),
                      onClose: () => setState(() {
                        _selectedArea = null;
                        _hoveredArea = null;
                      }),
                    ),
                  ),
                ),
              // 底部操作轻提示（未打开浮窗时）
              if (activeSummary == null && bounds.maxWidth >= 420)
                Positioned(
                  left: 12,
                  bottom: 10,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface.withValues(alpha: .88),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: p.line),
                      ),
                      child: Text(
                        '单击区匾查看区域概况 · 再点进入区域详图',
                        style: TextStyle(fontSize: 10, color: p.muted),
                      ),
                    ),
                  ),
                ),
              // 右下角图例 + 缩放按钮
              Positioned(
                right: 10,
                bottom: 10,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 6,
                  children: [
                    if (bounds.maxWidth >= 340) _legend(p),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        _zoomButton(Icons.add, '放大世界图', () => _zoom(1.22), p),
                        _zoomButton(Icons.remove, '缩小世界图', () => _zoom(0.82), p),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAreaPlaque(
    GpsAreaSummary summary,
    Offset center,
    GpsMapPalette p,
  ) {
    final isCurrent = summary.area == widget.currentArea;
    final isSelected =
        summary.area == _selectedArea || summary.area == _hoveredArea;
    final color = summary.zoneType.colorFor(p);
    const width = 42.0;
    const height = 98.0;
    return Positioned(
      left: center.dx - width / 2,
      top: center.dy - height / 2,
      width: width,
      height: height,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hoveredArea = summary.area),
        onExit: (_) {
          if (_hoveredArea == summary.area) {
            setState(() => _hoveredArea = null);
          }
        },
        child: GestureDetector(
          key: ValueKey('gps-world-area-${summary.displayName}'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_selectedArea == summary.area) {
              widget.onEnterArea(summary.area);
            } else {
              setState(() => _selectedArea = summary.area);
            }
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(p.isSongWoodblock ? 3 : 6),
              border: Border.all(
                color: isCurrent
                    ? p.vermilion
                    : isSelected
                    ? color
                    : color.withValues(alpha: .78),
                width: isCurrent || isSelected ? 1.8 : 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: (isCurrent ? p.vermilion : Colors.black).withValues(
                    alpha: isSelected || isCurrent ? .26 : .10,
                  ),
                  blurRadius: isSelected || isCurrent ? 8 : 3,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              children: [
                // 顶部区匾彩头（对标剑三停战/门派/野外/战争色带）
                Container(
                  height: 18,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: p.dark ? .28 : .18),
                    border: Border(
                      bottom: BorderSide(color: color.withValues(alpha: .55)),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    isCurrent
                        ? Icons.my_location
                        : summary.zoneType == GpsWorldZoneType.hazard
                        ? Icons.local_fire_department_outlined
                        : summary.zoneType == GpsWorldZoneType.sect
                        ? Icons.flag_outlined
                        : summary.stationCount > 0
                        ? Icons.directions_transit_outlined
                        : Icons.location_city_outlined,
                    size: 11,
                    color: isCurrent ? p.vermilion : color,
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final ch
                                in summary.displayName.characters.take(5))
                              Text(
                                ch,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.08,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                  fontFamilyFallback: Jianghu.serif,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // 底部微型实采/设施点
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 3,
                    children: [
                      if (summary.stationCount > 0 || summary.ferryCount > 0)
                        _tinyDot(p.vermilion),
                      if (summary.taskNames.isNotEmpty) _tinyDot(p.gold),
                      if (summary.resourceNames.isNotEmpty) _tinyDot(p.jade),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tinyDot(Color c) => Container(
    width: 4.5,
    height: 4.5,
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );

  Widget _legend(GpsMapPalette p) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(
      color: p.surface.withValues(alpha: .94),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: p.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        for (final type in const [
          GpsWorldZoneType.safe,
          GpsWorldZoneType.sect,
          GpsWorldZoneType.wild,
          GpsWorldZoneType.hazard,
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: type.colorFor(p),
                  borderRadius: BorderRadius.circular(1.5),
                ),
              ),
              Text(
                type.label,
                style: TextStyle(fontSize: 10, color: p.muted),
              ),
            ],
          ),
      ],
    ),
  );

  Widget _zoomButton(
    IconData icon,
    String tooltip,
    VoidCallback onTap,
    GpsMapPalette p,
  ) => Material(
    color: p.surface.withValues(alpha: .94),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(4),
      side: BorderSide(color: p.line),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Tooltip(
        message: tooltip,
        child: SizedBox(
          width: 26,
          height: 26,
          child: Icon(icon, size: 15, color: p.ink),
        ),
      ),
    ),
  );
}

class _AreaSummaryTooltip extends StatelessWidget {
  const _AreaSummaryTooltip({
    required this.summary,
    required this.palette,
    required this.isCurrent,
    required this.onEnter,
    required this.onClose,
  });

  final GpsAreaSummary summary;
  final GpsMapPalette palette;
  final bool isCurrent;
  final VoidCallback onEnter;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final zoneColor = summary.zoneType.colorFor(p);
    final pct = (summary.observedRatio * 100).round();
    return Container(
      key: const ValueKey('gps-world-tooltip'),
      padding: const EdgeInsets.fromLTRB(11, 9, 10, 10),
      decoration: BoxDecoration(
        color: p.tooltipBg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.gold.withValues(alpha: .55)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .32),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${summary.displayName} · ${summary.zoneType.label}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: zoneColor,
                      fontFamilyFallback: Jianghu.serif,
                    ),
                  ),
                ),
                InkWell(
                  onTap: onClose,
                  child: Icon(
                    Icons.close,
                    size: 14,
                    color: p.tooltipInk.withValues(alpha: .7),
                  ),
                ),
              ],
            ),
            Text(
              '实采进度：${summary.observedRooms} / ${summary.totalRooms} 处 ($pct%)${isCurrent ? ' · 当前所在' : ''}',
              style: TextStyle(
                fontSize: 11,
                color: p.tooltipInk.withValues(alpha: .9),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: summary.observedRatio,
                minHeight: 3.5,
                color: p.jade,
                backgroundColor: Colors.white.withValues(alpha: .14),
              ),
            ),
            if (summary.stationCount > 0 || summary.ferryCount > 0)
              _line(
                '交通枢纽',
                [
                  if (summary.stationCount > 0) '驿站 ${summary.stationCount}',
                  if (summary.ferryCount > 0) '渡口 ${summary.ferryCount}',
                ].join(' · '),
                p,
              ),
            if (summary.sectNames.isNotEmpty)
              _line('门派势力', summary.sectNames.join(' · '), p),
            if (summary.highlightShops.isNotEmpty)
              _line('商铺坊市', summary.highlightShops.join(' · '), p),
            if (summary.resourceNames.isNotEmpty)
              _line('资源物品', summary.resourceNames.join(' · '), p),
            if (summary.taskNames.isNotEmpty)
              _line('特殊任务', summary.taskNames.join(' · '), p),
            if (summary.hazardCount > 0 ||
                summary.bossCount > 0 ||
                summary.dungeonCount > 0)
              _line(
                '险境秘闻',
                [
                  if (summary.hazardCount > 0) '险境 ${summary.hazardCount}',
                  if (summary.bossCount > 0) '首领 ${summary.bossCount}',
                  if (summary.dungeonCount > 0) '秘境 ${summary.dungeonCount}',
                ].join(' · '),
                p,
                highlight: p.vermilion,
              ),
            const SizedBox(height: 2),
            SizedBox(
              height: 28,
              child: FilledButton.icon(
                key: const ValueKey('gps-world-enter-area'),
                onPressed: onEnter,
                icon: const Icon(Icons.map_outlined, size: 13),
                label: const Text(
                  '进入此区详图',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: p.jade,
                  foregroundColor: const Color(0xfffaf6ec),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(String label, String value, GpsMapPalette p, {Color? highlight}) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(
            '$label：',
            style: TextStyle(
              fontSize: 10.5,
              color: p.tooltipInk.withValues(alpha: .65),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                color: highlight ?? p.tooltipInk,
              ),
            ),
          ),
        ],
      );
}

class _WorldLinksPainter extends CustomPainter {
  const _WorldLinksPainter({
    required this.graph,
    required this.origin,
    required this.palette,
    this.activeArea,
  });

  final GpsWorldGraph graph;
  final Offset origin;
  final GpsMapPalette palette;
  final String? activeArea;

  @override
  void paint(Canvas canvas, Size size) {
    for (final link in graph.links) {
      final a = graph.positions[link.fromArea];
      final b = graph.positions[link.toArea];
      if (a == null || b == null) continue;
      final p1 = origin + a;
      final p2 = origin + b;
      final mid = (p1 + p2) / 2;
      final dir = p2 - p1;
      final perp = Offset(-dir.dy, dir.dx);
      final norm = perp.distance == 0 ? Offset.zero : perp / perp.distance;
      final ctrl = mid + norm * (link.isRide ? 24 : 10);
      final focused =
          activeArea != null &&
          (link.fromArea == activeArea || link.toArea == activeArea);

      final paint = Paint()
        ..color = (link.isRide ? palette.indigo : palette.road).withValues(
          alpha: focused ? .92 : (link.verified ? .58 : .34),
        )
        ..strokeWidth = focused ? 1.8 : 1.15
        ..style = PaintingStyle.stroke;

      final path = Path()
        ..moveTo(p1.dx, p1.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, p2.dx, p2.dy);

      if (link.isRide || !link.verified) {
        for (final metric in path.computeMetrics()) {
          for (var d = 0.0; d < metric.length; d += 11) {
            final seg = metric.extractPath(d, math.min(d + 5.5, metric.length));
            canvas.drawPath(seg, paint);
          }
        }
      } else {
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WorldLinksPainter old) =>
      old.graph != graph ||
      old.palette.dark != palette.dark ||
      old.activeArea != activeArea;
}

class _WorldBackdropPainter extends CustomPainter {
  const _WorldBackdropPainter(this.p);

  final GpsMapPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = p.line.withValues(alpha: p.dark ? .26 : .48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    // 极简山脉/等高线装饰（纯线描，保持 90% 留白）
    final ridge1 = Path()
      ..moveTo(0, size.height * 0.86)
      ..quadraticBezierTo(
        size.width * 0.22,
        size.height * 0.78,
        size.width * 0.44,
        size.height * 0.87,
      )
      ..quadraticBezierTo(
        size.width * 0.72,
        size.height * 0.94,
        size.width,
        size.height * 0.82,
      );
    canvas.drawPath(ridge1, linePaint);

    // 左下角简约古风罗盘水印
    final c = Offset(42, size.height - 42);
    canvas.drawCircle(c, 22, linePaint);
    canvas.drawCircle(c, 14, linePaint);
    canvas.drawLine(Offset(c.dx - 26, c.dy), Offset(c.dx + 26, c.dy), linePaint);
    canvas.drawLine(Offset(c.dx, c.dy - 26), Offset(c.dx, c.dy + 26), linePaint);
  }

  @override
  bool shouldRepaint(covariant _WorldBackdropPainter old) =>
      old.p.dark != p.dark;
}
