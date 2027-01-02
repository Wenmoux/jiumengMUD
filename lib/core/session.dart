// [INPUT]: 账号服务、协议传输、角色档案、端点频道、插件库和环形日志。
// [OUTPUT]: 入境、场景变更、分类传音、终端与插件日志、目录代次和整批发令。
// [POS]: 按身份隔离触发监听；主动离开撤销待启程机器人，重连保留同角色等待。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart' show QueueList;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'account_service.dart';
import 'ansi_commands.dart';
import 'automation.dart';
import 'automation_aliases.dart';
import 'automation_models.dart';
import 'automation_replay.dart';
import 'gps_atlas.dart';
import 'gps_controller.dart';
import 'lua_plugins.dart';
import 'debug_trace.dart';
import 'models.dart';
import 'protocol/game_protocol.dart';
import 'protocol/zj_terminal.dart';
import 'protocol/ansi_profile.dart';
import 'protocol/evennia_wire.dart';
import 'protocol/evennia_projection.dart';
import 'protocol/evennia_panels.dart';
import 'ansi_adapter_rules.dart';
import 'protocol/ansi_protocol.dart';
import 'protocol/ansi_rendition.dart';
import 'protocol/ansi_rule_parser.dart';
import 'protocol/ansi_items.dart';
import 'protocol/ansi_room.dart';
import 'protocol/ansi_status.dart';
import 'protocol/ansi_chat.dart';
import 'protocol/ansi_environment.dart';
import 'protocol/ansi_panels.dart';
import 'protocol/ansi_actor.dart';
import 'protocol/ansi_amp_inventory.dart';
import 'protocol/ansi_commerce.dart';
import 'protocol/ansi_skills.dart';
import 'protocol/gmcp_protocol.dart';
import 'protocol/gmcp_projection.dart';
import '../preferences/automation_storage.dart';
import '../preferences/map_storage.dart';
import '../preferences/preferences.dart';
part 'session_panels.dart';
part 'session_gps.dart';
part 'session_catalog.dart';
part 'session_connection.dart';
part 'session_evennia.dart';
part 'session_evennia_events.dart';
part 'session_telnet.dart';
part 'session_gmcp.dart';
part 'session_ansi.dart';
part 'session_ansi_movement.dart';
part 'session_ansi_state.dart';
part 'session_ansi_recovery.dart';
part 'session_ansi_panels.dart';
part 'session_ansi_overview.dart';
part 'session_ansi_query.dart';
part 'session_ansi_inventory.dart';
part 'session_ansi_actor.dart';
part 'session_ansi_repeat.dart';
part 'session_ansi_skills.dart';
part 'session_demo.dart';
part 'session_automation.dart';
part 'session_ansi_rules.dart';

enum SessionPhase { idle, connecting, signingIn, playing, closed, demo }

typedef Endpoint = ({String address, int port});
typedef Login = ({String account, String password, String verification});

// 每次淘汰一行时原点递增，阅读页按逻辑行号跟随同一事件。
class SessionLog extends QueueList<GameEvent> {
  int _start = 0;
  int get firstLine => _start;

  void append(GameEvent event) {
    addLast(event);
    if (length > 900) {
      removeFirst();
      _start++;
    }
  }

  @override
  void clear() {
    _start += length;
    super.clear();
  }
}

enum _SessionChange { messages, workspace }

class GameSession extends _SessionPanelStore {
  GameSession({
    GameProtocol? protocol,
    AccountService? accountService,
    this.webSocketDial,
    this.accountInUse,
  }) : protocol = protocol ?? ZjProtocol(),
       accountService = accountService ?? AccountService() {
    _ansiRefresh.actorActions = (target, vendor) =>
        ansiActorActions(target, vendor: vendor);
    _ansiRefresh.classifyCommand = ansiPanelType;
    _ansiRefresh.catalogKeyForCommand = ansiCatalogKey;
    _ansiRefresh.targetOfCommand = ansiActorTarget;
    _ansiRefresh.inventoryCommand = ansiInventoryCommand;
  }

  final GameProtocol protocol;
  final AccountService accountService;
  final Future<WebSocket> Function(String url, Map<String, String> headers)?
  webSocketDial;
  _EvenniaState? _evennia;
  bool get usesStructuredTransport {
    if (!isAnsi) return false;
    final uri = Uri.tryParse(connectionAddress.trim());
    return {'ws', 'wss'}.contains(uri?.scheme) ||
        _effectiveAnsiAdapter?.connection?.protocol == 'evennia';
  }

  final bool Function(String identity)? accountInUse;
  String? get connectionIdentity => _connection?.identity;
  String get connectionAccount => _connection?.login.account ?? account;
  String get connectionAddress => _connection?.endpoint.address ?? '';
  int get connectionPort => _connection?.endpoint.port ?? 0;
  GameEvent? get pendingLogLine => _ansiTail;
  bool get maintainsConnection =>
      _connection != null &&
      (phase == SessionPhase.connecting ||
          phase == SessionPhase.signingIn ||
          phase == SessionPhase.playing ||
          reconnectPending);

  late final catalogLedger = CatalogLedger(
    identityOf: (query) => isAnsi ? ansiCatalogKey(query) : query,
  );
  SessionAutomation? _automation;
  GpsController? _gps;
  LuaPluginHost? _luaPluginHost;
  _SessionLuaLibrary? _luaLibrary;
  final _luaPluginFiles = StreamController<LuaPluginBundle>.broadcast();
  Stream<LuaPluginBundle> get luaPluginFileChanges => _luaPluginFiles.stream;
  LuaPluginHost get luaPlugins => _luaPluginHost ??= LuaPluginHost(
    // Lua 的 Run/Send 属于自动化发令。它必须进入共享限速队列的原始
    // 发送通道，不能走手动 ANSI 菜单，否则 ask/give 等命令会打开面板。
    dispatch: sendLuaPluginCommand,
    navigateTo: _navigatePluginGps,
    stopNavigation: () => activeGps?.stop(),
    sessionData: _luaSessionData,
    gpsAtlas: () => gps.atlas,
    gpsRevision: () => gps.atlasRevision,
    roomData: _luaRoomData,
    writeRoomData: _writeLuaRoomData,
    filesChanged: (bundle) {
      _luaLibrary?.filesChanged(bundle);
      if (!_luaPluginFiles.isClosed) _luaPluginFiles.add(bundle);
    },
    variablesChanged: (id, variables) {
      _luaLibrary?.variablesChanged(id, variables);
    },
    onLog: (plugin, message) {
      final line = '[$plugin] $message';
      _append(_luaLog, visibleText(line), 200);
      _appendLog(GameEvent(EventKind.text, '\x1b[33m$line\x1b[0m'));
      _schedulePluginLogUpdate();
    },
    notice: (message) {
      notice = message;
      _schedulePluginLogUpdate();
    },
  );

  Future<bool> installLuaPlugin(
    LuaPluginBundle bundle, {
    bool enabled = false,
  }) async {
    try {
      luaPlugins.install(bundle);
      if (enabled) await luaPlugins.setEnabled(bundle.id, true);
      return true;
    } on Object catch (error) {
      notice = 'Lua插件安装失败：$error';
      _notify();
      return false;
    }
  }

  Future<bool> setLuaPluginEnabled(String id, bool enabled) async {
    try {
      await luaPlugins.setEnabled(id, enabled);
      return true;
    } on Object catch (error) {
      notice = 'Lua插件状态切换失败：$error';
      _notify();
      return false;
    }
  }

  Future<void> removeLuaPlugin(String id) async {
    _luaPluginHost?.remove(id);
  }

  List<LuaPluginParameter> luaPluginParameters(String id) =>
      luaPlugins.parameters(id);

  LuaPluginBundle updateLuaPluginParameters(
    String id,
    Map<String, String> values,
  ) => luaPlugins.updateParameters(id, values);

  bool get hasEnabledLuaPlugin => _luaPluginHost?.hasEnabled == true;
  bool get _waitingForLuaEntry =>
      _luaLibrary?.activation != null &&
      (!canSend || isAnsi && !_ansiRefresh.entered);

  final _luaLog = <String>[];
  final _pluginLogRevision = ValueNotifier<int>(0);
  late final Listenable logChanges = Listenable.merge([
    this,
    _pluginLogRevision,
  ]);
  Timer? _pluginLogUpdate;

  void _schedulePluginLogUpdate() {
    if (_disposed) return;
    _pluginLogUpdate ??= Timer(const Duration(milliseconds: 16), () {
      _pluginLogUpdate = null;
      if (!_disposed) _pluginLogRevision.value++;
    });
  }

  bool get hasLuaLog => _luaLog.isNotEmpty;
  List<String> get luaPluginLogLines => List.unmodifiable(_luaLog);

  void receiveLuaPluginLine(String raw, {String? visible}) {
    final host = _luaPluginHost;
    if (host != null && host.hasEnabled && !_waitingForLuaEntry) {
      unawaited(host.onReceive(raw, visible: visible));
    }
  }

  Map<String, Object?> _pluginGpsSnapshot() {
    final map = activeGps;
    return {
      'roomId': map?.currentId,
      'worldKey': map?.atlas.worldKey,
      'navigating': map?.navigating ?? false,
      'ready': map?.ready ?? false,
    };
  }

  Future<bool> _navigatePluginGps(String target, [Object? owner]) async {
    try {
      final atlas = gps.atlas;
      final direct = atlas.rooms[target];
      final matches = direct == null
          ? atlas.rooms.values
                .where(
                  (room) => room.name == target && room.status != 'map-only',
                )
                .toList()
          : [direct];
      if (matches.length != 1) {
        notice = matches.isEmpty
            ? 'GPS地图没有地点“$target”'
            : 'GPS地点“$target”重名，请插件传入地点编号';
        _notify();
        return false;
      }
      gps.navigate(matches.single.id, explore: true, owner: owner);
      return true;
    } on FormatException catch (error) {
      notice = error.message;
      _notify();
      return false;
    }
  }

  Map<String, Object?> _luaSessionData() {
    final map = activeGps;
    final attributes = {
      for (final field in statusValues) field.name: visibleText(field.value),
    };
    Map<String, String> action(GameAction item) => {
      'id': item.key,
      'name': visibleText(item.label),
      'command': item.command,
    };
    return {
      'session': {
        'phase': phase.name,
        'protocol': protocolId,
        'connected': canSend,
        'canSend': canSend && !ansiLoginPending,
        'reconnecting': reconnectPending,
      },
      'room': {
        'id': map?.currentId,
        'name': visibleText(room),
        'description': visibleText(description),
        'area': map?.liveArea ?? _ansiRoom.area,
        'exits': exits.map(action).toList(),
        'people': objects.where(isRoomPerson).map(action).toList(),
        'items': objects
            .where((item) => !isRoomPerson(item))
            .map(action)
            .toList(),
      },
      'person': {
        'name': attributes['姓名'] ?? attributes['名字'] ?? attributes['角色名'],
        'attributes': attributes,
      },
      'attributes': attributes,
      'inventory': [
        for (final item in inventoryItems)
          {
            'name': visibleText(item.name),
            'id': item.id,
            'count': item.count,
            'category': item.category,
            'description': visibleText(item.description),
          },
      ],
      'gps': _pluginGpsSnapshot(),
    };
  }

  Map<String, String> _luaRoomData() {
    final data = <String, String>{};
    for (final room in gps.atlas.rooms.values) {
      for (final entry in room.extensions.entries) {
        data[jsonEncode([room.id, entry.key])] = entry.value is String
            ? entry.value as String
            : jsonEncode(entry.value);
      }
    }
    return data;
  }

  void _writeLuaRoomData(String roomId, String key, String value) {
    try {
      gps.setRoomExtension(roomId, key, value);
    } on FormatException catch (error) {
      notice = error.message;
      _notify();
    }
  }

  bool _gpsWriting = false;
  bool _gpsExits = false, _gpsDescription = false;
  final _automationScopes = <String?, SessionAutomation>{};
  List<AutomationAlias> _aliases = const [];
  int _aliasGeneration = 0;
  int _typedGeneration = 0;
  String? _aliasesScope;
  late final automationReplayRecorder = AutomationReplayRecorder(
    redact: redactAutomationText,
  );
  SessionPhase phase = SessionPhase.idle;
  String notice = '';
  String room = '';
  @override
  int roomRevision = 0;
  int combatRevision = 0;
  String description = '';
  String roomNotice = '';
  ZjStatus _status = ZjStatus('');
  String get status => _status.source;
  set status(String raw) {
    if (raw != _status.source) _status = ZjStatus(raw);
  }

  List<CharacterValue> get statusValues =>
      _evennia?.statusValues ?? (isAnsi ? _ansiStatusValues : _status.values);
  List<CharacterValue> get primaryPlayerStatus =>
      _evennia?.primaryPlayerStatus ??
      (isAnsi ? _ansiPrimaryStatusValues : _status.primary);
  List<GameAction> exits = [];
  List<GameAction> objects = [];
  final _objectVitals = <String, ObjectVitals>{};
  ObjectVitals? vitalsFor(String id) => _objectVitals[id];
  List<GameAction> shortcuts = [];
  String? shortcutMenu;
  List<GameAction> titleActions = [];
  final commandHistory = <String>[];
  final log = SessionLog();
  final terminalLog = SessionLog();

  void _appendLog(GameEvent event) {
    log.append(event);
    terminalLog.append(event);
  }

  final chat = <ChatMessage>[];
  Map<String, ChatCategory?> _zjChannels = const {};
  String get endpointScope =>
      _connection?.endpointScope ?? jsonEncode([protocolId, '', 0]);
  String get channelScope => _connection?.channelScope ?? endpointScope;
  Map<String, ChatCategory?> get channelOverrides =>
      isAnsi ? ansiChannelOverrides : _zjChannels;
  Future<void> setChannelOverrides(Map<String, ChatCategory?> channels) async {
    if (isAnsi) return setAnsiChannels(channels);
    final scope = channelScope;
    final generation = _generation;
    final frozen = Map<String, ChatCategory?>.unmodifiable(channels);
    await ClientPreferences.instance.saveAnsiChannels(scope, frozen);
    if (_disposed || generation != _generation || scope != channelScope) {
      return;
    }
    _zjChannels = frozen;
    _notify();
  }

  List<Realm> realms = const [];
  Realm? realm;
  GameConnectionMode get connectionMode =>
      _connection?.mode ?? GameConnectionMode.zj;
  bool get isAnsi => connectionMode == GameConnectionMode.ansi;
  AnsiProfile get ansiProfile => _connection?.profile ?? AnsiProfile.generic;
  bool ansiCapability(String name) =>
      isAnsi && (_effectiveAnsiAdapter?.hasCapability(name) ?? false);

  String? ansiCommand(String name) =>
      isAnsi ? _effectiveAnsiAdapter?.commandFor(name) : null;
  bool _receivingAnsi = false;
  _SessionChange? _pendingAnsiChange;
  final _workspaceRevision = ValueNotifier<int>(0);
  Listenable get workspaceChanges => _workspaceRevision;

  @override
  void notifyListeners() {
    super.notifyListeners();
    if (!_disposed) _workspaceRevision.value++;
  }

  // 会话订阅者始终收到消息。纯正文只需更新见闻或终端。
  void _notify([_SessionChange change = _SessionChange.workspace]) {
    if (_receivingAnsi) {
      if (_pendingAnsiChange != _SessionChange.workspace) {
        _pendingAnsiChange = change;
      }
    } else if (change == _SessionChange.messages) {
      super.notifyListeners();
    } else {
      notifyListeners();
    }
  }

  String account = '';
  String password = '';
  int realmPage = 1;
  bool rememberPassword = false;
  bool commandEcho = false;
  final debugTrace = DebugTraceBuffer();

  bool get debugTraceEnabled => debugTrace.enabled;

  void setDebugTrace(bool enabled) {
    if (debugTrace.enabled == enabled) return;
    debugTrace.enabled = enabled;
    notifyListeners();
  }

  String exportDebugTrace() => debugTrace.exportText();

  /// 清除当前会话的诊断环形缓冲区，不影响游戏消息、触发器或自动任务日志。
  void clearDebugTrace() {
    if (debugTrace.length == 0) return;
    debugTrace.clear();
    notifyListeners();
  }

  void setCommandEcho(bool enabled) {
    if (commandEcho == enabled) return;
    commandEcho = enabled;
    notifyListeners();
  }

  bool credentialsLoaded = false;
  bool needsCharacterName = false;
  Future<void> loadCredentials() async {
    if (credentialsLoaded) return;
    try {
      final saved = await ClientPreferences.instance.loadAccountLogin();
      account = saved.account;
      rememberPassword = saved.remember;
      password = saved.password;
    } catch (_) {
      rememberPassword = false;
    }
    credentialsLoaded = true;
    if (!_disposed) notifyListeners();
  }

  Socket? _tcp;
  WebSocket? _ws;
  StreamSubscription<String>? _incoming;
  StreamSubscription<_TelnetEvent>? _ansiIncoming;
  AnsiByteDecoder? _ansiDecoder;
  AnsiTerminalBuffer? _ansiTerminal;
  AnsiEncoding? _ansiEncoding;
  GameEvent? _ansiTail;
  final _ansiRoom = AnsiRoomObserver();
  final _ansiRefresh = _AnsiRefresh();
  final _gmcpState = _GmcpSessionState();
  final _ansiLogin = _AnsiLoginState();
  GmcpProjection? _gmcpProjection;
  final ansiDirections = <String, String>{};
  int ansiColumns = 0;
  int terminalRevision = 0;
  String ansiLineEnding = '\r\n';
  Timer? _signInTimeout;
  Timer? _reconnectTimer;
  Duration connectTimeout = const Duration(seconds: 10);
  _Connection? _connection;
  DateTime? _lastEnteredAt;
  int _reconnectAttempts = 0;
  static const _maxReconnectAttempts = 6;
  bool _autoReconnect = false;
  bool get autoReconnect => _autoReconnect;
  bool _enteredConnection = false;
  bool _currentConnectionEntered = false;
  bool get reconnectPending => _reconnectTimer != null;
  bool get canReconnect =>
      _enteredConnection && _connection != null && phase == SessionPhase.closed;
  int _generation = 0;
  int _accountRequest = 0;
  bool _challengeVerified = false;
  bool _disposed = false;
  @override
  bool get _alive => !_disposed;

  @override
  bool get canSend =>
      phase == SessionPhase.playing || phase == SessionPhase.demo;

  String get automationReadyReason {
    if (phase != SessionPhase.playing && phase != SessionPhase.demo) {
      return '会话状态：${phase.name}';
    }
    if (ansiLoginPending) return '正在等待登录输入';
    if (isAnsi && !_ansiRefresh.entered && room.isEmpty) return '尚未完成入境回执';
    if (panel?.panelPart == PanelPart.inputTemplate) return '当前弹窗等待输入';
    if (panel?.confirmation != null) return '当前弹窗等待确认';
    return '可发送';
  }

  @override
  void onPanelClosed() => _closeAnsiPanelQuery();

  @override
  String? get cancelPanelCommand => _ansiPanelCancelCommand;

  void setConnectTimeout(Duration value) {
    connectTimeout = Duration(seconds: value.inSeconds.clamp(5, 60));
  }

  Future<void> loginAccount(
    String account,
    String password, {
    required bool remember,
  }) async {
    disconnect();
    final request = _accountRequest;
    _clear();
    realms = const [];
    realm = null;
    final id = account.trim();
    phase = SessionPhase.connecting;
    notice = '正在验证账号…';
    notifyListeners();
    try {
      final result = await accountService.login(id, password);
      if (request != _accountRequest) return;
      try {
        await ClientPreferences.instance.saveAccountLogin(
          id,
          password,
          remember: remember,
          current: () => request == _accountRequest,
        );
      } catch (_) {
        // 安全存储不可用时只保留本次会话凭据。
      }
      if (request != _accountRequest) return;
      this.account = id;
      this.password = password;
      rememberPassword = remember;
      realms = result;
      realmPage = 1;
      phase = SessionPhase.idle;
      notice = '';
    } on AccountException catch (error) {
      if (request != _accountRequest) return;
      phase = SessionPhase.idle;
      notice = error.message;
    } catch (_) {
      if (request != _accountRequest) return;
      phase = SessionPhase.idle;
      notice = '账号服务连接失败，请检查网络';
    }
    notifyListeners();
  }

  void returnToAccountLogin() {
    realms = const [];
    realm = null;
    notice = '';
    disconnect();
  }

  Future<void> changeRealmPage(int page) async {
    if (page < 1 || account.isEmpty || password.isEmpty) return;
    final request = ++_accountRequest;
    final previousPhase = phase;
    phase = SessionPhase.connecting;
    notice = '正在读取第 $page 页区服…';
    notifyListeners();
    try {
      final result = await accountService.getRealmPage(account, password, page);
      if (request != _accountRequest) return;
      realms = result;
      realmPage = page;
      notice = '';
    } on AccountException catch (error) {
      if (request != _accountRequest) return;
      notice = error.message;
    } catch (_) {
      if (request != _accountRequest) return;
      notice = '区服名录连接失败';
    }
    if (request != _accountRequest) return;
    phase = previousPhase == SessionPhase.playing
        ? previousPhase
        : SessionPhase.idle;
    notifyListeners();
  }

  Future<void> connectRealm(Realm selected) async {
    disconnect();
    realm = selected;
    await _connect(
      _Connection(
        protocolId: protocol.id,
        endpoint: (address: selected.host, port: selected.port),
        login: (account: account, password: password, verification: ''),
        realm: selected,
        mode: GameConnectionMode.zj,
        encoding: AnsiEncoding.utf8,
        profile: AnsiProfile.generic,
        autoLogin: true,
      ),
    );
  }

  Future<void> connect(Endpoint endpoint, Login login) async {
    await connectWithMode(endpoint, login);
  }

  Future<void> connectWithMode(
    Endpoint endpoint,
    Login login, {
    GameConnectionMode mode = GameConnectionMode.zj,
    AnsiEncoding encoding = AnsiEncoding.utf8,
    AnsiProfile profile = AnsiProfile.generic,
    bool autoLogin = true,
    String lineEnding = '\r\n',
  }) async {
    disconnect();
    realm = null;
    ansiLineEnding = {'\r\n', '\n', '\r'}.contains(lineEnding)
        ? lineEnding
        : '\r\n';
    await _connect(
      _Connection(
        protocolId: protocol.id,
        endpoint: endpoint,
        login: login,
        realm: null,
        mode: mode,
        encoding: encoding,
        profile: profile,
        autoLogin: autoLogin,
      ),
    );
  }

  void setAutoReconnect(bool value) {
    if (_autoReconnect == value) return;
    _autoReconnect = value;
    if (!value && _reconnectTimer != null) {
      _reconnectTimer!.cancel();
      _reconnectTimer = null;
      notice = '与区服断开连接';
      notifyListeners();
    }
  }

  Future<void> reconnect() async {
    final connection = _connection;
    if (!canReconnect || connection == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    debugTrace.record(
      direction: 'state',
      protocol: protocolId,
      text: '自动重连第 ${_reconnectAttempts + 1} 次',
    );
    await _connect(connection, restoring: true);
  }

  bool submitCharacterName(String name, {required bool female}) {
    final nick = name.trim();
    if (!needsCharacterName ||
        nick.isEmpty ||
        RegExp(r'[║\r\n\x00]').hasMatch(nick)) {
      return false;
    }
    if (!_write('${female ? '女性' : '男性'}║║$nick')) return false;
    needsCharacterName = false;
    _startSignInTimeout();
    notifyListeners();
    return true;
  }

  @override
  bool send(String command, {bool echo = true, bool manual = true}) {
    if (manual) cancelTypedCommands();
    if (!canSend || !_validLine(command)) return false;
    if (isAnsi) return _sendAnsi(command, echo: echo, manual: manual);
    _rememberCommand(command);
    final replacesShortcuts = _replacesServerMenu(command);
    final refreshTaolu =
        _taoluEdit.hasMatch(command) && !command.endsWith(' 自定义');
    if (phase == SessionPhase.demo) {
      if (replacesShortcuts) _beginShortcutMenu(command);
      if (commandEcho && echo) _apply(GameEvent(EventKind.text, '› $command'));
      final preview = switch (command) {
        'look boatman' => const [
          '\x1b007渡船艄公：\$br#老艄公放下竹篙，抬眼打量着你。',
          '\x1b008\$1,3,9,30#渡船:ask boatman about 渡船',
          '\x1b009\$2,3,9,30#技能:skills boatman',
        ],
        'skills boatman' => const [
          '\x1b007渡船艄公所学武功：',
          '\x1b009\$2,3,9,30#基本内功[120/0%]|评价：略知一二:\x1b020查看基本内功|chaski force\$z2#向艄公请教基本内功|learn boatman force',
        ],
        'maphere -m' => const [
          '\x1b011渡口一带实时地图显示：\$br#　青石小径──官道\$br#　　　│\$br#　　听雨亭──临江码头\$br#　　　│\$br#　　南岸渡口──松林',
        ],
        _ => _demoShortcuts(command),
      };
      for (final line in preview) {
        for (final event in protocol.decode(line)) {
          _apply(event);
        }
      }
      _notify(
        preview.isEmpty && !replacesShortcuts
            ? _SessionChange.messages
            : _SessionChange.workspace,
      );
      if (refreshTaolu) send('taolu');
      return true;
    }
    if (!_write(command)) return false;
    if (commandEcho && echo) _apply(GameEvent(EventKind.text, '› $command'));
    if (replacesShortcuts) _beginShortcutMenu(command);
    // 套路写入只回文字；重查原生摘要，显示服端保存的数据。
    if (refreshTaolu) _write('taolu');
    if (replacesShortcuts || commandEcho && echo) notifyListeners();
    return true;
  }

  void _beginShortcutMenu(String command) {
    shortcutMenu = command;
    shortcuts = shortcuts
        .where((action) => !_shortcutCell.hasMatch(action.key))
        .toList();
  }

  static bool _replacesServerMenu(String command) {
    final normalized = command.trim().toLowerCase();
    return normalized.startsWith('mycmds ') ||
        normalized == 'taolu reset' ||
        normalized.startsWith('taolu reset ');
  }

  static final _shortcutCell = RegExp(r'^b(?:[1-9]|1[01])$');
  static final _taoluEdit = RegExp(
    r'^taolu (?:reset (?:[1-9]|10) \S|qingchu(?:[1-9]|10)$)',
  );

  @override
  bool _validLine(String command) =>
      command.trim().isNotEmpty &&
      command.length <= 8192 &&
      !(isAnsi && AnsiCommandGroup.isRetiredCommand(command)) &&
      !containsRobotMenuCommand(command) &&
      !RegExp(r'[\r\n\x00]').hasMatch(command);

  bool _write(String command) => _writeCommands([command]);

  bool _writeCommands(List<String> commands) {
    if (commands.isEmpty || !commands.every(_validLine)) return false;
    if (ansiLoginPending) {
      return false;
    }
    try {
      final connection = _connection;
      if (connection?.mode != GameConnectionMode.ansi) {
        debugTrace.record(
          direction: 'send',
          protocol: protocolId,
          text: commands.join('\n'),
          meta: {'count': commands.length},
        );
      }
      if (usesStructuredTransport) return _writeEvennia(commands);
      if (connection?.mode == GameConnectionMode.ansi) {
        // 整批先编码再一次写入，后段编码失败时不会先发出前段。
        final sent = _writeAnsiCommand(commands.join(ansiLineEnding));
        if (sent) {
          _ansiRefresh.status.begin(
            commands.last,
            statusQuery: ansiStatusCommand(commands.last),
          );
        }
        return sent;
      }
      final tcp = _tcp;
      if (tcp != null) {
        tcp.add(
          utf8.encode(
            commands
                .map(
                  (command) =>
                      protocol.encodeCommand(command, lineEnding: '\r\n'),
                )
                .join(),
          ),
        );
        if (!_gpsWriting) _gps?.written(commands);
        return true;
      }
      final ws = _ws;
      if (ws?.readyState == WebSocket.open) {
        final frames = commands
            .map((command) => protocol.encodeCommand(command, lineEnding: '\n'))
            .toList();
        for (final frame in frames) {
          ws!.add(frame);
        }
        if (!_gpsWriting) _gps?.written(commands);
        return true;
      }
    } catch (_) {
      /* 发送失败时保留输入。 */
    }
    return false;
  }

  void _recordTerminal(GameEvent event) {
    final message =
        event.kind == EventKind.text || event.kind == EventKind.combat;
    if (isAnsi) {
      if (message && event.text.isNotEmpty) terminalLog.append(event);
      return;
    }
    if (!canSend && !message) return;
    var text = zjTerminalText(
      event,
      fields: event.kind == EventKind.status ? _status.values : null,
    );
    if (text.isEmpty) return;
    final login = _connection?.login;
    if (login != null) {
      for (final secret in [login.password, login.verification]) {
        if (secret.isEmpty || !text.contains(secret)) continue;
        text = text.splitMapJoin(
          AnsiRendition.marker,
          onNonMatch: (part) => part.replaceAll(secret, '[已隐藏]'),
        );
      }
    }
    terminalLog.append(GameEvent(event.kind, text));
  }

  void _apply(GameEvent event, {ChatCategory? chatCategory}) {
    if (event.kind == EventKind.status) status = event.text;
    _recordTerminal(event);
    debugTrace.record(
      direction: 'parsed',
      protocol: protocolId,
      kind: event.kind.name,
      text: event.text,
      meta: {
        if (event.actions.isNotEmpty) 'actions': event.actions.length,
        if (event.inventory case final items?) 'inventory': items.length,
        if (event.panelPart case final part?) 'panelPart': part.name,
      },
    );
    if (event.text.isNotEmpty) receiveLuaPluginLine(event.text);
    switch (event.kind) {
      case EventKind.room:
        _gps?.beginRoom();
        _gpsExits = _gpsDescription = false;
        roomRevision++;
        room = event.text;
        description = '';
        exits = [];
        objects = [];
        _objectVitals.clear();
        break;
      case EventKind.description:
        description = event.text;
        _gpsDescription = true;
        break;
      case EventKind.exits:
        _gpsExits = true;
        String key(GameAction action) =>
            compassDirection(action.key) ?? action.key;
        exits = {
          for (final action in [...exits, ...event.actions])
            key(action): action,
        }.values.toList();
        break;
      case EventKind.objects:
        objects = {
          for (final action in [...objects, ...event.actions])
            action.key: action,
        }.values.toList();
        break;
      case EventKind.objectVitals:
        final value = event.objectVitals;
        if (value != null && objects.any((object) => object.key == value.id)) {
          _objectVitals[value.id] = value;
        }
        break;
      case EventKind.removeExit:
        final key = event.text.trim();
        final direction = compassDirection(key);
        exits = exits
            .where(
              (item) => direction == null
                  ? item.key != key
                  : compassDirection(item.key) != direction,
            )
            .toList();
        break;
      case EventKind.clearExits:
        exits = [];
        break;
      case EventKind.removeObject:
        _objectVitals.remove(event.text.trim());
        objects = objects
            .where((item) => item.key != event.text.trim())
            .toList();
        break;
      case EventKind.shortcuts:
        final next = {for (final item in shortcuts) item.key: item};
        for (final item in event.actions) {
          next[item.key] = item;
        }
        shortcuts = next.values.toList();
        break;
      case EventKind.status:
        // 属性帧已在终端投影和插件派发前提交。
        break;
      case EventKind.titleActions:
        titleActions = event.actions;
        break;
      case EventKind.notice:
        roomNotice = event.text;
        break;
      case EventKind.panel ||
          EventKind.map ||
          EventKind.equipment ||
          EventKind.meridians:
        _mergePanel(event);
        break;
      case EventKind.requestCommand:
        if (event.text.trim().isNotEmpty && _validLine(event.text.trim())) {
          send(event.text.trim(), manual: false);
        }
        break;
      case EventKind.chat:
        final category =
            chatCategory ??
            (isAnsi
                ? classifyChat(event.text)
                : zjChatCategory(event.text, _zjChannels));
        if (category == null) {
          _appendLog(GameEvent(EventKind.text, event.text));
        } else {
          _append(chat, ChatMessage(event.text, category, DateTime.now()), 200);
        }
        break;
      case EventKind.text || EventKind.combat:
        if (event.kind == EventKind.combat) combatRevision++;
        if (event.text.isNotEmpty) {
          log.append(event);
        }
        break;
      default:
        break;
    }
    if (_gps != null) _gpsEvent(event);
  }

  void _clear({bool keepHistory = false}) {
    roomRevision++;
    room = description = roomNotice = status = notice = '';
    exits = objects = shortcuts = titleActions = [];
    shortcutMenu = null;
    _objectVitals.clear();
    panel = null;
    panelOutput = [];
    _inventory = const [];
    panelCommand = null;
    _lastCommand = null;
    if (!keepHistory) {
      log.clear();
      terminalLog.clear();
      _luaLog.clear();
      chat.clear();
      commandHistory.clear();
      automationReplayRecorder.clear();
    }
  }

  void _failed(String message, {bool retryable = false}) {
    _closeTransport();
    notice = message;
    if (retryable &&
        canReconnect &&
        _autoReconnect &&
        _reconnectTimer == null) {
      if (_lastEnteredAt case final entered?
          when DateTime.now().difference(entered) >=
              const Duration(minutes: 1)) {
        _reconnectAttempts = 0;
      }
      if (_reconnectAttempts >= _maxReconnectAttempts) {
        notice = '$message，自动重连已停止，请手动重连';
        debugTrace.record(
          direction: 'state',
          protocol: protocolId,
          text: '自动重连达到上限，已停止',
        );
        notifyListeners();
        return;
      }
      final seconds = (2 << _reconnectAttempts.clamp(0, 5)).clamp(2, 60);
      _reconnectAttempts++;
      notice = '$message，${seconds}s 后重连';
      debugTrace.record(
        direction: 'state',
        protocol: protocolId,
        text: '$message，${seconds}s 后自动重连',
      );
      _reconnectTimer = Timer(Duration(seconds: seconds), reconnect);
    }
    notifyListeners();
  }

  void disconnect() {
    _automation?.stopRobot('已离开角色，机器人已停止');
    _pluginLogUpdate?.cancel();
    _pluginLogUpdate = null;
    _luaLibrary = null;
    _luaPluginHost?.close();
    _luaPluginHost = null;
    notice = '';
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _connection = null;
    _zjChannels = const {};
    _enteredConnection = false;
    _currentConnectionEntered = false;
    _lastEnteredAt = null;
    _reconnectAttempts = 0;
    _closeTransport();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelAnsiRepeat();
    disconnect();
    _pluginLogRevision.dispose();
    _workspaceRevision.dispose();
    _luaPluginFiles.close();
    for (final runtime in _automationScopes.values) {
      runtime.dispose();
    }
    super.dispose();
  }
}
