// [INPUT]: 已认证 Evennia 消息、主题路由、房间和人物投影。
// [OUTPUT]: 按端点分流传音、合并双路回显、投影场景和信笺。查看操作绑定在场目标。
// [POS]: 结构化场景与文字回执。连接与目录代次归 session_evennia。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

class _EvenniaReply {
  _EvenniaReply(this.panels, this.order, this.wireOrder, this.npc, this.target);
  final String wireOrder;
  final EvenniaPanels panels;
  final String? target;

  final String order;
  final ({String ref, GameAction action})? npc;
  final body = StringBuffer();
  GameEvent? owner;
  Timer? timeout;
  bool get roster => target == null;

  void present(GameSession session, String text) {
    final events = roster
        ? panels.roster(text)
        : panels.inspection(npc?.action.label ?? target!, text, npc?.action);
    session._presentEvenniaPanel(order, events);
    owner = session.panel;
  }
}

mixin _EvenniaEvents on EvenniaProjection {
  late EvenniaPanels panels;
  Timer? initialLook;
  String lastRoomText = '';
  ({String text, bool structured, DateTime expires})? _lastChat;

  bool mirrorsChat(String text, {required bool structured}) {
    final previous = _lastChat;
    final now = DateTime.now();
    if (previous != null &&
        previous.structured != structured &&
        previous.text == text &&
        now.isBefore(previous.expires)) {
      _lastChat = null;
      return true;
    }
    _lastChat = (
      text: text,
      structured: structured,
      expires: now.add(const Duration(seconds: 1)),
    );
    return false;
  }

  _EvenniaReply? reply;
  static final _target = RegExp(r'^[a-zA-Z0-9_#\u3400-\u9fff -]{1,256}$');

  void dispose() {
    initialLook?.cancel();
    reply?.timeout?.cancel();
  }

  void onTextOrder(GameSession session, String order, AnsiAdapterMatch? route) {
    final previous = reply;
    previous?.timeout?.cancel();
    reply = null;
    final target = route?.captures['target'];
    final roster = route?.rule.family == 'players';
    final inspection =
        route?.rule.family == 'person' &&
        target != null &&
        _target.hasMatch(target);
    if (route?.rule.builtin != true || !roster && !inspection) {
      if (previous != null && identical(previous.owner, session.panel)) {
        session.closePanel();
      }
      return;
    }
    final wireOrder = route?.wireCommand ?? order;
    final query = reply = _EvenniaReply(
      panels,
      order,
      wireOrder,
      npcFor(wireOrder),
      roster ? null : target,
    );
    query.present(session, '正在读取…');
    query.timeout = Timer(session.connectTimeout, () => finishReply(session));
  }

  void finishReply(GameSession session) {
    final query = reply;
    if (query == null || query.timeout == null) return;
    query.timeout!.cancel();
    query.timeout = null;
    if (!identical(session.panel, query.owner)) return;
    query.present(
      session,
      query.body.isEmpty ? '未收到详情，请重新查看。' : query.body.toString().trim(),
    );
    session._notify();
  }

  void collect(GameSession session, String text, {required bool prompt}) {
    final query = reply;
    if (query == null ||
        query.timeout == null ||
        !identical(session.panel, query.owner)) {
      return;
    }
    if (text.isNotEmpty) {
      if (query.body.length + text.length >= 1024 * 1024) {
        finishReply(session);
        return;
      }
      query.body.writeln(text);
      query.timeout!.cancel();
      query.timeout = Timer(
        const Duration(milliseconds: 600),
        () => finishReply(session),
      );
    }
    if (prompt && query.body.isNotEmpty ||
        query.roster && panels.rosterComplete(text)) {
      finishReply(session);
    }
  }

  void checkTarget(GameSession session, {required bool changedRoom}) {
    final query = reply;
    if (query == null || query.roster) return;
    final npc = query.npc;
    if (!changedRoom &&
        (npc == null || npcFor(query.wireOrder)?.ref == npc.ref)) {
      return;
    }
    query.timeout?.cancel();
    reply = null;
    if (identical(session.panel, query.owner)) session.closePanel();
  }
}

extension _EvenniaSceneEvents on GameSession {
  void _receiveEvennia(_EvenniaState scene, EvenniaFrame frame) {
    final mapping = scene.mapping;
    final wireTopic = frame.topic;
    final topic = switch (wireTopic) {
      'text' || 'prompt' => wireTopic,
      _ => mapping.topics[wireTopic] ?? scene.panelFamilies[wireTopic],
    };
    if (topic == null) return;
    final data = mapping.fields(topic, frame.data);
    if (topic == 'text' || topic == 'prompt') {
      final text = frame.text.replaceAll(_connection!.login.password, '[口令]');
      final plain = AnsiRendition.text(text).trim();
      final roomText = plain.contains('\n${mapping.exitPrefix}');
      if (roomText) scene.lastRoomText = plain;
      final prose = <String>[];
      var prompt = topic == 'prompt';
      for (final line in text.split('\n')) {
        final visible = AnsiRendition.text(line).trim();
        if (visible.isEmpty) continue;
        final channel = _ansiRefresh.channelOf(line);
        if (channel != null && scene.mirrorsChat(visible, structured: false)) {
          continue;
        }
        if (visible.length <= 1024 &&
            mapping.prompt?.hasMatch(visible) == true) {
          prompt = true;
        } else if (channel == null && topic != 'prompt' && !roomText) {
          prose.add(line);
        }
        _publishGmcpEvent(
          GameEvent(channel == null ? EventKind.text : EventKind.chat, line),
          chatCategory: channel,
        );
      }
      scene.collect(this, prose.join('\n'), prompt: prompt);
      if (prompt) automation.receivePrompt();
      terminalRevision++;
      _notify();
      return;
    }
    if (topic == 'chat') {
      final first = frame.args.firstOrNull;
      final payload = first is Map ? mapping.fields('chat', first) : data;
      final message = payload['message'] ?? payload['text'] ?? first;
      if (message is! String || message.trim().isEmpty) return;
      final visible = AnsiRendition.text(message).trim();
      if (scene.mirrorsChat(visible, structured: true)) return;
      final category = _ansiRefresh.channels.containsKey(wireTopic)
          ? _ansiRefresh.channels[wireTopic]
          : ChatCategory.player;
      _publishGmcpEvent(
        GameEvent(category == null ? EventKind.text : EventKind.chat, message),
        chatCategory: category,
      );
      _notify();
      return;
    }
    final previousRoom = scene.roomId;
    final fighting = scene.fighting;
    if (!scene.apply(topic, frame.args, data) &&
        !scene.panelFamilies.containsKey(wireTopic)) {
      return;
    }
    if (topic == 'room') {
      if (previousRoom != scene.roomId) {
        scene.checkTarget(this, changedRoom: true);
        _publishGmcpEvent(GameEvent(EventKind.room, scene.room));
        _syncCatalogScope();
        if (scene.inInstance) _gps?.interrupt('进入临时副本，已停止导航');
      }
      if (scene.lastRoomText.startsWith('${scene.room}\n')) {
        final blocks = scene.lastRoomText.split('\n\n');
        final prose = blocks
            .skip(2)
            .takeWhile((block) => !block.startsWith(mapping.exitPrefix))
            .join('\n');
        if (prose.isNotEmpty) {
          _publishGmcpEvent(GameEvent(EventKind.description, prose));
        }
      }
      scene.lastRoomText = '';
      if (previousRoom.isEmpty) {
        scene.initialLook = Timer(const Duration(milliseconds: 700), () {
          if (identical(_evennia, scene) && canSend && !scene.quitting) {
            final look = ansiCommand('look');
            if (look != null) _write(look);
          }
        });
      }
    }
    if (topic == 'room' || topic == 'exits') {
      exits = scene.exits;
      _gmcpState.exitsKnown = true;
      automation.receive(GameEvent(EventKind.exits, '', actions: exits));
    }
    if (topic == 'entities') {
      scene.initialLook?.cancel();
      scene.checkTarget(this, changedRoom: false);
      objects = scene.objects;
      automation.receive(GameEvent(EventKind.objects, '', actions: objects));
    }
    final roomEvent = const {'room', 'entities', 'exits'}.contains(topic);
    if (roomEvent && ansiExitsKnown) _gpsScene();
    if (topic == 'combat' || roomEvent) {
      _objectVitals
        ..clear()
        ..addAll(scene.objectVitals);
      if (fighting != scene.fighting) {
        _publishGmcpEvent(
          GameEvent(EventKind.combat, '', code: scene.fighting ? 16 : 17),
        );
      }
      roomNotice = [
        if (scene.inInstance)
          '${scene.instanceName} ${scene.depth}/${scene.depthTotal}',
        if (scene.fighting) '交战中 ${scene.targetName}',
        if (scene.busy) '忙碌中',
      ].join(' · ');
    }
    final fields = GmcpMessage.scalarFields(frame.data);
    _gmcpState.remember(wireTopic, fields, snapshotValues: fields);
    automation.receiveStructured(wireTopic, fields);
    if (!scene.panelFamilies.containsKey(wireTopic)) _notify();
  }
}
