// [INPUT]: GpsAtlas/GpsRoom 房间设施、NPC、物品、任务、险境与备注标签，以及当前明暗主题。
// [OUTPUT]: 方案三「宋刻线装 · 舆地志」（明色）与方案四「青绿金线 · 绘卷脉络」（暗色）色板、20 枚内置可扩展标记注册表、快捷打标工具与印记徽章控件。
// [POS]: 通用舆图 UI 的视觉令牌与可扩展标记内核；不修改 lib/core 路网结构，向后兼容 jiumeng-map/1 地图包。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/gps_atlas.dart';
import 'jianghu_ui.dart';

/// 舆图双主题色板：明色采用方案三「宋刻线装 · 舆地志」，暗色采用方案四「青绿金线 · 绘卷脉络」。
class GpsMapPalette {
  const GpsMapPalette({
    required this.dark,
    required this.paper,
    required this.surface,
    required this.panelBg,
    required this.frameOuter,
    required this.frameInner,
    required this.ink,
    required this.muted,
    required this.line,
    required this.road,
    required this.roadMuted,
    required this.route,
    required this.jade,
    required this.jadeSoft,
    required this.gold,
    required this.goldSoft,
    required this.indigo,
    required this.vermilion,
    required this.tooltipBg,
    required this.tooltipInk,
  });

  final bool dark;
  final Color paper;
  final Color surface;
  final Color panelBg;
  final Color frameOuter;
  final Color frameInner;
  final Color ink;
  final Color muted;
  final Color line;
  final Color road;
  final Color roadMuted;
  final Color route;
  final Color jade;
  final Color jadeSoft;
  final Color gold;
  final Color goldSoft;
  final Color indigo;
  final Color vermilion;
  final Color tooltipBg;
  final Color tooltipInk;

  bool get isSongWoodblock => !dark;
  bool get isCeladonGold => dark;

  static GpsMapPalette of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark) {
      // 方案四「青绿金线 · 绘卷脉络」
      return const GpsMapPalette(
        dark: true,
        paper: Color(0xff112124),
        surface: Color(0xff172c30),
        panelBg: Color(0xff0d1a1d),
        frameOuter: Color(0xffc9a86a),
        frameInner: Color(0xff335357),
        ink: Color(0xffefe8d8),
        muted: Color(0xff8fa8a4),
        line: Color(0xff254146),
        road: Color(0xffc9a86a),
        roadMuted: Color(0xff4f7270),
        route: Color(0xffe56f54),
        jade: Color(0xff66bfa8),
        jadeSoft: Color(0xff193935),
        gold: Color(0xffd7b46e),
        goldSoft: Color(0xff2c291b),
        indigo: Color(0xff62a9ce),
        vermilion: Color(0xffe06452),
        tooltipBg: Color(0xe80c1719),
        tooltipInk: Color(0xfff2ecdf),
      );
    }
    // 方案三「宋刻线装 · 舆地志」
    return const GpsMapPalette(
      dark: false,
      paper: Color(0xfff6f1e6),
      surface: Color(0xfffbf8f0),
      panelBg: Color(0xfff1eadb),
      frameOuter: Color(0xffb64538),
      frameInner: Color(0xffc96d5e),
      ink: Color(0xff26221e),
      muted: Color(0xff6d6458),
      line: Color(0xffd5cab6),
      road: Color(0xff3b352f),
      roadMuted: Color(0xff9c9181),
      route: Color(0xffb83c2e),
      jade: Color(0xff3b6e5e),
      jadeSoft: Color(0xffe2eee9),
      gold: Color(0xff9a7230),
      goldSoft: Color(0xfff3ead6),
      indigo: Color(0xff3a6482),
      vermilion: Color(0xffb64538),
      tooltipBg: Color(0xea24201c),
      tooltipInk: Color(0xfff8f3e8),
    );
  }
}

enum GpsMarkerCategory {
  transport('交通枢纽'),
  people('人物与势力'),
  resource('资源与物品'),
  task('任务与机关'),
  special('江湖要地');

  const GpsMarkerCategory(this.label);
  final String label;
}

enum GpsMarkerTone { vermilion, indigo, jade, gold, ink, purple, amber }

typedef GpsMarkerPredicate = bool Function(
  GpsRoom room,
  GpsAtlas atlas,
  Set<String> taskRoomIds,
  Set<String> crossAreaRoomIds,
  Set<String> mechanismRoomIds,
);

/// 单个可扩展地图标记定义（内置 20 项，也支持玩家自定义扩展）。
class GpsMarkerDef {
  const GpsMarkerDef({
    required this.id,
    required this.category,
    required this.label,
    required this.shortLabel,
    required this.symbol,
    required this.tag,
    required this.icon,
    required this.tone,
    this.priority = 50,
    this.defaultEnabled = true,
    this.quickStamp = false,
    this.custom = false,
    this.facility,
    this.predicate,
  });

  final String id;
  final GpsMarkerCategory category;
  final String label;
  final String shortLabel;
  final String symbol;
  final String tag;
  final IconData icon;
  final GpsMarkerTone tone;
  final int priority;
  final bool defaultEnabled;
  final bool quickStamp;
  final bool custom;
  final GpsFacility? facility;
  final GpsMarkerPredicate? predicate;

  Color colorFor(GpsMapPalette p) => switch (tone) {
    GpsMarkerTone.vermilion => p.vermilion,
    GpsMarkerTone.indigo => p.indigo,
    GpsMarkerTone.jade => p.jade,
    GpsMarkerTone.gold => p.gold,
    GpsMarkerTone.ink => p.dark ? p.ink : const Color(0xff3a352f),
    GpsMarkerTone.purple => p.dark
        ? const Color(0xffb58ee0)
        : const Color(0xff724c9b),
    GpsMarkerTone.amber => p.dark
        ? const Color(0xffe0a34c)
        : const Color(0xffb36c1f),
  };

  bool matches(
    GpsRoom room,
    GpsAtlas atlas, {
    required Set<String> taskRoomIds,
    required Set<String> crossAreaRoomIds,
    required Set<String> mechanismRoomIds,
  }) {
    if (GpsQuickTagHelper.hasTag(room.note, tag)) return true;
    final fn = predicate;
    if (fn != null &&
        fn(room, atlas, taskRoomIds, crossAreaRoomIds, mechanismRoomIds)) {
      return true;
    }
    return false;
  }

  Map<String, dynamic> toCustomJson() => {
    'id': id,
    'label': label,
    'symbol': symbol,
    'tag': tag,
    'tone': tone.name,
    'iconIndex': GpsMarkerRegistry.customIconChoices.indexOf(icon).clamp(
      0,
      GpsMarkerRegistry.customIconChoices.length - 1,
    ),
  };

  static GpsMarkerDef? fromCustomJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    final label = (json['label'] as String?)?.trim() ?? '';
    final symbol = (json['symbol'] as String?)?.trim() ?? '';
    if (id.isEmpty || label.isEmpty) return null;
    final safeSymbol = symbol.isEmpty
        ? label.characters.first
        : symbol.characters.first;
    final tag = (json['tag'] as String?)?.trim();
    final toneName = json['tone'] as String?;
    final tone = GpsMarkerTone.values.firstWhere(
      (t) => t.name == toneName,
      orElse: () => GpsMarkerTone.gold,
    );
    final iconIdx = (json['iconIndex'] as int?) ?? 0;
    final choices = GpsMarkerRegistry.customIconChoices;
    final icon = choices[iconIdx.clamp(0, choices.length - 1)];
    return GpsMarkerDef(
      id: id,
      category: GpsMarkerCategory.special,
      label: label.length > 10 ? label.substring(0, 10) : label,
      shortLabel: label.length > 4 ? label.substring(0, 4) : label,
      symbol: safeSymbol,
      tag: (tag == null || tag.isEmpty) ? '[$safeSymbol]' : tag,
      icon: icon,
      tone: tone,
      priority: 45,
      defaultEnabled: true,
      quickStamp: true,
      custom: true,
    );
  }
}

/// 20 枚内置可扩展古风地图标记注册表（兼容任意 MUD 地图包与 jiumeng-map/1）。
abstract final class GpsMarkerRegistry {
  static final _serviceRe = RegExp(r'客栈|酒楼|酒馆|茶馆|钱庄|银号|当铺|药铺|医馆');
  static final _herbRe = RegExp(r'草药|灵芝|人参|止血草|金创|当归|川贝|枸杞|仙草|百草|药材|花草');
  static final _oreRe = RegExp(r'矿|铁石|玄铁|铜矿|银矿|金矿|玉石|晶石|矿洞|冶炼');
  static final _gatherRe = RegExp(r'采集|采药|挖矿|钓鱼|伐木|采摘|寻宝|挖宝');
  static final _bossRe = RegExp(r'boss|首领|头目|教主|寨主|魔头|霸主|妖王|护法|长老', caseSensitive: false);
  static final _dungeonRe = RegExp(r'秘境|副本|地宫|禁地|迷宫|古墓|魔窟|深渊|密室|试炼');
  static final _trainingRe = RegExp(r'练功|打坐|吐纳|闭关|演武|木人|静室|蒲团|练武');
  static final _courierRe = RegExp(r'信使|邮差|驿报|飞鸽|传书|信箱|驿站信');

  static bool _textMatches(GpsRoom room, RegExp re) {
    if (re.hasMatch(room.name) || re.hasMatch(room.note)) return true;
    for (final p in room.people) {
      if (re.hasMatch(p.name) ||
          re.hasMatch(p.detail) ||
          p.keywords.any(re.hasMatch)) {
        return true;
      }
    }
    for (final item in room.items) {
      if (re.hasMatch(item.name) ||
          re.hasMatch(item.detail) ||
          item.keywords.any(re.hasMatch)) {
        return true;
      }
    }
    return false;
  }

  static const customIconChoices = <IconData>[
    Icons.star_outline,
    Icons.bookmark_outline,
    Icons.local_offer_outlined,
    Icons.explore_outlined,
    Icons.auto_awesome_outlined,
    Icons.pets_outlined,
    Icons.restaurant_outlined,
    Icons.water_drop_outlined,
    Icons.local_florist_outlined,
    Icons.vpn_key_outlined,
  ];

  static final List<GpsMarkerDef> builtin = List.unmodifiable([
    // ── 一、交通枢纽 (4) ──
    GpsMarkerDef(
      id: 'station',
      category: GpsMarkerCategory.transport,
      label: '驿站交通',
      shortLabel: '驿站',
      symbol: '驿',
      tag: '[驿]',
      icon: Icons.directions_transit_outlined,
      tone: GpsMarkerTone.vermilion,
      priority: 100,
      quickStamp: true,
      facility: GpsFacility.station,
      predicate: (room, _, _, _, _) =>
          room.facilities.contains(GpsFacility.station) || room.rides.isNotEmpty,
    ),
    GpsMarkerDef(
      id: 'ferry',
      category: GpsMarkerCategory.transport,
      label: '渡口舟楫',
      shortLabel: '渡口',
      symbol: '渡',
      tag: '[渡]',
      icon: Icons.directions_boat_outlined,
      tone: GpsMarkerTone.indigo,
      priority: 95,
      quickStamp: true,
      facility: GpsFacility.ferry,
      predicate: (room, _, _, _, _) =>
          room.facilities.contains(GpsFacility.ferry),
    ),
    GpsMarkerDef(
      id: 'portal',
      category: GpsMarkerCategory.transport,
      label: '跨区通道',
      shortLabel: '跨区',
      symbol: '跨',
      tag: '[跨]',
      icon: Icons.signpost_outlined,
      tone: GpsMarkerTone.jade,
      priority: 72,
      predicate: (room, _, _, crossIds, _) => crossIds.contains(room.id),
    ),
    GpsMarkerDef(
      id: 'stairs',
      category: GpsMarkerCategory.transport,
      label: '上下楼层',
      shortLabel: '楼层',
      symbol: '层',
      tag: '[层]',
      icon: Icons.stairs_outlined,
      tone: GpsMarkerTone.ink,
      priority: 30,
      defaultEnabled: false,
      predicate: (room, _, _, _, _) =>
          room.floor != 0 ||
          (room.exits?.any(
                (e) => const {'up', 'down', 'u', 'd'}.contains(e.toLowerCase()),
              ) ??
              false),
    ),

    // ── 二、人物与势力 (4) ──
    GpsMarkerDef(
      id: 'shop',
      category: GpsMarkerCategory.people,
      label: '商铺货商',
      shortLabel: '商铺',
      symbol: '店',
      tag: '[店]',
      icon: Icons.storefront_outlined,
      tone: GpsMarkerTone.gold,
      priority: 92,
      quickStamp: true,
      facility: GpsFacility.shop,
      predicate: (room, _, _, _, _) =>
          room.facilities.contains(GpsFacility.shop),
    ),
    GpsMarkerDef(
      id: 'sect',
      category: GpsMarkerCategory.people,
      label: '门派师尊',
      shortLabel: '门派',
      symbol: '派',
      tag: '[派]',
      icon: Icons.flag_outlined,
      tone: GpsMarkerTone.jade,
      priority: 94,
      quickStamp: true,
      facility: GpsFacility.sect,
      predicate: (room, _, _, _, _) =>
          room.facilities.contains(GpsFacility.sect),
    ),
    GpsMarkerDef(
      id: 'npc',
      category: GpsMarkerCategory.people,
      label: '重要NPC',
      shortLabel: 'NPC',
      symbol: '人',
      tag: '[人]',
      icon: Icons.person_outline,
      tone: GpsMarkerTone.ink,
      priority: 35,
      defaultEnabled: false,
      predicate: (room, _, _, _, _) => room.people.isNotEmpty,
    ),
    GpsMarkerDef(
      id: 'service',
      category: GpsMarkerCategory.people,
      label: '客栈钱庄',
      shortLabel: '客栈',
      symbol: '栈',
      tag: '[栈]',
      icon: Icons.account_balance_outlined,
      tone: GpsMarkerTone.amber,
      priority: 52,
      defaultEnabled: false,
      predicate: (room, _, _, _, _) => _serviceRe.hasMatch(room.name),
    ),

    // ── 三、资源与物品 (4) ──
    GpsMarkerDef(
      id: 'herb',
      category: GpsMarkerCategory.resource,
      label: '草药采集',
      shortLabel: '草药',
      symbol: '草',
      tag: '[草]',
      icon: Icons.eco_outlined,
      tone: GpsMarkerTone.jade,
      priority: 80,
      quickStamp: true,
      predicate: (room, _, _, _, _) => _textMatches(room, _herbRe),
    ),
    GpsMarkerDef(
      id: 'ore',
      category: GpsMarkerCategory.resource,
      label: '矿石资源',
      shortLabel: '矿石',
      symbol: '矿',
      tag: '[矿]',
      icon: Icons.diamond_outlined,
      tone: GpsMarkerTone.indigo,
      priority: 79,
      quickStamp: true,
      predicate: (room, _, _, _, _) => _textMatches(room, _oreRe),
    ),
    GpsMarkerDef(
      id: 'item',
      category: GpsMarkerCategory.resource,
      label: '地面物品',
      shortLabel: '物品',
      symbol: '物',
      tag: '[物]',
      icon: Icons.inventory_2_outlined,
      tone: GpsMarkerTone.purple,
      priority: 44,
      defaultEnabled: false,
      predicate: (room, _, _, _, _) => room.items.isNotEmpty,
    ),
    GpsMarkerDef(
      id: 'gather',
      category: GpsMarkerCategory.resource,
      label: '通用采集点',
      shortLabel: '采集',
      symbol: '采',
      tag: '[采]',
      icon: Icons.hardware_outlined,
      tone: GpsMarkerTone.jade,
      priority: 65,
      predicate: (room, _, _, _, _) => _textMatches(room, _gatherRe),
    ),

    // ── 四、任务与机关 (4) ──
    GpsMarkerDef(
      id: 'task',
      category: GpsMarkerCategory.task,
      label: '特殊任务',
      shortLabel: '任务',
      symbol: '任',
      tag: '[任]',
      icon: Icons.description_outlined,
      tone: GpsMarkerTone.gold,
      priority: 88,
      quickStamp: true,
      predicate: (room, _, taskIds, _, _) =>
          taskIds.contains(room.id) || room.researchRefs.isNotEmpty,
    ),
    GpsMarkerDef(
      id: 'clue',
      category: GpsMarkerCategory.task,
      label: '交互线索',
      shortLabel: '线索',
      symbol: '索',
      tag: '[索]',
      icon: Icons.search,
      tone: GpsMarkerTone.indigo,
      priority: 70,
      predicate: (room, _, _, _, _) => room.interactions.isNotEmpty,
    ),
    GpsMarkerDef(
      id: 'mechanism',
      category: GpsMarkerCategory.task,
      label: '机关条件',
      shortLabel: '机关',
      symbol: '机',
      tag: '[机]',
      icon: Icons.lock_outline,
      tone: GpsMarkerTone.amber,
      priority: 86,
      quickStamp: true,
      predicate: (room, _, _, _, mechIds) => mechIds.contains(room.id),
    ),
    GpsMarkerDef(
      id: 'hazard',
      category: GpsMarkerCategory.task,
      label: '险境警示',
      shortLabel: '险境',
      symbol: '险',
      tag: '[险]',
      icon: Icons.local_fire_department_outlined,
      tone: GpsMarkerTone.vermilion,
      priority: 90,
      quickStamp: true,
      predicate: (room, _, _, _, _) =>
          (room.hazard != null && room.hazard!.detail.isNotEmpty) ||
          room.interactions.any((i) => i.status == 'disabled'),
    ),

    // ── 五、江湖要地 · 扩展专项 (4) ──
    GpsMarkerDef(
      id: 'boss',
      category: GpsMarkerCategory.special,
      label: 'BOSS首领',
      shortLabel: '首领',
      symbol: '首',
      tag: '[首]',
      icon: Icons.shield_outlined,
      tone: GpsMarkerTone.vermilion,
      priority: 84,
      quickStamp: true,
      predicate: (room, _, _, _, _) => _textMatches(room, _bossRe),
    ),
    GpsMarkerDef(
      id: 'dungeon',
      category: GpsMarkerCategory.special,
      label: '秘境副本',
      shortLabel: '秘境',
      symbol: '秘',
      tag: '[秘]',
      icon: Icons.temple_buddhist_outlined,
      tone: GpsMarkerTone.purple,
      priority: 82,
      quickStamp: true,
      predicate: (room, _, _, _, _) => _textMatches(room, _dungeonRe),
    ),
    GpsMarkerDef(
      id: 'training',
      category: GpsMarkerCategory.special,
      label: '打坐练功',
      shortLabel: '练功',
      symbol: '功',
      tag: '[功]',
      icon: Icons.self_improvement_outlined,
      tone: GpsMarkerTone.jade,
      priority: 74,
      quickStamp: true,
      predicate: (room, _, _, _, _) => _textMatches(room, _trainingRe),
    ),
    GpsMarkerDef(
      id: 'courier',
      category: GpsMarkerCategory.special,
      label: '信使驿报',
      shortLabel: '信使',
      symbol: '信',
      tag: '[信]',
      icon: Icons.mail_outline,
      tone: GpsMarkerTone.gold,
      priority: 73,
      quickStamp: true,
      predicate: (room, _, _, _, _) => _textMatches(room, _courierRe),
    ),
  ]);

  static Set<String> defaultEnabledIds() => {
    for (final m in builtin)
      if (m.defaultEnabled) m.id,
  };

  /// 预计算整张图谱的索引集合，避免绘制每帧重复遍历所有边与任务。
  static GpsAtlasMarkerIndex buildIndex(
    GpsAtlas atlas, {
    List<GpsMarkerDef> customMarkers = const [],
  }) {
    final taskRoomIds = <String>{};
    for (final task in atlas.tasks) {
      for (final c in task.candidates) {
        taskRoomIds.add(c.$1);
      }
    }
    final crossAreaRoomIds = <String>{};
    final mechanismRoomIds = <String>{};
    final crossAreaTargets = <String, Set<String>>{};
    for (final edge in atlas.edges.values) {
      if (edge.status == 'disabled') continue;
      final from = atlas.rooms[edge.from];
      final to = atlas.rooms[edge.to];
      if (from == null || to == null) continue;
      if (from.area != to.area && to.area.isNotEmpty) {
        crossAreaRoomIds.add(edge.from);
        (crossAreaTargets[edge.from] ??= {}).add(to.area);
      }
      if (edge.requiresManualConfirmation) {
        mechanismRoomIds.add(edge.from);
      }
    }
    final allDefs = [...builtin, ...customMarkers];
    final byRoom = <String, List<GpsMarkerDef>>{};
    for (final room in atlas.rooms.values) {
      final matched = <GpsMarkerDef>[
        for (final def in allDefs)
          if (def.matches(
            room,
            atlas,
            taskRoomIds: taskRoomIds,
            crossAreaRoomIds: crossAreaRoomIds,
            mechanismRoomIds: mechanismRoomIds,
          ))
            def,
      ]..sort((a, b) => b.priority.compareTo(a.priority));
      if (matched.isNotEmpty) {
        byRoom[room.id] = List.unmodifiable(matched);
      }
    }
    return GpsAtlasMarkerIndex(
      allDefs: List.unmodifiable(allDefs),
      byRoom: byRoom,
      taskRoomIds: taskRoomIds,
      crossAreaRoomIds: crossAreaRoomIds,
      crossAreaTargets: crossAreaTargets,
      mechanismRoomIds: mechanismRoomIds,
    );
  }
}

class GpsAtlasMarkerIndex {
  const GpsAtlasMarkerIndex({
    required this.allDefs,
    required this.byRoom,
    required this.taskRoomIds,
    required this.crossAreaRoomIds,
    required this.crossAreaTargets,
    required this.mechanismRoomIds,
  });

  final List<GpsMarkerDef> allDefs;
  final Map<String, List<GpsMarkerDef>> byRoom;
  final Set<String> taskRoomIds;
  final Set<String> crossAreaRoomIds;
  final Map<String, Set<String>> crossAreaTargets;
  final Set<String> mechanismRoomIds;

  List<GpsMarkerDef> markersOf(String roomId) =>
      byRoom[roomId] ?? const <GpsMarkerDef>[];

  int countInArea(GpsAtlas atlas, String area, String markerId) {
    var count = 0;
    for (final room in atlas.rooms.values) {
      if (area.isNotEmpty && room.area != area) continue;
      final list = byRoom[room.id];
      if (list != null && list.any((m) => m.id == markerId)) count++;
    }
    return count;
  }
}

/// 向后兼容 jiumeng-map/1 的轻量备注标签工具（如 `[草]`、`[矿]`、`[首]`）。
abstract final class GpsQuickTagHelper {
  static bool hasTag(String note, String tag) {
    if (note.isEmpty || tag.isEmpty) return false;
    final bare = tag.replaceAll(RegExp(r'^\[|\]$'), '');
    return note.contains(tag) || note.contains('#$bare');
  }

  static String toggleTag(String note, GpsMarkerDef def) {
    final trimmed = note.trim();
    final bare = def.tag.replaceAll(RegExp(r'^\[|\]$'), '');
    if (hasTag(trimmed, def.tag)) {
      return trimmed
          .replaceAll(def.tag, '')
          .replaceAll('#$bare', '')
          .replaceAll(RegExp(r'\s{2,}'), ' ')
          .trim();
    }
    return trimmed.isEmpty ? def.tag : '$trimmed ${def.tag}';
  }
}

/// 节点/侧栏双主题印记徽章：
/// - 设施基础印记（驿/渡/店/派）保留清晰汉字篆印，确保识别速度与既有语义一致；
/// - 扩展专项标记采用简约古风线描图标 + 方印/圆印框。
class GpsMarkerBadge extends StatelessWidget {
  const GpsMarkerBadge({
    super.key,
    required this.def,
    required this.palette,
    this.size = 15,
    this.preferIcon = false,
  });

  final GpsMarkerDef def;
  final GpsMapPalette palette;
  final double size;
  final bool preferIcon;

  @override
  Widget build(BuildContext context) {
    final color = def.colorFor(palette);
    final useTextSeal = !preferIcon && def.facility != null;
    final filled =
        useTextSeal &&
        (def.facility == GpsFacility.station ||
            def.facility == GpsFacility.ferry ||
            def.facility == GpsFacility.sect);
    final bg = filled
        ? color
        : palette.dark
        ? Color.alphaBlend(color.withValues(alpha: .18), palette.surface)
        : Color.alphaBlend(color.withValues(alpha: .10), palette.surface);
    final fg = filled
        ? (palette.dark ? const Color(0xff0f1c1e) : const Color(0xfffaf6ec))
        : color;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(palette.isSongWoodblock ? 2.5 : 4),
        border: Border.all(
          color: color.withValues(alpha: filled ? 1.0 : .78),
          width: 0.85,
        ),
      ),
      child: useTextSeal
          ? FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                def.symbol,
                style: TextStyle(
                  fontSize: size * 0.72,
                  height: 1.0,
                  fontWeight: FontWeight.w700,
                  color: fg,
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
            )
          : Icon(def.icon, size: size * 0.72, color: fg),
    );
  }
}

/// 方案三「宋刻线装」古籍中缝装订线脊 / 方案四「青绿金线」细金竖分线。
class GpsSidebarDivider extends StatelessWidget {
  const GpsSidebarDivider({super.key, required this.palette});

  final GpsMapPalette palette;

  @override
  Widget build(BuildContext context) {
    if (palette.isCeladonGold) {
      return Container(
        width: 1,
        color: palette.frameOuter.withValues(alpha: .42),
      );
    }
    return SizedBox(
      width: 14,
      child: CustomPaint(painter: _SongSpineDividerPainter(palette)),
    );
  }
}

class _SongSpineDividerPainter extends CustomPainter {
  const _SongSpineDividerPainter(this.p);

  final GpsMapPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    final border = Paint()
      ..color = p.vermilion.withValues(alpha: .65)
      ..strokeWidth = 1.0;
    canvas.drawLine(const Offset(2, 0), Offset(2, size.height), border);
    canvas.drawLine(
      Offset(size.width - 2, 0),
      Offset(size.width - 2, size.height),
      border,
    );
    final cord = Paint()
      ..color = p.vermilion.withValues(alpha: .72)
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    for (final ratio in const [0.14, 0.38, 0.62, 0.86]) {
      final y = size.height * ratio;
      canvas.drawLine(Offset(1, y), Offset(size.width - 1, y), cord);
    }
  }

  @override
  bool shouldRepaint(covariant _SongSpineDividerPainter old) =>
      old.p.dark != p.dark;
}
