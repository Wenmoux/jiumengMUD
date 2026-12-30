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
}

class MudRemoteAccessServiceImpl implements MudRemoteAccessService {
  MudRemoteAccessServiceImpl(this.registry);

  final MudSessionRegistry registry;
  final _random = Random.secure();
  final _clients = <String, _ConnectedClient>{};
  HttpServer? _server;
  Process? _cloudflared;
  final _cloudflaredOutput = <StreamSubscription<String>>[];
  MudRemoteAccessInfo? _info;
  var _clientSeq = 0;

  @override
  bool get isRunning => _server != null;

  @override
  MudRemoteAccessInfo? get info => _info;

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
    );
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
      request.response.write(
        jsonEncode({'ok': true, 'clients': _clients.length}),
      );
      await request.response.close();
      return;
    }
    if (request.uri.path == '/ws') {
      if (request.uri.queryParameters['token'] != current.token) {
        request.response.statusCode = HttpStatus.unauthorized;
        await request.response.close();
        return;
      }
      final remoteAddr =
          request.connectionInfo?.remoteAddress.address ?? '127.0.0.1';
      final socket = await WebSocketTransformer.upgrade(request);
      unawaited(_handleSocket(socket, remoteAddr));
      return;
    }
    request.response.headers.contentType = ContentType.html;
    request.response.write(_html(current.token));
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
        socket.add(jsonEncode(_frameJson(update.id, frame, engine)));
      } else if (update.phase != null || update.sessionChanged) {
        socket.add(jsonEncode(_sessionListJson()));
      }
    });
    socket.add(jsonEncode(_sessionListJson()));
    if (registry.ids.isNotEmpty) {
      final id = registry.ids.first;
      final session = registry[id];
      if (session != null) {
        client.selectedSessionId = id;
        socket.add(jsonEncode(_snapshotJson(id, session)));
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
            socket.add(jsonEncode(_snapshotJson(id, session)));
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
          await session.sendCommand(command);
        } catch (error) {
          socket.add(jsonEncode({'type': 'error', 'message': '$error'}));
        }
      }
    } finally {
      _clients.remove(clientId);
      await updates.cancel();
      await socket.close();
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
    var includeRoom = false;
    var includeAttributes = false;
    var includeInventory = false;
    var includeQuickCommands = false;
    var includeChats = false;
    for (final event in frame.events) {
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
        case MudEventKind.text ||
            MudEventKind.popup ||
            MudEventKind.prompt ||
            MudEventKind.telnet ||
            MudEventKind.unknown:
          break;
      }
    }
    if (includeRoom) payload['room'] = _roomJson(snapshot);
    if (includeAttributes) payload['attributes'] = snapshot.attributes;
    if (includeInventory) {
      payload['inventory'] = [
        for (final item in snapshot.inventory)
          {
            'id': item.id,
            'name': item.name,
            'count': item.count,
            'category': item.category,
          },
      ];
    }
    if (includeQuickCommands) {
      payload['quickCommands'] = _quickCommandsJson(snapshot, engine);
    }
    if (includeChats) {
      payload['chats'] = [
        for (final chat in snapshot.chats)
          {'channel': chat.channel, 'sender': chat.sender, 'text': chat.text},
      ];
    }
    return payload;
  }

  Map<String, Object?> _snapshotJson(String id, MudSessionEngine session) {
    final snapshot = session.snapshot;
    return {
      'type': 'snapshot',
      'session': id,
      'name': session.profile.name,
      'revision': snapshot.revision,
      'phase': session.phase.name,
      'lines': [
        for (final line in snapshot.terminalLines)
          {'text': line.text, 'raw': line.raw},
      ],
      'room': _roomJson(snapshot),
      'attributes': snapshot.attributes,
      'inventory': [
        for (final item in snapshot.inventory)
          {
            'id': item.id,
            'name': item.name,
            'count': item.count,
            'category': item.category,
          },
      ],
      'quickCommands': _quickCommandsJson(snapshot, session),
      'chats': [
        for (final chat in snapshot.chats)
          {'channel': chat.channel, 'sender': chat.sender, 'text': chat.text},
      ],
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
      <div class="card" style="flex:1"><div class="card-h"><span>人物属性</span><button id="scoreBtn" type="button">刷新</button></div><div class="stats-grid" id="stats"></div></div>
      <div class="card" style="flex:1"><div class="card-h"><span>背包物品</span><button id="invBtn" type="button">刷新</button></div><div class="scroll" id="inv">暂无背包数据</div></div>
    </aside>
    <section class="center">
      <div class="card room-bar" style="flex:none"><div class="card-h"><span id="roomName">等待场景</span><button id="lookBtn" type="button">观察</button></div><div style="padding:6px 9px;font-size:12px;color:var(--muted)" id="roomDesc">等待区服返回当前场景。</div></div>
      <div class="card" style="flex:1"><div class="card-h"><span>江湖见闻 / 原文终端</span><span id="followHint" style="font-size:11px;color:var(--muted)">正在接收消息</span></div><div class="scroll" id="out">正在连接远程会话...</div></div>
      <div class="quick" id="quick"></div>
      <form class="composer" id="cmdForm"><input id="cmd" autocomplete="off" placeholder="输入命令"><button type="submit">发送</button></form>
    </section>
    <aside class="right">
      <div class="card" style="flex:none"><div class="card-h"><span>移动地图</span></div><div class="compass" id="compass"></div></div>
      <div class="card" style="flex:1"><div class="card-h"><span>江湖传音</span></div><div class="scroll" id="chats">暂无聊天消息</div><form class="composer" id="chatForm"><input id="chatInput" autocomplete="off" placeholder="写下一句江湖传音"><button type="submit">传音</button></form></div>
    </aside>
  </div>
</div>
<script>
const app=document.getElementById('app'),out=document.getElementById('out'),cmd=document.getElementById('cmd'),sel=document.getElementById('session'),statusEl=document.getElementById('status'),statsEl=document.getElementById('stats'),invEl=document.getElementById('inv'),chatsEl=document.getElementById('chats'),quickEl=document.getElementById('quick'),compassEl=document.getElementById('compass'),roomNameEl=document.getElementById('roomName'),roomDescEl=document.getElementById('roomDesc'),modeBtn=document.getElementById('modeBtn'),themeSel=document.getElementById('themeSel');
let session='',chatTpl='say {text}',hist=[],hIdx=-1,workbench=false;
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
function renderState(m){
  if(m.chatTemplate) chatTpl=m.chatTemplate;
  if(m.room){
    roomNameEl.textContent=m.room.name||'等待场景';
    roomDescEl.textContent=m.room.description||'等待区服返回当前场景。';
    const ex=(m.room.exits||[]).map(e=>String(e).toLowerCase());
    const slots=[['西北',['nw','northwest']],['北',['n','north']],['东北',['ne','northeast']],['西',['w','west']],['CENTER',[]],['东',['e','east']],['西南',['sw','southwest']],['南',['s','south']],['东南',['se','southeast']]];
    compassEl.innerHTML='';
    slots.forEach(([lbl,keys])=>{
      const b=document.createElement('button');
      if(lbl==='CENTER'){b.className='center-cell';b.textContent=m.room.name||'当前';b.onclick=()=>send('look');}
      else{const hit=keys.find(k=>ex.includes(k));b.textContent=hit?lbl:'·';b.disabled=!hit;if(hit)b.onclick=()=>send(hit);}
      compassEl.appendChild(b);
    });
  }
  if(m.attributes){
    const ents=Object.entries(m.attributes);
    statsEl.innerHTML=ents.length?ents.slice(0,12).map(([k,v])=>'<div class="stat"><span>'+esc(k)+'</span><b>'+esc(v)+'</b></div>').join(''):'<div style="color:var(--muted);font-size:12px">等待数据</div>';
  }
  if(m.inventory){
    invEl.innerHTML=m.inventory.length?m.inventory.map(i=>'<div class="stat" style="margin-bottom:4px"><span>'+esc(i.name)+'</span><b>×'+esc(i.count)+'</b></div>').join(''):'暂无背包数据';
  }
  if(m.chats){
    chatsEl.innerHTML=m.chats.length?m.chats.slice(-80).map(c=>'<div class="chat-item"><span class="chat-ch">['+esc(c.channel)+']</span> '+(c.sender?'<span class="chat-s">'+esc(c.sender)+'：</span>':'')+esc(c.text)+'</div>').join(''):'暂无聊天消息';
    chatsEl.scrollTop=chatsEl.scrollHeight;
  }
  if(m.quickCommands){
    quickEl.innerHTML='';
    const seen=new Set();
    const list=m.quickCommands.length?m.quickCommands:[{label:'看',command:'look'},{label:'状态',command:'score'},{label:'背包',command:'inventory'}];
    list.forEach(q=>{if(seen.has(q.command))return;seen.add(q.command);const b=document.createElement('button');b.textContent=q.label;b.onclick=()=>send(q.command);quickEl.appendChild(b);});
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
    out.innerHTML=(m.lines||[]).map(l=>'<div>'+ansiHtml(l)+'</div>').join('');
    out.scrollTop=out.scrollHeight;
    renderState(m);
  }else if(m.type==='frame'&&m.session===session){
    if(m.lines&&m.lines.length){out.insertAdjacentHTML('beforeend',m.lines.map(l=>'<div>'+ansiHtml(l)+'</div>').join(''));out.scrollTop=out.scrollHeight;}
    renderState(m);
  }else if(m.type==='error'){
    out.insertAdjacentHTML('beforeend','<div style="color:#d86b60">'+esc(m.message)+'</div>');
  }
};
sel.onchange=()=>{session=sel.value;out.innerHTML='';ws.send(JSON.stringify({type:'snapshot',session}));};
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
  MudSessionRegistry registry,
) => MudRemoteAccessServiceImpl(registry);
