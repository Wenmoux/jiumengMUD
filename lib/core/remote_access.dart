// [INPUT]: ClientSessions、GameSession、GpsAtlas、cloudflared 与令牌授权请求。
// [OUTPUT]: 本机和公网链接、会话快照、网页断线选角恢复与面板问答。
// [POS]: 桌面会话的网页入口。服务持有隧道子进程，每条连接独立选择会话。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'ansi_commands.dart' show containsRobotMenuCommand, hasAnsiCommandMacro;
import 'client_sessions.dart';
import 'gps_atlas.dart';
import 'models.dart';
import 'session.dart';

class _QuickTunnel {
  static final _address = RegExp(
    r'https://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.trycloudflare\.com/?(?=[\s|"]|$)',
  );
  final origin = Completer<Uri?>();
  late final Future<Uri> ready;
  Uri? url;
  Future<Process>? spawning;
  void drain(Stream<List<int>> output) {
    void readLine(String line) {
      if (origin.isCompleted) return;
      final match = _address.firstMatch(line);
      if (match != null) origin.complete(Uri.parse(match[0]!));
    }

    output
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          readLine,
          onError: (Object _) {
            if (!origin.isCompleted) origin.complete(null);
          },
        );
  }

  Future<void> close() async {
    if (!origin.isCompleted) origin.complete(null);
    final pending = spawning;
    if (pending == null) return;
    try {
      final process = await pending.timeout(const Duration(seconds: 2));
      process.kill();
      await process.exitCode.timeout(
        const Duration(seconds: 2),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return process.exitCode;
        },
      );
    } on TimeoutException {
      unawaited(
        pending.then((process) => process.kill(), onError: (Object _) {}),
      );
    } on ProcessException {
      // 启动异常由 ready 传给调用方。
    }
  }
}

class RemoteAccessService {
  RemoteAccessService(this.sessions);

  final ClientSessions sessions;
  HttpServer? _server;
  String? _token;
  bool _disposed = false;
  int _generation = 0;
  Future<void>? _opening;
  Future<void> _closing = Future.value();
  _QuickTunnel? _tunnel;
  Future<void> _tunnelClosing = Future.value();
  void Function()? onTunnelChanged;
  Uri? get tunnelUrl => _tunnel?.url;

  final _clients = <WebSocket, String>{};
  final _sending = Set<GameSession>.identity();
  final _tunnelSockets = <WebSocket>{};
  final _byId = <String, GameSession>{};
  final _listeners = Map<GameSession, void Function()>.identity();
  final _ids = Expando<String>();
  int _nextId = 0;
  final _dirty = <String>{};
  bool _listChanged = false;
  Timer? _broadcastTimer;

  bool get running => _server != null;
  int? get port => _server?.port;
  String? get token => _token;

  Uri? get url {
    if (!running) return null;
    final port = this.port!;
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: port,
      queryParameters: {'token': _token!},
    );
  }

  /// 返回带当前令牌的公网地址。隧道启动失败时抛出异常，本地地址由 url 提供。
  Future<Uri> startTunnel() {
    if (_disposed) return Future.error(StateError('远程服务已释放'));
    final active = _tunnel;
    if (active != null) return active.ready;
    final tunnel = _tunnel = _QuickTunnel();
    return tunnel.ready = _startTunnel(tunnel);
  }

  Future<Uri> _startTunnel(_QuickTunnel tunnel) async {
    try {
      await start();
      await _tunnelClosing;
      final local = url;
      if (_tunnel != tunnel || local == null) throw StateError('隧道启动已取消');
      final binary = Platform.isWindows ? 'cloudflared.exe' : 'cloudflared';
      final args = ['tunnel', '--no-autoupdate', '--loglevel', 'info'];
      tunnel.spawning = Process.start(binary, [...args, '--url', local.origin]);
      final process = await tunnel.spawning!;
      tunnel.drain(process.stdout);
      tunnel.drain(process.stderr);
      unawaited(
        process.exitCode.then((_) {
          if (_tunnel != tunnel) return;
          if (!tunnel.origin.isCompleted) tunnel.origin.complete(null);
          tunnel.spawning = null;
          unawaited(stopTunnel());
        }),
      );
      final origin = await tunnel.origin.future.timeout(
        const Duration(seconds: 30),
      );
      if (_tunnel != tunnel || origin == null) {
        throw StateError('隧道已停止或启动失败');
      }
      final remote = tunnel.url = origin.replace(
        queryParameters: local.queryParameters,
      );
      onTunnelChanged?.call();
      return remote;
    } catch (_) {
      if (_tunnel == tunnel) await stopTunnel();
      rethrow;
    }
  }

  Future<void> stopTunnel() {
    final tunnel = _tunnel;
    if (tunnel == null) return _tunnelClosing;
    _tunnel = null;
    final sockets = _tunnelSockets.toList();
    final closing = _tunnelClosing = Future.wait<void>([
      _tunnelClosing,
      tunnel.close(),
      for (final socket in sockets) _close(socket),
    ]).then<void>((_) {});
    scheduleMicrotask(() => onTunnelChanged?.call());
    return closing;
  }

  Future<void> start() {
    if (_disposed) return Future.error(StateError('远程服务已释放'));
    if (running) return Future.value();
    final generation = _generation;
    return _opening ??= _bind(generation).whenComplete(() {
      if (_generation == generation) _opening = null;
    });
  }

  Future<void> _bind(int generation) async {
    await _closing;
    if (_generation != generation) return;
    final random = Random.secure();
    final token = base64UrlEncode(
      List.generate(24, (_) => random.nextInt(256)),
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_generation != generation) {
      await server.close(force: true);
      return;
    }
    _server = server;
    _token = token;
    sessions.addListener(_syncSessions);
    _syncSessions();
    server.listen(
      (request) => _handleRequest(server, request),
      onError: (Object _) {
        if (identical(server, _server)) unawaited(stop());
      },
      onDone: () {
        if (identical(server, _server)) unawaited(stop());
      },
    );
  }

  Future<void> stop() {
    final pending = _opening;
    final server = _server;
    if (pending == null && server == null && _tunnel == null) return _closing;
    // 在第一个异步关闭操作前撤销授权，迟到的绑定和升级均失效。
    _generation++;
    _opening = null;
    _server = null;
    _token = null;
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _dirty.clear();
    _listChanged = false;
    if (server != null) sessions.removeListener(_syncSessions);
    for (final entry in _listeners.entries) {
      entry.key.logChanges.removeListener(entry.value);
    }
    _listeners.clear();
    _byId.clear();
    _sessionList = null;
    _links = Expando();
    final tunnelClosing = stopTunnel();
    final sockets = _clients.keys.toList();
    _clients.clear();
    return _closing = Future.wait<void>([
      tunnelClosing,
      if (pending != null) pending.catchError((Object _) {}),
      if (server != null) server.close(force: true).then<void>((_) {}),
      for (final socket in sockets) _close(socket),
    ]).then<void>((_) {});
  }

  Future<void> dispose() {
    _disposed = true;
    onTunnelChanged = null;
    return stop();
  }

  Future<void> _close(WebSocket socket) async {
    _tunnelSockets.remove(socket);
    _clients.remove(socket);
    try {
      await socket
          .close(WebSocketStatus.goingAway)
          .timeout(const Duration(seconds: 2));
    } on StateError {
      // 写入端已关闭。
    } on IOException {
      // 对端已断开。
    } on TimeoutException {
      // WebSocket 继续执行自身的关闭超时。
    }
  }

  void _syncSessions() {
    final current = sessions.all;
    // 每条连接各自选择角色，只有名册变化才需要调整监听。
    if (identical(current, _sessionList)) return;
    _sessionList = current;
    final live = Set<GameSession>.identity()..addAll(current);
    _byId.removeWhere((id, session) {
      if (live.contains(session)) return false;
      session.logChanges.removeListener(_listeners.remove(session)!);
      return true;
    });
    for (final session in current) {
      if (_listeners.containsKey(session)) continue;
      final id = _ids[session] ??= 's${++_nextId}';
      _byId[id] = session;
      (String, SessionPhase, bool) summary() =>
          (session.connectionAccount, session.phase, session.canSend);
      var previous = summary();
      void changed() {
        final next = summary();
        final changedSummary = next != previous;
        previous = next;
        if (_clients.isEmpty) return;
        if (changedSummary) _listChanged = true;
        _dirty.add(id);
        _scheduleBroadcast();
      }

      _listeners[session] = changed;
      session.logChanges.addListener(changed);
    }
    if (_clients.isNotEmpty) {
      _listChanged = true;
      _scheduleBroadcast();
    }
  }

  void _scheduleBroadcast() {
    _broadcastTimer ??= Timer(const Duration(milliseconds: 50), _broadcast);
  }

  String get _defaultId => _ids[sessions.selected]!;

  void _broadcast() {
    _broadcastTimer = null;
    final encoded = <String, String>{};
    for (final socket in _clients.keys.toList()) {
      var id = _clients[socket]!;
      if (!_byId.containsKey(id)) {
        id = _defaultId;
        _clients[socket] = id;
      }
      if (!_listChanged && !_dirty.contains(id)) continue;
      _send(socket, encoded.putIfAbsent(id, () => _snapshot(id)));
    }
    _dirty.clear();
    _listChanged = false;
  }

  Future<void> _handleRequest(HttpServer server, HttpRequest request) async {
    final response = request.response;
    try {
      response.headers
        ..set(HttpHeaders.cacheControlHeader, 'no-store')
        ..set('Referrer-Policy', 'no-referrer')
        ..set('X-Frame-Options', 'DENY');
      final token = _token;
      final query = request.uri.queryParametersAll;
      final path = request.uri.path.isEmpty ? '/' : request.uri.path;
      final host = request.headers[HttpHeaders.hostHeader]?.singleOrNull;
      final tunnel = _tunnel;
      final remote = tunnel?.url;
      final publicHost =
          remote != null &&
          (host == remote.authority || host == '${remote.host}:443');
      if (!identical(server, _server) ||
          token == null ||
          query['token']?.singleOrNull != token) {
        response.statusCode = HttpStatus.unauthorized;
      } else if (host == null ||
          (!publicHost &&
              host != url?.authority &&
              host != 'localhost:$port')) {
        response.statusCode = HttpStatus.forbidden;
      } else if (WebSocketTransformer.isUpgradeRequest(request)) {
        final origins = request.headers['origin'];
        final origin = origins?.singleOrNull;
        // cloudflared 可保留公网 Host，也可将它改写为回环地址。
        final viaTunnel =
            publicHost || (remote != null && origin == remote.origin);
        final expected = viaTunnel ? remote.origin : 'http://$host';
        if (origins != null && origin != expected) {
          response.statusCode = HttpStatus.forbidden;
        } else {
          final socket = await WebSocketTransformer.upgrade(
            request,
            maxPayloadLength: 65536,
          );
          if (!identical(server, _server) ||
              _token != token ||
              (viaTunnel && tunnel != _tunnel)) {
            await _close(socket);
          } else {
            if (viaTunnel) _tunnelSockets.add(socket);
            _attach(socket);
          }
          return;
        }
      } else if (path == '/' || path == '/index.html') {
        response
          ..headers.contentType = ContentType.html
          ..write(_page);
      } else if (path == '/health') {
        response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': true, 'port': port}));
      } else if (path == '/snapshot') {
        final id = query['sessionId']?.singleOrNull ?? _defaultId;
        response.headers.contentType = ContentType.json;
        if (_byId.containsKey(id)) {
          response.write(_snapshot(id));
        } else {
          response.statusCode = HttpStatus.notFound;
          response.write(_error('unknown_session'));
        }
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    } on StateError {
      // 停止时 HTTP 服务会强制关闭未完成的响应。
    } on IOException {
      // 连接在 HTTP 响应或升级期间断开。
    } on FormatException {
      response.statusCode = HttpStatus.badRequest;
      await response.close();
    }
  }

  void _attach(WebSocket socket) {
    final id = _defaultId;
    _clients[socket] = id;
    socket.pingInterval = const Duration(seconds: 30);
    socket.listen(
      (message) {
        if (!_clients.containsKey(socket)) return;
        try {
          unawaited(
            _receive(socket, message is String ? jsonDecode(message) : null),
          );
        } on FormatException {
          _send(socket, _error('invalid_request'));
        }
      },
      onDone: () {
        _clients.remove(socket);
        _tunnelSockets.remove(socket);
      },
      onError: (Object _) => unawaited(_close(socket)),
      cancelOnError: true,
    );
    _send(socket, _snapshot(id));
  }

  String _error(String code) => jsonEncode({'type': 'error', 'message': code});

  static final _sensitive = RegExp(
    r'密码|口令|password|passphrase',
    caseSensitive: false,
  );
  static final _invalidLine = RegExp(r'[\r\n\x00]');
  final _panelIds = Expando<int>();
  int _nextPanelId = 0;

  GameEvent? _prompt(GameSession session) {
    final panel = session.panel;
    if (session.ansiLoginPending ||
        panel == null ||
        panel.catalogOperation != null)
      return null;
    return panel.confirmation != null ||
            panel.panelPart == PanelPart.inputTemplate
        ? panel
        : null;
  }

  String _inputContext(GameSession session) {
    final prompt = session.panel;
    return [
      session.ansiAdapterContext.generation,
      session.roomRevision,
      session.ansiLoginPending,
      session.ansiLoginSensitive,
      session.ansiLoginAwaitingEnter,
      if (prompt != null) _panelIds[prompt] ??= ++_nextPanelId,
    ].join(':');
  }

  bool _answer(
    GameSession session,
    GameEvent panel,
    String input, {
    String? template,
  }) {
    final value = input.trim();
    if (panel.confirmation case final confirmation?) {
      if (value.toLowerCase() == 'n') {
        session.dismissPanel();
        return true;
      }
      if (confirmation.quantity) {
        if (!RegExp(r'^[1-9][0-9]*$').hasMatch(value) ||
            int.tryParse(value) == null) {
          return false;
        }
      } else if (value.toLowerCase() != 'y') {
        return false;
      }
      final amount = confirmation.quantity ? value : confirmation.initial;
      return session.submitPanel(panel, [
        for (final order in confirmation.orders)
          order.replaceAll(r'$N', amount),
      ]);
    }
    final marker = panel.text.indexOf(r'$zj#');
    final source = marker < 0 ? '' : panel.text.substring(marker + 4);
    if (template != null && template != source) return false;
    final resolved = source.isEmpty
        ? input
        : source.contains(r'$txt#')
        ? source.replaceAll(r'$txt#', input)
        : '$source $input';
    return session.submitPanel(panel, [
      resolved,
    ], echo: !_sensitive.hasMatch(visibleText(panel.text)));
  }

  Future<bool> _dispatch(
    GameSession session,
    String command,
    bool action,
  ) async {
    if (session.ansiLoginPending) {
      return !action && await session.sendTypedExpanded(command);
    }
    final prompt = _prompt(session);
    if (prompt != null) return !action && _answer(session, prompt, command);
    if (containsRobotMenuCommand(command)) return false;
    if (!action) return session.sendTypedExpanded(command);
    if (session.scrollActions.any((item) => item.command == command)) {
      return session.turnPage(session.panel!, command);
    }
    final actions = [
      ...session.exits,
      ...session.shortcuts,
      ...session.titleActions,
      ...session.objects,
      for (final event in session.panelOutput) ...event.actions,
      for (final event in session.panelOutput)
        for (final item in event.inventory ?? const <InventoryItem>[])
          ...item.actions,
    ];
    final actionItem = actions
        .expand(_leaves)
        .where((item) => item.command == command)
        .firstOrNull;
    if (actionItem == null || command.trim().isEmpty) return false;
    if (command.startsWith('_')) return session.send(command);
    if (command.contains(r'$txt#')) {
      session.openPanel(
        GameEvent(
          EventKind.panel,
          actionItem.label + r'$zj#' + command,
          panelPart: PanelPart.inputTemplate,
        ),
      );
      return true;
    }
    if (command.contains(';') || hasAnsiCommandMacro(command))
      return session.sendTypedExpanded(command);
    return session.send(command);
  }

  Future<void> _receive(WebSocket socket, Object? message) async {
    if (message is! Map<String, dynamic> || message['sessionId'] is! String) {
      _send(socket, _error('invalid_request'));
      return;
    }
    final id = message['sessionId'] as String;
    final session = _byId[id];
    final command = message['command'];
    final requestId = message['requestId'];
    String? error;
    if (session == null) {
      error = 'unknown_session';
    } else if (message['type'] == 'select') {
      _clients[socket] = id;
      _send(socket, _snapshot(id));
      return;
    } else if (message['type'] != 'command' &&
            message['type'] != 'panelInput' ||
        command is! String ||
        command.length > 8192 ||
        _invalidLine.hasMatch(command) ||
        message['type'] == 'panelInput' &&
            (message['value'] is! String ||
                (message['value'] as String).length > 8192 ||
                _invalidLine.hasMatch(message['value'] as String)) ||
        message['type'] == 'command' &&
            command.trim().isEmpty &&
            !session.ansiLoginAwaitingEnter &&
            _prompt(session) == null) {
      error = 'invalid_request';
    } else if (_clients[socket] != id ||
        (requestId != null ||
                message.containsKey('context') ||
                session.ansiLoginPending ||
                _prompt(session) != null) &&
            message['context'] != _inputContext(session)) {
      error = 'selection_mismatch';
    } else if (!session.canSend ||
        session.ansiLoginPending && message['type'] == 'panelInput' ||
        !_sending.add(session)) {
      error = 'command_rejected';
    } else {
      try {
        final prompt = _prompt(session);
        final accepted = message['type'] == 'panelInput'
            ? prompt != null &&
                  _answer(
                    session,
                    prompt,
                    message['value'] as String,
                    template: command,
                  )
            : await _dispatch(session, command, message['action'] == true);
        if (!accepted) {
          error = 'command_rejected';
        }
      } on Object {
        error = 'command_rejected';
      } finally {
        _sending.remove(session);
      }
    }
    if (!_clients.containsKey(socket)) return;
    // 面板提交后先同步新输入上下文，再允许浏览器继续发令。
    if (session != null &&
        identical(_byId[id], session) &&
        _clients[socket] == id &&
        message['context'] != _inputContext(session)) {
      _send(socket, _snapshot(id));
    }
    if (requestId is int) {
      _send(
        socket,
        jsonEncode({
          'type': error == null ? 'accepted' : 'error',
          'sessionId': id,
          'requestId': requestId,
          if (error != null) 'message': error,
        }),
      );
    } else if (error != null) {
      _send(socket, _error(error));
    }
  }

  void _send(WebSocket socket, String payload) {
    try {
      socket.add(payload);
    } on Object {
      unawaited(_close(socket));
    }
  }

  String _snapshot(String id) => jsonEncode({
    'type': 'snapshot',
    'sessions': [
      for (final entry in _byId.entries)
        {
          'id': entry.key,
          'account': entry.value.connectionAccount,
          'phase': entry.value.phase.name,
          'canSend': entry.value.canSend,
        },
    ],
    'selectedId': id,
    'context': _inputContext(_byId[id]!),
    'session': _detail(id, _byId[id]!),
  });

  // GpsAtlas 以新实例发布修改。索引随地图回收，按房间读取相邻边。
  var _links = Expando<Map<String, List<GpsEdge>>>();
  List<GameSession>? _sessionList;

  Map<String, List<GpsEdge>> _index(GpsAtlas atlas) {
    final links = <String, List<GpsEdge>>{};
    for (final edge in atlas.edges.values) {
      if (edge.status == 'disabled') continue;
      (links[edge.from] ??= []).add(edge);
      if (edge.from != edge.to) (links[edge.to] ??= []).add(edge);
    }
    return links;
  }

  Iterable<GameAction> _leaves(GameAction action) sync* {
    if (action.menu.isEmpty) {
      yield action;
    } else {
      yield* action.menu.expand(_leaves);
    }
  }

  Map<String, Object?> _action(GameAction action) => {
    'key': action.key,
    'label': visibleText(action.label),
    if (action.menu.isNotEmpty) 'menu': action.menu.map(_action).toList(),
    'command': action.command,
  };

  Map<String, Object?> _detail(String id, GameSession session) {
    final gps = session.activeGps;
    final gpsCurrentId = gps?.currentId;
    final gpsRoom = gps?.atlas.rooms[gpsCurrentId];
    final people = <Map<String, Object?>>[];
    final items = <Map<String, Object?>>[];
    final objects = <Map<String, Object?>>[];
    for (final action in session.objects) {
      final object = _action(action);
      objects.add(object);
      (session.isRoomPerson(action) ? people : items).add(object);
    }
    final nearby = <Map<String, Object?>>[];
    if (gps != null && gpsCurrentId != null) {
      final atlas = gps.atlas;
      final links = _links[atlas] ??= _index(atlas);
      for (final edge in links[gpsCurrentId] ?? const <GpsEdge>[]) {
        final outgoing = edge.from == gpsCurrentId;
        final room = atlas.rooms[outgoing ? edge.to : edge.from];
        if (room == null) continue;
        nearby.add({
          'command': edge.command,
          'outgoing': outgoing,
          'name': room.name,
          'x': room.x,
          'y': room.y,
        });
      }
    }
    final panel = session.panel;
    final prompt = _prompt(session);
    final log = session.terminalLog;
    final panelText = session.panelOutput
        .where(
          (event) => event.actions.isEmpty || event.panelPart == PanelPart.body,
        )
        .map(
          (event) => visibleText(
            event.text.split(r'$zj#').first.replaceAll(r'$br#', '\n'),
          ).trim(),
        )
        .where((line) => line.isNotEmpty)
        .join('\n');
    return {
      'id': id,
      'phase': session.phase.name,
      'account': session.connectionAccount,
      'host': session.connectionAddress,
      'port': session.connectionPort,
      'mode': session.connectionMode.name,
      'room': visibleText(session.room),
      'description': visibleText(session.description),
      'canSend': session.canSend,
      'sensitive':
          session.ansiLoginSensitive ||
          prompt != null && _sensitive.hasMatch(visibleText(prompt.text)),
      'awaitingEnter': session.ansiLoginAwaitingEnter,
      'status': [
        for (final value in session.primaryPlayerStatus)
          {'name': visibleText(value.name), 'value': visibleText(value.value)},
      ],
      'exits': session.exits.map(_action).toList(),
      'shortcuts': session.shortcuts
          .followedBy(session.titleActions)
          .map(_action)
          .toList(),
      'objects': objects,
      'people': people,
      'items': items,
      'map': {
        'current': gpsRoom?.name ?? visibleText(session.room),
        'area': gpsRoom?.area ?? gps?.liveArea ?? '',
        'status': gps?.status ?? '',
        'currentId': gpsCurrentId,
        'nearby': nearby,
      },
      'inventory': [
        for (final item in session.inventoryItems)
          {
            'name': visibleText(item.name),
            'count': item.count,
            'description': visibleText(item.description),
          },
      ],
      'chats': [
        for (final item in session.chat.skip(max(0, session.chat.length - 100)))
          {'text': visibleText(item.text), 'category': item.category.name},
      ],
      'log': [
        for (final event in log.skip(max(0, log.length - 200)))
          {'kind': event.kind.name, 'text': visibleText(event.text)},
      ],
      'panel': panel == null
          ? null
          : {
              'kind': panel.kind.name,
              'part': panel.panelPart?.name,
              'text': panelText,
              if (panel.confirmation case final confirmation?)
                'confirmation': {
                  'prompt': visibleText(confirmation.prompt),
                  'quantity': confirmation.quantity,
                },
              'actions': [
                ...session.scrollActions.map(_action),
                for (final event in session.panelOutput)
                  ...event.actions.map(_action),
                for (final event in session.panelOutput)
                  for (final item in event.inventory ?? const <InventoryItem>[])
                    ...item.actions.map(_action),
              ],
            },
    };
  }
}

const _page = r'''<!doctype html>
<html lang="zh-CN">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover, interactive-widget=resizes-content">
<title>旧梦泥巴远程网页端</title>
<style>
* { box-sizing: border-box }
body {
  margin: 0; height: 100vh; height: 100dvh; display: flex; flex-direction: column;
  background: #11181b; color: #e7e3d6; font: 14px/1.5 system-ui,"Microsoft YaHei",sans-serif;
  overflow-wrap: anywhere; padding: env(safe-area-inset-top) env(safe-area-inset-right) 0 env(safe-area-inset-left);
}
header, footer, .actions { display: flex; gap: 8px; align-items: center }
header, footer { padding: 8px 12px; border-bottom: 1px solid #35454a }
footer { border-top: 1px solid #35454a; padding-bottom: max(8px,env(safe-area-inset-bottom)) }
main { display: grid; flex: 1; min-height: 0; grid-template-columns: minmax(0,1fr) 340px; grid-template-rows: minmax(0,1fr) }
section, aside { padding: 10px; overflow-y: auto; overscroll-behavior: contain }
section { display: flex; flex-direction: column; gap: 8px }
.card { border: 1px solid #35454a; border-radius: 6px; padding: 9px; white-space: pre-wrap }
aside .card { margin-bottom: 8px }
#room { flex: none; max-height: 40%; overflow: auto }
#out { flex: 1; min-height: 0; overflow: auto; white-space: pre-wrap; font: 14px/1.5 Consolas,monospace }
#state { color: #a9b8b4 }
#error { color: #ffc49a; padding: 0 12px }
.actions { flex-wrap: wrap; margin-top: 6px }
input, button, select {
  font: inherit; min-height: 44px; min-width: 0; max-width: 100%; padding: 7px 11px;
  background: #1f2b30; color: inherit; border: 1px solid #536d6a; border-radius: 5px;
}
input, select { flex: 1; font-size: 16px }
button { cursor: pointer; touch-action: manipulation }
button:active { background: #37524e }
button:disabled { opacity: .55 }
#send { padding-inline: 18px; color: #efdb9a }
#toggle { display: none }
@media (max-width: 720px) {
  header strong { display: none }
  #toggle { display: block }
  main { grid-template-columns: minmax(0,1fr) }
  main:not(.details) aside, main.details section { display: none }
  header, footer, section, aside { padding-inline: 8px }
  section { padding-block: 6px }
}
</style>
<header>
  <strong>旧梦泥巴远程网页端</strong>
  <select id="sessions" aria-label="切换会话" disabled></select>
  <span id="state" role="status">连接中</span>
  <button id="toggle" aria-controls="details">详情</button>
</header>
<main id="main">
  <section>
    <div id="room" class="card"></div>
    <div id="out" tabindex="0" aria-label="游戏日志"></div>
  </section>
  <aside id="details">
    <div id="panel" class="card" hidden></div>
    <div id="map" class="card"></div>
    <div id="status" class="card"></div>
    <div id="people" class="card"></div>
    <div id="items" class="card"></div>
    <div id="inventory" class="card"></div>
    <div id="chat" class="card"></div>
  </aside>
</main>
<div id="error" role="alert"></div>
<footer>
  <input id="cmd" aria-label="输入命令" placeholder="输入命令" autocomplete="off" autocapitalize="off"
         autocorrect="off" spellcheck="false" enterkeyhint="send" maxlength="8192" disabled>
  <button id="send" disabled>发送</button>
</footer>
<script>
const $ = id => document.getElementById(id);
const sessions = $('sessions'), input = $('cmd'), out = $('out');
const url = new URL('/', location.href);
url.protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
url.searchParams.set('token', new URLSearchParams(location.search).get('token'));
let ws, reconnectTimer, retry = 0, suspended = false;
const phases = {idle:'空闲', connecting:'连接中', signingIn:'登录中', playing:'在线', closed:'离线', demo:'演示'};
let current = null, pending = null, commandPending = null, requestSequence = 0;
let currentContext = '', lastList = '', composing = false, follow = true;
const rendered = new Map();

function controls() {
  const online = ws?.readyState === WebSocket.OPEN && !!current;
  sessions.disabled = !online || !!pending || !!commandPending || !sessions.options.length;
  const disabled = !online || !!pending || !!commandPending || !current?.canSend;
  input.disabled = $('send').disabled = disabled;
  document.querySelectorAll('.actions button').forEach(button => button.disabled = disabled);
}

function card(id, title, text, actions = []) {
  const signature = JSON.stringify([title, text, actions]);
  if (rendered.get(id) === signature) return;
  rendered.set(id, signature);
  const box = $(id), heading = document.createElement('strong');
  heading.textContent = title;
  box.replaceChildren(heading);
  if (text) box.append('\n' + text);
  const buttons = document.createElement('div');
  const owner = current.id;
  buttons.className = 'actions';
  function addActions(parent, actions) {
    for (const action of actions) {
      if (action.menu?.length) {
        const group = document.createElement('details');
        const label = document.createElement('summary');
        label.textContent = action.label;
        group.append(label);
        addActions(group, action.menu);
        parent.append(group);
        continue;
      }
      if (!action.command) {
        parent.append('\n' + action.label);
        continue;
      }
      const button = document.createElement('button');
      button.textContent = action.label || action.command;
      button.onclick = () => {
        if (current.id !== owner || !button.isConnected) return;
        send(action.command, true);
      };
      parent.append(button);
    }
  }
  addActions(buttons, actions);
  if (buttons.hasChildNodes()) box.append(buttons);
}

function render(bundle) {
  const {sessions: list, selectedId, session} = bundle;
  if (pending && selectedId !== pending && list.some(item => item.id === pending)) return;
  retry = 0;
  pending = null;
  const options = list.map(item => [item.id, (item.account || '会话') + ' · ' + item.id]);
  const signature = JSON.stringify(options);
  if (signature !== lastList) {
    sessions.replaceChildren(...options.map(([id, label]) => new Option(label, id)));
    lastList = signature;
  }
  sessions.value = selectedId;
  const switched = current?.id !== selectedId;
  if (switched || (current?.sensitive ?? false) !== session.sensitive) {
    input.value = '';
    composing = false;
    input.type = session.sensitive ? 'password' : 'text';
  }
  if (switched) {
    commandPending = null;
    rendered.clear();
    $('details').scrollTop = $('room').scrollTop = 0;
    follow = true;
  }
  current = session;
  currentContext = bundle.context || session.context || '';
  input.placeholder = session.sensitive ? '输入口令' : session.awaitingEnter ? '按回车进入' : '输入命令';
  if (!session.sensitive && session.panel?.part === 'inputTemplate') input.placeholder = session.panel.text || '输入内容';
  if (session.panel?.confirmation) input.placeholder = session.panel.confirmation.quantity ? '输入数量' : '确认输入 y，取消输入 n';
  $('state').textContent = phases[session.phase] || session.phase;
  card('room', session.room || '未定位', session.description, [...session.exits, ...session.shortcuts]);
  const map = session.map;
  const nearby = map.nearby.map(edge => (edge.outgoing ? edge.command + ' → ' : '← ') + edge.name);
  card('map', '小地图', [map.area, map.current, ...nearby, map.status].filter(Boolean).join('\n'));
  card('status', '属性', session.status.map(item => item.name + ' ' + item.value).join('\n') || '暂无数据');
  card('people', '此地人物', session.people.length ? '' : '暂无数据', session.people);
  card('items', '此地物件', session.items.length ? '' : '暂无数据', session.items);
  card('inventory', '背包', session.inventory.map(item => item.name + (item.count == null ? '' : ' ×' + item.count)).join('\n') || '暂无数据');
  card('chat', '聊天', session.chats.slice(-30).map(item => item.text).join('\n'));
  $('panel').hidden = !session.panel;
  if (session.panel) {
    const prompt = session.panel.confirmation;
    const actions = session.panel.actions || [];
    card('panel', '互动', prompt ? prompt.prompt : session.panel.text, actions);
  }
  const log = session.log.map(event => event.text).join('\n');
  if (out.textContent !== log) out.textContent = log;
  if (follow) out.scrollTop = out.scrollHeight;
  controls();
}

out.onscroll = () => {
  if (out.clientHeight) follow = out.scrollHeight - out.clientHeight - out.scrollTop < 24;
};
new ResizeObserver(() => {
  if (follow) out.scrollTop = out.scrollHeight;
}).observe(out);
if (window.visualViewport) {
  const fit = () => {
    if (visualViewport.scale === 1) document.body.style.height = visualViewport.height + 'px';
  };
  visualViewport.addEventListener('resize', fit);
  fit();
}
$('toggle').onclick = () => {
  const details = $('main').classList.toggle('details');
  $('toggle').textContent = details ? '返回' : '详情';
  if (!details && follow) out.scrollTop = out.scrollHeight;
};
function connect() {
  clearTimeout(reconnectTimer);
  const socket = ws = new WebSocket(url.href);
  pending = current?.id || null;
  commandPending = null;
  controls();
  socket.onopen = () => {
    if (socket === ws && pending) socket.send(JSON.stringify({type: 'select', sessionId: pending}));
  };
  socket.onclose = () => {
    if (ws !== socket) return;
    if (input.type === 'password') input.value = '';
    if (commandPending) $('error').textContent = '连接中断，请核对上一条指令的执行结果';
    commandPending = null;
    controls();
    if (suspended) return;
    const delay = Math.min(30, 2 ** retry++);
    $('state').textContent = '已断开，' + delay + ' 秒后重连';
    reconnectTimer = setTimeout(connect, delay * 1000);
  };
  socket.onmessage = event => {
    if (socket === ws) receive(JSON.parse(event.data));
  };
}
window.addEventListener('pagehide', () => {
  suspended = true;
  clearTimeout(reconnectTimer);
  ws.close();
});
window.addEventListener('pageshow', () => {
  if (!suspended) return;
  suspended = false;
  connect();
});
connect();
function receive(message) {
  if (message.type === 'snapshot') render(message);
  if (message.type === 'accepted' && commandPending &&
      message.requestId === commandPending.id &&
      message.sessionId === commandPending.sessionId) {
    if (input.value === commandPending.value) input.value = '';
    commandPending = null;
    controls();
  }
  if (message.type === 'error') {
    if (message.message === 'unknown_session' && !pending && !commandPending) return;
    if (message.requestId != null && commandPending &&
        message.requestId === commandPending.id) {
      commandPending = null;
    } else {
      pending = null;
      sessions.value = current?.id || '';
    }
    $('error').textContent = message.message === 'command_rejected' ? '指令未发送，请检查会话状态' : '请求失败，请重新选择会话';
    controls();
  }
}
sessions.onchange = () => {
  if (ws.readyState !== WebSocket.OPEN) return;
  $('error').textContent = '';
  pending = sessions.value;
  controls();
  ws.send(JSON.stringify({type: 'select', sessionId: pending}));
};
function send(command, action = false) {
  if (input.disabled || ws.readyState !== WebSocket.OPEN || sessions.value !== current.id) return;
  if (!command.trim() && !current.awaitingEnter) return;
  $('error').textContent = '';
  const id = ++requestSequence;
  commandPending = {id, sessionId: current.id, value: command};
  controls();
  ws.send(JSON.stringify({type: 'command', action, sessionId: current.id, context: currentContext, requestId: id, command}));
  return true;
}
function submit() {
  if (!composing && send(input.value)) {
    input.focus({preventScroll: true});
  }
}
$('send').onclick = submit;
input.oncompositionstart = () => composing = true;
input.oncompositionend = () => composing = false;
input.onkeydown = event => {
  if (event.key === 'Enter' && !event.isComposing && event.keyCode !== 229 && !event.repeat) {
    event.preventDefault();
    submit();
  }
};
</script>
</html>''';
