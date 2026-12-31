// [INPUT]: GPS 地点、现场出口和工作台发令回调。
// [OUTPUT]: 城市切换、设施印记、现场进出、地点备注与门派标注。
// [POS]: GPS 工具栏的视图选择与现场操作。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'gps_panel.dart';

enum _CityAction { addMap }

class _FacilitySeal extends StatelessWidget {
  const _FacilitySeal(this.facility);

  static const size = 14.0;
  final GpsFacility facility;

  @override
  Widget build(BuildContext context) {
    final color = switch (facility) {
      GpsFacility.shop => Jianghu.gold(context),
      GpsFacility.ferry => Theme.of(context).colorScheme.tertiary,
      GpsFacility.station => Jianghu.cinnabar(context),
      GpsFacility.sect => Jianghu.ink(context),
    };
    final iconColor = switch (facility) {
      GpsFacility.shop => color,
      GpsFacility.ferry => Theme.of(context).colorScheme.onTertiary,
      GpsFacility.station => Theme.of(context).colorScheme.onPrimary,
      GpsFacility.sect => Jianghu.raised(context),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: facility == GpsFacility.shop
            ? Jianghu.bronzeTint(context)
            : color,
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(3),
      ),
      child: FittedBox(
        child: Text(
          facility.symbol,
          style: TextStyle(
            height: 1,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: iconColor,
          ),
        ),
      ),
    );
  }
}

extension _GpsPlaces on _GpsPanelState {
  List<String> get _specialExits => gps.liveExits
      .where(
        (command) =>
            GpsEdge.isDirection(command) &&
            RegExp(r'(up|down|^enter|^in|^out)$')
                .hasMatch(GpsEdge.canonical(command)),
      )
      .toList();

  Widget _exitMenu() {
    final location = gps.currentId;
    final area = gps.liveArea;
    final name = gps.liveName;
    return SizedBox(
      width: 30,
      child: PopupMenuButton<String>(
        tooltip: '上下进出',
        padding: EdgeInsets.zero,
        icon: const Icon(Icons.stairs_outlined, size: 18),
        onSelected: (command) {
          if (mounted &&
              !gps.navigating &&
              _preview == null &&
              location == gps.currentId &&
              area == gps.liveArea &&
              name == gps.liveName &&
              _specialExits.contains(command)) {
            widget.onExit(command);
          }
        },
        itemBuilder: (_) => [
          for (final command in _specialExits)
            PopupMenuItem(
              value: command,
              child: Text(
                '${ansiDirectionLabels[GpsEdge.canonical(command)]} · $command',
              ),
            ),
        ],
      ),
    );
  }

  Widget _cities() {
    final areas = <String, int>{};
    for (final room in gps.atlas.rooms.values) {
      areas.update(room.area, (count) => count + 1, ifAbsent: () => 1);
    }
    String label(String area) => area.isEmpty ? '未分区' : area;
    final viewing = _area;
    final caption = label(viewing);
    return PopupMenuButton<Object>(
      tooltip: '切换城市',
      constraints: const BoxConstraints(maxHeight: 280, maxWidth: 250),
      onSelected: (area) {
        if (!mounted || gps.navigating) return;
        if (area == _CityAction.addMap) {
          widget.onTransfer(context);
          return;
        }
        final room = gps.atlas.rooms.values
            .where((room) => room.area == area)
            .firstOrNull;
        if (room != null) {
          _showMap(area == (_here?.area ?? gps.liveArea) ? null : room.id);
        }
      },
      itemBuilder: (_) => [
        for (final entry in areas.entries)
          PopupMenuItem(
            value: entry.key,
            height: 40,
            child: Row(
              children: [
                Icon(
                  entry.key == viewing ? Icons.check : Icons.map_outlined,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label(entry.key),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${entry.value} 处',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: _CityAction.addMap,
          height: 40,
          child: Text('添加城市地图'),
        ),
      ],
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: _preview == null ? gps.status : '浏览 · $caption',
              child: Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _preview == null
                      ? Jianghu.ink(context)
                      : Jianghu.gold(context),
                ),
              ),
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 16),
        ],
      ),
    );
  }

  Future<void> _note(GpsRoom room) async {
    var note = room.note;
    var sect = room.sect;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: const BoxConstraints(maxWidth: 340, maxHeight: 290),
        insetPadding: const EdgeInsets.all(12),
        scrollable: true,
        title: Text('${room.name} · 标注'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            TextFormField(
              key: const ValueKey('gps-note'),
              initialValue: note,
              autofocus: true,
              maxLength: 1024,
              textInputAction: TextInputAction.next,
              onChanged: (text) => note = text.trim(),
              decoration: const InputDecoration(
                labelText: '备注',
                hintText: '写下任务、商店或路线提示',
                isDense: true,
                counterText: '',
              ),
            ),
            TextFormField(
              key: const ValueKey('gps-sect'),
              initialValue: sect,
              maxLength: GpsRoom.maxSectLength,
              onChanged: (text) => sect = text.trim(),
              decoration: const InputDecoration(
                labelText: '门派',
                hintText: '留空移除门派标记',
                isDense: true,
                counterText: '',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (!mounted || saved != true || (note == room.note && sect == room.sect))
      return;
    _apply(() {
      final latest = gps.atlas.rooms[room.id];
      if (latest == null ||
          latest.note != room.note ||
          latest.sect != room.sect) {
        throw const FormatException('地点或标注已变化，请重新打开。');
      }
      gps.putRoom(latest.copyWith(note: note, sect: sect));
    });
  }
}
