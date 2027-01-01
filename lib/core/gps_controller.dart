// [INPUT]: 房间、账号地图存储、会话限速队列和可选的导航发起者。
// [OUTPUT]: GpsController 提供定位、往返连线实采、交通续航、参考路线试走与机关回执确认。
// [POS]: 每条连接持有一个定位器。地图跨连接保存，行走票据随连接撤销。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../preferences/map_storage.dart';
import 'automation_models.dart' show newAutomationId;
import 'gps_atlas.dart';

part 'gps_capture.dart';

typedef GpsDispatch = Future<bool> Function(
  String command,
  bool Function() valid,
);

enum GpsTravelMode {
  traffic('普通驿站 · traffic'),
  rideto('宝马以上坐骑 · rideto'),
  walk('全程步行');

  const GpsTravelMode(this.label);
  final String label;
}

class GpsController extends ChangeNotifier {
  GpsController({
    required String worldKey,
    required MapStorage storage,
    required GpsDispatch dispatch,
    this.timeout = const Duration(seconds: 8),
  }) : _atlas = GpsAtlas(worldKey: worldKey),
       _storage = storage,
       _dispatch = dispatch {
    loaded = _load();
  }

  final MapStorage _storage;
  final GpsDispatch _dispatch;
  final Duration timeout;
  late final Future<void> loaded;
  GpsAtlas _atlas;
  GpsAtlas get atlas => _atlas;
  final _history = <GpsAtlas>[];
  bool get canUndo => _history.isNotEmpty;
  bool _ready = false, _closed = false, _recording = false;
  int _atlasRevision = 0;
  int get atlasRevision => _atlasRevision;
  bool get ready => _ready && !_closed;
  bool get recording => _recording;
  GpsTravelMode _travelMode = GpsTravelMode.traffic;
  GpsTravelMode get travelMode => _travelMode;
  List<GpsEdge>? itinerary(String from, String to) =>
      atlas.itinerary(from, to, useRides: travelMode != GpsTravelMode.walk);

  void setTravelMode(GpsTravelMode mode) {
    _editCheck();
    _travelMode = mode;
    notifyListeners();
  }

  String _status = '正在读取地图';
  String? _saveError;
  String get status => _saveError ?? _status;
  String? _current;
  String? get currentId => _current;
  GpsScene? _live;
  String get liveName => _live?.name ?? '';
  String get liveArea => _live?.area ?? '';
  Set<String> get liveExits => _inTransit || _live == null
      ? const <String>{}
      : Set.unmodifiable(_live!.exits);
  List<GpsRoom> _candidates = const [];
  List<GpsRoom> get candidates => _candidates;
  List<GpsEdge> _steps = const [];
  List<GpsEdge> get remaining => _steps;
  ({
    String target,
    String command,
    Set<String> landings,
    int revision,
    Set<String> visited,
  })?
  _probe;
  bool get navigating => _steps.isNotEmpty || _probe != null;
  Object? _navigationOwner;
  Object? get navigationOwner => navigating ? _navigationOwner : null;
  int _ticket = 0;
  int? _travelStopTicket;
  String? _travelStopCommand;
  bool _trafficArrived = false;
  int? _trafficLookTicket, _trafficLookRevision;
  bool _trafficLookSent = false;
  Timer? _deadline;
  Timer? _specialLookTimer;
  bool _specialLookSent = false;
  int? _specialLookRevision;
  _Move? _pending;
  bool _inTransit = false;
  Future<void> saved = Future.value();
  void _publish() => notifyListeners();

  Future<void> _load() async {
    try {
      final stored = await _storage.read();
      if (_closed) return;
      if (stored != null && stored.worldKey != atlas.worldKey) {
        throw const FormatException('地图与当前区服不符，原档已保留');
      }
      _atlas = stored ?? atlas;
      _atlasRevision++;
      _ready = true;
      _locate();
      _status = _locationText;
    } on FormatException catch (error) {
      _status = error.message;
    } on Object {
      _status = '无法读取地图，请检查本地存储';
    }
    if (!_closed) notifyListeners();
  }

  void _editCheck() {
    if (!ready) throw const FormatException('地图尚未就绪');
    if (navigating) throw const FormatException('请先停止导航');
  }

  void _commit(
    GpsAtlas next,
    String message, {
    bool undo = false,
    bool automatic = false,
  }) {
    if (!automatic) {
      _editCheck();
      if (_inTransit) interrupt('编辑地图，等待刷新位置');
    }
    if (!undo) {
      _history.add(atlas);
      if (_history.length > 12) _history.removeAt(0);
    }
    _atlas = next;
    _atlasRevision++;
    if (!automatic) _locate();
    _status = message;
    saved = _persist(next);
    if (!automatic) notifyListeners();
  }

  Future<void> _persist(GpsAtlas snapshot) async {
    try {
      await _storage.save(snapshot);
      if (_closed || snapshot != atlas || _saveError == null) return;
      _saveError = null;
    } on Object {
      if (_closed || snapshot != atlas) return;
      _saveError = '保存失败，原档保留。请导出备份或撤销';
    }
    notifyListeners();
  }

  void install(
    GpsAtlas incoming, {
    required bool replace,
    required bool bindWorld,
  }) {
    _editCheck();
    if (incoming.worldKey != atlas.worldKey && !bindWorld) {
      throw const FormatException('请先确认将此地图绑定至当前区服');
    }
    final next = replace
        ? incoming.copyWith(worldKey: atlas.worldKey)
        : atlas.merge(incoming);
    next.encode();
    _commit(next, '已导入 ${next.rooms.length} 处地点 · 可撤销');
  }

  void undo() {
    _editCheck();
    if (canUndo) _commit(_history.removeLast(), '已撤销', undo: true);
  }

  void putRoom(GpsRoom room) => _commit(
    atlas.copyWith(rooms: {...atlas.rooms, room.id: room}.values),
    '已更新${room.name}',
  );

  void setRoomExtension(String roomId, String key, String value) {
    _editCheck();
    final room = atlas.rooms[roomId];
    if (room == null) return;
    final extensions = Map<String, dynamic>.of(room.extensions)..[key] = value;
    putRoom(room.copyWith(extensions: extensions));
  }

  void deleteRoom(String id) => _commit(atlas.withoutRoom(id), '已删除地点及连线');

  void putEdge(GpsEdge edge) => _commit(
    atlas.copyWith(edges: {...atlas.edges, edge.id: edge}.values),
    '已更新连线',
  );

  void deleteEdge(String id) => _commit(
    atlas.copyWith(edges: atlas.edges.values.where((edge) => edge.id != id)),
    '已删除连线',
  );

  void bind(String roomId) {
    _editCheck();
    if (_inTransit || !candidates.any((room) => room.id == roomId)) {
      throw const FormatException('房间回执已变化，请重新定位');
    }
    _current = roomId;
    _status = '已手动定位';
    notifyListeners();
  }

  String get _locationText => switch ((_current, candidates.length)) {
    (String _, _) => '已定位',
    (null, 0) => atlas.rooms.isEmpty ? '导入地图或开启在线采集' : '未定位，请刷新或记录此地',
    _ => '同名地点，选择目的地自动辨位',
  };

  void _locate({String? expected}) {
    final scene = _live;
    _candidates = scene == null || _inTransit
        ? const []
        : atlas.candidates(
            name: scene.name,
            description: scene.description,
            exits: scene.exits,
            area: scene.area,
          );
    _current = candidates.length == 1
        ? candidates.single.id
        : candidates.any((room) => room.id == expected)
        ? expected
        : null;
  }

  void setRecording(bool enabled) {
    _editCheck();
    _recording = enabled;
    if (enabled && _live != null && !_inTransit && candidates.length <= 1) {
      capture();
    } else {
      _status = enabled ? '采集中 · $_locationText' : '已停止采集';
      notifyListeners();
    }
  }

  void capture() {
    _editCheck();
    if (_live == null || _inTransit)
      throw const FormatException('请先刷新，等待房名与出口');
    if (_current == null && candidates.isNotEmpty)
      throw const FormatException('请先绑定同名地点');
    _record(_live!, null);
    _status = recording ? '采集中 · 已记录此地' : '已记录此地';
    notifyListeners();
  }

  String? probeDirection(String roomId) =>
      _current == null && !navigating && !_inTransit
      ? atlas
            .probe(
              candidates,
              liveExits,
              roomId,
              useRides: travelMode != GpsTravelMode.walk,
            )
            ?.command
      : null;

  bool _startProbe(String target, Set<String> visited) {
    if (!visited.add(GpsAtlas.probeKey(candidates.map((r) => r.id))) ||
        visited.length > atlas.rooms.length)
      return false;
    final next = atlas.probe(
      candidates,
      liveExits,
      target,
      visited: visited,
      useRides: travelMode != GpsTravelMode.walk,
    );
    if (next == null) return false;
    _probe = (
      target: target,
      command: next.command,
      landings: next.landings,
      revision: _live!.revision,
      visited: visited,
    );
    _queueStep();
    return true;
  }

  void navigate(String roomId, {bool explore = false, Object? owner}) {
    _editCheck();
    final here = _current;
    if (here == null) {
      _navigationOwner = owner;
      if (_startProbe(roomId, <String>{})) return;
      _navigationOwner = null;
    }
    if (here == null || _inTransit || _live == null)
      throw const FormatException('请先确认当前位置');
    final verifiedRoute = itinerary(here, roomId);
    final route =
        verifiedRoute ??
        (explore ? atlas.route(here, roomId, preview: true) : null);
    if (route == null || route.isEmpty) throw const FormatException('没有可执行的路线');
    _navigationOwner = owner;
    _steps = route;
    _queueStep();
  }

  int? _manualStartRevision;

  GpsEdge? get pendingManualEdge =>
      _manualStartRevision == null ? null : _steps.firstOrNull;

  bool _matchesLanding(GpsRoom room, GpsScene scene) {
    if (room.name != scene.name ||
        room.area.isNotEmpty &&
            scene.area.isNotEmpty &&
            room.area != scene.area) {
      return false;
    }
    final exits = room.exits;
    return exits == null ||
        setEquals(
          exits.map(GpsEdge.canonical).toSet(),
          scene.exits.map(GpsEdge.canonical).toSet(),
        );
  }

  void confirmManualArrival(String roomId) {
    final edge = pendingManualEdge;
    final room = atlas.rooms[roomId];
    final scene = _live;
    if (edge == null || edge.to != roomId || room == null || scene == null) {
      throw const FormatException('当前导航没有等待此地点的机关确认');
    }
    if (!ready ||
        _inTransit ||
        scene.revision <= _manualStartRevision! ||
        _current != roomId ||
        !_matchesLanding(room, scene)) {
      throw const FormatException('现场房名、区域或出口与机关目标不符');
    }
    _manualStartRevision = null;
    _steps = _steps.sublist(1);
    _continueWalk(scene);
  }

  String? _actualExit(String command) {
    final matching = _live?.exits.where(
      (exit) =>
          GpsEdge.isDirection(exit) &&
          GpsEdge.canonical(exit) == GpsEdge.canonical(command),
    );
    return matching?.length == 1 ? matching!.single : null;
  }

  String _rideCommand(GpsEdge step) =>
      '${travelMode.name} ${atlas.rooms[step.to]!.name}';

  /// 会话队列只接受当前路线、当前站点声明的直达动作。
  bool isRideCommand(String command) {
    final step = _steps.firstOrNull;
    return step != null &&
        step.isRide &&
        travelMode != GpsTravelMode.walk &&
        _current == step.from &&
        atlas.rooms[step.from]!.rides.contains(step.to) &&
        command == _rideCommand(step);
  }

  bool isTravelStopCommand(String command) =>
      command == _travelStopCommand &&
      !_closed &&
      !navigating &&
      (command == 'dismount' && travelMode == GpsTravelMode.rideto ||
          command == 'jump out' && travelMode == GpsTravelMode.traffic) &&
      _travelStopTicket == _ticket;

  bool isSpecialCommand(String command) => GpsEdge.isSpecial(command);

  bool isSpecialLookCommand(String command) =>
      command == 'look' &&
      !_closed &&
      _inTransit &&
      GpsEdge.isSpecial(_pending?.command ?? '') &&
      !_specialLookSent &&
      _specialLookTimer == null;

  /// 车夫的明确下车文本确认交通结束。车帘里的沿途房间不属于玩家位置。
  void completeTraffic() {
    if (!_inTransit ||
        _pending == null ||
        travelMode != GpsTravelMode.traffic ||
        _steps.firstOrNull?.isRide != true ||
        _trafficArrived)
      return;
    _trafficArrived = true;
    _trafficLookRevision = _live?.revision ?? _pending!.revision;
    _trafficLookTicket = _ticket;
    _requestTrafficLook(_ticket);
  }

  bool isTrafficLookCommand(String command) =>
      command == 'look' &&
      !_closed &&
      _inTransit &&
      travelMode == GpsTravelMode.traffic &&
      _trafficArrived &&
      !_trafficLookSent &&
      _steps.firstOrNull?.isRide == true &&
      _trafficLookTicket == _ticket;

  Future<void> _requestTrafficLook(int ticket) async {
    bool valid() => ticket == _ticket && isTrafficLookCommand('look');
    _status = '已下车，等待真实位置';
    notifyListeners();
    try {
      final sent = await _dispatch('look', valid);
      if (!valid()) return;
      if (!sent) return interrupt('下车位置查询失败，请刷新位置');
      _trafficLookSent = true;
    } on Object {
      if (valid()) interrupt('下车位置查询失败，请刷新位置');
    }
  }

  Future<void> _queueStep() async {
    final step = _steps.firstOrNull;
    if (step != null && step.requiresManualConfirmation) {
      _manualStartRevision = _live!.revision;
      _status =
          '${step.condition} · 手动 ${step.command} 到 ${atlas.rooms[step.to]!.name} 后刷新位置';
      notifyListeners();
      return;
    }
    final direction = step?.command ?? _probe!.command;
    final command = step?.isRide == true
        ? _rideCommand(step!)
        : GpsEdge.isSpecial(direction)
        ? direction
        : _actualExit(direction);
    if (command == null) return interrupt('当前出口不符，已停止');
    final ticket = ++_ticket;
    final revision = _live!.revision;
    bool valid() =>
        !_closed &&
        ticket == _ticket &&
        !_inTransit &&
        _live?.revision == revision &&
        _current == step?.from &&
        (step?.isRide == true
            ? isRideCommand(command)
            : GpsEdge.isSpecial(direction)
            ? isSpecialCommand(command) && _specialValid(direction)
            : _actualExit(direction) == command);
    _status = '等待发送 $command';
    notifyListeners();
    if (!valid()) {
      if (!_closed && ticket == _ticket) interrupt('现场条件不符，已停止 $command');
      return;
    }
    try {
      final sent = await _dispatch(command, valid);
      if (_closed || ticket != _ticket) return;
      if (!sent || !valid()) return interrupt('条件变化，导航已停止');
      _watch(command);
    } on Object {
      if (!_closed && ticket == _ticket) interrupt('发送失败，导航已停止');
    }
  }

  void _watch(String command) {
    final scene = _live!;
    _specialLookSent = false;
    _specialLookRevision = null;
    _trafficArrived = false;
    _trafficLookTicket = null;
    _trafficLookRevision = null;
    _trafficLookSent = false;
    if (_probe == null) _pending = _Move(_current!, command, scene.revision);
    _inTransit = true;
    _status = '等待 $command 到达回执';
    _deadline?.cancel();
    _deadline = Timer(
      _steps.firstOrNull?.isRide == true
          ? const Duration(seconds: 120)
          : timeout,
      () {
        _invalidate();
        interrupt('移动超时，请刷新位置');
      },
    );
    if (GpsEdge.isSpecial(command)) {
      final ticket = _ticket;
      final delay = command == 'climb tree'
          ? const Duration(milliseconds: 3500)
          : const Duration(milliseconds: 600);
      _specialLookTimer = Timer(delay, () async {
        _specialLookTimer = null;
        bool valid() => ticket == _ticket && isSpecialLookCommand('look');
        if (!valid()) return;
        _specialLookRevision = _live?.revision ?? scene.revision;
        try {
          final sent = await _dispatch('look', valid);
          if (!valid()) return;
          if (!sent) return interrupt('参考动作位置查询失败，请刷新位置');
          _specialLookSent = true;
        } on Object {
          if (valid()) interrupt('参考动作位置查询失败，请刷新位置');
        }
      });
    }
    notifyListeners();
  }

  bool _specialValid(String command) {
    final scene = _live;
    if (scene == null || scene.name != '莽林之中' && command == 'climb tree') {
      return false;
    }
    if (command == 'climb tree') return scene.description.contains('古树');
    if (command == 'charge') {
      return scene.name == '万梅瀑布' &&
          (scene.description.contains('巨石') ||
              scene.description.contains('脚印'));
    }
    return scene.name == '古树顶' && scene.description.contains('树枝');
  }

  void written(List<String> commands) {
    if (!ready) return;
    if (_travelStopTicket != null && commands.isNotEmpty) {
      _travelStopTicket = null;
      _travelStopCommand = null;
      _ticket++;
    }
    if (commands.any(
      (command) =>
          RegExp(r'^(?:traffic|rideto)\s+').hasMatch(command.trim()) ||
          const {'dismount', 'jump out'}.contains(command.trim()),
    )) {
      interrupt('玩家换乘已接管，请等待新的房间回执');
      _invalidate();
      notifyListeners();
      return;
    }
    final manualEdge = pendingManualEdge;
    if (manualEdge != null &&
        commands.any((line) => const {'stop', 'halt'}.contains(line.trim()))) {
      return interrupt('玩家操作，已停止');
    }
    final moves = commands
        .map((line) => line.trim())
        .where(
          (line) =>
              GpsEdge.isCommand(line) || _live?.exits.contains(line) == true,
        );
    if (moves.isEmpty) {
      if (manualEdge != null) return;
      if (commands.any(
            (line) => const {'look', 'l', 'stop', 'halt'}.contains(line),
          ) &&
          (navigating || _pending != null))
        interrupt('玩家操作，已停止');
      return;
    }
    final manualCommand =
        manualEdge != null &&
        moves.length == 1 &&
        GpsEdge.canonical(moves.single) ==
            GpsEdge.canonical(manualEdge.command);
    if (manualCommand) {
      _manualStartRevision = _live?.revision ?? _manualStartRevision;
      _invalidate();
      _status = '已手动触发机关，等待房间回执';
      notifyListeners();
      return;
    }
    final overlap = _inTransit;
    if (navigating || _pending != null) interrupt('其他移动已接管');
    if (!overlap &&
        commands.length == 1 &&
        _current != null &&
        _live != null &&
        _actualExit(moves.single) != null) {
      _watch(moves.single);
    } else {
      _invalidate();
      _status = '等待新的房间回执';
      notifyListeners();
    }
  }

  void _invalidate() {
    _live = null;
    _current = null;
    _candidates = const [];
  }

  void beginRoom() {
    if (navigating && !_inTransit && pendingManualEdge == null) {
      interrupt('位置已变化，已停止');
    }
    _invalidate();
    if (!_closed) notifyListeners();
  }

  void observe(GpsScene scene) {
    if (_closed || scene.name.isEmpty) return;
    final sentAt =
        _manualStartRevision ??
        _pending?.revision ??
        (_inTransit ? _probe?.revision : null);
    if (sentAt != null && scene.revision <= sentAt) return;
    final previous = _live;
    _live = scene;
    if (!ready) return;
    final manualEdge = pendingManualEdge;
    if (manualEdge != null) {
      final landing = atlas.rooms[manualEdge.to]!;
      if (_matchesLanding(landing, scene)) {
        _current = landing.id;
        _candidates = [landing];
        _status = '已手动到达机关后房间，请确认后继续';
      } else {
        _locate(expected: manualEdge.from);
        _status = '等待手动通过机关，刷新位置后确认';
      }
      notifyListeners();
      return;
    }
    if (previous?.revision == scene.revision) {
      if (_pending != null) return;
      final locationChanged =
          previous!.area != scene.area || previous.name != scene.name;
      if (locationChanged ||
          previous.description != scene.description ||
          !setEquals(previous.exits, scene.exits)) {
        _locate(expected: locationChanged ? null : _current);
        if (navigating && (_probe != null || _current != _steps.first.from))
          return interrupt('房间信息变化，已停止');
      }
      if (recording &&
          (_current != null || locationChanged && candidates.isEmpty)) {
        _tryRecord(scene, null);
      }
      notifyListeners();
      return;
    }
    final ride = _steps.firstOrNull;
    if (ride?.isRide == true &&
        travelMode != GpsTravelMode.walk &&
        _pending != null &&
        _inTransit) {
      if (travelMode == GpsTravelMode.traffic &&
          (!_trafficArrived ||
              !_trafficLookSent ||
              scene.revision <= (_trafficLookRevision ?? scene.revision))) {
        _current = null;
        _candidates = const [];
        _status = '乘车前往${atlas.rooms[ride!.to]!.name} · 车窗外${scene.name}';
        notifyListeners();
        return;
      }
      // 坐骑逐房间返回沿途场景。原发令票据与总超时持续至目标驿站。
      _inTransit = false;
      _locate(expected: ride!.to);
      if (_current != ride.to && travelMode == GpsTravelMode.rideto) {
        _inTransit = true;
        _status = '骑行前往${atlas.rooms[ride.to]!.name} · 途经${scene.name}';
        notifyListeners();
        return;
      }
    }
    final move = _pending;
    if (move != null &&
        GpsEdge.isSpecial(move.command) &&
        (!_specialLookSent ||
            scene.revision <= (_specialLookRevision ?? scene.revision))) {
      _locate(expected: _steps.firstOrNull?.to);
      _status = '等待${move.command}后的真实位置查询';
      notifyListeners();
      return;
    }
    final probe = _probe;
    final sent = _inTransit;
    _pending = null;
    _deadline?.cancel();
    _inTransit = false;
    final expected = _steps.firstOrNull?.isRide == true
        ? _steps.first.to
        : move == null
        ? null
        : atlas.arrival(move.from, move.command);
    _locate(expected: expected);
    if (navigating && move != null && !_steps.first.isRide) {
      final landing = atlas.rooms[_steps.first.to]!;
      if (landing.status == 'map-only' && _matchesLanding(landing, scene)) {
        _current = landing.id;
        _candidates = [landing];
      }
    }
    if (probe != null) {
      _probe = null;
      final possible = candidates
          .where((r) => probe.landings.contains(r.id))
          .toList();
      if (!sent || possible.isEmpty) {
        return interrupt('辨位结果与地图不符，已停止');
      }
      _candidates = possible;
      if (possible.length > 1) {
        if (_startProbe(probe.target, probe.visited)) return;
        return interrupt('没有能继续辨位的共同出口');
      }
      _current = possible.single.id;
      final route =
          itinerary(_current!, probe.target) ??
          atlas.route(_current!, probe.target, preview: true);
      if (route == null) return interrupt('没有已知后续路线');
      _steps = route;
      if (recording) _tryRecord(scene, null);
      _continueWalk(scene);
      return;
    }
    if (navigating) {
      if (move == null ||
          _current != _steps.first.to ||
          _current == move.from) {
        return interrupt('到达位置不符或有歧义，已停止');
      }
      final arrived = _steps.first;
      if (!arrived.isRide &&
          (recording ||
              !arrived.verified ||
              atlas.rooms[arrived.to]!.status == 'map-only')) {
        _tryRecord(scene, move);
      }
      _steps = _steps.sublist(1);
      if (recording && arrived.isRide) _tryRecord(scene, null);
      _continueWalk(scene);
      return;
    }
    if (recording && (_current != null || candidates.isEmpty) ||
        move != null && _current != null)
      _tryRecord(scene, move);
    _status = '${recording ? '采集中 · ' : ''}$_locationText';
    notifyListeners();
  }

  void _continueWalk(GpsScene scene) {
    if (navigating) {
      _queueStep();
    } else {
      _navigationOwner = null;
      _status = '已到达${scene.name}';
      notifyListeners();
    }
  }

  void stop() {
    final travelling =
        travelMode != GpsTravelMode.walk &&
        (travelMode != GpsTravelMode.traffic || !_trafficArrived) &&
        _steps.firstOrNull?.isRide == true &&
        _inTransit &&
        _pending != null;
    interrupt('导航已停止');
    if (travelling) _stopTravel(_ticket);
  }

  Future<void> _stopTravel(int ticket) async {
    final command = travelMode == GpsTravelMode.rideto
        ? 'dismount'
        : 'jump out';
    final action = command == 'dismount' ? '下马' : '下车';
    _travelStopTicket = ticket;
    _travelStopCommand = command;
    bool valid() => ticket == _ticket && isTravelStopCommand(command);
    try {
      final sent = await _dispatch(command, valid);
      if (!valid()) return;
      _status = sent ? '已停止并$action，请刷新位置' : '导航已停止，未能$action，请输入 $command';
    } on Object {
      if (!valid()) return;
      _status = '导航已停止，未能$action，请输入 $command';
    } finally {
      if (_travelStopTicket == ticket) {
        _travelStopTicket = null;
        _travelStopCommand = null;
      }
    }
    notifyListeners();
  }

  void interrupt(String message) {
    if (_closed) return;
    _navigationOwner = null;
    _ticket++;
    _travelStopTicket = null;
    _travelStopCommand = null;
    _trafficArrived = false;
    _trafficLookTicket = null;
    _trafficLookRevision = null;
    _trafficLookSent = false;
    _probe = null;
    _manualStartRevision = null;
    _steps = const [];
    _deadline?.cancel();
    _specialLookTimer?.cancel();
    _specialLookTimer = null;
    _specialLookSent = false;
    _specialLookRevision = null;
    if (_inTransit) _invalidate();
    _pending = null;
    _inTransit = false;
    _status = message;
    notifyListeners();
  }

  void detach() {
    if (_closed) return;
    _invalidate();
    _recording = false;
    _closed = true;
    _navigationOwner = null;
    _probe = null;
    _manualStartRevision = null;
    _deadline?.cancel();
    _specialLookTimer?.cancel();
    _steps = const [];
    _status = '连接已结束，请重新打开地图';
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _deadline?.cancel();
    _specialLookTimer?.cancel();
    super.dispose();
  }
}
