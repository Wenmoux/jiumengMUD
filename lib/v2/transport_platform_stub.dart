import 'dart:typed_data';

import 'protocol.dart';
import 'transport_common.dart';

class MudTcpTransport implements MudTransport {
  MudTcpTransport(this.endpoint);

  final MudEndpoint endpoint;

  @override
  Stream<Uint8List> get bytes => const Stream.empty();

  @override
  bool get isConnected => false;

  @override
  Future<void> connect() async {
    throw UnsupportedError('浏览器无法直接建立 TCP 连接，请使用 WebSocket 线路');
  }

  @override
  Future<void> send(Uint8List bytes) async {
    throw UnsupportedError('浏览器无法直接建立 TCP 连接，请使用 WebSocket 线路');
  }

  @override
  Future<void> close() async {}
}
