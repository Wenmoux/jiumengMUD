/*
 * [INPUT]: WebSocket 地址和区服 JSON 中的握手请求头。
 * [OUTPUT]: 当前平台可用的 WebSocketChannel 连接工厂。
 * [POS]: 传输层的平台适配入口，隔离浏览器与 dart:io 的握手能力。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
export 'websocket_connect_stub.dart'
    if (dart.library.io) 'websocket_connect_io.dart';
