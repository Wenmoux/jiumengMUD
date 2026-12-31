// [INPUT]: 会话人物字段、修行状态和带颜色的信笺正文。
// [OUTPUT]: 角色状态卡片、人物信笺分组与按字宽分栏的属性。
// [POS]: 工作台状态卡片委托共享状态格，人物信笺复用正文控件。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspacePlayerStatus on _WorkspaceState {
  Widget _playerStatus({bool modern = true}) {
    final values = widget.session.statusValues;
    final name =
        values
            .where((value) {
              final label = value.name.split(RegExp(r'[.：:]')).first.trim();
              return const {'姓名', '名字', '角色名'}.contains(label);
            })
            .firstOrNull
            ?.value ??
        '行者';
    return Material(
      key: const ValueKey('room-player-status'),
      color: Colors.transparent,
      child: Ink(
        decoration: Jianghu.panelDecoration(
          context,
          radius: modern ? 6 : 8,
        ),
        padding: modern
            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 5)
            : const EdgeInsets.fromLTRB(5, 3, 5, 3),
        child: _statusGrid(name, values, modern),
      ),
    );
  }
}

typedef _CharacterFact = ({String? label, String raw});

class _CharacterSheet {
  _CharacterSheet(String copy) {
    for (final raw in copy.replaceAll(r'$br#', '\n').split('\n')) {
      final line = _CharacterLine(normalizeGameColors(raw));
      final plain = line.plain.trim();
      if (plain.isEmpty || _PanelCopy._rule.hasMatch(plain)) continue;
      final identity =
          _nameLine.firstMatch(line.plain) ??
          (name == null && facts.isEmpty
              ? _nameWithId.firstMatch(line.plain)
              : null);
      if (identity != null) {
        name ??= identity.group(1)!.trim();
        final tail = line.slice(identity.end, line.plain.length);
        if (visibleText(tail).trim().isNotEmpty) {
          facts.add((label: null, raw: tail));
        }
        continue;
      }
      final markers = _marker.allMatches(line.plain).where((m) {
        final label = _label(m);
        return _chinese.hasMatch(label) &&
            (m.start == 0 || _fieldBoundary.hasMatch(line.plain[m.start - 1]));
      }).toList();
      if (markers.isEmpty ||
          !_edgeOnly.hasMatch(line.plain.substring(0, markers.first.start))) {
        facts.add((label: null, raw: raw));
        continue;
      }
      var previousEnd = 0;
      for (final (index, marker) in markers.indexed) {
        final label = _label(marker);
        var end = index + 1 < markers.length
            ? markers[index + 1].start
            : line.plain.length;
        while (end > marker.end &&
            _fieldBoundary.hasMatch(line.plain[end - 1])) {
          end--;
        }
        var valueStart = marker.end;
        while (valueStart < end &&
            _fieldBoundary.hasMatch(line.plain[valueStart])) {
          valueStart++;
        }
        final prefix = gameTextControl
            .allMatches(
              line.raw.substring(
                line.offsetAfter(previousEnd),
                line.offsetAfter(valueStart),
              ),
            )
            .map((match) => match[0]!)
            .join();
        final value = prefix + line.slice(valueStart, end);
        previousEnd = end;
        final text = visibleText(value).trim();
        if (text.isEmpty && markers.length == 1) {
          facts.add((label: null, raw: raw));
        } else if (const {'姓名', '名字', '角色名'}.contains(label) &&
            text.isNotEmpty) {
          name ??= text;
        } else {
          facts.add((label: label, raw: value));
        }
      }
    }
  }

  static final _marker = RegExp(
    r'(?:【([^】]{1,24})】|〖([^〗]{1,24})〗|\[([^\]]{1,24})\])[ \t　]*[：:]?',
  );
  static final field = RegExp(r'^\s*' + _marker.pattern + r'\s*(.*)$');
  static final fieldPrefix = RegExp(
    r'^(?:\x1b\[[0-9;]*m)*\s*'
    r'(?:【[^】]{1,24}】|〖[^〗]{1,24}〗|\[[^\]]{1,24}\])\s*[：:]?\s*',
  );
  static final _chinese = RegExp(r'[\u3400-\u9fff]');
  static final _fieldBoundary = RegExp(r'[\s　┃│║｜]');
  static final _edgeOnly = RegExp(r'^[\s　┃│║｜]*$');
  static final _nameLine = RegExp(
    r'^\s*姓名\s*[：:]\s*([^\s（(]+(?:\s*[（(][\w -]+[)）])?)',
  );
  static final _nameWithId = RegExp(
    r'^\s*([^【\[（(]{1,50}?[（(][a-zA-Z][\w -]{0,39}[)）])',
  );
  static String _label(Match match) =>
      (match[1] ?? match[2] ?? match[3]!).trim();

  final facts = <_CharacterFact>[];
  String? name;

  bool get hasProfile => facts.any(
    (fact) => const {
      '种族',
      '性别',
      '门派',
      '师承',
      '年龄',
      '生辰',
      '资质',
      '膂力',
      '悟性',
      '根骨',
      '身法',
    }.contains(fact.label),
  );

  bool get hasVitals =>
      facts.any((fact) => JianghuField.vitalLabels.contains(fact.label));
}

// 可见字符定位到原文。拆列后继续交给富文本渲染器解析控制码。
class _CharacterLine {
  _CharacterLine(this.raw) {
    final text = StringBuffer();
    var start = 0;
    void append(int end) {
      text.write(raw.substring(start, end));
      for (var i = start; i < end; i++) {
        offsets.add(i);
      }
    }

    for (final control in gameTextControl.allMatches(raw)) {
      append(control.start);
      start = control.end;
    }
    append(raw.length);
    plain = text.toString();
  }

  final String raw;
  final offsets = <int>[];
  late final String plain;

  int offsetAfter(int count) => count == 0 ? 0 : offsets[count - 1] + 1;

  String slice(int start, int end) => raw.substring(
    offsetAfter(start),
    end == offsets.length ? raw.length : offsetAfter(end),
  );
}

class _CharacterSections extends StatelessWidget {
  const _CharacterSections(
    this.sheet, {
    required this.vitals,
    required this.onCommand,
  });
  final _CharacterSheet sheet;
  final bool vitals;
  final ValueChanged<String> onCommand;

  String _section(String? label) {
    if (label == null) return '补记';
    if (JianghuField.vitalLabels.contains(label) ||
        const {'怒气', '愤怒', '炁值'}.contains(label)) {
      return '行气';
    }
    if (vitals) {
      return label.contains('上限') || label.contains('极限') ? '修行上限' : '修为与状态';
    }
    if (const {
      '生辰',
      '年龄',
      '种族',
      '性别',
      '人氏',
      '家族',
      '出生',
      '性格',
      '门派',
      '师承',
      '称号',
      '称谓',
      '阵营',
      '帮派',
      '官职',
    }.contains(label)) {
      return '身世';
    }
    if (const {
      '膂力',
      '悟性',
      '根骨',
      '身法',
      '拳脚',
      '兵器',
      '内功',
      '轻功',
      '资质',
      '天赋',
      '拳脚功夫',
      '兵器运用',
      '内家功夫',
      '轻身功夫',
    }.contains(label)) {
      return '根骨与武学';
    }
    return '修为与见闻';
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<_CharacterFact>>{};
    for (final fact in sheet.facts) {
      (groups[_section(fact.label)] ??= []).add(fact);
    }
    if (vitals) {
      final values = groups.remove('行气');
      if (values != null) return _layout(context, {'行气': values, ...groups});
    }
    return _layout(context, groups);
  }

  Widget _layout(
    BuildContext context,
    Map<String, List<_CharacterFact>> groups,
  ) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxWidth < 400;
        final labelStyle = theme.textTheme.bodySmall!.copyWith(
          fontSize: compact ? 11.0 : null,
          height: compact ? 1.30 : 1.35,
          color: Jianghu.muted(context),
        );
        final valueStyle = theme.textTheme.bodySmall!.copyWith(
          fontSize: compact ? 11.8 : 13,
          height: compact ? 1.30 : 1.35,
        );
        final gutter = compact ? 8.0 : 12.0;
        const pairGap = 6.0;
        final half = (bounds.maxWidth - gutter) / 2;
        double measure(String text, TextStyle style) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width;
        }

        Widget factTile(_CharacterFact fact) {
          final label = fact.label;
          final value = GameRichText(
            fact.raw,
            onCommand: onCommand,
            style: valueStyle,
          );
          if (label == null) {
            return SizedBox(width: bounds.maxWidth, child: value);
          }
          final labelWidth = math.max(28.0, measure(label, labelStyle));
          final valueWidth = measure(visibleText(fact.raw).trim(), valueStyle);
          final fitsPair = labelWidth + pairGap + valueWidth <= half;
          return SizedBox(
            width: fitsPair ? half : bounds.maxWidth,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: pairGap,
              children: [
                SizedBox(
                  width: math.min(labelWidth, bounds.maxWidth * .42),
                  child: Text(label, style: labelStyle),
                ),
                Expanded(child: value),
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: compact ? 7 : 10,
          children: [
            for (final group in groups.entries)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: compact ? 4 : 5,
                children: [
                  _PanelCaption(group.key),
                  Wrap(
                    spacing: gutter,
                    runSpacing: compact ? 3 : 4,
                    children: group.value.map(factTile).toList(),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _CharacterHeading extends StatelessWidget {
  const _CharacterHeading({
    required this.name,
    required this.portrait,
    this.onOpenFolio,
  });
  final String name;
  final Widget portrait;
  final VoidCallback? onOpenFolio;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final gold = Jianghu.gold(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 9 : 12,
        vertical: compact ? 5 : 8,
      ),
      decoration: BoxDecoration(
        color: Jianghu.raised(context),
        border: Border(bottom: BorderSide(color: Jianghu.line(context))),
      ),
      child: Row(
        spacing: compact ? 8 : 10,
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: gold.withValues(alpha: .65)),
              color: Jianghu.well(context),
            ),
            child: portrait,
          ),
          Expanded(
            child: Text(
              name,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontSize: compact ? 14 : null,
                fontFamilyFallback: Jianghu.serif,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).brightness == Brightness.dark
                    ? gold
                    : Jianghu.ink(context),
              ),
              softWrap: true,
            ),
          ),
          if (onOpenFolio != null)
            OutlinedButton.icon(
              key: const ValueKey('character-sheet-open-folio'),
              onPressed: onOpenFolio,
              icon: Icon(Icons.menu_book_outlined, size: 13.5, color: gold),
              label: const Text('经卷全览'),
              style: OutlinedButton.styleFrom(
                foregroundColor: gold,
                side: BorderSide(color: gold.withValues(alpha: .52)),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                minimumSize: const Size(0, 26),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
