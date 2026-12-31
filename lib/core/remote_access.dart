// [INPUT]: 旧梦 ClientSessions、GameSession、房间状态和远程命令。
// [OUTPUT]: 随机本地端口的令牌保护网页端，共享桌面端会话。
// [POS]: 远程访问边界，不负责协议解析，不复制会话状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'client_sessions.dart';
import 'models.dart';
import 'session.dart';

class RemoteAccessService {
  RemoteAccessService(this.sessions) {
    sessions.addListener(_syncSessions);
    _syncSessions();
  }

  final ClientSessions sessions;
  HttpServer? _server;
  final _clients = <WebSocket>{};
  final _sessionListeners = <GameSession, void Function()>{};
  String? _token;
  bool _broadcastScheduled = false;

  bool get running => _server != null;
  int? get port => _server?.port;
  String? get token => _token;

  Uri? get url {
    final port = this.port;
    final token = _token;
    if (port == null || token == null) return null;
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: port,
      queryParameters: {'token': token},
    );
  }

  Future<void> start() async {
    if (running) return;
    final token = _newToken();
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
      shared: false,
    );
    _token = token;
    _server = server;
    server.listen(_handleRequest, onError: (_) {});
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _token = null;
    for (final client in _clients.toList()) {
      await client.close(WebSocketStatus.goingAway, 'remote service stopped');
    }
    _clients.clear();
    await server?.close(force: true);
  }

  Future<void> dispose() async {
    sessions.removeListener(_syncSessions);
    for (final entry in _sessionListeners.entries) {
      entry.key.removeListener(entry.value);
    }
    _sessionListeners.clear();
    await stop();
  }

  void _syncSessions() {
    final current = sessions.all.toSet();
    for (final session in _sessionListeners.keys.toList()) {
      if (current.contains(session)) continue;
      final listener = _sessionListeners.remove(session);
      if (listener != null) session.removeListener(listener);
    }
    for (final session in sessions.all) {
      if (_sessionListeners.containsKey(session)) continue;
      void changed() => _scheduleBroadcast();
      _sessionListeners[session] = changed;
      session.addListener(changed);
    }
  }

  void _scheduleBroadcast() {
    if (_clients.isEmpty || _broadcastScheduled) return;
    _broadcastScheduled = true;
    scheduleMicrotask(() {
      _broadcastScheduled = false;
      if (_clients.isNotEmpty) _broadcast();
    });
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final supplied = request.uri.queryParameters['token'];
    if (supplied != _token) {
      request.response
        ..statusCode = HttpStatus.unauthorized
        ..headers.contentType = ContentType.text
        ..write('unauthorized');
      await request.response.close();
      return;
    }
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      final socket = await WebSocketTransformer.upgrade(request);
      _attach(socket);
      return;
    }
    final path = request.uri.path.isEmpty ? '/' : request.uri.path;
    if (path == '/' || path == '/index.html') {
      request.response
        ..headers.contentType = ContentType.html
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..write(_page());
    } else if (path == '/health') {
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': true, 'port': port}));
    } else if (path == '/snapshot') {
      request.response
        ..headers.contentType = ContentType.json
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..write(jsonEncode(_snapshotBundle()));
    } else {
      request.response.statusCode = HttpStatus.notFound;
    }
    await request.response.close();
  }

  void _attach(WebSocket socket) {
    _clients.add(socket);
    var selected = 0;
    socket.add(jsonEncode({'type': 'snapshot', ..._snapshotBundle()}));
    socket.listen(
      (message) async {
        if (message is! String) return;
        try {
          final raw = jsonDecode(message);
          if (raw is! Map) return;
          final type = raw['type'];
          if (type == 'select') {
            selected =
                _int(raw['session'])?.clamp(0, sessions.all.length - 1) ?? 0;
            socket.add(
              jsonEncode({'type': 'snapshot', ..._snapshot(selected)}),
            );
          } else if (type == 'command' && raw['command'] is String) {
            final index = _int(raw['session']) ?? selected;
            if (index < 0 || index >= sessions.all.length) return;
            selected = index;
            sessions.all[index].sendTyped(raw['command'] as String);
          }
        } on Object {
          socket.add(
            jsonEncode({'type': 'error', 'message': 'invalid request'}),
          );
        }
      },
      onDone: () => _clients.remove(socket),
      onError: (_) => _clients.remove(socket),
      cancelOnError: true,
    );
  }

  void _broadcast() {
    if (_clients.isEmpty) return;
    final payload = jsonEncode({'type': 'snapshot', ..._snapshotBundle()});
    for (final client in _clients.toList()) {
      try {
        client.add(payload);
      } on Object {
        _clients.remove(client);
      }
    }
  }

  Map<String, Object?> _snapshotBundle() => {
    'sessions': [
      for (final (index, session) in sessions.all.indexed)
        _snapshot(index, session),
    ],
  };

  Map<String, Object?> _snapshot(int index, [GameSession? source]) {
    final session =
        source ?? (index < sessions.all.length ? sessions.all[index] : null);
    if (session == null) return {'index': index};
    final gps = session.activeGps;
    final gpsCurrentId = gps?.currentId;
    final gpsRoom = gps == null || gpsCurrentId == null
        ? null
        : gps.atlas.rooms[gpsCurrentId];
    final people = [
      for (final action in session.objects)
        if (session.vitalsFor(action.key) != null)
          {'key': action.key, 'label': visibleText(action.label)},
    ];
    final items = [
      for (final action in session.objects)
        if (session.vitalsFor(action.key) == null)
          {'key': action.key, 'label': visibleText(action.label)},
    ];
    final nearby = gps == null || gpsCurrentId == null
        ? const <Map<String, Object?>>[]
        : [
            for (final edge in gps.atlas.edges.values)
              if (edge.from == gpsCurrentId || edge.to == gpsCurrentId)
                if (gps.atlas.rooms[
                        edge.from == gpsCurrentId ? edge.to : edge.from,
                      ]
                    case final room?)
                  {
                    'command': edge.command,
                    'name': room.name,
                    'x': room.x,
                    'y': room.y,
                  },
          ];
    return {
      'index': index,
      'phase': session.phase.name,
      'account': session.connectionAccount,
      'host': session.connectionAddress,
      'port': session.connectionPort,
      'mode': session.connectionMode.name,
      'room': visibleText(session.room),
      'description': visibleText(session.description),
      'canSend': session.canSend,
      'status': [
        for (final value in session.primaryPlayerStatus)
          {'name': visibleText(value.name), 'value': visibleText(value.value)},
      ],
      'exits': [
        for (final action in session.exits)
          {
            'key': action.key,
            'label': visibleText(action.label),
            'command': action.command,
          },
      ],
      'objects': [
        for (final action in session.objects)
          {
            'key': action.key,
            'label': visibleText(action.label),
            'command': action.command,
          },
      ],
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
        for (final event in session.panelOutput)
          for (final item in event.inventory ?? const <InventoryItem>[])
            {
              'name': visibleText(item.name),
              'count': item.count,
              'description': visibleText(item.description),
            },
      ],
      'chats': [
        for (final item in session.chat.reversed.take(100).toList().reversed)
          {'text': visibleText(item.text), 'category': item.category.name},
      ],
      'log': [
        for (final event in session.log.reversed.take(200).toList().reversed)
          {'kind': event.kind.name, 'text': event.text},
      ],
      'panel': session.panel == null
          ? null
          : {
              'kind': session.panel!.kind.name,
              'text': session.panel!.text,
              'actions': [
                for (final action in session.panel!.actions)
                  {
                    'label': visibleText(action.label),
                    'command': action.command,
                  },
              ],
            },
    };
  }

  String _page() => r'''<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>旧梦远程网页端</title>
<style>
body{margin:0;background:#11181b;color:#e7e3d6;font:14px system-ui,"Microsoft YaHei",sans-serif}
header{padding:10px 14px;border-bottom:1px solid #35454a;display:flex;gap:10px;align-items:center}
main{display:grid;grid-template-columns:minmax(0,1fr) 340px;height:calc(100vh - 55px)}
section{padding:10px;overflow:auto}.terminal{white-space:pre-wrap;font-family:Consolas,"Courier New",monospace;line-height:1.45}
.card{border:1px solid #35454a;border-radius:6px;padding:9px;margin-bottom:8px}.muted{color:#92a19d}
.mini-map{display:grid;grid-template-columns:repeat(3,1fr);gap:4px;margin-top:7px}.mini-map span{border:1px solid #536d6a;border-radius:4px;padding:5px;text-align:center;font-size:12px}
input,button,select{background:#1f2b30;color:#e7e3d6;border:1px solid #536d6a;border-radius:4px;padding:7px}input{width:calc(100% - 80px)}
</style>
<header><strong>旧梦远程网页端</strong><select id="sessions"></select><span id="state" class="muted">连接中</span></header>
<main><section><div id="room" class="card"></div><div id="out" class="terminal"></div><div><input id="cmd" autocomplete="off" placeholder="输入命令"><button id="send">发送</button></div></section><section><div id="map" class="card"></div><div id="status" class="card"></div><div id="people" class="card"></div><div id="items" class="card"></div><div id="inventory" class="card">背包状态由工作台同步</div><div id="chat" class="card"></div></section></main>
<script>
const q=new URLSearchParams(location.search), token=q.get('token'), ws=new WebSocket((location.protocol==='https:'?'wss':'ws')+'://'+location.host+'/?token='+encodeURIComponent(token));
const $=id=>document.getElementById(id), sessions=$('sessions'); let current=0;
function esc(x){return String(x??'').replace(/[&<>"']/g,m=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]))}
function render(bundle){const list=bundle.sessions||[]; sessions.innerHTML=list.map((s,i)=>'<option value="'+i+'">'+esc(s.account||('会话 '+(i+1)))+'</option>').join(''); sessions.value=current; const s=list[current]||{}; $('state').textContent=s.phase||'空闲'; $('room').innerHTML='<b>'+esc(s.room||'未定位')+'</b><br><span class="muted">'+esc(s.description||'')+'</span><br>'+esc((s.exits||[]).map(x=>x.label).join('  ')); const m=s.map||{}; $('map').innerHTML='<b>小地图</b><br><span class="muted">'+esc(m.area||'')+'</span><div class="mini-map">'+(m.nearby||[]).map(x=>'<span>'+esc(x.command)+'<br>'+esc(x.name)+'</span>').join('')+'</div><span class="muted">'+esc(m.status||'')+'</span>'; $('status').innerHTML='<b>属性</b><br>'+(s.status||[]).map(x=>esc(x.name)+' '+esc(x.value)).join('<br>'); $('people').innerHTML='<b>此地人物</b><br>'+(s.people||[]).map(x=>esc(x.label)).join('<br>')||'<b>此地人物</b><br>暂无数据'; $('items').innerHTML='<b>此地物件</b><br>'+(s.items||[]).map(x=>esc(x.label)).join('<br>')||'<b>此地物件</b><br>暂无数据'; $('inventory').innerHTML='<b>背包</b><br>'+(s.inventory||[]).map(x=>esc(x.name)+(x.count==null?'':' ×'+esc(x.count))).join('<br>')||'<b>背包</b><br>暂无数据'; $('chat').innerHTML='<b>聊天</b><br>'+(s.chats||[]).slice(-30).map(x=>esc(x.text)).join('<br>'); $('out').textContent=(s.log||[]).map(x=>x.text).join('\n')+'\n'; $('out').scrollTop=$('out').scrollHeight}
ws.onopen=()=>{$('state').textContent='已连接';ws.send(JSON.stringify({type:'select',session:current}))}; ws.onclose=()=>{$('state').textContent='已断开'}; ws.onmessage=e=>{try{const m=JSON.parse(e.data);if(m.type==='snapshot')render(m)}catch(_){}};
sessions.onchange=()=>{current=Number(sessions.value)||0;ws.send(JSON.stringify({type:'select',session:current}))}; function send(){const v=$('cmd').value.trim();if(!v)return;ws.send(JSON.stringify({type:'command',session:current,command:v}));$('cmd').value=''} $('send').onclick=send;$('cmd').onkeydown=e=>{if(e.key==='Enter')send()};
</script></html>''';

  String _newToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  int? _int(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value');
}
