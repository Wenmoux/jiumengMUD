/*
 * [INPUT]: WebSocket 地址和区服 JSON 中的握手请求头。
 * [OUTPUT]: 浏览器平台的 WebSocketChannel 连接工厂。
 * [POS]: 浏览器传输适配，遵循浏览器 WebSocket API 的请求头限制。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel connectMudWebSocket(
  Uri uri, {
  Map<String, String> headers = const {},
}) {
  if (headers.isNotEmpty) {
    throw UnsupportedError('浏览器 WebSocket 不支持自定义握手请求头');
  }
  return WebSocketChannel.connect(uri);
}
