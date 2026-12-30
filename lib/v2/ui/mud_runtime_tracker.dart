/*
 * [INPUT]: MudFrame、命令发送记录、机器人计划、插件事件与连接阶段。
 * [OUTPUT]: 每个会话独立的命令历史、分类运行日志、GPS 动态路网、机器人执行器与战报指标。
 * [POS]: 会话级 UI 运行态聚合层，避免单条日志或副号更新牵动整个工作台重建。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../chronicle.dart';
import '../events.dart';
import '../protocol.dart';
import '../regex.dart';
import '../session.dart';
import '../gps_v4.dart';
import 'mud_ui_models.dart';

class _CachedTrackerPattern {
  const _CachedTrackerPattern(this.source, this.expression);

  final String source;
  final RegExp? expression;
}

class MudSessionRuntimeTracker {
  MudSessionRuntimeTracker({
    required this.sessionId,
    required this.profile,
    required this.sendCommand,
    this.chronicle,
    this.onUpdated,
    List<MudRobotPlan> robots = const [],
    MudV4GpsMap? v4Map,
    String? v4MapSource,
  }) : _v4Map = v4Map ?? _decodeV4Map(v4MapSource),
       _rules = List<MudAutomationRule>.from(profile.automations),
       _plugins = [
         for (final def in profile.plugins)
           MudPluginRecord(
             definition: def,
             status: def.enabled
                 ? MudPluginStatus.loading
                 : MudPluginStatus.disabled,
             sourcePreview: def.source ?? def.asset ?? '',
           ),
       ],
       _robots = List<MudRobotPlan>.from(robots);

  final String sessionId;
  final MudServerProfile profile;
  final Future<void> Function(String command) sendCommand;
  final MudChronicleStore? chronicle;
  final VoidCallback? onUpdated;

  MudV4GpsMap? _v4Map;
  final List<String> _commandHistory = [];
  final List<MudAutomationRule> _rules;
  final Map<String, int> _triggerHits = {};
  final List<MudRobotPlan> _robots;
  final List<MudPluginRecord> _plugins;
  final List<MudRuntimeLogEntry> _logs = [];
  final Map<String, MudRuntimeVariable> _variables = {};
  final Map<String, MudGpsNode> _gpsNodes = {};
  final Map<String, int> _topCommands = {};
  final Map<String, Timer> _robotTimers = {};
  final _rulePatternCache = <String, _CachedTrackerPattern>{};
  final _robotPatternCache = <String, _CachedTrackerPattern>{};

  MudGpsState _gps = const MudGpsState();
  MudChronicleMetrics _metrics = const MudChronicleMetrics();
  List<MudRoomEntity> _entities = const [];
  List<MudCommand> _sceneActions = const [];
  MudRoomSnapshot? _derivedRoom;
  MudRoomSnapshot? _gpsRoom;
  bool _inCombat = false;
  int? _latencyMs;
  DateTime? _lastCommandSentAt;
  DateTime? _connectedAt;
  String? _lastMoveDirection;
  String? _lastRoomId;
  String? _lastChronicleRoomKey;
  String? _lastSendError;
  int _logSeq = 0;
  int _navStepIndex = 0;
  int _maxLogs = 500;
  int _maxHistory = 80;
  MudSessionRuntimeView? _viewCache;
  bool _notificationQueued = false;
  bool _disposed = false;
  bool _v4NodesInstalled = false;

  static MudV4GpsMap? _decodeV4Map(String? source) {
    final value = source?.trim() ?? '';
    if (value.isEmpty) return null;
    try {
      return MudV4GpsMap.decode(value);
    } on Object {
      return null;
    }
  }

  List<MudAutomationRule> get rules => UnmodifiableListView(_rules);

  MudSessionRuntimeView get view => _viewCache ??= _buildView();

  void setV4Map(MudV4GpsMap map) {
    _v4Map = map;
    _v4NodesInstalled = false;
    _installV4Nodes();
    _viewCache = null;
    onUpdated?.call();
  }

  MudSessionRuntimeView _buildView() => MudSessionRuntimeView(
    commandHistory: UnmodifiableListView(_commandHistory),
    rules: UnmodifiableListView(_rules),
    triggerHitCounts: UnmodifiableMapView(_triggerHits),
    robots: UnmodifiableListView(_robots),
    plugins: UnmodifiableListView(_plugins),
    logs: UnmodifiableListView(_logs),
    variables: UnmodifiableListView(_variables.values),
    gps: _gps,
    metrics: _currentMetrics(),
    chronicle: chronicle?.snapshot() ?? const MudChronicleSnapshot(),
    entities: UnmodifiableListView(_entities),
    sceneActions: UnmodifiableListView(_sceneActions),
    inCombat: _inCombat,
    latencyMs: _latencyMs,
    busyLabel: _computeBusyLabel(),
    lastSendError: _lastSendError,
  );

  void configureLimits({int? maxLogs, int? maxHistory}) {
    if (maxLogs != null) _maxLogs = maxLogs.clamp(100, 3000);
    if (maxHistory != null) _maxHistory = maxHistory.clamp(20, 500);
  }

  void addLog(
    MudLogCategory category,
    String source,
    String message, {
    bool isError = false,
  }) {
    if (_disposed || message.trim().isEmpty) return;
    _logs.add(
      MudRuntimeLogEntry(
        id: 'log_${++_logSeq}',
        category: category,
        source: source,
        message: message.trim(),
        timestamp: DateTime.now(),
        isError: isError,
      ),
    );
    if (_logs.length > _maxLogs) {
      _logs.removeRange(0, _logs.length - _maxLogs);
    }
    if (isError) {
      _metrics = _metrics.copyWith(errorCount: _metrics.errorCount + 1);
      chronicle?.recordError(DateTime.now());
    }
    _notify();
  }

  void clearLogs() {
    _logs.clear();
    _notify();
  }

  String? readVariable(String key) => _variables[key.trim()]?.value;

  void setVariable(
    String key,
    String value, {
    String type = 'text',
    String scope = 'session',
  }) {
    final normalized = key.trim();
    if (normalized.isEmpty) return;
    _variables[normalized] = MudRuntimeVariable(
      key: normalized,
      value: value,
      type: type,
      scope: scope,
      updatedAt: DateTime.now(),
    );
    addLog(MudLogCategory.system, '变量', '已更新 $normalized');
  }

  void removeVariable(String key) {
    final normalized = key.trim();
    if (_variables.remove(normalized) != null) {
      addLog(MudLogCategory.system, '变量', '已删除 $normalized');
    }
  }

  void onPhaseChanged(MudSessionPhase phase) {
    if (phase == MudSessionPhase.connected) {
      final firstConnected = _connectedAt == null;
      _connectedAt ??= DateTime.now();
      if (firstConnected) {
        final realmCounts = Map<String, int>.from(_metrics.realmSessions);
        realmCounts[profile.name] = (realmCounts[profile.name] ?? 0) + 1;
        _metrics = _metrics.copyWith(realmSessions: realmCounts);
        chronicle?.recordSessionStart(DateTime.now());
        addLog(MudLogCategory.network, profile.name, '会话已连接');
      }
    } else if (phase == MudSessionPhase.closed ||
        phase == MudSessionPhase.failed ||
        phase == MudSessionPhase.idle) {
      if (_connectedAt != null) {
        final elapsed = DateTime.now().difference(_connectedAt!).inSeconds;
        _metrics = _metrics.copyWith(
          connectedSeconds: _metrics.connectedSeconds + elapsed,
        );
        chronicle?.recordSessionEnd(elapsed, DateTime.now());
        _connectedAt = null;
      }
      if (phase == MudSessionPhase.failed) {
        addLog(MudLogCategory.network, profile.name, '连接异常中断', isError: true);
      }
    }
    _notify();
  }

  void recordCommand(String command, {String? sendError}) {
    final trimmed = command.trim();
    if (trimmed.isEmpty) return;
    _lastSendError = sendError;
    if (sendError != null) {
      addLog(MudLogCategory.system, '发令', '发送失败：$sendError', isError: true);
      _notify();
      return;
    }
    _lastCommandSentAt = DateTime.now();
    if (_isMoveCommand(trimmed)) {
      _lastMoveDirection = trimmed.toLowerCase();
    }
    _commandHistory.remove(trimmed);
    _commandHistory.add(trimmed);
    if (_commandHistory.length > _maxHistory) {
      _commandHistory.removeAt(0);
    }
    final verb = trimmed.split(RegExp(r'\s+')).first;
    _topCommands[verb] = (_topCommands[verb] ?? 0) + 1;
    chronicle?.recordCommand(trimmed, DateTime.now());
    if (_isChatCommand(trimmed)) {
      chronicle?.recordChat(DateTime.now());
    }
    _metrics = _metrics.copyWith(
      commandCount: _metrics.commandCount + 1,
      topCommands: Map<String, int>.from(_topCommands),
    );
    _notify();
  }

  void onFrame(MudFrame frame) {
    if (_disposed) return;
    if (_lastCommandSentAt != null) {
      final ms = DateTime.now().difference(_lastCommandSentAt!).inMilliseconds;
      if (ms >= 0 && ms < 15000) _latencyMs = ms;
      _lastCommandSentAt = null;
    }

    final text = frame.cleanText;
    for (final event in frame.events) {
      final combatActive = event.data['combatActive'];
      if (combatActive is bool) _inCombat = combatActive;
    }
    if (text.isNotEmpty) {
      final now = DateTime.now();
      if (RegExp(r'(击中|招式|想杀死你|气血受损|开始战斗|发起攻击)').hasMatch(text)) {
        _inCombat = true;
        _metrics = _metrics.copyWith(combatEvents: _metrics.combatEvents + 1);
        chronicle?.recordCombat(now);
      } else if (RegExp(r'(战斗结束|离开了战斗|不再攻击|打坐完毕)').hasMatch(text)) {
        _inCombat = false;
      }
      if (_matchesChroniclePattern('kill', text, const [
        r'你.{0,8}(杀死|击杀|击毙|斩杀)',
        r'(杀死|击杀|击毙|斩杀).{0,12}你',
      ])) {
        chronicle?.recordKill(now);
      }
      if (_matchesChroniclePattern('death', text, const [
        r'你被.{0,12}(杀死|击杀|击毙|斩杀)',
        r'你已经死亡',
        r'你死了',
      ])) {
        chronicle?.recordDeath(now);
      }
      for (final rule in _rules) {
        if (!rule.enabled ||
            rule.kind != MudAutomationKind.trigger ||
            rule.pattern == null ||
            rule.pattern!.isEmpty) {
          continue;
        }
        final expression = _ruleExpression(rule);
        if (expression?.hasMatch(text) == true) {
          _triggerHits[rule.id] = (_triggerHits[rule.id] ?? 0) + 1;
          _metrics = _metrics.copyWith(triggerHits: _metrics.triggerHits + 1);
          chronicle?.recordTrigger(DateTime.now());
          addLog(
            MudLogCategory.trigger,
            rule.name,
            '命中规则，执行：${rule.command ?? rule.commands.join('; ')}',
          );
        }
      }
      _advanceRobotsOnText(text);
    }

    final roomChanged = !identical(_gpsRoom, frame.snapshot.room);
    final entitiesMayHaveChanged =
        frame.lines.isNotEmpty ||
        frame.events.any(
          (event) =>
              event.data['entities'] is List || event.data['objects'] is List,
        );
    if (entitiesMayHaveChanged) {
      _entities = extractRoomEntities(frame.snapshot, profile);
    }
    if (roomChanged && !identical(_derivedRoom, frame.snapshot.room)) {
      _sceneActions = _extractSceneActions(frame.snapshot);
      _derivedRoom = frame.snapshot.room;
    }
    if (roomChanged) {
      _updateGpsFromSnapshot(frame.snapshot);
      _gpsRoom = frame.snapshot.room;
      final room = frame.snapshot.room;
      final roomKey = '${room?.id ?? ''}\u0000${room?.name ?? ''}'.trim();
      if (room != null &&
          roomKey.isNotEmpty &&
          roomKey != _lastChronicleRoomKey) {
        _lastChronicleRoomKey = roomKey;
        chronicle?.recordRoom(
          room.name.trim().isEmpty ? room.id : room.name,
          DateTime.now(),
        );
      }
    }
    if (frame.snapshot.mapData != null) {
      _updateGpsFromMap(frame.snapshot.mapData!);
    }
    _notify();
  }

  void markPluginStatus(
    String pluginId,
    MudPluginStatus status, {
    String? error,
  }) {
    final index = _plugins.indexWhere((p) => p.definition.id == pluginId);
    if (index < 0) return;
    _plugins[index] = _plugins[index].copyWith(
      status: status,
      lastError: error,
      clearError: error == null,
    );
    addLog(
      MudLogCategory.plugin,
      _plugins[index].definition.name,
      error ?? '插件状态变更：${pluginStatusLabel(status)}',
      isError: status == MudPluginStatus.error,
    );
  }

  void upsertPluginRecord(MudPluginRecord record) {
    final index = _plugins.indexWhere(
      (p) => p.definition.id == record.definition.id,
    );
    if (index >= 0) {
      _plugins[index] = record;
    } else {
      _plugins.add(record);
    }
    _notify();
  }

  void removePluginRecord(String pluginId) {
    _plugins.removeWhere((p) => p.definition.id == pluginId);
    _notify();
  }

  void upsertRule(MudAutomationRule rule) {
    final index = _rules.indexWhere((r) => r.id == rule.id);
    if (index >= 0) {
      _rules[index] = rule;
    } else {
      _rules.add(rule);
    }
    addLog(MudLogCategory.trigger, rule.name, '已保存自动化规则');
  }

  void toggleRule(String ruleId, bool enabled) {
    final index = _rules.indexWhere((r) => r.id == ruleId);
    if (index < 0) return;
    final old = _rules[index];
    _rules[index] = MudAutomationRule(
      id: old.id,
      name: old.name,
      kind: old.kind,
      pattern: old.pattern,
      command: old.command,
      commands: old.commands,
      enabled: enabled,
      cooldownMs: old.cooldownMs,
      stopPropagation: old.stopPropagation,
      intervalMs: old.intervalMs,
      runOnStart: old.runOnStart,
    );
    addLog(MudLogCategory.trigger, old.name, enabled ? '已启用规则' : '已停用规则');
  }

  void deleteRule(String ruleId) {
    _rules.removeWhere((r) => r.id == ruleId);
    _triggerHits.remove(ruleId);
    _notify();
  }

  void upsertRobot(MudRobotPlan plan) {
    final index = _robots.indexWhere((r) => r.id == plan.id);
    if (index >= 0) {
      _robots[index] = plan;
    } else {
      _robots.add(plan);
    }
    _robotPatternCache.remove(plan.id);
    addLog(MudLogCategory.robot, plan.name, '已保存机器人方案');
  }

  void deleteRobot(String id) {
    stopRobot(id);
    _robots.removeWhere((r) => r.id == id);
    _robotPatternCache.remove(id);
    _notify();
  }

  void startRobot(String id) {
    final index = _robots.indexWhere((r) => r.id == id);
    if (index < 0) return;
    final plan = _robots[index];
    if (plan.stages.isEmpty) {
      _robots[index] = plan.copyWith(
        status: MudRobotStatus.error,
        lastError: '方案尚无执行步骤',
      );
      addLog(MudLogCategory.robot, plan.name, '无法启动：方案尚无步骤', isError: true);
      return;
    }
    _robots[index] = plan.copyWith(
      status: MudRobotStatus.running,
      clearError: true,
    );
    addLog(MudLogCategory.robot, plan.name, '机器人已启动');
    _executeRobotStage(id);
  }

  void pauseRobot(String id) {
    _robotTimers.remove(id)?.cancel();
    final index = _robots.indexWhere((r) => r.id == id);
    if (index < 0) return;
    _robots[index] = _robots[index].copyWith(status: MudRobotStatus.paused);
    addLog(MudLogCategory.robot, _robots[index].name, '机器人已暂停');
  }

  void stopRobot(String id) {
    _robotTimers.remove(id)?.cancel();
    final index = _robots.indexWhere((r) => r.id == id);
    if (index < 0) return;
    _robots[index] = _robots[index].copyWith(
      status: MudRobotStatus.idle,
      currentStageIndex: 0,
      waitingReceipt: '',
    );
    addLog(MudLogCategory.robot, _robots[index].name, '机器人已停止');
  }

  void stopAllRobots() {
    for (final robot in _robots.toList()) {
      if (robot.status == MudRobotStatus.running ||
          robot.status == MudRobotStatus.paused) {
        stopRobot(robot.id);
      }
    }
  }

  void _executeRobotStage(String id) {
    if (_disposed) return;
    final index = _robots.indexWhere((r) => r.id == id);
    if (index < 0) return;
    final plan = _robots[index];
    if (plan.status != MudRobotStatus.running || plan.stages.isEmpty) return;
    final stageIdx = plan.currentStageIndex.clamp(0, plan.stages.length - 1);
    final stage = plan.stages[stageIdx];
    _robots[index] = plan.copyWith(
      lastCommand: stage.command,
      waitingReceipt: stage.waitPattern,
    );
    addLog(
      MudLogCategory.robot,
      plan.name,
      '阶段「${stage.name}」发送：${stage.command}',
    );
    unawaited(
      sendCommand(stage.command).catchError((Object error) {
        final idx = _robots.indexWhere((r) => r.id == id);
        if (idx >= 0) {
          _robots[idx] = _robots[idx].copyWith(
            status: MudRobotStatus.error,
            lastError: '$error',
          );
          addLog(MudLogCategory.robot, plan.name, '执行失败：$error', isError: true);
        }
      }),
    );
    if (stage.waitPattern.trim().isEmpty) {
      _robotTimers[id]?.cancel();
      _robotTimers[id] = Timer(
        Duration(milliseconds: stage.delayMs.clamp(250, 30000)),
        () => _stepRobotNext(id),
      );
    }
  }

  void _advanceRobotsOnText(String text) {
    for (var i = 0; i < _robots.length; i++) {
      final plan = _robots[i];
      if (plan.status != MudRobotStatus.running ||
          plan.waitingReceipt.trim().isEmpty) {
        continue;
      }
      final expression = _robotExpression(plan);
      if (expression?.hasMatch(text) == true) _stepRobotNext(plan.id);
    }
  }

  void _stepRobotNext(String id) {
    if (_disposed) return;
    final index = _robots.indexWhere((r) => r.id == id);
    if (index < 0) return;
    final plan = _robots[index];
    if (plan.status != MudRobotStatus.running) return;
    final nextIdx = plan.currentStageIndex + 1;
    if (nextIdx < plan.stages.length) {
      _robots[index] = plan.copyWith(
        currentStageIndex: nextIdx,
        waitingReceipt: '',
      );
      _executeRobotStage(id);
      return;
    }
    final nextRun = plan.runCount + 1;
    _metrics = _metrics.copyWith(robotRuns: _metrics.robotRuns + 1);
    chronicle?.recordRobot(DateTime.now());
    if (plan.maxRuns > 0 && nextRun >= plan.maxRuns) {
      _robots[index] = plan.copyWith(
        status: MudRobotStatus.idle,
        currentStageIndex: 0,
        runCount: nextRun,
        waitingReceipt: '',
      );
      addLog(MudLogCategory.robot, plan.name, '已完成 $nextRun 轮并停止');
    } else {
      _robots[index] = plan.copyWith(
        currentStageIndex: 0,
        runCount: nextRun,
        waitingReceipt: '',
      );
      _executeRobotStage(id);
    }
  }

  void _updateGpsFromSnapshot(MudSnapshot snapshot) {
    final room = snapshot.room;
    if (room == null || (room.id.isEmpty && room.name.isEmpty)) return;
    _installV4Nodes();
    final v4Room =
        _v4Map?.rooms[room.id] ??
        _v4Map?.locate(
          name: room.name.isNotEmpty ? room.name : room.id,
          area: '',
          description: room.description,
          exits: room.exits,
        );
    final roomId = v4Room?.id ?? (room.id.isNotEmpty ? room.id : room.name);
    final roomName =
        v4Room?.name ?? (room.name.isNotEmpty ? room.name : room.id);

    final existing = _gpsNodes[roomId];
    var x = existing?.x ?? 0;
    var y = existing?.y ?? 0;
    if (existing == null &&
        _lastRoomId != null &&
        _gpsNodes.containsKey(_lastRoomId)) {
      final prev = _gpsNodes[_lastRoomId]!;
      final delta = _directionDelta(_lastMoveDirection);
      x = prev.x + delta.$1;
      y = prev.y + delta.$2;
      if (_lastMoveDirection != null) {
        final prevExits = Map<String, String>.from(prev.exits);
        prevExits[_lastMoveDirection!] = roomId;
        _gpsNodes[_lastRoomId!] = MudGpsNode(
          id: prev.id,
          name: prev.name,
          area: prev.area,
          exits: prevExits,
          x: prev.x,
          y: prev.y,
          tags: prev.tags,
        );
      }
    }

    final exitsMap = Map<String, String>.from(existing?.exits ?? const {});
    for (final exit in room.exits) {
      exitsMap.putIfAbsent(exit.toLowerCase(), () => '');
    }
    _gpsNodes[roomId] = MudGpsNode(
      id: roomId,
      name: roomName,
      area: existing?.area ?? profile.name,
      exits: exitsMap,
      x: x,
      y: y,
      tags: existing?.tags ?? const [],
    );
    _lastRoomId = roomId;
    _lastMoveDirection = null;

    var navigating = _gps.navigating;
    var route = _gps.route;
    var statusText = navigating ? '导航中' : '已定位';
    if (navigating && _gps.targetRoomId == roomId) {
      navigating = false;
      route = const [];
      statusText = '已到达';
      addLog(MudLogCategory.system, 'GPS', '已到达目标：$roomName');
    } else if (navigating && _navStepIndex < route.length) {
      final step = route[_navStepIndex++];
      unawaited(sendCommand(step).catchError((_) {}));
    }

    _gps = _gps.copyWith(
      nodes: UnmodifiableMapView(Map<String, MudGpsNode>.from(_gpsNodes)),
      currentRoomId: roomId,
      navigating: navigating,
      clearTarget: !navigating,
      route: route,
      statusText: statusText,
    );
  }

  void _updateGpsFromMap(Map<String, Object?> map) {
    final embedded = _decodeEmbeddedV4Map(map);
    if (embedded != null) {
      _v4Map = embedded;
      _v4NodesInstalled = false;
      _installV4Nodes();
      final current = '${map['current'] ?? map['currentRoom'] ?? ''}'.trim();
      _gps = _gps.copyWith(
        nodes: UnmodifiableMapView(Map<String, MudGpsNode>.from(_gpsNodes)),
        currentRoomId: current.isEmpty ? _gps.currentRoomId : current,
        statusText: current.isEmpty ? _gps.statusText : '已定位',
      );
      return;
    }
    final rawRooms = map['rooms'] ?? map['nodes'];
    if (rawRooms is! List) return;
    final rooms = <String, Map<String, Object?>>{};
    for (final raw in rawRooms) {
      if (raw is! Map) continue;
      final item = <String, Object?>{
        for (final entry in raw.entries) '${entry.key}': entry.value,
      };
      final id = '${item['id'] ?? item['key'] ?? item['name'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      rooms[id] = item;
    }
    if (rooms.isEmpty) return;
    for (final entry in rooms.entries) {
      final item = entry.value;
      final exits = <String, String>{};
      final rawExits = item['exits'];
      if (rawExits is Map) {
        for (final exit in rawExits.entries) {
          exits['${exit.key}'.toLowerCase()] = '${exit.value}';
        }
      } else if (rawExits is List) {
        for (final exit in rawExits) {
          if (exit is Map) {
            final direction = '${exit['direction'] ?? exit['key'] ?? ''}'
                .trim();
            final target = '${exit['to'] ?? exit['target'] ?? ''}'.trim();
            if (direction.isNotEmpty) exits[direction.toLowerCase()] = target;
          }
        }
      }
      _gpsNodes[entry.key] = MudGpsNode(
        id: entry.key,
        name: '${item['name'] ?? item['title'] ?? entry.key}',
        area: '${item['area'] ?? item['region'] ?? profile.name}',
        exits: exits,
        x: item['x'] is num ? (item['x'] as num).toInt() : 0,
        y: item['y'] is num ? (item['y'] as num).toInt() : 0,
        tags: item['tags'] is List
            ? [for (final tag in item['tags'] as List) '$tag']
            : const [],
      );
    }
    final rawEdges = map['edges'] ?? map['links'];
    if (rawEdges is List) {
      for (final raw in rawEdges) {
        if (raw is! Map) continue;
        final from = '${raw['from'] ?? raw['source'] ?? ''}'.trim();
        final to = '${raw['to'] ?? raw['target'] ?? ''}'.trim();
        final direction = '${raw['direction'] ?? raw['label'] ?? ''}'.trim();
        if (from.isEmpty || to.isEmpty || direction.isEmpty) continue;
        final node = _gpsNodes[from];
        if (node == null) continue;
        _gpsNodes[from] = MudGpsNode(
          id: node.id,
          name: node.name,
          area: node.area,
          exits: {...node.exits, direction.toLowerCase(): to},
          x: node.x,
          y: node.y,
          tags: node.tags,
        );
      }
    }
    final current = '${map['current'] ?? map['currentRoom'] ?? ''}'.trim();
    final currentId = current.isEmpty ? _gps.currentRoomId : current;
    _gps = _gps.copyWith(
      nodes: UnmodifiableMapView(Map<String, MudGpsNode>.from(_gpsNodes)),
      currentRoomId: currentId,
      statusText: currentId == null ? _gps.statusText : '已定位',
    );
  }

  void navigateToRoom(String targetId) {
    _installV4Nodes();
    final startId = _gps.currentRoomId;
    if (startId == null || !_gpsNodes.containsKey(targetId)) {
      addLog(
        MudLogCategory.system,
        'GPS',
        'GPS 定位失败：未找到起点或目标房间',
        isError: true,
      );
      return;
    }
    if (startId == targetId) return;
    final path =
        _v4Map?.routeCommands(startId, targetId) ??
        _bfsRoute(startId, targetId);
    if (path.isEmpty) {
      addLog(MudLogCategory.system, 'GPS', '暂无从当前房间到目标的已记录路线', isError: true);
      return;
    }
    _navStepIndex = 0;
    _gps = _gps.copyWith(
      navigating: true,
      targetRoomId: targetId,
      route: path,
      statusText: '导航中',
    );
    final first = path[_navStepIndex++];
    addLog(
      MudLogCategory.system,
      'GPS',
      '开始导航至 ${_gpsNodes[targetId]!.name}（共 ${path.length} 步）',
    );
    unawaited(sendCommand(first).catchError((_) {}));
    _notify();
  }

  void stopNavigation() {
    if (!_gps.navigating) return;
    _gps = _gps.copyWith(
      navigating: false,
      clearTarget: true,
      route: const [],
      statusText: _gps.currentRoomId == null ? '未定位' : '已定位',
    );
    addLog(MudLogCategory.system, 'GPS', '已停止导航');
  }

  List<String> _bfsRoute(String start, String target) {
    final queue = Queue<(String, List<String>)>()..add((start, const []));
    final visited = <String>{start};
    while (queue.isNotEmpty) {
      final (nodeId, path) = queue.removeFirst();
      final node = _gpsNodes[nodeId];
      if (node == null) continue;
      for (final entry in node.exits.entries) {
        final nextId = entry.value;
        if (nextId.isEmpty || !visited.add(nextId)) continue;
        final nextPath = [...path, entry.key];
        if (nextId == target) return nextPath;
        queue.add((nextId, nextPath));
      }
    }
    return const [];
  }

  void _installV4Nodes() {
    final atlas = _v4Map;
    if (atlas == null || _v4NodesInstalled) return;
    _v4NodesInstalled = true;
    for (final node in atlas.nodes().values) {
      final existing = _gpsNodes[node.id];
      _gpsNodes[node.id] = MudGpsNode(
        id: node.id,
        name: node.name,
        area: node.area,
        exits: {...node.exits, ...?existing?.exits},
        x: node.x,
        y: node.y,
        tags: node.tags,
      );
    }
  }

  static MudV4GpsMap? _decodeEmbeddedV4Map(Map<String, Object?> map) {
    final source = map['v4Source'];
    if (source is String && source.trim().isNotEmpty) {
      return _decodeV4Map(source);
    }
    final raw = map['v4'] ?? map['gpsV4'];
    if (raw is Map) {
      try {
        return MudV4GpsMap.fromJson(
          raw.map((key, value) => MapEntry('$key', value)),
        );
      } on Object {
        return null;
      }
    }
    final format = '${map['format'] ?? ''}'.trim();
    if (format.startsWith('jiumeng-gps/') || format == 'jiumeng-map/1') {
      try {
        return MudV4GpsMap.fromJson(map);
      } on Object {
        return null;
      }
    }
    return null;
  }

  List<MudCommand> _extractSceneActions(MudSnapshot snapshot) {
    const fallbackDirectionKeys = {
      'n',
      's',
      'e',
      'w',
      'ne',
      'nw',
      'se',
      'sw',
      'north',
      'south',
      'east',
      'west',
      'northeast',
      'northwest',
      'southeast',
      'southwest',
      'up',
      'down',
      'u',
      'd',
      'in',
      'out',
      '北',
      '南',
      '东',
      '西',
      '上',
      '下',
      '入',
      '出',
    };
    final actions = <MudCommand>[];
    for (final exit in snapshot.room?.exits ?? const <String>[]) {
      final trimmed = exit.trim();
      final configuredDirection = _directionDefinition(trimmed) != null;
      final fallbackDirection =
          profile.workbench.directions.isEmpty &&
          fallbackDirectionKeys.contains(trimmed.toLowerCase());
      if (trimmed.isEmpty || configuredDirection || fallbackDirection) {
        continue;
      }
      actions.add(
        MudCommand(
          id: 'scene_$trimmed',
          label: trimmed,
          command: trimmed,
          group: '场景',
        ),
      );
    }
    return actions;
  }

  MudChronicleMetrics _currentMetrics() {
    var seconds = _metrics.connectedSeconds;
    if (_connectedAt != null) {
      seconds += DateTime.now().difference(_connectedAt!).inSeconds;
    }
    return _metrics.copyWith(connectedSeconds: seconds);
  }

  String _computeBusyLabel() {
    if (_robots.any((r) => r.status == MudRobotStatus.running)) {
      return '脚本运行中';
    }
    if (_robots.any((r) => r.status == MudRobotStatus.paused)) {
      return '机器人暂停';
    }
    if (_gps.navigating) return '导航中';
    if (_lastCommandSentAt != null) return '等待服务端';
    return '';
  }

  MudWorkspaceSession buildSummary({
    required MudSnapshot snapshot,
    required MudSessionPhase phase,
    required bool active,
    String? error,
  }) {
    final wb = profile.workbench;
    final charName =
        snapshot.attributes[wb.playerNameKey] ??
        snapshot.attributes['姓名'] ??
        '';
    final hp = snapshot.attributes['hp'] ?? snapshot.attributes['气血'] ?? '';
    final hpMax = snapshot.attributes['hpMax'] ?? '';
    final hpSummary = hp.isEmpty
        ? ''
        : hpMax.isEmpty
        ? hp
        : '$hp/$hpMax';
    double? hpRatio;
    if (hp.isNotEmpty) {
      final split = RegExp(r'(\d[\d,]*)\s*[/／]\s*(\d[\d,]*)').firstMatch(hp);
      final cur = double.tryParse(
        (split?.group(1) ?? hp).replaceAll(',', '').trim(),
      );
      final max = double.tryParse(
        (split?.group(2) ?? hpMax).replaceAll(',', '').trim(),
      );
      if (cur != null && max != null && max > 0) {
        hpRatio = (cur / max).clamp(0.0, 1.0);
      }
    }
    final activeRobot = _robots.any((r) => r.status == MudRobotStatus.running)
        ? MudRobotStatus.running
        : _robots.any((r) => r.status == MudRobotStatus.paused)
        ? MudRobotStatus.paused
        : _robots.any((r) => r.status == MudRobotStatus.error)
        ? MudRobotStatus.error
        : MudRobotStatus.idle;
    final terminalLines = snapshot.displayTerminalLines;
    final lastLine = terminalLines.isNotEmpty ? terminalLines.last.text : '';
    return MudWorkspaceSession(
      id: sessionId,
      name: profile.name,
      profileId: profile.id,
      characterName: charName,
      phase: phase,
      active: active,
      roomName: snapshot.room?.name ?? '',
      hpSummary: hpSummary,
      hpRatio: hpRatio,
      inCombat: _inCombat,
      robotStatus: activeRobot,
      busyLabel: phase == MudSessionPhase.connecting
          ? '连接中'
          : _computeBusyLabel(),
      lastMessage: lastLine,
      latencyMs: _latencyMs,
      error: error,
    );
  }

  bool _isMoveCommand(String cmd) {
    if (_directionDefinition(cmd) != null) return true;
    if (profile.workbench.directions.isNotEmpty) return false;
    return const {
      'n',
      's',
      'e',
      'w',
      'ne',
      'nw',
      'se',
      'sw',
      'u',
      'd',
      'north',
      'south',
      'east',
      'west',
      'northeast',
      'northwest',
      'southeast',
      'southwest',
      'up',
      'down',
      'in',
      'out',
    }.contains(cmd.toLowerCase());
  }

  bool _isChatCommand(String command) {
    final templates = <String>[
      if (profile.workbench.commands['chat'] != null)
        profile.workbench.commands['chat']!,
      for (final channel in profile.workbench.chatChannels)
        if (channel.sendCommand != null) channel.sendCommand!,
    ];
    final normalized = command.trim().toLowerCase();
    for (final template in templates) {
      final source = template.trim().toLowerCase();
      if (source.isEmpty) continue;
      final marker = source.indexOf('{text}');
      final dollarMarker = source.indexOf('\$txt');
      final cut = marker >= 0
          ? marker
          : dollarMarker >= 0
          ? dollarMarker
          : -1;
      if (cut >= 0 && normalized.startsWith(source.substring(0, cut).trim())) {
        return true;
      }
    }
    return false;
  }

  bool _matchesChroniclePattern(
    String key,
    String text,
    List<String> fallback,
  ) {
    final configured = profile.metadata['chroniclePatterns'];
    final raw = configured is Map ? configured[key] : null;
    final patterns = raw is List
        ? [for (final item in raw) '$item'.trim()]
        : raw is String
        ? [raw.trim()]
        : fallback;
    for (final source in patterns) {
      if (source.isEmpty) continue;
      try {
        if (RegExp(source).hasMatch(text)) return true;
      } on FormatException {
        if (text.contains(source)) return true;
      }
    }
    return false;
  }

  (int, int) _directionDelta(String? dir) {
    final configured = _directionDefinition(dir ?? '');
    if (configured != null) {
      final fallback = _defaultDirectionDelta(configured.id);
      return (configured.dx ?? fallback.$1, configured.dy ?? fallback.$2);
    }
    return _defaultDirectionDelta(dir ?? '');
  }

  MudDirectionDefinition? _directionDefinition(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final direction in profile.workbench.directions) {
      final candidates = [
        direction.id,
        direction.command,
        ...direction.matches,
      ];
      if (candidates.any((item) => item.trim().toLowerCase() == normalized)) {
        return direction;
      }
    }
    return null;
  }

  (int, int) _defaultDirectionDelta(String dir) => switch (dir.toLowerCase()) {
    'n' || 'north' || '北' => (0, -1),
    's' || 'south' || '南' => (0, 1),
    'e' || 'east' || '东' => (1, 0),
    'w' || 'west' || '西' => (-1, 0),
    'ne' || 'northeast' => (1, -1),
    'nw' || 'northwest' => (-1, -1),
    'se' || 'southeast' => (1, 1),
    'sw' || 'southwest' => (-1, 1),
    'u' || 'up' || '上' => (1, -1),
    'd' || 'down' || '下' => (-1, 1),
    _ => (1, 0),
  };

  void _notify() {
    if (_disposed) return;
    _viewCache = null;
    if (_notificationQueued) return;
    _notificationQueued = true;
    scheduleMicrotask(() {
      _notificationQueued = false;
      if (!_disposed) onUpdated?.call();
    });
  }

  RegExp? _ruleExpression(MudAutomationRule rule) {
    final pattern = rule.pattern;
    if (pattern == null || pattern.isEmpty) return null;
    final cached = _rulePatternCache[rule.id];
    if (cached?.source == pattern) return cached!.expression;
    RegExp? expression;
    try {
      expression = compileMudRegExp(pattern, multiLine: true);
    } on FormatException {
      expression = null;
    }
    _rulePatternCache[rule.id] = _CachedTrackerPattern(pattern, expression);
    return expression;
  }

  RegExp? _robotExpression(MudRobotPlan plan) {
    final pattern = plan.waitingReceipt.trim();
    if (pattern.isEmpty) return null;
    final cached = _robotPatternCache[plan.id];
    if (cached?.source == pattern) return cached!.expression;
    RegExp? expression;
    try {
      expression = compileMudRegExp(pattern, multiLine: true);
    } on FormatException {
      expression = null;
    }
    _robotPatternCache[plan.id] = _CachedTrackerPattern(pattern, expression);
    return expression;
  }

  void dispose() {
    _disposed = true;
    for (final timer in _robotTimers.values) {
      timer.cancel();
    }
    _robotTimers.clear();
  }
}

String pluginStatusLabel(MudPluginStatus status) => switch (status) {
  MudPluginStatus.enabled => '已启用',
  MudPluginStatus.disabled => '已停用',
  MudPluginStatus.loading => '加载中',
  MudPluginStatus.error => '运行异常',
  MudPluginStatus.pendingPermission => '等待权限',
};

String robotStatusLabel(MudRobotStatus status) => switch (status) {
  MudRobotStatus.idle => '已停止',
  MudRobotStatus.running => '运行中',
  MudRobotStatus.paused => '已暂停',
  MudRobotStatus.error => '执行异常',
};

String logCategoryLabel(MudLogCategory category) => switch (category) {
  MudLogCategory.system => '系统',
  MudLogCategory.trigger => '触发器',
  MudLogCategory.robot => '机器人',
  MudLogCategory.plugin => '插件',
  MudLogCategory.network => '网络',
};
