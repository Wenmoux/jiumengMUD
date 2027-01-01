// [INPUT]: 有序 Telnet 事件、ANSI 线路配置和当前角色身份。
// [OUTPUT]: 结构化事件、档案分类传音、GPS 场景、本人状态、脱敏诊断及 ANSI 登录输入。
// [POS]: GMCP 投影和 ANSI 登录状态机共用会话入境信号。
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
  String? statusTopic;

  void remember(String topic, GmcpFields fields, {GmcpFields? snapshotValues}) {
    fields.removeWhere((key, _) => GmcpMessage.privateField(key));
    if (snapshotValues != null) {
      if (!snapshot.containsKey(topic) && snapshot.length >= 64) {
        final oldTopic = snapshot.keys.firstWhere(
          (item) => item != statusTopic,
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
    statusTopic = null;
    pendingRoom = null;
    pendingTextRoom = null;
    exitsKnown = false;
  }
}

class _AnsiLoginState {
  AnsiLoginStep? prompt;
  AnsiLoginStep step = AnsiLoginStep.start;
  final submitted = <AnsiLoginStep>{};
  Timer? tailReply;
  String submittedAccount = '';
  String? pendingEcho;
  bool get passwordSent => submitted.contains(AnsiLoginStep.password);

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
    step = AnsiLoginStep.start;
    submitted.clear();
  }
}

extension GameSessionGmcp on GameSession {
  Map<String, GmcpFields> get gmcpSnapshot =>
      Map<String, GmcpFields>.unmodifiable(_gmcpState.snapshot);
  List<Map<String, Object?>> get gmcpDiagnostics =>
      List<Map<String, Object?>>.unmodifiable(_gmcpState.diagnostics);

  bool get ansiLoginPending =>
      _ansiTerminal != null &&
      !_ansiRefresh.entered &&
      (_ansiLogin.prompt != null ||
          (_effectiveAnsiAdapter?.lines.waitForEntry ??
              _ansiRefresh.selection.loginDefaults?.waitForEntry ??
              false));
  bool get ansiLoginSensitive =>
      ansiLoginPending && _ansiLogin.prompt == AnsiLoginStep.password;
  bool get ansiLoginAwaitingEnter =>
      ansiLoginPending && _ansiLogin.prompt == AnsiLoginStep.enter;

  List<CharacterValue> get _ansiStatusValues => {
    for (final value in _ansiRefresh.status.values) value.name: value,
    for (final value
        in _gmcpProjection?.playerValues ?? const <CharacterValue>[])
      value.name: value,
  }.values.toList();

  List<CharacterValue> get _ansiPrimaryStatusValues {
    final fields = ansiStatusFields;
    if (fields.isNotEmpty) {
      final values = {for (final value in _ansiStatusValues) value.name: value};
      return [for (final name in fields.skip(1)) ?values[name]];
    }
    final mapping = _gmcpProjection?.mapping;
    if (mapping == null) return _ansiRefresh.status.primaryValues;
    final values = {for (final value in _ansiStatusValues) value.name: value};
    final names = {
      for (final vital in mapping.vitals) vital.$1,
      for (final label in mapping.labels.entries)
        if (mapping.numbers.contains(label.key)) label.value,
      for (final value in _ansiRefresh.status.primaryValues) value.name,
    };
    return [for (final name in names) ?values[name]].take(6).toList();
  }

  void _bindGmcpProjection() {
    final mapping = _ansiRefresh.selection.gmcp;
    _gmcpState.clearActive();
    _gmcpProjection = mapping == null
        ? null
        : GmcpProjection(mapping, connectionAccount);
    _gmcpState.statusTopic = _gmcpProjection?.statusTopic;
  }

  void _receiveGmcp(List<int> bytes) {
    final message = GmcpMessage.decode(
      bytes,
      stripLiteralAnsi: _gmcpProjection?.mapping.stripLiteralAnsi ?? false,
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
      final projection = _gmcpProjection?.project(topic, row);
      final fields = projection?.fields ?? GmcpMessage.scalarFields(row);
      final ownStatus = topic == _gmcpProjection?.statusTopic;
      final verified = ownStatus && fields['is_self'] == true;
      if (verified) {
        _finishAnsiLogin();
      }
      _gmcpState.remember(
        topic,
        fields,
        snapshotValues: ownStatus
            ? (verified ? _gmcpProjection!.playerStatus : null)
            : fields,
      );
      if (projection?.move case final GmcpMove move) {
        if (_ansiLogin.passwordSent ||
            _gmcpProjection?.playerStatus.isNotEmpty == true) {
          _finishAnsiLogin();
        }
        _applyGmcpMove(move);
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

  void _applyGmcpMove(GmcpMove move) {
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
    if (_currentConnectionEntered) return;
    _ansiLogin.reset();
    _ansiRefresh.entered = true;
    _enteredConnection = true;
    _currentConnectionEntered = true;
    _lastEnteredAt = DateTime.now();
    _reconnectAttempts = 0;
    notice = '';
  }

  Iterable<AnsiLineRules> get _loginRules {
    final selection = _ansiRefresh.selection;
    return {
      if (!identical(selection.package, selection.generic))
        selection.package?.lines,
      selection.loginDefaults,
      selection.generic?.lines,
    }.whereType<AnsiLineRules>();
  }

  // 只检查终端实际显示的行。尾行在下一次覆写或换行时重新判定。
  void _inspectAnsiLogin(String line, {required bool tail}) {
    final state = _ansiLogin;
    if (state.tailReply != null) {
      state.tailReply?.cancel();
      state.tailReply = null;
      state.prompt = null;
    }
    if (line.isEmpty || line.length > 1024) return;
    final selection = _ansiRefresh.selection;
    final rules = _loginRules;
    final ampCommand = ansiCommand('ampInventory');
    if (ampCommand != null && line.contains(ampCommand)) {
      _ansiRefresh.ampAdvertised = true;
    }
    final graph = rules.map((r) => r.transitions).nonNulls.firstOrNull;
    bool accepts(AnsiLoginStep step) =>
        graph == null || graph[state.step]?.contains(step) == true;
    final entry = rules.where((r) => r.hasEntryPatterns).firstOrNull;
    if (accepts(AnsiLoginStep.entered) && entry?.entered(line) == true) {
      _finishAnsiLogin();
      if (_connection!.autoLogin) _scheduleAnsiLook();
      return;
    }
    if (state.passwordSent &&
        (selection.package?.lines.heading(line) != null ||
            AnsiRoomObserver.headingName(line) != null)) {
      _finishAnsiLogin();
      return;
    }
    final encoding = rules.where((r) => r.encodingPrompt != null).firstOrNull;
    final takeover = selection.package?.lines;
    final namePrompt = rules.where((r) => r.hasAccountPrompt).firstOrNull;
    final passwordPrompt = rules.where((r) => r.hasPasswordPrompt).firstOrNull;
    final enterPrompt = rules.where((r) => r.hasEnterPrompt).firstOrNull;
    final login = _connection!.login;
    final account = login.account.trim();
    final AnsiLoginStep step;
    final String input;
    if (encoding != null && line.contains(encoding.encodingPrompt!)) {
      step = AnsiLoginStep.encoding;
      input = encoding.encodingCommand!;
    } else if (namePrompt?.loginPrompt(line, true) == true) {
      step = AnsiLoginStep.account;
      input = account;
    } else if (passwordPrompt?.loginPrompt(line, false) == true) {
      step = AnsiLoginStep.password;
      input = login.password;
    } else if (enterPrompt?.enterPrompt(line) == true) {
      step = AnsiLoginStep.enter;
      input = '';
    } else if (takeover != null && takeover.takeoverPrompt(line)) {
      step = AnsiLoginStep.takeover;
      input = takeover.takeoverCommand!;
    } else {
      return;
    }
    if (state.submitted.contains(step)) {
      if (step == AnsiLoginStep.password) state.prompt = step;
      return;
    }
    if (!accepts(step)) return;
    state.prompt = step;
    if (!_connection!.autoLogin ||
        (input.isEmpty && step != AnsiLoginStep.enter)) {
      return;
    }
    if (step == AnsiLoginStep.account || step == AnsiLoginStep.password) {
      if (account.isEmpty || account.toLowerCase() == 'new') return;
      if (step == AnsiLoginStep.password && state.submittedAccount != account) {
        return;
      }
    }
    if (step == AnsiLoginStep.takeover && !state.passwordSent) return;
    final generation = _generation;
    void submit() {
      if (generation != _generation ||
          _disposed ||
          _ansiRefresh.entered ||
          !identical(selection.package, _effectiveAnsiAdapter) ||
          state.prompt != step ||
          tail &&
              AnsiRendition.text(_ansiTerminal?.current ?? '').trim() != line) {
        return;
      }
      _submitAnsiLogin(input, finishPrompt: tail);
    }

    if (tail) {
      state.tailReply = Timer(const Duration(milliseconds: 50), submit);
    } else {
      submit();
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
    state.tailReply = null;
    final step = state.prompt;
    if (step != null) {
      state.step = step;
      state.submitted.add(step);
    }
    if (step == AnsiLoginStep.encoding) {
      final rules = _loginRules
          .where((r) => r.encodingCommand != null)
          .firstOrNull;
      if (rules != null && input == rules.encodingCommand) {
        final encoding = AnsiEncoding.values.byName(rules.encoding);
        _ansiEncoding = encoding;
        _ansiDecoder?.setEncoding(encoding);
      }
    } else if (step == AnsiLoginStep.account) {
      state.submittedAccount = input.trim();
      _gmcpProjection?.selectPlayer(state.submittedAccount);
    } else if (step == AnsiLoginStep.password) {
      final secret = input.trim();
      state.pendingEcho = secret.isEmpty ? null : secret;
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
