// [INPUT]: GpsController 会话、当前区域、20 枚内置与自定义标记、选中地点与导航回调。
// [OUTPUT]: 剑三式右侧三栏检视器（舆图筛选 / 特殊任务 / 踏勘采集）、画布底部「一键采集打标坞」与自定义标记弹窗。
// [POS]: GPS 展开大屏时的交互中枢；通过轻量回调驱动主画布居中、打标与导航，不破坏小窗原有控件。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/gps_atlas.dart';
import '../core/gps_controller.dart';
import 'gps_markers.dart';
import 'jianghu_ui.dart';

enum GpsSidebarTab { map, tasks, capture }

/// 剑三式右侧三栏检视器（舆图 | 任务 | 采集）。
class GpsInspectorSidebar extends StatefulWidget {
  const GpsInspectorSidebar({
    super.key,
    required this.gps,
    required this.area,
    required this.palette,
    required this.markerIndex,
    required this.enabledMarkers,
    required this.customMarkers,
    required this.selectedRoom,
    this.previewRoomId,
    required this.recentLogs,
    required this.onToggleMarker,
    required this.onAddCustomMarker,
    required this.onRemoveCustomMarker,
    required this.onFocusRoom,
    required this.onOpenRoomDetails,
    required this.onEditRoom,
    required this.onNoteRoom,
    required this.onNavigateRoom,
    required this.onToggleRecording,
    required this.onCaptureHere,
    required this.onAddRoom,
    required this.onUndo,
    required this.onTransfer,
    required this.onTravelMode,
    this.showAllInferredEdges = false,
    this.onToggleAllInferredEdges,
    this.onSearchHighlightsChanged,
  });

  final GpsController gps;
  final String area;
  final GpsMapPalette palette;
  final GpsAtlasMarkerIndex markerIndex;
  final Set<String> enabledMarkers;
  final List<GpsMarkerDef> customMarkers;
  final GpsRoom? selectedRoom;
  final String? previewRoomId;
  final List<String> recentLogs;
  final ValueChanged<String> onToggleMarker;
  final ValueChanged<GpsMarkerDef> onAddCustomMarker;
  final ValueChanged<String> onRemoveCustomMarker;
  final ValueChanged<String> onFocusRoom;
  final ValueChanged<String> onOpenRoomDetails;
  final ValueChanged<GpsRoom> onEditRoom;
  final ValueChanged<GpsRoom> onNoteRoom;
  final void Function(GpsRoom room, bool explore) onNavigateRoom;
  final ValueChanged<bool> onToggleRecording;
  final VoidCallback onCaptureHere;
  final VoidCallback onAddRoom;
  final VoidCallback onUndo;
  final VoidCallback onTransfer;
  final ValueChanged<GpsTravelMode> onTravelMode;
  final bool showAllInferredEdges;
  final ValueChanged<bool>? onToggleAllInferredEdges;
  final ValueChanged<Set<String>>? onSearchHighlightsChanged;

  @override
  State<GpsInspectorSidebar> createState() => _GpsInspectorSidebarState();
}

class _GpsInspectorSidebarState extends State<GpsInspectorSidebar> {
  GpsSidebarTab _tab = GpsSidebarTab.map;
  final _searchCtrl = TextEditingController();
  final _taskSearchCtrl = TextEditingController();
  String _taskFilter = 'all';
  final Set<GpsMarkerCategory> _collapsed = {};

  @override
  void didUpdateWidget(covariant GpsInspectorSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Map-node selection is a map action. Reveal its room card even when the
    // user previously left the inspector on the capture or task tab.
    if (widget.previewRoomId != null &&
        widget.previewRoomId != oldWidget.previewRoomId) {
      _tab = GpsSidebarTab.map;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _taskSearchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Container(
      key: const ValueKey('gps-inspector-sidebar'),
      color: p.panelBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部三页签：舆图 | 任务 | 采集
          Container(
            height: 36,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: p.line.withValues(alpha: .85)),
              ),
            ),
            child: Row(
              children: [
                _tabHeader(GpsSidebarTab.map, '舆图', p),
                _tabHeader(GpsSidebarTab.tasks, '任务', p),
                _tabHeader(GpsSidebarTab.capture, '采集', p),
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              GpsSidebarTab.map => _buildMapTab(p),
              GpsSidebarTab.tasks => _buildTasksTab(p),
              GpsSidebarTab.capture => _buildCaptureTab(p),
            },
          ),
        ],
      ),
    );
  }

  Widget _tabHeader(GpsSidebarTab tab, String label, GpsMapPalette p) {
    final active = _tab == tab;
    return Expanded(
      child: InkWell(
        key: ValueKey('gps-sidebar-tab-${tab.name}'),
        onTap: () => setState(() => _tab = tab),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active
                    ? (p.isSongWoodblock ? p.vermilion : p.gold)
                    : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? p.ink : p.muted,
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
              if (tab == GpsSidebarTab.capture && widget.gps.recording)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: p.jade,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 页签 1：舆图（搜索 + 20 枚内置可扩展标记勾选树 + 选中点快捷操作卡） ──
  Widget _buildMapTab(GpsMapPalette p) {
    final atlas = widget.gps.atlas;
    final query = _searchCtrl.text.trim();
    final searchHits = query.isEmpty
        ? const <GpsHit>[]
        : atlas.search(query).take(30).toList();
    final targetRoom = widget.selectedRoom ?? atlas.rooms[widget.gps.currentId];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(9, 8, 9, 6),
          child: TextField(
            key: const ValueKey('gps-sidebar-search'),
            controller: _searchCtrl,
            style: TextStyle(fontSize: 12, color: p.ink),
            onChanged: (v) {
              setState(() {});
              final q = v.trim();
              widget.onSearchHighlightsChanged?.call(
                q.isEmpty
                    ? const {}
                    : {
                        for (final hit in widget.gps.atlas.search(q).take(30))
                          hit.room.id,
                      },
              );
            },
            decoration: InputDecoration(
              hintText: '搜索地点、NPC、资源、任务…',
              hintStyle: TextStyle(fontSize: 11.5, color: p.muted),
              isDense: true,
              filled: true,
              fillColor: p.surface,
              prefixIcon: Icon(Icons.search, size: 15, color: p.muted),
              prefixIconConstraints: const BoxConstraints.tightFor(
                width: 28,
                height: 28,
              ),
              suffixIcon: query.isEmpty
                  ? null
                  : InkWell(
                      onTap: () {
                        setState(_searchCtrl.clear);
                        widget.onSearchHighlightsChanged?.call(const {});
                      },
                      child: Icon(Icons.close, size: 14, color: p.muted),
                    ),
              suffixIconConstraints: const BoxConstraints.tightFor(
                width: 26,
                height: 26,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: BorderSide(color: p.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: BorderSide(color: p.frameOuter),
              ),
            ),
          ),
        ),
        Expanded(
          child: query.isNotEmpty
              ? _searchResultsList(searchHits, p)
              : _markerFilterTree(p),
        ),
        if (targetRoom != null) _selectedRoomCard(targetRoom, p),
      ],
    );
  }

  Widget _searchResultsList(List<GpsHit> hits, GpsMapPalette p) {
    if (hits.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            '未找到匹配地点、NPC 或资源',
            style: TextStyle(fontSize: 11.5, color: p.muted),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      itemCount: hits.length,
      separatorBuilder: (_, _) =>
          Divider(height: 1, color: p.line.withValues(alpha: .5)),
      itemBuilder: (_, i) {
        final hit = hits[i];
        final markers = widget.markerIndex.markersOf(hit.room.id);
        return InkWell(
          onTap: () => widget.onFocusRoom(hit.room.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              spacing: 7,
              children: [
                if (markers.isNotEmpty)
                  GpsMarkerBadge(def: markers.first, palette: p, size: 16)
                else
                  Icon(Icons.place_outlined, size: 15, color: p.muted),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 1,
                    children: [
                      Text(
                        hit.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                      Text(
                        hit.detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: p.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, size: 14, color: p.muted),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _markerFilterTree(GpsMapPalette p) {
    final allDefs = widget.markerIndex.allDefs;
    return ListView(
      padding: const EdgeInsets.fromLTRB(9, 2, 9, 8),
      children: [
        Row(
          children: [
            Text(
              '显示常用标记',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: p.muted,
                letterSpacing: 0.6,
              ),
            ),
            const Spacer(),
            InkWell(
              key: const ValueKey('gps-add-custom-marker'),
              onTap: () async {
                final created = await showGpsCustomMarkerDialog(
                  context,
                  palette: p,
                );
                if (created != null) widget.onAddCustomMarker(created);
              },
              borderRadius: BorderRadius.circular(3),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  '+ 自定标记',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: p.isSongWoodblock ? p.vermilion : p.gold,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (widget.onToggleAllInferredEdges != null) ...[
          InkWell(
            key: const ValueKey('gps-toggle-inferred-edges'),
            onTap: () =>
                widget.onToggleAllInferredEdges!(!widget.showAllInferredEdges),
            borderRadius: BorderRadius.circular(3),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3.5, horizontal: 2),
              child: Row(
                spacing: 6,
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: widget.showAllInferredEdges
                          ? (p.isSongWoodblock ? p.vermilion : p.jade)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(2.5),
                      border: Border.all(
                        color: widget.showAllInferredEdges
                            ? (p.isSongWoodblock ? p.vermilion : p.jade)
                            : p.muted.withValues(alpha: .7),
                        width: 1,
                      ),
                    ),
                    child: widget.showAllInferredEdges
                        ? Icon(
                            Icons.check,
                            size: 11,
                            color: p.dark
                                ? const Color(0xff0d1a1d)
                                : Colors.white,
                          )
                        : null,
                  ),
                  Icon(Icons.timeline_outlined, size: 14, color: p.muted),
                  Expanded(
                    child: Text(
                      '显示全部跨格推演虚线',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 8, color: p.line.withValues(alpha: .55)),
        ],
        if (widget.customMarkers.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              '自定义标记',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: p.isSongWoodblock ? p.vermilion : p.gold,
                fontFamilyFallback: Jianghu.serif,
              ),
            ),
          ),
          for (final def in widget.customMarkers) _markerToggleRow(def, p),
          Divider(height: 10, color: p.line.withValues(alpha: .6)),
        ],
        for (final cat in GpsMarkerCategory.values) ...[
          _categorySection(
            cat,
            allDefs.where((m) => !m.custom && m.category == cat).toList(),
            p,
          ),
        ],
      ],
    );
  }

  Widget _categorySection(
    GpsMarkerCategory cat,
    List<GpsMarkerDef> defs,
    GpsMapPalette p,
  ) {
    final collapsed = _collapsed.contains(cat);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() {
            if (collapsed) {
              _collapsed.remove(cat);
            } else {
              _collapsed.add(cat);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              spacing: 4,
              children: [
                Icon(
                  collapsed ? Icons.arrow_right : Icons.arrow_drop_down,
                  size: 16,
                  color: p.muted,
                ),
                Text(
                  cat.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                    fontFamilyFallback: Jianghu.serif,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (!collapsed)
          for (final def in defs) _markerToggleRow(def, p),
      ],
    );
  }

  Widget _markerToggleRow(GpsMarkerDef def, GpsMapPalette p) {
    final checked = widget.enabledMarkers.contains(def.id);
    final count = widget.markerIndex.countInArea(
      widget.gps.atlas,
      widget.area,
      def.id,
    );
    return InkWell(
      key: ValueKey('gps-filter-${def.id}'),
      onTap: () => widget.onToggleMarker(def.id),
      borderRadius: BorderRadius.circular(3),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3.5, horizontal: 2),
        child: Row(
          spacing: 6,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: checked
                    ? (p.isSongWoodblock ? p.vermilion : p.jade)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(2.5),
                border: Border.all(
                  color: checked
                      ? (p.isSongWoodblock ? p.vermilion : p.jade)
                      : p.muted.withValues(alpha: .7),
                  width: 1,
                ),
              ),
              child: checked
                  ? Icon(
                      Icons.check,
                      size: 11,
                      color: p.dark ? const Color(0xff0d1a1d) : Colors.white,
                    )
                  : null,
            ),
            GpsMarkerBadge(def: def, palette: p, size: 15, preferIcon: true),
            Expanded(
              child: Text(
                def.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: checked ? p.ink : p.muted,
                ),
              ),
            ),
            if (count > 0)
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 10,
                  color: p.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            if (def.custom)
              InkWell(
                onTap: () => widget.onRemoveCustomMarker(def.id),
                child: Icon(Icons.close, size: 12, color: p.muted),
              ),
          ],
        ),
      ),
    );
  }

  Widget _selectedRoomCard(GpsRoom room, GpsMapPalette p) {
    final gps = widget.gps;
    final atlas = gps.atlas;
    final here = gps.currentId;
    final isHere = here == room.id;
    final direct = here == null ? null : gps.itinerary(here, room.id);
    final route =
        direct ??
        (here == null ? null : atlas.route(here, room.id, preview: true));
    final firstCond = route
        ?.where((e) => e.requiresManualConfirmation)
        .firstOrNull;
    final canExplore =
        !isHere && direct == null && route != null && route.isNotEmpty;
    final probe = gps.probeDirection(room.id);
    final canNav =
        gps.ready &&
        !gps.navigating &&
        !isHere &&
        (direct != null || canExplore || probe != null);

    return Container(
      key: const ValueKey('gps-sidebar-selected-card'),
      margin: const EdgeInsets.fromLTRB(9, 4, 9, 9),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(p.isSongWoodblock ? 3 : 5),
        border: Border.all(
          color: p.isSongWoodblock
              ? p.line
              : p.frameOuter.withValues(alpha: .52),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 5,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  room.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                    fontFamilyFallback: Jianghu.serif,
                  ),
                ),
              ),
              Text(
                '(${room.x}, ${room.y})',
                style: TextStyle(fontSize: 10, color: p.muted),
              ),
            ],
          ),
          Text(
            [
              if (room.area.isNotEmpty) room.area,
              '${room.floor}层',
              if (isHere) '当前位置',
              if (room.sect.isNotEmpty) room.sect,
              if (room.people.isNotEmpty) 'NPC ${room.people.length}',
              if (room.items.isNotEmpty) '物品 ${room.items.length}',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: p.muted),
          ),
          if (room.note.isNotEmpty)
            Text(
              '备注：${room.note}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: p.gold),
            ),
          if (room.taskMarkers.isNotEmpty)
            Text(
              '任务：${room.taskMarkers.map((marker) => marker.name).join('、')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: p.gold),
            ),
          const SizedBox(height: 1),
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: canNav
                      ? () => widget.onNavigateRoom(room, canExplore)
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: p.isSongWoodblock ? p.vermilion : p.gold,
                    foregroundColor: p.isSongWoodblock
                        ? const Color(0xfffaf6ec)
                        : const Color(0xff101e21),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  child: Text(
                    isHere
                        ? '当前所在'
                        : firstCond != null
                        ? '机关前停止'
                        : canExplore
                        ? '试走 (${route.length}步)'
                        : route != null
                        ? '开始导航 (${route.length}步)'
                        : '暂无路线',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => widget.onFocusRoom(room.id),
                style: TextButton.styleFrom(
                  foregroundColor: p.ink,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('· 看图', style: TextStyle(fontSize: 11)),
              ),
              OutlinedButton(
                onPressed: gps.ready && !gps.navigating
                    ? () => widget.onOpenRoomDetails(room.id)
                    : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.ink,
                  side: BorderSide(color: p.line),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                child: const Text('详情', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── 页签 2：特殊任务与交互线索（直连 atlas.tasks） ──
  Widget _buildTasksTab(GpsMapPalette p) {
    final atlas = widget.gps.atlas;
    final q = _taskSearchCtrl.text.trim();
    var tasks = atlas.searchTasks(q);
    if (_taskFilter == 'nav') {
      tasks = tasks.where((t) => t.candidates.isNotEmpty).toList();
    } else if (_taskFilter == 'noncombat') {
      tasks = tasks.where((t) => t.combatRequired == false).toList();
    } else if (_taskFilter == 'clue') {
      tasks = tasks
          .where((t) => t.commands.isNotEmpty || t.detail.contains('条件'))
          .toList();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(9, 8, 9, 6),
          child: TextField(
            controller: _taskSearchCtrl,
            style: TextStyle(fontSize: 12, color: p.ink),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: '搜任务名、NPC、指令…',
              hintStyle: TextStyle(fontSize: 11.5, color: p.muted),
              isDense: true,
              filled: true,
              fillColor: p.surface,
              prefixIcon: Icon(Icons.search, size: 15, color: p.muted),
              prefixIconConstraints: const BoxConstraints.tightFor(
                width: 28,
                height: 28,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: BorderSide(color: p.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: BorderSide(color: p.frameOuter),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final (key, label) in const [
                ('all', '全部'),
                ('nav', '可定位'),
                ('noncombat', '非战斗'),
                ('clue', '含机关/指令'),
              ])
                InkWell(
                  onTap: () => setState(() => _taskFilter = key),
                  borderRadius: BorderRadius.circular(3),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: _taskFilter == key
                          ? (p.isSongWoodblock ? p.vermilion : p.gold)
                          : p.surface,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                        color: _taskFilter == key ? Colors.transparent : p.line,
                      ),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: _taskFilter == key
                            ? (p.isSongWoodblock
                                  ? Colors.white
                                  : const Color(0xff101e21))
                            : p.muted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: tasks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      atlas.tasks.isEmpty
                          ? '当前地图包未附带任务清单，可在画布上为地点快捷打标 [任] 或 [索]。'
                          : '没有符合筛选条件的任务',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11.5, color: p.muted),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(9, 2, 9, 10),
                  itemCount: tasks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) => _taskCard(tasks[i], p),
                ),
        ),
      ],
    );
  }

  Widget _taskCard(GpsTask task, GpsMapPalette p) => Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: p.surface,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: p.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          spacing: 5,
          children: [
            Icon(Icons.description_outlined, size: 13, color: p.gold),
            Expanded(
              child: Text(
                '${task.index == null ? '' : '${task.index}. '}${task.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                ),
              ),
            ),
            if (task.status.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: p.jadeSoft,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  task.status,
                  style: TextStyle(fontSize: 9.5, color: p.jade),
                ),
              ),
          ],
        ),
        if (task.targetNpcs.isNotEmpty)
          Text(
            '目标 NPC：${task.targetNpcs.join('、')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: p.muted),
          ),
        if (task.commands.isNotEmpty)
          Text(
            '指令：${task.commands.join(' · ')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: p.gold),
          ),
        if (task.candidates.isNotEmpty)
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final c in task.candidates.take(3))
                InkWell(
                  onTap: () => widget.onFocusRoom(c.$1),
                  borderRadius: BorderRadius.circular(3),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: p.goldSoft,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: p.gold.withValues(alpha: .48)),
                    ),
                    child: Text(
                      '定位 · ${c.$2}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: p.gold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    ),
  );

  // ── 页签 3：踏勘采集（在线录制、本区实采率、动态流、出行模式与地图包） ──
  Widget _buildCaptureTab(GpsMapPalette p) {
    final gps = widget.gps;
    final atlas = gps.atlas;
    final areaRooms = atlas.rooms.values
        .where((r) => widget.area.isEmpty || r.area == widget.area)
        .toList();
    final observed = areaRooms
        .where((r) => r.status == 'observed' || r.status == 'verified')
        .length;
    final ratio = areaRooms.isEmpty ? 0.0 : observed / areaRooms.length;
    final editable = gps.ready && !gps.navigating;

    return ListView(
      padding: const EdgeInsets.all(9),
      children: [
        // 采集主开关卡
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: gps.recording ? p.jade : p.line,
              width: gps.recording ? 1.2 : 0.9,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 7,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: gps.recording ? p.jade : p.muted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      gps.recording ? '踏勘采集中' : '未开启采集',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                        fontFamilyFallback: Jianghu.serif,
                      ),
                    ),
                  ),
                  Switch(
                    value: gps.recording,
                    activeThumbColor: p.jade,
                    onChanged: editable ? widget.onToggleRecording : null,
                  ),
                ],
              ),
              Text(
                '当前区域：${widget.area.isEmpty ? '全部' : widget.area} · 已实采 $observed / ${areaRooms.length} 处 (${(ratio * 100).round()}%)',
                style: TextStyle(fontSize: 10.5, color: p.muted),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 4,
                  color: p.jade,
                  backgroundColor: p.line.withValues(alpha: .5),
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _miniAction(
                    '记录此地',
                    Icons.add_location_alt_outlined,
                    editable ? widget.onCaptureHere : null,
                    p,
                  ),
                  _miniAction(
                    '新建地点',
                    Icons.add_box_outlined,
                    editable ? widget.onAddRoom : null,
                    p,
                  ),
                  _miniAction(
                    '撤销',
                    Icons.undo,
                    editable && gps.canUndo ? widget.onUndo : null,
                    p,
                  ),
                  _miniAction(
                    '地图包',
                    Icons.folder_open_outlined,
                    editable ? widget.onTransfer : null,
                    p,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // 出行与换乘模式
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: p.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              Text(
                '导航出行方式',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
              for (final mode in GpsTravelMode.values)
                InkWell(
                  onTap: editable ? () => widget.onTravelMode(mode) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      spacing: 6,
                      children: [
                        Icon(
                          gps.travelMode == mode
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          size: 14,
                          color: gps.travelMode == mode ? p.jade : p.muted,
                        ),
                        Expanded(
                          child: Text(
                            mode.label,
                            style: TextStyle(fontSize: 11, color: p.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // 最近采集动态
        Text(
          '踏勘动态',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: p.muted,
          ),
        ),
        const SizedBox(height: 4),
        if (widget.recentLogs.isEmpty)
          Text(
            '开启「踏勘采集中」后，走动经过的房间、实测连线、NPC 与商铺货单都会自动汇总于此。',
            style: TextStyle(fontSize: 10.5, color: p.muted, height: 1.4),
          )
        else
          for (final entry in widget.recentLogs.take(10))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '· $entry',
                style: TextStyle(fontSize: 10.5, color: p.ink),
              ),
            ),
      ],
    );
  }

  Widget _miniAction(
    String label,
    IconData icon,
    VoidCallback? onTap,
    GpsMapPalette p,
  ) => OutlinedButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 13),
    label: Text(label, style: const TextStyle(fontSize: 11)),
    style: OutlinedButton.styleFrom(
      foregroundColor: p.ink,
      side: BorderSide(color: p.line),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      minimumSize: const Size(0, 26),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
    ),
  );
}

/// 画布底部「一键采集打标坞」：单手点击即可记录当前地或为目标房间开关 12+ 常用图标标签。
class GpsQuickStampDock extends StatelessWidget {
  const GpsQuickStampDock({
    super.key,
    required this.palette,
    required this.recording,
    required this.roomCount,
    required this.targetRoom,
    required this.quickMarkers,
    required this.canEdit,
    required this.canUndo,
    required this.onCapture,
    required this.onToggleTag,
    required this.onOpenNote,
    required this.onUndo,
  });

  final GpsMapPalette palette;
  final bool recording;
  final int roomCount;
  final GpsRoom? targetRoom;
  final List<GpsMarkerDef> quickMarkers;
  final bool canEdit;
  final bool canUndo;
  final VoidCallback onCapture;
  final ValueChanged<GpsMarkerDef> onToggleTag;
  final VoidCallback? onOpenNote;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 360;
        return Container(
          key: const ValueKey('gps-quick-stamp-dock'),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 8,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: p.surface.withValues(alpha: p.dark ? .92 : .95),
            borderRadius: BorderRadius.circular(p.isSongWoodblock ? 3 : 6),
            border: Border.all(
              color: p.isSongWoodblock
                  ? p.line
                  : p.frameOuter.withValues(alpha: .52),
              width: 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.dark ? .35 : .08),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: compact ? 4 : 5,
            children: [
              // 左侧固定：采集态指示 + 一键记录此地
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: recording ? p.jade : p.muted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  if (!compact)
                    Text(
                      recording ? '踏勘采集中 · $roomCount处' : '已录 $roomCount处',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: recording ? p.jade : p.muted,
                      ),
                    ),
                ],
              ),
              if (!compact) Container(width: 1, height: 14, color: p.line),
              _stampBtn(
                key: const ValueKey('gps-stamp-capture'),
                label: compact ? '+记' : '+记此地',
                active: false,
                color: p.jade,
                onTap: canEdit ? onCapture : null,
                p: p,
              ),
              // 中段横向滚动：所有快捷图标打标钮
              Flexible(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      for (final def in quickMarkers)
                        _stampBtn(
                          key: ValueKey('gps-stamp-${def.id}'),
                          label: '标${def.symbol}',
                          icon: def.icon,
                          active:
                              targetRoom != null &&
                              GpsQuickTagHelper.hasTag(
                                targetRoom!.note,
                                def.tag,
                              ),
                          color: def.colorFor(p),
                          onTap: canEdit && targetRoom != null
                              ? () => onToggleTag(def)
                              : null,
                          p: p,
                        ),
                    ],
                  ),
                ),
              ),
              // 右侧固定：写备注 + 撤销（始终可见可点击）
              Container(width: 1, height: 14, color: p.line),
              _stampBtn(
                key: const ValueKey('gps-stamp-note'),
                label: compact ? '备注' : '写备注',
                active: false,
                color: p.gold,
                onTap: canEdit ? onOpenNote : null,
                p: p,
              ),
              _stampBtn(
                key: const ValueKey('gps-stamp-undo'),
                label: '撤销',
                active: false,
                color: p.muted,
                onTap: canEdit && canUndo ? onUndo : null,
                p: p,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _stampBtn({
    Key? key,
    required String label,
    IconData? icon,
    required bool active,
    required Color color,
    required VoidCallback? onTap,
    required GpsMapPalette p,
  }) => InkWell(
    key: key,
    onTap: onTap,
    borderRadius: BorderRadius.circular(3),
    child: Opacity(
      opacity: onTap == null ? 0.42 : 1.0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: p.dark ? .26 : .15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: active ? color : p.line.withValues(alpha: .85),
            width: active ? 1.1 : 0.75,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            if (icon != null) Icon(icon, size: 11, color: color),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? color : p.ink,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 新增自定义地图标记弹窗（一键扩展新标签 + 内置图标 + 配色）。
Future<GpsMarkerDef?> showGpsCustomMarkerDialog(
  BuildContext context, {
  required GpsMapPalette palette,
}) {
  final nameCtrl = TextEditingController();
  final symbolCtrl = TextEditingController();
  var selectedIcon = 0;
  var selectedTone = GpsMarkerTone.gold;

  return showDialog<GpsMarkerDef>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, redraw) => AlertDialog(
        constraints: const BoxConstraints(maxWidth: 360, maxHeight: 360),
        insetPadding: const EdgeInsets.all(14),
        scrollable: true,
        title: const Text('新增自定义地图标记'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              spacing: 8,
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: const ValueKey('gps-custom-marker-name'),
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: '标记名',
                      hintText: '如 钓鱼点 / 宝藏',
                      isDense: true,
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('gps-custom-marker-symbol'),
                    controller: symbolCtrl,
                    maxLength: 1,
                    decoration: const InputDecoration(
                      labelText: '简称印',
                      hintText: '钓',
                      counterText: '',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const Text('选择图标', style: TextStyle(fontSize: 11.5)),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, icon)
                    in GpsMarkerRegistry.customIconChoices.indexed)
                  InkWell(
                    onTap: () => redraw(() => selectedIcon = i),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: selectedIcon == i
                            ? palette.jadeSoft
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: selectedIcon == i
                              ? palette.jade
                              : palette.line,
                        ),
                      ),
                      child: Icon(icon, size: 16, color: palette.ink),
                    ),
                  ),
              ],
            ),
            const Text('选择色系', style: TextStyle(fontSize: 11.5)),
            Wrap(
              spacing: 6,
              children: [
                for (final tone in GpsMarkerTone.values)
                  InkWell(
                    onTap: () => redraw(() => selectedTone = tone),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: GpsMarkerDef(
                          id: '_',
                          category: GpsMarkerCategory.special,
                          label: '',
                          shortLabel: '',
                          symbol: '',
                          tag: '',
                          icon: Icons.star_outline,
                          tone: tone,
                        ).colorFor(palette),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selectedTone == tone
                              ? palette.ink
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('gps-custom-marker-save'),
            onPressed: () {
              final label = nameCtrl.text.trim();
              if (label.isEmpty) return;
              final sym = symbolCtrl.text.trim().isEmpty
                  ? label.characters.first
                  : symbolCtrl.text.trim().characters.first;
              Navigator.pop(
                ctx,
                GpsMarkerDef(
                  id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
                  category: GpsMarkerCategory.special,
                  label: label.length > 10 ? label.substring(0, 10) : label,
                  shortLabel: label.length > 4 ? label.substring(0, 4) : label,
                  symbol: sym,
                  tag: '[$sym]',
                  icon: GpsMarkerRegistry.customIconChoices[selectedIcon],
                  tone: selectedTone,
                  priority: 45,
                  quickStamp: true,
                  custom: true,
                ),
              );
            },
            child: const Text('添加'),
          ),
        ],
      ),
    ),
  );
}
