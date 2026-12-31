// [INPUT]: Flutter 主题、窗口宽度与区服富文本。
// [OUTPUT]: 纸面按钮、指令分页容量、字段网格、金额横栏、分栏与原文。
// [POS]: 行囊和称号共用分页栏。行囊和普通信笺共用金额横栏。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _PaperLayout on _WorkspaceState {
  ({int columns, int capacity}) _actionPage(
    BoxConstraints box,
    List<GameAction> actions,
  ) {
    final columns = ((box.maxWidth + 4) ~/ 88).clamp(2, 4);
    final rowHeight = actions.any((action) => action.subtitle != null)
        ? 52
        : 34;
    final rows = ((box.maxHeight - 76) ~/ rowHeight).clamp(1, 6);
    return (columns: columns, capacity: columns * rows);
  }

  Widget _presentedBody(
    List<GameEvent> events,
    String copy, {
    required _SubmitOrders submit,
    Key? key,
  }) {
    final presentation = events
        .map((event) => event.presentation)
        .whereType<PanelPresentation>()
        .firstOrNull;
    if (presentation == null || presentation.kind != 'fields') {
      return _interactionBody(
        events,
        copy,
        topics: false,
        literal: true,
        key: key,
        submit: submit,
      );
    }
    return ListView(
      key: key,
      padding: const EdgeInsets.all(10),
      children: [
        if (copy.trim().isNotEmpty) GameRichText(copy, ansiOnly: true),
        LayoutBuilder(
          builder: (context, box) {
            final columns = (presentation.columns ?? 1).clamp(
              1,
              (box.maxWidth / 160).floor().clamp(1, 4),
            );
            final width = (box.maxWidth - (columns - 1) * 6) / columns;
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final field in presentation.fields)
                  SizedBox(
                    width: width,
                    child: JianghuField(label: field.$1, value: field.$2),
                  ),
              ],
            );
          },
        ),
        for (final event in events)
          if (event.actions.isNotEmpty)
            _InteractionGrid(event, submit, columns: presentation.columns),
      ],
    );
  }
}

ButtonStyle _paperButtonStyle(
  BuildContext context, {
  required bool narrow,
  bool dense = false,
  bool compact = false,
}) {
  final theme = Theme.of(context);
  return OutlinedButton.styleFrom(
    alignment: Alignment.centerLeft,
    foregroundColor: theme.colorScheme.onSurface,
    backgroundColor: Jianghu.tile(context),
    side: BorderSide(color: Jianghu.line(context)),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(5)),
    ),
    padding: EdgeInsets.symmetric(
      horizontal: dense ? 5 : (compact ? 6 : 8),
      vertical: compact ? 2 : 3.5,
    ),
    minimumSize: Size(0, compact ? 26 : (narrow && !dense ? 30 : 32)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: theme.textTheme.labelLarge?.copyWith(
      fontSize: compact ? 11.0 : (narrow ? 11.5 : 12.5),
      fontWeight: FontWeight.w600,
    ),
  );
}

class _PanelCaption extends StatelessWidget {
  const _PanelCaption(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = Jianghu.gold(context);
    return Row(
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text('◆', style: TextStyle(fontSize: 9, color: accent)),
        ),
        Text(
          label,
          style: theme.textTheme.titleSmall?.copyWith(
            color: accent,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.3,
            fontFamilyFallback: Jianghu.serif,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Divider(height: 1, color: accent.withValues(alpha: 0.28)),
        ),
      ],
    );
  }
}

class _PanelColumns extends StatelessWidget {
  const _PanelColumns({required this.side, required this.main});
  final Widget side;
  final Widget main;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final line = BorderSide(color: Jianghu.line(context));
      final compact = box.maxWidth < 440;
      final gap = compact ? 6.0 : 10.0;
      if (box.maxWidth < 190) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(border: Border(bottom: line)),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: side,
              ),
            ),
            const SizedBox(height: 10),
            main,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: compact ? 94 : 166, child: side),
          SizedBox(width: gap),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(border: Border(left: line)),
              child: Padding(
                padding: EdgeInsets.only(left: gap),
                child: main,
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _PanelBalance extends StatelessWidget {
  const _PanelBalance(this.currency);
  final Map<String, String> currency;

  static final _bracketed = RegExp(
    r'【(元宝票|元宝|代币|银两|金钱|存款)】[ \t]*([^\s【】\x1b$]+)',
  );
  static final _shop = RegExp(r'(?:目前)?(元宝票|元宝|代币)\s*[：:]\s*(\d+)');
  static final _separators = RegExp(r'^[\s、|｜，,]*$');

  static Map<String, String> readLine(String raw) {
    final line = stripColors(normalizeGameColors(raw));
    final format = line.contains('【') ? _bracketed : _shop;
    if (!_separators.hasMatch(line.replaceAll(format, ''))) return const {};
    final fields = {
      for (final field in format.allMatches(line)) field[1]!: field[2]!,
    };
    return format == _shop && fields.length < 2 ? const {} : fields;
  }

  static String stripColors(String raw) => raw.replaceAllMapped(
    gameTextControl,
    (match) =>
        (match as RegExpMatch).namedGroup('sgr') != null ? '' : match[0]!,
  );

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Jianghu.raised(context),
      border: Border(
        bottom: BorderSide(color: Jianghu.gold(context).withValues(alpha: .28)),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        spacing: 6,
        children: [
          for (final item in currency.entries)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontSize: 11,
                      color: Jianghu.muted(context),
                    ),
                    children: [
                      TextSpan(text: '${item.key} '),
                      TextSpan(
                        text: item.value,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Jianghu.gold(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _PaperPager extends StatelessWidget {
  const _PaperPager(this.actions, this.submit, {this.fit = false});

  final List<GameAction> actions;
  final _SubmitOrders submit;
  final bool fit;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Jianghu.raised(context),
      border: Border(
        top: BorderSide(color: Jianghu.gold(context).withValues(alpha: .28)),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 6.0;
          final minimum = actions.length * (78 + gap) - gap;
          final width = fit ? box.maxWidth : math.max(box.maxWidth, minimum);
          return SingleChildScrollView(
            primary: false,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              child: Row(
                spacing: gap,
                children: [
                  for (final action in actions)
                    Expanded(child: _pageButton(context, action)),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _pageButton(BuildContext context, GameAction action) {
    final label = visibleText(action.label).trim();
    final icon = switch (label) {
      '上一页' => Icons.west,
      '下一页' => Icons.east,
      _ => null,
    };
    return OutlinedButton(
      onPressed: action.command.isEmpty ? null : () => submit([action.command]),
      style: _paperButtonStyle(
        context,
        narrow: true,
        dense: true,
        compact: true,
      ).copyWith(alignment: Alignment.center),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          spacing: 5,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon == Icons.west) const Icon(Icons.west, size: 14),
            Text(label),
            if (icon == Icons.east) const Icon(Icons.east, size: 14),
          ],
        ),
      ),
    );
  }
}

class _PanelCopy extends StatelessWidget {
  const _PanelCopy(this.copy, {this.onCommand, this.ansiOnly = false});
  final String copy;
  final ValueChanged<String>? onCommand;
  final bool ansiOnly;

  // 只重排明确带字段括号的独立行。其余说明沿用区服原文。
  static final _field = _CharacterSheet.field;
  static final _rule = RegExp(
    r'^\s*[≡┆┃丨|]?(?:[─━═—┉\-=＿_]{4,}|一{8,})[≡┆┃丨|]?\s*$',
  );

  @override
  Widget build(BuildContext context) {
    final dividerColor = Jianghu.gold(context);
    final halfRule = Expanded(
      child: Divider(height: 1, color: dividerColor.withValues(alpha: .55)),
    );
    final divider = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        spacing: 8,
        children: [
          halfRule,
          Text(
            '◆',
            style: TextStyle(fontSize: 8.5, color: dividerColor, height: 1),
          ),
          halfRule,
        ],
      ),
    );
    final lines = (ansiOnly ? copy : copy.replaceAll(r'$br#', '\n')).split(
      '\n',
    );
    return LayoutBuilder(
      builder: (context, box) {
        final compactCopy = box.maxWidth < 450;
        Widget line(String text) => GameRichText(
          text,
          onCommand: onCommand,
          ansiOnly: ansiOnly,
          style: TextStyle(
            fontSize: compactCopy ? 11.8 : 13.5,
            height: compactCopy ? 1.38 : 1.5,
          ),
        );
        final children = <Widget>[];
        final half = box.maxWidth >= 450
            ? (box.maxWidth - 6) / 2
            : box.maxWidth;
        final fields = <({String raw, Match match, bool fullWidth})>[];
        final prose = <String>[];
        void flushProse() {
          if (prose.isEmpty) return;
          final text = prose.join('\n');
          if (text.trim().isNotEmpty) children.add(line(text));
          prose.clear();
        }

        void flushFields() {
          if (fields.isEmpty) return;
          final tiles = <Widget>[];
          for (final field in fields) {
            final match = field.match;
            final label = match[1] ?? match[2] ?? match[3]!;
            final value = match[4]!.trimRight();
            final vital = JianghuField.isVitalLabel(label);
            tiles.add(
              SizedBox(
                width: vital || fields.length == 1 || field.fullWidth
                    ? box.maxWidth
                    : half,
                child: value.isEmpty
                    ? line(field.raw)
                    : JianghuField(
                        label: label,
                        value: ansiOnly
                            ? value
                            : rawGameLine(
                                field.raw,
                                0,
                              ).replaceFirst(_CharacterSheet.fieldPrefix, ''),
                        onCommand: onCommand,
                        vital: vital,
                      ),
              ),
            );
          }
          children.add(Wrap(spacing: 6, runSpacing: 6, children: tiles));
          fields.clear();
        }

        for (final raw in lines) {
          final plain = visibleText(raw);
          final isRule = _rule.hasMatch(plain);
          final balance = isRule
              ? const <String, String>{}
              : _PanelBalance.readLine(raw);
          if (isRule || balance.isNotEmpty) {
            flushFields();
            flushProse();
            children.add(isRule ? divider : _PanelBalance(balance));
            continue;
          }
          final match = _field.firstMatch(plain);
          if (match == null) {
            flushFields();
            prose.add(raw);
          } else {
            flushProse();
            fields.add((
              raw: raw,
              match: match,
              fullWidth: plain.trim().characters.length > 28,
            ));
          }
        }
        flushFields();
        flushProse();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: children,
        );
      },
    );
  }
}
