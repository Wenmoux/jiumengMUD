import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'events.dart';
import 'session.dart';
import 'ui/mud_v2_workspace.dart';
import 'protocol.dart';

class JiumengV2App extends StatefulWidget {
  const JiumengV2App({super.key});

  @override
  State<JiumengV2App> createState() => _JiumengV2AppState();
}

class _JiumengV2AppState extends State<JiumengV2App> {
  MudServerProfile? _profile;
  MudSessionEngine? _engine;
  MudViewMode _mode = MudViewMode.workbench;
  MudSnapshot _snapshot = const MudSnapshot();
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadProfile());
  }

  Future<void> _loadProfile() async {
    try {
      final source = await rootBundle.loadString(
        'assets/ansi-adapters/jiumeng-v2-example.json',
      );
      final profile = MudServerProfile.decode(source);
      final engine = MudSessionEngine(profile);
      engine.feed(engine.encodeCommand('旧梦 V2 通用框架已启动'));
      engine.feed(engine.encodeCommand('气血：100 / 100'));
      engine.feed(engine.encodeCommand('青锋剑 (sword) × 1'));
      engine.feed(engine.encodeCommand('[江湖] 系统：配置驱动解析已就绪'));
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _engine = engine;
        _mode = profile.viewMode;
        _snapshot = engine.snapshot;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  @override
  void dispose() {
    unawaited(_engine?.dispose());
    super.dispose();
  }

  void _sendCommand(String command) {
    final engine = _engine;
    if (engine == null) return;
    engine.feed(engine.encodeCommand('> $command'));
    switch (command) {
      case 'score':
      case 'status':
        engine.feed(engine.encodeCommand('气血：100 / 100'));
      case 'inventory':
      case 'i':
        engine.feed(engine.encodeCommand('青锋剑 (sword) × 1'));
      default:
        break;
    }
    setState(() => _snapshot = engine.snapshot);
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final engine = _engine;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '旧梦 V2',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff315f58)),
        useMaterial3: true,
      ),
      home: Scaffold(
        appBar: AppBar(
          title: Text(profile == null ? '旧梦 V2' : profile.name),
          actions: [
            if (profile != null)
              PopupMenuButton<MudViewMode>(
                initialValue: _mode,
                onSelected: (mode) => setState(() => _mode = mode),
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: MudViewMode.workbench,
                    child: Text('工作台模式'),
                  ),
                  PopupMenuItem(
                    value: MudViewMode.terminal,
                    child: Text('终端模式'),
                  ),
                ],
              ),
          ],
        ),
        body: engine == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Text(_error!),
              )
            : MudV2Workspace(
                snapshot: _snapshot,
                mode: _mode,
                onCommand: _sendCommand,
              ),
      ),
    );
  }
}
