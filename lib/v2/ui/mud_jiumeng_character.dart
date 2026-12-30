/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudUiSettings 与工作区色板。
 * [OUTPUT]: 旧梦工作台的紧凑人物卡（2×3属性格）、GPS 匾额题头、可折展场景摘要与江湖见闻正文流。
 * [POS]: 旧梦原生工作台的左卷身份与中卷核心阅读投影。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _NativeCharacterCard extends StatelessWidget {
  const _NativeCharacterCard({
    required this.attributes,
    required this.profile,
    required this.palette,
    this.inCombat = false,
    this.onOpenAttributes,
    this.onCommand,
  });

  final Map<String, String> attributes;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final bool inCombat;
  final VoidCallback? onOpenAttributes;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final workbench = profile?.workbench ?? const MudWorkbenchDefinition();
    final statusPanel = profile?.panelById(workbench.statusPanelId);
    final name =
        attributes[workbench.playerNameKey] ??
        attributes['姓名'] ??
        _workbenchLabel(profile, 'characterNameEmpty', '行者');
    final level =
        attributes[workbench.playerLevelKey] ??
        attributes['等级'] ??
        _workbenchLabel(profile, 'characterLevelEmpty', '等待等级');
    final sect = attributes['sect'] ?? attributes['门派'] ?? '';
    final cells = _buildStatCells(attributes, statusPanel, palette);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(
          color: inCombat ? palette.danger : palette.line,
          width: inCombat ? 1.3 : 1,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                InkWell(
                  onTap: onOpenAttributes,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: palette.sunken,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: inCombat ? palette.danger : palette.gold,
                        width: 1.4,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.person, size: 19, color: palette.accent),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: onOpenAttributes,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (inCombat) ...[
                              const SizedBox(width: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.accentSoft,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                                child: Text(
                                  '战',
                                  style: TextStyle(
                                    color: palette.danger,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          sect.isEmpty ? '等级 $level' : '等级 $level · $sect',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (onOpenAttributes != null)
                  IconButton(
                    tooltip: '打开人物属性详录',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onOpenAttributes,
                    icon: Icon(
                      Icons.menu_book_outlined,
                      size: 15,
                      color: palette.gold,
                    ),
                  ),
                IconButton(
                  tooltip: '刷新人物属性',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 26,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: () => onCommand?.call('score'),
                  icon: Icon(Icons.tune, size: 15, color: palette.muted),
                ),
              ],
            ),
            const SizedBox(height: 7),
            if (cells.isEmpty)
              Text(
                _workbenchLabel(profile, 'characterEmpty', '等待数据'),
                style: TextStyle(color: palette.muted, fontSize: 11),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 5,
                  childAspectRatio: 3.15,
                ),
                itemCount: cells.length.clamp(0, 6),
                itemBuilder: (context, index) =>
                    _CompactStatCell(data: cells[index], palette: palette),
              ),
          ],
        ),
      ),
    );
  }
}

class _MobileCompactStatusStrip extends StatelessWidget {
  const _MobileCompactStatusStrip({
    required this.attributes,
    required this.profile,
    required this.palette,
    required this.inCombat,
    required this.onTap,
    this.onOpenSessions,
  });

  final Map<String, String> attributes;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final bool inCombat;
  final VoidCallback onTap;
  final VoidCallback? onOpenSessions;

  @override
  Widget build(BuildContext context) {
    final wb = profile?.workbench ?? const MudWorkbenchDefinition();
    final name = attributes[wb.playerNameKey] ?? attributes['姓名'] ?? '行者';
    final level = attributes[wb.playerLevelKey] ?? attributes['等级'] ?? '';
    final statusPanel = profile?.panelById(wb.statusPanelId);
    final cells = _buildStatCells(
      attributes,
      statusPanel,
      palette,
      compactValue: true,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: inCombat ? palette.danger : palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          // 左侧圆形头像（带左下角 + 多账号角标）+ 姓名/等级
          InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: palette.sunken,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: inCombat ? palette.danger : palette.gold,
                          width: 1.3,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.person,
                        size: 19,
                        color: palette.accent,
                      ),
                    ),
                    if (onOpenSessions != null)
                      Positioned(
                        left: -2,
                        bottom: -2,
                        child: InkWell(
                          onTap: onOpenSessions,
                          child: Container(
                            width: 15,
                            height: 15,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: palette.panel,
                              shape: BoxShape.circle,
                              border: Border.all(color: palette.lineStrong),
                            ),
                            child: Icon(
                              Icons.add,
                              size: 10,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 52,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (level.isNotEmpty)
                        Text(
                          '等级 $level',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: palette.muted, fontSize: 9.5),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: InkWell(
              onTap: onTap,
              child: cells.isEmpty
                  ? Text(
                      inCombat ? '战斗中 · 等待属性数据' : '等待属性数据（点击查看人物）',
                      style: TextStyle(color: palette.muted, fontSize: 11),
                    )
                  : GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 3,
                            crossAxisSpacing: 4,
                            mainAxisExtent: 26,
                          ),
                      itemCount: cells.length.clamp(0, 6),
                      itemBuilder: (context, index) => _CompactStatCell(
                        data: cells[index],
                        palette: palette,
                        tiny: true,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NativeVitalData {
  const _NativeVitalData(this.label, this.value, this.ratio, this.color);

  final String label;
  final String value;
  final double? ratio;
  final Color color;
}

List<_NativeVitalData> _buildStatCells(
  Map<String, String> attributes,
  MudPanelDefinition? statusPanel,
  MudChromePalette palette, {
  bool compactValue = false,
}) {
  final result = <_NativeVitalData>[];
  final usedKeys = <String>{};
  final fields = statusPanel?.fields ?? const <MudPanelField>[];
  for (final field in fields) {
    if (!field.visible) continue;
    if (field.key.endsWith('Max')) continue;
    final val = attributes[field.key];
    final maxKey =
        field.maxKey ??
        (attributes.containsKey('${field.key}Max') ? '${field.key}Max' : null);
    final maxVal = maxKey == null ? null : attributes[maxKey];
    if (val == null && maxVal == null && attributes.isNotEmpty) continue;
    usedKeys.add(field.key);
    final display = val == null
        ? '等待数据'
        : (compactValue
              ? val.split('/').first.trim()
              : (maxVal != null && !val.contains('/') ? '$val/$maxVal' : val));
    final ratio = _parseStatRatio(val, maxVal);
    result.add(
      _NativeVitalData(
        field.label,
        display,
        ratio,
        _vitalColorFor(field.label, field.color, palette),
      ),
    );
  }
  if (result.isEmpty && attributes.isNotEmpty) {
    for (final entry in attributes.entries) {
      if (entry.key == 'name' ||
          entry.key == 'level' ||
          entry.key == 'title' ||
          entry.key.endsWith('Max')) {
        continue;
      }
      if (usedKeys.contains(entry.key)) continue;
      final maxVal = attributes['${entry.key}Max'];
      final display = maxVal != null && !entry.value.contains('/')
          ? '${entry.value}/$maxVal'
          : entry.value;
      result.add(
        _NativeVitalData(
          entry.key,
          display,
          _parseStatRatio(entry.value, maxVal),
          _vitalColorFor(entry.key, null, palette),
        ),
      );
      if (result.length >= 6) break;
    }
  }
  return result;
}

double? _parseStatRatio(String? value, String? max) {
  if (value == null || value.trim().isEmpty) return null;
  final slash = RegExp(r'([\d.,]+[万亿kKmM]?)\s*[/／]\s*([\d.,]+[万亿kKmM]?)')
      .firstMatch(value);
  final curStr = slash?.group(1) ?? value;
  final maxStr = slash?.group(2) ?? max;
  if (maxStr == null || maxStr.trim().isEmpty) return null;
  final cur = _parseScaledNumber(curStr);
  final maximum = _parseScaledNumber(maxStr);
  if (cur == null || maximum == null || maximum <= 0) return null;
  return (cur / maximum).clamp(0.0, 1.0);
}

double? _parseScaledNumber(String raw) {
  final text = raw.replaceAll(',', '').trim();
  if (text.isEmpty) return null;
  var multiplier = 1.0;
  var numPart = text;
  if (text.endsWith('亿')) {
    multiplier = 1e8;
    numPart = text.substring(0, text.length - 1);
  } else if (text.endsWith('万')) {
    multiplier = 1e4;
    numPart = text.substring(0, text.length - 1);
  } else if (text.endsWith('k') || text.endsWith('K')) {
    multiplier = 1e3;
    numPart = text.substring(0, text.length - 1);
  } else if (text.endsWith('m') || text.endsWith('M')) {
    multiplier = 1e6;
    numPart = text.substring(0, text.length - 1);
  }
  final parsed = double.tryParse(numPart.trim());
  return parsed == null ? null : parsed * multiplier;
}

Color _vitalColorFor(String label, String? explicit, MudChromePalette palette) {
  if (explicit != null && explicit.trim().isNotEmpty) {
    return _nativeFieldColor(explicit, palette);
  }
  if (label.contains('气血') || label.toLowerCase() == 'hp') return palette.hpBar;
  if (label.contains('内力') ||
      label.contains('法力') ||
      label.toLowerCase() == 'mp') {
    return palette.mpBar;
  }
  if (label.contains('精神')) return palette.spiritBar;
  if (label.contains('精力')) return palette.energyBar;
  if (label.contains('修为') || label.contains('道行') || label.contains('经验')) {
    return palette.gold;
  }
  return palette.secondary;
}

class _CompactStatCell extends StatelessWidget {
  const _CompactStatCell({
    required this.data,
    required this.palette,
    this.tiny = false,
  });

  final _NativeVitalData data;
  final MudChromePalette palette;
  final bool tiny;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(5, tiny ? 2 : 3, 5, tiny ? 2 : 3),
      decoration: BoxDecoration(
        color: palette.sunken,
        border: Border.all(color: palette.line.withValues(alpha: 0.85)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Text(
                data.label,
                style: TextStyle(color: palette.muted, fontSize: tiny ? 9 : 10),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  data.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: palette.ink,
                    fontFamilyFallback: MudChromePalette.monoFallback,
                    fontSize: tiny ? 9 : 10,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (data.ratio != null) ...[
            SizedBox(height: tiny ? 2 : 3),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: tiny ? 3.5 : 4.5,
                value: data.ratio,
                backgroundColor: palette.line.withValues(alpha: 0.45),
                valueColor: AlwaysStoppedAnimation<Color>(data.color),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NativeGpsHeader extends StatelessWidget {
  const _NativeGpsHeader({
    required this.room,
    required this.profile,
    required this.palette,
    required this.gps,
    this.compact = false,
    this.onCommand,
    this.onOpenMap,
    this.onGpsStop,
  });

  final MudRoomSnapshot? room;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final MudGpsState gps;
  final bool compact;
  final ValueChanged<String>? onCommand;
  final VoidCallback? onOpenMap;
  final VoidCallback? onGpsStop;

  @override
  Widget build(BuildContext context) {
    final roomTitle = room?.name.isNotEmpty == true
        ? room!.name
        : _workbenchLabel(profile, 'roomEmpty', '等待场景');
    return Container(
      height: compact ? 36 : 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Tooltip(
            message: '打开舆图与 GPS 导航',
            child: InkWell(
              onTap: onOpenMap,
              borderRadius: BorderRadius.circular(3),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _workbenchLabel(profile, 'gpsTitle', 'GPS'),
                      style: TextStyle(
                        color: palette.gold,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: gps.navigating
                              ? palette.accentSoft
                              : palette.sunken,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: Text(
                          gps.statusText,
                          style: TextStyle(
                            color: gps.navigating
                                ? palette.accent
                                : palette.muted,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => onCommand?.call(
                profile?.workbench.command('look', 'look') ?? 'look',
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!compact) _plaqueOrnament(palette.gold, left: true),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        roomTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.gold,
                          fontFamilyFallback: MudChromePalette.serifFallback,
                          fontSize: compact ? 14 : 17,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.6,
                        ),
                      ),
                    ),
                  ),
                  if (!compact) _plaqueOrnament(palette.gold, left: false),
                ],
              ),
            ),
          ),
          if (gps.navigating && onGpsStop != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: OutlinedButton(
                onPressed: onGpsStop,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.danger,
                  side: BorderSide(color: palette.danger),
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                ),
                child: const Text('停止导航', style: TextStyle(fontSize: 11)),
              ),
            ),
          if (!compact)
            OutlinedButton(
              onPressed: () => onCommand?.call(
                profile?.workbench.command('look', 'look') ?? 'look',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.ink,
                backgroundColor: palette.sunken,
                side: BorderSide(color: palette.lineStrong),
                minimumSize: const Size(44, 26),
                padding: const EdgeInsets.symmetric(horizontal: 9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              child: Text(
                _workbenchLabel(profile, 'lookLabel', '观察'),
                style: const TextStyle(fontSize: 11.5),
              ),
            )
          else if (!gps.navigating)
            const SizedBox(width: 36),
        ],
      ),
    );
  }

  Widget _plaqueOrnament(Color color, {required bool left}) {
    return Container(
      width: 22,
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: left
              ? [Colors.transparent, color.withValues(alpha: 0.65)]
              : [color.withValues(alpha: 0.65), Colors.transparent],
        ),
      ),
    );
  }
}

class _NativeRoomSummary extends StatefulWidget {
  const _NativeRoomSummary({
    required this.room,
    required this.profile,
    required this.palette,
    this.onCommand,
  });

  final MudRoomSnapshot? room;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  State<_NativeRoomSummary> createState() => _NativeRoomSummaryState();
}

class _NativeRoomSummaryState extends State<_NativeRoomSummary> {
  bool _expanded = false;
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final room = widget.room;
    final description = room?.description.trim() ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
      decoration: BoxDecoration(
        color: palette.terminalHeader.withValues(alpha: 0.72),
        border: Border(bottom: BorderSide(color: palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '场景',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (room != null && room.exits.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final exit in room.exits.take(8))
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: InkWell(
                              onTap: () => widget.onCommand?.call(exit),
                              child: Text(
                                exit,
                                style: TextStyle(
                                  color: palette.secondary,
                                  fontSize: 10.5,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              InkWell(
                onTap: () => setState(() {
                  _hidden = false;
                  _expanded = !_expanded;
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Text(
                    _expanded ? '收起' : '展开',
                    style: TextStyle(color: palette.muted, fontSize: 11),
                  ),
                ),
              ),
              InkWell(
                onTap: () => setState(() => _hidden = !_hidden),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Text(
                    _hidden ? '显示' : '隐藏',
                    style: TextStyle(color: palette.muted, fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
          if (!_hidden) ...[
            const SizedBox(height: 3),
            Text(
              description.isEmpty
                  ? _workbenchLabel(
                      widget.profile,
                      'roomDescriptionEmpty',
                      '等待区服返回当前场景。',
                    )
                  : description,
              maxLines: _expanded ? 12 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.ink, fontSize: 12, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}

class _NativeStory extends StatefulWidget {
  const _NativeStory({
    required this.snapshot,
    required this.profile,
    required this.palette,
    required this.settings,
    this.embedded = false,
    this.compact = false,
    this.onClear,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final MudUiSettings settings;
  final bool embedded;
  final bool compact;
  final VoidCallback? onClear;

  @override
  State<_NativeStory> createState() => _NativeStoryState();
}

class _NativeStoryState extends State<_NativeStory> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  bool _follow = true;
  bool _showSearch = false;
  String _searchQuery = '';
  String _filter = 'all'; // all / combat / chat / system

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _jumpToLatest() {
    setState(() => _follow = true);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  bool _matchesFilter(String text) {
    if (_filter == 'all') return true;
    if (_filter == 'combat') {
      return RegExp(r'(击中|伤害|气血|招式|战斗|攻击|杀)').hasMatch(text);
    }
    if (_filter == 'chat') {
      return RegExp(r'^\[.+\]|说[:：]|传音').hasMatch(text);
    }
    if (_filter == 'system') {
      return RegExp(r'(系统|提示|连接|运行|已发送|插件|触发)').hasMatch(text);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final settings = widget.settings;
    final allLines = widget.snapshot.displayTerminalLines;
    final filtered = [
      for (final line in allLines)
        if (_matchesFilter(line.text) &&
            (_searchQuery.isEmpty ||
                line.text.toLowerCase().contains(_searchQuery.toLowerCase())))
          line,
    ];

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 江湖见闻子栏（过滤、搜索、复制、清屏、跟随状态）
        Container(
          height: widget.compact ? 26 : 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: widget.embedded ? Colors.transparent : palette.panelHeader,
            border: Border(
              bottom: BorderSide(color: palette.line.withValues(alpha: 0.65)),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.menu_book_outlined, size: 13, color: palette.gold),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  _workbenchLabel(widget.profile, 'storyTitle', '江湖见闻'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!widget.compact) ...[
                const SizedBox(width: 8),
                for (final item in const [
                  ('all', '全部'),
                  ('combat', '战斗'),
                  ('chat', '聊天'),
                  ('system', '系统'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InkWell(
                      onTap: () => setState(() => _filter = item.$1),
                      borderRadius: BorderRadius.circular(2),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: _filter == item.$1
                              ? palette.accentSoft
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: Text(
                          item.$2,
                          style: TextStyle(
                            color: _filter == item.$1
                                ? palette.accent
                                : palette.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              const Spacer(),
              Text(
                widget.compact
                    ? (_follow ? '跟随' : '暂停')
                    : (_follow ? '正在接收消息' : '已暂停跟随'),
                style: TextStyle(
                  color: _follow ? palette.secondary : palette.warning,
                  fontSize: 10,
                ),
              ),
              const SizedBox(width: 4),
              Tooltip(
                message: '搜索正文',
                child: InkWell(
                  onTap: () => setState(() {
                    _showSearch = !_showSearch;
                    if (!_showSearch) {
                      _searchQuery = '';
                      _searchController.clear();
                    }
                  }),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.search,
                      size: 14,
                      color: _showSearch ? palette.accent : palette.muted,
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: '复制全部正文',
                child: InkWell(
                  onTap: () {
                    final text = filtered.map((l) => l.text).join('\n');
                    if (text.isEmpty) return;
                    Clipboard.setData(ClipboardData(text: text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('已复制当前江湖见闻'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.copy_outlined,
                      size: 13.5,
                      color: palette.muted,
                    ),
                  ),
                ),
              ),
              if (widget.onClear != null)
                Tooltip(
                  message: '清空当前视图',
                  child: InkWell(
                    onTap: widget.onClear,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.cleaning_services_outlined,
                        size: 13.5,
                        color: palette.muted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_showSearch)
          Container(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            decoration: BoxDecoration(
              color: palette.panelHeader,
              border: Border(bottom: BorderSide(color: palette.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 28,
                    child: TextField(
                      controller: _searchController,
                      onChanged: (v) => setState(() => _searchQuery = v),
                      style: TextStyle(color: palette.ink, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: '搜索见闻关键词...',
                        hintStyle: TextStyle(
                          color: palette.muted,
                          fontSize: 11,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        filled: true,
                        fillColor: palette.terminal,
                        border: OutlineInputBorder(
                          borderSide: BorderSide(color: palette.line),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${filtered.length} 条',
                  style: TextStyle(color: palette.muted, fontSize: 11),
                ),
              ],
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              if (filtered.isEmpty)
                _NativeEmptyText(
                  text: allLines.isEmpty
                      ? _workbenchLabel(widget.profile, 'storyEmpty', '当前没有输出')
                      : '没有符合筛选条件的消息',
                )
              else
                NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification.depth == 0 &&
                        _scrollController.hasClients) {
                      final atBottom = _scrollController.offset <= 6;
                      if (atBottom != _follow) {
                        setState(() => _follow = atBottom);
                      }
                    }
                    return false;
                  },
                  child: SelectionArea(
                    child: ListView.builder(
                      controller: _scrollController,
                      reverse: true,
                      padding: EdgeInsets.fromLTRB(
                        10,
                        widget.compact ? 6 : 8,
                        10,
                        widget.compact ? 6 : 10,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final line = filtered[filtered.length - index - 1];
                        final baseStyle = TextStyle(
                          color: palette.ink,
                          fontFamily: settings.fontFamily,
                          fontFamilyFallback: MudChromePalette.monoFallback,
                          fontSize: widget.compact
                              ? (settings.fontSize - 1).clamp(11.0, 18.0)
                              : settings.fontSize,
                          height: settings.lineHeight,
                        );
                        return RepaintBoundary(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text.rich(
                              MudAnsiSpanBuilder.build(
                                line,
                                baseStyle: baseStyle,
                                isDark: palette.isDark,
                                contrastBoost: settings.ansiContrastBoost,
                                searchQuery: _searchQuery,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              if (!_follow && filtered.isNotEmpty)
                Positioned(
                  right: 10,
                  bottom: 8,
                  child: FilledButton.icon(
                    onPressed: _jumpToLatest,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.accent,
                      foregroundColor: palette.toolbar,
                      minimumSize: const Size(0, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: const Icon(Icons.arrow_downward, size: 13),
                    label: const Text('回到最新', style: TextStyle(fontSize: 11)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    if (widget.embedded) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.terminal,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: content,
    );
  }
}
