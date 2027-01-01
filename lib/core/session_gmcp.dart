// [INPUT]: 有序 Telnet 事件、ANSI 线路配置和当前角色身份。
// [OUTPUT]: 结构化事件、档案分类传音、GPS 场景、本人状态、脱敏诊断及 ANSI 登录输入。
// [POS]: GMCP 及北侠入境接入 GameSession 和自动化运行器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

class _GmcpSessionState {
  final snapshot = <String, GmcpFields>{};
  final diagnostics = <Map<String, Object?>>[];
  String? pendingRoom;
  String? pendingTextRoom;
  bool exitsKnown = false;

  static const _diagnosticFields = {
    'result',
    'is_self',
    'is_busy',
    'is_fighting',
    'is_end',
    'qi',
    'max_qi',
    'eff_qi',
    'jing',
    'max_jing',
    'eff_jing',
    'jingli',
    'max_jingli',
    'neili',
    'max_neili',
    'enemy_in',
    'enemy_out',
  };
  static final _privateField = RegExp(
    r'password|passwd|(?:^|_)pass(?:_|$)|secret|token|credential|cookie|verification',
    caseSensitive: false,
  );

  void remember(String topic, GmcpFields fields, {GmcpFields? snapshotValues}) {
    fields.removeWhere((key, _) => _privateField.hasMatch(key));
    if (snapshotValues != null) {
      if (!snapshot.containsKey(topic) && snapshot.length >= 64) {
        final oldTopic = snapshot.keys.firstWhere(
          (item) => item != PkuxkxProtocol.statusTopic,
        );
        snapshot.remove(oldTopic);
      }
      snapshot[topic] = Map<String, Object?>.unmodifiable(snapshotValues);
    }
    _append(
      diagnostics,
      Map<String, Object?>.unmodifiable({
        'topic': topic,
        'fields': Map<String, Object?>.unmodifiable({
          for (final entry in fields.entries)
            if (_diagnosticFields.contains(entry.key) &&
                (entry.value is bool || entry.value is num))
              entry.key: entry.value,
        }),
      }),
      80,
    );
  }

  void clearActive() {
    snapshot.clear();
    pendingRoom = null;
    pendingTextRoom = null;
    exitsKnown = false;
  }
}

enum _AnsiLoginPrompt { account, password, enter }

class _AnsiLoginState {
  _AnsiLoginPrompt? prompt;
  Timer? tailReply;
  String submittedAccount = '';
  String? pendingEcho;
  bool accountSent = false, passwordSent = false, enteredMode = false;

  bool includesEcho(String line, {bool tail = false}) {
    final secret = pendingEcho;
    if (secret == null) {
      return false;
    }
    final plain = line.trim();
    return plain.isNotEmpty &&
        (plain == secret || tail && secret.startsWith(plain));
  }

  void reset() {
    tailReply?.cancel();
    tailReply = null;
    prompt = null;
    submittedAccount = '';
    pendingEcho = null;
    accountSent = passwordSent = enteredMode = false;
  }
}

extension GameSessionGmcp on GameSession {
  Map<String, GmcpFields> get gmcpSnapshot =>
      Map<String, GmcpFields>.unmodifiable(_gmcpState.snapshot);
  List<Map<String, Object?>> get gmcpDiagnostics =>
      List<Map<String, Object?>>.unmodifiable(_gmcpState.diagnostics);

  bool get ansiLoginPending => _pkuxkx != null && !_ansiRefresh.entered;
  bool get ansiLoginSensitive =>
      ansiLoginPending && _ansiLogin.prompt == _AnsiLoginPrompt.password;
  bool get ansiLoginAwaitingEnter =>
      ansiLoginPending && _ansiLogin.prompt == _AnsiLoginPrompt.enter;

  List<CharacterValue> get _ansiStatusValues => {
    for (final value in _ansiRefresh.status.values) value.name: value,
    for (final value in _pkuxkx?.playerValues ?? const <CharacterValue>[])
      value.name: value,
  }.values.toList();

  List<CharacterValue> get _ansiPrimaryStatusValues {
    final fields = ansiStatusFields;
    if (fields.isNotEmpty) {
      final values = {for (final value in _ansiStatusValues) value.name: value};
      return [for (final name in fields.skip(1)) ?values[name]];
    }
    if (_pkuxkx == null) {
      return _ansiRefresh.status.primaryValues;
    }
    final values = {for (final value in _ansiStatusValues) value.name: value};
    return [
      for (final name in const [
        '气血',
        '内力',
        '精神',
        '精力',
        '经验',
        '潜能',
        '法力',
        '道行',
        '修为',
        '体力',
        '修炼',
      ])
        ?values[name],
    ].take(6).toList();
  }

  void _receiveGmcp(List<int> bytes) {
    final message = GmcpMessage.decode(
      bytes,
      stripLiteralAnsi: _pkuxkx != null,
    );
    if (message == null) {
      _append(_gmcpState.diagnostics, const <String, Object?>{
        'topic': 'GMCP',
        'error': 'invalid_payload',
      }, 80);
      return;
    }
    final topic = message.topic;
    final List<GmcpFields> rows = message.objects.take(128).toList();
    if (rows.isEmpty) {
      rows.add(<String, Object?>{});
    }
    for (final row in rows) {
      final projection = _pkuxkx?.project(topic, row);
      final fields = projection?.fields ?? GmcpMessage.scalarFields(row);
      final ownStatus = _pkuxkx != null && topic == PkuxkxProtocol.statusTopic;
      final verified = ownStatus && fields['is_self'] == true;
      if (verified) {
        _finishAnsiLogin();
      }
      _gmcpState.remember(
        topic,
        fields,
        snapshotValues: ownStatus
            ? (verified ? _pkuxkx!.playerStatus : null)
            : fields,
      );
      if (projection?.move case final PkuxkxMove move) {
        if (_ansiLogin.passwordSent ||
            _pkuxkx?.playerStatus.isNotEmpty == true) {
          _finishAnsiLogin();
        }
        _applyPkuxkxMove(move);
      }
      if (projection?.event case final GameEvent event) {
        _publishGmcpEvent(event);
      }
      if (!ansiLoginPending) {
        if (projection?.fighting case final bool fighting) {
          automation.receiveCombatState(fighting);
        }
        automation.receiveStructured(topic, fields);
      }
    }
    _notify();
  }

  void _publishGmcpEvent(GameEvent event, {ChatCategory? chatCategory}) {
    _apply(event, chatCategory: chatCategory);
    if (!ansiLoginPending) {
      automation.receive(event);
    }
  }

  void _applyPkuxkxMove(PkuxkxMove move) {
    if (ansiLoginPending) {
      return;
    }
    final alreadyObserved = _gmcpState.pendingTextRoom == move.room;
    _gmcpState.pendingTextRoom = null;
    _gmcpState.pendingRoom = alreadyObserved ? null : move.room;
    _gmcpState.exitsKnown = move.exits != null;
    final event = GameEvent(EventKind.room, move.room);
    if (!alreadyObserved) {
      _ansiRoom.clear();
      _apply(event);
    }
    // ANSI keeps distinct commands that point in the same compass direction.
    if (move.exits case final actions?) {
      exits = actions;
      if (_gps != null && alreadyObserved) _gpsScene();
    }
    if (!alreadyObserved) {
      _syncCatalogScope();
      automation.receive(event);
    }
    if (move.exits case final actions?) {
      automation.receive(GameEvent(EventKind.exits, '', actions: actions));
    }
  }

  void _finishAnsiLogin() {
    if (!ansiLoginPending) {
      return;
    }
    _ansiLogin.tailReply?.cancel();
    _ansiRefresh.entered = true;
    _ansiLogin.prompt = null;
    _ansiLogin.pendingEcho = null;
    _enteredConnection = true;
    _currentConnectionEntered = true;
    _lastEnteredAt = DateTime.now();
  }

  _AnsiLoginPrompt? _ansiLoginPrompt(String plain) {
    final rules =
        _effectiveAnsiAdapter?.lines ?? _ansiRefresh.selection.loginDefaults;
    if (rules?.loginPrompt(plain, true) == true) {
      return _AnsiLoginPrompt.account;
    }
    if (rules?.loginPrompt(plain, false) == true) {
      return _AnsiLoginPrompt.password;
    }
    if (rules?.enterPrompt(plain) == true) {
      return _AnsiLoginPrompt.enter;
    }
    return null;
  }

  void _inspectStructuredAnsiLogin(String plain, {required bool tail}) {
    if (!ansiLoginPending) {
      return;
    }
    final state = _ansiLogin;
    state.tailReply?.cancel();
    final rules =
        _effectiveAnsiAdapter?.lines ?? _ansiRefresh.selection.loginDefaults;
    if (state.passwordSent &&
        (rules?.entered(plain) == true ||
            AnsiRoomObserver.headingName(plain.trim()) != null)) {
      _finishAnsiLogin();
      return;
    }
    final prompt = _ansiLoginPrompt(plain);
    if (prompt == null) {
      return;
    }
    state.prompt = prompt;
    final connection = _connection!;
    if (!connection.autoLogin) {
      return;
    }
    if (!tail) {
      _answerAnsiLoginPrompt(prompt, connection.login, finishPrompt: false);
      return;
    }
    final generation = _generation;
    state.tailReply = Timer(const Duration(milliseconds: 50), () {
      if (generation == _generation &&
          ansiLoginPending &&
          _ansiLoginPrompt(AnsiRendition.text(_ansiTerminal!.current)) ==
              prompt) {
        _answerAnsiLoginPrompt(prompt, connection.login, finishPrompt: true);
      }
    });
  }

  void _answerAnsiLoginPrompt(
    _AnsiLoginPrompt prompt,
    Login login, {
    required bool finishPrompt,
  }) {
    final state = _ansiLogin;
    final id = PkuxkxProtocol.playerId(login.account);
    switch (prompt) {
      case _AnsiLoginPrompt.account:
        if (!state.accountSent && id.isNotEmpty && id != 'new') {
          _submitAnsiLogin(id, finishPrompt: finishPrompt);
        }
      case _AnsiLoginPrompt.password:
        if (state.accountSent &&
            !state.passwordSent &&
            state.submittedAccount == id &&
            login.password.isNotEmpty) {
          _submitAnsiLogin(login.password, finishPrompt: finishPrompt);
        }
      case _AnsiLoginPrompt.enter:
        if (state.passwordSent && !state.enteredMode) {
          _submitAnsiLogin('', finishPrompt: finishPrompt);
        }
    }
  }

  bool _submitAnsiLogin(String input, {bool finishPrompt = true}) {
    if (!canSend ||
        input.length > 8192 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(input)) {
      return false;
    }
    try {
      final bytes = AnsiByteDecoder.encode(
        '$input$ansiLineEnding',
        _ansiEncoding!,
      );
      _tcp!.add(_Telnet.escape(bytes));
    } on Object {
      notice = '入境输入发送失败，请检查连接和字符集';
      _notify();
      return false;
    }
    final state = _ansiLogin;
    state.tailReply?.cancel();
    final id = PkuxkxProtocol.playerId(input);
    if (state.prompt == _AnsiLoginPrompt.account ||
        state.prompt == null && !state.accountSent && id.isNotEmpty) {
      state.accountSent = true;
      state.submittedAccount = id;
      _pkuxkx?.selectPlayer(id);
    } else if (state.prompt == _AnsiLoginPrompt.password ||
        state.prompt == null &&
            state.accountSent &&
            !state.passwordSent &&
            input.isNotEmpty) {
      state.passwordSent = true;
      final secret = input.trim();
      state.pendingEcho = secret.isEmpty ? null : secret;
    } else if (state.prompt == _AnsiLoginPrompt.enter) {
      state.enteredMode = true;
    }
    state.prompt = null;
    if (finishPrompt && _ansiTerminal?.hasText == true) {
      final promptText = _ansiTerminal!.current;
      if (!state.includesEcho(AnsiRendition.text(promptText), tail: true)) {
        _commitAnsiLine(promptText);
      }
      _ansiTerminal!.finishInput();
    }
    _notify();
    return true;
  }
}
