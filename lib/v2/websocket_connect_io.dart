/*
 * [INPUT]: WebSocket 地址和区服 JSON 中的握手请求头。
 * [OUTPUT]: dart:io 平台带请求头的 WebSocketChannel 连接工厂。
 * [POS]: 桌面端与移动端传输适配，承载区服鉴权和自定义握手头。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel connectMudWebSocket(
  Uri uri, {
  Map<String, String> headers = const {},
}) {
  return IOWebSocketChannel.connect(uri, headers: headers);
}
