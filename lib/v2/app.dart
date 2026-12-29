import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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

class _JiumengV2AppState extends State<JiumengV2App> {
  final _catalog = const MudProfileCatalog();
  final _registry = MudSessionRegistry();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  late final MudRemoteAccessService _remote;
  List<MudServerProfile> _profiles = const [];
  MudServerProfile? _profile;
  MudSessionEngine? _engine;
  MudAutomationEngine? _automation;
  MudPluginManager? _plugins;
  MudSnapshot _snapshot = const MudSnapshot();
  MudSessionPhase _phase = MudSessionPhase.idle;
  MudViewMode _mode = MudViewMode.workbench;
  MudTerminalTheme _theme = MudTerminalTheme.clean;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _remote = createMudRemoteAccessService(_registry);
    unawaited(_loadProfiles());
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_automation?.dispose());
    unawaited(_engine?.dispose());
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
        _error = '$error';
      });
    }
  }

  Future<void> _selectProfile(MudServerProfile profile) async {
    await _disconnect();
    final engine = MudSessionEngine(profile);
    final automation = MudAutomationEngine(
      rules: profile.automations,
      send: engine.sendCommand,
      notice: _showNotice,
    );
    final plugins = MudPluginManager(
      host: MudPluginHost(
        sendCommand: engine.sendCommand,
        readValue: _readPluginValue,
        notice: _showNotice,
      ),
    );
    _cancelSubscriptions();
    _engine = engine;
    _automation = automation;
    _plugins = plugins;
    _profile = profile;
    _snapshot = const MudSnapshot();
    _phase = engine.phase;
    _mode = profile.viewMode;
    _theme = profile.terminalTheme;
    _error = null;
    await _registry.add(profile.id, engine);

    _subscriptions.add(
      engine.frames.listen((frame) {
        if (!mounted || _engine != engine) return;
        setState(() => _snapshot = frame.snapshot);
        unawaited(automation.onFrame(frame));
        unawaited(plugins.onFrame(frame));
      }),
    );
    _subscriptions.add(
      engine.phases.listen((phase) {
        if (!mounted || _engine != engine) return;
        setState(() => _phase = phase);
      }),
    );
    _subscriptions.add(
      engine.errors.listen((error) {
        if (!mounted || _engine != engine) return;
        setState(() => _error = '$error');
      }),
    );
    automation.start();
    await _loadPlugins(profile, plugins);
    if (mounted) setState(() {});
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
    final engine = _engine;
    final profile = _profile;
    if (engine == null || profile == null) return;
    setState(() => _error = null);
    try {
      if (profile.transport == MudTransportKind.simulator) {
        final simulator = MudSimulatorTransport(onSend: _simulateCommand);
        await engine.connect(transport: simulator);
        engine.feedText('旧梦 V2 模拟线路已连接\n气血：100 / 100\n青锋剑 (sword) × 1\n');
      } else {
        await engine.connect();
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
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
    await _automation?.dispose();
    _automation = null;
    final profileId = _profile?.id;
    if (profileId != null) await _registry.remove(profileId);
    final engine = _engine;
    _engine = null;
    _cancelSubscriptions();
    if (engine != null) await engine.dispose();
    if (mounted) {
      setState(() {
        _phase = MudSessionPhase.idle;
        _snapshot = const MudSnapshot();
      });
    }
  }

  Future<void> _dispatchCommand(String command) async {
    final engine = _engine;
    if (engine == null) return;
    final automation = _automation;
    if (automation != null && await automation.interceptCommand(command)) {
      return;
    }
    engine.appendLocalText('> $command');
    try {
      await engine.sendCommand(command);
    } catch (error) {
      _showNotice('$error');
    }
  }

  void _cancelSubscriptions() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  String? _readPluginValue(String key) {
    if (key == 'room.name') return _snapshot.room?.name;
    return _snapshot.attributes[key];
  }

  void _showNotice(String message) {
    if (!mounted) return;
    setState(() => _error = message);
  }

  Future<void> _showProfiles() async {
    final selected = await showModalBottomSheet<MudServerProfile>(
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
                selected: profile.id == _profile?.id,
                onTap: () => Navigator.of(context).pop(profile),
              ),
            ListTile(
              leading: const Icon(Icons.code),
              title: const Text('粘贴 JSON 配置'),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(_showJsonProfileDialog());
              },
            ),
          ],
        ),
      ),
    );
    if (selected != null) await _selectProfile(selected);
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
              child: const Text('载入'),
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
    final profile = _profile;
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
              title: Text('机器人和插件'),
              subtitle: Text('每个会话独立运行，事件按队列串行投递'),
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
                'Lua 入口使用 on_frame(line)。\n'
                'mud_send(command) 发送命令。\n'
                'mud_get(key) 读取属性。\n'
                'mud_log(message) 写入客户端提示。',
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
              child: const Text('关闭'),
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
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '旧梦 V2',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff315f58)),
        useMaterial3: true,
      ),
      home: Scaffold(
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : MudV2Workspace(
                snapshot: _snapshot,
                profile: _profile,
                phase: _phase,
                mode: _mode,
                theme: _theme,
                error: _error,
                onCommand: (command) => unawaited(_dispatchCommand(command)),
                onConnect: () => unawaited(_connect()),
                onDisconnect: () => unawaited(_disconnect()),
                onModeChanged: (mode) => setState(() => _mode = mode),
                onThemeChanged: (theme) => setState(() => _theme = theme),
                onOpenPlugins: () => unawaited(_showPlugins()),
                onOpenProfiles: () => unawaited(_showProfiles()),
                onOpenRemote: () => unawaited(_showRemote()),
              ),
      ),
    );
  }
}
