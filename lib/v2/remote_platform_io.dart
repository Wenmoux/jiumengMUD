import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'events.dart';
import 'remote_common.dart';
import 'session.dart';

class MudRemoteAccessServiceImpl implements MudRemoteAccessService {
  MudRemoteAccessServiceImpl(this.registry);

  final MudSessionRegistry registry;
  final _random = Random.secure();
  HttpServer? _server;
  Process? _cloudflared;
  StreamSubscription<String>? _cloudflaredOutput;
  MudRemoteAccessInfo? _info;

  @override
  bool get isRunning => _server != null;

  @override
  MudRemoteAccessInfo? get info => _info;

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
    server.listen(_handleRequest, onError: (_) {});
    await _tryStartCloudflared(server.port, token);
    return _info!;
  }

  @override
  Future<void> stop() async {
    await _cloudflaredOutput?.cancel();
    _cloudflaredOutput = null;
    _cloudflared?.kill();
    _cloudflared = null;
    await _server?.close(force: true);
    _server = null;
    _info = null;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final current = _info;
    if (current == null) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
      return;
    }
    if (request.uri.path == '/health') {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
      return;
    }
    if (request.uri.path == '/ws') {
      if (request.uri.queryParameters['token'] != current.token) {
        request.response.statusCode = HttpStatus.unauthorized;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      unawaited(_handleSocket(socket));
      return;
    }
    request.response.headers.contentType = ContentType.html;
    request.response.write(_html(current.token));
    await request.response.close();
  }

  Future<void> _handleSocket(WebSocket socket) async {
    final updates = registry.updates.listen((update) {
      final frame = update.frame;
      if (frame == null) return;
      socket.add(jsonEncode(_frameJson(update.id, frame)));
    });
    socket.add(
      jsonEncode({
        'type': 'sessions',
        'sessions': registry.ids.toList(growable: false),
      }),
    );
    try {
      await for (final message in socket) {
        if (message is! String) continue;
        final decoded = jsonDecode(message);
        if (decoded is! Map) continue;
        if (decoded['type'] != 'command') continue;
        final id = '${decoded['session'] ?? ''}';
        final command = '${decoded['command'] ?? ''}'.trim();
        final session = registry[id];
        if (session == null || command.isEmpty) continue;
        try {
          await session.sendCommand(command);
        } catch (error) {
          socket.add(jsonEncode({'type': 'error', 'message': '$error'}));
        }
      }
    } finally {
      await updates.cancel();
      await socket.close();
    }
  }

  Map<String, Object?> _frameJson(String id, MudFrame frame) {
    final snapshot = frame.snapshot;
    return {
      'type': 'frame',
      'session': id,
      'revision': snapshot.revision,
      'lines': [for (final line in frame.lines) line.text],
      'attributes': snapshot.attributes,
      'inventory': [
        for (final item in snapshot.inventory)
          {'id': item.id, 'name': item.name, 'count': item.count},
      ],
      'chats': [
        for (final chat in snapshot.chats)
          {'channel': chat.channel, 'sender': chat.sender, 'text': chat.text},
      ],
    };
  }

  Future<void> _tryStartCloudflared(int port, String token) async {
    try {
      final process = await Process.start('cloudflared', [
        'tunnel',
        '--url',
        'http://127.0.0.1:$port',
        '--no-autoupdate',
      ], runInShell: true);
      _cloudflared = process;
      _cloudflaredOutput = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            final match = RegExp(r'https://[^ ]+\.trycloudflare\.com')
                .firstMatch(line);
            if (match == null || _info == null) return;
            _info = MudRemoteAccessInfo(
              localPort: port,
              token: token,
              publicUrl: match.group(0),
            );
          });
    } on Object {
      _cloudflared = null;
    }
  }

  String _makeToken() {
    final values = List<int>.generate(18, (_) => _random.nextInt(256));
    return base64UrlEncode(values).replaceAll('=', '');
  }

  String _html(String token) {
    final escapedToken = const HtmlEscape().convert(token);
    return '''<!doctype html>
<meta charset="utf-8">
<title>旧梦远程终端</title>
<style>body{font-family:monospace;background:#111;color:#d7e5df;margin:0}main{padding:12px}pre{white-space:pre-wrap;min-height:70vh}form{display:flex;gap:8px}input{flex:1;background:#222;color:#fff;border:1px solid #555;padding:8px}button{padding:8px}</style>
<main><pre id="out">正在连接...</pre><form><input id="cmd" autocomplete="off"><button>发送</button></form></main>
<script>
const out=document.querySelector('#out'), input=document.querySelector('#cmd'); let session='';
const ws=new WebSocket((location.protocol==='https:'?'wss://':'ws://')+location.host+'/ws?token=$escapedToken');
ws.onmessage=e=>{const m=JSON.parse(e.data); if(m.type==='sessions'){session=(m.sessions||[])[0]||'';} else if(m.type==='frame') out.textContent+=(m.lines||[]).join('\\n')+'\\n'; else if(m.type==='error') out.textContent+='\\n'+m.message+'\\n';};
document.querySelector('form').onsubmit=e=>{e.preventDefault();ws.send(JSON.stringify({type:'command',session,command:input.value}));input.value='';};
</script>''';
  }
}

MudRemoteAccessService createMudRemoteAccessService(
  MudSessionRegistry registry,
) => MudRemoteAccessServiceImpl(registry);
