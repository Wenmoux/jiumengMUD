// [INPUT]: 当前端点的本人状态、档案默认字段、用户字段顺序与修行头像。
// [OUTPUT]: 昵称和副标题、手机两行三列与桌面三行双列属性、全值详情和字段选择。
// [POS]: 工作台共享角色栏。数值保留原指令，字段选择独立于布局。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

String _shortStatus(CharacterValue field, {bool compact = false}) {
  final raw = visibleText(field.value).trim();
  String short(num n) {
    if (n.abs() < 10000) return '$n';
    final unit = n.abs() >= 100000000 ? 100000000 : 10000;
    final digits = (n / unit)
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    return '$digits${unit == 10000 ? '万' : '亿'}';
  }

  if (field.name == '道行' || field.name == '修为') {
    final year = RegExp(r'^([0-9零〇一二两三四五六七八九十百千万亿]+)年').firstMatch(raw)?[1];
    if (year != null) {
      try {
        return '${short(int.tryParse(year) ?? chineseNumber(year))}年';
      } on FormatException {
        return raw;
      }
    }
  }
  if (compact &&
      raw.length > 6 &&
      field.current != null &&
      field.maximum != null)
    return short(field.current!);
  if (raw.length > 12 && field.current != null && field.maximum != null) {
    return '${short(field.current!)}/${short(field.maximum!)}';
  }
  if (raw.length > 6 && field.current != null && field.maximum == null)
    return short(field.current!);
  return raw;
}

extension _StatusGrid on _WorkspaceState {
  Widget _cellNumber(CharacterValue item, bool desktop) {
    final text = _shortStatus(item, compact: !desktop);
    final number = _portraitText(
      text,
      size: desktop ? 11 : 9.5,
      align: TextAlign.right,
      bold: true,
    );
    return text.characters.length <= 12
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: number,
          )
        : number;
  }

  String get _statusFieldScope => jsonEncode([
    widget.session.connectionScope,
    widget.session.connectionAddress.toLowerCase(),
    widget.session.connectionPort,
  ]);

  Future<void> _loadStatusFields() async {
    final scope = _statusFieldScope;
    final fields = await ClientPreferences.instance.loadStatusFields(scope);
    if (mounted && scope == _statusFieldScope) {
      _refresh(() => statusFields = fields);
    }
  }

  Future<void> _editStatusFields(
    List<String> selected,
    Map<String, CharacterValue> values,
    bool desktop,
  ) async {
    final scope = _statusFieldScope;
    final draft = [...selected];
    final options = {
      '等级',
      '称号',
      ...draft,
      ...values.keys,
      '气血',
      '内力',
      '精神',
      '精力',
      '法力',
      '经验',
      '道行',
      '潜能',
      '修为',
      '食物',
      '饮水',
    }..removeAll({'名字', '姓名', '角色名'});
    final result = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) {
          Widget slot(int i) => DropdownButtonFormField<String>(
            key: ValueKey((i, draft[i])),
            initialValue: draft[i],
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              labelText: i == 0
                  ? '昵称旁'
                  : desktop
                  ? '${(i + 1) ~/ 2}行${i.isOdd ? '左' : '右'}'
                  : '${(i - 1) ~/ 3 + 1}行${['左', '中', '右'][(i - 1) % 3]}',
            ),
            items: [
              for (final name in options)
                DropdownMenuItem(
                  value: name,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (name) {
              if (name == null) return;
              redraw(() {
                final old = draft.indexOf(name);
                if (old >= 0) draft[old] = draft[i];
                draft[i] = name;
              });
            },
          );
          return AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            actionsPadding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
            title: const Text('状态显示'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 14,
                children: [
                  slot(0),
                  for (var i = 1; i < 7; i += 2)
                    Row(
                      spacing: 10,
                      children: [
                        Expanded(child: slot(i)),
                        Expanded(child: slot(i + 1)),
                      ],
                    ),
                  const _Hint('选中已有属性会交换位置。未读取的数值显示为横线。'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, <String>[]),
                child: const Text('恢复默认'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, draft),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || !mounted || scope != _statusFieldScope) return;
    try {
      await ClientPreferences.instance.saveStatusFields(scope, result);
      if (mounted && scope == _statusFieldScope) {
        _refresh(() => statusFields = result);
      }
    } catch (_) {
      if (mounted) _commandRejected('状态显示设置未能保存');
    }
  }

  List<String> _defaultStatusFields(Map<String, CharacterValue> values) {
    final configured = widget.session.ansiStatusFields;
    if (configured.isNotEmpty) return configured;
    final subtitle = !values.containsKey('等级') && values.containsKey('称号')
        ? '称号'
        : '等级';
    if (!widget.session.isAnsi) {
      return [
        subtitle,
        for (final item in widget.session.primaryPlayerStatus) item.name,
      ];
    }
    if (_isStructuredTransport) {
      return const ['等级', '气血', '内力', '法力', '精神', '体力', '潜能'];
    }
    final magic =
        widget.session.allowsXianlvTools ||
        values.containsKey('道行') ||
        values.containsKey('法力');
    return [
      subtitle,
      '气血',
      '内力',
      if (magic) ...['法力', '精神', '道行'] else ...['精神', '精力', '经验'],
      '潜能',
    ];
  }

  Widget _statusGrid(String name, List<CharacterValue> source, bool desktop) {
    final values = {
      for (final item in source)
        if (item.value.trim().isNotEmpty) item.name: item,
    };
    final fields = statusFields.isNotEmpty
        ? statusFields
        : _defaultStatusFields(values);
    CharacterValue field(int i) =>
        values[fields[i]] ?? CharacterValue(fields[i], '—', '', null);
    final gold = Jianghu.gold(context);
    final multi = widget.multiAccount;
    void detail(String label, String value) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(label),
        content: SelectableText(visibleText(value)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    Widget cell(CharacterValue item) {
      final current = item.current, maximum = item.maximum;
      final accent = switch (item.name) {
        '气血' => const Color(0xffcc5e58),
        '内力' => const Color(0xff5b99c4),
        '法力' => const Color(0xffa482c4),
        '精神' || '精力' => const Color(0xff54a490),
        _ => gold,
      };
      return Expanded(
        child: Tooltip(
          message: '${item.name} ${item.value}',
          child: InkWell(
            key: ValueKey('status-cell-${item.name}'),
            onTap: item.command?.isNotEmpty == true
                ? () => _sendCommand(item.command!)
                : () => detail(item.name, item.value),
            child: Container(
              height: desktop ? 26 : 22,
              padding: EdgeInsets.symmetric(horizontal: desktop ? 5 : 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                color: Jianghu.well(context),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Row(
                    spacing: desktop ? 4 : 2,
                    children: [
                      Flexible(
                        child: _portraitText(
                          item.name,
                          size: desktop ? 10.5 : 9.0,
                          color: Jianghu.muted(context),
                        ),
                      ),
                      Expanded(child: _cellNumber(item, desktop)),
                    ],
                  ),
                  if (current != null && maximum != null && maximum > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 1,
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        value: (current / maximum).clamp(0.0, 1.0),
                        color: accent,
                        backgroundColor: accent.withValues(alpha: .14),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final subtitle = field(0);
    Widget button(String key, String label, IconData icon, VoidCallback tap) =>
        IconButton(
          key: ValueKey(key),
          tooltip: label,
          onPressed: tap,
          icon: Icon(icon, size: 16, color: gold),
          style: IconButton.styleFrom(
            minimumSize: const Size(28, 30),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        );
    Widget avatar(double size) => Stack(
      clipBehavior: Clip.none,
      children: [
        Tooltip(
          message: '人物志 · 青竹经卷',
          child: InkWell(
            key: ValueKey(
              desktop ? 'status-avatar-ring' : 'portrait-status-avatar',
            ),
            borderRadius: BorderRadius.circular(size / 2),
            onTap: characterFolio.open,
            onLongPress: desktop || multi == null
                ? null
                : () => showMobileMultiAccountDrawer(context, multi),
            child: Container(
              width: size,
              height: size,
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Jianghu.well(context),
                border: Border.all(
                  color: gold.withValues(alpha: .72),
                  width: 1.3,
                ),
              ),
              child: _avatar(size: size - 4),
            ),
          ),
        ),
        if (!desktop && multi != null)
          Positioned(
            left: -4,
            bottom: -3,
            child: MobileAvatarMultiBadge(
              controller: multi,
              onTap: () => showMobileMultiAccountDrawer(context, multi),
            ),
          ),
      ],
    );
    if (!desktop)
      return LayoutBuilder(
        builder: (context, box) {
          final ultraNarrow = box.maxWidth < 260;
          final compact = box.maxWidth < 340;
          final avatarSize = ultraNarrow
              ? 30.0
              : compact
              ? 34.0
              : 38.0;
          final nameWidth = ultraNarrow
              ? 36.0
              : compact
              ? 42.0
              : 50.0;
          return Row(
            spacing: ultraNarrow ? 2 : 3,
            children: [
              KeyedSubtree(
                key: const ValueKey('open-character-folio'),
                child: avatar(avatarSize),
              ),
              SizedBox(
                width: nameWidth,
                child: Tooltip(
                  message: '状态显示',
                  child: InkWell(
                    key: const ValueKey('status-settings'),
                    onTap: () => _editStatusFields(fields, values, desktop),
                    onLongPress: () => detail(
                      visibleText(name),
                      '${subtitle.name} ${subtitle.value}',
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 22,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _portraitText(
                              name,
                              size: 10.5,
                              bold: true,
                              color: gold,
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 22,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _portraitText(
                              '${subtitle.name} ${_shortStatus(subtitle)}',
                              size: 9.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  spacing: 2,
                  children: [
                    for (final i in [1, 4])
                      Row(
                        spacing: 2,
                        children: [
                          cell(field(i)),
                          cell(field(i + 1)),
                          cell(field(i + 2)),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      );
    return Column(
      spacing: 3,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 5,
          children: [
            avatar(38),
            Expanded(
              child: InkWell(
                onTap: characterFolio.open,
                onLongPress: () => detail(
                  visibleText(name),
                  '${subtitle.name} ${subtitle.value}',
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _portraitText(name, size: 13, bold: true, color: gold),
                    _portraitText(
                      '${subtitle.name} ${_shortStatus(subtitle)}',
                      size: 10.5,
                    ),
                  ],
                ),
              ),
            ),
            button(
              'open-character-folio',
              '人物志 · 青竹经卷',
              Icons.menu_book_outlined,
              characterFolio.open,
            ),
            button(
              'status-settings',
              '状态显示',
              Icons.tune,
              () => _editStatusFields(fields, values, desktop),
            ),
          ],
        ),
        for (var i = 1; i < 7; i += 2)
          Row(spacing: 5, children: [cell(field(i)), cell(field(i + 1))]),
      ],
    );
  }
}
