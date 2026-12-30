import 'dart:async';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'protocol.dart';
import 'websocket_connect.dart';

abstract interface class MudTransport {
  Stream<Uint8List> get bytes;

  bool get isConnected;

  Future<void> connect();

  Future<void> send(Uint8List bytes);

  Future<void> close();
}

class MudWebSocketTransport implements MudTransport {
  MudWebSocketTransport(this.endpoint);

  final MudEndpoint endpoint;
  final _incoming = StreamController<Uint8List>.broadcast();
  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _subscription;
  bool _connected = false;

  @override
  Stream<Uint8List> get bytes => _incoming.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async {
    if (_connected) return;
    final channel = connectMudWebSocket(
      endpoint.websocketUri,
      headers: endpoint.headers,
    );
    await channel.ready;
    _channel = channel;
    _connected = true;
    _subscription = channel.stream.listen(
      (message) {
        if (message is Uint8List) {
          _incoming.add(message);
        } else if (message is List<int>) {
          _incoming.add(Uint8List.fromList(message));
        } else if (message is String) {
          _incoming.add(Uint8List.fromList(message.codeUnits));
        }
      },
      onError: _incoming.addError,
      onDone: () => _connected = false,
    );
  }

  @override
  Future<void> send(Uint8List bytes) async {
    if (!_connected || _channel == null) {
      throw StateError('WebSocket 尚未连接');
    }
    _channel!.sink.add(bytes);
  }

  @override
  Future<void> close() async {
    _connected = false;
    await _subscription?.cancel();
    await _channel?.sink.close();
    _channel = null;
    await _incoming.close();
  }
}

class MudSimulatorTransport implements MudTransport {
  MudSimulatorTransport({this.onSend});

  final FutureOr<Iterable<Uint8List>> Function(Uint8List bytes)? onSend;
  final _incoming = StreamController<Uint8List>.broadcast();
  bool _connected = false;

  @override
  Stream<Uint8List> get bytes => _incoming.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async => _connected = true;

  @override
  Future<void> send(Uint8List bytes) async {
    if (!_connected) throw StateError('模拟线路尚未连接');
    final reply = await onSend?.call(bytes);
    if (reply != null) {
      for (final item in reply) {
        _incoming.add(item);
      }
    }
  }

  void push(Uint8List bytes) {
    if (_connected) _incoming.add(bytes);
  }

  @override
  Future<void> close() async {
    _connected = false;
    await _incoming.close();
  }
}
