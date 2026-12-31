// [INPUT]: 共享操作参数、服务器候选及当前会话目录。
// [OUTPUT]: 舞台内逐字段表单、给予选物列表、数量和提交确认。
// [POS]: 复用机枢字段样式与纸面按钮；提交交给会话校验代次。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _CatalogForm extends StatefulWidget {
  const _CatalogForm(this.session, this.panel, {super.key});
  final GameSession session;
  final GameEvent panel;
  @override
  State<_CatalogForm> createState() => _CatalogFormState();
}

class _CatalogFormState extends State<_CatalogForm> {
  final _form = GlobalKey<FormState>();
  final _fields = <String, TextEditingController>{};
  final _values = <String, String>{};
  InventoryItem? _selected;
  bool _confirmed = false;
  String? _error;
  CatalogOperation get _operation => widget.panel.catalogOperation!;

  @override
  void initState() {
    super.initState();
    for (final p in _operation.parameters) {
      if (p.source == CatalogSource.input) {
        _fields[p.name] = TextEditingController();
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final sent = widget.session.submitCatalogOperation(
      widget.panel,
      {
        ..._values,
        for (final field in _fields.entries) field.key: field.value.text,
      },
      confirmed:
          _operation.confirm && _operation.parameters.isEmpty || _confirmed,
    );
    if (!sent && mounted) setState(() => _error = widget.session.notice);
  }

  @override
  Widget build(BuildContext context) => _operation is AnsiGive
      ? _giveItems(_operation as AnsiGive)
      : _fieldsView(context);

  Widget _giveItems(AnsiGive operation) {
    final chosen = _selected;
    if (chosen != null) {
      final stack = (chosen.count ?? 1) > 1;
      return _ConfirmView(
        prompt: GameConfirmation(
          '将「${chosen.name}」交给 ${operation.recipient}？\n物品代号：${chosen.id}'
              '${stack ? '　持有：${chosen.count}' : ''}',
          const [r'$N'],
          '',
          stack,
          '1',
        ),
        maximum: chosen.count,
        submit: (values) => widget.session.submitCatalogOperation(
          widget.panel,
          {'物品': chosen.id, '数量': values.single},
        ),
        cancel: () => setState(() => _selected = null),
      );
    }
    final entries = widget.panel.catalog?.entries ?? const <CatalogEntry>[];
    final items = [
      for (final entry in entries.where(AnsiGive.selectable))
        InventoryItem(
          '${entry.name}${RegExp(r' \d+$').hasMatch(entry.id!) ? ' (${entry.id})' : ''}',
          entry.id!,
          entry.type,
          '',
          entry.count,
          const [],
          entry: entry,
        ),
    ];
    return Column(
      children: [
        Expanded(
          child: items.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    const Text('背包中没有可选物品。'),
                    if (widget.panel.text.trim().isNotEmpty)
                      GameRichText(widget.panel.text, ansiOnly: true),
                  ],
                )
              : _InventoryView(
                  items: items,
                  showCategoryNavigation: false,
                  summary: '选择要给予的物品',
                  inspect: (item) => setState(() => _selected = item),
                  submit: (_) => false,
                  openMenu: (_) {},
                ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            TextButton(
              onPressed: widget.session.backToCatalog,
              child: const Text('返回人物'),
            ),
            TextButton(
              onPressed: () => widget.session.refreshGiveItems(widget.panel),
              child: const Text('刷新背包'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _fieldsView(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (widget.panel.text != _operation.label)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(widget.panel.text),
                ),
              LayoutBuilder(
                builder: (context, box) {
                  final columns = box.maxWidth >= 400 ? 2 : 1;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final p in _operation.parameters)
                        SizedBox(
                          width: (box.maxWidth - (columns - 1) * 10) / columns,
                          child: _field(p),
                        ),
                    ],
                  );
                },
              ),
              if (_operation.confirm && _operation.parameters.isEmpty)
                Text(
                  _operation.confirmationPrompt ?? '确认执行「${_operation.label}」？',
                ),
              if (_operation.confirm && _operation.parameters.isNotEmpty)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('确认执行「${_operation.label}」'),
                  value: _confirmed,
                  onChanged: (value) =>
                      setState(() => _confirmed = value ?? false),
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: widget.session.backToCatalog,
                child: Text(
                  _operation.confirm && _operation.parameters.isEmpty
                      ? widget.session.catalogReturnLabel
                      : '取消',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: widget.session.canSend ? _submit : null,
                child: Text(
                  _operation.confirm && _operation.parameters.isEmpty
                      ? '确认${_operation.label}'
                      : '确定',
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _field(CatalogParameter p) {
    final decoration = InputDecoration(
      labelText: p.name,
      hintText: p.optional ? '可留空' : '填写${p.name}',
      border: const OutlineInputBorder(),
      counterText: '',
      isDense: true,
    );
    if (p.source == CatalogSource.server) {
      final candidates = widget.session.catalogCandidates(p);
      return DropdownButtonFormField<String>(
        isExpanded: true,
        decoration: decoration,
        items: [
          for (final entry in candidates)
            DropdownMenuItem(
              value: entry.id,
              child: Text(
                '${entry.name} (${entry.id})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (value) => _values[p.name] = value ?? '',
        validator: (value) {
          try {
            p.validate(value ?? '', candidates);
            return null;
          } on FormatException catch (error) {
            return error.message;
          }
        },
      );
    }
    if (p.source != CatalogSource.input) {
      return InputDecorator(
        decoration: decoration,
        child: Text(
          p.source == CatalogSource.player
              ? widget.session.ansiPlayerAccount
              : widget.session.room,
        ),
      );
    }
    final input = TextFormField(
      controller: _fields[p.name],
      decoration: decoration,
      maxLength: 256,
      keyboardType: p.kind == CatalogValue.integer
          ? TextInputType.number
          : TextInputType.text,
      validator: (value) {
        try {
          p.validate(value ?? '', const []);
          return null;
        } on FormatException catch (error) {
          return error.message;
        }
      },
    );
    return p.choices.isEmpty
        ? input
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              input,
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final choice in p.choices)
                    OutlinedButton(
                      style: _paperButtonStyle(
                        context,
                        narrow: true,
                        compact: true,
                      ),
                      onPressed: () {
                        _fields[p.name]!.text = choice.id!;
                        _submit();
                      },
                      child: Text(choice.name),
                    ),
                ],
              ),
            ],
          );
  }
}
