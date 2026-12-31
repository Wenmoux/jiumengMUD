// [INPUT]: ChronicleTracker 统计聚合数据、侠客头像、当前角色门派与五套主题长卷样式。
// [OUTPUT]: 行迹仪表盘、斩敌与死亡匹配设置、战报文本复制和五套高清 PNG 长卷。
// [POS]: 设置页第 6 项独立视图组件；桌面端多栏卷轴排布，手机端紧凑单列纵滑。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert' show LineSplitter;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
// ignore: deprecated_member_use
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../preferences/chronicle_storage.dart';
import 'chronicle_tracker.dart';
import 'jianghu_ui.dart';

const _gold = Color(0xffd4b56e);
const _goldBright = Color(0xfff5dfa4);
const _jade = Color(0xff56b4a3);
const _cinnabar = Color(0xffc5493a);

class _ChronicleSettings extends StatefulWidget {
  const _ChronicleSettings(this.tracker);
  final ChronicleTracker tracker;

  @override
  State<_ChronicleSettings> createState() => _ChronicleSettingsState();
}

class _ChronicleSettingsState extends State<_ChronicleSettings> {
  final _form = GlobalKey<FormState>();
  late final _kills = TextEditingController(
    text: widget.tracker.killPatterns.join('\n'),
  );
  late final _deaths = TextEditingController(
    text: widget.tracker.deathPatterns.join('\n'),
  );

  @override
  void dispose() {
    _kills.dispose();
    _deaths.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    const lines = LineSplitter();
    await widget.tracker.updatePatterns(
      kills: lines.convert(_kills.text),
      deaths: lines.convert(_deaths.text),
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _clear() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空全部行迹统计？'),
        content: const Text('上线、时长、热力图、斩敌和死亡记录将全部清零，无法恢复。已保存的匹配规则会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _cinnabar),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await widget.tracker.resetAll();
    if (mounted) Navigator.pop(context);
  }

  Widget _editor(
    String label,
    String key,
    TextEditingController controller,
    List<String> defaults,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          TextButton.icon(
            onPressed: () => controller.text = defaults.join('\n'),
            icon: const Icon(Icons.restore, size: 16),
            label: const Text('恢复默认'),
          ),
        ],
      ),
      TextFormField(
        key: ValueKey(key),
        controller: controller,
        minLines: 2,
        maxLines: 4,
        autocorrect: false,
        enableSuggestions: false,
        validator: ChronicleTracker.patternError,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        style: const TextStyle(fontSize: 13, height: 1.45),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Jianghu.well(context),
          errorMaxLines: 3,
          border: const OutlineInputBorder(),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('行迹统计设置'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(
              '每行填写一条正则表达式。留空保存可恢复该项默认规则。',
              style: TextStyle(fontSize: 12, color: Jianghu.muted(context)),
            ),
            _editor(
              '斩敌击杀',
              'chronicle-kill-patterns',
              _kills,
              defaultChronicleKillPatterns,
            ),
            _editor(
              '死亡次数',
              'chronicle-death-patterns',
              _deaths,
              defaultChronicleDeathPatterns,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: _cinnabar),
                onPressed: _clear,
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('清空记录'),
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存规则')),
    ],
  );
}

class ChronicleStatsView extends StatefulWidget {
  const ChronicleStatsView({
    super.key,
    required this.tracker,
    required this.playerAvatar,
    required this.currentCharacterName,
    required this.currentSectName,
  });

  final ChronicleTracker tracker;
  final String playerAvatar;
  final String currentCharacterName;
  final String currentSectName;

  @override
  State<ChronicleStatsView> createState() => _ChronicleStatsViewState();
}

class _ChronicleStatsViewState extends State<ChronicleStatsView> {
  ChroniclePeriod _period = ChroniclePeriod.year;
  String? _characterFilter;
  bool _mergeCommandArgs = true;
  bool _hideMovement = true;
  ChronicleCommandSource _commandSource = ChronicleCommandSource.all;
  ChronicleHeatmapCell? _selectedDay;

  ChronicleSummary _buildSummary() => widget.tracker.summarize(
    period: _period,
    characterFilter: _characterFilter,
    mergeCommandArgs: _mergeCommandArgs,
    hideMovement: _hideMovement,
    commandSource: _commandSource,
  );

  void _copyReport(ChronicleSummary summary, {required bool detailed}) {
    final text = buildChronicleShareText(
      summary,
      detailed: detailed,
      redactPrivacy: false,
      characterNameOverride:
          _characterFilter ??
          (widget.currentCharacterName.trim().isNotEmpty
              ? widget.currentCharacterName
              : null),
    );
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(detailed ? '已复制详细版古风战报到剪贴板' : '已复制精简雅致战报到剪贴板')),
      );
  }

  Future<void> _openStatSettings() => showDialog<void>(
    context: context,
    builder: (_) => _ChronicleSettings(widget.tracker),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.tracker,
      builder: (context, _) {
        final summary = _buildSummary();
        final heroName = _characterFilter != null
            ? _characterFilter!
            : (widget.currentCharacterName.trim().isNotEmpty
                  ? widget.currentCharacterName.trim()
                  : summary.characterLabel);
        final year = DateTime.now().year;

        return LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 700;
            final inset = math.max(
              wide ? 24.0 : 12.0,
              (box.maxWidth - 1120) / 2,
            );
            final gold = Jianghu.gold(context);
            final dark = Theme.of(context).brightness == Brightness.dark;
            return SingleChildScrollView(
              key: const PageStorageKey('江湖行迹录'),
              padding: EdgeInsets.fromLTRB(inset, wide ? 18 : 12, inset, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _headerSection(
                    context,
                    summary,
                    wide: wide,
                    gold: gold,
                    dark: dark,
                  ),
                  const SizedBox(height: 14),
                  _heroBannerCard(
                    context,
                    summary,
                    heroName: heroName,
                    wide: wide,
                    gold: gold,
                    dark: dark,
                  ),
                  const SizedBox(height: 12),
                  _heatmapCard(
                    context,
                    summary,
                    year: year,
                    wide: wide,
                    gold: gold,
                    dark: dark,
                  ),
                  const SizedBox(height: 12),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Expanded(
                          child: _commandsCard(
                            context,
                            summary,
                            gold: gold,
                            dark: dark,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            spacing: 12,
                            children: [
                              _realmsCard(
                                context,
                                summary,
                                gold: gold,
                                dark: dark,
                              ),
                              _shichenCard(
                                context,
                                summary,
                                gold: gold,
                                dark: dark,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    _realmsCard(context, summary, gold: gold, dark: dark),
                    const SizedBox(height: 12),
                    _commandsCard(context, summary, gold: gold, dark: dark),
                    const SizedBox(height: 12),
                    _shichenCard(context, summary, gold: gold, dark: dark),
                  ],
                  const SizedBox(height: 12),
                  _cultivationAndAutomationCard(
                    context,
                    summary,
                    gold: gold,
                    dark: dark,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _headerSection(
    BuildContext context,
    ChronicleSummary summary, {
    required bool wide,
    required Color gold,
    required bool dark,
  }) {
    final controls = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: Jianghu.wellDecoration(context, radius: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final p in ChroniclePeriod.values)
                InkWell(
                  key: ValueKey('chronicle-period-${p.name}'),
                  borderRadius: BorderRadius.circular(5),
                  onTap: () => setState(() {
                    _period = p;
                    _selectedDay = null;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _period == p
                          ? gold.withValues(alpha: dark ? .24 : .18)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                      border: _period == p
                          ? Border.all(color: gold.withValues(alpha: .72))
                          : null,
                    ),
                    child: Text(
                      p.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: _period == p
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _period == p ? gold : Jianghu.muted(context),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (summary.allCharacters.length > 1)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: Jianghu.wellDecoration(context, radius: 6),
            child: DropdownButton<String?>(
              value: _characterFilter,
              underline: const SizedBox.shrink(),
              isDense: true,
              dropdownColor: Jianghu.elevated(context),
              style: TextStyle(fontSize: 12, color: Jianghu.ink(context)),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('全部角色'),
                ),
                for (final ch in summary.allCharacters)
                  DropdownMenuItem<String?>(value: ch, child: Text(ch)),
              ],
              onChanged: (v) => setState(() => _characterFilter = v),
            ),
          ),
        PopupMenuButton<bool>(
          key: const ValueKey('chronicle-copy-report'),
          tooltip: '复制古风战报文本',
          onSelected: (detailed) => _copyReport(summary, detailed: detailed),
          itemBuilder: (_) => const [
            PopupMenuItem(value: false, child: Text('复制战报 · 精简雅致版')),
            PopupMenuItem(value: true, child: Text('复制战报 · 详细数据版')),
          ],
          child: IgnorePointer(
            child: OutlinedButton.icon(
              onPressed: () {},
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                textStyle: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              icon: const Icon(Icons.content_copy, size: 15),
              label: const Text('复制战报'),
            ),
          ),
        ),
        FilledButton.icon(
          key: const ValueKey('chronicle-export-poster'),
          onPressed: () => showChroniclePosterDialog(
            context,
            summary: summary,
            avatarId: widget.playerAvatar,
            characterNameOverride:
                _characterFilter ??
                (widget.currentCharacterName.trim().isNotEmpty
                    ? widget.currentCharacterName
                    : null),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: dark ? _gold : Jianghu.cinnabar(context),
            foregroundColor: dark
                ? const Color(0xff181a18)
                : Theme.of(context).colorScheme.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            textStyle: Theme.of(context).textTheme.labelLarge
                ?.copyWith(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          icon: const Icon(Icons.photo_library_outlined, size: 15),
          label: const Text('导出长卷'),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 3,
              height: wide ? 22 : 18,
              decoration: BoxDecoration(
                color: gold,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Text(
              '江湖行迹录',
              style: TextStyle(
                fontSize: wide ? 24 : 20,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.8,
                color: dark ? gold : Jianghu.ink(context),
                fontFamilyFallback: Jianghu.serif,
              ),
            ),
            Expanded(child: Divider(color: gold.withValues(alpha: .28))),
            TextButton.icon(
              key: const ValueKey('chronicle-settings-btn'),
              onPressed: _openStatSettings,
              icon: const Icon(Icons.tune_outlined, size: 16),
              label: const Text('匹配设置'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: gold,
                padding: const EdgeInsets.symmetric(horizontal: 5),
              ),
            ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 13),
              child: Text(
                '录岁华流光，记剑影行踪',
                style: TextStyle(fontSize: 11.5, color: Jianghu.muted(context)),
              ),
            ),
            controls,
          ],
        ),
      ],
    );
  }

  Widget _heroBannerCard(
    BuildContext context,
    ChronicleSummary summary, {
    required String heroName,
    required bool wide,
    required Color gold,
    required bool dark,
  }) {
    final portraitSection = Row(
      mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
      spacing: 12,
      children: [
        Container(
          width: 56,
          height: 56,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [_goldBright, _jade]),
          ),
          child: ClipOval(child: _avatarWidget(widget.playerAvatar, 51)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Row(
                spacing: 8,
                children: [
                  Flexible(
                    child: Text(
                      widget.currentSectName.trim().isEmpty
                          ? heroName
                          : '$heroName · ${widget.currentSectName.trim()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        fontFamilyFallback: Jianghu.serif,
                        color: Jianghu.ink(context),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: _cinnabar,
                      borderRadius: BorderRadius.circular(3.5),
                      border: Border.all(
                        color: _goldBright.withValues(alpha: .8),
                        width: 0.8,
                      ),
                    ),
                    child: Text(
                      summary.badgeTitle,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                '「${summary.couplet}」',
                style: TextStyle(fontSize: 11.5, color: Jianghu.muted(context)),
              ),
            ],
          ),
        ),
      ],
    );

    final tiles = [
      _kpiTile(
        context,
        label: '入梦次数',
        value: '${summary.totalSessions}',
        unit: '次',
        sub: '连登 ${summary.maxStreakDays} 天',
        accent: gold,
        dark: dark,
      ),
      _kpiTile(
        context,
        label: '累计在线',
        value: summary.hours.toStringAsFixed(1),
        unit: '小时',
        sub: '约 ${summary.shichenCount.toStringAsFixed(0)} 时辰',
        accent: gold,
        dark: dark,
      ),
      _kpiTile(
        context,
        label: '斩敌击杀',
        value: _fmtInt(summary.totalKills),
        unit: '敌',
        sub: '单日最高 ${summary.maxDailyKills}',
        accent: _cinnabar,
        dark: dark,
        highlighted: true,
      ),
      _kpiTile(
        context,
        label: '死亡次数',
        value: _fmtInt(summary.totalDeaths),
        unit: '次',
        sub: '单日最高 ${summary.maxDailyDeaths}',
        accent: gold,
        dark: dark,
      ),
      _kpiTile(
        context,
        label: '发令总计',
        value: _fmtInt(summary.totalCommands),
        unit: '条',
        sub: '手书 ${summary.manualPercent}%',
        accent: gold,
        dark: dark,
      ),
      _kpiTile(
        context,
        label: '涉足江湖',
        value: _fmtInt(summary.uniqueRooms),
        unit: '处',
        sub: '交锋 ${summary.totalCombats} 场',
        accent: gold,
        dark: dark,
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: Jianghu.panelDecoration(
        context,
        radius: 9,
        borderColor: gold.withValues(alpha: dark ? .38 : .42),
      ),
      child: wide
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                portraitSection,
                Row(
                  spacing: 8,
                  children: [for (final tile in tiles) Expanded(child: tile)],
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                portraitSection,
                LayoutBuilder(
                  builder: (context, box) {
                    const gap = 8.0;
                    final w = (box.maxWidth - gap) / 2;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final tile in tiles)
                          SizedBox(width: w, child: tile),
                      ],
                    );
                  },
                ),
              ],
            ),
    );
  }

  Widget _kpiTile(
    BuildContext context, {
    required String label,
    required String value,
    required String unit,
    required String sub,
    required Color accent,
    required bool dark,
    bool highlighted = false,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
    decoration: BoxDecoration(
      color: highlighted
          ? _cinnabar.withValues(alpha: dark ? .18 : .08)
          : Jianghu.well(context).withValues(alpha: .88),
      borderRadius: BorderRadius.circular(7),
      border: Border.all(
        color: highlighted
            ? _cinnabar.withValues(alpha: .65)
            : Jianghu.line(context),
        width: highlighted ? 1.2 : 0.9,
      ),
    ),
    child: Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: 2,
          children: [
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: highlighted
                      ? (dark ? const Color(0xffff8f7d) : _cinnabar)
                      : accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              unit,
              style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
            ),
          ],
        ),
        const SizedBox(height: 1),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, color: Jianghu.muted(context)),
        ),
      ],
    ),
  );

  Widget _heatmapCard(
    BuildContext context,
    ChronicleSummary summary, {
    required int year,
    required bool wide,
    required Color gold,
    required bool dark,
  }) {
    final palette = _heatmapPalette(dark);
    final selected = _selectedDay;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: Jianghu.panelDecoration(
        context,
        radius: 9,
        borderColor: gold.withValues(alpha: dark ? .30 : .36),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '岁华热力图 · $year 年活跃印记',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: dark ? gold : Jianghu.ink(context),
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
              if (selected != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: .15),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: gold.withValues(alpha: .5)),
                  ),
                  child: Text(
                    '${selected.dateKey} · ${(selected.minutes / 60).toStringAsFixed(1)}h · 斩敌 ${selected.kills} · 死亡 ${selected.deaths}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: dark ? _goldBright : Jianghu.ink(context),
                    ),
                  ),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 3,
                  children: [
                    Text(
                      '少',
                      style: TextStyle(
                        fontSize: 10,
                        color: Jianghu.muted(context),
                      ),
                    ),
                    for (final c in palette)
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: c,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    Text(
                      '多',
                      style: TextStyle(
                        fontSize: 10,
                        color: Jianghu.muted(context),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          LayoutBuilder(
            builder: (context, box) {
              const cols = 52;
              const rows = 7;
              const gap = 3.0;
              final minPaintW = cols * (10.0 + gap);
              final paintW = math.max(box.maxWidth, minPaintW);
              final cellSize = ((paintW - (cols - 1) * gap) / cols).clamp(
                9.5,
                16.0,
              );
              final exactW = cols * cellSize + (cols - 1) * gap;
              final exactH = rows * cellSize + (rows - 1) * gap;
              final grid = GestureDetector(
                onTapUp: (details) {
                  final col = (details.localPosition.dx / (cellSize + gap))
                      .floor()
                      .clamp(0, cols - 1);
                  final row = (details.localPosition.dy / (cellSize + gap))
                      .floor()
                      .clamp(0, rows - 1);
                  final idx = col * 7 + row;
                  if (idx >= 0 && idx < summary.heatmapDays.length) {
                    setState(() => _selectedDay = summary.heatmapDays[idx]);
                  }
                },
                child: CustomPaint(
                  size: Size(exactW, exactH),
                  painter: _HeatmapPainter(
                    cells: summary.heatmapDays,
                    palette: palette,
                    cellSize: cellSize,
                    gap: gap,
                    selectedKey: selected?.dateKey,
                    highlightBorder: gold,
                  ),
                ),
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: !wide,
                child: grid,
              );
            },
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _summaryChip(context, '活跃 ${summary.activeDays} 天'),
              _summaryChip(context, '最长连登 ${summary.maxStreakDays} 天'),
              _summaryChip(
                context,
                '最勤 ${(summary.busiestDayMinutes / 60).toStringAsFixed(1)}h',
              ),
              if (summary.activeDays == 0)
                Text(
                  '初启行迹录，此后每一次入梦与出剑皆将镌刻于此',
                  style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryChip(BuildContext context, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: Jianghu.wellDecoration(context, radius: 5),
    child: Text(
      label,
      style: TextStyle(fontSize: 11, color: Jianghu.ink(context)),
    ),
  );

  Widget _commandsCard(
    BuildContext context,
    ChronicleSummary summary, {
    required Color gold,
    required bool dark,
  }) {
    final maxCount = math.max(
      1,
      summary.topCommands.isEmpty ? 1 : summary.topCommands.first.count,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: Jianghu.panelDecoration(
        context,
        radius: 9,
        borderColor: gold.withValues(alpha: dark ? .30 : .36),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                '常用指令 · 青锋榜',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: dark ? gold : Jianghu.ink(context),
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
              Wrap(
                spacing: 6,
                children: [
                  _filterTogglePill(
                    context,
                    label: '合并参数',
                    active: _mergeCommandArgs,
                    onTap: () =>
                        setState(() => _mergeCommandArgs = !_mergeCommandArgs),
                  ),
                  _filterTogglePill(
                    context,
                    label: '隐去行路',
                    active: _hideMovement,
                    onTap: () => setState(() => _hideMovement = !_hideMovement),
                  ),
                ],
              ),
            ],
          ),
          Row(
            spacing: 6,
            children: [
              for (final src in ChronicleCommandSource.values)
                _filterTogglePill(
                  context,
                  label: src.label,
                  active: _commandSource == src,
                  onTap: () => setState(() => _commandSource = src),
                ),
            ],
          ),
          if (summary.topCommands.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Center(
                child: Text(
                  '暂无指令记录，入梦发令后即刻登榜',
                  style: TextStyle(fontSize: 12, color: Jianghu.muted(context)),
                ),
              ),
            )
          else
            for (final (idx, item) in summary.topCommands.take(6).indexed)
              _commandRankBar(
                context,
                rank: idx + 1,
                item: item,
                ratio: item.count / maxCount,
                gold: gold,
                dark: dark,
              ),
        ],
      ),
    );
  }

  Widget _filterTogglePill(
    BuildContext context, {
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    final gold = Jianghu.gold(context);
    return InkWell(
      borderRadius: BorderRadius.circular(5),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: active ? gold.withValues(alpha: .16) : Jianghu.well(context),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: active ? gold.withValues(alpha: .72) : Jianghu.line(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? gold : Jianghu.muted(context),
          ),
        ),
      ),
    );
  }

  Widget _commandRankBar(
    BuildContext context, {
    required int rank,
    required ChronicleCommandRank item,
    required double ratio,
    required Color gold,
    required bool dark,
  }) {
    final rankColor = switch (rank) {
      1 => _gold,
      2 => const Color(0xff9bb5b0),
      3 => const Color(0xffb57f52),
      _ => Jianghu.muted(context),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 3,
      children: [
        Row(
          children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: rankColor.withValues(alpha: rank <= 3 ? .22 : .12),
                border: Border.all(color: rankColor.withValues(alpha: .75)),
              ),
              child: Text(
                '$rank',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: rankColor,
                ),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                item.gloss == null
                    ? item.command
                    : '${item.command}（${item.gloss}）',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: rank <= 2 ? FontWeight.w700 : FontWeight.w500,
                  color: Jianghu.ink(context),
                ),
              ),
            ),
            Text(
              '${_fmtInt(item.count)} 次',
              style: TextStyle(
                fontSize: 11.5,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: Jianghu.muted(context),
              ),
            ),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.04, 1.0),
            minHeight: 6,
            backgroundColor: Jianghu.well(context),
            valueColor: AlwaysStoppedAnimation(
              rank == 1 ? gold : _jade.withValues(alpha: dark ? .85 : .78),
            ),
          ),
        ),
      ],
    );
  }

  Widget _realmsCard(
    BuildContext context,
    ChronicleSummary summary, {
    required Color gold,
    required bool dark,
  }) => Container(
    padding: const EdgeInsets.all(14),
    decoration: Jianghu.panelDecoration(
      context,
      radius: 9,
      borderColor: gold.withValues(alpha: dark ? .30 : .36),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        Text(
          '常驻区服 · 江湖归属',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: dark ? gold : Jianghu.ink(context),
            fontFamilyFallback: Jianghu.serif,
          ),
        ),
        if (summary.topRealms.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text(
                '暂无区服记录',
                style: TextStyle(fontSize: 12, color: Jianghu.muted(context)),
              ),
            ),
          )
        else
          for (final (idx, r) in summary.topRealms.take(4).indexed)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        r.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Jianghu.ink(context),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: _jade.withValues(alpha: .16),
                        borderRadius: BorderRadius.circular(3.5),
                      ),
                      child: Text(
                        r.protocol.toUpperCase(),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: dark ? _jade : const Color(0xff245b4c),
                        ),
                      ),
                    ),
                    if (idx == 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: _cinnabar,
                          borderRadius: BorderRadius.circular(3.5),
                        ),
                        child: const Text(
                          '常驻故土',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    const Spacer(),
                    Text(
                      '${(r.minutes / 60).toStringAsFixed(1)}h (${(r.share * 100).round()}%)',
                      style: TextStyle(
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: Jianghu.muted(context),
                      ),
                    ),
                  ],
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: r.share.clamp(0.05, 1.0),
                    minHeight: 6,
                    backgroundColor: Jianghu.well(context),
                    valueColor: AlwaysStoppedAnimation(idx == 0 ? gold : _jade),
                  ),
                ),
              ],
            ),
      ],
    ),
  );

  Widget _shichenCard(
    BuildContext context,
    ChronicleSummary summary, {
    required Color gold,
    required bool dark,
  }) {
    final maxMin = summary.shichenMinutes.reduce(math.max);
    final denom = math.max(1, maxMin);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: Jianghu.panelDecoration(
        context,
        radius: 9,
        borderColor: gold.withValues(alpha: dark ? .30 : .36),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Text(
                '十二时辰 · 昼夜作息',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: dark ? gold : Jianghu.ink(context),
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: gold.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: gold.withValues(alpha: .55)),
                ),
                child: Text(
                  summary.rhythmLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: gold,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(
            height: 76,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 4,
              children: [
                for (var s = 0; s < 12; s++)
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 4,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: maxMin == 0
                                  ? 0.14
                                  : (summary.shichenMinutes[s] / denom).clamp(
                                      0.12,
                                      1.0,
                                    ),
                              widthFactor: 0.78,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(3.5),
                                  ),
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors:
                                        s == summary.peakShichenIndex &&
                                            maxMin > 0
                                        ? const [_goldBright, _gold]
                                        : [
                                            _jade.withValues(alpha: .82),
                                            _jade.withValues(alpha: .28),
                                          ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Text(
                          shichenShortNames[s],
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight:
                                s == summary.peakShichenIndex && maxMin > 0
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: s == summary.peakShichenIndex && maxMin > 0
                                ? gold
                                : Jianghu.muted(context),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cultivationAndAutomationCard(
    BuildContext context,
    ChronicleSummary summary, {
    required Color gold,
    required bool dark,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: Jianghu.panelDecoration(
      context,
      radius: 9,
      borderColor: gold.withValues(alpha: dark ? .28 : .34),
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 14,
      runSpacing: 8,
      children: [
        Text(
          '闭关与机枢纪要',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: dark ? gold : Jianghu.ink(context),
            fontFamilyFallback: Jianghu.serif,
          ),
        ),
        _summaryChip(
          context,
          '盘面闭关 ${(summary.cultivationMinutes / 60).toStringAsFixed(1)} 小时',
        ),
        _summaryChip(context, '机枢命中 ${summary.automationHits} 次'),
        _summaryChip(context, '江湖传音 ${summary.chatSent} 条'),
        _summaryChip(
          context,
          '单次最长 ${(summary.longestSessionMinutes / 60).toStringAsFixed(1)} 小时',
        ),
      ],
    ),
  );
}

List<Color> _heatmapPalette(bool dark) => dark
    ? const [
        Color(0xff1e2a2f),
        Color(0xff234e4b),
        Color(0xff3c8c7e),
        Color(0xffc9a85c),
        Color(0xffc85240),
      ]
    : const [
        Color(0xffe8e1d1),
        Color(0xffb7d5c8),
        Color(0xff5e9b89),
        Color(0xffc7933e),
        Color(0xffb84232),
      ];

class _HeatmapPainter extends CustomPainter {
  const _HeatmapPainter({
    required this.cells,
    required this.palette,
    required this.cellSize,
    required this.gap,
    required this.selectedKey,
    required this.highlightBorder,
  });

  final List<ChronicleHeatmapCell> cells;
  final List<Color> palette;
  final double cellSize;
  final double gap;
  final String? selectedKey;
  final Color highlightBorder;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint();
    final border = Paint()
      ..color = highlightBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (var i = 0; i < cells.length; i++) {
      final col = i ~/ 7;
      final row = i % 7;
      final left = col * (cellSize + gap);
      final top = row * (cellSize + gap);
      final cell = cells[i];
      fill.color = palette[cell.level.clamp(0, palette.length - 1)];
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, cellSize, cellSize),
        const Radius.circular(2.5),
      );
      canvas.drawRRect(rect, fill);
      if (selectedKey == cell.dateKey) {
        canvas.drawRRect(rect, border);
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) =>
      old.cells != cells ||
      old.selectedKey != selectedKey ||
      old.cellSize != cellSize;
}

Widget _avatarWidget(String id, double size) {
  final fallback = Container(
    width: size,
    height: size,
    color: const Color(0xff182226),
    child: Icon(Icons.person_outline, size: size * 0.56, color: _gold),
  );
  if (id == 'default' || id.trim().isEmpty) return fallback;
  return Image.asset(
    'assets/portraits/player/$id.webp',
    width: size,
    height: size,
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => fallback,
  );
}

String _fmtInt(int n) {
  final s = '$n';
  if (s.length <= 3) return s;
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

// =============================================================================
// 导出「江湖岁华长卷」五套预设样式弹窗 + PNG 生成
// =============================================================================
Future<void> showChroniclePosterDialog(
  BuildContext context, {
  required ChronicleSummary summary,
  required String avatarId,
  String? characterNameOverride,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ChroniclePosterDialog(
      summary: summary,
      avatarId: avatarId,
      characterNameOverride: characterNameOverride,
    ),
  );
}

class _ChroniclePosterDialog extends StatefulWidget {
  const _ChroniclePosterDialog({
    required this.summary,
    required this.avatarId,
    this.characterNameOverride,
  });

  final ChronicleSummary summary;
  final String avatarId;
  final String? characterNameOverride;

  @override
  State<_ChroniclePosterDialog> createState() => _ChroniclePosterDialogState();
}

class _ChroniclePosterDialogState extends State<_ChroniclePosterDialog> {
  final _posterKey = GlobalKey();
  late ChroniclePosterTheme _theme =
      Theme.of(context).brightness == Brightness.dark
      ? ChroniclePosterTheme.inkGold
      : ChroniclePosterTheme.xuanCeladon;
  bool _redactPrivacy = false;
  bool _exporting = false;

  Future<void> _savePng() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _posterKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();
      final year = DateTime.now().year;
      final fileName = '旧梦泥巴-江湖岁华录-$year-${_theme.name}.png';

      String? savedPath;
      if (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux) {
        final loc = await getSaveLocation(
          suggestedName: fileName,
          acceptedTypeGroups: const [
            XTypeGroup(label: 'PNG 图片', extensions: ['png']),
          ],
        );
        if (loc == null) return;
        await File(loc.path).writeAsBytes(bytes, flush: true);
        savedPath = loc.path;
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final outFile = File('${dir.path}${Platform.pathSeparator}$fileName');
        await outFile.writeAsBytes(bytes, flush: true);
        savedPath = outFile.path;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('长卷已保存至：$savedPath')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('导出长卷失败：$error')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _copyText() {
    final text = buildChronicleShareText(
      widget.summary,
      detailed: false,
      redactPrivacy: _redactPrivacy,
      characterNameOverride: widget.characterNameOverride,
    );
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已复制古风战报文本')));
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 740),
        child: DecoratedBox(
          decoration: Jianghu.panelDecoration(
            context,
            color: Jianghu.raised(context),
            radius: 10,
            borderColor: gold.withValues(alpha: .52),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    const InkSeal('长卷', size: 26),
                    Expanded(
                      child: Text(
                        '导出「江湖岁华长卷」',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          fontFamilyFallback: Jianghu.serif,
                          color: dark ? gold : Jianghu.ink(context),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final t in ChroniclePosterTheme.values)
                      ChoiceChip(
                        key: ValueKey('poster-theme-${t.name}'),
                        label: Text(t.label),
                        selected: _theme == t,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _theme = t),
                      ),
                    InkWell(
                      onTap: () =>
                          setState(() => _redactPrivacy = !_redactPrivacy),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: Checkbox(
                              value: _redactPrivacy,
                              onChanged: (v) =>
                                  setState(() => _redactPrivacy = v ?? false),
                            ),
                          ),
                          const Text('隐私脱敏', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Center(
                      child: RepaintBoundary(
                        key: _posterKey,
                        child: _ChroniclePosterCard(
                          theme: _theme,
                          summary: widget.summary,
                          avatarId: widget.avatarId,
                          characterNameOverride: widget.characterNameOverride,
                          redactPrivacy: _redactPrivacy,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _copyText,
                      icon: const Icon(Icons.content_copy, size: 15),
                      label: const Text('复制战报'),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      key: const ValueKey('poster-save-png'),
                      onPressed: _exporting ? null : _savePng,
                      style: FilledButton.styleFrom(
                        backgroundColor: dark
                            ? _gold
                            : Jianghu.cinnabar(context),
                        foregroundColor: dark
                            ? const Color(0xff161816)
                            : Colors.white,
                      ),
                      icon: _exporting
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_outlined, size: 16),
                      label: Text(_exporting ? '正在生成…' : '保存高清长卷 PNG'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PosterPalette {
  const _PosterPalette({
    required this.bgTop,
    required this.bgBottom,
    required this.cardBg,
    required this.cardBorder,
    required this.killBg,
    required this.killBorder,
    required this.textPrimary,
    required this.textMuted,
    required this.accent,
    required this.killColor,
    required this.borderOuter,
    required this.sealBg,
    required this.heatmap,
    required this.bannerTitle,
  });

  final Color bgTop;
  final Color bgBottom;
  final Color cardBg;
  final Color cardBorder;
  final Color killBg;
  final Color killBorder;
  final Color textPrimary;
  final Color textMuted;
  final Color accent;
  final Color killColor;
  final Color borderOuter;
  final Color sealBg;
  final List<Color> heatmap;
  final String bannerTitle;

  static _PosterPalette of(ChroniclePosterTheme theme, int year) =>
      switch (theme) {
        ChroniclePosterTheme.inkGold => _PosterPalette(
          bgTop: const Color(0xff10181c),
          bgBottom: const Color(0xff172227),
          cardBg: const Color(0xff1b262c),
          cardBorder: const Color(0x55d4b56e),
          killBg: const Color(0xff2d1b1d),
          killBorder: const Color(0xb3e26956),
          textPrimary: const Color(0xffe8e2d2),
          textMuted: const Color(0xff92a09d),
          accent: const Color(0xffd4b56e),
          killColor: const Color(0xffff8a78),
          borderOuter: const Color(0xffd4b56e),
          sealBg: const Color(0xffb83228),
          heatmap: const [
            Color(0xff1e2a2f),
            Color(0xff234e4b),
            Color(0xff3c8c7e),
            Color(0xffc9a85c),
            Color(0xffc85240),
          ],
          bannerTitle: '旧梦泥巴 · $year 岁华行迹录',
        ),
        ChroniclePosterTheme.xuanCeladon => _PosterPalette(
          bgTop: const Color(0xfff4eedc),
          bgBottom: const Color(0xffe6dcc3),
          cardBg: const Color(0xfffaf6ec),
          cardBorder: const Color(0x558c6f47),
          killBg: const Color(0xfffaf0eb),
          killBorder: const Color(0x99b83b2e),
          textPrimary: const Color(0xff23201c),
          textMuted: const Color(0xff6b5c4b),
          accent: const Color(0xff2e6f5e),
          killColor: const Color(0xffb83b2e),
          borderOuter: const Color(0xff8c734b),
          sealBg: const Color(0xffb6382a),
          heatmap: const [
            Color(0xffe8e1d1),
            Color(0xffb7d5c8),
            Color(0xff5e9b89),
            Color(0xffc7933e),
            Color(0xffb84232),
          ],
          bannerTitle: '旧梦泥巴 · $year 岁华行迹录',
        ),
        ChroniclePosterTheme.crimsonGold => _PosterPalette(
          bgTop: const Color(0xff17090b),
          bgBottom: const Color(0xff2a1013),
          cardBg: const Color(0xff261013),
          cardBorder: const Color(0x5ae4ba64),
          killBg: const Color(0xff3d1517),
          killBorder: const Color(0xc7e86956),
          textPrimary: const Color(0xfff4ebdc),
          textMuted: const Color(0xffc8b4a0),
          accent: const Color(0xffe8c26a),
          killColor: const Color(0xffff8d78),
          borderOuter: const Color(0xffe4ba64),
          sealBg: const Color(0xffb82921),
          heatmap: const [
            Color(0xff2b1417),
            Color(0xff5e2524),
            Color(0xff9a4730),
            Color(0xffd18e3e),
            Color(0xffe84b3c),
          ],
          bannerTitle: '旧梦泥巴 · $year 英雄行迹帖',
        ),
        ChroniclePosterTheme.celadonXianxia => _PosterPalette(
          bgTop: const Color(0xffebf4f0),
          bgBottom: const Color(0xffd3e4dd),
          cardBg: const Color(0xfffafdfb),
          cardBorder: const Color(0x472e6f5e),
          killBg: const Color(0xfffdf2ee),
          killBorder: const Color(0x8cb83b2e),
          textPrimary: const Color(0xff193630),
          textMuted: const Color(0xff53736b),
          accent: const Color(0xff246657),
          killColor: const Color(0xffb83b2e),
          borderOuter: const Color(0xff2e6f5e),
          sealBg: const Color(0xffb83b2e),
          heatmap: const [
            Color(0xffdce7e2),
            Color(0xffa8d1c2),
            Color(0xff5ca48f),
            Color(0xffc79c48),
            Color(0xffc24a38),
          ],
          bannerTitle: '旧梦仙途 · $year 玉简行迹录',
        ),
        ChroniclePosterTheme.midnightRain => _PosterPalette(
          bgTop: const Color(0xff0b1420),
          bgBottom: const Color(0xff142438),
          cardBg: const Color(0xff111f31),
          cardBorder: const Color(0x4d89bee2),
          killBg: const Color(0xff2b1b24),
          killBorder: const Color(0xb8e06354),
          textPrimary: const Color(0xffe6f0f8),
          textMuted: const Color(0xff95afc4),
          accent: const Color(0xffe2c686),
          killColor: const Color(0xfff07f6f),
          borderOuter: const Color(0xff8ec2e6),
          sealBg: const Color(0xffb64136),
          heatmap: const [
            Color(0xff18293e),
            Color(0xff274e6e),
            Color(0xff3d86a8),
            Color(0xffd8b86a),
            Color(0xffe06354),
          ],
          bannerTitle: '旧梦夜雨 · $year 星河行迹录',
        ),
      };
}

class _ChroniclePosterCard extends StatelessWidget {
  const _ChroniclePosterCard({
    required this.theme,
    required this.summary,
    required this.avatarId,
    required this.redactPrivacy,
    this.characterNameOverride,
  });

  final ChroniclePosterTheme theme;
  final ChronicleSummary summary;
  final String avatarId;
  final bool redactPrivacy;
  final String? characterNameOverride;

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    final p = _PosterPalette.of(theme, year);
    final themeFont = DefaultTextStyle.of(context).style.fontFamily;
    final calligraphyFont = themeFont ?? 'MaShanZheng';
    final heroName = redactPrivacy
        ? '江湖侠客'
        : (characterNameOverride != null &&
                  characterNameOverride!.trim().isNotEmpty
              ? characterNameOverride!.trim()
              : summary.characterLabel);

    return Container(
      width: 400,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.bgTop, p.bgBottom],
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: p.borderOuter.withValues(alpha: .65),
            width: 1.4,
          ),
        ),
        padding: const EdgeInsets.all(4),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: p.borderOuter.withValues(alpha: .32)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              // 顶部匾额
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.cardBg,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: p.borderOuter.withValues(alpha: .72),
                    ),
                  ),
                  child: Text(
                    p.bannerTitle,
                    style: TextStyle(
                      fontFamily: calligraphyFont,
                      fontFamilyFallback: const [
                        'MaShanZheng',
                        ...Jianghu.serif,
                        ...Jianghu.reading,
                      ],
                      fontSize: 16,
                      letterSpacing: 1.4,
                      color: p.accent,
                    ),
                  ),
                ),
              ),

              // 侠客圆镜 + 印章 + 判词
              Column(
                spacing: 5,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: p.borderOuter, width: 1.6),
                    ),
                    child: ClipOval(child: _avatarWidget(avatarId, 74)),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 8,
                    children: [
                      Text(
                        heroName,
                        style: TextStyle(
                          fontFamily: calligraphyFont,
                          fontFamilyFallback: const [
                            'MaShanZheng',
                            ...Jianghu.serif,
                            ...Jianghu.reading,
                          ],
                          fontSize: 26,
                          color: p.textPrimary,
                          letterSpacing: 3,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: p.sealBg,
                          borderRadius: BorderRadius.circular(3.5),
                          border: Border.all(
                            color: p.accent.withValues(alpha: .75),
                          ),
                        ),
                        child: Text(
                          summary.badgeTitle,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '「${summary.couplet}」',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ],
              ),

              // 六项指标，两行等宽。
              Column(
                spacing: 7,
                children: [
                  Row(
                    spacing: 7,
                    children: [
                      Expanded(
                        child: _posterStat(
                          p,
                          '入梦江湖',
                          '${summary.totalSessions}',
                          '次',
                          '连登 ${summary.maxStreakDays} 天',
                        ),
                      ),
                      Expanded(
                        child: _posterStat(
                          p,
                          '累计流光',
                          summary.hours.toStringAsFixed(1),
                          '小时',
                          '约 ${summary.shichenCount.toStringAsFixed(0)} 时辰',
                        ),
                      ),
                      Expanded(
                        child: _posterStat(
                          p,
                          '斩敌击杀',
                          _fmtInt(summary.totalKills),
                          '敌',
                          '最高 ${summary.maxDailyKills}',
                          isKill: true,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    spacing: 7,
                    children: [
                      Expanded(
                        child: _posterStat(
                          p,
                          '挥毫发令',
                          _fmtInt(summary.totalCommands),
                          '条',
                          '手书${summary.manualPercent}% 机枢${summary.autoPercent}%',
                        ),
                      ),
                      Expanded(
                        child: _posterStat(
                          p,
                          '踏遍山河',
                          _fmtInt(summary.uniqueRooms),
                          '处',
                          '交锋 ${summary.totalCombats} 场',
                        ),
                      ),
                      Expanded(
                        child: _posterStat(
                          p,
                          '死亡次数',
                          _fmtInt(summary.totalDeaths),
                          '次',
                          '最高 ${summary.maxDailyDeaths}',
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              // 近20周热力条
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: p.cardBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: p.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '活跃印记',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: p.accent,
                          ),
                        ),
                        Text(
                          '活跃 ${summary.activeDays} 天 · 最勤 ${(summary.busiestDayMinutes / 60).toStringAsFixed(1)}h',
                          style: TextStyle(fontSize: 10, color: p.textMuted),
                        ),
                      ],
                    ),
                    CustomPaint(
                      size: const Size(double.infinity, 74),
                      painter: _PosterMiniHeatmapPainter(
                        cells: summary.heatmapDays,
                        palette: p.heatmap,
                      ),
                    ),
                  ],
                ),
              ),

              // 双栏：常驻故土 + 绝学榜首
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 7,
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: p.cardBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: p.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(
                            '常驻故土',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: p.accent,
                            ),
                          ),
                          if (summary.topRealms.isEmpty)
                            Text(
                              '暂无记录',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: p.textMuted,
                              ),
                            )
                          else
                            for (final (i, r)
                                in summary.topRealms.take(3).indexed)
                              Text(
                                '${i + 1}. ${redactPrivacy ? '秘密区服${i + 1}' : r.name} (${(r.minutes / 60).toStringAsFixed(1)}h)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.textPrimary,
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: p.cardBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: p.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(
                            '绝学榜首',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: p.accent,
                            ),
                          ),
                          if (summary.topCommands.isEmpty)
                            Text(
                              '暂无记录',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: p.textMuted,
                              ),
                            )
                          else
                            for (final (i, c)
                                in summary.topCommands.take(3).indexed)
                              Text(
                                '${i + 1}. ${c.command} (${_fmtInt(c.count)})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.textPrimary,
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              // 节律摘要胶囊
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: p.cardBg,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: p.borderOuter.withValues(alpha: .35),
                  ),
                ),
                child: Text(
                  '最爱 ${summary.peakShichenName} 入梦 · ${summary.rhythmLabel} · 闭关 ${(summary.cultivationMinutes / 60).toStringAsFixed(1)} 小时',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10.5, color: p.textPrimary),
                ),
              ),

              // 落款
              Row(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.sealBg,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: const Text(
                      '旧梦',
                      style: TextStyle(
                        fontSize: 8.5,
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '旧梦泥巴 · 岁华留痕',
                    style: TextStyle(fontSize: 10.5, color: p.textMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _posterStat(
    _PosterPalette p,
    String label,
    String val,
    String unit,
    String sub, {
    bool isKill = false,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
    decoration: BoxDecoration(
      color: isKill ? p.killBg : p.cardBg,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: isKill ? p.killBorder : p.cardBorder),
    ),
    child: Column(
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: p.textMuted)),
        const SizedBox(height: 1),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: 2,
          children: [
            Flexible(
              child: Text(
                val,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: isKill ? p.killColor : p.accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              unit,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: isKill ? p.killColor : p.accent,
              ),
            ),
          ],
        ),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 9.5, color: p.textMuted),
        ),
      ],
    ),
  );
}

class _PosterMiniHeatmapPainter extends CustomPainter {
  const _PosterMiniHeatmapPainter({required this.cells, required this.palette});

  final List<ChronicleHeatmapCell> cells;
  final List<Color> palette;

  @override
  void paint(Canvas canvas, Size size) {
    const cols = 20;
    const rows = 7;
    const gap = 3.0;
    final cellW = (size.width - (cols - 1) * gap) / cols;
    final cellH = (size.height - (rows - 1) * gap) / rows;
    final tailStart = math.max(0, cells.length - cols * rows);
    final paint = Paint();
    for (var i = 0; i < cols * rows; i++) {
      final col = i ~/ rows;
      final row = i % rows;
      final idx = tailStart + i;
      final lvl = idx < cells.length ? cells[idx].level : 0;
      paint.color = palette[lvl.clamp(0, palette.length - 1)];
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(col * (cellW + gap), row * (cellH + gap), cellW, cellH),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PosterMiniHeatmapPainter old) => old.cells != cells;
}
