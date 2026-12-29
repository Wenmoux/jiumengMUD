import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'protocol.dart';
import 'transport_common.dart';

class MudTcpTransport implements MudTransport {
  MudTcpTransport(this.endpoint);

  final MudEndpoint endpoint;
  final _incoming = StreamController<Uint8List>.broadcast();
  Socket? _socket;
  StreamSubscription<Uint8List>? _subscription;
  bool _connected = false;

  @override
  Stream<Uint8List> get bytes => _incoming.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async {
    if (_connected) return;
    if (endpoint.host.trim().isEmpty || endpoint.port <= 0) {
      throw const FormatException('TCP 区服地址或端口无效');
    }
    final socket = await Socket.connect(
      endpoint.host,
      endpoint.port,
      timeout: const Duration(seconds: 15),
    );
    _socket = socket;
    _connected = true;
    _subscription = socket.listen(
      _incoming.add,
      onError: _incoming.addError,
      onDone: () => _connected = false,
      cancelOnError: false,
    );
  }

  @override
  Future<void> send(Uint8List bytes) async {
    final socket = _socket;
    if (!_connected || socket == null) {
      throw StateError('TCP 尚未连接');
    }
    socket.add(bytes);
    await socket.flush();
  }

  @override
  Future<void> close() async {
    _connected = false;
    await _subscription?.cancel();
    await _socket?.close();
    _socket?.destroy();
    _socket = null;
    await _incoming.close();
  }
}
