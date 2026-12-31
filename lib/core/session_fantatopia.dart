// [INPUT]: Evennia 已认证消息、幻想國度房间和人物投影。
// [OUTPUT]: 按端点分流传音、合并双路回显、投影场景和信笺。查看操作绑定在场目标。
// [POS]: 幻想國度档案。连接与目录代次归 session_evennia。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

class _FantatopiaReply {
  _FantatopiaReply(this.order, this.npc);

  final String order;
  final ({String ref, GameAction action})? npc;
  final body = StringBuffer();
  GameEvent? owner;
  Timer? timeout;
  bool get roster => order.toLowerCase() == 'who';

  void present(GameSession session, String text) {
    final events = roster
        ? FantatopiaPanels.roster(text)
        : FantatopiaPanels.inspection(
            npc?.action.label ?? order.substring(5),
            text,
            npc?.action,
          );
    session._presentEvenniaPanel(order, events);
    owner = session.panel;
  }
}

class _FantatopiaState extends FantatopiaProjection with _EvenniaState {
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

  _FantatopiaReply? reply;
  static final _look = RegExp(
    r'^look [A-Za-z0-9_#\-\u3400-\u9fff ]{1,256}$',
    caseSensitive: false,
  );

  @override
  void dispose() {
    initialLook?.cancel();
    reply?.timeout?.cancel();
  }

  @override
  void onTextOrder(GameSession session, String order) {
    final previous = reply;
    previous?.timeout?.cancel();
    reply = null;
    if (order.toLowerCase() != 'who' && !_look.hasMatch(order)) {
      if (previous != null && identical(previous.owner, session.panel)) {
        session.closePanel();
      }
      return;
    }
    final query = reply = _FantatopiaReply(order, npcFor(order));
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
        query.roster && FantatopiaPanels.rosterComplete(text)) {
      finishReply(session);
    }
  }

  void checkTarget(GameSession session, {required bool changedRoom}) {
    final query = reply;
    if (query == null || query.roster) return;
    final npc = query.npc;
    if (!changedRoom && (npc == null || npcFor(query.order)?.ref == npc.ref)) {
      return;
    }
    query.timeout?.cancel();
    reply = null;
    if (identical(session.panel, query.owner)) session.closePanel();
  }

  @override
  Set<String> get panelTopics => const {
    'char_inventory',
    'char_stats',
    'char_skills',
    'char_missions',
  };

  @override
  String? topicFor(String order) => FantatopiaPanels.topicFor(order);

  @override
  bool refreshOnOpen(String topic) => topic == 'char_missions';

  @override
  String wireOrder(String order) => switch (topicFor(order)) {
    'char_inventory' => 'inventory',
    'char_stats' => 'score',
    _ => order,
  };

  @override
  List<GameEvent> project(String topic, Map<String, dynamic> data) =>
      FantatopiaPanels.project(topic, data);

  @override
  void receive(GameSession session, EvenniaFrame frame) =>
      session._receiveFantatopia(this, frame);
}

extension _FantatopiaSession on GameSession {
  void _receiveFantatopia(_FantatopiaState scene, EvenniaFrame frame) {
    final topic = frame.topic;
    final data = frame.data;
    if (topic == 'text' || topic == 'prompt') {
      final text = frame.text.replaceAll(_connection!.login.password, '[口令]');
      final plain = AnsiRendition.text(text).trim();
      final roomText = plain.contains('\n出口:');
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
        if (visible.startsWith('氣血(') && visible.endsWith('>')) {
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
    if (topic == 'core_chat') {
      final first = frame.args.firstOrNull;
      final payload = first is Map ? first : data;
      final message = payload['message'] ?? payload['text'] ?? first;
      if (message is! String || message.trim().isEmpty) return;
      final visible = AnsiRendition.text(message).trim();
      if (scene.mirrorsChat(visible, structured: true)) return;
      final category = ansiChannelOverrides.containsKey(topic)
          ? ansiChannelOverrides[topic]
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
        !scene.panelTopics.contains(topic)) {
      return;
    }
    if (topic == 'room_info') {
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
            .takeWhile((block) => !block.startsWith('出口:'))
            .join('\n');
        if (prose.isNotEmpty) {
          _publishGmcpEvent(GameEvent(EventKind.description, prose));
        }
      }
      scene.lastRoomText = '';
      if (previousRoom.isEmpty) {
        scene.initialLook = Timer(const Duration(milliseconds: 700), () {
          if (identical(_evennia, scene) && canSend && !scene.quitting) {
            _write('look');
          }
        });
      }
    }
    if (topic == 'room_info' || topic == 'room_exits') {
      exits = scene.exits;
      _gmcpState.exitsKnown = true;
      automation.receive(GameEvent(EventKind.exits, '', actions: exits));
    }
    if (topic == 'room_entities') {
      scene.initialLook?.cancel();
      scene.checkTarget(this, changedRoom: false);
      objects = scene.objects;
      automation.receive(GameEvent(EventKind.objects, '', actions: objects));
    }
    if (topic.startsWith('room_') && ansiExitsKnown) _gpsScene();
    if (topic == 'char_combat' || topic.startsWith('room_')) {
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
    final fields = GmcpMessage.scalarFields(data);
    _gmcpState.remember(topic, fields, snapshotValues: fields);
    automation.receiveStructured(topic, fields);
    if (!scene.panelTopics.contains(topic)) _notify();
  }
}
