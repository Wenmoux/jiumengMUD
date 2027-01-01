// [INPUT]: 加密 WebSocket、Evennia 帧与档案提供的场景和目录映射。
// [OUTPUT]: 恢复端点频道、确认身份、启用会话插件、绑定快照与文字信笺、逐条发令。
// [POS]: GameSession 的结构化线路。每次登录创建独立投影和目录。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

mixin _EvenniaState {
  List<CharacterValue> get statusValues;
  List<CharacterValue> get primaryPlayerStatus;
  bool get inInstance;
  String get roomId;
  String get area;
  Set<String> get itemKeys;
  void receive(GameSession session, EvenniaFrame frame);
  void onTextOrder(GameSession session, String order, AnsiAdapterMatch? route);
  void dispose();
  List<GameEvent> project(String family, Map<String, dynamic> data);
  final panelFamilies = <String, String>{};
  final snapshots = <String, Map<String, dynamic>>{};

  void bindPanels(AnsiAdapterPackage? adapter) {
    pending = null;
    snapshots.clear();
    panelFamilies.clear();
    for (final rule in adapter?.rules ?? const <AnsiAdapterRule>[]) {
      if (rule.snapshotTopic case final topic?) {
        panelFamilies[topic] = rule.family;
      }
    }
  }

  ({String order, String topic, int room, DateTime expires})? pending;
  bool quitting = false;
  static final credentialCommand = RegExp(
    r'^\s*(?:connect|create|password|passwd|@password)(?:\s|$)',
    caseSensitive: false,
  );
}

extension _EvenniaSession on GameSession {
  Future<void> _connectEvennia(
    Login login,
    EvenniaEndpoint route,
    int generation,
  ) async {
    final id = login.account.trim();
    final label = activeAnsiAdapter?.name ?? connectionAddress.trim();
    if (id.isEmpty ||
        login.password.isEmpty ||
        RegExp(r'["\x00-\x1f\x7f]').hasMatch(id) ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(login.password)) {
      _failed('请在$label入境表单填写有效账号和口令。');
      return;
    }
    _ansiRefresh.reset(keepAdapter: true);
    _ansiRefresh.capturePublicChat = false;
    final adapter = activeAnsiAdapter!;
    final projection = adapter.json['projection'];
    final _EvenniaState state = _evennia = switch (projection) {
      'fantatopia' => _FantatopiaState(),
      _ => throw StateError('适配包未声明可用的结构化投影'),
    };
    state.bindPanels(adapter);
    final socket = await _openWebSocket(
      route.url,
      generation,
      headers: {'Origin': 'https://${route.host}'},
    );
    if (socket == null || generation != _generation) return;
    socket.pingInterval = const Duration(seconds: 30);
    _gmcpState.diagnostics.clear();
    _ansiEncoding = AnsiEncoding.utf8;
    ansiColumns = 0;
    phase = SessionPhase.signingIn;
    notice = '';
    _startSignInTimeout();
    void closed() {
      if (generation != _generation || _disposed) return;
      _failed(
        state.quitting ? '已离开$label' : '与$label断开连接',
        retryable: !state.quitting,
      );
    }

    _incoming = socket
        .where((value) => value is String)
        .cast<String>()
        .listen(
          (raw) {
            if (_disposed || generation != _generation) return;
            final frame = EvenniaFrame.decode(raw);
            if (frame == null) return;
            if (phase == SessionPhase.signingIn) {
              if (frame.topic == 'logged_in') {
                _signInTimeout?.cancel();
                _enteredConnection = _ansiRefresh.entered = true;
                _currentConnectionEntered = true;
                _lastEnteredAt = DateTime.now();
                phase = SessionPhase.playing;
                _restoreLuaOnEntry();
                _notify();
              } else if (frame.topic == 'text' &&
                  RegExp(
                    '密碼錯誤|登入失敗|帳號不存在|incorrect|invalid|does not exist|too many',
                    caseSensitive: false,
                  ).hasMatch(frame.text)) {
                _failed('$label登录失败，请核对账号、口令及登录限制。');
              }
              return;
            }
            if (frame.topic == 'redirect' || frame.topic == 'logged_out') {
              state.quitting = true;
              closed();
              return;
            }
            state.receive(this, frame);
            if (state.panelFamilies.containsKey(frame.topic) &&
                generation == _generation) {
              _storeEvenniaSnapshot(state, frame);
            }
          },
          onError: (Object _) => closed(),
          onDone: closed,
        );
    final accountName = id.contains(' ') ? '"$id"' : id;
    socket.add(EvenniaFrame.command('connect $accountName ${login.password}'));
    _notify();
  }

  void _storeEvenniaSnapshot(_EvenniaState state, EvenniaFrame frame) {
    state.snapshots[frame.topic] = frame.data;
    final pending = state.pending;
    final order = ansiPanels.command;
    if (pending != null && pending.topic == frame.topic) {
      state.pending = null;
      if (panel == null &&
          pending.room == roomRevision &&
          DateTime.now().isBefore(pending.expires)) {
        _openEvenniaPanel(pending.order, frame.topic, frame.data);
      }
    } else if (order != null &&
        panel != null &&
        identical(panel, _ansiRefresh.anchor) &&
        matchAnsiAdapter(order)?.rule.snapshotTopic == frame.topic) {
      if (!_openEvenniaPanel(order, frame.topic, frame.data)) closePanel();
    }
    _notify();
  }

  bool _writeEvennia(List<String> commands) {
    final socket = _ws;
    final state = _evennia;
    if (!canSend ||
        state == null ||
        state.quitting ||
        socket == null ||
        socket.readyState != WebSocket.open ||
        commands.any(
          (order) =>
              !_validLine(order) ||
              order.trimLeft().startsWith('_') ||
              _EvenniaState.credentialCommand.hasMatch(order),
        )) {
      return false;
    }
    try {
      for (final order in commands) {
        socket.add(EvenniaFrame.command(order));
        if (order.trim().toLowerCase() == 'quit') state.quitting = true;
      }
      if (!_gpsWriting) _gps?.written(commands);
      return true;
    } on Object {
      _failed('${activeAnsiAdapter?.name ?? '结构化线路'}指令发送失败', retryable: true);
      return false;
    }
  }

  bool _sendEvennia(
    String input, {
    required bool manual,
    required bool history,
    required bool echo,
  }) {
    final order = input.trim();
    final state = _evennia;
    if (state == null || state.quitting) return false;
    final AnsiAdapterMatch? route;
    try {
      route = _ansiRefresh.manualRaw ? null : matchAnsiAdapter(order);
    } on FormatException catch (error) {
      notice = error.message;
      _notify();
      return false;
    }
    final topic = route?.rule.snapshotTopic;
    final snapshot = state.snapshots[topic];
    final local =
        topic != null &&
        snapshot != null &&
        !_ansiRefresh.manualRaw &&
        _openEvenniaPanel(order, topic, snapshot);
    if ((!local || route?.rule.refreshOnOpen == true) &&
        !_writeEvennia([route?.wireCommand ?? order])) {
      return false;
    }
    state.pending =
        !local && topic != null && !_ansiRefresh.manualRaw && panel == null
        ? (
            order: order,
            topic: topic,
            room: roomRevision,
            expires: DateTime.now().add(connectTimeout),
          )
        : null;
    if (!local && topic == null && !_ansiRefresh.manualRaw) {
      state.onTextOrder(this, order, route);
    }
    if (history) {
      commandHistory.remove(order);
      _append(commandHistory, order, 30);
    }
    if (echo && commandEcho) _apply(GameEvent(EventKind.text, '› $order'));
    _notify();
    return true;
  }

  bool _openEvenniaPanel(
    String order,
    String topic,
    Map<String, dynamic> data,
  ) {
    final family = _evennia!.panelFamilies[topic];
    if (family == null) return false;
    return _presentEvenniaPanel(order, _evennia!.project(family, data));
  }

  bool _presentEvenniaPanel(String order, List<GameEvent> events) {
    if (events.isEmpty) return false;
    _cancelAnsiPanel();
    _syncCatalogScope();
    _ansiRefresh.catalogRequest = catalogLedger.begin(order);
    ansiPanels
      ..command = order
      ..type = ansiPanelType(order) ?? AnsiPanelType.text
      ..title = events.first.catalog!.title
      ..literal = false;
    _rememberCommand(order);
    for (final event in _bindCatalogEvents(events)) {
      _mergePanel(event);
    }
    _ansiRefresh.anchor = panel;
    return true;
  }
}
