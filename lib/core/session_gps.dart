// [INPUT]: 会话身份、风云端点、结构化房间索引与副本标识、货单和发令队列。
// [OUTPUT]: 当前连接的 gps、方向与换乘复核、下车完成查询和交通停止通知。
// [POS]: GameSession 的导航适配层。面板与传输共享同一定位器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionGps on GameSession {
  GpsController? get activeGps => _gps;

  GpsController get gps {
    if (_gps case final existing?) return existing;
    final generation = _generation;
    final address = connectionAddress.trim();
    final uri = Uri.tryParse(address);
    final endpoint = uri != null && {'ws', 'wss'}.contains(uri.scheme)
        ? uri.replace(userInfo: '', query: '', fragment: '').toString()
        : address.toLowerCase();
    final key =
        phase == SessionPhase.demo ||
            endpoint.isEmpty ||
            connectionAccount.trim().isEmpty
        ? 'demo'
        : _effectiveAnsiAdapter?.json['gpsWorldKey'] as String? ??
              (_officialFengyun
                  ? 'fengyun2026.top:ansi:utf8'
                  : '$protocolId:${ansiProfile.name}:$endpoint:$connectionPort');
    final controller = _gps = GpsController(
      worldKey: key,
      storage: MapStorage(
        key == 'demo' ? key : jsonEncode([key, connectionAccount]),
      ),
      dispatch: (command, valid) async {
        if (!valid() ||
            phase != SessionPhase.playing ||
            generation != _generation ||
            ansiLoginPending ||
            !automation.canNavigate)
          return false;
        return automation.queueMovement(
          command,
          () =>
              valid() &&
              generation == _generation &&
              !ansiLoginPending &&
              (_gps?.isRideCommand(command) == true ||
                  _gps?.isTravelStopCommand(command) == true ||
                  _gps?.isTrafficLookCommand(command) == true ||
                  _gps?.isSpecialLookCommand(command) == true ||
                  _gps?.isSpecialCommand(command) == true ||
                  exits.where((exit) => exit.command == command).length == 1),
          (order) {
            _gpsWriting = true;
            try {
              return _write(order);
            } finally {
              _gpsWriting = false;
            }
          },
        );
      },
    );
    if (isAnsi ? ansiExitsKnown : _gpsExits && _gpsDescription) _gpsScene();
    return controller;
  }

  void _gpsEvent(GameEvent event) {
    if (event.kind == EventKind.combat && event.code == 16) {
      _gps?.interrupt('进入战斗，已停止');
    } else if (event.kind == EventKind.text) {
      _gpsRefusal(visibleText(event.text));
    } else if (!isAnsi &&
        _gpsExits &&
        _gpsDescription &&
        const {
          EventKind.exits,
          EventKind.description,
          EventKind.objects,
          EventKind.removeExit,
          EventKind.clearExits,
          EventKind.removeObject,
        }.contains(event.kind)) {
      _gpsScene();
    }
  }

  static final _trafficCompletion = RegExp(
    r'^(?:>\s*)?一路颠簸，终于到了[^\r\n]{1,64}地界。你跳下马车，只觉天高地阔。$',
  );

  void _gpsRefusal(String text) {
    if (isAnsi && _trafficCompletion.hasMatch(text.trim())) {
      _gps?.completeTraffic();
      return;
    }
    if (RegExp(r'^(?:>\s*)?(?:这个方向没有出路|你不能往|你正忙|你走得太快|你还在战斗|这里没有这个出口)')
        .hasMatch(text.trim())) {
      _gps?.interrupt('移动受阻，请刷新位置');
    }
  }

  bool isRoomPerson(GameAction object) {
    final scene = _evennia;
    if (scene != null) return !scene.itemKeys.contains(object.key);
    if (isAnsi && _ansiRoom.items.contains(object.key)) return false;
    return isAnsi && _ansiRoom.actors.contains(object.key) ||
        vitalsFor(object.key) != null ||
        !AnsiItems.hasQuantity(visibleText(object.label).trim());
  }

  void _gpsScene() {
    final target = _gps;
    if (target == null || !canSend || ansiLoginPending || room.isEmpty) return;
    final scene = _evennia;
    if (scene?.inInstance == true) return;
    final people = <GpsEntry>[], items = <GpsEntry>[];
    for (final object in objects) {
      final name = visibleText(object.label)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (name.isEmpty || name.length > 256 || object.key.length > 256)
        continue;
      final entry = GpsEntry(name: name, id: object.key);
      if (isRoomPerson(object)) {
        people.add(entry);
      } else {
        items.add(entry);
      }
    }
    target.observe(
      GpsScene(
        revision: roomRevision,
        name: visibleText(room).trim(),
        area: scene?.area ?? (isAnsi ? _ansiRoom.area : ''),
        description: scene?.roomId ?? visibleText(description),
        exits: {
          for (final exit in exits)
            if (exit.command.isNotEmpty) exit.command,
        },
        people: people,
        items: items,
      ),
    );
  }

  void _gpsGoods(String command, String source, int revision) {
    if (_gps?.recording != true || revision != roomRevision) return;
    final target = AnsiActor.targetOf(command, {'list'});
    if (target == null || !objects.any((item) => item.key == target)) return;
    try {
      _gps?.merchant(revision, target, [
        for (final row in AnsiCommerce.merchantItems(command, source))
          GpsEntry.product(
            id: row.id,
            name: row.name,
            price: row.price,
            stock: row.stock,
          ),
      ]);
    } on FormatException {
      notice = '这份货单超出地图限制，未采集';
    }
  }
}
