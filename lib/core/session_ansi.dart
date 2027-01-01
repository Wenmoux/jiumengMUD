// [INPUT]: Telnet 事件、ANSI 解码、风云使命回包、AMP 装备帧和房间观察。
// [OUTPUT]: 分流结构化指令；按序提交场景、GPS 回执、登录提示与逻辑行。
// [POS]: ANSI 传输入口；声明分隔交给 session_ansi_rules，查询发布交给 session_ansi_panels。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

final _ansiPromptPrefix = RegExp(r'^>\s*');

extension GameSessionAnsi on GameSession {
  void _suspendAnsiTasks() {
    _suspendAnsiShooter();
  }

  void _disposeAnsiTasks() {
    _cancelAnsiRepeat();
    _disposeAnsiShooter();
  }

  String get ansiPlayerAccount => _connection?.login.account ?? '';
  String get protocolId => isAnsi ? 'ansi' : protocol.id;
  String get connectionScope => isAnsi ? ansiProfile.scope : protocolId;
  String ansiShortcutScope() => isAnsi
      ? jsonEncode([
          connectionScope,
          _connection!.endpoint.address.toLowerCase(),
          _connection!.endpoint.port,
        ])
      : 'zj';

  bool get ansiExitsKnown => _ansiRoom.exitsKnown || _gmcpState.exitsKnown;
  bool get ansiRawMode => isAnsi && _ansiRefresh.rawMode;
  bool get ansiPanelReading =>
      ansiPanels.waiting ||
      _ansiRefresh.catalogRequest?.result == CatalogResult.reading;

  bool get _ansiQueryBusy =>
      _ansiRefresh.mission != null ||
      ansiPanelReading ||
      ansiPanels.paging ||
      ansiPanels.confirmationPrompt != null ||
      ansiEnvironment.waiting ||
      _ansiRefresh.automationQuery != null ||
      _ansiRefresh.queryDraining ||
      _ansiRefresh.actorProbe?.sent == true ||
      _ansiRefresh.queuedPanel != null;

  void _receiveAnsiChunk(
    List<int> chunk,
    AnsiByteDecoder decoder,
    AnsiTerminalBuffer terminal, {
    bool endOfRecord = false,
    String? decodedText,
  }) {
    if (endOfRecord &&
        (!terminal.canEndRecord || _ansiRefresh.inventory.inFrame)) {
      return;
    }
    var text =
        decodedText ??
        (endOfRecord
            ? (terminal.hasText ? '\n' : '')
            : _ansiRefresh.inventory.add(decoder.add(chunk)));
    if (text.isNotEmpty) {
      debugTrace.record(
        direction: 'receive.raw',
        protocol: protocolId,
        text: text,
        meta: {'endOfRecord': endOfRecord},
      );
    }
    if (_ansiRefresh.ampDrain && !_ansiRefresh.inventory.waiting) {
      _ansiRefresh.ampDrain = false;
      _ansiRefresh.inventory.clear();
      _finishAnsiDrain();
    }
    if (!_ansiRefresh.inventory.waiting &&
        _ansiRefresh.ampInventoryQuery &&
        ansiPanels.waiting) {
      if (_ansiRefresh.waitingEquipmentChange) {
        if (text.isEmpty) {
          if (_completeAnsiEquipmentUpdate(_ansiInventoryEvents())) return;
          _waitForAnsiEquipmentUpdate();
        }
      } else {
        if (_isAnsiEquipmentChange(ansiPanels.command ?? '')) {
          ansiPanels.title = '行囊';
        }
        ansiPanels.waiting = false;
        _publishAnsiPanel();
      }
    }
    if (decodedText == null) {
      final adapter = _effectiveAnsiAdapter;
      if (adapter?.recordEnd != null) {
        if (endOfRecord) {
          final suffix = _ansiRefresh.recordSuffix;
          _ansiRefresh.recordSuffix = '';
          if (suffix.isNotEmpty) {
            _receiveAnsiChunk([], decoder, terminal, decodedText: suffix);
          }
          _receiveAnsiChunk(
            [],
            decoder,
            terminal,
            decodedText: terminal.hasText ? '\n' : '',
            endOfRecord: true,
          );
        } else {
          _receiveAnsiDeclaredRecords(text, adapter!, decoder, terminal);
        }
        return;
      }
      if (_ansiRefresh.recordSuffix.isNotEmpty) {
        text = _ansiRefresh.recordSuffix + text;
        _ansiRefresh.recordSuffix = '';
      }
    }
    if (text.isEmpty) {
      if (endOfRecord) _finishAnsiTelnetRecord();
      return;
    }
    final legacyAutoLogin =
        ansiProfile == AnsiProfile.xianlv && _connection!.autoLogin;
    final loginText = !_ansiRefresh.entered && legacyAutoLogin
        ? StringBuffer()
        : null;
    final previousExtended = terminal.hasExtendedLine;
    final completed = terminal.pushLines(text, plainOutput: loginText);
    if (loginText != null &&
        !terminal.hasExtendedLine &&
        completed.every((row) => identical(row.display, row.logical))) {
      _autoAnsiLogin(
        loginText.toString(),
        connection: _connection!.login,
        decoder: decoder,
      );
    }
    if (completed.isEmpty &&
        !terminal.displayChanged &&
        previousExtended == terminal.hasExtendedLine) {
      return;
    }
    var collectingPanel =
        ansiPanels.waiting || ansiPanels.confirmationPrompt != null
        ? ansiPanels.revision
        : null;
    var publishPanel = ansiPanels.waiting;
    void followConfirmation(String plain, {bool tail = false}) {
      if (collectingPanel != ansiPanels.revision ||
          !ansiPanels.followConfirmation(plain, tail: tail)) {
        return;
      }
      final repeat = _ansiRefresh.repeat;
      if (repeat != null &&
          repeat.query == collectingPanel &&
          ansiPanels.confirmationPrompt != null) {
        repeat.query = ansiPanels.revision;
      }
      collectingPanel = ansiPanels.revision;
      publishPanel = true;
    }

    var completedPrompt = false;
    var actorResponse = false;
    var regularResponse = false;
    for (final row in completed) {
      final original = row.logical;
      if (original == null) {
        if (!ansiLoginPending) {
          _enterAnsiRawMode(AnsiTerminalBuffer.lineLimitReason);
        }
        _commitAnsiLine(row.display);
        continue;
      }
      // 屏宽处恰好显示为「>」时，完整行仍可能带有拒绝，保留提示后的正文。
      final line =
          !identical(original, row.display) &&
              AnsiRendition.text(row.display).trim() == '>'
          ? original.replaceFirst('>', '')
          : original;
      final plain = AnsiRendition.text(line);
      final trimmed = plain.trim();
      if (!_ansiRefresh.entered && _pkuxkxLogin.includesEcho(plain)) {
        _replaceAnsiTail(null);
        continue;
      }
      if (ansiLoginPending) {
        _inspectPkuxkxLogin(plain, tail: false);
        if (ansiLoginPending) {
          _commitAnsiLine(row.display);
          continue;
        }
      }
      receiveLuaPluginLine(line, visible: plain);
      if (_missionLine(plain)) {
        _replaceAnsiTail(null);
        _append(terminalLog, GameEvent(EventKind.text, row.display), 900);
        continue;
      }
      _inspectGenericLogin(plain, tail: false);
      final backgroundDocument = _ansiRefresh.automationQuery != null;
      _readAnsiAutomationQuery(line);
      followConfirmation(plain);
      if (trimmed.startsWith('>')) {
        _finishAnsiDrain();
        if (trimmed == '>') {
          completedPrompt = true;
          automation.receivePrompt();
        }
      }
      final category = _ansiRefresh.channelOf(plain);
      if (category != null) {
        ansiEnvironment.line(plain);
        ansiPanels.line(
          line,
          visible: plain,
          finishPrompt: _canFinishAnsiPrompt,
        );
        _ansiRefresh.actorProbe?.reply.line(line);
        _replaceAnsiTail(null);
        _append(chat, ChatMessage(row.display, category, DateTime.now()), 200);
        automation.receive(
          GameEvent(EventKind.chat, line.replaceFirst(_ansiPromptPrefix, '')),
        );
        continue;
      }
      if (_readAnsiActorProbe(line)) {
        _replaceAnsiTail(null);
        _append(terminalLog, GameEvent(EventKind.text, row.display), 900);
        actorResponse = true;
        continue;
      }
      regularResponse = true;
      ansiEnvironment.line(plain);
      _ansiRefresh.status.observe(plain);
      final documentLine =
          backgroundDocument ||
          ansiPanels.waiting &&
              (_ansiRefresh.ruleMatch != null ||
                  ansiPanels.documentQuery ||
                  {
                    AnsiPanelType.commerce,
                    AnsiPanelType.activation,
                    AnsiPanelType.skills,
                    AnsiPanelType.character,
                    AnsiPanelType.inventory,
                    AnsiPanelType.map,
                  }.contains(ansiPanels.type));
      ansiPanels.line(line, visible: plain, finishPrompt: _canFinishAnsiPrompt);
      _commitAnsiLine(row.display);
      final lines = _effectiveAnsiAdapter?.lines;
      if (!documentLine && lines != null) {
        final button = lines.button(
          trimmed.replaceFirst(_ansiPromptPrefix, ''),
        );
        if (button != null) {
          final remaining = shortcuts.where((item) => item.key != button.key);
          shortcuts = [...remaining.take(63), button];
          automation.receive(
            GameEvent(EventKind.shortcuts, line, actions: [button]),
          );
          continue;
        }
      }
      // 查询题头和编号名册不是房间，保留原场景与在场人物。
      if (documentLine && !_ansiRefresh.queryRoom) {
        final candidate = _ansiRefresh.roomCandidate;
        if (lines?.heading(trimmed) != null ||
            AnsiRoomObserver.headingName(trimmed, pkuxkx: _pkuxkx != null) !=
                null) {
          candidate
            ..clear()
            ..add(line);
        } else if (candidate.isNotEmpty && candidate.length < 120) {
          candidate.add(line);
        }
        if (candidate.isNotEmpty &&
            (lines?.exits(trimmed) != null ||
                AnsiRoomObserver.exitLine(trimmed, pkuxkx: _pkuxkx != null))) {
          for (final roomLine in candidate) {
            _observeAnsiScene(roomLine);
          }
          candidate.clear();
          continue;
        }
        if (trimmed == '>') {
          _ansiRoom.observe('>');
          candidate.clear();
        } else {
          automation.receive(
            GameEvent(EventKind.text, line.replaceFirst(_ansiPromptPrefix, '')),
          );
        }
        continue;
      }
      _observeAnsiScene(line, visible: plain);
    }
    final extended = terminal.hasExtendedLine;
    final missionTail =
        (_ansiRefresh.mission != null || _ansiRefresh.missionTimedOut) &&
        _missionLine(AnsiRendition.text(terminal.current), preview: true);
    final tail = extended || missionTail ? '' : terminal.current;
    final plainTail = AnsiRendition.text(tail);
    final loginEcho =
        !_ansiRefresh.entered &&
        _pkuxkxLogin.includesEcho(plainTail, tail: true);
    final actorTail =
        !ansiLoginPending && _readAnsiActorProbe(tail, tail: true) ||
        (actorResponse && !regularResponse);
    if (actorTail || loginEcho || missionTail) {
      _replaceAnsiTail(null);
    } else if (!extended || terminal.displayChanged) {
      final display = extended ? terminal.current : tail;
      _replaceAnsiTail(
        display.isEmpty ? null : GameEvent(EventKind.text, display),
      );
    }
    if (ansiLoginPending) {
      if (!loginEcho && !extended) {
        _inspectPkuxkxLogin(plainTail, tail: true);
      }
      if (ansiLoginPending) {
        ansiColumns = mathMax(ansiColumns, terminal.widestColumn);
        terminalRevision++;
        _notify();
        return;
      }
    }
    if (!loginEcho && !extended) _inspectGenericLogin(plainTail, tail: true);
    if (!actorTail) followConfirmation(plainTail, tail: true);
    final tailPrompt = plainTail.trim() == '>';
    final prompt = completedPrompt || tailPrompt;
    var equipmentRefreshed = false;
    if (prompt) {
      if (tailPrompt) automation.receivePrompt();
      _finishAnsiDrain();
      if (_ansiRefresh.inventory.snapshot == null &&
          ansiPanels.waiting &&
          AnsiRendition.text(ansiPanels.source).trim().isEmpty) {
        equipmentRefreshed = _refreshEmptyAnsiEquipmentReceipt();
      }
      if (tailPrompt) {
        _ansiRoom.observe('>');
        _ansiRefresh.queryRoom = false;
        _ansiRefresh.roomCandidate.clear();
        _ansiRefresh.status.observe('>');
      }
      _onAnsiAutoHealth();
      if (!_ansiRefresh.rawMode &&
          legacyAutoLogin &&
          _effectiveAnsiAdapter?.json['connectCommands'] == null &&
          _ansiRefresh.entered &&
          _ansiRoom.exitsKnown &&
          !_ansiRefresh.initialStatus &&
          panel == null &&
          ansiPanels.confirmationPrompt == null &&
          ansiPanels.failure == null &&
          !ansiPanels.waiting) {
        _ansiRefresh.initialStatus = true;
        if (_writeAnsiCommand('hp')) {
          _beginAnsiDrain();
        }
      }
    }
    ansiEnvironment.tail(tail);
    _readAnsiAutomationQuery(tail, tail: true);
    if (!equipmentRefreshed &&
        publishPanel &&
        collectingPanel == ansiPanels.revision &&
        !actorTail) {
      ansiPanels.updateTail(tail, finishPrompt: _canFinishAnsiPrompt);
      if (ansiPanels.failure != null) {
        if (!prompt) _beginAnsiDrain();
        final request = _ansiRefresh.catalogRequest;
        if (request != null) {
          catalogLedger.fail(request, ansiPanels.failure!);
        }
      }
      _publishAnsiPanel(linesArrived: completed.isNotEmpty);
      if (!ansiPanels.waiting) _ansiRefresh.panelTimeout?.cancel();
      if (!ansiEnvironment.waiting) {
        _ansiRefresh.environmentTimeout?.cancel();
      }
    }
    if (endOfRecord) _finishAnsiTelnetRecord();
    if (prompt) _runConnectCommands();
    ansiColumns = mathMax(ansiColumns, terminal.widestColumn);
    terminalRevision++;
    _notify();
  }

  void _commitAnsiLine(String text) =>
      _replaceAnsiTail(GameEvent(EventKind.text, text), committed: true);

  void _replaceAnsiTail(GameEvent? next, {bool committed = false}) {
    final old = _ansiTail;
    void update(List<GameEvent> output) {
      final index = old == null ? -1 : output.lastIndexOf(old);
      if (next == null) {
        if (index >= 0) output.removeAt(index);
      } else if (index >= 0) {
        output[index] = next;
      } else {
        _append(output, next, 900);
      }
    }

    update(log);
    update(terminalLog);
    _ansiTail = committed ? null : next;
  }

  Future<void> loadAnsiRoomConfiguration() async {
    if (!isAnsi || usesEvennia) return;
    final generation = _generation;
    Map<String, String> directions;
    try {
      directions = await ClientPreferences.instance.loadAnsiDirections(
        ansiShortcutScope(),
      );
    } on Object {
      directions = const {};
    }
    if (generation != _generation || _disposed) return;
    ansiDirections
      ..clear()
      ..addAll(directions);
    if (!ansiExitsKnown) {
      exits = _configuredAnsiDirections();
      _notify();
    }
  }

  List<GameAction> _configuredAnsiDirections() => [
    for (final entry in ansiDirections.entries)
      if (ansiDirectionLabels.containsKey(entry.key) &&
          entry.value.trim().isNotEmpty)
        GameAction(
          key: entry.key,
          label: ansiDirectionLabels[entry.key]!,
          command: entry.value.trim(),
        ),
  ];

  Future<void> saveAnsiDirections(Map<String, String> directions) async {
    if (!isAnsi) return;
    ansiDirections
      ..clear()
      ..addAll(directions);
    await ClientPreferences.instance.saveAnsiDirections(
      ansiShortcutScope(),
      ansiDirections,
    );
    if (!usesEvennia && !_ansiRoom.exitsKnown) {
      exits = _configuredAnsiDirections();
      _notify();
    }
  }

  void _discardAnsiPartial() {
    _replaceAnsiTail(null);
    _ansiRoom.clear();
    ansiDirections.clear();
    _ansiRefresh.reset(keepAdapter: true);
  }

  List<int> _encodeAnsiCommand(String input) => _Telnet.escape(
    AnsiByteDecoder.encode(
      '$input$ansiLineEnding',
      _ansiEncoding ?? _connection!.encoding,
    ),
  );

  bool _writeAnsiCommand(
    String input, {
    bool manual = false,
    bool sceneRefresh = false,
  }) {
    if (_tcp == null || !isAnsi || ansiLoginPending) {
      return false;
    }
    if (allowsMissions && input.split(ansiLineEnding).any(isMissionCommand) ||
        input.startsWith('_ansi_') ||
        input.startsWith('_catalog_') ||
        containsRobotMenuCommand(input)) {
      notice = '本地操作不能作为游戏命令发送，请通过对应入口执行。';
      _notify();
      return false;
    }
    final leavingPager =
        input == 'q' &&
        (ansiPanels.waiting || ansiPanels.paging) &&
        ansiPanels.confirmationPrompt == null &&
        !_ansiRefresh.queryDraining;
    if (!_ansiRefresh.queryDispatch && !leavingPager && _ansiQueryBusy) {
      notice = '旧查询未结束，本次命令未发送；请等回包或提示符后重试。';
      _notify();
      return false;
    }
    if (input == 'hp' && ansiAutoMovesRunning) {
      // 用户查询优先；延后本轮巡检，不混入仍在收集的弹窗正文。
      if (ansiPanels.waiting) {
        Future<void>.delayed(Duration.zero, () {
          if (!_disposed && ansiAutoMovesRunning) {
            automation.auxiliary.invokeTrigger('ansi-auto-health-poll');
          }
        });
        return true;
      }
    }
    try {
      // 机器人不经过输入框，须在同一出口清除旧提示符，避免粘住首行回包。
      if (ansiPanels.isPrompt(_ansiTerminal?.current ?? '')) {
        _ansiTerminal?.finishInput();
      }
      if (input == 'hp' && ansiAutoMovesRunning) {
        _ansiRefresh.autoHealth
          ..waiting = true
          ..revision = _ansiRefresh.status.hpRevision;
      }
      debugTrace.record(
        direction: 'send',
        protocol: protocolId,
        text: input,
        meta: {'manual': manual},
      );
      _tcp!.add(_encodeAnsiCommand(input));
      if (!sceneRefresh && _ansiRefresh.entered) {
        final orders = input.split(RegExp(r'[\r\n]+'));
        if (!_gpsWriting) _gps?.written(orders);
        if (_refreshAfterMove) _trackAnsiMovement(orders);
      }
      _gmcpState.pendingTextRoom = null;
      if (_ansiRefresh.rawMode) {
        if (!_localCommandMenu &&
            panel != null &&
            identical(panel, _ansiRefresh.anchor)) {
          closePanel();
        }
        _endAnsiFallback();
      }
      _ansiRefresh.status.begin(input);
      return true;
    } on FormatException {
      notice = '当前字符集不能发送这些文字，请改用 UTF-8 或检查输入';
      _notify();
    } on Object {
      notice = '命令发送失败，请检查连接';
      _notify();
    }
    return false;
  }

  bool _sendAnsi(
    String input, {
    bool echo = true,
    bool history = false,
    bool sensitive = false,
    bool manual = false,
  }) {
    if (manual) cancelTypedCommands();
    if (!isAnsi ||
        !canSend ||
        input.length > 8192 ||
        containsRobotMenuCommand(input) ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(input)) {
      return false;
    }
    if (ansiLoginPending) {
      return manual && _submitAnsiLogin(input);
    }
    if (isMissionCommand(input)) return _openMission();
    if (_isAnsiQueryInput(input)) return _handleAnsiQueryInput(input);
    if (input.startsWith('_catalog_')) return _handleCatalogAction(input);
    if (usesEvennia) {
      return _sendEvennia(
        input,
        manual: manual,
        history: history && !sensitive,
        echo: echo && !sensitive,
      );
    }
    if (input == 'q' && (ansiPanels.waiting || ansiPanels.paging)) {
      if (!_writeAnsiCommand('q')) return false;
      ansiPanels.waiting = false;
      ansiPanels.paging = false;
      _beginAnsiDrain();
      closePanel();
      return true;
    }
    _cancelAnsiRepeat();
    if (input.startsWith('_ansi_env_')) return handleAnsiPanelAction(input);
    if (input.startsWith('_ansi_skill_')) return handleAnsiSkillAction(input);
    if (input.startsWith('_ansi_shooter')) {
      return handleAnsiShooterAction(input);
    }
    if (input == 'stop') _stopAnsiShooter();
    if (input == 'stop' && ansiAutoMovesRunning) {
      automation.auxiliary.pauseTriggers();
    }
    if (input == '_ansi_next_page') {
      return ansiPanels.paging &&
          requestAnsiPanel('', title: ansiPanels.title, page: true);
    }
    if (input == '_ansi_adapter_close') {
      closePanel();
      return true;
    }
    if (input.startsWith('_ansi_panel ')) {
      return _requestAnsiOperationPanel(
        input.substring('_ansi_panel '.length).trim(),
        manual: manual,
      );
    }
    if (input.startsWith('_ansi_sequence ')) {
      try {
        final data = jsonDecode(input.substring('_ansi_sequence '.length));
        if (data is! List ||
            data.isEmpty ||
            data.length > 40 ||
            data.any(
              (e) => e is! String || !_validLine(e) || e.startsWith('_'),
            )) {
          return false;
        }
        return _writeCommands(data.cast<String>());
      } on FormatException {
        return false;
      }
    }
    if (!_ansiRefresh.manualRaw) {
      try {
        final adapterMatch = matchAnsiAdapter(input);
        if (adapterMatch != null) {
          return routeAnsiAdapterCommand(input, adapterMatch);
        }
      } on FormatException catch (error) {
        notice = 'ANSI 适配路由失败：${error.message}';
        _notify();
        return false;
      }
    }
    final textOnly =
        _ansiRefresh.manualRaw ||
        _effectiveAnsiAdapter?.json['panels']?['unmatched'] == 'text';
    final kind = textOnly ? null : AnsiPanels.classify(input);
    if (kind == AnsiPanelType.environment) {
      final match = RegExp(
        r'^(set|unset)\s+([A-Za-z][A-Za-z0-9_/-]*)(?:\s+(.*))?$',
      ).firstMatch(input);
      if (input.trim() == 'set') return requestAnsiEnvironment(manual: manual);
      if (match != null) {
        return changeAnsiEnvironment(
          match[2]!,
          match[1] == 'unset' ? null : (match[3] ?? ''),
          manual: manual,
        );
      }
    }
    if (kind != null && kind != AnsiPanelType.environment) {
      final repeat =
          input == ansiPanels.command &&
          AnsiActor.targetOf(input, {'look'}) == null;
      final inspectInventoryItem =
          panel?.inventory != null &&
          RegExp(r'^look\s+\S').hasMatch(input.trim());
      return requestAnsiPanel(
        input,
        manual: manual,
        title: repeat ? ansiPanels.title : null,
        relatedActions: inspectInventoryItem
            ? const [
                GameAction(key: 'back', label: '返回行囊', command: 'inventory'),
              ]
            : repeat
            ? ansiPanels.relatedActions
            : const [],
      );
    }
    // 在当前面板点出的查看/分页沿用同一个收包通道。
    if (panel != null && ansiPanels.paging && {'n', 'b', ''}.contains(input)) {
      return requestAnsiPanel(
        input == 'n' ? '' : input,
        title: ansiPanels.title,
        page: true,
      );
    }
    if (!_writeAnsiCommand(input, manual: manual)) return false;
    if (_ansiRefresh.entered &&
        !_refreshAfterMove &&
        _effectiveAnsiAdapter?.lines.refreshAfterMove == null &&
        ansiProfile == AnsiProfile.xianlv &&
        _connection!.autoLogin &&
        _isAnsiMovement(input.trim())) {
      _scheduleAnsiLook();
    }
    if (!sensitive && history && input.isNotEmpty) {
      commandHistory.remove(input);
      _append(commandHistory, input, 30);
    }
    if (!sensitive && echo && commandEcho && input.isNotEmpty) {
      // 命令回显另起本地行，不覆盖当前服务端提示。
      _commitAnsiLine(_ansiTerminal?.current ?? '');
      _ansiTerminal?.finishInput();
      _appendLog(GameEvent(EventKind.text, '› $input'));
      terminalRevision++;
    }
    _notify();
    return true;
  }

  bool sendAnsiInput(String input, {bool sensitive = false}) =>
      _sendAnsi(input, history: true, sensitive: sensitive, manual: true);

  void _observeAnsiScene(String line, {String? visible}) {
    final plain = visible ?? AnsiRendition.text(line);
    final prompt = plain.trim() == '>';
    final observed = _ansiRoom.observe(
      line,
      visible: plain,
      pkuxkx: _pkuxkx != null,
      rules: _effectiveAnsiAdapter?.lines,
    );
    var confirmedMove = false;
    if (observed.room case final name?) {
      _ansiRefresh.queryRoom = true;
      _ansiRefresh.entered = true;
      _ansiRefresh.loginSuffix = '';
      if (!_currentConnectionEntered) {
        _enteredConnection = true;
        _currentConnectionEntered = true;
        _lastEnteredAt = DateTime.now();
        _reconnectAttempts = 0;
        notice = '';
      }
      confirmedMove = _gmcpState.pendingRoom == name;
      _gmcpState.pendingRoom = null;
      _gmcpState.pendingTextRoom = _pkuxkx != null && !confirmedMove
          ? name
          : null;
      if (!confirmedMove) {
        _gps?.beginRoom();
        _gmcpState.exitsKnown = false;
        room = name;
        roomRevision++;
        _syncCatalogScope();
        exits = [];
        _objectVitals.clear();
      }
    }
    if (observed.exits case final actions? when !_gmcpState.exitsKnown) {
      exits = actions;
      _notify();
    }
    if (observed.description case final text?) description = text;
    if (observed.objects case final items?) objects = items;
    if (_gps != null) {
      if (observed.room == null &&
          (observed.exits != null || observed.objects != null) &&
          ansiExitsKnown) {
        _gpsScene();
      } else if (observed.description == null && observed.objects == null) {
        _gpsRefusal(plain);
      }
    }
    if (prompt) _ansiRefresh.queryRoom = false;
    if (observed.room != null) {
      if (!confirmedMove) {
        automation.receive(GameEvent(EventKind.room, room));
      }
    } else if (observed.exits != null) {
      automation.receive(GameEvent(EventKind.description, description));
    } else if (observed.description == null &&
        observed.objects == null &&
        !prompt) {
      automation.receive(
        GameEvent(EventKind.text, line.replaceFirst(_ansiPromptPrefix, '')),
      );
    }
  }

  void _finishAnsiTelnetRecord() {
    if (ansiLoginPending) {
      return;
    }
    final state = _ansiRefresh;
    final background = state.automationQuery?.collector;
    if (ansiPanels.paging ||
        ansiPanels.confirmationPrompt != null ||
        background?.paging == true ||
        background?.confirmationPrompt != null) {
      return;
    }
    if (state.waitingEquipmentChange && ansiPanels.waiting) {
      if (_completeAnsiEquipmentUpdate(_ansiInventoryEvents())) return;
      _waitForAnsiEquipmentUpdate();
      return;
    }
    if (ansiPanels.waiting &&
        AnsiRendition.text(ansiPanels.source).trim().isEmpty) {
      // 前一条普通指令的迟到提示符不能结束尚未收到正文的新查询。
      _ansiRoom.observe('>');
      state.queryRoom = false;
      _notify();
      return;
    }
    _finishAnsiDrain();
    if (ansiEnvironment.waiting) {
      ansiEnvironment.finish();
      if (ansiEnvironment.waiting) ansiEnvironment.fail('服务端未返回可识别的环境变量清单');
    }
    _readAnsiAutomationQuery('>');
    _readAnsiActorProbe('>', tail: true);
    if (ansiPanels.waiting) {
      ansiPanels.line('>');
      if (!ansiPanels.waiting) state.panelTimeout?.cancel();
      _publishAnsiPanel();
    }
    _ansiRoom.observe('>');
    state.queryRoom = false;
    state.roomCandidate.clear();
    state.status.observe('>');
    automation.receivePrompt();
    _runConnectCommands();
    _notify();
  }
}

int mathMax(int a, int b) => a > b ? a : b;
