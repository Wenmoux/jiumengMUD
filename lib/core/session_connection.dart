// [INPUT]: 端点、区服凭据、ANSI 登录提示规则和 ZJ 连接配置。
// [OUTPUT]: 连接代次、WebSocket 超时、协议登录、插件恢复和按线路顺序分发的事件。
// [POS]: GameSession 的连接与协议登录实现。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

final _accountQuestion = RegExp(
  r'^(?:(?:请(?:输入|键入))?(?:你|您)?的?(?:英文名(?:字|称)?|英文代号|英文姓名|角色账号|帐号|账号|代号|id)|(?:your )?(?:english name|login|username))'
  r'\s*(?:[（(][^()（）\r\n]{1,120}[)）])?\s*[:：]$',
  caseSensitive: false,
);
final _passwordQuestion = RegExp(
  r'^(?:(?:此\s*ID\s*档案已存在[，,]\s*)?(?:请(?:输入|键入))?(?:(?:您|你)的|相应)?(?:密码|口令)|(?:your )?password)\s*[:：]$',
  caseSensitive: false,
);

extension _SessionConnection on GameSession {
  Future<WebSocket?> _openWebSocket(
    String url,
    int generation, {
    Map<String, String> headers = const {},
  }) async {
    final dial =
        webSocketDial?.call(url, headers) ??
        WebSocket.connect(url, headers: headers.isEmpty ? null : headers);
    late final WebSocket socket;
    try {
      socket = await dial.timeout(connectTimeout);
    } on TimeoutException {
      unawaited(
        dial.then<void>((lateSocket) async {
          await lateSocket.close();
        }, onError: (Object _) {}),
      );
      rethrow;
    }
    if (generation != _generation || _disposed) {
      unawaited(socket.close());
      return null;
    }
    return _ws = socket;
  }

  Future<void> _connect(
    _Connection connection, {
    bool restoring = false,
  }) async {
    if (accountInUse?.call(GameSession._identity(connection)) == true) {
      notice = '这个角色已在另一会话连接该区服，请切换角色会话。';
      phase = SessionPhase.closed;
      _notify();
      return;
    }
    _closeTransport();
    _connection = connection;
    debugTrace.setSecrets([
      connection.login.account,
      connection.login.password,
      connection.login.verification,
    ]);
    final (
      endpoint: endpoint,
      login: login,
      realm: selected,
      mode: mode,
      encoding: encoding,
      profile: _,
      autoLogin: _,
    ) = connection;
    _clear(keepHistory: restoring);
    final generation = _generation;
    phase = SessionPhase.connecting;
    _notify();
    if (isAnsi && !usesStructuredTransport) await loadAnsiAdapter();
    if (_disposed || generation != _generation) return;
    if (restoring) notice = '正在恢复原角色…';
    _notify();
    try {
      if (usesStructuredTransport) {
        final route = EvenniaEndpoint(
          Uri.tryParse(endpoint.address)?.host ?? endpoint.address,
          endpoint.port,
          endpoint.address,
        );
        if (!route.accepts(
          endpoint.address,
          endpoint.port,
          encoding.name,
          connection.autoLogin,
        )) {
          _failed('区服档案与线路不匹配，请重新选择档案。');
          return;
        }
        await _connectEvennia(login, route, generation);
        return;
      }
      final uri = Uri.tryParse(endpoint.address);
      if (connection.mode == GameConnectionMode.ansi &&
          uri != null &&
          {'ws', 'wss'}.contains(uri.scheme)) {
        throw const FormatException('ANSI 首版使用 TCP');
      }
      final Stream<List<int>> bytes;
      if (uri != null && {'ws', 'wss'}.contains(uri.scheme)) {
        final ws = await _openWebSocket(endpoint.address, generation);
        if (ws == null) return;
        bytes = ws.map(
          (message) =>
              message is String ? utf8.encode(message) : message as List<int>,
        );
      } else {
        final tcp = await Socket.connect(
          endpoint.address,
          endpoint.port,
          timeout: connectTimeout,
        );
        if (generation != _generation) {
          tcp.destroy();
          return;
        }
        _tcp = tcp;
        tcp.setOption(SocketOption.tcpNoDelay, true);
        final telnet = _Telnet(
          tcp.add,
          ansi: mode == GameConnectionMode.ansi,
          preferredEncoding: encoding,
        );
        if (mode == GameConnectionMode.ansi) {
          _startAnsi(tcp.expand(telnet.read), generation, encoding: encoding);
          unawaited(loadAnsiRoomConfiguration());
          return;
        }
        bytes = tcp.expand(
          (chunk) => telnet
              .read(chunk)
              .whereType<_TelnetData>()
              .map((event) => event.bytes),
        );
      }
      phase = SessionPhase.signingIn;
      var challenged = false;
      var authenticated = false;
      var versionAccepted = false;
      void sendCredentials() {
        if (authenticated || !versionAccepted || !_challengeVerified) return;
        final fields = [login.account, login.password];
        if (selected == null) {
          fields.addAll(['1', '1']);
        } else {
          fields.add(selected.key);
          if (selected.accountEmail?.isNotEmpty == true) {
            fields.add(selected.accountEmail!);
          }
        }
        authenticated = _write(fields.join('║'));
        if (!authenticated) _failed('入境凭据发送失败');
      }

      _startSignInTimeout();
      _incoming = bytes
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (generation != _generation) return;
              if (phase == SessionPhase.signingIn) {
                final challenge = RegExp(r'^ver[^:,]*[:,]\s*(\S+)')
                    .firstMatch(line)
                    ?.group(1);
                if (!challenged && challenge != null) {
                  challenged = true;
                  unawaited(
                    _verifyChallenge(
                      generation,
                      challenge,
                      selected,
                      login,
                      sendCredentials,
                    ),
                  );
                  return;
                }
                if (challenged && !authenticated && line.startsWith('版本验证成功')) {
                  versionAccepted = true;
                  sendCredentials();
                  return;
                }
                if (line.startsWith('客户端非法')) {
                  _failed('区服拒绝了校验串');
                  return;
                }
              }
              var safe = line;
              for (final secret in [login.password, login.verification]) {
                if (secret.isNotEmpty && safe.contains(secret)) {
                  // 避免短口令误改所有帧号、命令与数值，整行回显单独丢弃。
                  if (safe.trim() == secret || safe.contains('║$secret║')) {
                    return;
                  }
                }
              }
              debugTrace.record(
                direction: 'receive.raw',
                protocol: protocolId,
                text: safe,
              );
              final events = protocol.decode(safe);
              for (final event in events) {
                if (phase == SessionPhase.signingIn &&
                    event.kind == EventKind.control) {
                  if (!authenticated) continue;
                  switch (event.text.trim()) {
                    case '0003':
                      _write(login.password);
                    case '0008':
                      needsCharacterName = true;
                      _signInTimeout?.cancel();
                    case '0007' || '重连完毕':
                      needsCharacterName = false;
                      phase = SessionPhase.playing;
                      _signInTimeout?.cancel();
                      _enteredConnection = true;
                      _currentConnectionEntered = true;
                      _lastEnteredAt = DateTime.now();
                      _reconnectAttempts = 0;
                      notice = '';
                      _restoreLuaOnEntry();
                      if (restoring) _write('l');
                  }
                }
                _apply(event);
                if (phase == SessionPhase.playing) automation.receive(event);
              }
              _notify();
            },
            onError: (Object error) {
              if (generation == _generation) _failed('读取连接失败', retryable: true);
            },
            onDone: () {
              if (generation == _generation) {
                _failed('与区服断开连接', retryable: true);
              }
            },
          );
      _notify();
    } catch (_) {
      if (generation == _generation) {
        _failed('连接失败，请核对区服地址', retryable: true);
      }
    }
  }

  void _startAnsi(
    Stream<_TelnetEvent> bytes,
    int generation, {
    required AnsiEncoding encoding,
  }) {
    final decoder = _ansiDecoder = AnsiByteDecoder(encoding);
    _ansiEncoding = encoding == AnsiEncoding.auto
        ? AnsiEncoding.utf8
        : encoding;
    final terminal = _ansiTerminal = AnsiTerminalBuffer();
    _gmcpState.diagnostics.clear();
    _pkuxkx = activeAnsiAdapter?.gmcpProjection == 'pkuxkx'
        ? PkuxkxProtocol(_connection!.login.account)
        : null;
    _ansiRoom.clear();
    _ansiRefresh.reset(keepAdapter: true);
    _ansiRefresh.capturePublicChat = ansiCapability('capturePublicChat');
    _ansiTail = null;
    ansiColumns = 0;
    phase = SessionPhase.playing;
    notice = '';
    _ansiIncoming = bytes.listen(
      (event) {
        if (generation != _generation || _disposed) return;
        _receivingAnsi = true;
        try {
          switch (event) {
            case _TelnetData(:final bytes):
              _receiveAnsiChunk(bytes, decoder, terminal);
            case _TelnetRecord():
              _receiveAnsiChunk(const [], decoder, terminal, endOfRecord: true);
            case _TelnetGmcp(:final bytes):
              _receiveGmcp(bytes);
            case _TelnetEncoding(:final encoding):
              if (_ansiEncoding != encoding) {
                _ansiEncoding = encoding;
                decoder.setEncoding(encoding);
              }
          }
        } finally {
          _receivingAnsi = false;
          if (_ansiRefresh.entered) _restoreLuaOnEntry();
          if (_ansiNotificationPending) {
            _ansiNotificationPending = false;
            if (!_disposed) _notify();
          }
        }
      },
      onError: (Object _) {
        if (generation == _generation) _failed('读取 ANSI 连接失败', retryable: true);
      },
      onDone: () {
        if (generation == _generation) {
          _failed('与 ANSI 区服断开连接', retryable: true);
        }
      },
    );
    _notify();
  }

  void _startSignInTimeout() {
    _signInTimeout?.cancel();
    _signInTimeout = Timer(
      const Duration(seconds: 15),
      () => _failed('入境等待超时', retryable: true),
    );
  }

  Future<void> _verifyChallenge(
    int generation,
    String challenge,
    Realm? selected,
    Login login,
    VoidCallback onVerified,
  ) async {
    try {
      final response = selected == null
          ? login.verification
          : await accountService.verifyRealm(
              selected,
              login.account,
              login.password,
              challenge,
            );
      if (response.isEmpty || RegExp(r'[\r\n\x00]').hasMatch(response)) {
        throw const AccountException('区服校验串无效');
      }
      if (generation != _generation || phase != SessionPhase.signingIn) return;
      if (!_write(response)) {
        _failed('区服验证串发送失败');
      } else {
        _challengeVerified = true;
        onVerified();
      }
      _notify();
    } on AccountException catch (error) {
      if (generation == _generation) _failed(error.message);
    } catch (_) {
      if (generation == _generation) _failed('区服验证服务连接失败');
    }
  }

  // 只读取当前终端可见的完整问题。等待尾行稳定后再提交，避免截断的说明文字被当作提示。
  void _inspectGenericLogin(String plain, {required bool tail}) {
    if (_ansiRefresh.entered ||
        !isAnsi ||
        usesStructuredTransport ||
        !_connection!.autoLogin ||
        _ansiLogin.passwordSent) {
      return;
    }
    final state = _ansiLogin;
    state.tailReply?.cancel();
    final login = _connection!.login;
    final account = login.account.trim();
    if (account.isEmpty || account.toLowerCase() == 'new') return;
    final question = plain.trim();
    final askingId = !state.accountSent;
    if (_effectiveAnsiAdapter?.lines.loginPrompt(question, askingId) != true &&
        _ansiRefresh.selection.loginDefaults?.loginPrompt(question, askingId) !=
            true &&
        !(askingId ? _accountQuestion : _passwordQuestion).hasMatch(question)) {
      return;
    }
    final input = askingId ? account : login.password;
    if (input.isEmpty) return;
    final generation = _generation;
    void submit() {
      if (generation != _generation ||
          _ansiRefresh.entered ||
          state.accountSent == askingId ||
          state.passwordSent ||
          tail &&
              AnsiRendition.text(_ansiTerminal?.current ?? '').trim() !=
                  question) {
        return;
      }
      state.prompt = askingId
          ? _AnsiLoginPrompt.account
          : _AnsiLoginPrompt.password;
      _submitAnsiLogin(input, finishPrompt: tail);
    }

    if (tail) {
      state.tailReply = Timer(const Duration(milliseconds: 50), submit);
    } else {
      submit();
    }
  }

  void _autoAnsiLogin(
    String text, {
    required Login connection,
    required AnsiByteDecoder decoder,
  }) {
    if (text.isEmpty) return;
    final login = _ansiRefresh;
    const limit = 8192;
    final plain = text.length >= limit
        ? text.substring(text.length - limit)
        : login.loginSuffix + text;
    login.loginPosition += text.length;
    final loginRules = _effectiveAnsiAdapter?.lines;
    final hasAdapterLogin = loginRules != null;
    final encodingPrompt =
        loginRules?.encodingPrompt ??
        (hasAdapterLogin ? null : 'Select GB or BIG5');
    final encodingCommand =
        loginRules?.encodingCommand ?? (hasAdapterLogin ? null : 'gb');
    final accountPrompt = loginRules?.loginPromptInText(plain, true) == true;
    final passwordPrompt = loginRules?.loginPromptInText(plain, false) == true;
    final overlap = encodingPrompt == null ? 0 : encodingPrompt.length - 1;
    // 只有已声明 AMP 能力的端点才把普通行囊转换为 jsoninv。
    final ampCommand = ansiCommand('ampInventory');
    if (ampCommand != null && plain.contains(ampCommand))
      login.ampAdvertised = true;
    login.loginSuffix = plain.length <= overlap
        ? plain
        : plain.substring(plain.length - overlap);
    if (encodingPrompt != null &&
        encodingCommand != null &&
        !_ansiSentEncoding &&
        plain.contains(encodingPrompt)) {
      _ansiSentEncoding = true;
      _writeAnsiCommand(encodingCommand);
      _ansiEncoding = AnsiEncoding.gbk;
      decoder.setEncoding(AnsiEncoding.gbk);
    } else if (!_ansiSentAccount &&
        (accountPrompt ||
            !hasAdapterLogin &&
                (plain.contains('英文名字') || plain.contains('English name')))) {
      _ansiSentAccount = true;
      _writeAnsiCommand(connection.account);
    } else if (!_ansiSentPassword &&
        (passwordPrompt ||
            !hasAdapterLogin &&
                (plain.contains('密码') ||
                    plain.toLowerCase().contains('password')))) {
      _ansiSentPassword = true;
      _writeAnsiCommand(connection.password);
    } else {
      if (loginRules?.entered(plain) == true ||
          !hasAdapterLogin &&
              RegExp(r'重新连线进入|连线进入这个世界|欢迎进入游戏|欢迎回到游戏').hasMatch(plain)) {
        login.entered = true;
        login.loginSuffix = '';
        _scheduleAnsiLook();
        return;
      }
      if (!_ansiSentPassword || _ansiSentTakeover) return;
      const markers = ['另一个连线中的相同人物', '取而代之', '(y/n)'];
      for (final marker in markers) {
        final at = plain.lastIndexOf(marker);
        if (at >= 0)
          login.takeoverMarkers[marker] =
              login.loginPosition - plain.length + at;
      }
      final first = login.takeoverMarkers[markers[0]],
          second = login.takeoverMarkers[markers[1]],
          question = login.takeoverMarkers[markers[2]];
      if (first == null ||
          second == null ||
          question == null ||
          first < login.loginPosition - limit ||
          first > second ||
          second > question)
        return;
      _ansiSentTakeover = true;
      _writeAnsiCommand('y');
    }
    login.loginSuffix = '';
    login.takeoverMarkers.clear();
  }
}
