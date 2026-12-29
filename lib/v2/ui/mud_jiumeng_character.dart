/*
 * [INPUT]: MudSnapshot、MudServerProfile 与工作区色板。
 * [OUTPUT]: 旧梦工作台的人物卡、GPS、房间摘要和江湖见闻。
 * [POS]: 旧梦工作台的左侧人物与中央场景投影。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _NativeCharacterCard extends StatelessWidget {
  const _NativeCharacterCard({
    required this.attributes,
    required this.profile,
    required this.palette,
  });

  final Map<String, String> attributes;
  final MudServerProfile? profile;
  final _MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    final workbench = profile?.workbench ?? const MudWorkbenchDefinition();
    final statusPanel = profile?.panelById(workbench.statusPanelId);
    final name =
        attributes[workbench.playerNameKey] ??
        _workbenchLabel(profile, 'characterNameEmpty', '等待角色名');
    final level =
        attributes[workbench.playerLevelKey] ??
        _workbenchLabel(profile, 'characterLevelEmpty', '等待等级');
    final rows = [
      for (final field in statusPanel?.fields ?? const <MudPanelField>[])
        if (field.visible)
          _NativeVitalData(
            field.label,
            attributes[field.key],
            field.maxKey == null ? null : attributes[field.maxKey!],
            _nativeFieldColor(field.color, palette),
            ratio: field.kind == 'ratio' || field.maxKey != null,
          ),
    ];
    return _NativePanel(
      palette: palette,
      title: _workbenchLabel(profile, 'characterTitle', '人物状态'),
      icon: Icons.person_outline,
      trailing: Icon(Icons.tune, size: 15, color: palette.muted),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 8, 9, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: palette.panelHeader,
                  child: Icon(Icons.person, color: palette.accent, size: 19),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '等级 $level',
                        style: TextStyle(color: palette.muted, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              _NativeEmptyText(
                text: _workbenchLabel(profile, 'characterEmpty', '等待属性数据'),
              )
            else
              for (final row in rows) ...[
                _NativeVitalRow(data: row, palette: palette),
                const SizedBox(height: 5),
              ],
          ],
        ),
      ),
    );
  }
}

class _NativeVitalData {
  const _NativeVitalData(
    this.label,
    this.value,
    this.max,
    this.color, {
    this.ratio = false,
  });

  final String label;
  final String? value;
  final String? max;
  final Color color;
  final bool ratio;
}

class _NativeVitalRow extends StatelessWidget {
  const _NativeVitalRow({required this.data, required this.palette});

  final _NativeVitalData data;
  final _MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    final value = data.value ?? '等待数据';
    final ratio = data.ratio ? _nativeRatio(data.value, data.max) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 32,
              child: Text(
                data.label,
                style: TextStyle(color: palette.muted, fontSize: 10),
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(2)),
                child: LinearProgressIndicator(
                  minHeight: 5,
                  value: ratio,
                  backgroundColor: palette.line.withValues(alpha: .35),
                  valueColor: AlwaysStoppedAnimation<Color>(data.color),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              data.max == null ? value : '$value/${data.max}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.ink,
                fontFamily: 'monospace',
                fontSize: 10,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _NativeGpsHeader extends StatelessWidget {
  const _NativeGpsHeader({
    required this.room,
    required this.profile,
    required this.palette,
    this.onCommand,
  });

  final MudRoomSnapshot? room;
  final MudServerProfile? profile;
  final _MudChromePalette palette;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: palette.line),
        borderRadius: const BorderRadius.all(Radius.circular(4)),
      ),
      child: Row(
        children: [
          Text(
            _workbenchLabel(profile, 'gpsTitle', 'GPS'),
            style: TextStyle(
              color: palette.accent,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                room?.name.isNotEmpty == true
                    ? room!.name
                    : _workbenchLabel(profile, 'roomEmpty', '等待场景'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.accent,
                  fontFamily: 'serif',
                  fontSize: 16,
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: () => onCommand?.call(
              profile?.workbench.command('look', 'look') ?? 'look',
            ),
            style: TextButton.styleFrom(
              foregroundColor: palette.ink,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              visualDensity: VisualDensity.compact,
            ),
            child: Text(_workbenchLabel(profile, 'lookLabel', '观察')),
          ),
        ],
      ),
    );
  }
}

class _NativeRoomSummary extends StatelessWidget {
  const _NativeRoomSummary({
    required this.room,
    required this.profile,
    required this.palette,
  });

  final MudRoomSnapshot? room;
  final MudServerProfile? profile;
  final _MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    final description = room?.description.trim() ?? '';
    return Container(
      constraints: const BoxConstraints(minHeight: 65, maxHeight: 88),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
      decoration: BoxDecoration(
        color: palette.terminalHeader,
        border: Border.all(color: palette.line),
        borderRadius: const BorderRadius.all(Radius.circular(4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.place_outlined, color: palette.accent, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              description.isEmpty
                  ? _workbenchLabel(
                      profile,
                      'roomDescriptionEmpty',
                      '等待区服返回当前场景。',
                    )
                  : description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.ink, fontSize: 12, height: 1.4),
            ),
          ),
          if (room != null && room!.exits.isNotEmpty)
            Text(
              _workbenchLabel(profile, 'roomExitsLabel', '出口已返回'),
              style: TextStyle(color: palette.muted, fontSize: 10),
            ),
        ],
      ),
    );
  }
}

class _NativeStory extends StatelessWidget {
  const _NativeStory({
    required this.snapshot,
    required this.profile,
    required this.palette,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final _MudChromePalette palette;

  @override
  Widget build(BuildContext context) {
    final lines = snapshot.terminalLines;
    return _NativePanel(
      palette: palette,
      title: _workbenchLabel(profile, 'storyTitle', '江湖见闻'),
      icon: Icons.menu_book_outlined,
      trailing: Text(
        _workbenchLabel(profile, 'storyFollowLabel', '跟随'),
        style: TextStyle(color: palette.muted, fontSize: 10),
      ),
      child: lines.isEmpty
          ? _NativeEmptyText(
              text: _workbenchLabel(profile, 'storyEmpty', '连接后显示江湖见闻'),
            )
          : SelectionArea(
              child: ListView.builder(
                reverse: true,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                itemCount: lines.length,
                itemBuilder: (context, index) {
                  final line = lines[lines.length - index - 1];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      line.text,
                      style: TextStyle(
                        color: palette.ink,
                        fontFamily: 'monospace',
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
