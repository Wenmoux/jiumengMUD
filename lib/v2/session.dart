import 'dart:async';
import 'dart:typed_data';

import 'decoder.dart';
import 'diagnostics.dart';
import 'events.dart';
import 'command_expander.dart';
import 'ansi_runtime_parser.dart';
import 'parser.dart';
import 'protocol.dart';
import 'terminal.dart';
import 'transport.dart';
import 'wire.dart';

enum MudSessionPhase { idle, connecting, connected, closing, closed, failed }

class MudSessionEngine {
  MudSessionEngine(this.profile)
    : _decoder = decoderFor(profile.encoding),
      _parser = MudParser(profile.parsers),
      _ansiRuntime = MudAnsiRuntimeParser(profile),
      _terminal = MudAnsiTerminal(),
      _wire = MudWireParser(profile);

  final MudServerProfile profile;
  MudTextDecoder _decoder;
  final MudParser _parser;
  final MudAnsiRuntimeParser _ansiRuntime;
  final MudAnsiTerminal _terminal;
  final MudWireParser _wire;
  final _frames = StreamController<MudFrame>.broadcast();
  final _phases = StreamController<MudSessionPhase>.broadcast();
  final _errors = StreamController<Object>.broadcast();
  final _diagnostics = StreamController<MudProtocolDiagnostic>.broadcast();

  MudTransport? _transport;
  StreamSubscription<Uint8List>? _incoming;
  MudSnapshot _snapshot = const MudSnapshot();
  final _diagnosticHistory = <MudProtocolDiagnostic>[];
  MudSessionPhase _phase = MudSessionPhase.idle;
  Future<void> _sendTail = Future.value();
  bool _disposed = false;

  /// 只让当前查看的会话收集诊断，避免多账号后台会话重复保存原文。
  bool diagnosticsEnabled = true;

  MudSnapshot get snapshot => _snapshot;

  MudSessionPhase get phase => _phase;

  Stream<MudFrame> get frames => _frames.stream;

  Stream<MudSessionPhase> get phases => _phases.stream;

  Stream<Object> get errors => _errors.stream;

  Stream<MudProtocolDiagnostic> get diagnostics => _diagnostics.stream;

  List<MudProtocolDiagnostic> get diagnosticHistory =>
      List.unmodifiable(_diagnosticHistory);

  bool get isConnected => _phase == MudSessionPhase.connected;

  Future<void> connect({
    MudTransport? transport,
    bool sendConnectCommands = true,
  }) async {
    _ensureOpen();
    if (_phase == MudSessionPhase.connected ||
        _phase == MudSessionPhase.connecting) {
      return;
    }
    _wire.reset();
    _setPhase(MudSessionPhase.connecting);
    final selected = transport ?? _transportForProfile();
    _transport = selected;
    _incoming = selected.bytes.listen(
      feed,
      onError: (Object error, StackTrace stack) {
        _errors.add(error);
        _setPhase(MudSessionPhase.failed);
      },
      onDone: () {
        if (_phase != MudSessionPhase.closed &&
            _phase != MudSessionPhase.closing) {
          _finishPendingInput();
          _setPhase(MudSessionPhase.idle);
        }
      },
    );
    try {
      await selected.connect();
      _setPhase(MudSessionPhase.connected);
      if (sendConnectCommands) {
        for (final command in profile.connectCommands) {
          await sendCommand(command);
        }
      }
    } catch (error) {
      _errors.add(error);
      await _incoming?.cancel();
      _incoming = null;
      await selected.close();
      _transport = null;
      _setPhase(MudSessionPhase.failed);
      rethrow;
    }
  }

  Future<void> sendCommand(String command) {
    final value = command.trim();
    if (value.isEmpty) return Future.value();
    if (value.contains(';') || hasMudCommandMacro(value)) {
      final commands = expandMudCommandMacro(value);
      return _sendCommandBatch(commands);
    }
    return _sendSingleCommand(value);
  }

  Future<void> _sendCommandBatch(List<String> commands) async {
    for (final command in commands) {
      await _sendSingleCommand(command);
    }
  }

  Future<void> _sendSingleCommand(String command) {
    if (profile.protocol == MudProtocol.ansi) {
      _ansiRuntime.beginCommand(command);
    }
    return _sendBytes(encodeCommand(command));
  }

  Future<void> _sendBytes(Uint8List bytes) {
    _sendTail = _sendTail.then<void>(
      (_) => _sendCurrentBytes(bytes),
      onError: (Object error, StackTrace stack) => _sendCurrentBytes(bytes),
    );
    return _sendTail;
  }

  Future<void> _sendCurrentBytes(Uint8List bytes) async {
    final transport = _transport;
    if (transport == null || !transport.isConnected) {
      throw StateError('会话尚未连接');
    }
    await transport.send(bytes);
  }

  void feed(Uint8List bytes, {DateTime? receivedAt}) {
    _ensureOpen();
    if (bytes.isEmpty) return;
    final now = receivedAt ?? DateTime.now();
    _consumeWireFrames(_wire.push(bytes, receivedAt: now), bytes, now);
  }

  void clearDiagnostics() {
    _diagnosticHistory.clear();
  }

  void feedText(String text, {DateTime? receivedAt}) {
    feed(_decoder.encode(text), receivedAt: receivedAt);
  }

  void appendLocalText(String text) {
    if (text.trim().isEmpty) return;
    _snapshot = _snapshot.appendLocalLine(text);
    final now = DateTime.now();
    _frames.add(
      MudFrame(
        text: text,
        cleanText: text,
        events: const [],
        lines: [MudTerminalLine(text: text)],
        snapshot: _snapshot,
        receivedAt: now,
      ),
    );
  }

  void clearTerminal() {
    _terminal.clear();
    _snapshot = MudSnapshot(
      attributes: _snapshot.attributes,
      inventory: _snapshot.inventory,
      chats: _snapshot.chats,
      popups: _snapshot.popups,
      quickCommands: _snapshot.quickCommands,
      terminalLines: const [],
      terminalPending: null,
      events: _snapshot.events,
      room: _snapshot.room,
      roomEntities: _snapshot.roomEntities,
      catalogs: _snapshot.catalogs,
      mapData: _snapshot.mapData,
      revision: _snapshot.revision + 1,
    );
    _frames.add(
      MudFrame(
        text: '',
        cleanText: '',
        events: const [],
        lines: const [],
        snapshot: _snapshot,
        receivedAt: DateTime.now(),
      ),
    );
  }

  Uint8List encodeCommand(String command) {
    return _decoder.encode('$command${profile.lineSeparator}');
  }

  void setEncoding(MudEncoding encoding) {
    _decoder = decoderFor(encoding);
    _wire.setEncoding(encoding);
  }

  Future<void> close() async {
    if (_disposed || _phase == MudSessionPhase.closed) return;
    _setPhase(MudSessionPhase.closing);
    await _incoming?.cancel();
    _incoming = null;
    _finishPendingInput();
    _ansiRuntime.clear();
    await _transport?.close();
    _transport = null;
    _setPhase(MudSessionPhase.closed);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    await close();
    _disposed = true;
    await _frames.close();
    await _phases.close();
    await _errors.close();
    await _diagnostics.close();
  }

  void _recordDiagnostic(
    Uint8List input,
    MudWireFrame frame, {
    MudParseResult? parseResult,
    required int snapshotRevision,
  }) {
    if (!diagnosticsEnabled) return;
    final diagnostic = MudProtocolDiagnostic.fromFrame(
      input: input,
      frame: frame,
      parseResult: parseResult,
      snapshotRevision: snapshotRevision,
    );
    _diagnosticHistory.add(diagnostic);
    if (_diagnosticHistory.length > 200) {
      _diagnosticHistory.removeRange(0, _diagnosticHistory.length - 200);
    }
    if (!_diagnostics.isClosed) _diagnostics.add(diagnostic);
  }

  void _consumeWireFrames(
    Iterable<MudWireFrame> frames,
    Uint8List input,
    DateTime receivedAt,
  ) {
    for (final wireFrame in frames) {
      for (final response in wireFrame.responses) {
        unawaited(
          _sendBytes(response).catchError((error) {
            if (!_errors.isClosed) _errors.add(error);
          }),
        );
      }

      final isText = wireFrame.kind == MudWireFrameKind.text;
      final text = isText ? wireFrame.text : wireFrame.displayText;
      final cleanText = isText
          ? MudAnsiTerminal.stripAnsi(wireFrame.text)
          : wireFrame.cleanText;
      final previousPending = _terminal.pendingLine;
      final lines = text.isEmpty
          ? const <MudTerminalLine>[]
          : _terminal.append(text);
      final nextPending = _terminal.pendingLine;
      final parseResult = isText
          ? _parser.parseWithTrace(cleanText, receivedAt: receivedAt)
          : null;
      var events = parseResult?.events ?? wireFrame.events;
      if (isText && profile.protocol == MudProtocol.ansi) {
        events = _ansiRuntime.parse(
          cleanText,
          configuredEvents: events,
          receivedAt: receivedAt,
        );
      }
      final pendingChanged =
          previousPending?.text != nextPending?.text ||
          previousPending?.raw != nextPending?.raw;
      if (lines.isEmpty && events.isEmpty && text.isEmpty && !pendingChanged) {
        _recordDiagnostic(
          input,
          wireFrame,
          parseResult: parseResult,
          snapshotRevision: _snapshot.revision,
        );
        continue;
      }
      _snapshot = _snapshot.apply(
        events,
        lines: lines,
        terminalPending: nextPending,
      );
      _recordDiagnostic(
        input,
        wireFrame,
        parseResult: parseResult,
        snapshotRevision: _snapshot.revision,
      );
      _frames.add(
        MudFrame(
          text: text,
          cleanText: cleanText,
          events: events,
          lines: lines,
          snapshot: _snapshot,
          receivedAt: receivedAt,
        ),
      );
    }
  }

  void _finishPendingInput() {
    final now = DateTime.now();
    _consumeWireFrames(_wire.finish(receivedAt: now), Uint8List(0), now);
    final lines = _terminal.finish();
    if (lines.isEmpty) return;
    _snapshot = _snapshot.apply(const [], lines: lines, terminalPending: null);
    _frames.add(
      MudFrame(
        text: lines.map((line) => line.text).join('\n'),
        cleanText: lines.map((line) => line.text).join('\n'),
        events: const [],
        lines: lines,
        snapshot: _snapshot,
        receivedAt: now,
      ),
    );
  }

  MudTransport _transportForProfile() {
    return switch (profile.transport) {
      MudTransportKind.tcp => MudTcpTransport(profile.endpoint),
      MudTransportKind.websocket => MudWebSocketTransport(profile.endpoint),
      MudTransportKind.simulator => MudSimulatorTransport(),
    };
  }

  void _setPhase(MudSessionPhase next) {
    if (_phase == next) return;
    _phase = next;
    if (!_phases.isClosed) _phases.add(next);
  }

  void _ensureOpen() {
    if (_disposed) throw StateError('会话已经释放');
  }
}

class MudSessionRegistry {
  MudSessionRegistry({this.maxSessions = 32});

  final int maxSessions;
  final _sessions = <String, MudSessionEngine>{};
  final _updates = StreamController<MudSessionUpdate>.broadcast();
  final _frameSubscriptions = <String, StreamSubscription<MudFrame>>{};
  final _phaseSubscriptions = <String, StreamSubscription<MudSessionPhase>>{};

  Iterable<String> get ids => _sessions.keys;

  MudSessionEngine? operator [](String id) => _sessions[id];

  Stream<MudSessionUpdate> get updates => _updates.stream;

  Future<void> add(String id, MudSessionEngine session) async {
    if (id.trim().isEmpty) throw const FormatException('会话编号不能为空');
    if (_sessions.length >= maxSessions && !_sessions.containsKey(id)) {
      throw StateError('会话数量超过上限 $maxSessions');
    }
    await remove(id);
    _sessions[id] = session;
    _frameSubscriptions[id] = session.frames.listen(
      (frame) => _updates.add(MudSessionUpdate(id, frame: frame)),
    );
    _phaseSubscriptions[id] = session.phases.listen(
      (phase) => _updates.add(MudSessionUpdate(id, phase: phase)),
    );
    if (!_updates.isClosed) {
      _updates.add(MudSessionUpdate(id, sessionChanged: true));
    }
  }

  Future<void> remove(String id) async {
    await _frameSubscriptions.remove(id)?.cancel();
    await _phaseSubscriptions.remove(id)?.cancel();
    final session = _sessions.remove(id);
    if (session != null) await session.dispose();
    if (!_updates.isClosed) {
      _updates.add(MudSessionUpdate(id, sessionChanged: true));
    }
  }

  Future<void> dispose() async {
    for (final id in _sessions.keys.toList()) {
      await remove(id);
    }
    await _updates.close();
  }
}

class MudSessionUpdate {
  const MudSessionUpdate(
    this.id, {
    this.frame,
    this.phase,
    this.sessionChanged = false,
  });

  final String id;
  final MudFrame? frame;
  final MudSessionPhase? phase;
  final bool sessionChanged;
}
