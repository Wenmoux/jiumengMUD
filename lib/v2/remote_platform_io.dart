/*
 * [INPUT]: MudSessionRegistry 与随机本地端口。
 * [OUTPUT]: 带令牌鉴权的远程 WebSocket 网关与响应式网页端（手机默认终端模式、宽屏可切换旧梦三卷工作台）。
 * [POS]: V2 远程网页访问服务实现（IO 平台）。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'events.dart';
import 'protocol.dart';
import 'remote_common.dart';
import 'session.dart';

class _ConnectedClient {
  _ConnectedClient({required this.info, required this.socket});

  final MudRemoteClientInfo info;
  final WebSocket socket;
  String? selectedSessionId;
  int selectedRevision = 0;
  bool closed = false;
}

class MudRemoteAccessServiceImpl implements MudRemoteAccessService {
  MudRemoteAccessServiceImpl(this.registry, {this.commandHandler});

  final MudSessionRegistry registry;
  final MudRemoteCommandHandler? commandHandler;
  final _random = Random.secure();
  final _clients = <String, _ConnectedClient>{};
  HttpServer? _server;
  Process? _cloudflared;
  final _cloudflaredOutput = <StreamSubscription<String>>[];
  final _changes = StreamController<MudRemoteAccessInfo?>.broadcast();
  MudRemoteAccessInfo? _info;
  var _clientSeq = 0;

  @override
  bool get isRunning => _server != null;

  @override
  MudRemoteAccessInfo? get info => _info;

  @override
  Stream<MudRemoteAccessInfo?> get changes => _changes.stream;

  @override
  List<MudRemoteClientInfo> get clients =>
      List.unmodifiable(_clients.values.map((c) => c.info));

  @override
  Future<MudRemoteAccessInfo> start({int port = 0}) async {
    if (_server != null && _info != null) return _info!;
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      port,
      shared: false,
    );
    _server = server;
    final token = _makeToken();
    _info = MudRemoteAccessInfo(localPort: server.port, token: token);
    _changes.add(_info);
    server.listen(_handleRequest, onError: (_) {});
    await _tryStartCloudflared(server.port, token);
    await _waitForPublicUrl();
    return _info!;
  }

  @override
  Future<MudRemoteAccessInfo?> refreshToken() async {
    final current = _info;
    if (_server == null || current == null) return null;
    await disconnectAllClients();
    _info = MudRemoteAccessInfo(
      localPort: current.localPort,
      token: _makeToken(),
      publicUrl: current.publicUrl,
      tunnelError: current.tunnelError,
    );
    _changes.add(_info);
    return _info;
  }

  @override
  Future<void> disconnectAllClients() async {
    final active = _clients.values.toList();
    _clients.clear();
    for (final client in active) {
      try {
        await client.socket.close();
      } on Object {
        // 忽略已断开连接
      }
    }
  }

  @override
  Future<void> stop() async {
    await disconnectAllClients();
    for (final subscription in _cloudflaredOutput) {
      await subscription.cancel();
    }
    _cloudflaredOutput.clear();
    _cloudflared?.kill();
    _cloudflared = null;
    await _server?.close(force: true);
    _server = null;
    _info = null;
    _changes.add(null);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final current = _info;
    if (current == null) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
      return;
    }
    final path = request.uri.path;
    final authorized = request.uri.queryParameters['token'] == current.token;
    if (path == '/health') {
      if (!authorized) {
        await _rejectUnauthorized(request);
        return;
      }
      request.response.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.cacheControlHeader, 'no-store');
      request.response.write(
        jsonEncode({'ok': true, 'clients': _clients.length}),
      );
      await request.response.close();
      return;
    }
    if (path == '/ws') {
      if (!authorized) {
        await _rejectUnauthorized(request);
        return;
      }
      final remoteAddr =
          request.connectionInfo?.remoteAddress.address ?? '127.0.0.1';
      final socket = await WebSocketTransformer.upgrade(request);
      unawaited(_handleSocket(socket, remoteAddr));
      return;
    }
    if (path == '/' || path == '/index.html') {
      if (!authorized) {
        await _rejectUnauthorized(request);
        return;
      }
      request.response.headers
        ..contentType = ContentType.html
        ..set(HttpHeaders.cacheControlHeader, 'no-store');
      request.response.write(_html(current.token));
      await request.response.close();
      return;
    }
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  Future<void> _rejectUnauthorized(HttpRequest request) async {
    request.response.statusCode = HttpStatus.unauthorized;
    request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    await request.response.close();
  }

  Future<void> _handleSocket(WebSocket socket, String remoteAddress) async {
    final clientId = 'web-${++_clientSeq}';
    final client = _ConnectedClient(
      info: MudRemoteClientInfo(
        id: clientId,
        address: remoteAddress,
        connectedAt: DateTime.now(),
      ),
      socket: socket,
    );
    _clients[clientId] = client;
    final updates = registry.updates.listen((update) {
      final frame = update.frame;
      if (frame != null) {
        if (client.selectedSessionId != update.id) return;
        final engine = registry[update.id];
        if (engine == null) return;
        if (client.selectedRevision > 0 &&
            frame.snapshot.revision > client.selectedRevision + 1) {
          client.selectedRevision = engine.snapshot.revision;
          _sendJson(client, _snapshotJson(update.id, engine));
          return;
        }
        client.selectedRevision = frame.snapshot.revision;
        _sendJson(client, _frameJson(update.id, frame, engine));
      } else if (update.phase != null || update.sessionChanged) {
        _sendJson(client, _sessionListJson());
      }
    });
    _sendJson(client, _sessionListJson());
    if (registry.ids.isNotEmpty) {
      final id = registry.ids.first;
      final session = registry[id];
      if (session != null) {
        client.selectedSessionId = id;
        client.selectedRevision = session.snapshot.revision;
        _sendJson(client, _snapshotJson(id, session));
      }
    }
    try {
      await for (final message in socket) {
        if (message is! String) continue;
        final decoded = jsonDecode(message);
        if (decoded is! Map) continue;
        if (decoded['type'] == 'snapshot') {
          final id = '${decoded['session'] ?? ''}';
          final session = registry[id];
          if (session != null) {
            client.selectedSessionId = id;
            client.selectedRevision = session.snapshot.revision;
            _sendJson(client, _snapshotJson(id, session));
          }
          continue;
        }
        if (decoded['type'] != 'command') continue;
        final id = '${decoded['session'] ?? ''}';
        final command = '${decoded['command'] ?? ''}'.trim();
        final session = registry[id];
        if (session == null || command.isEmpty) continue;
        client.selectedSessionId = id;
        try {
          if (commandHandler != null) {
            await commandHandler!(id, command);
          } else {
            await session.sendCommand(command);
          }
        } catch (error) {
          _sendJson(client, {'type': 'error', 'message': '$error'});
        }
      }
    } finally {
      client.closed = true;
      _clients.remove(clientId);
      await updates.cancel();
      await socket.close();
    }
  }

  void _sendJson(_ConnectedClient client, Map<String, Object?> payload) {
    if (client.closed) return;
    try {
      client.socket.add(jsonEncode(payload));
    } on StateError {
      client.closed = true;
    } on WebSocketException {
      client.closed = true;
    }
  }

  Map<String, Object?> _frameJson(
    String id,
    MudFrame frame,
    MudSessionEngine? engine,
  ) {
    final snapshot = frame.snapshot;
    final payload = <String, Object?>{
      'type': 'frame',
      'session': id,
      'revision': snapshot.revision,
      'lines': [
        for (final line in frame.lines) {'text': line.text, 'raw': line.raw},
      ],
    };
    if (engine != null) payload['profileUi'] = _profileUiJson(engine.profile);
    var includeRoom = false;
    var includeAttributes = false;
    var includeInventory = false;
    var includeQuickCommands = false;
    var includeChats = false;
    var includePopups = false;
    var includeCatalogs = false;
    for (final event in frame.events) {
      if (event.data['catalogKey'] != null ||
          event.data['catalogEntries'] != null) {
        includeCatalogs = true;
      }
      switch (event.kind) {
        case MudEventKind.room:
          includeRoom = true;
        case MudEventKind.status || MudEventKind.attribute:
          includeAttributes = true;
        case MudEventKind.inventory:
          includeInventory = true;
        case MudEventKind.shortcuts:
          includeQuickCommands = true;
        case MudEventKind.chat:
          includeChats = true;
        case MudEventKind.popup:
          includePopups = true;
        case MudEventKind.text ||
            MudEventKind.prompt ||
            MudEventKind.telnet ||
            MudEventKind.unknown:
          break;
      }
    }
    if (includeRoom) payload['room'] = _roomJson(snapshot);
    if (includeAttributes) payload['attributes'] = snapshot.attributes;
    if (includeInventory) {
      final replace = frame.events.any(
        (event) =>
            event.kind == MudEventKind.inventory &&
            event.data['replace'] == true,
      );
      if (replace) {
        payload['inventoryReplace'] = true;
        payload['inventory'] = _inventoryJson(snapshot);
      } else {
        payload['inventoryDelta'] = _inventoryDeltaJson(snapshot, frame.events);
      }
    }
    if (includeQuickCommands) {
      final replace = frame.events.any(
        (event) =>
            event.kind == MudEventKind.shortcuts &&
            event.data['replace'] == true,
      );
      if (replace) {
        payload['quickCommandsReplace'] = true;
        payload['quickCommands'] = _quickCommandsJson(snapshot, engine);
      } else {
        payload['quickCommandsDelta'] = _quickCommandsDeltaJson(frame.events);
      }
    }
    if (includeChats) {
      payload['chatsDelta'] = [
        for (final event in frame.events)
          if (event.kind == MudEventKind.chat) _chatJson(event),
      ];
    }
    if (includePopups) {
      payload['popupsDelta'] = [
        for (final event in frame.events)
          if (event.kind == MudEventKind.popup) _popupJson(event),
      ];
    }
    if (includeCatalogs) {
      payload['catalogs'] = {
        for (final entry in snapshot.catalogs.entries)
          entry.key: [for (final item in entry.value) item.toJson()],
      };
    }
    return payload;
  }

  Map<String, Object?> _snapshotJson(String id, MudSessionEngine session) {
    final snapshot = session.snapshot;
    return {
      'type': 'snapshot',
      'session': id,
      'name': session.profile.name,
      'profileUi': _profileUiJson(session.profile),
      'revision': snapshot.revision,
      'phase': session.phase.name,
      'lines': [
        for (final line in snapshot.displayTerminalLines)
          {'text': line.text, 'raw': line.raw},
      ],
      'room': _roomJson(snapshot),
      'roomEntities': [
        for (final item in snapshot.roomEntities)
          {
            'id': item.id,
            'name': item.name,
            'kind': item.kind,
            'status': item.status,
            'isSelf': item.isSelf,
            'hostile': item.hostile,
            'hp': item.hp,
            'hpMax': item.hpMax,
            'fields': item.fields,
            'actions': [for (final action in item.actions) action.toJson()],
          },
      ],
      'attributes': snapshot.attributes,
      'inventory': [..._inventoryJson(snapshot)],
      'quickCommands': _quickCommandsJson(snapshot, session),
      'catalogs': {
        for (final entry in snapshot.catalogs.entries)
          entry.key: [for (final item in entry.value) item.toJson()],
      },
      'chats': [
        for (final chat in snapshot.chats)
          {'channel': chat.channel, 'sender': chat.sender, 'text': chat.text},
      ],
      'popups': _popupsJson(snapshot),
      'chatTemplate': session.profile.workbench.command('chat', 'say {text}'),
    };
  }

  Map<String, Object?>? _roomJson(MudSnapshot snapshot) {
    final room = snapshot.room;
    if (room == null) return null;
    return {
      'id': room.id,
      'name': room.name,
      'description': room.description,
      'exits': room.exits,
    };
  }

  List<Map<String, Object?>> _inventoryJson(MudSnapshot snapshot) => [
    for (final item in snapshot.inventory)
      {
        'id': item.id,
        'name': item.name,
        'count': item.count,
        'category': item.category,
        'actions': [for (final action in item.actions) action.toJson()],
      },
  ];

  List<Map<String, Object?>> _inventoryDeltaJson(
    MudSnapshot snapshot,
    Iterable<MudEvent> events,
  ) {
    final ids = <String>{
      for (final event in events)
        if (event.kind == MudEventKind.inventory)
          event.fields['id'] ?? event.fields['name'] ?? event.text,
    };
    return [
      for (final item in snapshot.inventory)
        if (ids.contains(item.id))
          {
            'id': item.id,
            'name': item.name,
            'count': item.count,
            'category': item.category,
            'actions': [for (final action in item.actions) action.toJson()],
          },
    ];
  }

  List<Map<String, Object?>> _quickCommandsDeltaJson(
    Iterable<MudEvent> events,
  ) {
    return [
      for (final event in events)
        if (event.kind == MudEventKind.shortcuts && event.data['items'] is List)
          for (final item in event.data['items'] as List)
            if (item is Map)
              MudCommand.fromJson(Map<String, dynamic>.from(item)).toJson(),
    ];
  }

  Map<String, Object?> _chatJson(MudEvent event) => {
    'channel': event.fields['channel'] ?? 'all',
    if (event.fields['sender'] != null) 'sender': event.fields['sender'],
    'text': event.fields['text'] ?? event.text,
  };

  Map<String, Object?> _popupJson(MudEvent event) => {
    'id':
        event.fields['id'] ??
        '${event.source}:${event.receivedAt?.microsecondsSinceEpoch ?? 0}',
    'title': event.fields['title'] ?? event.source,
    'text': event.fields['text'] ?? event.text,
    'kind': event.fields['type'] ?? 'info',
    if (event.data['fields'] is List) 'fields': event.data['fields'],
    if (event.data['options'] is List) 'options': event.data['options'],
    'actions': [
      if (event.data['actions'] is List)
        for (final item in event.data['actions'] as List)
          if (item is Map)
            MudCommand.fromJson(Map<String, dynamic>.from(item)).toJson(),
    ],
  };

  List<Map<String, Object?>> _quickCommandsJson(
    MudSnapshot snapshot,
    MudSessionEngine? session,
  ) {
    return [
      for (final command in [
        ...snapshot.quickCommands,
        ...?session?.profile.commands,
      ])
        {
          'id': command.id,
          'label': command.label,
          'command': command.command,
          'group': command.group,
          if (command.action != null) 'action': command.action,
        },
    ];
  }

  List<Map<String, Object?>> _popupsJson(MudSnapshot snapshot) {
    return [
      for (final popup in snapshot.popups)
        {
          'id': popup.id,
          'title': popup.title,
          'text': popup.text,
          'kind': popup.kind,
          'confirmationOrders': popup.confirmationOrders,
          if (popup.cancelCommand != null) 'cancelCommand': popup.cancelCommand,
          'quantity': popup.quantity,
          'quantityInitial': popup.quantityInitial,
          'data': popup.data,
          'fields': [
            for (final field in popup.fields)
              {
                'id': field.id,
                'label': field.label,
                'kind': field.kind,
                'required': field.required,
                'initialValue': field.initialValue,
                'min': field.min,
                'max': field.max,
                'maxLength': field.maxLength,
                'catalogKey': field.catalogKey,
                'query': field.query,
                'source': field.source,
                'options': [
                  for (final option in field.options)
                    {
                      'id': option.id,
                      'label': option.label,
                      'command': option.command,
                      'disabled': option.disabled,
                    },
                ],
              },
          ],
          'actions': [for (final action in popup.actions) action.toJson()],
        },
    ];
  }

  Map<String, Object?> _profileUiJson(MudServerProfile profile) {
    return {
      'name': profile.name,
      'commands': [for (final command in profile.commands) command.toJson()],
      'layout': {
        'showLeftPanel': profile.layout.showLeftPanel,
        'showRightPanel': profile.layout.showRightPanel,
        'showAttributes': profile.layout.showAttributes,
        'showInventory': profile.layout.showInventory,
        'showChat': profile.layout.showChat,
        'showRoom': profile.layout.showRoom,
        'showQuickCommands': profile.layout.showQuickCommands,
      },
      'panels': {
        for (final panel in profile.panels)
          panel.id: {
            'title': panel.title,
            'kind': panel.kind,
            'visible': panel.visible,
            'fields': [
              for (final field in panel.fields)
                {
                  'key': field.key,
                  'label': field.label,
                  if (field.format != null) 'format': field.format,
                  if (field.maxKey != null) 'maxKey': field.maxKey,
                  'kind': field.kind,
                  'visible': field.visible,
                },
            ],
          },
      },
      'workbench': {
        'labels': profile.workbench.labels,
        'commands': profile.workbench.commands,
        'statusPanelId': profile.workbench.statusPanelId,
        'topActions': [
          for (final command in profile.workbench.topActions) command.toJson(),
        ],
        'chatChannels': [
          for (final channel in profile.workbench.chatChannels)
            {
              'id': channel.id,
              'label': channel.label,
              'matches': channel.matches,
              'includeAll': channel.includeAll,
              'visible': channel.visible,
              if (channel.sendCommand != null)
                'sendCommand': channel.sendCommand,
            },
        ],
        'directions': [
          for (final direction in mudEffectiveDirections(
            profile.workbench.directions,
          ))
            {
              'id': direction.id,
              'label': direction.label,
              'command': direction.command,
              'matches': direction.matches,
              'order': direction.order,
              if (direction.dx != null) 'dx': direction.dx,
              if (direction.dy != null) 'dy': direction.dy,
              'visible': direction.visible,
              'frameworkDefault': mudGenericDirections.any(
                (base) =>
                    base.id == direction.id &&
                    base.command == direction.command &&
                    base.matches.length == direction.matches.length &&
                    base.matches.every(direction.matches.contains),
              ),
            },
        ],
      },
    };
  }

  Map<String, Object?> _sessionListJson() => {
    'type': 'sessions',
    'sessions': [
      for (final id in registry.ids)
        if (registry[id] != null)
          {
            'id': id,
            'name': registry[id]!.profile.name,
            'phase': registry[id]!.phase.name,
          },
    ],
  };

  Future<void> _tryStartCloudflared(int port, String token) async {
    try {
      final process = await Process.start('cloudflared', [
        'tunnel',
        '--url',
        'http://127.0.0.1:$port',
        '--no-autoupdate',
      ], runInShell: true);
      _cloudflared = process;
      void readLine(String line) {
        final match = RegExp(r'https://[^ ]+\.trycloudflare\.com')
            .firstMatch(line);
        if (match == null || _info == null) return;
        _info = MudRemoteAccessInfo(
          localPort: port,
          token: token,
          publicUrl: match.group(0),
        );
        _changes.add(_info);
      }

      _cloudflaredOutput.add(
        process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen(readLine),
      );
      _cloudflaredOutput.add(
        process.stderr
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen(readLine),
      );
      unawaited(
        process.exitCode.then((code) {
          if (_server == null || _cloudflared != process || _info == null) {
            return;
          }
          if (_info!.publicUrl != null) return;
          _info = MudRemoteAccessInfo(
            localPort: port,
            token: token,
            tunnelError: 'cloudflared 已退出（代码 $code）',
          );
          _changes.add(_info);
        }),
      );
    } on Object {
      _cloudflared = null;
      _info = _info == null
          ? null
          : MudRemoteAccessInfo(
              localPort: _info!.localPort,
              token: _info!.token,
              publicUrl: _info!.publicUrl,
              tunnelError: '无法启动 cloudflared，请检查安装和 PATH',
            );
      _changes.add(_info);
    }
  }

  Future<void> _waitForPublicUrl() async {
    for (var attempt = 0; attempt < 20; attempt++) {
      if (_info?.publicUrl != null || _cloudflared == null) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  String _makeToken() {
    final values = List<int>.generate(18, (_) => _random.nextInt(256));
    return base64UrlEncode(values).replaceAll('=', '');
  }

  /// 响应式远程网页客户端：默认终端模式，宽屏浏览器一键切换旧梦原生三卷工作台；支持宣纸/黑金/经典终端三主题与 ANSI 配色。
  String _html(String token) {
    final escapedToken = const HtmlEscape().convert(token);
    return '''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>旧梦 MUD V2 · 远程网页端</title>
<style>
:root{--bg:#f1ebe0;--bar:#f8f3e9;--panel:#fbf7ee;--term:#fcf9f2;--sunken:#ebe3d4;--line:#d8cebc;--ink:#2a2622;--muted:#786f62;--accent:#b33a2b;--accent-soft:#f2e0db;--jade:#47765e}
[data-theme="dark"]{--bg:#121311;--bar:#1b1d19;--panel:#1c1e1a;--term:#171916;--sunken:#10110f;--line:#3b3a31;--ink:#e8e0d2;--muted:#9d9483;--accent:#cfa85d;--accent-soft:#372e1f;--jade:#6b967c}
[data-theme="classic"]{--bg:#090d0c;--bar:#0f1514;--panel:#111917;--term:#0c1110;--sunken:#080b0a;--line:#2e443e;--ink:#d7e6e0;--muted:#84a197;--accent:#74c4ab;--accent-soft:#1b332d;--jade:#b4d284}
*{box-sizing:border-box}html,body{height:100%;margin:0;background:var(--bg);color:var(--ink);font:13px/1.5 "Noto Sans SC","Microsoft YaHei",sans-serif;overflow:hidden}
.shell{display:flex;flex-direction:column;height:100%}
header{display:flex;align-items:center;gap:8px;padding:6px 10px;background:var(--bar);border-bottom:1px solid var(--line);flex-wrap:wrap}
.seal{padding:2px 6px;border:1.2px solid var(--accent);background:var(--accent-soft);color:var(--accent);font:700 12px "KaiTi",serif;border-radius:3px}
header select,header button{background:var(--term);color:var(--ink);border:1px solid var(--line);border-radius:3px;padding:4px 8px;font-size:12px;cursor:pointer}
header button.active{background:var(--accent-soft);color:var(--accent);border-color:var(--accent);font-weight:600}
.status{font-size:11.5px;color:var(--jade);margin-left:auto}
.stage{flex:1;min-height:0;display:flex;gap:7px;padding:7px}
.rail{width:250px;display:flex;flex-direction:column;gap:7px;min-height:0}
.right{width:280px;display:flex;flex-direction:column;gap:7px;min-height:0}
.center{flex:1;min-width:0;min-height:0;display:flex;flex-direction:column;gap:7px}
.card{background:var(--panel);border:1px solid var(--line);border-radius:4px;display:flex;flex-direction:column;min-height:0}
.card-h{padding:5px 9px;border-bottom:1px solid var(--line);font-size:12px;font-weight:600;color:var(--accent);display:flex;justify-content:space-between;align-items:center;background:var(--bar)}
.scroll{flex:1;overflow:auto;padding:8px}
#out{font:13px/1.48 "JetBrains Mono","Consolas",monospace;white-space:pre-wrap;word-break:break-word;background:var(--term)}
.stats-grid{display:grid;grid-template-columns:1fr 1fr;gap:4px;padding:7px}
.stat{background:var(--sunken);border:1px solid var(--line);border-radius:3px;padding:4px 6px;font-size:11px;display:flex;justify-content:space-between}
.compass{display:grid;grid-template-columns:repeat(3,1fr);gap:4px;padding:7px}
.compass button{min-height:30px;background:var(--term);color:var(--ink);border:1px solid var(--line);border-radius:3px;font-size:11px;cursor:pointer}
.compass button.center-cell{background:var(--accent-soft);border-color:var(--accent);font-weight:600}
.compass button:disabled{opacity:.4;cursor:default}
.quick{display:flex;gap:5px;padding:5px 8px;overflow-x:auto;background:var(--panel);border-top:1px solid var(--line)}
.quick button{white-space:nowrap;min-height:32px;padding:4px 10px;background:var(--term);color:var(--ink);border:1px solid var(--line);border-radius:3px;cursor:pointer;font-size:12px}
.composer{display:flex;gap:6px;padding:6px 8px;background:var(--panel);border-top:1px solid var(--line)}
.composer input{flex:1;min-height:36px;padding:6px 9px;background:var(--term);color:var(--ink);border:1px solid var(--line);border-radius:3px;font:13px monospace}
.composer button{min-width:60px;min-height:36px;background:var(--accent);color:var(--bar);border:none;border-radius:3px;font-weight:600;cursor:pointer}
.chat-item{margin-bottom:6px;font-size:12px}.chat-ch{color:var(--jade);font-weight:600}.chat-s{color:var(--accent);font-weight:600}
.popup-host{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;padding:16px;pointer-events:none;z-index:20}
.popup-card{pointer-events:auto;max-width:min(520px,calc(100vw - 32px));max-height:calc(100vh - 32px);overflow:auto;background:var(--panel);border:1px solid var(--accent);box-shadow:0 12px 36px rgba(0,0,0,.32);border-radius:5px}
.popup-head{display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--bar);border-bottom:1px solid var(--line);color:var(--accent);font-weight:600}
.popup-body{padding:12px;white-space:pre-wrap}.popup-actions{display:flex;gap:6px;flex-wrap:wrap;padding:0 12px 12px}.popup-actions button{padding:5px 10px;background:var(--term);color:var(--ink);border:1px solid var(--line);border-radius:3px;cursor:pointer}.popup-close{margin-left:auto;padding:0 5px;background:transparent!important;border:0!important;color:var(--muted);cursor:pointer}
.mode-term .rail,.mode-term .right,.mode-term .room-bar{display:none}
@media (max-width:959px){.rail,.right{display:none}}
</style>
</head>
<body data-theme="dark">
<div class="shell mode-term" id="app">
  <header>
    <span class="seal">旧梦</span>
    <select id="session" aria-label="选择会话"></select>
    <button id="modeBtn" type="button" title="宽屏可切换旧梦原生三卷工作台">终端模式</button>
    <select id="themeSel" aria-label="切换主题">
      <option value="dark">旧梦黑金</option>
      <option value="paper">旧梦宣纸</option>
      <option value="classic">经典终端</option>
    </select>
    <button id="clearBtn" type="button">清屏</button>
    <span class="status" id="status">正在连接...</span>
  </header>
  <div class="stage">
    <aside class="rail">
      <div class="card" style="flex:1"><div class="card-h"><span id="statsTitle">人物属性</span><button id="scoreBtn" type="button">刷新</button></div><div class="stats-grid" id="stats"></div></div>
      <div class="card" style="flex:1"><div class="card-h"><span id="inventoryTitle">背包物品</span><button id="invBtn" type="button">刷新</button></div><div class="scroll" id="inv">暂无背包数据</div></div>
    </aside>
    <section class="center">
      <div class="card room-bar" style="flex:none"><div class="card-h"><span id="roomName">等待场景</span><button id="lookBtn" type="button">观察</button></div><div style="padding:6px 9px;font-size:12px;color:var(--muted)" id="roomDesc">等待区服返回当前场景。</div></div>
      <div class="card" style="flex:1"><div class="card-h"><span>江湖见闻 / 原文终端</span><span id="followHint" style="font-size:11px;color:var(--muted)">正在接收消息</span></div><div class="scroll" id="out">正在连接远程会话...</div></div>
      <div class="quick" id="quick"></div>
      <form class="composer" id="cmdForm"><input id="cmd" autocomplete="off" placeholder="输入命令"><button type="submit">发送</button></form>
    </section>
    <aside class="right">
      <div class="card" style="flex:none"><div class="card-h"><span id="mapTitle">移动地图</span></div><div class="compass" id="compass"></div></div>
      <div class="card" style="flex:1"><div class="card-h"><span id="chatTitle">江湖传音</span></div><div class="scroll" id="chats">暂无聊天消息</div><form class="composer" id="chatForm"><input id="chatInput" autocomplete="off" placeholder="写下一句江湖传音"><button id="chatSend" type="submit">传音</button></form></div>
    </aside>
  </div>
</div>
<div class="popup-host" id="popupHost"></div>
<script>
const app=document.getElementById('app'),out=document.getElementById('out'),cmd=document.getElementById('cmd'),sel=document.getElementById('session'),statusEl=document.getElementById('status'),statsEl=document.getElementById('stats'),invEl=document.getElementById('inv'),chatsEl=document.getElementById('chats'),quickEl=document.getElementById('quick'),compassEl=document.getElementById('compass'),roomNameEl=document.getElementById('roomName'),roomDescEl=document.getElementById('roomDesc'),modeBtn=document.getElementById('modeBtn'),themeSel=document.getElementById('themeSel'),statsTitleEl=document.getElementById('statsTitle'),inventoryTitleEl=document.getElementById('inventoryTitle'),mapTitleEl=document.getElementById('mapTitle'),chatTitleEl=document.getElementById('chatTitle'),chatInputEl=document.getElementById('chatInput'),chatSendEl=document.getElementById('chatSend'),popupHost=document.getElementById('popupHost');
let session='',chatTpl='say {text}',hist=[],hIdx=-1,workbench=false,uiProfile={};
let remoteRevision=0;
let remoteState={room:null,attributes:{},inventory:[],quickCommands:[],chats:[],popups:[]};
const ansiColors=['#545049','#d86b60','#7ec48c','#e0be6c','#72a9db','#c989d6','#6ec6c2','#e6dfd2'];
function esc(s){return String(s).replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]));}
function ansiHtml(line){
  const raw=(line&&typeof line==='object')?(line.raw||line.text||''):String(line||'');
  let cur='',outHtml='';
  const parts=raw.split(/\\x1b\\[([0-9;]*)m/);
  for(let i=0;i<parts.length;i++){
    if(i%2===0){if(parts[i]) outHtml+=cur?('<span style="'+cur+'">'+esc(parts[i])+'</span>'):esc(parts[i]);}
    else{
      const codes=(parts[i]||'0').split(';').map(Number);
      for(const c of codes){
        if(c===0) cur='';
        else if(c===1) cur+='font-weight:700;';
        else if(c>=30&&c<=37) cur+='color:'+ansiColors[c-30]+';';
        else if(c>=90&&c<=97) cur+='color:'+ansiColors[c-90]+';';
      }
    }
  }
  return outHtml;
}
function send(c){if(!c||!session)return;ws.send(JSON.stringify({type:'command',session,command:c}));}
function has(m,key){return Object.prototype.hasOwnProperty.call(m,key);}
function mergeById(current,delta){
  const next=[...current];
  for(const item of (delta||[])){
    const id=String(item.id||item.command||item.label||'');
    const index=next.findIndex(value=>String(value.id||value.command||value.label||'')===id);
    if(index>=0)next[index]=item;else next.push(item);
  }
  return next;
}
function resetRemoteState(){remoteState={room:null,attributes:{},inventory:[],quickCommands:[],chats:[],popups:[]};}
function requestSnapshot(){if(session)ws.send(JSON.stringify({type:'snapshot',session}));}
function label(key,fallback){return (((uiProfile.workbench||{}).labels||{})[key]||fallback);}
function applyProfile(p){
  if(!p)return;
  uiProfile=p;
  const wb=p.workbench||{};
  const layout=p.layout||{};
  document.querySelector('.rail').style.display=layout.showLeftPanel===false?'none':'';
  document.querySelector('.right').style.display=layout.showRightPanel===false?'none':'';
  chatTpl=(wb.commands||{}).chat||chatTpl;
  statsTitleEl.textContent=label('characterTitle','人物属性');
  inventoryTitleEl.textContent=label('inventoryTitle','背包物品');
  mapTitleEl.textContent=label('mapTitle','移动地图');
  chatTitleEl.textContent=label('chatTitle','江湖传音');
  chatInputEl.placeholder=label('chatInputHint','写下一句江湖传音');
  chatSendEl.textContent=label('chatSendLabel','传音');
}
function runLocalAction(action){
  if(!action)return;
  if(action==='clear_terminal'){out.innerHTML='';return;}
  if(['open_attributes','open_inventory','open_chat','open_map'].includes(action)){
    workbench=true;
    app.classList.remove('mode-term');
    modeBtn.textContent='旧梦工作台';
    modeBtn.classList.add('active');
  }
}
function runButton(q){runLocalAction(q.action);send(q.command);}
function renderPopups(items){
  if(!items||!items.length)return;
  const p=items[items.length-1];
  popupHost.innerHTML='';
  const card=document.createElement('div');card.className='popup-card';
  const head=document.createElement('div');head.className='popup-head';head.append(document.createTextNode(p.title||'提示'));
  const close=document.createElement('button');close.className='popup-close';close.textContent='关闭';close.onclick=()=>popupHost.innerHTML='';head.appendChild(close);card.appendChild(head);
  const body=document.createElement('div');body.className='popup-body';body.textContent=p.text||'';card.appendChild(body);
  const actions=document.createElement('div');actions.className='popup-actions';
  for(const action of (p.actions||[])){const b=document.createElement('button');b.textContent=action.label||action.command||'执行';b.onclick=()=>{runButton(action);popupHost.innerHTML='';};actions.appendChild(b);}
  if(actions.children.length)card.appendChild(actions);
  popupHost.appendChild(card);
}
function chatLabel(id){
  const channels=(uiProfile.workbench||{}).chatChannels||[];
  const value=String(id||'all');
  const hit=channels.find(c=>String(c.id||'')===value||(c.matches||[]).some(m=>String(m).toLowerCase()===value.toLowerCase()));
  return hit&&hit.label?hit.label:value;
}
function directionForExit(directions,exit){
  const value=String(exit||'').trim().toLowerCase();
  return directions.find(d=>[d.id,d.command,...(d.matches||[])].some(k=>String(k||'').trim().toLowerCase()===value));
}
function directionPosition(d){
  if(Number.isFinite(Number(d.dx))&&Number.isFinite(Number(d.dy)))return [Number(d.dx),Number(d.dy)];
  const key=String(d.id||'').trim().toLowerCase();
  return ({north:[0,-1],south:[0,1],east:[1,0],west:[-1,0],northeast:[1,-1],northwest:[-1,-1],southeast:[1,1],southwest:[-1,1]})[key]||null;
}
function createDirectionButton(direction,exit){
  const b=document.createElement('button');
  b.textContent=direction?direction.label:(exit||'·');
  b.disabled=!direction;
  if(direction){b.title=direction.command||direction.label;b.onclick=()=>runButton(direction);}
  return b;
}
function renderCompass(room){
  if(!room){compassEl.innerHTML='';return;}
  const configured=((uiProfile.workbench||{}).directions||[]).filter(d=>d.visible!==false);
  const exits=(room.exits||[]).map(e=>String(e));
  const directions=configured.length?configured:exits.map((e,i)=>({id:e,label:e,command:e,matches:[e],order:i}));
  compassEl.innerHTML='';
  const placed=directions.map(d=>({d,pos:directionPosition(d)})).filter(item=>item.pos&&item.pos[0]>=-1&&item.pos[0]<=1&&item.pos[1]>=-1&&item.pos[1]<=1);
  if(placed.length){
    for(let row=-1;row<=1;row++)for(let col=-1;col<=1;col++){
      const b=document.createElement('button');
      if(row===0&&col===0){b.className='center-cell';b.textContent=room.name||'当前';b.onclick=()=>send((uiProfile.workbench||{}).commands?.look||'look');}
      else{
        const item=placed.find(value=>value.pos[0]===col&&value.pos[1]===row);
        const d=item&&item.d;
        const exit=d&&exits.find(e=>directionForExit([d],e));
        const cell=createDirectionButton(d&&exit?{...d,command:d.frameworkDefault?exit:d.command}:null,exit);
        compassEl.appendChild(cell);continue;
      }
      compassEl.appendChild(b);
    }
    for(const d of directions.filter(item=>!placed.some(value=>value.d===item))){
      const exit=exits.find(e=>directionForExit([d],e));
      if(exit)compassEl.appendChild(createDirectionButton({...d,command:d.frameworkDefault?exit:d.command},exit));
    }
    return;
  }
  const center=document.createElement('button');center.className='center-cell';center.textContent=room.name||'当前';center.onclick=()=>send((uiProfile.workbench||{}).commands?.look||'look');compassEl.appendChild(center);
  for(const d of directions){const exit=exits.find(e=>directionForExit([d],e));if(exit)compassEl.appendChild(createDirectionButton({...d,command:d.frameworkDefault?exit:d.command},exit));}
}
function renderStats(attributes){
  const panelId=(uiProfile.workbench||{}).statusPanelId||'status';
  const panel=(uiProfile.panels||{})[panelId]||{};
  const fields=(panel.fields||[]).filter(f=>f.visible!==false);
  const entries=fields.length?fields.map(f=>[f.label||f.key,(attributes||{})[f.key],f.maxKey?((attributes||{})[f.maxKey]):null]):Object.entries(attributes||{}).slice(0,12).map(([k,v])=>[k,v,null]);
  statsEl.innerHTML=entries.length?entries.map(([k,v,max])=>'<div class="stat"><span>'+esc(k)+'</span><b>'+esc(v==null?'—':(max==null||max==='')?v:(v+' / '+max))+'</b></div>').join(''):'<div style="color:var(--muted);font-size:12px">等待数据</div>';
}
function renderState(m){
  applyProfile(m.profileUi);
  if(m.chatTemplate) chatTpl=m.chatTemplate;
  if(has(m,'room')) remoteState.room=m.room;
  if(m.attributes) remoteState.attributes={...remoteState.attributes,...m.attributes};
  if(m.inventory) remoteState.inventory=m.inventory;
  if(m.inventoryDelta) remoteState.inventory=mergeById(remoteState.inventory,m.inventoryDelta);
  if(m.quickCommands) remoteState.quickCommands=m.quickCommands;
  if(m.quickCommandsDelta) remoteState.quickCommands=mergeById(remoteState.quickCommands,m.quickCommandsDelta);
  if(m.chats) remoteState.chats=m.chats;
  if(m.chatsDelta) remoteState.chats=[...remoteState.chats,...m.chatsDelta].slice(-200);
  if(m.popups) remoteState.popups=m.popups;
  if(m.popupsDelta) remoteState.popups=[...remoteState.popups,...m.popupsDelta].slice(-32);
  const room=remoteState.room;
  if(room){
    roomNameEl.textContent=room.name||'等待场景';
    roomDescEl.textContent=room.description||'等待区服返回当前场景。';
    renderCompass(room);
  }else{
    roomNameEl.textContent='等待场景';
    roomDescEl.textContent='等待区服返回当前场景。';
    compassEl.innerHTML='';
  }
  renderStats(remoteState.attributes);
  invEl.innerHTML=remoteState.inventory.length?remoteState.inventory.map(i=>'<div class="stat" style="margin-bottom:4px"><span>'+esc(i.name)+'</span><b>×'+esc(i.count)+'</b></div>').join(''):label('inventoryEmpty','暂无背包数据');
  chatsEl.innerHTML=remoteState.chats.length?remoteState.chats.slice(-80).map(c=>'<div class="chat-item"><span class="chat-ch">['+esc(chatLabel(c.channel))+']</span> '+(c.sender?'<span class="chat-s">'+esc(c.sender)+'：</span>':'')+esc(c.text)+'</div>').join(''):label('chatEmpty','暂无聊天消息');
  chatsEl.scrollTop=chatsEl.scrollHeight;
  if(m.popups||m.popupsDelta)renderPopups(remoteState.popups);
  if(m.quickCommands||m.quickCommandsDelta||uiProfile.commands||((uiProfile.workbench||{}).topActions||[]).length){
    quickEl.innerHTML='';
    const seen=new Set();
    const list=[...remoteState.quickCommands,...(((uiProfile.workbench||{}).topActions)||[]),...(uiProfile.commands||[])];
    list.forEach(q=>{if(!q.command||seen.has(q.command))return;seen.add(q.command);const b=document.createElement('button');b.textContent=q.label||q.command;b.onclick=()=>runButton(q);quickEl.appendChild(b);});
  }
}
const ws=new WebSocket((location.protocol==='https:'?'wss://':'ws://')+location.host+'/ws?token=$escapedToken');
ws.onopen=()=>{statusEl.textContent='已连接远程网关';};
ws.onclose=()=>{statusEl.textContent='连接已断开';};
ws.onmessage=e=>{
  const m=JSON.parse(e.data);
  if(m.type==='sessions'){
    const prev=session;
    sel.replaceChildren(...(m.sessions||[]).map(item=>{const o=document.createElement('option');o.value=item.id;o.textContent=item.name+' · '+item.phase;return o;}));
    session=prev&&[...sel.options].some(o=>o.value===prev)?prev:(sel.value||'');
    sel.value=session;
  }else if(m.type==='snapshot'&&m.session===session){
    remoteRevision=Number(m.revision||0);
    resetRemoteState();
    out.innerHTML=(m.lines||[]).map(l=>'<div>'+ansiHtml(l)+'</div>').join('');
    out.scrollTop=out.scrollHeight;
    renderState(m);
  }else if(m.type==='frame'&&m.session===session){
    const nextRevision=Number(m.revision||0);
    if(remoteRevision>0&&nextRevision>remoteRevision+1){requestSnapshot();return;}
    if(nextRevision&&nextRevision<=remoteRevision)return;
    remoteRevision=nextRevision||remoteRevision;
    if(m.lines&&m.lines.length){out.insertAdjacentHTML('beforeend',m.lines.map(l=>'<div>'+ansiHtml(l)+'</div>').join(''));out.scrollTop=out.scrollHeight;}
    renderState(m);
  }else if(m.type==='error'){
    out.insertAdjacentHTML('beforeend','<div style="color:#d86b60">'+esc(m.message)+'</div>');
  }
};
sel.onchange=()=>{session=sel.value;remoteRevision=0;resetRemoteState();out.innerHTML='';requestSnapshot();};
document.getElementById('cmdForm').onsubmit=e=>{e.preventDefault();const v=cmd.value.trim();if(!v)return;hist.push(v);hIdx=-1;send(v);cmd.value='';};
cmd.onkeydown=e=>{if(e.key==='ArrowUp'&&hist.length){hIdx=Math.min(hist.length-1,hIdx+1);cmd.value=hist[hist.length-1-hIdx];e.preventDefault();}else if(e.key==='ArrowDown'){hIdx=Math.max(-1,hIdx-1);cmd.value=hIdx<0?'':hist[hist.length-1-hIdx];e.preventDefault();}};
document.getElementById('chatForm').onsubmit=e=>{e.preventDefault();const el=document.getElementById('chatInput');const v=el.value.trim();if(!v)return;send(chatTpl.replace('{text}',v));el.value='';};
document.getElementById('clearBtn').onclick=()=>{out.innerHTML='';};
document.getElementById('lookBtn').onclick=()=>send('look');
document.getElementById('scoreBtn').onclick=()=>send('score');
document.getElementById('invBtn').onclick=()=>send('inventory');
modeBtn.onclick=()=>{workbench=!workbench;app.classList.toggle('mode-term',!workbench);modeBtn.textContent=workbench?'旧梦工作台':'终端模式';modeBtn.classList.toggle('active',workbench);};
themeSel.onchange=()=>{document.body.dataset.theme=themeSel.value==='paper'?'':themeSel.value;};
</script>
</body>
</html>''';
  }
}

MudRemoteAccessService createMudRemoteAccessService(
  MudSessionRegistry registry, {
  MudRemoteCommandHandler? commandHandler,
}) => MudRemoteAccessServiceImpl(registry, commandHandler: commandHandler);
