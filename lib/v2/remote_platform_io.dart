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
  final _cloudflaredOutput = <StreamSubscription<String>>[];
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
    await _waitForPublicUrl();
    return _info!;
  }

  @override
  Future<void> stop() async {
    for (final subscription in _cloudflaredOutput) {
      await subscription.cancel();
    }
    _cloudflaredOutput.clear();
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
      if (frame != null) {
        socket.add(jsonEncode(_frameJson(update.id, frame)));
      } else if (update.phase != null) {
        socket.add(jsonEncode(_sessionListJson()));
      } else if (update.sessionChanged) {
        socket.add(jsonEncode(_sessionListJson()));
      }
    });
    socket.add(jsonEncode(_sessionListJson()));
    for (final id in registry.ids) {
      final session = registry[id];
      if (session == null) continue;
      socket.add(jsonEncode(_snapshotJson(id, session)));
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
            socket.add(jsonEncode(_snapshotJson(id, session)));
          }
          continue;
        }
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
      'quickCommands': [
        for (final command in snapshot.quickCommands)
          {
            'id': command.id,
            'label': command.label,
            'command': command.command,
            'group': command.group,
          },
      ],
      'chats': [
        for (final chat in snapshot.chats)
          {'channel': chat.channel, 'sender': chat.sender, 'text': chat.text},
      ],
    };
  }

  Map<String, Object?> _snapshotJson(String id, MudSessionEngine session) {
    final snapshot = session.snapshot;
    return {
      'type': 'snapshot',
      'session': id,
      'revision': snapshot.revision,
      'phase': session.phase.name,
      'lines': [for (final line in snapshot.terminalLines) line.text],
      'attributes': snapshot.attributes,
      'inventory': [
        for (final item in snapshot.inventory)
          {'id': item.id, 'name': item.name, 'count': item.count},
      ],
      'quickCommands': [
        for (final command in snapshot.quickCommands)
          {
            'id': command.id,
            'label': command.label,
            'command': command.command,
            'group': command.group,
          },
      ],
      'chats': [
        for (final chat in snapshot.chats)
          {'channel': chat.channel, 'sender': chat.sender, 'text': chat.text},
      ],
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
    } on Object {
      _cloudflared = null;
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

  String _html(String token) {
    final escapedToken = const HtmlEscape().convert(token);
    return '''<!doctype html>
<meta charset="utf-8">
<title>旧梦远程终端</title>
<style>body{font-family:monospace;background:#111;color:#d7e5df;margin:0}main{padding:12px}pre{white-space:pre-wrap;min-height:70vh}form{display:flex;gap:8px}input{flex:1;background:#222;color:#fff;border:1px solid #555;padding:8px}button{padding:8px}</style>
<main><label>会话 <select id="session"></select></label><pre id="out">正在连接...</pre><form><input id="cmd" autocomplete="off" placeholder="输入命令"><button>执行</button></form></main>
<script>
const out=document.querySelector('#out'), input=document.querySelector('#cmd'), select=document.querySelector('#session'); let session='';
const ws=new WebSocket((location.protocol==='https:'?'wss://':'ws://')+location.host+'/ws?token=$escapedToken');
ws.onmessage=e=>{const m=JSON.parse(e.data); if(m.type==='sessions'){const current=session; select.replaceChildren(...(m.sessions||[]).map(item=>{const option=document.createElement('option');option.value=item.id;option.textContent=item.name+' · '+item.phase;return option;})); session=current && [...select.options].some(option=>option.value===current)?current:(select.value||'');} else if(m.type==='snapshot'){if(m.session===session) out.textContent=(m.lines||[]).join('\\n');} else if(m.type==='frame'){if(m.session===session) out.textContent+=(m.lines||[]).join('\\n')+'\\n';} else if(m.type==='error') out.textContent+='\\n'+m.message+'\\n';};
select.onchange=()=>{session=select.value;out.textContent='';ws.send(JSON.stringify({type:'snapshot',session}));};
document.querySelector('form').onsubmit=e=>{e.preventDefault();ws.send(JSON.stringify({type:'command',session,command:input.value}));input.value='';};
</script>''';
  }
}

MudRemoteAccessService createMudRemoteAccessService(
  MudSessionRegistry registry,
) => MudRemoteAccessServiceImpl(registry);
