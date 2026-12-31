// [INPUT]: 按钮名称、单行指令或多行 名称,指令 草稿。
// [OUTPUT]: 自动识别的直接指令或子列表；手动模式消除歧义。
// [POS]: 分类编辑器的添加表单，只返回草稿，不存盘或发送命令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _AnsiButtonEditor extends StatefulWidget {
  const _AnsiButtonEditor();
  @override
  State<_AnsiButtonEditor> createState() => _AnsiButtonEditorState();
}

class _AnsiButtonEditorState extends State<_AnsiButtonEditor> {
  final name = TextEditingController();
  final source = TextEditingController();
  AnsiButtonMode mode = AnsiButtonMode.automatic;
  String? error;

  @override
  void dispose() {
    name.dispose();
    source.dispose();
    super.dispose();
  }

  void _add() {
    try {
      Navigator.pop(
        context,
        parseAnsiButtonDraft(name.text, source.text, mode: mode),
      );
    } on FormatException catch (exception) {
      setState(() => error = exception.message.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 520,
        maxHeight:
            (MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom -
                    48)
                .clamp(140, 570),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('添加指令或列表按钮', style: TextStyle(fontSize: 18)),
            const SizedBox(height: 10),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<AnsiButtonMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: AnsiButtonMode.automatic,
                          label: Text('自动'),
                        ),
                        ButtonSegment(
                          value: AnsiButtonMode.command,
                          label: Text('指令'),
                        ),
                        ButtonSegment(
                          value: AnsiButtonMode.list,
                          label: Text('列表'),
                        ),
                      ],
                      selected: {mode},
                      onSelectionChanged: (value) =>
                          setState(() => mode = value.single),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('ansi-button-name'),
                      controller: name,
                      decoration: const InputDecoration(
                        labelText: '按钮名称',
                        hintText: '我的背包 / 我的地点',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('ansi-button-content'),
                      controller: source,
                      minLines: 4,
                      maxLines: 7,
                      decoration: const InputDecoration(
                        labelText: '指令或列表内容',
                        hintText: '我的背包,I\n\n或填写列表，每行一个条目：\n地点一,fly changan\n地点二,fly kaifeng',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '自动：单行执行指令，多行打开列表。单行“名称,指令”可省略按钮名称；只有一项的列表请选择“列表”。',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                FilledButton(
                  key: const ValueKey('ansi-confirm-add-button'),
                  onPressed: _add,
                  child: const Text('添加'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
