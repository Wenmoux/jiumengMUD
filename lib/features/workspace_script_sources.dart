// [INPUT]: 同包 Lua、JavaScript 入口和模块、规则草稿与定义。
// [OUTPUT]: 源码编辑、同步引用规则和保留未修改原文。
// [POS]: 脚本流程的源码编辑分部，不执行或转换扩展代码。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _ScriptSourcesEditing on _ScriptFlowEditorState {
  Future<void> _editSources() async {
    try {
      final javascript = _rules
          .where((rule) => rule.javascript != null)
          .map((rule) => rule.javascript!)
          .firstOrNull;
      if (javascript != null) {
        final edited = await _automationSheet<JavaScriptProgram>(
          context,
          '脚本源码',
          (_) => _JavaScriptSourceEditor(program: javascript),
        );
        if (!mounted || edited == null) return;
        _applySourceEdit(() {
          final updated = [
            for (final rule in _rules)
              rule.javascript == null ? rule : rule.edited(javascript: edited),
          ];
          _rules
            ..clear()
            ..addAll(updated);
          _dirty = true;
          _error = '';
        });
        return;
      }
      final sources = <String, String>{};
      for (final rule in _rules) {
        for (final entry in rule.luaSources.entries) {
          if (sources.containsKey(entry.key) &&
              sources[entry.key] != entry.value) {
            throw const FormatException('同模块源码不一致，请先核对导入文件');
          }
          sources[entry.key] = entry.value;
        }
      }
      final edited = await _automationSheet<({String module, String source})>(
        context,
        '扩展源码',
        (_) => _ScriptSourceEditor(
          sources: sources,
          initialModule: _rules.firstOrNull?.scriptModule ?? 'main',
        ),
      );
      if (!mounted || edited == null || sources[edited.module] == edited.source)
        return;
      final updated = [
        for (final rule in _rules)
          if (rule.luaSources.containsKey(edited.module) ||
              rule.scriptModule == edited.module ||
              rule.manual) ...[
            rule.edited(
              luaSources: {...rule.luaSources, edited.module: edited.source},
            ),
          ] else
            rule,
      ];
      final attached = _rules.any(
        (rule) =>
            rule.luaSources.containsKey(edited.module) ||
            rule.scriptModule == edited.module ||
            rule.manual,
      );
      if (!attached && updated.isNotEmpty) {
        updated[0] = updated.first.edited(
          luaSources: {
            ...updated.first.luaSources,
            edited.module: edited.source,
          },
        );
      }
      _applySourceEdit(() {
        _rules
          ..clear()
          ..addAll(updated);
        _dirty = true;
        _error = '';
      });
    } catch (error) {
      if (mounted) _applySourceEdit(() => _error = _automationError(error));
    }
  }
}

class _JavaScriptSourceEditor extends StatefulWidget {
  const _JavaScriptSourceEditor({required this.program});
  final JavaScriptProgram program;
  @override
  State<_JavaScriptSourceEditor> createState() =>
      _JavaScriptSourceEditorState();
}

class _JavaScriptSourceEditorState extends State<_JavaScriptSourceEditor> {
  late final _source = TextEditingController(text: widget.program.source);
  late final _files = {
    'main.js': widget.program.source,
    ...widget.program.modules,
  };
  String _currentFile = 'main.js';

  void _selectFile(String? name) {
    if (name == null || name == _currentFile) return;
    setState(() {
      _files[_currentFile] = _source.text;
      _currentFile = name;
      _source.text = _files[name]!;
      _error = '';
    });
  }

  late final _definitionDrafts = {...widget.program.definitions};
  late String _namespace = widget.program.definitions.containsKey('my')
      ? 'my'
      : widget.program.definitions.containsKey('com')
      ? 'com'
      : 'my';
  late final _definitions = TextEditingController(
    text: widget.program.definitions[_namespace] ?? '',
  );
  bool _invoke = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _invoke = widget.program.invokeFunction;
  }

  @override
  void dispose() {
    _source.dispose();
    _definitions.dispose();
    super.dispose();
  }

  void _save() {
    try {
      _storeDefinition();
      _files[_currentFile] = _source.text;
      final modules = {..._files}..remove('main.js');
      Navigator.pop(
        context,
        JavaScriptProgram(
          source: _files['main.js']!,
          modules: modules,
          invokeFunction: _invoke,
          definitions: _definitionDrafts,
        ),
      );
    } catch (error) {
      setState(() => _error = _automationError(error));
    }
  }

  void _storeDefinition() {
    if (_definitions.text.trim().isEmpty) {
      _definitionDrafts.remove(_namespace);
    } else {
      _definitionDrafts[_namespace] = _definitions.text;
    }
  }

  void _selectNamespace(String? value) {
    if (value == null || value == _namespace) return;
    _storeDefinition();
    setState(() {
      _namespace = value;
      _definitions.text = _definitionDrafts[value] ?? '';
      _error = '';
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) => ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (_files.length > 1)
                DropdownButtonFormField<String>(
                  initialValue: _currentFile,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '脚本文件',
                    isDense: true,
                  ),
                  items: [
                    for (final name in _files.keys)
                      DropdownMenuItem(
                        value: name,
                        child: Text(name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _selectFile,
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('按函数调用入口'),
                value: _invoke,
                onChanged: (value) => setState(() => _invoke = value),
              ),
              SizedBox(
                height: (constraints.maxHeight * .45)
                    .clamp(120, 340)
                    .toDouble(),
                child: TextField(
                  controller: _source,
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    labelText: 'JavaScript源码',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _namespace,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '定义区域',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'my', child: Text('个人定义（my）')),
                  DropdownMenuItem(value: 'com', child: Text('公共定义（com）')),
                ],
                onChanged: _selectNamespace,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _definitions,
                minLines: 2,
                maxLines: 6,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(
                  labelText: '定义JSON（可选）',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      if (_error.isNotEmpty) _scriptEditorError(_error),
      Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton(onPressed: _save, child: const Text('保存源码')),
      ),
    ],
  );
}

class _ScriptSourceEditor extends StatefulWidget {
  const _ScriptSourceEditor({
    required this.sources,
    required this.initialModule,
  });
  final Map<String, String> sources;
  final String initialModule;

  @override
  State<_ScriptSourceEditor> createState() => _ScriptSourceEditorState();
}

class _ScriptSourceEditorState extends State<_ScriptSourceEditor> {
  late String? _selected = widget.sources.keys.firstOrNull;
  late final _module = TextEditingController(
    text: _selected ?? widget.initialModule,
  );
  late final _source = TextEditingController(
    text: widget.sources[_selected] ?? '',
  );
  String _error = '';

  @override
  void dispose() {
    _module.dispose();
    _source.dispose();
    super.dispose();
  }

  void _select(String? module) => setState(() {
    _selected = module;
    _module.text = module ?? widget.initialModule;
    _source.text = widget.sources[module] ?? '';
    _error = '';
  });

  void _save() {
    final module = _module.text.trim().toLowerCase();
    final source = _source.text;
    if (!ScriptLuaCall.name.hasMatch(module)) {
      setState(() => _error = '模块名须为1至40个字母、数字、下划线或中文');
      return;
    }
    if (source.trim().isEmpty || source.length > 128 * 1024) {
      setState(() => _error = '请填写模块源码，最多128 Ki个字符');
      return;
    }
    if (_selected == null && widget.sources.containsKey(module)) {
      setState(() => _error = '模块已存在，请先选择该模块再编辑');
      return;
    }
    Navigator.pop(context, (module: module, source: source));
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            if (widget.sources.isNotEmpty)
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(_selected),
                      initialValue: _selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '已有模块',
                        isDense: true,
                      ),
                      items: [
                        for (final module in widget.sources.keys)
                          DropdownMenuItem(value: module, child: Text(module)),
                      ],
                      onChanged: _select,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _select(null),
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('新增模块'),
                  ),
                ],
              ),
            TextField(
              controller: _module,
              readOnly: _selected != null,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: '模块名称',
                isDense: true,
              ),
            ),
            const Text('源码随方案保存。修改同模块源码会同步到本方案中引用它的规则。'),
          ],
        ),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _source,
            expands: true,
            minLines: null,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            autocorrect: false,
            enableSuggestions: false,
            style: const TextStyle(fontFamily: 'monospace'),
            decoration: const InputDecoration(
              labelText: '模块源码',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
      ),
      if (_error.isNotEmpty) _scriptEditorError(_error),
      Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton(onPressed: _save, child: const Text('保存源码')),
      ),
    ],
  );
}
