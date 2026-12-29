import 'dart:async';
import 'dart:typed_data';

import 'decoder.dart';
import 'events.dart';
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
      _terminal = MudAnsiTerminal(),
      _wire = MudWireParser(profile);

  final MudServerProfile profile;
  final MudTextDecoder _decoder;
  final MudParser _parser;
  final MudAnsiTerminal _terminal;
  final MudWireParser _wire;
  final _frames = StreamController<MudFrame>.broadcast();
  final _phases = StreamController<MudSessionPhase>.broadcast();
  final _errors = StreamController<Object>.broadcast();

  MudTransport? _transport;
  StreamSubscription<Uint8List>? _incoming;
  MudSnapshot _snapshot = const MudSnapshot();
  MudSessionPhase _phase = MudSessionPhase.idle;
  Future<void> _sendTail = Future.value();
  bool _disposed = false;

  MudSnapshot get snapshot => _snapshot;

  MudSessionPhase get phase => _phase;

  Stream<MudFrame> get frames => _frames.stream;

  Stream<MudSessionPhase> get phases => _phases.stream;

  Stream<Object> get errors => _errors.stream;

  bool get isConnected => _phase == MudSessionPhase.connected;

  Future<void> connect({MudTransport? transport}) async {
    _ensureOpen();
    if (_phase == MudSessionPhase.connected ||
        _phase == MudSessionPhase.connecting) {
      return;
    }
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
          _setPhase(MudSessionPhase.idle);
        }
      },
    );
    try {
      await selected.connect();
      _setPhase(MudSessionPhase.connected);
      for (final command in profile.connectCommands) {
        await sendCommand(command);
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
    return _sendBytes(encodeCommand(value));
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
    for (final wireFrame in _wire.push(bytes, receivedAt: now)) {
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
      final lines = text.isEmpty
          ? const <MudTerminalLine>[]
          : _terminal.append(text);
      final events = isText
          ? _parser.parse(cleanText, receivedAt: now)
          : wireFrame.events;
      if (lines.isEmpty && events.isEmpty) continue;
      _snapshot = _snapshot.apply(events, lines: lines);
      _frames.add(
        MudFrame(
          text: text,
          cleanText: cleanText,
          events: events,
          lines: lines,
          snapshot: _snapshot,
          receivedAt: now,
        ),
      );
    }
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

  Uint8List encodeCommand(String command) {
    return _decoder.encode('$command${profile.lineSeparator}');
  }

  Future<void> close() async {
    if (_disposed || _phase == MudSessionPhase.closed) return;
    _setPhase(MudSessionPhase.closing);
    await _incoming?.cancel();
    _incoming = null;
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
