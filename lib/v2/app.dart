import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'automation.dart';
import 'catalog.dart';
import 'events.dart';
import 'plugins.dart';
import 'protocol.dart';
import 'remote.dart';
import 'session.dart';
import 'transport.dart';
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
  });

  final String id;
  final MudServerProfile profile;
  final MudSessionEngine engine;
  final MudAutomationEngine automation;
  late final MudPluginManager plugins;
  final subscriptions = <StreamSubscription<dynamic>>[];
  MudSnapshot snapshot = const MudSnapshot();
  MudSessionPhase phase = MudSessionPhase.idle;
  String? error;
  bool refreshQueued = false;
  bool popupShowing = false;
  final shownPopupIds = <String>{};

  Future<void> disposeRuntime() async {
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
  final _registry = MudSessionRegistry();
  late final MudRemoteAccessService _remote;
  List<MudServerProfile> _profiles = const [];
  final _sessions = <String, _MudSessionEntry>{};
  String? _activeSessionId;
  var _sessionSequence = 0;
  MudViewMode _mode = MudViewMode.jiumeng;
  MudTerminalTheme _theme = MudTerminalTheme.jiumeng;
  bool _loading = true;

  _MudSessionEntry? get _activeSession =>
      _activeSessionId == null ? null : _sessions[_activeSessionId];

  @override
  void initState() {
    super.initState();
    _remote = createMudRemoteAccessService(_registry);
    unawaited(_loadProfiles());
  }

  @override
  void dispose() {
    for (final session in _sessions.values) {
      unawaited(session.disposeRuntime());
    }
    unawaited(_remote.stop());
    unawaited(_registry.dispose());
    super.dispose();
  }

  Future<void> _loadProfiles() async {
    try {
      final profiles = await _catalog.loadBuiltIns();
      if (!mounted) return;
      setState(() {
        _profiles = profiles;
        _loading = false;
      });
      if (profiles.isNotEmpty) await _selectProfile(profiles.first);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
      _createStartupError('$error');
    }
  }

  Future<void> _selectProfile(
    MudServerProfile profile, {
    bool newSession = false,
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
        _activateSession(existing.id);
        return;
      }
    }
    final sessionId = _newSessionId(profile.id);
    final engine = MudSessionEngine(profile);
    final automation = MudAutomationEngine(
      rules: profile.automations,
      send: engine.sendCommand,
      notice: (message) => _showNoticeFor(sessionId, message),
    );
    final entry = _MudSessionEntry(
      id: sessionId,
      profile: profile,
      engine: engine,
      automation: automation,
    );
    final plugins = MudPluginManager(
      host: MudPluginHost(
        sendCommand: engine.sendCommand,
        readValue: (key) => _readPluginValue(entry, key),
        notice: (message) => _showNoticeFor(sessionId, message),
      ),
    );
    entry.plugins = plugins;
    _sessions[sessionId] = entry;
    _activeSessionId = sessionId;
    _mode = profile.viewMode;
    _theme = profile.terminalTheme;
    await _registry.add(sessionId, engine);

    entry.subscriptions.add(
      engine.frames.listen((frame) {
        entry.snapshot = frame.snapshot;
        unawaited(automation.onFrame(frame));
        unawaited(plugins.onFrame(frame));
        _queueActiveRefresh(entry);
        _queuePendingPopup(entry);
      }),
    );
    entry.subscriptions.add(
      engine.phases.listen((phase) {
        entry.phase = phase;
        _queueActiveRefresh(entry);
      }),
    );
    entry.subscriptions.add(
      engine.errors.listen((error) {
        entry.error = '$error';
        _queueActiveRefresh(entry);
      }),
    );
    automation.start();
    await _loadPlugins(profile, plugins);
    _activateSession(sessionId);
  }

  String _newSessionId(String profileId) {
    var id = profileId;
    while (_sessions.containsKey(id)) {
      _sessionSequence++;
      id = '$profileId#$_sessionSequence';
    }
    return id;
  }

  void _activateSession(String id) {
    final session = _sessions[id];
    if (session == null) return;
    _activeSessionId = id;
    _mode = session.profile.viewMode;
    _theme = session.profile.terminalTheme;
    if (mounted) setState(() {});
  }

  void _queueActiveRefresh(_MudSessionEntry entry) {
    if (!mounted || _activeSessionId != entry.id || entry.refreshQueued) return;
    entry.refreshQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      entry.refreshQueued = false;
      if (mounted && _activeSessionId == entry.id) setState(() {});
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
    final popup = pending!;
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
    final command = await showDialog<MudCommand>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(popup.title),
        content: SingleChildScrollView(child: Text(popup.text)),
        actions: [
          for (final action in popup.actions)
            TextButton(
              onPressed: () => Navigator.of(context).pop(action),
              child: Text(action.label),
            ),
          if (popup.actions.isEmpty)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
        ],
      ),
    );
    if (command != null && command.command.trim().isNotEmpty) {
      await _dispatchCommand(command.command);
    }
  }

  Future<void> _loadPlugins(
    MudServerProfile profile,
    MudPluginManager plugins,
  ) async {
    for (final definition in profile.plugins) {
      try {
        final source =
            definition.source ??
            (definition.asset == null
                ? null
                : await rootBundle.loadString(definition.asset!));
        if (source == null || source.trim().isEmpty) continue;
        await plugins.load(definition, source: source);
      } catch (error) {
        _showNotice('插件 ${definition.name} 加载失败：$error');
      }
    }
  }

  Future<void> _connect() async {
    final entry = _activeSession;
    if (entry == null) return;
    entry.error = null;
    if (mounted) setState(() {});
    try {
      if (entry.profile.transport == MudTransportKind.simulator) {
        final simulator = MudSimulatorTransport(onSend: _simulateCommand);
        await entry.engine.connect(transport: simulator);
        entry.engine.feedText('旧梦 V2 模拟线路已连接\n气血：100 / 100\n青锋剑 (sword) × 1\n');
      } else {
        await entry.engine.connect();
      }
    } catch (error) {
      entry.error = '$error';
      if (mounted) setState(() {});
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

  Future<void> _disconnect() async {
    final entry = _activeSession;
    if (entry == null) return;
    await entry.engine.close();
    entry.snapshot = const MudSnapshot();
    if (mounted) setState(() {});
  }

  Future<void> _closeSession(String id) async {
    final entry = _sessions.remove(id);
    if (entry == null) return;
    await entry.disposeRuntime();
    await _registry.remove(id);
    if (_activeSessionId == id) {
      _activeSessionId = _sessions.isEmpty ? null : _sessions.keys.first;
      final next = _activeSession;
      if (next != null) {
        _mode = next.profile.viewMode;
        _theme = next.profile.terminalTheme;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _dispatchCommand(String command) async {
    final entry = _activeSession;
    if (entry == null) return;
    final automation = entry.automation;
    if (await automation.interceptCommand(command)) {
      return;
    }
    if (await entry.plugins.interceptCommand(command)) {
      return;
    }
    entry.engine.appendLocalText('> $command');
    try {
      await entry.engine.sendCommand(command);
    } catch (error) {
      _showNotice('$error');
    }
  }

  String? _readPluginValue(_MudSessionEntry entry, String key) {
    if (key == 'room.name') return entry.snapshot.room?.name;
    return entry.snapshot.attributes[key];
  }

  void _showNoticeFor(String id, String message) {
    final entry = _sessions[id];
    if (entry == null) return;
    entry.error = message;
    if (mounted && _activeSessionId == id) setState(() {});
  }

  void _showNotice(String message) {
    final entry = _activeSession;
    if (entry != null) {
      _showNoticeFor(entry.id, message);
    }
  }

  void _createStartupError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  List<MudWorkspaceSession> _workspaceSessions() {
    return [
      for (final entry in _sessions.values)
        MudWorkspaceSession(
          id: entry.id,
          name: entry.profile.name,
          phase: entry.phase,
          active: entry.id == _activeSessionId,
        ),
    ];
  }

  Future<void> _showSessions() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final entry in _sessions.values)
              ListTile(
                leading: Icon(
                  entry.phase == MudSessionPhase.connected
                      ? Icons.circle
                      : Icons.circle_outlined,
                  color: entry.phase == MudSessionPhase.connected
                      ? Colors.green
                      : null,
                  size: 14,
                ),
                title: Text(entry.profile.name),
                subtitle: Text('${entry.id} · ${entry.phase.name}'),
                selected: entry.id == _activeSessionId,
                onTap: () {
                  Navigator.of(context).pop();
                  _activateSession(entry.id);
                },
                trailing: IconButton(
                  tooltip: '关闭会话',
                  onPressed: () {
                    Navigator.of(context).pop();
                    unawaited(_closeSession(entry.id));
                  },
                  icon: const Icon(Icons.close),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showProfiles() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final profile in _profiles)
              ListTile(
                leading: Icon(
                  profile.transport == MudTransportKind.simulator
                      ? Icons.science_outlined
                      : Icons.dns_outlined,
                ),
                title: Text(profile.name),
                subtitle: Text(
                  '${profile.protocol.name.toUpperCase()} · ${profile.encoding.name}',
                ),
                selected: profile.id == _activeSession?.profile.id,
                onTap: () {
                  Navigator.of(context).pop();
                  unawaited(_selectProfile(profile));
                },
                trailing: IconButton(
                  tooltip: '新建会话',
                  onPressed: () {
                    Navigator.of(context).pop();
                    unawaited(_selectProfile(profile, newSession: true));
                  },
                  icon: const Icon(Icons.add),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.code),
              title: const Text('导入区服配置'),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(_showJsonProfileDialog());
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showJsonProfileDialog() async {
    final controller = TextEditingController();
    try {
      final source = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('导入区服 JSON'),
          content: SizedBox(
            width: 600,
            child: TextField(
              controller: controller,
              minLines: 12,
              maxLines: 20,
              decoration: const InputDecoration(
                hintText: '{"id":"...","host":"...","port":4000}',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('导入配置'),
            ),
          ],
        ),
      );
      if (source == null || source.trim().isEmpty) return;
      final profile = _catalog.decodeUserJson(source);
      if (!mounted) return;
      setState(() {
        _profiles = [
          ..._profiles.where((item) => item.id != profile.id),
          profile,
        ];
      });
      await _selectProfile(profile);
    } catch (error) {
      _showNotice('区服 JSON 无效：$error');
    } finally {
      controller.dispose();
    }
  }

  Future<void> _showPlugins() async {
    final profile = _activeSession?.profile;
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const ListTile(
              leading: Icon(Icons.extension_outlined),
              title: Text('自动化'),
              subtitle: Text('Lua 插件与正则触发器按会话独立运行'),
            ),
            ListTile(
              title: const Text('Lua 插件'),
              trailing: Text('${profile?.plugins.length ?? 0} 个'),
            ),
            ListTile(
              title: const Text('正则触发器'),
              trailing: Text('${profile?.automations.length ?? 0} 个'),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Lua 支持 on_load、on_frame、on_event、on_command、on_unload。\n'
                'mud_send、mud_get、mud_log、mud_timer 可直接调用。',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRemote() async {
    if (!mounted) return;
    try {
      final info = _remote.isRunning ? _remote.info : await _remote.start();
      if (!mounted || info == null) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('远程访问'),
          content: SelectableText(
            '本地地址\n${info.localUrl}\n\n'
            '公开地址\n${info.publicUrl ?? '等待 cloudflared 或未安装 cloudflared'}',
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await _remote.stop();
                if (context.mounted) Navigator.of(context).pop();
              },
              child: const Text('停止远程访问'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('完成'),
            ),
          ],
        ),
      );
    } catch (error) {
      _showNotice('远程访问启动失败：$error');
    }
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
          ? const Color(0xffad4438)
          : const Color(0xff315f58),
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '旧梦 V2',
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      home: Scaffold(
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : MudV2Workspace(
                snapshot: _activeSession?.snapshot ?? const MudSnapshot(),
                profile: _activeSession?.profile,
                phase: _activeSession?.phase ?? MudSessionPhase.idle,
                mode: _mode,
                theme: _theme,
                error: _activeSession?.error,
                sessions: _workspaceSessions(),
                onCommand: (command) => unawaited(_dispatchCommand(command)),
                onConnect: () => unawaited(_connect()),
                onDisconnect: () => unawaited(_disconnect()),
                onModeChanged: (mode) => setState(() => _mode = mode),
                onThemeChanged: (theme) => setState(() => _theme = theme),
                onOpenPlugins: () => unawaited(_showPlugins()),
                onOpenProfiles: () => unawaited(_showProfiles()),
                onOpenSessions: () => unawaited(_showSessions()),
                onOpenRemote: () => unawaited(_showRemote()),
              ),
      ),
    );
  }
}
