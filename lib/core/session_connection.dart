// [INPUT]: 端点、凭据、ANSI 登录规则、ZJ 连接与个人频道设置。
// [OUTPUT]: 连接身份与存储键、协议登录、插件恢复及按帧合并的通知。
// [POS]: GameSession 的连接与协议登录实现。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

class _Connection {
  _Connection({
    required this.endpoint,
    required this.login,
    required this.realm,
    required this.mode,
    required this.encoding,
    required this.profile,
    required this.autoLogin,
    required String protocolId,
  }) {
    final address = endpoint.address.trim();
    final uri = Uri.tryParse(address);
    final ansi = mode == GameConnectionMode.ansi;
    final scope = ansi ? profile.scope : protocolId;
    // 去重、端点设置与角色存档分别遵循既有的大小写和 URL 约定。
    identity = jsonEncode([
      AnsiProfile.scopeFor(mode.name, profile.name),
      uri != null && {'ws', 'wss'}.contains(uri.scheme)
          ? uri.toString()
          : address.toLowerCase(),
      endpoint.port,
      login.account.trim().toLowerCase(),
    ]);
    endpointScope = jsonEncode([
      scope,
      endpoint.address.toLowerCase(),
      endpoint.port,
    ]);
    channelScope = !ansi && uri != null && {'ws', 'wss'}.contains(uri.scheme)
        ? jsonEncode([
            scope,
            Uri(
              scheme: uri.scheme,
              host: uri.host,
              port: uri.hasPort ? uri.port : null,
              path: uri.path,
            ).toString(),
            endpoint.port,
          ])
        : endpointScope;
    shortcutScope = ansi ? endpointScope : 'zj';
    automationScope = jsonEncode([
      scope,
      endpoint.address,
      endpoint.port,
      login.account,
    ]);
  }
  final Endpoint endpoint;
  final Login login;
  final Realm? realm;
  final GameConnectionMode mode;
  final AnsiEncoding encoding;
  final AnsiProfile profile;
  final bool autoLogin;
  late final String identity,
      endpointScope,
      channelScope,
      shortcutScope,
      automationScope;
}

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
    if (accountInUse?.call(connection.identity) == true) {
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
    final _Connection(
      endpoint: endpoint,
      login: login,
      realm: selected,
      mode: mode,
      encoding: encoding,
    ) = connection;
    _clear(keepHistory: restoring);
    final generation = _generation;
    phase = SessionPhase.connecting;
    _notify();
    if (isAnsi) {
      await loadAnsiAdapter();
    } else {
      if (connection.profile != AnsiProfile.generic) {
        final selection = await _selectAnsiAdapter();
        if (_disposed || generation != _generation) return;
        if (selection.package?.connection?.protocol == 'evennia') {
          _failed('区服档案与线路不匹配，请重新选择档案。');
          return;
        }
      }
      try {
        final channels = await ClientPreferences.instance.loadAnsiChannels(
          channelScope,
        );
        if (_disposed || generation != _generation) return;
        _zjChannels = channels;
      } on MissingPluginException {
        if (_disposed || generation != _generation) return;
        _zjChannels = const {};
      }
    }
    if (_disposed || generation != _generation) return;
    if (restoring) notice = '正在恢复原角色…';
    _notify();
    try {
      if (usesStructuredTransport) {
        final preset = activeAnsiAdapter?.connection;
        if (preset == null ||
            preset.protocol != 'evennia' ||
            preset.url == null) {
          _failed('当前 WebSocket 地址缺少对应的结构化适配包。');
          return;
        }
        final route = EvenniaEndpoint(preset.host, preset.port, preset.url!);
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
              var change = _SessionChange.messages;
              for (final event in events) {
                if (event.kind != EventKind.text) {
                  change = _SessionChange.workspace;
                }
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
              _notify(change);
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

    _ansiRoom.clear();
    _ansiRefresh.reset(keepAdapter: true);
    _bindGmcpProjection();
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
          if (_pendingAnsiChange case final change?) {
            _pendingAnsiChange = null;
            if (!_disposed) _notify(change);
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
}
