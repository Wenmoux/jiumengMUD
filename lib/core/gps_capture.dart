// [INPUT]: 会话合并后的房名、区域、出口、物件、货单和单步移动回执。
// [OUTPUT]: GpsScene、分区分层地点、实测连线和商品快照。机关落点独立于通行条件采集。
// [POS]: GpsController 的采集分片。沿用唯一参考地点编号，归并现场观测。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'gps_controller.dart';

class GpsScene {
  const GpsScene({
    required this.revision,
    required this.name,
    required this.exits,
    this.area = '',
    this.description = '',
    this.people = const [],
    this.items = const [],
  });
  final int revision;
  final String name, area, description;
  final Set<String> exits;
  final List<GpsEntry> people, items;
}

class _Move {
  const _Move(this.from, this.command, this.revision);
  final String from, command;
  final int revision;
}

String _signature(String description) {
  final plain = description
      .split('\n')
      .map((line) => line.trim())
      .takeWhile((line) => !RegExp(r'^[春夏秋冬]天[，,]').hasMatch(line))
      .join()
      .replaceAll(RegExp(r'[\s|\x00-\x1f\x7f-\x9f]'), '');
  return String.fromCharCodes(plain.runes.take(64));
}

bool _matches(GpsEntry entry, String id) =>
    id.isNotEmpty && (entry.id == id || entry.keywords.contains(id));

List<GpsEntry> _mergeEntries(List<GpsEntry> old, List<GpsEntry> added) {
  final result = [...old];
  for (final entry in added) {
    if (result.length >= 512) break;
    if (!result.any(
      (known) =>
          _matches(known, entry.id) ||
          known.id.isEmpty && known.name == entry.name,
    ))
      result.add(entry);
  }
  return result.length == old.length ? old : result;
}

extension GpsCapture on GpsController {
  GpsRoom _create(GpsScene scene, _Move? move) {
    final previous = atlas.rooms[move?.from];
    final origin = previous?.area == scene.area ? previous : null;
    final direction = origin == null ? '' : GpsEdge.canonical(move!.command);
    final floor =
        (origin?.floor ?? 0) +
        (direction.endsWith('up')
            ? 1
            : direction.endsWith('down')
            ? -1
            : 0);
    final y =
        (origin?.y ?? 0) +
        (direction.contains('north')
            ? -1
            : direction.contains('south')
            ? 1
            : 0);
    var x =
        (origin?.x ?? 0) +
        (direction.contains('west')
            ? -1
            : direction.contains('east')
            ? 1
            : 0);
    final occupied = atlas.rooms.values
        .where(
          (room) =>
              room.area == scene.area && room.y == y && room.floor == floor,
        )
        .map((room) => room.x)
        .toSet();
    while (occupied.contains(x)) {
      x++;
    }
    return GpsRoom(
      id: newAutomationId(),
      name: scene.name,
      area: scene.area,
      x: x,
      y: y,
      floor: floor,
      fingerprint: _signature(scene.description),
      exits: scene.exits,
      status: 'observed',
    );
  }

  void _tryRecord(GpsScene scene, _Move? move) {
    try {
      _record(scene, move);
    } on FormatException catch (error) {
      _recording = false;
      _saveError = '采集暂停 · ${error.message}';
    }
  }

  void _record(GpsScene scene, _Move? move) {
    final old = atlas.rooms[_current];
    final references = old == null
        ? atlas.referenceCandidates(name: scene.name, area: scene.area)
        : const <GpsRoom>[];
    final expected = move == null
        ? null
        : atlas.arrival(move.from, move.command);
    final reference = references.length == 1
        ? references.single
        : references.where((room) => room.id == expected).firstOrNull;
    final room = old ?? reference ?? _create(scene, move);
    final people = _mergeEntries(room.people, scene.people);
    final items = _mergeEntries(room.items, scene.items);
    final updated =
        old == null ||
        room.area.isEmpty && scene.area.isNotEmpty ||
        room.exits == null ||
        people != room.people ||
        items != room.items ||
        room.status == 'map-only';
    GpsEdge? link;
    final replaced = <String>{};
    final origin = atlas.rooms[move?.from];
    if (move != null && origin != null && origin.id != room.id) {
      final matches = atlas.edges.values
          .where(
            (edge) =>
                edge.from == move.from &&
                GpsEdge.canonical(edge.command) ==
                    GpsEdge.canonical(move.command),
          )
          .toList();
      if (!matches.any((edge) => edge.needsConfirmationAt(origin))) {
        link = _observedLink(move, room, matches, replaced);
      }
    }
    if (updated || link != null || replaced.isNotEmpty) {
      final next = room.copyWith(
        people: people,
        items: items,
        exits: scene.exits,
        status: 'observed',
        area: room.area.isEmpty ? scene.area : room.area,
        fingerprint: room.status == 'map-only' || room.fingerprint.isEmpty
            ? _signature(scene.description)
            : room.fingerprint,
      );
      _commit(
        atlas.copyWith(
          rooms: {...atlas.rooms, room.id: next}.values,
          edges: link == null && replaced.isEmpty
              ? null
              : {
                  for (final edge in atlas.edges.values)
                    if (!replaced.contains(edge.id)) edge.id: edge,
                  if (link != null) link.id: link,
                }.values,
        ),
        '已记录此地',
        automatic: true,
      );
      _current = room.id;
      _candidates = [next];
    }
  }

  GpsEdge? _observedLink(
    _Move move,
    GpsRoom room,
    List<GpsEdge> matches,
    Set<String> replaced,
  ) {
    final actual = matches.where((edge) => edge.status != 'map-only').toList();
    if (actual.any((edge) => edge.to != room.id)) {
      throw const FormatException('同一出口通往不同地点，请核对连线');
    }
    replaced.addAll(
      matches.where((edge) => edge.status == 'map-only').map((edge) => edge.id),
    );
    if (actual.isEmpty) {
      final referenceLink =
          matches.where((edge) => edge.to == room.id).firstOrNull ??
          matches.firstOrNull;
      return referenceLink?.copyWith(
            to: room.id,
            status: 'observed',
            command: move.command,
          ) ??
          GpsEdge(
            id: newAutomationId(),
            from: move.from,
            to: room.id,
            command: move.command,
            status: 'observed',
          );
    } else if (actual.length == 1 && actual.single.status == 'observed') {
      return null;
    } else if (actual.length == 1 &&
        !actual.single.verified &&
        actual.single.status != 'disabled') {
      return actual.single.copyWith(status: 'observed', command: move.command);
    }
    return null;
  }

  void merchant(int revision, String target, List<GpsEntry> goods) {
    final room = atlas.rooms[_current];
    if (!recording ||
        room == null ||
        goods.isEmpty ||
        _inTransit ||
        revision != _live?.revision)
      return;
    final matches = room.people.where((entry) => _matches(entry, target));
    if (matches.length != 1) return;
    final vendor = matches.single;
    try {
      final next = room.copyWith(
        people: [
          for (final entry in room.people)
            if (entry == vendor) vendor.withGoods(goods) else entry,
        ],
      );
      _commit(
        atlas.copyWith(rooms: {...atlas.rooms, room.id: next}.values),
        '已记录${vendor.name}的 ${goods.length} 项商品',
        automatic: true,
      );
      _candidates = [next];
      _publish();
    } on FormatException catch (error) {
      _status = error.message;
      _publish();
    }
  }
}
