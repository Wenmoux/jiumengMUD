/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudCommand 与工作区色板。
 * [OUTPUT]: 旧梦三栏工作区的左侧人物状态、房间摘要和快捷命令区域。
 * [POS]: 工作区左栏。协议数据已经统一进入 MudSnapshot，此处只负责展示与发送命令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

MudPanelDefinition? _panelFor(
  MudServerProfile? profile, {
  required String region,
  required Set<String> ids,
  required Set<String> kinds,
}) {
  for (final panel in profile?.panels ?? const <MudPanelDefinition>[]) {
    if (!panel.visible || panel.region != region) continue;
    if (ids.contains(panel.id) || kinds.contains(panel.kind)) return panel;
  }
  return null;
}

String _attributeValue(Map<String, String> attributes, String key) {
  final direct = attributes[key];
  if (direct != null && direct.trim().isNotEmpty) return direct.trim();
  final normalized = key.toLowerCase();
  for (final entry in attributes.entries) {
    if (entry.key.toLowerCase() == normalized &&
        entry.value.trim().isNotEmpty) {
      return entry.value.trim();
    }
  }
  return '';
}

({String current, String maximum}) _splitVital(String value) {
  final match = RegExp(r'(\d[\d,]*)\s*[\\/／]\s*(\d[\d,]*)').firstMatch(value);
  if (match == null) return (current: value, maximum: '');
  return (
    current: match.group(1)!.replaceAll(',', ''),
    maximum: match.group(2)!.replaceAll(',', ''),
  );
}

class _LeftPanels extends StatelessWidget {
  const _LeftPanels({
    required this.snapshot,
    required this.profile,
    required this.palette,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final character = _panelFor(
      profile,
      region: 'left',
      ids: {'character', 'attributes', 'status'},
      kinds: {'character', 'attributes', 'fields', 'status'},
    );
    final room = _panelFor(
      profile,
      region: 'left',
      ids: {'room', 'room-summary'},
      kinds: {'room', 'room-summary'},
    );
    final shortcuts = _panelFor(
      profile,
      region: 'left',
      ids: {'shortcuts', 'quick-commands'},
      kinds: {'shortcuts', 'quick-commands'},
    );
    final shortcutConfig =
        shortcuts ??
        const MudPanelDefinition(
          id: 'shortcuts',
          title: '快捷命令',
          kind: 'shortcuts',
          region: 'left',
          maxItems: 8,
        );
    return Material(
      color: palette.panel,
      child: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          _CharacterSummary(
            snapshot: snapshot,
            profile: profile,
            config: character,
            palette: palette,
          ),
          if (room != null || snapshot.room != null) ...[
            const SizedBox(height: 8),
            _RoomSummary(
              snapshot: snapshot,
              config: room,
              palette: palette,
              onCommand: onCommand,
            ),
          ],
          if (snapshot.quickCommands.isNotEmpty) ...[
            const SizedBox(height: 8),
            _LeftShortcutList(
              commands: snapshot.quickCommands,
              config: shortcutConfig,
              palette: palette,
              onCommand: onCommand,
            ),
          ],
        ],
      ),
    );
  }
}

class _CharacterSummary extends StatelessWidget {
  const _CharacterSummary({
    required this.snapshot,
    required this.profile,
    required this.config,
    required this.palette,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudPanelDefinition? config;
  final _MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    final attributes = snapshot.attributes;
    final maxFields = (config?.maxItems ?? 12).clamp(1, 24).toInt();
    final workbench = profile?.workbench ?? const MudWorkbenchDefinition();
    final name = _attributeValue(attributes, workbench.playerNameKey);
    final title = _attributeValue(attributes, workbench.playerTitleKey);
    final fieldEntries =
        config?.fields
            .where((field) => field.visible && field.maxKey == null)
            .take(maxFields)
            .map(
              (field) => MapEntry(
                field.label,
                _attributeValue(attributes, field.key).isEmpty
                    ? '—'
                    : _attributeValue(attributes, field.key),
              ),
            )
            .toList() ??
        attributes.entries.take(maxFields).toList();
    final vitalRows = <({String label, String value, Color color})>[];
    for (final field in config?.fields ?? const <MudPanelField>[]) {
      if (!field.visible || field.maxKey == null) continue;
      final value = _attributeValue(attributes, field.key);
      final maximum = _attributeValue(attributes, field.maxKey!);
      if (value.isEmpty) continue;
      vitalRows.add((
        label: field.label,
        value: maximum.isEmpty ? value : '$value/$maximum',
        color: _panelFieldColor(field.color, palette),
      ));
    }
    return _PanelCard(
      title: config?.title ?? '人物状态',
      palette: palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name.isEmpty
                ? _workbenchLabel(profile, 'characterNameEmpty', '未命名角色')
                : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.ink,
              fontFamily: 'serif',
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (title.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.muted, fontSize: 11),
            ),
          ],
          if (vitalRows.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final row in vitalRows)
              _VitalRow(label: row.label, value: row.value, color: row.color),
          ],
          if (fieldEntries.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final entry in fieldEntries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        entry.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.muted, fontSize: 11),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        entry.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(color: palette.ink, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

Color _panelFieldColor(String? name, _MudChromePalette palette) {
  return switch (name?.trim().toLowerCase()) {
    'secondary' || 'gold' => palette.secondary,
    'muted' || 'grey' || 'gray' => palette.muted,
    _ => palette.accent,
  };
}

class _VitalRow extends StatelessWidget {
  const _VitalRow({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final parts = _splitVital(value);
    final current = int.tryParse(parts.current) ?? 0;
    final maximum = int.tryParse(parts.maximum) ?? 0;
    final ratio = maximum > 0
        ? (current / maximum).clamp(0.0, 1.0).toDouble()
        : 1.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label, style: TextStyle(color: color, fontSize: 11)),
              const Spacer(),
              Text(
                parts.maximum.isEmpty
                    ? parts.current
                    : '${parts.current}/${parts.maximum}',
                style: TextStyle(color: color, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(2)),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 4,
              backgroundColor: color.withValues(alpha: .14),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomSummary extends StatelessWidget {
  const _RoomSummary({
    required this.snapshot,
    required this.config,
    required this.palette,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudPanelDefinition? config;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final room = snapshot.room;
    if (room == null) return const SizedBox.shrink();
    final description = room.description.trim();
    final exits = room.exits.take(config?.maxItems ?? 8);
    return _PanelCard(
      title: config?.title ?? '当前位置',
      palette: palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            room.name.isEmpty ? room.id : room.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.accent, fontSize: 14),
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              description,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.ink, fontSize: 11, height: 1.45),
            ),
          ],
          if (room.exits.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final exit in exits)
                  InkWell(
                    onTap: () => onCommand?.call(exit),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: palette.line),
                        color: palette.terminal,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(2),
                        ),
                      ),
                      child: Text(
                        exit,
                        style: TextStyle(color: palette.ink, fontSize: 10),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LeftShortcutList extends StatelessWidget {
  const _LeftShortcutList({
    required this.commands,
    required this.config,
    required this.palette,
    this.onCommand,
  });

  final List<MudCommand> commands;
  final MudPanelDefinition config;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    return _PanelCard(
      title: config.title,
      palette: palette,
      child: Column(
        children: [
          for (final command in commands.take(config.maxItems))
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => onCommand?.call(command.command),
                style: TextButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  foregroundColor: palette.ink,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                ),
                child: Text(
                  command.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({
    required this.title,
    required this.palette,
    required this.child,
  });

  final String title;
  final _MudChromePalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.panelHeader,
        border: Border.all(color: palette.line),
        borderRadius: const BorderRadius.all(Radius.circular(3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 7, 9, 6),
            child: Text(
              title,
              style: TextStyle(
                color: palette.accent,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(9, 0, 9, 9),
            color: palette.panel,
            child: child,
          ),
        ],
      ),
    );
  }
}
