/*
 * [INPUT]: 区服 JSON 目录、V2 本地设置偏好与多会话运行引擎。
 * [OUTPUT]: 旧梦 V2 应用组合根，驱动多账号会话、独立自动化/插件运行时、设置持久化与远程访问服务。
 * [POS]: V2 应用主入口组件，只协调会话生命周期与 UI 投影，不写死任何区服业务。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'automation.dart';
import 'account_service.dart';
import 'account_store.dart';
import 'catalog.dart';
import 'chronicle.dart';
import 'diagnostics.dart';
import 'events.dart';
import 'gps_v4.dart';
import 'gps_store.dart';
import 'plugins.dart';
import 'profile_store.dart';
import 'profile_json.dart';
import 'profile_validator.dart';
import 'protocol.dart';
import 'remote.dart';
import 'replay.dart';
import 'robot_store.dart';
import 'session.dart';
import 'transport.dart';
import 'update.dart';
import 'ui/mud_v2_workspace.dart';

class JiumengV2App extends StatefulWidget {
  const JiumengV2App({super.key});

  @override
  State<JiumengV2App> createState() => _JiumengV2AppState();
}

class _MudSessionEntry {
  _MudSessionEntry({
    required this.id,
    required this.profile,
    required this.engine,
    required this.automation,
    required this.tracker,
  });

  final String id;
  MudServerProfile profile;
  final MudSessionEngine engine;
  MudAutomationEngine automation;
  final MudSessionRuntimeTracker tracker;
  late final MudPluginManager plugins;
  final subscriptions = <StreamSubscription<dynamic>>[];
  MudSnapshot snapshot = const MudSnapshot();
  List<MudProtocolDiagnostic> diagnostics = const [];
  MudSessionPhase phase = MudSessionPhase.idle;
  String? error;
  MudRealmCredentials? loginCredentials;
  bool loginChallengeSeen = false;
  bool loginChallengeResponseSent = false;
  bool loginVersionAccepted = false;
  bool loginCredentialsSent = false;
  bool loginVerificationInFlight = false;
  bool loginPasscodeSent = false;
  bool needsCharacterName = false;
  bool ansiEncodingSent = false;
  bool ansiAccountSent = false;
  bool ansiPasscodeSent = false;
  bool loginWaitingForCredentials = false;
  bool popupShowing = false;
  Timer? reconnectTimer;
  final shownPopupIds = <String>{};
  final replay = MudReplayRecorder();

  Future<void> disposeRuntime() async {
    reconnectTimer?.cancel();
    reconnectTimer = null;
    tracker.dispose();
    await automation.dispose();
    await plugins.clear();
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    subscriptions.clear();
  }

  Future<void> dispose() async {
    await disposeRuntime();
    await engine.dispose();
  }
}

class _JiumengV2AppState extends State<JiumengV2App> {
  final _catalog = const MudProfileCatalog();
  final _accountService = MudAccountService();
  final _registry = MudSessionRegistry();
  late final MudChronicleStore _chronicle;
  late final MudRemoteAccessService _remote;
  late final MudUpdateService _updateService;
  List<MudServerProfile> _profiles = const [];
  final _sessions = <String, _MudSessionEntry>{};
  final _gpsV4MapCache = <String, Future<MudV4GpsMap?>>{};
  final _pendingRealmCredentials = <String, MudRealmCredentials>{};
  StreamSubscription<MudRemoteAccessInfo?>? _remoteChanges;
  String? _activeSessionId;
  var _sessionSequence = 0;
  MudUiSettings _settings = const MudUiSettings();
  MudViewMode _mode = MudViewMode.jiumeng;
  MudTerminalTheme _theme = MudTerminalTheme.jiumeng;
  String? _remoteError;
  MudUpdateInfo? _updateInfo;
  Timer? _inactiveRefreshTimer;
  Timer? _activeRefreshTimer;
  bool _inactiveRefreshPending = false;
  bool _loading = true;
  bool _portalVisible = true;
  final _workspaceRevision = ValueNotifier<int>(0);

  _MudSessionEntry? get _activeSession =>
      _activeSessionId == null ? null : _sessions[_activeSessionId];

  @override
  void initState() {
    super.initState();
    _chronicle = createMudChronicleStore();
    _remote = createMudRemoteAccessService(
      _registry,
      commandHandler: _dispatchRemoteCommand,
    );
    _updateService = createMudUpdateService();
    _remoteChanges = _remote.changes.listen((_) {
      if (mounted) _workspaceRevision.value++;
    });
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _inactiveRefreshTimer?.cancel();
    _activeRefreshTimer?.cancel();
    _workspaceRevision.dispose();
    unawaited(_remoteChanges?.cancel());
    for (final session in _sessions.values) {
      unawaited(session.disposeRuntime());
    }
    unawaited(_remote.stop());
    unawaited(_registry.dispose());
    unawaited(_chronicle.flush());
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _chronicle.load();
    final loadedSettings = await loadMudUiSettings();
    if (!mounted) return;
    _settings = loadedSettings;
    _mode = loadedSettings.defaultMode;
    _theme = loadedSettings.defaultTheme;
    await _loadProfiles();
  }

  Future<void> _loadProfiles() async {
    try {
      final builtIns = await _catalog.loadBuiltIns();
      final saved = await loadMudUserProfiles();
      final hydratedSaved = [
        for (final profile in saved) _hydrateSavedProfile(profile, builtIns),
      ];
      final merged = <String, MudServerProfile>{
        for (final profile in builtIns) profile.id: profile,
        for (final profile in hydratedSaved) profile.id: profile,
      };
      final profiles = merged.values.toList(growable: false);
      if (!mounted) return;
      setState(() {
        _profiles = profiles;
        _loading = false;
      });
      _portalVisible = true;
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
      _createStartupError('$error');
    }
  }

  MudServerProfile _hydrateSavedProfile(
    MudServerProfile saved,
    List<MudServerProfile> builtIns,
  ) {
    if (saved.metadata['custom'] != true) return saved;
    final host = saved.endpoint.host.trim().toLowerCase();
    final base = builtIns.cast<MudServerProfile?>().firstWhere(
      (profile) =>
          profile != null &&
          profile.id != saved.id &&
          profile.endpoint.host.trim().toLowerCase() == host &&
          profile.endpoint.port == saved.endpoint.port,
      orElse: () => null,
    );
    if (base == null || (saved.parsers.isNotEmpty && saved.panels.isNotEmpty)) {
      return saved;
    }

    final savedJson = encodeMudServerProfile(saved);
    final source = Map<String, dynamic>.from(encodeMudServerProfile(base));
    source['id'] = saved.id;
    source['name'] = saved.name;
    source['protocol'] = saved.protocol.name;
    source['encoding'] = saved.encoding.name;
    source['transport'] = saved.transport.name;
    source['lineEnding'] = saved.lineEnding.name;
    source['endpoint'] = saved.endpoint.toJson();
    source['metadata'] = <String, Object?>{
      ...base.metadata,
      ...saved.metadata,
      'adapterInheritedFrom': base.id,
    };
    if (saved.commands.isNotEmpty) source['commands'] = savedJson['commands'];
    if (saved.commandGroups.isNotEmpty) {
      source['commandGroups'] = savedJson['commandGroups'];
    }
    if (saved.parsers.isNotEmpty) source['parsers'] = savedJson['parsers'];
    if (saved.panels.isNotEmpty) source['panels'] = savedJson['panels'];
    if (saved.automations.isNotEmpty) {
      source['automations'] = savedJson['automations'];
    }
    if (saved.plugins.isNotEmpty) source['plugins'] = savedJson['plugins'];
    if (saved.workbench.topActions.isNotEmpty ||
        saved.workbench.chatChannels.isNotEmpty ||
        saved.workbench.directions.isNotEmpty) {
      source['workbench'] = savedJson['workbench'];
    }
    return MudServerProfile.fromJson(source);
  }

  Future<List<MudServerProfile>> _loginAccount(
    String account,
    String passcode,
  ) async {
    final realms = await _accountService.login(account, passcode);
    final profiles = [for (final realm in realms) _profileForRealm(realm)];
    return List.unmodifiable(profiles);
  }

  Future<List<MudServerProfile>> _loadAccountPage(
    String account,
    String passcode,
    int page,
  ) async {
    final realms = await _accountService.page(account, passcode, page);
    return List.unmodifiable([
      for (final realm in realms) _profileForRealm(realm),
    ]);
  }

  Future<void> _registerAccount({
    required String account,
    required String passcode,
    required String email,
  }) => _accountService.register(
    account: account,
    passcode: passcode,
    email: email,
  );

  MudServerProfile _profileForRealm(MudRealmDirectoryEntry realm) {
    MudServerProfile? template;
    final realmName = realm.name.trim().toLowerCase();
    for (final profile in _profiles) {
      if (profile.endpoint.host == realm.host &&
          profile.endpoint.port == realm.port) {
        template = profile;
        break;
      }
    }
    if (template == null && realmName.isNotEmpty) {
      for (final profile in _profiles) {
        final profileName = profile.name
            .replaceFirst(
              RegExp(r'^(?:第)?[一二三四五六七八九十百零〇两0-9]+区[ ·•・.、:：_—-]*'),
              '',
            )
            .trim()
            .toLowerCase();
        if (profileName == realmName ||
            profileName.contains(realmName) ||
            realmName.contains(profileName)) {
          template = profile;
          break;
        }
      }
    }
    if (template == null) {
      for (final profile in _profiles) {
        final legacy = '${profile.metadata['legacyRealmId'] ?? ''}'.trim();
        if (legacy.isNotEmpty &&
            realm.raw.toLowerCase().contains(legacy.toLowerCase())) {
          template = profile;
          break;
        }
      }
    }
    if (template == null) {
      template = _profiles.cast<MudServerProfile?>().firstWhere(
        (profile) => profile?.protocol == MudProtocol.zj,
        orElse: () => null,
      );
    }
    final source = template == null
        ? <String, dynamic>{
            'id': 'account-${realm.host}-${realm.port}',
            'name': realm.name,
            'protocol': 'zj',
            'encoding': 'utf8',
            'transport': 'tcp',
            'endpoint': {'host': realm.host, 'port': realm.port},
          }
        : Map<String, dynamic>.from(encodeMudServerProfile(template));
    final metadata = <String, Object?>{
      if (template != null) ...template.metadata,
      'auth': 'zj',
      'accountRealm': true,
      'realmKey': realm.key,
      'verification': realm.key,
      'accountEmail': realm.accountEmail ?? '',
    };
    source['id'] = 'account-${realm.host}-${realm.port}-${realm.name}'
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '-');
    source['name'] = realm.name;
    source['endpoint'] = {'host': realm.host, 'port': realm.port};
    source['metadata'] = metadata;
    return MudServerProfile.fromJson(source);
  }

  Future<void> _selectProfile(
    MudServerProfile profile, {
    bool newSession = false,
    bool preserveUserMode = false,
  }) async {
    if (!newSession) {
      _MudSessionEntry? existing;
      for (final session in _sessions.values) {
        if (session.profile.id == profile.id) {
          existing = session;
          break;
        }
      }
      if (existing != null) {
        _activateSession(existing.id, preserveUserMode: true);
        return;
      }
    }
    final sessionId = _newSessionId(profile.id);
    final engine = MudSessionEngine(profile);
    engine.diagnosticsEnabled = false;
    final v4Map = await _loadV4GpsMap(profile);
    final savedRobots = await loadMudUserRobots(profile.id);
    late final _MudSessionEntry entry;
    final tracker =
        MudSessionRuntimeTracker(
          sessionId: sessionId,
          profile: profile,
          sendCommand: (cmd) => _sendForEntry(entry, cmd),
          onUpdated: () => _queueRefresh(entry),
          chronicle: _chronicle,
          robots: savedRobots,
          v4Map: v4Map,
        )..configureLimits(
          maxLogs: _settings.logRetentionLimit,
          maxHistory: _settings.commandHistoryLimit,
        );
    final automation = MudAutomationEngine(
      rules: profile.automations,
      send: engine.sendCommand,
      maxCommandsPerRun: _settings.maxCommandsPerRun,
      notice: (message) {
        tracker.addLog(MudLogCategory.trigger, '自动化', message);
        _showNoticeFor(sessionId, message);
      },
    );
    entry = _MudSessionEntry(
      id: sessionId,
      profile: profile,
      engine: engine,
      automation: automation,
      tracker: tracker,
    );
    final plugins = MudPluginManager(
      host: MudPluginHost(
        sendCommand: engine.sendCommand,
        readValue: (key) => _readPluginValue(entry, key),
        readSnapshot: () => _readPluginSnapshot(entry),
        notice: (message) {
          tracker.addLog(MudLogCategory.plugin, '脚本插件', message);
        },
        writeValue: (key, value, {type = 'text', scope = 'session'}) {
          tracker.setVariable(key, value, type: type, scope: scope);
          _queueRefresh(entry);
        },
        deleteValue: (key) {
          tracker.removeVariable(key);
          _queueRefresh(entry);
        },
        broadcast: (channel, payload) {
          tracker.addLog(
            MudLogCategory.plugin,
            '脚本广播',
            '$channel${payload == null ? '' : '：$payload'}',
          );
        },
        emitEvent: (event) {
          entry.snapshot = entry.snapshot.apply([event]);
          _queuePendingPopup(entry);
          _queueRefresh(entry);
        },
        worldInfo: () => {
          'id': entry.profile.id,
          'name': entry.profile.name,
          'host': entry.profile.endpoint.host,
          'port': entry.profile.endpoint.port,
          'protocol': entry.profile.protocol.name,
          'encoding': entry.profile.encoding.name,
          'phase': entry.phase.name,
        },
      ),
      onError: (pluginId, message) {
        tracker.markPluginStatus(
          pluginId,
          MudPluginStatus.error,
          error: message,
        );
      },
    );
    entry.plugins = plugins;
    _sessions[sessionId] = entry;
    _activeSessionId = sessionId;
    if (!preserveUserMode) {
      _mode = profile.viewMode;
      _theme = profile.terminalTheme;
    }
    await _registry.add(sessionId, engine);

    entry.subscriptions.add(
      engine.frames.listen((frame) {
        entry.snapshot = frame.snapshot;
        entry.replay.addFrame(frame);
        entry.tracker.onFrame(frame);
        unawaited(entry.automation.onFrame(frame));
        unawaited(plugins.onFrame(frame));
        unawaited(_handleLoginFrame(entry, frame));
        _queueRefresh(entry);
        _queuePendingPopup(entry);
      }),
    );
    entry.subscriptions.add(
      engine.phases.listen((phase) {
        entry.phase = phase;
        entry.tracker.onPhaseChanged(phase);
        if (phase == MudSessionPhase.connected) {
          entry.reconnectTimer?.cancel();
          entry.reconnectTimer = null;
        } else if (phase == MudSessionPhase.failed ||
            phase == MudSessionPhase.idle) {
          _scheduleReconnect(entry);
        }
        _queueRefresh(entry);
      }),
    );
    entry.subscriptions.add(
      engine.errors.listen((error) {
        entry.error = '$error';
        entry.tracker.addLog(
          MudLogCategory.network,
          profile.name,
          '$error',
          isError: true,
        );
        _queueRefresh(entry);
      }),
    );
    entry.subscriptions.add(
      engine.diagnostics.listen((_) {
        entry.diagnostics = engine.diagnosticHistory;
        _queueRefresh(entry);
      }),
    );
    automation.start();
    await _loadPlugins(profile, entry);
    _activateSession(sessionId, preserveUserMode: true);
  }

  Future<MudV4GpsMap?> _loadV4GpsMap(MudServerProfile profile) {
    return _gpsV4MapCache.putIfAbsent(profile.id, () async {
      try {
        final asset = '${profile.metadata['gpsV4Asset'] ?? ''}'.trim();
        final inline = profile.metadata['gpsV4'];
        var source = asset.isNotEmpty
            ? await rootBundle.loadString(asset)
            : inline is Map
            ? jsonEncode(inline)
            : inline is String
            ? inline
            : '';
        if (source.trim().isEmpty) {
          final worldKey =
              '${profile.metadata['worldKey'] ?? '${profile.endpoint.host}:${profile.endpoint.port}:${profile.protocol.name}:${profile.encoding.name}'}';
          source = await loadMudGpsMapSource(worldKey) ?? '';
        }
        if (source.trim().isEmpty) return null;
        final map = MudV4GpsMap.decode(source);
        return map.worldKey == _gpsWorldKey(profile) ? map : null;
      } on Object {
        return null;
      }
    });
  }

  String _gpsWorldKey(MudServerProfile profile) {
    return '${profile.metadata['worldKey'] ?? '${profile.endpoint.host}:${profile.endpoint.port}:${profile.protocol.name}:${profile.encoding.name}'}';
  }

  String _newSessionId(String profileId) {
    var id = profileId;
    while (_sessions.containsKey(id)) {
      _sessionSequence++;
      id = '$profileId#$_sessionSequence';
    }
    return id;
  }

  void _activateSession(String id, {bool preserveUserMode = true}) {
    final session = _sessions[id];
    if (session == null) return;
    _activeSessionId = id;
    for (final item in _sessions.values) {
      item.engine.diagnosticsEnabled = item.id == id;
    }
    if (!preserveUserMode) {
      _mode = session.profile.viewMode;
      _theme = session.profile.terminalTheme;
    }
    if (mounted) setState(() {});
  }

  void _queueRefresh(_MudSessionEntry entry) {
    if (!mounted) return;
    if (entry.id != _activeSessionId) {
      _inactiveRefreshPending = true;
      if (_inactiveRefreshTimer != null) return;
      _inactiveRefreshTimer = Timer(
        Duration(
          milliseconds: _settings.multiAccountRefreshMs < 500
              ? 500
              : _settings.multiAccountRefreshMs,
        ),
        () {
          _inactiveRefreshTimer = null;
          if (!_inactiveRefreshPending || !mounted) return;
          _inactiveRefreshPending = false;
          setState(() {});
        },
      );
      return;
    }
    if (_activeRefreshTimer != null) return;
    _activeRefreshTimer = Timer(const Duration(milliseconds: 40), () {
      _activeRefreshTimer = null;
      if (mounted) _workspaceRevision.value++;
    });
  }

  void _queuePendingPopup(_MudSessionEntry entry) {
    if (!mounted || _activeSessionId != entry.id || entry.popupShowing) return;
    MudPopup? pending;
    for (final popup in entry.snapshot.popups) {
      if (!entry.shownPopupIds.contains(popup.id)) {
        pending = popup;
        break;
      }
    }
    if (pending == null) return;
    final popup = pending;
    entry.shownPopupIds.add(popup.id);
    entry.popupShowing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (mounted && _activeSessionId == entry.id) {
          await _showMudPopup(popup);
        }
      } finally {
        entry.popupShowing = false;
        _queuePendingPopup(entry);
      }
    });
  }

  Future<void> _showMudPopup(MudPopup popup) async {
    if (!mounted) return;
    final palette = MudChromePalette.from(context, _theme);
    final commands = await showMudServerPopupDialog(
      context,
      palette: palette,
      popup: popup,
      snapshot: _activeSession?.snapshot,
    );
    for (final command in commands) {
      if (command.command.trim().isNotEmpty) {
        await _dispatchCommand(command.command);
      }
    }
  }

  Future<void> _loadPlugins(
    MudServerProfile profile,
    _MudSessionEntry entry,
  ) async {
    for (final definition in profile.plugins) {
      try {
        final source =
            definition.source ??
            (definition.asset == null
                ? null
                : await rootBundle.loadString(definition.asset!));
        if (source == null || source.trim().isEmpty) {
          entry.tracker.markPluginStatus(
            definition.id,
            MudPluginStatus.disabled,
          );
          continue;
        }
        entry.tracker.upsertPluginRecord(
          MudPluginRecord(
            definition: definition,
            status: MudPluginStatus.loading,
            sourcePreview: source,
          ),
        );
        await entry.plugins.load(definition, source: source);
        entry.tracker.markPluginStatus(
          definition.id,
          definition.enabled
              ? MudPluginStatus.enabled
              : MudPluginStatus.disabled,
        );
      } catch (error) {
        entry.tracker.markPluginStatus(
          definition.id,
          MudPluginStatus.error,
          error: '$error',
        );
      }
    }
  }

  Future<void> _connectEntry(_MudSessionEntry entry) async {
    entry.reconnectTimer?.cancel();
    entry.reconnectTimer = null;
    entry.error = null;
    if (mounted) setState(() {});
    final pending = _pendingRealmCredentials.remove(entry.id);
    final credentials =
        pending ??
        entry.loginCredentials ??
        await _loadConnectionCredentials(entry.profile);
    final isZj = _isZjProfile(entry.profile);
    if (credentials != null || isZj) {
      // ZJ 首帧会紧跟在 TCP 建立后到达。先安装登录状态，避免挑战帧
      // 在 connect() 返回前被 frames 监听器当作普通文本丢弃。
      await _beginRealmLogin(
        entry,
        credentials ?? const MudRealmCredentials(),
        sendCredentials: false,
      );
    }
    try {
      if (entry.profile.transport == MudTransportKind.simulator) {
        final simulator = MudSimulatorTransport(onSend: _simulateCommand);
        await entry.engine.connect(transport: simulator);
        entry.engine.feedText(
          '旧梦 V2 模拟线路已连接\n'
          '气血：100 / 100\n'
          '青锋剑 (sword) × 1\n',
        );
      } else {
        await entry.engine.connect();
      }
      if (credentials != null && !isZj) {
        await _sendRealmCredentials(entry, credentials);
      }
    } catch (error) {
      entry.error = '$error';
      if (mounted) setState(() {});
    }
  }

  Future<void> _enterFromPortal(
    MudServerProfile profile,
    MudRealmCredentials credentials,
  ) async {
    await _selectProfile(profile, preserveUserMode: true);
    final entry = _sessions.values.cast<_MudSessionEntry?>().firstWhere(
      (item) => item?.profile.id == profile.id,
      orElse: () => null,
    );
    if (entry == null) return;
    _pendingRealmCredentials[entry.id] = credentials;
    entry.loginCredentials = credentials;
    _portalVisible = false;
    if (mounted) setState(() {});
    if (entry.phase == MudSessionPhase.connected) {
      // 重新从入口填写账号时必须重新走 ZJ 挑战，不能在已进入游戏的
      // TCP 线路上直接塞入一组新的入境凭据。
      await _disconnectEntry(entry);
      await _connectEntry(entry);
    } else {
      await _connectEntry(entry);
    }
  }

  Future<void> _enterDemoFromPortal() async {
    const profile = MudServerProfile(
      id: 'offline-demo',
      name: '离线体验',
      protocol: MudProtocol.auto,
      encoding: MudEncoding.utf8,
      endpoint: MudEndpoint(host: 'offline', port: 1),
      transport: MudTransportKind.simulator,
      lineEnding: MudLineEnding.lf,
      metadata: {'description': '本地模拟线路，不连接网络'},
    );
    await _enterFromPortal(profile, const MudRealmCredentials());
  }

  Future<void> _beginRealmLogin(
    _MudSessionEntry entry,
    MudRealmCredentials credentials, {
    bool sendCredentials = true,
  }) async {
    entry.loginCredentials = credentials;
    entry.loginChallengeSeen = false;
    entry.loginChallengeResponseSent = false;
    entry.loginVersionAccepted = false;
    entry.loginCredentialsSent = false;
    entry.loginVerificationInFlight = false;
    entry.loginPasscodeSent = false;
    entry.ansiEncodingSent = false;
    entry.ansiAccountSent = false;
    entry.ansiPasscodeSent = false;
    entry.needsCharacterName = false;
    entry.loginWaitingForCredentials = false;
    final auth = '${entry.profile.metadata['auth'] ?? ''}'.trim().toLowerCase();
    final shouldSendImmediately =
        sendCredentials &&
        ((entry.profile.protocol != MudProtocol.zj &&
                entry.profile.protocol != MudProtocol.ansi &&
                auth != 'zj') ||
            entry.profile.transport == MudTransportKind.simulator);
    if (shouldSendImmediately) {
      await _sendRealmCredentials(entry, credentials);
    }
  }

  Future<void> _handleLoginFrame(_MudSessionEntry entry, MudFrame frame) async {
    final credentials = entry.loginCredentials;
    if (credentials == null) return;
    if (entry.profile.protocol == MudProtocol.ansi) {
      await _handleAnsiLoginFrame(entry, frame, credentials);
      return;
    }
    final auth = '${entry.profile.metadata['auth'] ?? ''}'.trim().toLowerCase();
    final isZjLogin = entry.profile.protocol == MudProtocol.zj || auth == 'zj';
    if (!isZjLogin) return;
    for (final event in frame.events) {
      final control = '${event.data['control'] ?? ''}'.trim();
      if (event.source != '000' || control.isEmpty) continue;
      if (control == '003' &&
          credentials.passcode.isNotEmpty &&
          !entry.loginPasscodeSent) {
        await _sendLoginPayload(entry, credentials.passcode);
        entry.loginPasscodeSent = true;
      }
      if (control == '008') {
        entry.needsCharacterName = true;
        entry.error = null;
        _queueRefresh(entry);
      }
      if (control == '007') {
        entry.needsCharacterName = false;
      }
    }
    if (entry.loginCredentialsSent) return;
    final text = frame.cleanText.isNotEmpty ? frame.cleanText : frame.text;
    final challenge = RegExp(
      r'^\s*ver[^:，,\r\n]*[:：，,]\s*(\S+)',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(text)?.group(1);
    if (!entry.loginChallengeSeen && challenge != null) {
      entry.loginChallengeSeen = true;
      final accountRealm = entry.profile.metadata['accountRealm'] == true;
      final configuredVerification = credentials.verify.trim().isNotEmpty
          ? credentials.verify.trim()
          : '${entry.profile.metadata['verification'] ?? entry.profile.metadata['realmKey'] ?? ''}'
                .trim();
      // 账号中心区服的 realmKey 是区服目录标识，不是当前连接挑战的
      // 回复串。旧梦会始终把 ver1.0 的挑战交给 check.php 重新换取校验串。
      if (!accountRealm && configuredVerification.isNotEmpty) {
        await _sendLoginPayload(entry, configuredVerification);
        entry.loginChallengeResponseSent = true;
        return;
      }
      if (!accountRealm) {
        entry.loginVersionAccepted = true;
        await _sendOrWaitForRealmCredentials(entry, credentials);
        return;
      }
      if (entry.loginVerificationInFlight) return;
      entry.loginVerificationInFlight = true;
      try {
        final verification = await _accountService.verifyRealm(
          host: entry.profile.endpoint.host,
          port: entry.profile.endpoint.port,
          challenge: challenge,
        );
        await _sendLoginPayload(entry, verification);
        entry.loginChallengeResponseSent = true;
      } catch (error) {
        entry.error = '$error';
        _queueRefresh(entry);
      } finally {
        entry.loginVerificationInFlight = false;
      }
      return;
    }
    if (text.contains('版本验证成功')) {
      entry.loginVersionAccepted = true;
    }
    if (entry.loginVersionAccepted) {
      await _sendOrWaitForRealmCredentials(entry, credentials);
    }
  }

  Future<void> _sendOrWaitForRealmCredentials(
    _MudSessionEntry entry,
    MudRealmCredentials credentials,
  ) async {
    if (credentials.account.trim().isEmpty || credentials.passcode.isEmpty) {
      entry.loginWaitingForCredentials = true;
      entry.error = '区服版本验证成功，请填写角色账号和口令后重新进入。';
      _queueRefresh(entry);
      return;
    }
    await _sendRealmCredentials(entry, credentials);
  }

  Future<void> _handleAnsiLoginFrame(
    _MudSessionEntry entry,
    MudFrame frame,
    MudRealmCredentials credentials,
  ) async {
    if (entry.profile.metadata['autoLogin'] == false ||
        credentials.account.trim().isEmpty) {
      return;
    }
    final text = frame.cleanText.isNotEmpty ? frame.cleanText : frame.text;
    final encodingPrompt = RegExp(
      r'select\s+(?:gb|utf-?8|big5)\s+or\s+(?:big5|gb|utf-?8)',
      caseSensitive: false,
    ).hasMatch(text);
    if (!entry.ansiEncodingSent && encodingPrompt) {
      entry.ansiEncodingSent = true;
      await _sendLoginPayload(entry, 'gb');
      entry.engine.setEncoding(MudEncoding.gbk);
      return;
    }
    final accountPrompt = RegExp(
      r'(?:英文名字|英文名称|英文代号|角色账号|帐号|账号|login|username|english name)',
      caseSensitive: false,
    ).hasMatch(text);
    final passcodePrompt = RegExp(
      r'(?:密码|口令|password)',
      caseSensitive: false,
    ).hasMatch(text);
    if (!entry.ansiAccountSent && accountPrompt) {
      entry.ansiAccountSent = true;
      await _sendLoginPayload(entry, credentials.account.trim());
    }
    if (!entry.ansiPasscodeSent &&
        entry.ansiAccountSent &&
        credentials.passcode.isNotEmpty &&
        passcodePrompt) {
      entry.ansiPasscodeSent = true;
      await _sendLoginPayload(entry, credentials.passcode);
    }
  }

  Future<void> _sendRealmCredentials(
    _MudSessionEntry entry,
    MudRealmCredentials credentials,
  ) async {
    if (entry.loginCredentialsSent) return;
    final auth = '${entry.profile.metadata['auth'] ?? ''}'.toLowerCase();
    final isZjLogin = entry.profile.protocol == MudProtocol.zj || auth == 'zj';
    if (credentials.register && !isZjLogin) {
      await _sendLoginPayload(entry, 'new');
    } else if (!isZjLogin && credentials.verify.trim().isNotEmpty) {
      await _sendLoginPayload(entry, credentials.verify.trim());
    } else if (credentials.account.trim().isNotEmpty &&
        credentials.passcode.isNotEmpty) {
      final fields = <String>[credentials.account.trim(), credentials.passcode];
      if (isZjLogin) {
        final realmKey = credentials.realmKey.trim();
        fields.add(realmKey.isEmpty ? '1' : realmKey);
        final accountEmail = credentials.accountEmail.trim();
        if (accountEmail.isNotEmpty) fields.add(accountEmail);
      } else {
        fields.addAll(['1', '1']);
      }
      await _sendLoginPayload(entry, fields.join('║'));
    }
    entry.loginCredentialsSent = true;
  }

  Future<void> _sendLoginPayload(_MudSessionEntry entry, String payload) async {
    final value = payload.trim();
    if (value.isEmpty) return;
    entry.engine.appendLocalText('> $value');
    try {
      await entry.engine.sendCommand(value);
      entry.tracker.recordCommand(value);
    } catch (error) {
      entry.tracker.recordCommand(value, sendError: '$error');
      entry.error = '$error';
      _queueRefresh(entry);
    }
  }

  bool _isZjProfile(MudServerProfile profile) {
    final auth = '${profile.metadata['auth'] ?? ''}'.trim().toLowerCase();
    return profile.protocol == MudProtocol.zj || auth == 'zj';
  }

  Future<MudRealmCredentials?> _loadConnectionCredentials(
    MudServerProfile profile,
  ) async {
    final remembered = await loadMudRememberedRealm(profile.id);
    final account = remembered.account.isNotEmpty
        ? remembered.account
        : '${profile.metadata['account'] ?? ''}'.trim();
    final passcode = remembered.passcode.isNotEmpty
        ? remembered.passcode
        : '${profile.metadata['passcode'] ?? ''}';
    final verify = remembered.verify.isNotEmpty
        ? remembered.verify
        : '${profile.metadata['verification'] ?? profile.metadata['realmKey'] ?? ''}'
              .trim();
    if (account.isEmpty && passcode.isEmpty && verify.isEmpty) return null;
    return MudRealmCredentials(
      account: account,
      passcode: passcode,
      verify: verify,
      realmKey: '${profile.metadata['realmKey'] ?? ''}',
      accountEmail: '${profile.metadata['accountEmail'] ?? ''}',
    );
  }

  Future<bool> _submitCharacterName(
    _MudSessionEntry entry,
    String name, {
    required bool female,
  }) async {
    final nick = name.trim();
    if (!entry.needsCharacterName ||
        nick.isEmpty ||
        RegExp(r'[║\r\n\x00]').hasMatch(nick)) {
      return false;
    }
    try {
      final payload = '${female ? '女性' : '男性'}║║$nick';
      entry.engine.appendLocalText('> $payload');
      await entry.engine.sendCommand(payload);
      entry.tracker.recordCommand(payload);
      entry.needsCharacterName = false;
      _queueRefresh(entry);
      return true;
    } catch (error) {
      entry.error = '$error';
      _queueRefresh(entry);
      return false;
    }
  }

  Future<Iterable<Uint8List>> _simulateCommand(Uint8List bytes) async {
    final command = utf8.decode(bytes, allowMalformed: true).trim();
    final response = switch (command.toLowerCase()) {
      'score' || 'status' => '气血：100 / 100\n内力：80 / 100\n修为：1200\n',
      'inventory' || 'i' => '青锋剑 (sword) × 1\n补气丹 (pill) × 3\n',
      'look' || 'l' => '青石长街\n出口：north east south west\n',
      _ => '> $command\n',
    };
    return [Uint8List.fromList(utf8.encode(response))];
  }

  Future<void> _disconnectEntry(_MudSessionEntry entry) async {
    entry.reconnectTimer?.cancel();
    entry.reconnectTimer = null;
    await entry.engine.close();
    if (mounted) setState(() {});
  }

  Future<void> _cancelCharacterEntry(_MudSessionEntry entry) async {
    await _closeSession(entry.id);
    _portalVisible = true;
    if (mounted) setState(() {});
  }

  Future<void> _closeSession(String id) async {
    final entry = _sessions.remove(id);
    if (entry == null) return;
    await entry.disposeRuntime();
    await _registry.remove(id);
    if (_activeSessionId == id) {
      _activeSessionId = _sessions.isEmpty ? null : _sessions.keys.first;
    }
    if (mounted) setState(() {});
  }

  Future<void> _sendForEntry(_MudSessionEntry entry, String command) async {
    if (await entry.automation.interceptCommand(command)) {
      entry.tracker.recordCommand(command);
      return;
    }
    if (await entry.plugins.interceptCommand(command)) {
      entry.tracker.recordCommand(command);
      return;
    }
    entry.engine.appendLocalText('> $command');
    try {
      await entry.engine.sendCommand(command);
      entry.tracker.recordCommand(command);
    } catch (error) {
      entry.tracker.recordCommand(command, sendError: '$error');
      _showNoticeFor(entry.id, '$error');
    }
  }

  Future<void> _dispatchCommand(String command) async {
    final entry = _activeSession;
    if (entry == null) return;
    await _sendForEntry(entry, command);
  }

  Future<void> _dispatchRemoteCommand(String sessionId, String command) async {
    final entry = _sessions[sessionId];
    if (entry == null) throw StateError('会话不存在：$sessionId');
    await _sendForEntry(entry, command);
  }

  Future<MudUpdateInfo?> _checkForUpdates() async {
    final result = await _updateService.check(
      manifestUri: Uri.parse(
        'https://github.com/Wenmoux/jiumengMUD/releases/latest/download/latest.json',
      ),
      currentVersion: jiumengCurrentVersion,
    );
    _updateInfo = result;
    if (mounted) _workspaceRevision.value++;
    return result;
  }

  Future<void> _rebuildAutomation(_MudSessionEntry entry) async {
    await entry.automation.dispose();
    entry.automation = MudAutomationEngine(
      rules: entry.tracker.rules,
      send: entry.engine.sendCommand,
      maxCommandsPerRun: _settings.maxCommandsPerRun,
      notice: (msg) {
        entry.tracker.addLog(MudLogCategory.trigger, '自动化', msg);
        _showNoticeFor(entry.id, msg);
      },
    )..start();
  }

  MudServerProfile _withRuntimeConfig(
    MudServerProfile profile, {
    List<MudAutomationRule>? automations,
    List<MudPluginDefinition>? plugins,
  }) {
    return MudServerProfile(
      id: profile.id,
      name: profile.name,
      protocol: profile.protocol,
      encoding: profile.encoding,
      endpoint: profile.endpoint,
      transport: profile.transport,
      lineEnding: profile.lineEnding,
      commands: profile.commands,
      commandGroups: profile.commandGroups,
      defaultCommandGroup: profile.defaultCommandGroup,
      parsers: profile.parsers,
      panels: profile.panels,
      automations: automations ?? profile.automations,
      plugins: plugins ?? profile.plugins,
      viewMode: profile.viewMode,
      terminalTheme: profile.terminalTheme,
      layout: profile.layout,
      workbench: profile.workbench,
      connectCommands: profile.connectCommands,
      zjMappings: profile.zjMappings,
      metadata: profile.metadata,
    );
  }

  void _persistRuntimeProfile(
    _MudSessionEntry entry, {
    List<MudAutomationRule>? automations,
    List<MudPluginDefinition>? plugins,
  }) {
    entry.profile = _withRuntimeConfig(
      entry.profile,
      automations: automations,
      plugins: plugins,
    );
    _profiles = [
      ..._profiles.where((profile) => profile.id != entry.profile.id),
      entry.profile,
    ];
    unawaited(saveMudUserProfiles(_profiles));
    _queueRefresh(entry);
  }

  void _updateSettings(MudUiSettings next) {
    setState(() {
      _settings = next;
    });
    if (!next.autoReconnect) {
      for (final entry in _sessions.values) {
        entry.reconnectTimer?.cancel();
        entry.reconnectTimer = null;
      }
    }
    for (final entry in _sessions.values) {
      entry.tracker.configureLimits(
        maxLogs: next.logRetentionLimit,
        maxHistory: next.commandHistoryLimit,
      );
    }
    unawaited(saveMudUiSettings(next));
  }

  void _toggleEntryTheme() {
    final next = _theme == MudTerminalTheme.jiumeng
        ? MudTerminalTheme.jiumengDark
        : MudTerminalTheme.jiumeng;
    setState(() => _theme = next);
    _updateSettings(_settings.copyWith(defaultTheme: next));
  }

  void _scheduleReconnect(_MudSessionEntry entry) {
    if (!mounted || !_settings.autoReconnect) return;
    if (entry.phase == MudSessionPhase.connected ||
        entry.phase == MudSessionPhase.connecting ||
        entry.reconnectTimer != null) {
      return;
    }
    final delay = Duration(seconds: _settings.reconnectDelaySec);
    entry.tracker.addLog(
      MudLogCategory.network,
      entry.profile.name,
      '${delay.inSeconds} 秒后自动重连',
    );
    entry.reconnectTimer = Timer(delay, () {
      entry.reconnectTimer = null;
      if (!mounted ||
          entry.phase == MudSessionPhase.connected ||
          entry.phase == MudSessionPhase.connecting) {
        return;
      }
      unawaited(_connectEntry(entry));
    });
  }

  String? _readPluginValue(_MudSessionEntry entry, String key) {
    final variable = entry.tracker.readVariable(key);
    if (variable != null) return variable;
    final value = _lookupPluginValue(entry.snapshot, key);
    return value == null ? null : '$value';
  }

  Object? _lookupPluginValue(MudSnapshot snapshot, String key) {
    final normalized = key.trim();
    if (normalized.isEmpty) return null;
    if (snapshot.attributes.containsKey(normalized)) {
      return snapshot.attributes[normalized];
    }
    if (normalized == 'room.id') return snapshot.room?.id;
    if (normalized == 'room.name') return snapshot.room?.name;
    if (normalized == 'room.description') return snapshot.room?.description;
    if (normalized == 'room.exits') return snapshot.room?.exits.join(' ');
    final values = _snapshotPluginMap(snapshot);
    Object? current = values;
    for (final segment in normalized.split('.')) {
      if (current is Map) {
        current = current[segment];
      } else if (current is List) {
        final index = int.tryParse(segment);
        if (index == null || index < 0 || index >= current.length) return null;
        current = current[index];
      } else {
        return null;
      }
    }
    return current;
  }

  Map<String, Object?> _readPluginSnapshot(_MudSessionEntry entry) {
    return {
      ..._snapshotPluginMap(entry.snapshot),
      'variables': {
        for (final variable in entry.tracker.view.variables)
          variable.key: variable.value,
      },
    };
  }

  Map<String, Object?> _snapshotPluginMap(MudSnapshot snapshot) {
    return {
      'revision': snapshot.revision,
      'attributes': snapshot.attributes,
      'room': snapshot.room == null
          ? null
          : {
              'id': snapshot.room!.id,
              'name': snapshot.room!.name,
              'description': snapshot.room!.description,
              'exits': snapshot.room!.exits,
            },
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
      if (snapshot.mapData != null) 'map': snapshot.mapData,
      'inventory': [
        for (final item in snapshot.inventory)
          {
            'id': item.id,
            'name': item.name,
            'count': item.count,
            'category': item.category,
            'location': item.location,
            'fields': item.fields,
            'actions': [for (final action in item.actions) action.toJson()],
          },
      ],
      'chats': [
        for (final item in snapshot.chats)
          {
            'channel': item.channel,
            'sender': item.sender,
            'text': item.text,
            'receivedAt': item.receivedAt?.toIso8601String(),
          },
      ],
      'quickCommands': [
        for (final item in snapshot.quickCommands)
          {
            'id': item.id,
            'label': item.label,
            'command': item.command,
            'group': item.group,
            'action': item.action,
          },
      ],
      'catalogs': {
        for (final entry in snapshot.catalogs.entries)
          entry.key: [for (final item in entry.value) item.toJson()],
      },
      'popups': [
        for (final item in snapshot.popups)
          {
            'id': item.id,
            'title': item.title,
            'text': item.text,
            'kind': item.kind,
            'confirmationOrders': item.confirmationOrders,
            'cancelCommand': item.cancelCommand,
            'quantity': item.quantity,
            'quantityInitial': item.quantityInitial,
            'data': item.data,
            'fields': [
              for (final field in item.fields)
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
            'options': [
              for (final option in item.options)
                {
                  'id': option.id,
                  'label': option.label,
                  'command': option.command,
                  'disabled': option.disabled,
                },
            ],
            'actions': [
              for (final action in item.actions)
                {
                  'id': action.id,
                  'label': action.label,
                  'command': action.command,
                  'group': action.group,
                  'action': action.action,
                },
            ],
          },
      ],
      'terminalLines': [
        for (final item in snapshot.terminalLines)
          {'text': item.text, 'raw': item.raw},
      ],
      'events': [
        for (final item in snapshot.events)
          {
            'kind': item.kind.name,
            'source': item.source,
            'text': item.text,
            'fields': item.fields,
            'data': item.data,
            'receivedAt': item.receivedAt?.toIso8601String(),
          },
      ],
    };
  }

  void _showNoticeFor(String id, String message) {
    final entry = _sessions[id];
    if (entry == null) return;
    entry.error = message;
    if (mounted && _activeSessionId == id) _workspaceRevision.value++;
  }

  void _createStartupError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  List<MudWorkspaceSession> _workspaceSessions() {
    return [
      for (final entry in _sessions.values)
        entry.tracker.buildSummary(
          snapshot: entry.snapshot,
          phase: entry.phase,
          active: entry.id == _activeSessionId,
          error: entry.error,
        ),
    ];
  }

  MudRemoteUiSnapshot _remoteSnapshot() {
    return MudRemoteUiSnapshot(
      running: _remote.isRunning,
      info: _remote.info,
      clients: [
        for (final c in _remote.clients)
          MudRemoteClientStatus(
            id: c.id,
            address: c.address,
            connectedAt: c.connectedAt,
          ),
      ],
      lastError: _remoteError,
    );
  }

  MudWorkspaceActions _buildActions() {
    return MudWorkspaceActions(
      onSelectSession: (id) => _activateSession(id, preserveUserMode: true),
      onCloseSession: (id) => unawaited(_closeSession(id)),
      onReconnectSession: (id) {
        final entry = _sessions[id];
        if (entry != null) unawaited(_connectEntry(entry));
      },
      onDisconnectSession: (id) {
        final entry = _sessions[id];
        if (entry != null) unawaited(_disconnectEntry(entry));
      },
      onSelectProfile: (profile) =>
          unawaited(_selectProfile(profile, preserveUserMode: true)),
      onEnterProfile: (profile, credentials) async {
        await _enterFromPortal(profile, credentials);
      },
      onNewSessionForProfile: (profile) => unawaited(
        _selectProfile(profile, newSession: true, preserveUserMode: true),
      ),
      onImportProfileJson: (jsonText) async {
        try {
          final profile = _catalog.decodeUserJson(jsonText);
          if (!mounted) return null;
          setState(() {
            _profiles = [
              ..._profiles.where((p) => p.id != profile.id),
              profile,
            ];
          });
          unawaited(saveMudUserProfiles(_profiles));
          // 旧梦 ANSI 适配包本身只有解析规则，没有连接地址。导入后留在
          // 入口，让用户先填写区服主机和端口，再进入工作台。
          if (profile.metadata['endpointRequired'] != true) {
            await _selectProfile(profile, preserveUserMode: true);
          }
          return null;
        } catch (error) {
          return '$error';
        }
      },
      onSaveProfile: (profile) {
        setState(() {
          _profiles = [..._profiles.where((p) => p.id != profile.id), profile];
        });
        unawaited(saveMudUserProfiles(_profiles));
      },
      onDeleteProfile: (profileId) {
        setState(() {
          _profiles = _profiles.where((p) => p.id != profileId).toList();
        });
        unawaited(saveMudUserProfiles(_profiles));
      },
      onTestProfile: (profile) async {
        final validation = validateMudServerProfile(profile);
        if (!validation.isValid) return validation.format();
        if (profile.transport == MudTransportKind.simulator) {
          return '${validation.format()}\n模拟线路可用，无需网络连接。';
        }
        final probe = MudSessionEngine(profile);
        try {
          await probe
              .connect(sendConnectCommands: false)
              .timeout(const Duration(seconds: 5));
          await probe.close();
          return '${validation.format()}\n网络握手成功：${profile.endpoint.host}:${profile.endpoint.port}';
        } catch (error) {
          return '${validation.format()}\n网络握手失败：$error';
        } finally {
          await probe.dispose();
        }
      },
      onSettingsChanged: _updateSettings,
      onCheckUpdate: _checkForUpdates,
      onDownloadUpdate: (info) async {
        try {
          return await _updateService.download(info);
        } catch (error) {
          return null;
        }
      },
      onClearTerminal: () {
        final entry = _activeSession;
        if (entry == null) return;
        entry.engine.clearTerminal();
      },
      onClearChat: () {
        final entry = _activeSession;
        if (entry == null) return;
        entry.snapshot = MudSnapshot(
          attributes: entry.snapshot.attributes,
          inventory: entry.snapshot.inventory,
          chats: const [],
          popups: entry.snapshot.popups,
          quickCommands: entry.snapshot.quickCommands,
          terminalLines: entry.snapshot.terminalLines,
          terminalPending: entry.snapshot.terminalPending,
          events: entry.snapshot.events,
          room: entry.snapshot.room,
          roomEntities: entry.snapshot.roomEntities,
          catalogs: entry.snapshot.catalogs,
          mapData: entry.snapshot.mapData,
          revision: entry.snapshot.revision + 1,
        );
        _workspaceRevision.value++;
      },
      onClearLogs: () => _activeSession?.tracker.clearLogs(),
      onClearDiagnostics: () {
        final entry = _activeSession;
        if (entry == null) return;
        entry.engine.clearDiagnostics();
        entry.diagnostics = const [];
        if (mounted) _workspaceRevision.value++;
      },
      onClearReplay: () {
        final entry = _activeSession;
        if (entry == null) return;
        entry.replay.clear();
        _workspaceRevision.value++;
      },
      onToggleRule: (ruleId, enabled) {
        final entry = _activeSession;
        if (entry == null) return;
        entry.tracker.toggleRule(ruleId, enabled);
        _persistRuntimeProfile(entry, automations: entry.tracker.rules);
        unawaited(_rebuildAutomation(entry));
      },
      onSaveRule: (rule) {
        final entry = _activeSession;
        if (entry == null) return;
        entry.tracker.upsertRule(rule);
        _persistRuntimeProfile(entry, automations: entry.tracker.rules);
        unawaited(_rebuildAutomation(entry));
      },
      onDeleteRule: (ruleId) {
        final entry = _activeSession;
        if (entry == null) return;
        entry.tracker.deleteRule(ruleId);
        _persistRuntimeProfile(entry, automations: entry.tracker.rules);
        unawaited(_rebuildAutomation(entry));
      },
      onStartRobot: (id) => _activeSession?.tracker.startRobot(id),
      onPauseRobot: (id) => _activeSession?.tracker.pauseRobot(id),
      onStopRobot: (id) => _activeSession?.tracker.stopRobot(id),
      onSaveRobot: (plan) {
        final entry = _activeSession;
        if (entry == null) return;
        entry.tracker.upsertRobot(plan);
        unawaited(
          saveMudUserRobots(entry.profile.id, entry.tracker.view.robots),
        );
      },
      onDeleteRobot: (id) {
        final entry = _activeSession;
        if (entry == null) return;
        entry.tracker.deleteRobot(id);
        unawaited(
          saveMudUserRobots(entry.profile.id, entry.tracker.view.robots),
        );
      },
      onTogglePlugin: (pluginId, enabled) async {
        final entry = _activeSession;
        if (entry == null) return;
        final rec = entry.tracker.view.plugins
            .cast<MudPluginRecord?>()
            .firstWhere(
              (p) => p?.definition.id == pluginId,
              orElse: () => null,
            );
        if (rec == null) return;
        if (!enabled) {
          await entry.plugins.unload(pluginId);
          entry.tracker.upsertPluginRecord(
            rec.copyWith(
              definition: rec.definition.copyWith(
                source: rec.definition.source ?? rec.sourcePreview,
                enabled: false,
              ),
              status: MudPluginStatus.disabled,
            ),
          );
          entry.tracker.markPluginStatus(pluginId, MudPluginStatus.disabled);
          _persistRuntimeProfile(
            entry,
            plugins: [
              for (final item in entry.tracker.view.plugins) item.definition,
            ],
          );
          return;
        }
        try {
          var source = rec.sourcePreview;
          if (source.trim().isEmpty && rec.definition.asset != null) {
            source = await rootBundle.loadString(rec.definition.asset!);
          }
          if (source.trim().isEmpty) {
            throw StateError('插件源码为空');
          }
          final definition = rec.definition.copyWith(
            source: source,
            enabled: true,
          );
          await entry.plugins.load(definition, source: source);
          entry.tracker.upsertPluginRecord(
            rec.copyWith(
              definition: definition,
              status: MudPluginStatus.enabled,
              sourcePreview: source,
              clearError: true,
            ),
          );
          entry.tracker.markPluginStatus(pluginId, MudPluginStatus.enabled);
          _persistRuntimeProfile(
            entry,
            plugins: [
              for (final item in entry.tracker.view.plugins) item.definition,
            ],
          );
        } catch (error) {
          entry.tracker.markPluginStatus(
            pluginId,
            MudPluginStatus.error,
            error: '$error',
          );
        }
      },
      onSavePluginConfig: (pluginId, cfg) async {
        final entry = _activeSession;
        if (entry == null) return '没有可用会话';
        final rec = entry.tracker.view.plugins
            .cast<MudPluginRecord?>()
            .firstWhere(
              (p) => p?.definition.id == pluginId,
              orElse: () => null,
            );
        if (rec == null) return '插件不存在';
        final source = rec.sourcePreview.trim().isNotEmpty
            ? rec.sourcePreview
            : rec.definition.source ??
                  (rec.definition.asset == null
                      ? ''
                      : await rootBundle.loadString(rec.definition.asset!));
        if (source.trim().isEmpty) return '插件源码为空';
        final definition = rec.definition.copyWith(
          source: source,
          cfg: Map.unmodifiable(cfg),
        );
        try {
          if (rec.status == MudPluginStatus.disabled) {
            entry.tracker.upsertPluginRecord(
              rec.copyWith(definition: definition),
            );
            _persistRuntimeProfile(
              entry,
              plugins: [
                for (final item in entry.tracker.view.plugins) item.definition,
              ],
            );
            return null;
          }
          await entry.plugins.load(definition, source: source);
          entry.tracker.upsertPluginRecord(
            rec.copyWith(
              definition: definition,
              sourcePreview: source,
              status: MudPluginStatus.enabled,
              clearError: true,
            ),
          );
          entry.tracker.markPluginStatus(pluginId, MudPluginStatus.enabled);
          _persistRuntimeProfile(
            entry,
            plugins: [
              for (final item in entry.tracker.view.plugins) item.definition,
            ],
          );
          return null;
        } catch (error) {
          entry.tracker.markPluginStatus(
            pluginId,
            MudPluginStatus.error,
            error: '$error',
          );
          return '$error';
        }
      },
      onImportPlugin: (def, source) async {
        final entry = _activeSession;
        if (entry == null) return '没有可用会话';
        entry.tracker.upsertPluginRecord(
          MudPluginRecord(
            definition: def.copyWith(source: source),
            status: MudPluginStatus.loading,
            sourcePreview: source,
          ),
        );
        try {
          final definition = entry.tracker.view.plugins
              .firstWhere((item) => item.definition.id == def.id)
              .definition;
          await entry.plugins.load(definition, source: source);
          entry.tracker.markPluginStatus(def.id, MudPluginStatus.enabled);
          _persistRuntimeProfile(
            entry,
            plugins: [
              for (final item in entry.tracker.view.plugins) item.definition,
            ],
          );
          return null;
        } catch (error) {
          entry.tracker.markPluginStatus(
            def.id,
            MudPluginStatus.error,
            error: '$error',
          );
          return '$error';
        }
      },
      onDeletePlugin: (id) {
        final entry = _activeSession;
        if (entry == null) return;
        unawaited(entry.plugins.unload(id));
        entry.tracker.removePluginRecord(id);
        _persistRuntimeProfile(
          entry,
          plugins: [
            for (final item in entry.tracker.view.plugins) item.definition,
          ],
        );
      },
      onSaveVariable: (variable) {
        final entry = _activeSession;
        if (entry == null) return;
        entry.tracker.setVariable(
          variable.key,
          variable.value,
          type: variable.type,
          scope: variable.scope,
        );
        _queueRefresh(entry);
      },
      onDeleteVariable: (key) {
        final entry = _activeSession;
        if (entry == null) return;
        entry.tracker.removeVariable(key);
        _queueRefresh(entry);
      },
      onGpsLocate: () => unawaited(_dispatchCommand('look')),
      onImportGpsMap: (source) async {
        final entry = _activeSession;
        if (entry == null) return '请先连接区服，再导入对应地图。';
        try {
          final map = MudV4GpsMap.decode(source);
          final worldKey = _gpsWorldKey(entry.profile);
          if (map.worldKey != worldKey) {
            return '地图世界编号不匹配。当前区服需要 $worldKey，文件声明为 ${map.worldKey}。';
          }
          await saveMudGpsMapSource(worldKey, source);
          _gpsV4MapCache.remove(entry.profile.id);
          entry.tracker.setV4Map(map);
          _queueRefresh(entry);
          return null;
        } on Object catch (error) {
          return 'GPS V4 地图无效：$error';
        }
      },
      onGpsNavigate: (roomId) => _activeSession?.tracker.navigateToRoom(roomId),
      onGpsStop: () => _activeSession?.tracker.stopNavigation(),
      onStartRemote: () async {
        try {
          _remoteError = null;
          final info = await _remote.start();
          if (mounted) setState(() {});
          return info;
        } catch (error) {
          _remoteError = '远程访问启动失败：$error';
          if (mounted) setState(() {});
          return null;
        }
      },
      onStopRemote: () async {
        await _remote.stop();
        if (mounted) setState(() {});
      },
      onRefreshRemoteToken: () async {
        final info = await _remote.refreshToken();
        if (mounted) setState(() {});
        return info;
      },
      onDisconnectRemoteClients: () async {
        await _remote.disconnectAllClients();
        if (mounted) setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = switch (_theme) {
      MudTerminalTheme.jiumengDark ||
      MudTerminalTheme.classic ||
      MudTerminalTheme.compact => true,
      _ => false,
    };
    final scheme = ColorScheme.fromSeed(
      seedColor:
          _theme == MudTerminalTheme.jiumeng ||
              _theme == MudTerminalTheme.jiumengDark
          ? const Color(0xffb33a2b)
          : const Color(0xff315f58),
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    final shape3 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(3),
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '旧梦',
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(shape: shape3),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(shape: shape3),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(shape: shape3),
        ),
        chipTheme: ChipThemeData(shape: shape3),
      ),
      home: Scaffold(
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ValueListenableBuilder<int>(
                valueListenable: _workspaceRevision,
                builder: (context, _, _) {
                  final current = _activeSession;
                  if (_portalVisible && current == null) {
                    return MudRealmPortal(
                      profiles: _profiles,
                      palette: MudChromePalette.from(context, _theme),
                      onEnter: _enterFromPortal,
                      onDemo: _enterDemoFromPortal,
                      onAccountLogin: _loginAccount,
                      onAccountPage: _loadAccountPage,
                      onAccountRegister: _registerAccount,
                      onLoadRememberedAccount: loadMudRememberedAccount,
                      onSaveRememberedAccount:
                          ({
                            required account,
                            required passcode,
                            required remember,
                          }) => saveMudRememberedAccount(
                            account: account,
                            passcode: passcode,
                            remember: remember,
                          ),
                      onSaveProfile: (profile) {
                        setState(() {
                          _profiles = [
                            ..._profiles.where((item) => item.id != profile.id),
                            profile,
                          ];
                        });
                        unawaited(saveMudUserProfiles(_profiles));
                      },
                      onDeleteProfile: (profileId) {
                        setState(() {
                          _profiles = _profiles
                              .where((item) => item.id != profileId)
                              .toList(growable: false);
                        });
                        unawaited(saveMudUserProfiles(_profiles));
                      },
                      onToggleTheme: _toggleEntryTheme,
                      onImportProfile: (jsonText) async {
                        final error = await _buildActions().onImportProfileJson
                            ?.call(jsonText);
                        return error;
                      },
                    );
                  }
                  if (current?.needsCharacterName == true) {
                    return MudCharacterEntry(
                      palette: MudChromePalette.from(context, _theme),
                      onSubmit: (name, {required female}) =>
                          _submitCharacterName(current!, name, female: female),
                      onCancel: () =>
                          unawaited(_cancelCharacterEntry(current!)),
                    );
                  }
                  return MudV2Workspace(
                    snapshot: current?.snapshot ?? const MudSnapshot(),
                    profile: current?.profile,
                    profiles: _profiles,
                    phase: current?.phase ?? MudSessionPhase.idle,
                    mode: _mode,
                    theme: _theme,
                    settings: _settings,
                    runtime: current == null
                        ? const MudSessionRuntimeView()
                        : current.tracker.view.copyWith(
                            replay: current.replay.snapshot(),
                          ),
                    diagnostics: current?.diagnostics ?? const [],
                    remote: _remoteSnapshot(),
                    update: _updateInfo,
                    actions: _buildActions(),
                    error: current?.error,
                    sessions: _workspaceSessions(),
                    onCommand: (command) =>
                        unawaited(_dispatchCommand(command)),
                    onConnect: current == null
                        ? null
                        : () => unawaited(_connectEntry(current)),
                    onDisconnect: current == null
                        ? null
                        : () => unawaited(_disconnectEntry(current)),
                    onModeChanged: (mode) => setState(() => _mode = mode),
                    onThemeChanged: (theme) {
                      setState(() => _theme = theme);
                      _updateSettings(_settings.copyWith(defaultTheme: theme));
                    },
                  );
                },
              ),
      ),
    );
  }
}
