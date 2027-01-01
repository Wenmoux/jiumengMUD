// [INPUT]: CharacterFolioController 当前分栏列表、单条指令校验、模板枚举与区服默认配置。
// [OUTPUT]: 「增改分栏」古风设置弹窗，支持新增自定义分栏、改名改指令改模板、开关显隐、上下调序及一键恢复本服默认。
// [POS]: 人物志自定义分栏编辑界面；变更经由 controller 持久化到当前区服端点。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'package:flutter/foundation.dart' show listEquals;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'character_folio_controller.dart';
import 'character_folio_models.dart';
import 'character_folio_widgets.dart';
import 'jianghu_ui.dart';

Future<void> showCharacterFolioEditor(
  BuildContext context, {
  required CharacterFolioController controller,
}) => showDialog<void>(
  context: context,
  builder: (_) => _CharacterFolioEditorDialog(controller: controller),
);

class _CharacterFolioEditorDialog extends StatefulWidget {
  const _CharacterFolioEditorDialog({required this.controller});

  final CharacterFolioController controller;

  @override
  State<_CharacterFolioEditorDialog> createState() =>
      _CharacterFolioEditorDialogState();
}

class _CharacterFolioEditorDialogState
    extends State<_CharacterFolioEditorDialog> {
  late List<CharacterFolioTab> _initial = widget.controller.tabs;
  late List<CharacterFolioTab> _draft = List.of(_initial);
  int? _editingIndex;

  final _newLabel = TextEditingController();
  final _newCommand = TextEditingController();
  FolioTabTemplate _newTemplate = FolioTabTemplate.attributes;
  String? _formError;
  String? _editError;
  static const _invalidCommand = '请输入单条完整游戏指令，最多 240 字。';

  final _editLabel = TextEditingController();
  final _editSubtitle = TextEditingController();
  final _editCommand = TextEditingController();
  FolioTabTemplate _editTemplate = FolioTabTemplate.attributes;

  @override
  void dispose() {
    _newLabel.dispose();
    _newCommand.dispose();
    _editLabel.dispose();
    _editSubtitle.dispose();
    _editCommand.dispose();
    super.dispose();
  }

  void _startEdit(int index) {
    final tab = _draft[index];
    setState(() {
      _editingIndex = _editingIndex == index ? null : index;
      _editError = null;
      _editLabel.text = tab.label;
      _editSubtitle.text = tab.subtitle;
      _editCommand.text = tab.command;
      _editTemplate = tab.template;
    });
  }

  void _commitEdit(int index) {
    final label = _editLabel.text.trim();
    final cmd = _editCommand.text.trim();
    if (label.isEmpty || !CharacterFolioTab.validCommand(_editCommand.text)) {
      setState(() => _editError = label.isEmpty ? '请填写分栏名称。' : _invalidCommand);
      return;
    }
    final sub = _editSubtitle.text.trim();
    setState(() {
      _draft[index] = _draft[index].copyWith(
        label: label.length > 12 ? label.substring(0, 12) : label,
        subtitle: sub.isEmpty
            ? cmd.split(RegExp(r'\s+')).first
            : (sub.length > 16 ? sub.substring(0, 16) : sub),
        command: cmd,
        template: _editTemplate,
      );
      _editingIndex = null;
    });
  }

  void _addCustomTab() {
    final label = _newLabel.text.trim();
    final cmd = _newCommand.text.trim();
    if (label.isEmpty || cmd.isEmpty) {
      setState(() => _formError = '请填写分栏名称与绑定指令（如 天赋 / talent）。');
      return;
    }
    if (!CharacterFolioTab.validCommand(_newCommand.text)) {
      setState(() => _formError = _invalidCommand);
      return;
    }
    final id = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final sub = cmd.split(RegExp(r'\s+')).first;
    setState(() {
      _formError = null;
      _draft.add(
        CharacterFolioTab(
          id: id,
          label: label.length > 12 ? label.substring(0, 12) : label,
          subtitle: sub.length > 16 ? sub.substring(0, 16) : sub,
          command: cmd,
          template: _newTemplate,
          enabled: true,
          builtin: false,
        ),
      );
      _newLabel.clear();
      _newCommand.clear();
    });
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _draft.length) return;
    setState(() {
      final item = _draft.removeAt(index);
      _draft.insert(target, item);
      if (_editingIndex == index) {
        _editingIndex = target;
      } else if (_editingIndex == target) {
        _editingIndex = index;
      }
    });
  }

  Future<void> _save() async {
    final editing = _editingIndex;
    if (editing != null) {
      _commitEdit(editing);
      if (_editingIndex != null) return;
    }
    final tabs = _draft.where((tab) => tab.command.isNotEmpty).toList();
    if (tabs.isNotEmpty && !listEquals(_draft, _initial)) {
      await widget.controller.updateTabs(tabs);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _resetDefaults() async {
    await widget.controller.resetDefaultTabs();
    if (!mounted) return;
    setState(() {
      _initial = widget.controller.tabs;
      _draft = List.of(_initial);
      _editingIndex = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = FolioPalette.of(context);
    final size = MediaQuery.sizeOf(context);
    final maxWidth = size.width < 560 ? size.width - 20 : 520.0;
    final maxHeight = size.height * 0.86;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        child: Container(
          decoration: BoxDecoration(
            color: p.page,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: p.vermilion.withValues(alpha: p.dark ? .65 : .72),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .35),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部题签
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
                decoration: BoxDecoration(
                  color: p.pageTint,
                  border: Border(
                    bottom: BorderSide(color: p.line.withValues(alpha: .9)),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            '自定义人物分栏',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                              fontFamilyFallback: Jianghu.serif,
                            ),
                          ),
                          Text(
                            '管理分栏指令、模板与显示顺序（按当前区服独立保存）',
                            style: TextStyle(fontSize: 11, color: p.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: '关闭',
                      icon: Icon(Icons.close, size: 18, color: p.muted),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    for (var i = 0; i < _draft.length; i++) ...[
                      _tabRow(i, _draft[i], p),
                      const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 4),
                    _addCard(p),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(
                  color: p.pageTint,
                  border: Border(
                    top: BorderSide(color: p.line.withValues(alpha: .9)),
                  ),
                ),
                child: Row(
                  children: [
                    TextButton.icon(
                      onPressed: _resetDefaults,
                      icon: Icon(Icons.restore, size: 15, color: p.muted),
                      label: Text(
                        '恢复本服默认',
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text('取消', style: TextStyle(color: p.muted)),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      key: const ValueKey('folio-editor-save'),
                      onPressed: _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: p.bamboo,
                        foregroundColor: const Color(0xfffaf6ec),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                      child: const Text('保存并生效'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabRow(int index, CharacterFolioTab tab, FolioPalette p) {
    final editing = _editingIndex == index;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: editing
              ? p.bamboo
              : p.line.withValues(alpha: p.dark ? .82 : .95),
          width: editing ? 1.2 : 0.9,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: index > 0 ? () => _move(index, -1) : null,
                    child: Icon(
                      Icons.keyboard_arrow_up,
                      size: 16,
                      color: index > 0 ? p.muted : p.line,
                    ),
                  ),
                  InkWell(
                    onTap: index < _draft.length - 1
                        ? () => _move(index, 1)
                        : null,
                    child: Icon(
                      Icons.keyboard_arrow_down,
                      size: 16,
                      color: index < _draft.length - 1 ? p.muted : p.line,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Text(
                          tab.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                            fontFamilyFallback: Jianghu.serif,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: p.bambooSoft,
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            tab.command,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: p.bamboo,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${tab.template.label}${tab.builtin ? ' · 默认' : ' · 自定义'}',
                      style: TextStyle(fontSize: 10.5, color: p.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '编辑分栏',
                onPressed: () => _startEdit(index),
                icon: Icon(
                  editing ? Icons.expand_less : Icons.edit_outlined,
                  size: 16,
                  color: p.muted,
                ),
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 30,
                ),
                padding: EdgeInsets.zero,
              ),
              if (!tab.builtin || _draft.length > 1)
                IconButton(
                  tooltip: '删除分栏',
                  onPressed: _draft.length <= 1
                      ? null
                      : () => setState(() {
                          _draft.removeAt(index);
                          final editing = _editingIndex;
                          if (editing == index) {
                            _editingIndex = null;
                          } else if (editing != null && editing > index) {
                            _editingIndex = editing - 1;
                          }
                        }),
                  icon: Icon(
                    Icons.delete_outline,
                    size: 16,
                    color: _draft.length <= 1 ? p.line : p.vermilion,
                  ),
                  constraints: const BoxConstraints.tightFor(
                    width: 30,
                    height: 30,
                  ),
                  padding: EdgeInsets.zero,
                ),
              Switch(
                value: tab.enabled,
                activeThumbColor: p.bamboo,
                onChanged: (v) {
                  if (!v && _draft.where((t) => t.enabled).length <= 1) return;
                  setState(() => _draft[index] = tab.copyWith(enabled: v));
                },
              ),
            ],
          ),
          if (editing) ...[
            Divider(height: 14, color: p.line.withValues(alpha: .7)),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: TextField(
                    controller: _editLabel,
                    decoration: const InputDecoration(
                      labelText: '栏名',
                      isDense: true,
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _editSubtitle,
                    decoration: const InputDecoration(
                      labelText: '副标',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: TextField(
                    controller: _editCommand,
                    decoration: InputDecoration(
                      errorText: _editError,
                      labelText: '绑定指令',
                      isDense: true,
                    ),
                  ),
                ),
                Expanded(
                  child: DropdownButtonFormField<FolioTabTemplate>(
                    initialValue: _editTemplate,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '渲染模板',
                      isDense: true,
                    ),
                    items: [
                      for (final t in FolioTabTemplate.values)
                        DropdownMenuItem(value: t, child: Text(t.label)),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _editTemplate = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                onPressed: () => _commitEdit(index),
                child: const Text('应用修改'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _addCard(FolioPalette p) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: p.card,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: p.bamboo.withValues(alpha: .48)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        Text(
          '+ 新增自定义分栏',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.bamboo,
            fontFamilyFallback: Jianghu.serif,
          ),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('folio-new-label'),
                controller: _newLabel,
                decoration: const InputDecoration(
                  labelText: '栏名',
                  hintText: '如 天赋 / 经脉',
                  isDense: true,
                ),
              ),
            ),
            Expanded(
              child: TextField(
                key: const ValueKey('folio-new-command'),
                controller: _newCommand,
                decoration: const InputDecoration(
                  labelText: '绑定指令',
                  hintText: '如 talent / score2',
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: DropdownButtonFormField<FolioTabTemplate>(
                initialValue: _newTemplate,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '渲染模板',
                  isDense: true,
                ),
                items: [
                  for (final t in FolioTabTemplate.values)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _newTemplate = v);
                },
              ),
            ),
            FilledButton(
              key: const ValueKey('folio-new-add'),
              onPressed: _addCustomTab,
              style: FilledButton.styleFrom(
                backgroundColor: p.vermilion,
                foregroundColor: const Color(0xfffaf6ec),
              ),
              child: const Text('添卷'),
            ),
          ],
        ),
        if (_formError != null)
          Text(_formError!, style: TextStyle(fontSize: 11, color: p.vermilion)),
      ],
    ),
  );
}
