/*
 * [INPUT]: MudChromePalette、弹窗标题、说明文案与操作项。
 * [OUTPUT]: V2 统一弹窗组件库（确认、输入、单选、多选、列表、结果、错误、权限、命令编辑与服务端弹窗）。
 * [POS]: 遵循《旧梦 MUD V2 UI 设计说明》第 8 节，禁止危险操作仅使用“是/否”。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'package:flutter/material.dart';

import '../events.dart';
import '../protocol.dart';
import 'mud_v2_workspace.dart';

class MudDialogShell extends StatelessWidget {
  const MudDialogShell({
    super.key,
    required this.palette,
    required this.title,
    required this.content,
    required this.actions,
    this.subtitle,
    this.icon,
    this.danger = false,
    this.maxWidth = 480,
  });

  final MudChromePalette palette;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool danger;
  final double maxWidth;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final accent = danger ? palette.danger : palette.accent;
    return Dialog(
      backgroundColor: palette.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(3),
        side: BorderSide(
          color: danger ? palette.danger : palette.lineStrong,
          width: danger ? 1.4 : 1,
        ),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 11, 10, 10),
              decoration: BoxDecoration(
                color: palette.panelHeader,
                border: Border(bottom: BorderSide(color: palette.line)),
              ),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 17, color: accent),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: accent,
                            fontFamilyFallback: MudChromePalette.serifFallback,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              subtitle!,
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 11,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, size: 17, color: palette.muted),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: content,
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                color: palette.panelHeader,
                border: Border(top: BorderSide(color: palette.line)),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 6,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> showMudConfirmDialog(
  BuildContext context, {
  required MudChromePalette palette,
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = '取消',
  bool danger = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => MudDialogShell(
      palette: palette,
      title: title,
      icon: danger ? Icons.warning_amber_outlined : Icons.help_outline,
      danger: danger,
      content: Text(
        message,
        style: TextStyle(color: palette.ink, fontSize: 13, height: 1.55),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          autofocus: true,
          style: FilledButton.styleFrom(
            backgroundColor: danger ? palette.danger : palette.accent,
            foregroundColor: palette.toolbar,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

Future<String?> showMudInputDialog(
  BuildContext context, {
  required MudChromePalette palette,
  required String title,
  required String fieldLabel,
  String initialValue = '',
  String hintText = '',
  String confirmLabel = '保存',
  int maxLines = 1,
}) async {
  final controller = TextEditingController(text: initialValue);
  try {
    return await showDialog<String>(
      context: context,
      builder: (ctx) => MudDialogShell(
        palette: palette,
        title: title,
        icon: Icons.edit_outlined,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              fieldLabel,
              style: TextStyle(
                color: palette.muted,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: controller,
              autofocus: true,
              minLines: maxLines,
              maxLines: maxLines == 1 ? 1 : maxLines + 4,
              style: TextStyle(
                color: palette.ink,
                fontFamily: maxLines > 1 ? 'monospace' : null,
                fontSize: 13,
              ),
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: TextStyle(color: palette.faint, fontSize: 12),
                filled: true,
                fillColor: palette.terminal,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3),
                  borderSide: BorderSide(color: palette.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3),
                  borderSide: BorderSide(color: palette.accent, width: 1.4),
                ),
              ),
              onSubmitted: maxLines == 1
                  ? (v) => Navigator.of(ctx).pop(v)
                  : null,
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: palette.toolbar,
            ),
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }
}

Future<T?> showMudSingleSelectDialog<T>(
  BuildContext context, {
  required MudChromePalette palette,
  required String title,
  required List<(T value, String label, String? subtitle)> options,
  T? selected,
}) {
  return showDialog<T>(
    context: context,
    builder: (ctx) => MudDialogShell(
      palette: palette,
      title: title,
      icon: Icons.radio_button_checked,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in options)
            ListTile(
              dense: true,
              selected: item.$1 == selected,
              selectedTileColor: palette.accentSoft,
              leading: Icon(
                item.$1 == selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 18,
                color: item.$1 == selected ? palette.accent : palette.muted,
              ),
              title: Text(
                item.$2,
                style: TextStyle(color: palette.ink, fontSize: 13),
              ),
              subtitle: item.$3 == null
                  ? null
                  : Text(
                      item.$3!,
                      style: TextStyle(color: palette.muted, fontSize: 11),
                    ),
              onTap: () => Navigator.of(ctx).pop(item.$1),
            ),
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('返回'),
        ),
      ],
    ),
  );
}

Future<Set<T>?> showMudMultiSelectDialog<T>(
  BuildContext context, {
  required MudChromePalette palette,
  required String title,
  required List<(T value, String label)> options,
  required Set<T> initialSelected,
}) {
  final current = Set<T>.from(initialSelected);
  return showDialog<Set<T>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => MudDialogShell(
        palette: palette,
        title: title,
        icon: Icons.checklist,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in options)
              CheckboxListTile(
                dense: true,
                value: current.contains(item.$1),
                activeColor: palette.accent,
                title: Text(
                  item.$2,
                  style: TextStyle(color: palette.ink, fontSize: 13),
                ),
                onChanged: (checked) {
                  setState(() {
                    if (checked == true) {
                      current.add(item.$1);
                    } else {
                      current.remove(item.$1);
                    }
                  });
                },
              ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: palette.toolbar,
            ),
            onPressed: () => Navigator.of(ctx).pop(current),
            child: const Text('确定'),
          ),
        ],
      ),
    ),
  );
}

Future<void> showMudErrorDialog(
  BuildContext context, {
  required MudChromePalette palette,
  required String title,
  required String message,
  VoidCallback? onRetry,
  VoidCallback? onOpenConfig,
  VoidCallback? onStopTask,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => MudDialogShell(
      palette: palette,
      title: title,
      icon: Icons.error_outline,
      danger: true,
      content: SelectableText(
        message,
        style: TextStyle(
          color: palette.ink,
          fontFamily: 'monospace',
          fontSize: 12.5,
          height: 1.5,
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('返回'),
        ),
        if (onStopTask != null)
          OutlinedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              onStopTask();
            },
            child: const Text('停止任务'),
          ),
        if (onOpenConfig != null)
          OutlinedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              onOpenConfig();
            },
            child: const Text('打开配置'),
          ),
        if (onRetry != null)
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: palette.toolbar,
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              onRetry();
            },
            child: const Text('重试'),
          ),
      ],
    ),
  );
}

Future<void> showMudResultDialog(
  BuildContext context, {
  required MudChromePalette palette,
  required String title,
  required String body,
  bool success = true,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => MudDialogShell(
      palette: palette,
      title: title,
      icon: success ? Icons.check_circle_outline : Icons.info_outline,
      content: SelectableText(
        body,
        style: TextStyle(color: palette.ink, fontSize: 13, height: 1.55),
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: palette.toolbar,
          ),
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

Future<void> showMudPermissionDialog(
  BuildContext context, {
  required MudChromePalette palette,
  required String pluginName,
  required List<String> permissions,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => MudDialogShell(
      palette: palette,
      title: '插件权限 · $pluginName',
      subtitle: '插件在当前会话隔离沙盒内运行，不能跨会话读写状态。',
      icon: Icons.verified_user_outlined,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final perm in permissions)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.check, size: 15, color: palette.secondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      perm,
                      style: TextStyle(color: palette.ink, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: palette.toolbar,
          ),
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

Future<MudCommand?> showMudCommandEditorDialog(
  BuildContext context, {
  required MudChromePalette palette,
  required String title,
  MudCommand? initial,
  String defaultGroup = '自定',
}) async {
  final labelCtrl = TextEditingController(text: initial?.label ?? '');
  final cmdCtrl = TextEditingController(text: initial?.command ?? '');
  final groupCtrl = TextEditingController(text: initial?.group ?? defaultGroup);
  var confirm = initial?.confirm ?? false;
  try {
    return await showDialog<MudCommand>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => MudDialogShell(
          palette: palette,
          title: title,
          icon: Icons.bolt_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '显示名称',
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: labelCtrl,
                autofocus: true,
                style: TextStyle(color: palette.ink, fontSize: 13),
                decoration: InputDecoration(
                  hintText: '例如：打坐、回城、状态',
                  isDense: true,
                  filled: true,
                  fillColor: palette.terminal,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '发送命令',
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: cmdCtrl,
                style: TextStyle(
                  color: palette.ink,
                  fontFamily: 'monospace',
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  hintText: '例如：score 或 dazuo 50',
                  isDense: true,
                  filled: true,
                  fillColor: palette.terminal,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '分组名称',
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: groupCtrl,
                style: TextStyle(color: palette.ink, fontSize: 13),
                decoration: InputDecoration(
                  hintText: '常用指令 / 技能相关 / 自定',
                  isDense: true,
                  filled: true,
                  fillColor: palette.terminal,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '发送前二次确认',
                  style: TextStyle(color: palette.ink, fontSize: 12.5),
                ),
                value: confirm,
                onChanged: (v) => setState(() => confirm = v),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.toolbar,
              ),
              onPressed: () {
                final label = labelCtrl.text.trim();
                final cmd = cmdCtrl.text.trim();
                if (label.isEmpty || cmd.isEmpty) return;
                Navigator.of(ctx).pop(
                  MudCommand(
                    id:
                        initial?.id ??
                        'custom_${DateTime.now().microsecondsSinceEpoch}',
                    label: label,
                    command: cmd,
                    group: groupCtrl.text.trim().isEmpty
                        ? defaultGroup
                        : groupCtrl.text.trim(),
                    confirm: confirm,
                  ),
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  } finally {
    labelCtrl.dispose();
    cmdCtrl.dispose();
    groupCtrl.dispose();
  }
}

List<MudCatalogEntry> _mudCatalogEntries(
  MudSnapshot? snapshot, {
  String key = '',
  String source = '',
  String query = '',
}) {
  if (snapshot == null) return const [];
  final normalizedKey = key.trim().toLowerCase();
  final normalizedSource = source.trim().toLowerCase();
  Iterable<MudCatalogEntry> entries = const [];
  if (normalizedSource == 'inventory' ||
      normalizedKey == 'inventory' ||
      normalizedKey == 'items') {
    entries = [
      for (final item in snapshot.inventory)
        MudCatalogEntry(
          id: item.id,
          label: item.name,
          subtitle: item.count > 1 ? '数量 ×${item.count}' : item.category,
          kind: item.category,
          fields: item.fields,
        ),
    ];
  } else if (normalizedSource == 'players' ||
      normalizedSource == 'entities' ||
      normalizedKey == 'players' ||
      normalizedKey == 'room_entities' ||
      normalizedKey == '_scene_objects') {
    entries = [
      for (final item in snapshot.roomEntities)
        MudCatalogEntry(
          id: item.id,
          label: item.name,
          subtitle: item.status,
          kind: item.kind,
          disabled: item.isSelf,
          fields: item.fields,
        ),
    ];
  } else if (normalizedSource == 'commands' ||
      normalizedKey == 'commands' ||
      normalizedKey == 'shortcuts') {
    entries = [
      for (final item in snapshot.quickCommands)
        MudCatalogEntry(
          id: item.command,
          label: item.label,
          subtitle: item.group,
          command: item.command,
        ),
    ];
  } else if (key.trim().isNotEmpty) {
    entries =
        snapshot.catalogs[key.trim()] ??
        snapshot.catalogs.entries
            .firstWhere(
              (entry) => entry.key.toLowerCase() == normalizedKey,
              orElse: () => const MapEntry('', <MudCatalogEntry>[]),
            )
            .value;
  }
  final normalizedQuery = query.trim().toLowerCase();
  final filtered = normalizedQuery.isEmpty
      ? entries
      : entries.where(
          (entry) => '${entry.id} ${entry.label} ${entry.subtitle}'
              .toLowerCase()
              .contains(normalizedQuery),
        );
  return List<MudCatalogEntry>.unmodifiable(
    filtered.where((entry) => entry.id.trim().isNotEmpty),
  );
}

Future<MudCatalogEntry?> showMudCatalogPicker(
  BuildContext context, {
  required MudChromePalette palette,
  required String title,
  required List<MudCatalogEntry> entries,
}) {
  final search = TextEditingController();
  return showDialog<MudCatalogEntry>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final query = search.text.trim().toLowerCase();
        final visible = query.isEmpty
            ? entries
            : entries
                  .where(
                    (entry) => '${entry.id} ${entry.label} ${entry.subtitle}'
                        .toLowerCase()
                        .contains(query),
                  )
                  .toList(growable: false);
        return MudDialogShell(
          palette: palette,
          title: '选择$title',
          icon: Icons.list_alt_outlined,
          maxWidth: 560,
          content: SizedBox(
            height: visible.length > 8 ? 420 : (visible.length * 48.0 + 92),
            child: Column(
              children: [
                TextField(
                  controller: search,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: '搜索名称或编号',
                    filled: true,
                    fillColor: palette.terminal,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: visible.isEmpty
                      ? Center(
                          child: Text(
                            '没有匹配项',
                            style: TextStyle(color: palette.muted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: visible.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: palette.line),
                          itemBuilder: (context, index) {
                            final entry = visible[index];
                            return ListTile(
                              dense: true,
                              enabled: !entry.disabled,
                              title: Text(entry.label),
                              subtitle: Text(
                                entry.subtitle.isEmpty
                                    ? entry.id
                                    : '${entry.id} · ${entry.subtitle}',
                              ),
                              onTap: entry.disabled
                                  ? null
                                  : () => Navigator.of(ctx).pop(entry),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('返回'),
            ),
          ],
        );
      },
    ),
  ).whenComplete(search.dispose);
}

Future<List<MudCommand>> showMudServerPopupDialog(
  BuildContext context, {
  required MudChromePalette palette,
  required MudPopup popup,
  MudSnapshot? snapshot,
}) {
  final inputMarker = popup.text.indexOf(r'$txt#');
  final hasInput = inputMarker >= 0;
  final hasConfirmation = popup.confirmationOrders.isNotEmpty;
  final commandMarker = hasInput
      ? popup.text.lastIndexOf(r'$zj#', inputMarker)
      : -1;
  final inputTemplate = hasInput
      ? popup.text
            .substring(
              commandMarker >= 0 ? commandMarker + r'$zj#'.length : 0,
              inputMarker,
            )
            .trim()
      : '';
  final displayText = hasInput
      ? popup.text
            .substring(0, commandMarker >= 0 ? commandMarker : inputMarker)
            .trim()
      : popup.text;
  final inputController = TextEditingController();
  final quantityController = TextEditingController(
    text: '${popup.quantityInitial < 1 ? 1 : popup.quantityInitial}',
  );
  final fieldControllers = <String, TextEditingController>{
    for (final field in popup.fields)
      field.id: TextEditingController(text: field.initialValue),
  };
  final catalogLabels = <String, String>{};
  final hasStructuredFields = popup.fields.isNotEmpty;
  var actionPath = <MudCommand>[];
  return showDialog<List<MudCommand>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final activeActions = actionPath.isEmpty
            ? popup.actions
            : actionPath.last.popup?.actions ?? const <MudCommand>[];
        final activeTitle = actionPath.isEmpty
            ? popup.title
            : '${popup.title.isEmpty ? '江湖提示' : popup.title} · ${actionPath.map((item) => item.label).join(' · ')}';
        return MudDialogShell(
          palette: palette,
          title: activeTitle.isEmpty ? '江湖提示' : activeTitle,
          icon: Icons.mail_outline,
          maxWidth: 520,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(
                displayText.isEmpty ? '服务端未返回正文内容。' : displayText,
                style: TextStyle(
                  color: palette.ink,
                  fontFamily: 'monospace',
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              if (popup.kind == 'meridians') ...[
                const SizedBox(height: 12),
                _MudMeridianPopupView(
                  palette: palette,
                  data: popup.data,
                ),
              ],
              if (hasInput) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: inputController,
                  autofocus: true,
                  maxLines: popup.kind == 'input' ? 4 : 1,
                  onChanged: (_) => setModalState(() {}),
                  style: TextStyle(
                    color: palette.ink,
                    fontFamily: 'monospace',
                    fontSize: 13,
                  ),
                  decoration: InputDecoration(
                    labelText: '请输入内容',
                    filled: true,
                    fillColor: palette.terminal,
                    border: OutlineInputBorder(
                      borderSide: BorderSide(color: palette.line),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
              if (hasStructuredFields) ...[
                for (final field in popup.fields) ...[
                  const SizedBox(height: 10),
                  Builder(
                    builder: (context) {
                      final catalogEntries = _mudCatalogEntries(
                        snapshot,
                        key: field.catalogKey,
                        source: field.source,
                        query: field.query,
                      );
                      if (catalogEntries.isNotEmpty) {
                        return TextField(
                          controller: fieldControllers[field.id],
                          readOnly: true,
                          onTap: () async {
                            final selected = await showMudCatalogPicker(
                              ctx,
                              palette: palette,
                              title: field.label,
                              entries: catalogEntries,
                            );
                            if (selected == null) return;
                            fieldControllers[field.id]!.text = selected.id;
                            catalogLabels[field.id] = selected.label;
                            setModalState(() {});
                          },
                          decoration: InputDecoration(
                            labelText: field.label,
                            helperText:
                                catalogLabels[field.id] ??
                                '点击选择${catalogEntries.length}项',
                            suffixIcon: const Icon(Icons.list_alt_outlined),
                            filled: true,
                            fillColor: palette.terminal,
                          ),
                        );
                      }
                      if (field.kind == 'choice' && field.options.isNotEmpty) {
                        return DropdownButtonFormField<String>(
                          initialValue: fieldControllers[field.id]!.text.isEmpty
                              ? null
                              : fieldControllers[field.id]!.text,
                          items: [
                            for (final option in field.options)
                              DropdownMenuItem(
                                value: option.id,
                                enabled: !option.disabled,
                                child: Text(option.label),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              fieldControllers[field.id]!.text = value;
                              setModalState(() {});
                            }
                          },
                          decoration: InputDecoration(
                            labelText: field.label,
                            filled: true,
                            fillColor: palette.terminal,
                          ),
                        );
                      }
                      return TextField(
                        controller: fieldControllers[field.id],
                        keyboardType: field.kind == 'number'
                            ? TextInputType.number
                            : TextInputType.text,
                        maxLines: field.kind == 'message' ? 5 : 1,
                        maxLength: field.maxLength,
                        obscureText: field.kind == 'password',
                        onChanged: (_) => setModalState(() {}),
                        style: TextStyle(
                          color: palette.ink,
                          fontFamily: field.kind == 'number'
                              ? 'monospace'
                              : null,
                        ),
                        decoration: InputDecoration(
                          labelText: field.label,
                          hintText: field.min == null && field.max == null
                              ? null
                              : '${field.min ?? ''} 至 ${field.max ?? ''}',
                          filled: true,
                          fillColor: palette.terminal,
                        ),
                      );
                    },
                  ),
                ],
              ],
              if (!hasConfirmation &&
                  !hasInput &&
                  (activeActions.isNotEmpty ||
                      (actionPath.isEmpty && popup.options.isNotEmpty))) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: palette.line),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.start,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (actionPath.isNotEmpty)
                      _mudPopupActionButton(
                        palette,
                        label: '返回上级',
                        enabled: true,
                        onPressed: () => setModalState(
                          () => actionPath = actionPath.sublist(
                            0,
                            actionPath.length - 1,
                          ),
                        ),
                      ),
                    for (final action in activeActions)
                      _mudPopupActionButton(
                        palette,
                        label: action.label,
                        enabled: action.visible,
                        onPressed: action.popup?.actions.isNotEmpty == true
                            ? () => setModalState(
                                () => actionPath = [...actionPath, action],
                              )
                            : () => Navigator.of(ctx).pop([
                                MudCommand(
                                  id: action.id,
                                  label: action.label,
                                  command: _expandMudPopupTemplate(
                                    action.command,
                                    fieldControllers,
                                  ),
                                  group: action.group,
                                  icon: action.icon,
                                  action: action.action,
                                  confirm: action.confirm,
                                  visible: action.visible,
                                ),
                              ]),
                      ),
                    if (actionPath.isEmpty)
                      for (final option in popup.options)
                        _mudPopupActionButton(
                          palette,
                          label: option.label,
                          enabled: !option.disabled,
                          onPressed: () => Navigator.of(ctx).pop([
                            MudCommand(
                              id: 'popup_option_${option.id}',
                              label: option.label,
                              command: _expandMudPopupTemplate(
                                option.command ?? option.id,
                                fieldControllers,
                              ),
                            ),
                          ]),
                        ),
                  ],
                ),
              ],
              if (hasConfirmation && popup.quantity) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: quantityController,
                  keyboardType: TextInputType.number,
                  style: TextStyle(color: palette.ink, fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    labelText: '数量',
                    filled: true,
                    fillColor: palette.terminal,
                    border: OutlineInputBorder(
                      borderSide: BorderSide(color: palette.line),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (hasConfirmation)
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop([
                  if (popup.cancelCommand != null)
                    MudCommand(
                      id: 'popup_cancel',
                      label: '取消',
                      command: popup.cancelCommand!,
                    ),
                ]),
                child: const Text('取消'),
              ),
            if (!hasConfirmation && popup.cancelCommand != null)
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop([
                  MudCommand(
                    id: 'popup_cancel',
                    label: '结束',
                    command: popup.cancelCommand!,
                  ),
                ]),
                child: const Text('结束'),
              ),
            if (hasInput)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.toolbar,
                ),
                onPressed: inputController.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(ctx).pop([
                        MudCommand(
                          id: 'popup_input',
                          label: '提交输入',
                          command: _expandMudPopupTemplate(
                            '$inputTemplate${inputController.text}',
                            fieldControllers,
                          ),
                        ),
                      ]),
                child: const Text('提交'),
              ),
            if (hasConfirmation)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.toolbar,
                ),
                onPressed: () {
                  final quantity = int.tryParse(quantityController.text.trim());
                  if (popup.quantity && (quantity == null || quantity < 1)) {
                    return;
                  }
                  Navigator.of(ctx).pop([
                    for (final order in popup.confirmationOrders)
                      MudCommand(
                        id: 'popup_confirm',
                        label: '确认',
                        command: popup.quantity
                            ? order.replaceAll(r'$N', '$quantity')
                            : order,
                      ),
                  ]);
                },
                child: const Text('确认'),
              ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.toolbar,
              ),
              onPressed: () => Navigator.of(ctx).pop(const <MudCommand>[]),
              child: const Text('返回'),
            ),
          ],
        );
      },
    ),
  ).then((value) => value ?? const <MudCommand>[]).whenComplete(() {
    inputController.dispose();
    quantityController.dispose();
    for (final controller in fieldControllers.values) {
      controller.dispose();
    }
  });
}

class _MudMeridianPopupView extends StatelessWidget {
  const _MudMeridianPopupView({required this.palette, required this.data});

  final MudChromePalette palette;
  final Map<String, Object?> data;

  @override
  Widget build(BuildContext context) {
    final rawMeridians = data['meridians'];
    final rawBonuses = data['meridianBonuses'];
    final meridians = rawMeridians is List ? rawMeridians : const [];
    final bonuses = rawBonuses is List ? rawBonuses : const [];
    if (meridians.isEmpty && bonuses.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.terminal,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '经脉结构',
            style: TextStyle(
              color: palette.accent,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          for (final raw in meridians)
            if (raw is Map) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${raw['name'] ?? '经脉'}',
                      style: TextStyle(color: palette.ink, fontSize: 12),
                    ),
                  ),
                  Text(
                    '${raw['opened'] ?? 0}/${raw['total'] ?? 0}',
                    style: TextStyle(
                      color: palette.secondary,
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final point in raw['points'] is List
                      ? raw['points'] as List
                      : const [])
                    if (point is Map)
                      _MudMeridianPoint(
                        palette: palette,
                        name: '${point['name'] ?? ''}',
                        opened: point['opened'] == true,
                      ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          for (final raw in bonuses)
            if (raw is Map)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${raw['name'] ?? ''}：${raw['value'] ?? ''}',
                  style: TextStyle(color: palette.ink, fontSize: 12),
                ),
              ),
        ],
      ),
    );
  }
}

class _MudMeridianPoint extends StatelessWidget {
  const _MudMeridianPoint({
    required this.palette,
    required this.name,
    required this.opened,
  });

  final MudChromePalette palette;
  final String name;
  final bool opened;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: opened ? palette.accentSoft : palette.panel,
        border: Border.all(color: opened ? palette.accent : palette.line),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        name,
        style: TextStyle(
          color: opened ? palette.accent : palette.muted,
          fontSize: 11,
        ),
      ),
    );
  }
}

Future<List<MudCommand>> showMudCommandInteractionDialog(
  BuildContext context, {
  required MudChromePalette palette,
  required MudCommand command,
  MudSnapshot? snapshot,
}) {
  final fields = <MudCommandField>[
    ...?command.popup?.fields,
    if (command.popup == null && command.requiresInput)
      for (var index = 0; index < _commandInputCount(command.command); index++)
        MudCommandField(
          id: 'value${index + 1}',
          label: index == 0 ? '参数' : '参数 ${index + 1}',
          placeholder: '填写命令参数',
        ),
    if (command.task?.countCommand != null)
      MudCommandField(
        id: 'count',
        label: '执行次数',
        kind: 'number',
        initialValue: '1',
        min: command.task!.countMin,
        max: command.task!.countMax,
      ),
  ];
  final controllers = <String, TextEditingController>{
    for (final field in fields)
      field.id: TextEditingController(text: field.initialValue),
  };
  final catalogLabels = <String, String>{};
  final actions = <MudCommand>[
    ...?command.popup?.actions,
    if (command.task?.start != null)
      MudCommand(
        id: '${command.id}_start',
        label: '启动任务',
        command: command.task!.start!,
      ),
    if (command.task?.status != null)
      MudCommand(
        id: '${command.id}_status',
        label: '查看状态',
        command: command.task!.status!,
      ),
    if (command.task?.stop != null)
      MudCommand(
        id: '${command.id}_stop',
        label: '停止任务',
        command: command.task!.stop!,
        confirm: true,
      ),
  ];
  final title = command.popup?.title.trim().isNotEmpty == true
      ? command.popup!.title
      : command.label;
  final notice = [
    if (command.popup?.notice.trim().isNotEmpty == true) command.popup!.notice,
    if (command.task?.notice.trim().isNotEmpty == true) command.task!.notice,
  ].join('\n');
  final submitLabel = command.popup?.submitLabel ?? '执行';

  return showDialog<List<MudCommand>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => MudDialogShell(
        palette: palette,
        title: title,
        icon: Icons.bolt_outlined,
        maxWidth: 520,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (notice.isNotEmpty) ...[
              Text(
                notice,
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 10),
            ],
            for (final field in fields) ...[
              if (field != fields.first) const SizedBox(height: 9),
              if (_mudCatalogEntries(
                snapshot,
                key: field.catalogKey,
                source: field.source,
                query: field.query,
              ).isNotEmpty)
                Builder(
                  builder: (context) {
                    final entries = _mudCatalogEntries(
                      snapshot,
                      key: field.catalogKey,
                      source: field.source,
                      query: field.query,
                    );
                    return TextField(
                      controller: controllers[field.id],
                      readOnly: true,
                      onTap: () async {
                        final selected = await showMudCatalogPicker(
                          ctx,
                          palette: palette,
                          title: field.label,
                          entries: entries,
                        );
                        if (selected == null) return;
                        controllers[field.id]!.text = selected.id;
                        catalogLabels[field.id] = selected.label;
                        setModalState(() {});
                      },
                      decoration: InputDecoration(
                        labelText: field.label,
                        helperText:
                            catalogLabels[field.id] ?? '点击选择${entries.length}项',
                        suffixIcon: const Icon(Icons.list_alt_outlined),
                        filled: true,
                        fillColor: palette.terminal,
                        border: const OutlineInputBorder(),
                      ),
                    );
                  },
                )
              else if (field.kind == 'choice' && field.options.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: controllers[field.id]!.text.isEmpty
                      ? null
                      : controllers[field.id]!.text,
                  items: [
                    for (final option in field.options)
                      DropdownMenuItem(
                        value: option.id,
                        enabled: !option.disabled,
                        child: Text(option.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      controllers[field.id]!.text = value;
                      setModalState(() {});
                    }
                  },
                  decoration: InputDecoration(
                    labelText: field.label,
                    filled: true,
                    fillColor: palette.terminal,
                    border: const OutlineInputBorder(),
                  ),
                )
              else
                TextField(
                  controller: controllers[field.id],
                  autofocus: field == fields.first,
                  keyboardType: field.kind == 'number'
                      ? TextInputType.number
                      : TextInputType.text,
                  maxLines: field.kind == 'message' ? 4 : 1,
                  maxLength: field.maxLength,
                  onChanged: (_) => setModalState(() {}),
                  style: TextStyle(
                    color: palette.ink,
                    fontFamily: field.kind == 'number' ? 'monospace' : null,
                    fontSize: 13,
                  ),
                  decoration: InputDecoration(
                    labelText: field.label,
                    hintText: field.placeholder.isEmpty
                        ? _commandFieldRange(field)
                        : field.placeholder,
                    filled: true,
                    fillColor: palette.terminal,
                    border: const OutlineInputBorder(),
                  ),
                ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: palette.line),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final action in actions)
                    _mudPopupActionButton(
                      palette,
                      label: action.label,
                      enabled: action.visible,
                      onPressed: () => Navigator.of(ctx).pop([
                        _expandedCommand(
                          action,
                          controllers,
                          sequentialValues: _valuesForInput(
                            fields,
                            controllers,
                          ),
                        ),
                      ]),
                    ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(const <MudCommand>[]),
            child: const Text('返回'),
          ),
          if (command.command.trim().isNotEmpty &&
              (command.popup?.submit ?? true))
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.toolbar,
              ),
              onPressed: _commandFieldsValid(fields, controllers)
                  ? () => Navigator.of(ctx).pop([
                      _expandedCommand(
                        command,
                        controllers,
                        sequentialValues: _valuesForInput(fields, controllers),
                      ),
                    ])
                  : null,
              child: Text(submitLabel),
            ),
        ],
      ),
    ),
  ).then((value) => value ?? const <MudCommand>[]).whenComplete(() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
  });
}

int _commandInputCount(String template) =>
    RegExp.escape(r'$txt#').allMatches(template).length;

bool _commandFieldsValid(
  List<MudCommandField> fields,
  Map<String, TextEditingController> controllers,
) {
  for (final field in fields) {
    final value = controllers[field.id]?.text.trim() ?? '';
    if (field.required && value.isEmpty) return false;
    if (field.kind == 'number' && value.isNotEmpty) {
      final number = int.tryParse(value);
      if (number == null ||
          (field.min != null && number < field.min!) ||
          (field.max != null && number > field.max!)) {
        return false;
      }
    }
  }
  return true;
}

String _commandFieldRange(MudCommandField field) {
  if (field.min == null && field.max == null) return '';
  return '${field.min ?? ''} 至 ${field.max ?? ''}';
}

List<String> _valuesForInput(
  List<MudCommandField> fields,
  Map<String, TextEditingController> controllers,
) => [for (final field in fields) controllers[field.id]?.text.trim() ?? ''];

MudCommand _expandedCommand(
  MudCommand source,
  Map<String, TextEditingController> controllers, {
  required List<String> sequentialValues,
}) {
  var expanded = source.command;
  for (final entry in controllers.entries) {
    final value = entry.value.text.trim();
    expanded = expanded
        .replaceAll('{{${entry.key}}}', value)
        .replaceAll('\${${entry.key}}', value);
  }
  var index = 0;
  expanded = expanded.replaceAllMapped(
    RegExp(RegExp.escape(r'$txt#')),
    (_) => index < sequentialValues.length ? sequentialValues[index++] : '',
  );
  if (source.task?.countCommand != null) {
    final count = controllers['count']?.text.trim() ?? '1';
    expanded = expanded.replaceAll('{{count}}', count);
    if (source.task!.start != null && expanded == source.command) {
      expanded = source.task!.start!.replaceAll('{{count}}', count);
    }
  }
  return MudCommand(
    id: source.id,
    label: source.label,
    command: expanded,
    group: source.group,
    icon: source.icon,
    action: source.action,
    confirm: source.confirm,
    visible: source.visible,
  );
}

Widget _mudPopupActionButton(
  MudChromePalette palette, {
  required String label,
  required bool enabled,
  required VoidCallback onPressed,
}) {
  return SizedBox(
    width: 112,
    height: 38,
    child: OutlinedButton(
      onPressed: enabled ? onPressed : null,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: palette.ink,
        side: BorderSide(color: palette.lineStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        textStyle: const TextStyle(fontSize: 12.5),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
    ),
  );
}

String _expandMudPopupTemplate(
  String template,
  Map<String, TextEditingController> fields,
) {
  var result = template;
  for (final entry in fields.entries) {
    final value = entry.value.text;
    result = result
        .replaceAll('{{${entry.key}}}', value)
        .replaceAll('\${${entry.key}}', value)
        .replaceAll('{{$entry.key}}', value);
  }
  return result;
}
