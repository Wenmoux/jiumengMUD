// [INPUT]: GpsController 的会话观测、地图快照、20 枚可扩展标记与工作台文件入口。
// [OUTPUT]: 终端只读画布、工作台舆图、世界总览、标记与导航。
// [POS]: 工作台 GPS 面板总控；保留小窗全部既有键位与测试契约，展开态解锁完整舆图与采集侧栏。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/gps_atlas.dart';
import '../core/gps_controller.dart';
import '../core/protocol/ansi_room.dart' show ansiDirectionLabels;
import '../preferences/preferences.dart';
import 'gps_markers.dart';
import 'gps_sidebar.dart';
import 'gps_world_view.dart';
import 'jianghu_ui.dart';

part 'gps_canvas.dart';
part 'gps_editor.dart';
part 'gps_places.dart';

const _labels = {
  null: '全部',
  GpsKind.room: '地点',
  GpsKind.person: '人物',
  GpsKind.item: '物品',
  GpsKind.marker: '标注',
  GpsKind.transport: '交通',
  GpsKind.shop: '商店',
  GpsKind.sect: '门派',
  GpsKind.task: '任务',
};

String _place(GpsRoom room) => [
  if (room.area.isNotEmpty) room.area,
  room.name,
  '${room.floor}层 (${room.x}, ${room.y})',
].join(' · ');

class GpsPanel extends StatefulWidget {
  const GpsPanel({
    super.key,
    required this.gps,
    required this.expanded,
    required this.onToggleSize,
    required this.onTransfer,
    required this.onRefresh,
    required this.onClose,
    required this.onDrag,
    required this.onExit,
  }) : mapOnly = false;

  const GpsPanel.mapOnly({super.key, required this.gps})
    : mapOnly = true,
      expanded = false,
      onToggleSize = _noop,
      onTransfer = _ignoreTransfer,
      onRefresh = _noop,
      onClose = _noop,
      onDrag = _ignore,
      onExit = _ignore;

  static void _noop() {}
  static void _ignore(Object _) {}
  static Future<void> _ignoreTransfer(BuildContext _) async {}

  final GpsController gps;
  final bool expanded;
  final VoidCallback onToggleSize;
  final Future<void> Function(BuildContext) onTransfer;
  final VoidCallback onRefresh;
  final VoidCallback onClose;
  final ValueChanged<Offset> onDrag;
  final ValueChanged<String> onExit;
  final bool mapOnly;

  @override
  State<GpsPanel> createState() => _GpsPanelState();
}

class _GpsPanelState extends State<GpsPanel> {
  final _query = TextEditingController();
  final _canvas = GlobalKey<_GpsCanvasState>();
  String? _selected;
  String? _previewId;
  GpsRoom? get _preview => gps.atlas.rooms[_previewId];
  GpsRoom? get _here =>
      gps.atlas.rooms[gps.currentId ?? gps.remaining.firstOrNull?.from];
  String get _area =>
      _preview?.area ??
      _here?.area ??
      (gps.liveArea.isNotEmpty
          ? gps.liveArea
          : gps.atlas.rooms.values.firstOrNull?.area ?? '');
  bool _searching = false;
  bool _worldView = false;
  bool _showAllInferredEdges = false;
  Set<String> _searchHighlights = const {};
  GpsKind? _kind;
  int _focusRevision = 0;

  // 20 枚内置 + 自定义可扩展标记状态、不透明度与采集动态流
  Set<String> _enabledMarkers = GpsMarkerRegistry.defaultEnabledIds();
  List<GpsMarkerDef> _customMarkers = const [];
  double _opacity = 1.0;
  final List<String> _recentLogs = [];
  String _lastStatusLogged = '';
  GpsAtlas? _indexedAtlas;
  List<GpsMarkerDef>? _indexedCustom;
  GpsAtlasMarkerIndex? _markerIndex;

  GpsController get gps => widget.gps;
  bool get _taskSearch => _kind == GpsKind.task;

  GpsAtlasMarkerIndex _ensureMarkerIndex(GpsAtlas atlas) {
    if (_markerIndex == null ||
        !identical(_indexedAtlas, atlas) ||
        !identical(_indexedCustom, _customMarkers)) {
      _indexedAtlas = atlas;
      _indexedCustom = _customMarkers;
      _markerIndex = GpsMarkerRegistry.buildIndex(
        atlas,
        customMarkers: _customMarkers,
      );
    }
    return _markerIndex!;
  }

  @override
  void initState() {
    super.initState();
    gps.addListener(_onGpsChanged);
    unawaited(_loadUiConfig());
  }

  @override
  void didUpdateWidget(covariant GpsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gps != widget.gps) {
      oldWidget.gps.removeListener(_onGpsChanged);
      widget.gps.addListener(_onGpsChanged);
      unawaited(_loadUiConfig());
    }
    if (!widget.expanded && _worldView) {
      _worldView = false;
    }
  }

  @override
  void dispose() {
    gps.removeListener(_onGpsChanged);
    _query.dispose();
    super.dispose();
  }

  void _onGpsChanged() {
    final s = gps.status.trim();
    if (s.isNotEmpty &&
        s != _lastStatusLogged &&
        (s.contains('已记录') ||
            s.contains('已更新') ||
            s.contains('已导入') ||
            s.contains('已删除') ||
            s.contains('商品'))) {
      _lastStatusLogged = s;
      final now = DateTime.now();
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      _recentLogs.insert(0, '$hh:$mm $s');
      if (_recentLogs.length > 24) _recentLogs.removeLast();
    }
  }

  Future<void> _loadUiConfig() async {
    final worldKey = gps.atlas.worldKey;
    final raw = await ClientPreferences.instance.loadGpsUiConfig(worldKey);
    if (!mounted || raw == null) return;
    setState(() {
      final enabled = raw['enabledMarkers'];
      if (enabled is List) {
        _enabledMarkers = enabled.whereType<String>().toSet();
      }
      final custom = raw['customMarkers'];
      if (custom is List) {
        _customMarkers = [
          for (final item in custom)
            if (item is Map)
              ?GpsMarkerDef.fromCustomJson(Map<String, dynamic>.from(item)),
        ];
      }
      final op = raw['opacity'];
      if (op is num) {
        _opacity = op.toDouble().clamp(0.45, 1.0);
      }
      _markerIndex = null;
    });
  }

  void _saveUiConfig() {
    unawaited(
      ClientPreferences.instance.saveGpsUiConfig(gps.atlas.worldKey, {
        'enabledMarkers': _enabledMarkers.toList(),
        'customMarkers': [for (final m in _customMarkers) m.toCustomJson()],
        'opacity': _opacity,
      }),
    );
  }

  void _toggleMarker(String id) {
    setState(() {
      if (_enabledMarkers.contains(id)) {
        _enabledMarkers = {..._enabledMarkers}..remove(id);
      } else {
        _enabledMarkers = {..._enabledMarkers, id};
      }
    });
    _saveUiConfig();
  }

  void _addCustomMarker(GpsMarkerDef def) {
    setState(() {
      _customMarkers = [..._customMarkers, def];
      _enabledMarkers = {..._enabledMarkers, def.id};
      _markerIndex = null;
    });
    _saveUiConfig();
  }

  void _removeCustomMarker(String id) {
    setState(() {
      _customMarkers = _customMarkers.where((m) => m.id != id).toList();
      _enabledMarkers = {..._enabledMarkers}..remove(id);
      _markerIndex = null;
    });
    _saveUiConfig();
  }

  void _toggleQuickTag(GpsRoom room, GpsMarkerDef def) {
    _apply(() {
      final latest = gps.atlas.rooms[room.id];
      if (latest == null) return;
      final nextNote = GpsQuickTagHelper.toggleTag(latest.note, def);
      gps.putRoom(latest.copyWith(note: nextNote));
    });
  }

  void _select(String? id) {
    FocusScope.of(context).unfocus();
    setState(() {
      _selected = id;
      _focusRevision++;
    });
  }

  void _apply(VoidCallback action) {
    try {
      action();
    } on FormatException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _edit([GpsRoom? room, (int, int, int)? point]) async {
    final id = await showDialog<String>(
      context: context,
      builder: (_) => _RoomEditor(
        gps: gps,
        room: room,
        point: point,
        anchor: gps.atlas.rooms[_selected] ?? _preview ?? _here,
        area: _area,
      ),
    );
    if (mounted && id != null) _select(id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: gps,
    builder: (context, _) {
      final p = GpsMapPalette.of(context);
      final atlas = gps.atlas;
      final markerIndex = _ensureMarkerIndex(atlas);
      if (widget.mapOnly) {
        return _GpsCanvas(
          key: _canvas,
          atlas: atlas,
          area: _area,
          selected: _preview,
          current: _here,
          onNote: null,
          candidates: gps.candidates.map((room) => room.id).toSet(),
          route: gps.remaining,
          focusRevision: _focusRevision,
          onSelect: (id) => setState(() {
            _previewId = id;
            _focusRevision++;
          }),
          onAdd: null,
          markerIndex: markerIndex,
          enabledMarkers: _enabledMarkers,
          palette: p,
        );
      }
      final selected = atlas.rooms[_selected];
      final here = gps.currentId;
      final direct = here == null || selected == null
          ? null
          : gps.itinerary(here, selected.id);
      final route =
          direct ??
          (here == null || selected == null
              ? null
              : atlas.route(here, selected.id, preview: true));
      final editable = gps.ready && !gps.navigating;

      Widget body = LayoutBuilder(
        builder: (context, bounds) {
          final showSidebar =
              widget.expanded &&
              bounds.maxWidth >= 620 &&
              !_worldView &&
              !gps.navigating &&
              !_searching &&
              selected == null;
          final showMobileDrawerBtn =
              widget.expanded &&
              bounds.maxWidth < 620 &&
              !_worldView &&
              !gps.navigating &&
              !_searching &&
              selected == null;

          // 主画布区（保持 _GpsCanvas 的 GlobalKey 稳定，确保大小窗切换缩放与中心不变）
          Widget mainPane;
          if (selected != null && !gps.navigating) {
            mainPane = _details(
              selected,
              route,
              direct != null,
              compact: bounds.maxHeight < 92,
            );
          } else if (_searching && !gps.navigating) {
            mainPane = _results(atlas);
          } else if (_worldView && widget.expanded) {
            mainPane = GpsWorldView(
              atlas: atlas,
              markerIndex: markerIndex,
              currentArea: _here?.area ?? gps.liveArea,
              viewingArea: _area,
              palette: p,
              onEnterArea: (area) {
                final targetRoom = atlas.rooms.values
                    .where((r) => r.area == area)
                    .firstOrNull;
                setState(() {
                  _worldView = false;
                  _previewId = area == (_here?.area ?? gps.liveArea)
                      ? null
                      : targetRoom?.id;
                  _selected = null;
                  _focusRevision++;
                });
              },
            );
          } else if (!atlas.rooms.values.any((room) => room.area == _area)) {
            mainPane = _empty(editable);
          } else {
            final stampTarget = _preview ?? _here;
            final quickMarkers = markerIndex.allDefs
                .where((m) => m.quickStamp)
                .toList();
            mainPane = Stack(
              children: [
                Positioned.fill(
                  child: _GpsCanvas(
                    key: _canvas,
                    atlas: atlas,
                    area: _area,
                    selected: _preview,
                    current: _here,
                    onNote: editable ? _note : null,
                    candidates: gps.candidates.map((room) => room.id).toSet(),
                    route: gps.remaining,
                    focusRevision: _focusRevision,
                    onSelect: gps.navigating
                        ? (_) {}
                        : (id) {
                            // 大屏侧栏展开时，单击节点先聚焦高亮并更新右侧快捷卡，双击或点「详情」进完整详情页
                            if (showSidebar) {
                              setState(() {
                                _previewId = id;
                                _focusRevision++;
                              });
                            } else {
                              _select(id);
                            }
                          },
                    onAdd: editable ? (point) => _edit(null, point) : null,
                    markerIndex: markerIndex,
                    enabledMarkers: _enabledMarkers,
                    palette: p,
                    showCardinals: widget.expanded,
                    highlightRooms: _searchHighlights,
                    showAllInferredEdges: _showAllInferredEdges,
                    onNavigate: gps.navigating || !showSidebar
                        ? null
                        : (id) {
                            final hereId = _here?.id;
                            if (hereId == null || hereId == id) return;
                            final hasVerified =
                                gps.itinerary(hereId, id) != null;
                            _apply(() {
                              gps.navigate(id, explore: !hasVerified);
                              _showMap();
                            });
                          },
                  ),
                ),
                // 展开大屏底部「一键采集打标坞」
                if (widget.expanded &&
                    !gps.navigating &&
                    bounds.maxHeight >= 220)
                  Positioned(
                    left: showMobileDrawerBtn ? 8 : 10,
                    right: showMobileDrawerBtn ? 48 : 10,
                    bottom: 8,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: GpsQuickStampDock(
                        palette: p,
                        recording: gps.recording,
                        roomCount: atlas.rooms.length,
                        targetRoom: stampTarget,
                        quickMarkers: quickMarkers,
                        canEdit: editable,
                        canUndo: gps.canUndo,
                        onCapture: () => _apply(gps.capture),
                        onToggleTag: (def) {
                          if (stampTarget != null) {
                            _toggleQuickTag(stampTarget, def);
                          }
                        },
                        onOpenNote: stampTarget == null
                            ? null
                            : () => _note(stampTarget),
                        onUndo: () => _apply(gps.undo),
                      ),
                    ),
                  ),
                // 手机展开大屏：顶部快捷标记筛选横条 + 右下轻古风方印抽屉钮
                if (showMobileDrawerBtn) ...[
                  Positioned(
                    left: 6,
                    right: 6,
                    top: 6,
                    child: _mobileQuickFilterBar(markerIndex, p),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Tooltip(
                      message: '标记筛选与任务',
                      child: Material(
                        key: const ValueKey('gps-mobile-inspector-btn'),
                        color: p.surface.withValues(alpha: p.dark ? .95 : .97),
                        elevation: 2,
                        shadowColor: Colors.black.withValues(
                          alpha: p.dark ? .4 : .16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            p.isSongWoodblock ? 3 : 6,
                          ),
                          side: BorderSide(
                            color: p.isSongWoodblock ? p.vermilion : p.gold,
                            width: 1.15,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(
                            p.isSongWoodblock ? 3 : 6,
                          ),
                          onTap: () => _openMobileInspectorSheet(
                            context,
                            markerIndex,
                            p,
                          ),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(
                              Icons.tune,
                              size: 16,
                              color: p.isSongWoodblock ? p.vermilion : p.gold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          }

          if (!showSidebar) return mainPane;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: mainPane),
              GpsSidebarDivider(palette: p),
              SizedBox(
                width: math.min(272.0, bounds.maxWidth * 0.32),
                child: GpsInspectorSidebar(
                  gps: gps,
                  area: _area,
                  palette: p,
                  markerIndex: markerIndex,
                  enabledMarkers: _enabledMarkers,
                  customMarkers: _customMarkers,
                  selectedRoom: _preview ?? _here,
                  previewRoomId: _previewId,
                  recentLogs: _recentLogs,
                  onToggleMarker: _toggleMarker,
                  onAddCustomMarker: _addCustomMarker,
                  onRemoveCustomMarker: _removeCustomMarker,
                  onFocusRoom: (id) {
                    setState(() {
                      _worldView = false;
                      _previewId = id;
                      _selected = null;
                      _focusRevision++;
                    });
                  },
                  onOpenRoomDetails: _select,
                  onEditRoom: (room) => _edit(room),
                  onNoteRoom: _note,
                  onNavigateRoom: (room, explore) => _apply(() {
                    gps.navigate(room.id, explore: explore);
                    _showMap();
                  }),
                  onToggleRecording: (v) => _apply(() => gps.setRecording(v)),
                  onCaptureHere: () => _apply(gps.capture),
                  onAddRoom: () => _edit(),
                  onUndo: () => _apply(gps.undo),
                  onTransfer: () => widget.onTransfer(context),
                  onTravelMode: (mode) => _apply(() => gps.setTravelMode(mode)),
                  showAllInferredEdges: _showAllInferredEdges,
                  onToggleAllInferredEdges: (v) =>
                      setState(() => _showAllInferredEdges = v),
                  onSearchHighlightsChanged: (ids) =>
                      setState(() => _searchHighlights = ids),
                ),
              ),
            ],
          );
        },
      );

      Widget panelContent = Material(
        color: p.paper,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.isSongWoodblock ? 4 : 7),
          side: BorderSide(
            color: p.frameOuter.withValues(alpha: p.dark ? .72 : .80),
            width: widget.expanded ? 1.35 : 1.0,
          ),
        ),
        child: Container(
          decoration: p.isSongWoodblock && widget.expanded
              ? BoxDecoration(
                  border: Border.all(
                    color: p.frameInner.withValues(alpha: .35),
                    width: 0.7,
                  ),
                )
              : null,
          child: Column(
            children: [
              _toolbar(editable, selected, p),
              Divider(
                height: 1,
                thickness: p.isSongWoodblock ? 1.0 : 0.8,
                color: p.isSongWoodblock
                    ? p.frameOuter.withValues(alpha: .55)
                    : p.frameOuter.withValues(alpha: .38),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      );

      if (widget.expanded && _opacity < 0.995) {
        panelContent = Opacity(opacity: _opacity, child: panelContent);
      }
      return panelContent;
    },
  );

  Widget _mobileQuickFilterBar(
    GpsAtlasMarkerIndex markerIndex,
    GpsMapPalette p,
  ) {
    final chips = markerIndex.allDefs
        .where(
          (m) => const {
            'station',
            'shop',
            'sect',
            'herb',
            'ore',
            'task',
            'hazard',
            'boss',
          }.contains(m.id),
        )
        .toList();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 5,
        children: [
          for (final m in chips)
            InkWell(
              onTap: () => _toggleMarker(m.id),
              borderRadius: BorderRadius.circular(4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: _enabledMarkers.contains(m.id)
                      ? p.surface.withValues(alpha: .95)
                      : p.panelBg.withValues(alpha: .72),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: _enabledMarkers.contains(m.id)
                        ? m.colorFor(p)
                        : p.line,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 3,
                  children: [
                    Icon(m.icon, size: 11, color: m.colorFor(p)),
                    Text(
                      m.shortLabel,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: _enabledMarkers.contains(m.id) ? p.ink : p.muted,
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

  Future<void> _openMobileInspectorSheet(
    BuildContext context,
    GpsAtlasMarkerIndex markerIndex,
    GpsMapPalette p,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.panelBg,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, sheetSetState) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.68,
        child: GpsInspectorSidebar(
          gps: gps,
          area: _area,
          palette: p,
          markerIndex: _ensureMarkerIndex(gps.atlas),
          enabledMarkers: _enabledMarkers,
          customMarkers: _customMarkers,
          selectedRoom: _preview ?? _here,
          previewRoomId: _previewId,
          recentLogs: _recentLogs,
          onToggleMarker: (id) {
            _toggleMarker(id);
            sheetSetState(() {});
          },
          onAddCustomMarker: (def) {
            _addCustomMarker(def);
            sheetSetState(() {});
          },
          onRemoveCustomMarker: (id) {
            _removeCustomMarker(id);
            sheetSetState(() {});
          },
          onFocusRoom: (id) {
            Navigator.pop(ctx);
            setState(() {
              _worldView = false;
              _previewId = id;
              _selected = null;
              _focusRevision++;
            });
          },
          onOpenRoomDetails: (id) {
            Navigator.pop(ctx);
            _select(id);
          },
          onEditRoom: (room) {
            Navigator.pop(ctx);
            _edit(room);
          },
          onNoteRoom: (room) {
            Navigator.pop(ctx);
            _note(room);
          },
          onNavigateRoom: (room, explore) {
            Navigator.pop(ctx);
            _apply(() {
              gps.navigate(room.id, explore: explore);
              _showMap();
            });
          },
          onToggleRecording: (v) {
            _apply(() => gps.setRecording(v));
            sheetSetState(() {});
          },
          onCaptureHere: () {
            _apply(gps.capture);
            sheetSetState(() {});
          },
          onAddRoom: () {
            Navigator.pop(ctx);
            _edit();
          },
          onUndo: () {
            _apply(gps.undo);
            sheetSetState(() {});
          },
          onTransfer: () {
            Navigator.pop(ctx);
            widget.onTransfer(context);
          },
          onTravelMode: (mode) {
            _apply(() => gps.setTravelMode(mode));
            sheetSetState(() {});
          },
          showAllInferredEdges: _showAllInferredEdges,
          onToggleAllInferredEdges: (v) {
            setState(() => _showAllInferredEdges = v);
            sheetSetState(() {});
          },
          onSearchHighlightsChanged: (ids) =>
              setState(() => _searchHighlights = ids),
        ),
      ),
    ),
  );

  Widget _empty(bool editable) => Center(
    child: SingleChildScrollView(
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton(
            onPressed: editable ? () => widget.onTransfer(context) : null,
            child: const Text('地图包'),
          ),
          TextButton(
            onPressed: editable
                ? () => _apply(() => gps.setRecording(!gps.recording))
                : null,
            child: Text(gps.recording ? '停止采集' : '在线采集'),
          ),
        ],
      ),
    ),
  );

  void _showMap([String? preview]) {
    _previewId = preview;
    _searching = false;
    _worldView = false;
    _select(null);
  }

  Widget _toolbar(bool editable, GpsRoom? selected, GpsMapPalette p) {
    final next = gps.remaining.firstOrNull;
    final pending = gps.pendingManualEdge;
    final inList = !gps.navigating && (_searching || selected != null);
    final title = pending != null
        ? '手动 ${pending.command} → ${gps.atlas.rooms[pending.to]?.name}'
        : next != null
        ? '${next.command} → ${gps.atlas.rooms[next.to]?.name} · 余${gps.remaining.length}步'
        : _worldView
        ? '山河总览 · 世界拓扑图'
        : selected?.name ?? gps.status;

    Widget tool(
      String label,
      IconData icon,
      VoidCallback? action, {
      Color? color,
    }) => SizedBox(
      width: 30,
      height: 34,
      child: IconButton(
        padding: EdgeInsets.zero,
        iconSize: 17,
        tooltip: label,
        onPressed: action,
        icon: Icon(icon, color: color ?? p.ink),
      ),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final wideBar = widget.expanded && box.maxWidth >= 600;
        final extraWideBar = widget.expanded && box.maxWidth >= 780;
        return Container(
          height: widget.expanded ? 38 : 36,
          color: p.panelBg,
          child: Row(
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.move,
                child: GestureDetector(
                  key: const ValueKey('gps-drag'),
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (details) => widget.onDrag(details.delta),
                  child: SizedBox(
                    width: 24,
                    height: 36,
                    child: Icon(Icons.drag_indicator, size: 17, color: p.muted),
                  ),
                ),
              ),
              if (inList)
                tool('返回小地图', Icons.arrow_back, () => _showMap(_previewId))
              else
                tool('定位到当前房间', Icons.my_location, _showMap),
              if (!inList &&
                  !gps.navigating &&
                  !_worldView &&
                  gps.atlas.rooms.isNotEmpty)
                Expanded(child: _cities())
              else if (_searching && selected == null && !gps.navigating)
                Expanded(
                  child: TextField(
                    key: const ValueKey('gps-query'),
                    controller: _query,
                    style: TextStyle(fontSize: 12, color: p.ink),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: switch (_kind) {
                        GpsKind.transport => '驿站、渡口、站名',
                        GpsKind.shop => '店名、商品、卖家',
                        GpsKind.sect => '门派、地点、区域',
                        GpsKind.task => '任务名、步骤、条件、物品',
                        _ => '搜地点、人物、物品',
                      },
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 7,
                      ),
                      suffixIconConstraints: const BoxConstraints.tightFor(
                        width: 30,
                        height: 30,
                      ),
                      suffixIcon: _query.text.isEmpty
                          ? null
                          : tool(
                              '清空搜索',
                              Icons.close,
                              () => setState(_query.clear),
                            ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: Tooltip(
                    message: gps.status,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                        fontFamilyFallback: Jianghu.serif,
                      ),
                    ),
                  ),
                ),
              // 宽屏快捷任务标记勾选（对标剑三顶栏）
              if (extraWideBar &&
                  !inList &&
                  !gps.navigating &&
                  !_worldView) ...[
                for (final (id, label) in const [
                  ('task', '任务'),
                  ('clue', '线索'),
                  ('hazard', '险境'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InkWell(
                      onTap: () => _toggleMarker(id),
                      borderRadius: BorderRadius.circular(3),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: _enabledMarkers.contains(id)
                              ? (p.isSongWoodblock ? p.vermilion : p.gold)
                                    .withValues(alpha: .14)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(
                            color: _enabledMarkers.contains(id)
                                ? (p.isSongWoodblock ? p.vermilion : p.gold)
                                : p.line,
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: _enabledMarkers.contains(id)
                                ? p.ink
                                : p.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              // 展开态：山河总览 ↔ 区域详图切换钮
              if (widget.expanded &&
                  !gps.navigating &&
                  !inList &&
                  gps.atlas.rooms.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: OutlinedButton(
                    key: const ValueKey('gps-world-toggle'),
                    onPressed: () => setState(() => _worldView = !_worldView),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _worldView
                          ? (p.isSongWoodblock
                                ? Colors.white
                                : const Color(0xff101e21))
                          : p.ink,
                      backgroundColor: _worldView
                          ? (p.isSongWoodblock ? p.vermilion : p.gold)
                          : p.surface,
                      side: BorderSide(
                        color: p.isSongWoodblock
                            ? p.frameOuter.withValues(alpha: .65)
                            : p.gold.withValues(alpha: .72),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 24),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    child: Text(
                      _worldView ? '区域详图' : '山河总览',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              // 宽屏不透明度微调滑块（对标剑三「地图不透明度」）
              if (wideBar && !inList)
                Tooltip(
                  message: '地图不透明度 ${(_opacity * 100).round()}%',
                  child: SizedBox(
                    width: 72,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 5,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 10,
                        ),
                      ),
                      child: Slider(
                        key: const ValueKey('gps-opacity-slider'),
                        value: _opacity,
                        min: 0.45,
                        max: 1.0,
                        activeColor: p.isSongWoodblock ? p.vermilion : p.gold,
                        inactiveColor: p.line,
                        onChanged: (v) => setState(() => _opacity = v),
                        onChangeEnd: (_) => _saveUiConfig(),
                      ),
                    ),
                  ),
                ),
              if (pending != null) ...[
                tool('刷新位置', Icons.refresh, widget.onRefresh),
                tool(
                  '已手动通过，继续',
                  Icons.play_circle_outline,
                  () => _apply(() => gps.confirmManualArrival(pending.to)),
                ),
              ],
              if (gps.navigating)
                tool(
                  '停止导航',
                  Icons.stop_circle_outlined,
                  gps.stop,
                  color: p.route,
                )
              else ...[
                if (!inList &&
                    !_worldView &&
                    _preview == null &&
                    _specialExits.isNotEmpty)
                  _exitMenu(),
                if (!_searching || selected != null)
                  tool('搜索地图', Icons.search, () {
                    _worldView = false;
                    _searching = true;
                    _select(null);
                  }),
                if (selected != null)
                  tool(
                    '编辑地点和标注',
                    Icons.edit_location_alt_outlined,
                    editable ? () => _edit(selected) : null,
                  ),
                if (gps.recording && !inList)
                  tool(
                    '停止采集',
                    Icons.pause_circle,
                    () => gps.setRecording(false),
                    color: p.jade,
                  ),
                SizedBox(
                  width: 30,
                  child: PopupMenuButton<String>(
                    tooltip: '地图工具',
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.more_horiz, size: 18, color: p.ink),
                    iconSize: 18,
                    enabled: editable,
                    onSelected: (value) => _apply(() {
                      switch (value) {
                        case 'world':
                          if (!widget.expanded) widget.onToggleSize();
                          setState(() {
                            _searching = false;
                            _selected = null;
                            _worldView = true;
                          });
                        case 'package':
                          widget.onTransfer(context);
                        case 'record':
                          gps.setRecording(!gps.recording);
                        case 'capture':
                          gps.capture();
                        case 'refresh':
                          widget.onRefresh();
                        case 'add':
                          _edit();
                        case 'note':
                          final target = selected ?? _preview ?? _here;
                          if (target != null) _note(target);
                        case 'undo':
                          gps.undo();
                        case 'zoom-in':
                          _canvas.currentState?._zoom(1.25);
                        case 'zoom-out':
                          _canvas.currentState?._zoom(.8);
                        case 'travel-traffic':
                          gps.setTravelMode(GpsTravelMode.traffic);
                        case 'travel-rideto':
                          gps.setTravelMode(GpsTravelMode.rideto);
                        case 'travel-walk':
                          gps.setTravelMode(GpsTravelMode.walk);
                        default:
                          final level = int.tryParse(value);
                          if (level != null) {
                            _canvas.currentState?._changeFloor(level);
                          }
                      }
                    }),
                    itemBuilder: (_) => [
                      if (gps.atlas.rooms.isNotEmpty)
                        const PopupMenuItem(
                          height: 36,
                          value: 'world',
                          child: Text('山河总览（世界地图）'),
                        ),
                      const PopupMenuItem(
                        height: 36,
                        value: 'package',
                        child: Text('地图包'),
                      ),
                      for (final mode in GpsTravelMode.values)
                        CheckedPopupMenuItem(
                          height: 36,
                          value: 'travel-${mode.name}',
                          checked: gps.travelMode == mode,
                          child: Text(mode.label),
                        ),
                      if ((selected ?? _preview ?? _here) != null)
                        const PopupMenuItem(
                          height: 36,
                          value: 'note',
                          child: Text('备注与门派'),
                        ),
                      PopupMenuItem(
                        height: 36,
                        value: 'record',
                        child: Text(gps.recording ? '停止采集' : '在线采集'),
                      ),
                      const PopupMenuItem(
                        height: 36,
                        value: 'capture',
                        child: Text('记录此地'),
                      ),
                      const PopupMenuItem(
                        height: 36,
                        value: 'refresh',
                        child: Text('刷新位置'),
                      ),
                      const PopupMenuItem(
                        height: 36,
                        value: 'add',
                        child: Text('新建地点'),
                      ),
                      PopupMenuItem(
                        height: 36,
                        value: 'undo',
                        enabled: gps.canUndo,
                        child: const Text('撤销'),
                      ),
                      if (!inList &&
                          !_worldView &&
                          gps.atlas.rooms.isNotEmpty) ...[
                        const PopupMenuItem(
                          height: 36,
                          value: 'zoom-in',
                          child: Text('放大'),
                        ),
                        const PopupMenuItem(
                          height: 36,
                          value: 'zoom-out',
                          child: Text('缩小'),
                        ),
                        if ((_canvas.currentState?.grid.layers.length ?? 0) > 1)
                          for (final level
                              in _canvas.currentState!.grid.layers.keys.toList()
                                ..sort())
                            PopupMenuItem(
                              height: 36,
                              value: '$level',
                              child: Text('切到 $level 层'),
                            ),
                      ],
                    ],
                  ),
                ),
              ],
              tool(
                widget.expanded ? '还原窗口' : '放大窗口',
                widget.expanded ? Icons.fullscreen_exit : Icons.fullscreen,
                widget.onToggleSize,
              ),
              tool('收起小地图', Icons.close, widget.onClose),
            ],
          ),
        );
      },
    );
  }

  Widget _results(GpsAtlas atlas) {
    if (_taskSearch) return _taskResults(atlas);
    final matches = atlas.search(_query.text, kind: _kind);
    final area = _here?.area ?? _area;
    final hits = [
      ...matches.where((hit) => hit.room.area == area),
      ...matches.where((hit) => hit.room.area != area),
    ];
    final term = _query.text.trim().toLowerCase();
    final marked = hits
        .where((hit) => hit.kind == GpsKind.sect)
        .map((hit) => hit.title)
        .toSet();
    final clues = [
      if (_kind == GpsKind.sect || (_kind == null && term.isNotEmpty))
        for (final entry in atlas.sectGuide.entries)
          if (!marked.contains(entry.key) &&
              '${entry.key} ${entry.value}'.toLowerCase().contains(term))
            entry,
    ];
    final candidates =
        gps.currentId == null && _query.text.isEmpty && _kind == null
        ? gps.candidates
        : const <GpsRoom>[];
    return CustomScrollView(
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      for (final entry in _labels.entries)
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(31, 28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            textStyle: Theme.of(context).textTheme.labelMedium,
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            backgroundColor: _kind == entry.key
                                ? Jianghu.bronzeTint(context)
                                : null,
                          ),
                          onPressed: () => setState(() => _kind = entry.key),
                          child: Text(entry.value),
                        ),
                    ],
                  ),
                ),
                if (candidates.isNotEmpty) const Text('有多个可能的位置，核对描述后绑定所在地点。'),
                if (hits.isEmpty && clues.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      atlas.rooms.isEmpty
                          ? '从「地图包」导入，或打开「在线采集」后回到游戏走动。'
                          : '没有匹配记录，试试别的名称或英文代号。',
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverList.builder(
          itemCount: candidates.length,
          itemBuilder: (context, index) {
            final room = candidates[index];
            return ListTile(
              leading: const Icon(Icons.help_outline),
              title: Text('候选 · ${_place(room)}'),
              subtitle: Text(room.fingerprint),
              onTap: () => _select(room.id),
            );
          },
        ),
        SliverList.builder(
          itemCount: clues.length,
          itemBuilder: (context, index) {
            final clue = clues[index];
            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              horizontalTitleGap: 5,
              leading: const Icon(Icons.menu_book_outlined, size: 16),
              title: Text(clue.key),
              subtitle: Text(clue.value),
            );
          },
        ),
        SliverList.builder(
          itemCount: hits.length,
          itemBuilder: (context, index) {
            final hit = hits[index];
            final room = hit.room;
            return ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              horizontalTitleGap: 5,
              leading: switch (hit.kind) {
                GpsKind.transport ||
                GpsKind.shop ||
                GpsKind.sect => _FacilitySeal(
                  room.facilities.firstWhere((item) => item.kind == hit.kind),
                ),
                _ => Text(
                  _labels[hit.kind]!,
                  style: TextStyle(color: Jianghu.gold(context)),
                ),
              },
              title: Text(
                hit.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                hit.kind == GpsKind.room
                    ? _place(room)
                    : '${hit.detail} · (${room.x}, ${room.y})',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Icon(
                room.id == gps.currentId
                    ? Icons.my_location
                    : Icons.chevron_right,
              ),
              onTap: () => _select(room.id),
            );
          },
        ),
      ],
    );
  }

  Widget _taskResults(GpsAtlas atlas) {
    final tasks = atlas.searchTasks(_query.text);
    return ListView.builder(
      primary: false,
      itemCount: tasks.length,
      itemBuilder: (context, index) {
        final task = tasks[index];
        return ListTile(
          dense: true,
          leading: Text('任务', style: TextStyle(color: Jianghu.gold(context))),
          title: Text(
            '${task.index == null ? '' : '${task.index}. '}${task.name}',
          ),
          subtitle: Text(
            '${task.status.isEmpty ? '未标状态' : task.status} · ${task.detail}',
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: task.candidates.length == 1
              ? () => _showMap(task.candidates.single.$1)
              : null,
          isThreeLine: task.candidates.isNotEmpty,
          trailing: task.candidates.isEmpty
              ? null
              : PopupMenuButton<String>(
                  tooltip: '查看任务候选地点',
                  onSelected: (id) => _showMap(id),
                  itemBuilder: (_) => [
                    for (final candidate in task.candidates)
                      PopupMenuItem(
                        value: candidate.$1,
                        child: Text(
                          '${candidate.$2} · ${candidate.$3} · ${candidate.$4}',
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }

  Widget _details(
    GpsRoom room,
    List<GpsEdge>? route,
    bool verified, {
    required bool compact,
  }) {
    final atlas = gps.atlas;
    final editable = gps.ready && !gps.navigating;
    final current = room.id == gps.currentId;
    final linked = atlas.edges.values.where((edge) => edge.from == room.id);
    final rides =
        route?.where((step) => step.isRide).toList() ?? const <GpsEdge>[];
    final firstConditional = route
        ?.where((edge) => edge.requiresManualConfirmation)
        .firstOrNull;
    final firstRide = rides.firstOrNull;
    final probe = gps.probeDirection(room.id);
    final visibleGpsStatus = switch (room.status) {
      'map-only' => '参考地点 · 未核验',
      'observed' || 'verified' => '已采集',
      'disabled' => '不可用',
      _ => '手动地点',
    };
    final canExplore =
        !verified &&
        route != null &&
        route.isNotEmpty &&
        gps.currentId != null &&
        !current;
    final canStart = probe != null || verified && !current || canExplore;
    final start = FilledButton(
      style: compact
          ? FilledButton.styleFrom(
              minimumSize: const Size(64, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            )
          : null,
      onPressed: editable
          ? () => _apply(() {
              gps.navigate(room.id, explore: canExplore);
              _showMap();
            })
          : null,
      child: Text(
        canExplore && firstConditional == null
            ? '试走导航'
            : canExplore
            ? '机关前停止'
            : '开始导航',
      ),
    );
    final summary = KeyedSubtree(
      key: const ValueKey('gps-sidebar-selected-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _showMap(room.id),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    room.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Text(' · 看图', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          Row(
            children: [
              if (room.sect.isNotEmpty)
                Expanded(
                  child: Text(
                    '门派 · ${room.sect}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              for (final facility in room.facilities)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _FacilitySeal(facility),
                ),
              Flexible(
                child: Text(
                  probe == null
                      ? visibleGpsStatus
                      : '自动向${ansiDirectionLabels[probe] ?? probe}辨位',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return ListView(
      primary: false,
      key: ValueKey(room.id),
      padding: EdgeInsets.symmetric(horizontal: 9, vertical: compact ? 2 : 4),
      children: [
        summary,
        if (room.sameNameSource.isNotEmpty)
          Text(
            '同名来源：${room.sameNameSource.join('、')}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (room.researchRefs.isNotEmpty)
          Text(
            '任务引用：${room.researchRefs.map((ref) => ref.label).join('、')}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (room.hazard != null && room.hazard!.detail.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '风险提示：${room.hazard!.detail}',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: Colors.red),
            ),
          ),
        if (firstConditional != null)
          Text(
            '机关前停止 · ${firstConditional.condition}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Jianghu.gold(context)),
          ),
        for (final interaction in room.interactions)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              interaction.status == 'disabled'
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline,
              color: interaction.status == 'disabled'
                  ? Colors.red
                  : Jianghu.gold(context),
              size: 18,
            ),
            title: Text(
              '${interaction.status == 'disabled' ? '已阻止' : '交互线索'} · ${interaction.target}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            subtitle: Text(interaction.detail),
          ),
        if (canStart) start,
        if (firstRide != null) ...[
          Text(
            rides
                .map(
                  (edge) =>
                      '${atlas.rooms[edge.from]!.name} → ${atlas.rooms[edge.to]!.name}',
                )
                .join('\n'),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Jianghu.gold(context)),
          ),
          Text(
            '${gps.travelMode.label} · 到站后自动继续步行',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ] else if (probe == null && (route == null || current))
          Text(
            current
                ? '你在这里'
                : gps.currentId == null && gps.candidates.isNotEmpty
                ? '没有共同可走的路线，点搜索查看候选地点'
                : gps.currentId == null
                ? '尚未定位，点地图工具 → 刷新位置'
                : '暂无连通路线，请核对出口和方向',
            style: TextStyle(color: Jianghu.gold(context), fontSize: 12),
          ),
        if (firstRide == null && route != null && route.isNotEmpty)
          Text(
            '${verified ? '可导航' : '参考路线 · 每步按现场出口试走'} · ${route.length} 步\n'
            '${route.take(24).map((step) => step.command).join(' → ')}${route.length > 24 ? ' …' : ''}',
            style: TextStyle(color: Jianghu.gold(context), fontSize: 12),
          ),
        if (firstConditional != null)
          Text(
            '条件机关：${firstConditional.command} → ${atlas.rooms[firstConditional.to]?.name ?? '未知地点'}。该路线会在机关前停止，不会自动发送入口动作。',
            style: TextStyle(color: Jianghu.gold(context), fontSize: 12),
          ),
        if (firstRide != null)
          Text(
            '步行 ${route!.length - rides.length} 步 · 乘车 ${rides.length} 次',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        TextButton.icon(
          onPressed: editable ? () => _note(room) : null,
          icon: const Icon(Icons.bookmark_outline, size: 16),
          label: Text(room.note.isEmpty ? '备注与门派' : room.note),
        ),
        if (!current &&
            gps.candidates.any((candidate) => candidate.id == room.id))
          OutlinedButton(
            onPressed: editable ? () => _apply(() => gps.bind(room.id)) : null,
            child: const Text('绑定为当前位置'),
          ),
        if (room.fingerprint.isNotEmpty)
          JianghuField(
            label: '描述',
            value: room.fingerprint.replaceAll('|', ' · '),
          ),
        if (room.exits != null)
          JianghuField(
            label: '出口',
            value: room.exits!.isEmpty ? '无' : room.exits!.join('、'),
          ),
        for (final destination in room.rides)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('乘车直达 · ${atlas.rooms[destination]!.name}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _select(destination),
          ),
        for (final person in room.people) ...[
          _entry('人物', person),
          for (final item in person.goods) _entry('出售', item),
        ],
        for (final item in room.items) _entry('物品', item),
        const Divider(),
        Row(
          children: [
            const Expanded(child: Text('从这里出发')),
            TextButton.icon(
              onPressed: editable && atlas.rooms.length > 1
                  ? () => _edge(room)
                  : null,
              icon: const Icon(Icons.add_road),
              label: const Text('添加连线'),
            ),
          ],
        ),
        for (final edge in linked)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${edge.command} → ${_place(atlas.rooms[edge.to]!)}'),
            subtitle: Text(_edgeLabel(edge)),
            onTap: () => _select(edge.to),
            trailing: IconButton(
              tooltip: '编辑连线',
              onPressed: editable ? () => _edge(room, edge) : null,
              icon: const Icon(Icons.edit_outlined),
            ),
          ),
        if (linked.isEmpty) const Text('暂无连线。采集时实际走过的方向会记入地图。'),
        TextButton(
          onPressed: editable ? () => _delete(room) : null,
          child: const Text('删除地点'),
        ),
      ],
    );
  }

  Widget _entry(String label, GpsEntry entry) => JianghuField(
    label: label,
    value: [
      entry.name,
      entry.id,
      entry.detail,
    ].where((text) => text.isNotEmpty).join(' · '),
  );

  void _edge(GpsRoom room, [GpsEdge? edge]) => showDialog<void>(
    context: context,
    builder: (_) => _EdgeEditor(gps: gps, source: room, edge: edge),
  );

  Future<void> _delete(GpsRoom room) async {
    final atlas = gps.atlas;
    final count =
        atlas.edges.values
            .where((edge) => edge.from == room.id || edge.to == room.id)
            .length +
        atlas.rooms.values
            .where((place) => place.rides.contains(room.id))
            .length +
        room.rides.length;
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: const BoxConstraints(maxWidth: 360, maxHeight: 322),
        scrollable: true,
        title: Text('删除${room.name}？'),
        content: Text('此地的标注、人物、物品及 $count 条连线会一同删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (!mounted || remove != true) return;
    _apply(() {
      if (atlas != gps.atlas) throw const FormatException('地图已更新，请重新核对。');
      gps.deleteRoom(room.id);
      _select(null);
    });
  }
}
