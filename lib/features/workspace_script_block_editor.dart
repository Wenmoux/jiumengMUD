// [INPUT]: 嵌套脚本原文、所属模块、嵌套层级和步骤编辑器。
// [OUTPUT]: 保留原文的嵌套步骤草稿与外层提交。
// [POS]: 脚本条件、循环和分支的子步骤编辑页，不独立运行脚本。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _ScriptBlockEditor extends StatefulWidget {
  const _ScriptBlockEditor({
    required this.initial,
    required this.module,
    required this.depth,
  });
  final String initial, module;
  final int depth;

  @override
  State<_ScriptBlockEditor> createState() => _ScriptBlockEditorState();
}

class _ScriptBlockEditorState extends State<_ScriptBlockEditor> {
  late final _controller = TextEditingController(text: widget.initial);
  String _error = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: _ScriptStepList(
          controller: _controller,
          module: widget.module,
          depth: widget.depth,
          changed: () {
            if (_error.isNotEmpty) setState(() => _error = '');
          },
        ),
      ),
      if (_error.isNotEmpty) _scriptEditorError(_error),
      Padding(
        padding: const EdgeInsets.all(8),
        child: FilledButton(
          onPressed: () {
            try {
              if (widget.depth == 0) {
                ScriptProgram.compile(widget.module, _controller.text);
              } else {
                scriptStatements(_controller.text);
              }
              Navigator.pop(context, _controller.text);
            } on FormatException catch (error) {
              setState(() => _error = error.message);
            }
          },
          child: const Text('应用步骤'),
        ),
      ),
    ],
  );
}
