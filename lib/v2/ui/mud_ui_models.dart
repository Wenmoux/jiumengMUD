/*
 * [INPUT]: MudProtocol、MudSnapshot 与 V2 本地偏好配置。
 * [OUTPUT]: V2 界面设置、会话摘要、机器人、插件记录、日志、GPS 路网与战报模型。
 * [POS]: V2 界面层数据模型边界，不侵入底层传输与协议解码。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:convert';

import '../chronicle.dart';
import '../events.dart';
import '../object_actions.dart';
import '../protocol.dart';
import '../replay.dart';
import '../session.dart';

enum MudPanelDensity { compact, standard, comfortable }

enum MudLogCategory { system, trigger, robot, plugin, network }

enum MudPluginStatus { enabled, disabled, loading, error, pendingPermission }

enum MudRobotStatus { idle, running, paused, error }

enum MudFunctionSection {
  plugins,
  triggers,
  robots,
  aliases,
  timers,
  logs,
  diagnostics,
  gps,
  report,
  profiles,
  sessions,
  variables,
  replay,
}

enum MudSettingsSection { visual, workbench, controls, automation, network }

class MudUiSettings {
  const MudUiSettings({
    this.defaultMode = MudViewMode.jiumeng,
    this.defaultTheme = MudTerminalTheme.jiumeng,
    this.fontFamily = 'monospace',
    this.fontSize = 13.5,
    this.lineHeight = 1.48,
    this.density = MudPanelDensity.standard,
    this.backgroundStyle = 'ink_mountain',
    this.backgroundOpacity = 0.06,
    this.ansiContrastBoost = true,
    this.reduceMotion = false,
    this.leftRailWidth = 242,
    this.rightRailWidth = 296,
    this.showGps = true,
    this.showCharacterCard = true,
    this.showChat = true,
    this.showServerMenu = true,
    this.showQuickCommands = true,
    this.inputLines = 1,
    this.commandHistoryLimit = 80,
    this.enterToSend = true,
    this.arrowKeyMove = false,
    this.multiAccountRefreshMs = 300,
    this.pluginPermissionScope = 'session',
    this.triggersEnabledByDefault = true,
    this.stopRobotOnError = true,
    this.logRetentionLimit = 500,
    this.maxCommandsPerRun = 32,
    this.autoReconnect = true,
    this.reconnectDelaySec = 5,
    this.defaultEncoding = MudEncoding.auto,
    this.defaultLineEnding = MudLineEnding.crlf,
    this.customShortcuts = const [
      MudCommand(id: 'quick_look', label: '查找', command: 'look', group: '快捷'),
      MudCommand(id: 'quick_score', label: '状态', command: 'score', group: '快捷'),
    ],
    this.customCommands = const [],
    this.customCommandGroups = const [],
    this.commandOverrides = const {},
    this.blockedSenders = const [],
  });

  final MudViewMode defaultMode;
  final MudTerminalTheme defaultTheme;
  final String fontFamily;
  final double fontSize;
  final double lineHeight;
  final MudPanelDensity density;
  final String backgroundStyle;
  final double backgroundOpacity;
  final bool ansiContrastBoost;
  final bool reduceMotion;
  final double leftRailWidth;
  final double rightRailWidth;
  final bool showGps;
  final bool showCharacterCard;
  final bool showChat;
  final bool showServerMenu;
  final bool showQuickCommands;
  final int inputLines;
  final int commandHistoryLimit;
  final bool enterToSend;
  final bool arrowKeyMove;
  final int multiAccountRefreshMs;
  final String pluginPermissionScope;
  final bool triggersEnabledByDefault;
  final bool stopRobotOnError;
  final int logRetentionLimit;
  final int maxCommandsPerRun;
  final bool autoReconnect;
  final int reconnectDelaySec;
  final MudEncoding defaultEncoding;
  final MudLineEnding defaultLineEnding;
  final List<MudCommand> customShortcuts;
  final List<MudCommand> customCommands;
  final List<MudCommandGroupDefinition> customCommandGroups;
  final Map<String, String> commandOverrides;
  final List<String> blockedSenders;

  double get panelGap => switch (density) {
    MudPanelDensity.compact => 5,
    MudPanelDensity.standard => 7,
    MudPanelDensity.comfortable => 10,
  };

  double get cellPadding => switch (density) {
    MudPanelDensity.compact => 5,
    MudPanelDensity.standard => 8,
    MudPanelDensity.comfortable => 11,
  };

  MudUiSettings copyWith({
    MudViewMode? defaultMode,
    MudTerminalTheme? defaultTheme,
    String? fontFamily,
    double? fontSize,
    double? lineHeight,
    MudPanelDensity? density,
    String? backgroundStyle,
    double? backgroundOpacity,
    bool? ansiContrastBoost,
    bool? reduceMotion,
    double? leftRailWidth,
    double? rightRailWidth,
    bool? showGps,
    bool? showCharacterCard,
    bool? showChat,
    bool? showServerMenu,
    bool? showQuickCommands,
    int? inputLines,
    int? commandHistoryLimit,
    bool? enterToSend,
    bool? arrowKeyMove,
    int? multiAccountRefreshMs,
    String? pluginPermissionScope,
    bool? triggersEnabledByDefault,
    bool? stopRobotOnError,
    int? logRetentionLimit,
    int? maxCommandsPerRun,
    bool? autoReconnect,
    int? reconnectDelaySec,
    MudEncoding? defaultEncoding,
    MudLineEnding? defaultLineEnding,
    List<MudCommand>? customShortcuts,
    List<MudCommand>? customCommands,
    List<MudCommandGroupDefinition>? customCommandGroups,
    Map<String, String>? commandOverrides,
    List<String>? blockedSenders,
  }) {
    return MudUiSettings(
      defaultMode: defaultMode ?? this.defaultMode,
      defaultTheme: defaultTheme ?? this.defaultTheme,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: (fontSize ?? this.fontSize).clamp(11.0, 24.0).toDouble(),
      lineHeight: (lineHeight ?? this.lineHeight).clamp(1.1, 2.1).toDouble(),
      density: density ?? this.density,
      backgroundStyle: backgroundStyle ?? this.backgroundStyle,
      backgroundOpacity: (backgroundOpacity ?? this.backgroundOpacity)
          .clamp(0.0, 0.22)
          .toDouble(),
      ansiContrastBoost: ansiContrastBoost ?? this.ansiContrastBoost,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      leftRailWidth: (leftRailWidth ?? this.leftRailWidth)
          .clamp(200.0, 360.0)
          .toDouble(),
      rightRailWidth: (rightRailWidth ?? this.rightRailWidth)
          .clamp(240.0, 420.0)
          .toDouble(),
      showGps: showGps ?? this.showGps,
      showCharacterCard: showCharacterCard ?? this.showCharacterCard,
      showChat: showChat ?? this.showChat,
      showServerMenu: showServerMenu ?? this.showServerMenu,
      showQuickCommands: showQuickCommands ?? this.showQuickCommands,
      inputLines: (inputLines ?? this.inputLines).clamp(1, 5),
      commandHistoryLimit: (commandHistoryLimit ?? this.commandHistoryLimit)
          .clamp(20, 500),
      enterToSend: enterToSend ?? this.enterToSend,
      arrowKeyMove: arrowKeyMove ?? this.arrowKeyMove,
      multiAccountRefreshMs:
          (multiAccountRefreshMs ?? this.multiAccountRefreshMs).clamp(
            100,
            2000,
          ),
      pluginPermissionScope:
          pluginPermissionScope ?? this.pluginPermissionScope,
      triggersEnabledByDefault:
          triggersEnabledByDefault ?? this.triggersEnabledByDefault,
      stopRobotOnError: stopRobotOnError ?? this.stopRobotOnError,
      logRetentionLimit: (logRetentionLimit ?? this.logRetentionLimit).clamp(
        100,
        3000,
      ),
      maxCommandsPerRun: (maxCommandsPerRun ?? this.maxCommandsPerRun).clamp(
        1,
        128,
      ),
      autoReconnect: autoReconnect ?? this.autoReconnect,
      reconnectDelaySec: (reconnectDelaySec ?? this.reconnectDelaySec).clamp(
        2,
        60,
      ),
      defaultEncoding: defaultEncoding ?? this.defaultEncoding,
      defaultLineEnding: defaultLineEnding ?? this.defaultLineEnding,
      customShortcuts: customShortcuts ?? this.customShortcuts,
      customCommands: customCommands ?? this.customCommands,
      customCommandGroups: customCommandGroups ?? this.customCommandGroups,
      commandOverrides: commandOverrides ?? this.commandOverrides,
      blockedSenders: blockedSenders ?? this.blockedSenders,
    );
  }

  Map<String, Object?> toJson() => {
    'defaultMode': defaultMode.name,
    'defaultTheme': defaultTheme.name,
    'fontFamily': fontFamily,
    'fontSize': fontSize,
    'lineHeight': lineHeight,
    'density': density.name,
    'backgroundStyle': backgroundStyle,
    'backgroundOpacity': backgroundOpacity,
    'ansiContrastBoost': ansiContrastBoost,
    'reduceMotion': reduceMotion,
    'leftRailWidth': leftRailWidth,
    'rightRailWidth': rightRailWidth,
    'showGps': showGps,
    'showCharacterCard': showCharacterCard,
    'showChat': showChat,
    'showServerMenu': showServerMenu,
    'showQuickCommands': showQuickCommands,
    'inputLines': inputLines,
    'commandHistoryLimit': commandHistoryLimit,
    'enterToSend': enterToSend,
    'arrowKeyMove': arrowKeyMove,
    'multiAccountRefreshMs': multiAccountRefreshMs,
    'pluginPermissionScope': pluginPermissionScope,
    'triggersEnabledByDefault': triggersEnabledByDefault,
    'stopRobotOnError': stopRobotOnError,
    'logRetentionLimit': logRetentionLimit,
    'maxCommandsPerRun': maxCommandsPerRun,
    'autoReconnect': autoReconnect,
    'reconnectDelaySec': reconnectDelaySec,
    'defaultEncoding': defaultEncoding.name,
    'defaultLineEnding': defaultLineEnding.name,
    'customShortcuts': [for (final c in customShortcuts) c.toJson()],
    'customCommands': [for (final c in customCommands) c.toJson()],
    if (customCommandGroups.isNotEmpty)
      'customCommandGroups': [
        for (final group in customCommandGroups) group.toJson(),
      ],
    if (commandOverrides.isNotEmpty) 'commandOverrides': commandOverrides,
    'blockedSenders': blockedSenders,
  };

  factory MudUiSettings.fromJson(Map<String, dynamic> json) {
    MudViewMode parseMode(Object? raw) => MudViewMode.values.firstWhere(
      (item) => item.name == '$raw',
      orElse: () => MudViewMode.jiumeng,
    );
    MudPanelDensity parseDensity(Object? raw) =>
        MudPanelDensity.values.firstWhere(
          (item) => item.name == '$raw',
          orElse: () => MudPanelDensity.standard,
        );
    List<MudCommand> parseCommands(Object? raw, List<MudCommand> fallback) {
      if (raw is! List) return fallback;
      return [
        for (final item in raw)
          if (item is Map) MudCommand.fromJson(Map<String, dynamic>.from(item)),
      ];
    }

    List<MudCommandGroupDefinition> parseGroups(Object? raw) {
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            MudCommandGroupDefinition.fromJson(Map<String, dynamic>.from(item)),
      ];
    }

    Map<String, String> parseOverrides(Object? raw) {
      if (raw is! Map) return const {};
      return {
        for (final entry in raw.entries)
          if ('${entry.key}'.trim().isNotEmpty &&
              '${entry.value}'.trim().isNotEmpty)
            '${entry.key}': '${entry.value}',
      };
    }

    double numOr(Object? raw, double fallback) =>
        raw is num ? raw.toDouble() : double.tryParse('$raw') ?? fallback;
    int intOr(Object? raw, int fallback) =>
        raw is num ? raw.toInt() : int.tryParse('$raw') ?? fallback;
    bool boolOr(Object? raw, bool fallback) => raw is bool ? raw : fallback;

    const defaults = MudUiSettings();
    return const MudUiSettings().copyWith(
      defaultMode: parseMode(json['defaultMode']),
      defaultTheme: mudTerminalThemeFromJson(
        json['defaultTheme'] ?? defaults.defaultTheme.name,
      ),
      fontFamily: json['fontFamily'] is String
          ? json['fontFamily'] as String
          : defaults.fontFamily,
      fontSize: numOr(json['fontSize'], defaults.fontSize),
      lineHeight: numOr(json['lineHeight'], defaults.lineHeight),
      density: parseDensity(json['density']),
      backgroundStyle: json['backgroundStyle'] is String
          ? json['backgroundStyle'] as String
          : defaults.backgroundStyle,
      backgroundOpacity: numOr(
        json['backgroundOpacity'],
        defaults.backgroundOpacity,
      ),
      ansiContrastBoost: boolOr(
        json['ansiContrastBoost'],
        defaults.ansiContrastBoost,
      ),
      reduceMotion: boolOr(json['reduceMotion'], defaults.reduceMotion),
      leftRailWidth: numOr(json['leftRailWidth'], defaults.leftRailWidth),
      rightRailWidth: numOr(json['rightRailWidth'], defaults.rightRailWidth),
      showGps: boolOr(json['showGps'], defaults.showGps),
      showCharacterCard: boolOr(
        json['showCharacterCard'],
        defaults.showCharacterCard,
      ),
      showChat: boolOr(json['showChat'], defaults.showChat),
      showServerMenu: boolOr(json['showServerMenu'], defaults.showServerMenu),
      showQuickCommands: boolOr(
        json['showQuickCommands'],
        defaults.showQuickCommands,
      ),
      inputLines: intOr(json['inputLines'], defaults.inputLines),
      commandHistoryLimit: intOr(
        json['commandHistoryLimit'],
        defaults.commandHistoryLimit,
      ),
      enterToSend: boolOr(json['enterToSend'], defaults.enterToSend),
      arrowKeyMove: boolOr(json['arrowKeyMove'], defaults.arrowKeyMove),
      multiAccountRefreshMs: intOr(
        json['multiAccountRefreshMs'],
        defaults.multiAccountRefreshMs,
      ),
      pluginPermissionScope: json['pluginPermissionScope'] is String
          ? json['pluginPermissionScope'] as String
          : defaults.pluginPermissionScope,
      triggersEnabledByDefault: boolOr(
        json['triggersEnabledByDefault'],
        defaults.triggersEnabledByDefault,
      ),
      stopRobotOnError: boolOr(
        json['stopRobotOnError'],
        defaults.stopRobotOnError,
      ),
      logRetentionLimit: intOr(
        json['logRetentionLimit'],
        defaults.logRetentionLimit,
      ),
      maxCommandsPerRun: intOr(
        json['maxCommandsPerRun'],
        defaults.maxCommandsPerRun,
      ),
      autoReconnect: boolOr(json['autoReconnect'], defaults.autoReconnect),
      reconnectDelaySec: intOr(
        json['reconnectDelaySec'],
        defaults.reconnectDelaySec,
      ),
      defaultEncoding: mudEncodingFromJson(json['defaultEncoding']),
      defaultLineEnding: mudLineEndingFromJson(json['defaultLineEnding']),
      customShortcuts: parseCommands(
        json['customShortcuts'],
        defaults.customShortcuts,
      ),
      customCommands: parseCommands(
        json['customCommands'],
        defaults.customCommands,
      ),
      customCommandGroups: parseGroups(json['customCommandGroups']),
      commandOverrides: parseOverrides(json['commandOverrides']),
      blockedSenders: json['blockedSenders'] is List
          ? [for (final s in json['blockedSenders'] as List) '$s']
          : const [],
    );
  }

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}

class MudWorkspaceSession {
  const MudWorkspaceSession({
    required this.id,
    required this.name,
    required this.phase,
    this.active = false,
    this.profileId = '',
    this.characterName = '',
    this.roomName = '',
    this.hpSummary = '',
    this.hpRatio,
    this.inCombat = false,
    this.robotStatus = MudRobotStatus.idle,
    this.busyLabel = '',
    this.lastMessage = '',
    this.latencyMs,
    this.unreadCount = 0,
    this.error,
  });

  final String id;
  final String name;
  final MudSessionPhase phase;
  final bool active;
  final String profileId;
  final String characterName;
  final String roomName;
  final String hpSummary;
  final double? hpRatio;
  final bool inCombat;
  final MudRobotStatus robotStatus;
  final String busyLabel;
  final String lastMessage;
  final int? latencyMs;
  final int unreadCount;
  final String? error;

  String get tabTitle {
    final shortRealm = name.length > 6 ? name.substring(0, 6) : name;
    if (characterName.trim().isNotEmpty) {
      return '$characterName($shortRealm)';
    }
    return name;
  }
}

class MudRoomEntity {
  const MudRoomEntity({
    required this.id,
    required this.name,
    this.kind = '人物',
    this.status = '',
    this.isSelf = false,
    this.hostile = false,
    this.hp,
    this.hpMax,
    this.fields = const {},
    this.actions = const [],
  });

  final String id;
  final String name;
  final String kind;
  final String status;
  final bool isSelf;
  final bool hostile;
  final String? hp;
  final String? hpMax;
  final Map<String, String> fields;
  final List<MudCommand> actions;
}

class MudRuntimeLogEntry {
  const MudRuntimeLogEntry({
    required this.id,
    required this.category,
    required this.source,
    required this.message,
    required this.timestamp,
    this.isError = false,
  });

  final String id;
  final MudLogCategory category;
  final String source;
  final String message;
  final DateTime timestamp;
  final bool isError;
}

class MudRuntimeVariable {
  const MudRuntimeVariable({
    required this.key,
    required this.value,
    this.type = 'text',
    this.scope = 'session',
    this.updatedAt,
  });

  final String key;
  final String value;
  final String type;
  final String scope;
  final DateTime? updatedAt;
}

class MudRobotStage {
  const MudRobotStage({
    required this.name,
    required this.command,
    this.waitPattern = '',
    this.delayMs = 600,
  });

  final String name;
  final String command;
  final String waitPattern;
  final int delayMs;
}

class MudRobotPlan {
  const MudRobotPlan({
    required this.id,
    required this.name,
    this.description = '',
    this.stages = const [],
    this.status = MudRobotStatus.idle,
    this.currentStageIndex = 0,
    this.runCount = 0,
    this.maxRuns = 0,
    this.lastCommand = '',
    this.waitingReceipt = '',
    this.lastError,
  });

  final String id;
  final String name;
  final String description;
  final List<MudRobotStage> stages;
  final MudRobotStatus status;
  final int currentStageIndex;
  final int runCount;
  final int maxRuns;
  final String lastCommand;
  final String waitingReceipt;
  final String? lastError;

  String get currentStageName {
    if (stages.isEmpty) return '暂无步骤';
    final idx = currentStageIndex.clamp(0, stages.length - 1);
    return stages[idx].name;
  }

  MudRobotPlan copyWith({
    String? id,
    String? name,
    String? description,
    List<MudRobotStage>? stages,
    MudRobotStatus? status,
    int? currentStageIndex,
    int? runCount,
    int? maxRuns,
    String? lastCommand,
    String? waitingReceipt,
    String? lastError,
    bool clearError = false,
  }) {
    return MudRobotPlan(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      stages: stages ?? this.stages,
      status: status ?? this.status,
      currentStageIndex: currentStageIndex ?? this.currentStageIndex,
      runCount: runCount ?? this.runCount,
      maxRuns: maxRuns ?? this.maxRuns,
      lastCommand: lastCommand ?? this.lastCommand,
      waitingReceipt: waitingReceipt ?? this.waitingReceipt,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class MudPluginRecord {
  const MudPluginRecord({
    required this.definition,
    required this.status,
    this.permissions = const ['读取快照', '发送命令', '注册定时器'],
    this.lastError,
    this.sourcePreview = '',
  });

  final MudPluginDefinition definition;
  final MudPluginStatus status;
  final List<String> permissions;
  final String? lastError;
  final String sourcePreview;

  MudPluginRecord copyWith({
    MudPluginDefinition? definition,
    MudPluginStatus? status,
    List<String>? permissions,
    String? lastError,
    bool clearError = false,
    String? sourcePreview,
  }) {
    return MudPluginRecord(
      definition: definition ?? this.definition,
      status: status ?? this.status,
      permissions: permissions ?? this.permissions,
      lastError: clearError ? null : (lastError ?? this.lastError),
      sourcePreview: sourcePreview ?? this.sourcePreview,
    );
  }
}

class MudGpsNode {
  const MudGpsNode({
    required this.id,
    required this.name,
    this.area = '当前区域',
    this.exits = const {},
    this.x = 0,
    this.y = 0,
    this.tags = const [],
  });

  final String id;
  final String name;
  final String area;
  final Map<String, String> exits;
  final int x;
  final int y;
  final List<String> tags;
}

class MudGpsState {
  const MudGpsState({
    this.nodes = const {},
    this.currentRoomId,
    this.navigating = false,
    this.targetRoomId,
    this.route = const [],
    this.statusText = '未定位',
  });

  final Map<String, MudGpsNode> nodes;
  final String? currentRoomId;
  final bool navigating;
  final String? targetRoomId;
  final List<String> route;
  final String statusText;

  MudGpsNode? get currentNode =>
      currentRoomId == null ? null : nodes[currentRoomId];

  MudGpsState copyWith({
    Map<String, MudGpsNode>? nodes,
    String? currentRoomId,
    bool? navigating,
    String? targetRoomId,
    bool clearTarget = false,
    List<String>? route,
    String? statusText,
  }) {
    return MudGpsState(
      nodes: nodes ?? this.nodes,
      currentRoomId: currentRoomId ?? this.currentRoomId,
      navigating: navigating ?? this.navigating,
      targetRoomId: clearTarget ? null : (targetRoomId ?? this.targetRoomId),
      route: route ?? this.route,
      statusText: statusText ?? this.statusText,
    );
  }
}

class MudChronicleMetrics {
  const MudChronicleMetrics({
    this.commandCount = 0,
    this.triggerHits = 0,
    this.robotRuns = 0,
    this.combatEvents = 0,
    this.errorCount = 0,
    this.connectedSeconds = 0,
    this.topCommands = const {},
    this.realmSessions = const {},
  });

  final int commandCount;
  final int triggerHits;
  final int robotRuns;
  final int combatEvents;
  final int errorCount;
  final int connectedSeconds;
  final Map<String, int> topCommands;
  final Map<String, int> realmSessions;

  bool get isEmpty =>
      commandCount == 0 &&
      triggerHits == 0 &&
      robotRuns == 0 &&
      combatEvents == 0 &&
      connectedSeconds == 0;

  MudChronicleMetrics copyWith({
    int? commandCount,
    int? triggerHits,
    int? robotRuns,
    int? combatEvents,
    int? errorCount,
    int? connectedSeconds,
    Map<String, int>? topCommands,
    Map<String, int>? realmSessions,
  }) {
    return MudChronicleMetrics(
      commandCount: commandCount ?? this.commandCount,
      triggerHits: triggerHits ?? this.triggerHits,
      robotRuns: robotRuns ?? this.robotRuns,
      combatEvents: combatEvents ?? this.combatEvents,
      errorCount: errorCount ?? this.errorCount,
      connectedSeconds: connectedSeconds ?? this.connectedSeconds,
      topCommands: topCommands ?? this.topCommands,
      realmSessions: realmSessions ?? this.realmSessions,
    );
  }
}

class MudSessionRuntimeView {
  const MudSessionRuntimeView({
    this.commandHistory = const [],
    this.rules = const [],
    this.triggerHitCounts = const {},
    this.robots = const [],
    this.plugins = const [],
    this.logs = const [],
    this.gps = const MudGpsState(),
    this.metrics = const MudChronicleMetrics(),
    this.entities = const [],
    this.sceneActions = const [],
    this.inCombat = false,
    this.latencyMs,
    this.busyLabel = '',
    this.lastSendError,
    this.variables = const [],
    this.chronicle = const MudChronicleSnapshot(),
    this.replay = const MudReplaySnapshot(),
  });

  final List<String> commandHistory;
  final List<MudAutomationRule> rules;
  final Map<String, int> triggerHitCounts;
  final List<MudRobotPlan> robots;
  final List<MudPluginRecord> plugins;
  final List<MudRuntimeLogEntry> logs;
  final MudGpsState gps;
  final MudChronicleMetrics metrics;
  final List<MudRoomEntity> entities;
  final List<MudCommand> sceneActions;
  final bool inCombat;
  final int? latencyMs;
  final String busyLabel;
  final String? lastSendError;
  final List<MudRuntimeVariable> variables;
  final MudChronicleSnapshot chronicle;
  final MudReplaySnapshot replay;

  MudSessionRuntimeView copyWith({MudReplaySnapshot? replay}) {
    return MudSessionRuntimeView(
      commandHistory: commandHistory,
      rules: rules,
      triggerHitCounts: triggerHitCounts,
      robots: robots,
      plugins: plugins,
      logs: logs,
      gps: gps,
      metrics: metrics,
      entities: entities,
      sceneActions: sceneActions,
      inCombat: inCombat,
      latencyMs: latencyMs,
      busyLabel: busyLabel,
      lastSendError: lastSendError,
      variables: variables,
      chronicle: chronicle,
      replay: replay ?? this.replay,
    );
  }

  int get activeTriggerCount => rules
      .where((r) => r.enabled && r.kind == MudAutomationKind.trigger)
      .length;

  int get activeRobotCount =>
      robots.where((r) => r.status == MudRobotStatus.running).length;

  int get activePluginCount =>
      plugins.where((p) => p.status == MudPluginStatus.enabled).length;
}

/// Extract interactive room entities from unified snapshot events or room text
/// without hardcoding any server protocol.
List<MudRoomEntity> extractRoomEntities(
  MudSnapshot snapshot,
  MudServerProfile? profile,
) {
  final found = <String, MudRoomEntity>{};
  for (final item in snapshot.roomEntities) {
    found[item.id] = MudRoomEntity(
      id: item.id,
      name: item.name,
      kind: item.kind,
      status: item.status,
      isSelf: item.isSelf,
      hostile: item.hostile,
      hp: item.hp,
      hpMax: item.hpMax,
      fields: item.fields,
      actions: item.actions.isEmpty
          ? _defaultEntityActions(item.id, profile: profile, person: item.kind != '物件')
          : item.actions,
    );
  }
  if (found.isNotEmpty) return found.values.toList(growable: false);
  final objectEvents = snapshot.events.where(
    (event) =>
        event.data['entities'] is List ||
        event.data['objects'] is List ||
        event.data['removeObject'] != null,
  );
  for (final event in objectEvents) {
    final rawEntities = event.data['entities'] ?? event.data['objects'];
    if (rawEntities is List) {
      found.clear();
      for (final item in rawEntities) {
        if (item is Map) {
          final name = '${item['name'] ?? item['label'] ?? ''}'.trim();
          final id = '${item['id'] ?? name}'.trim();
          if (name.isEmpty) continue;
          found[id] = MudRoomEntity(
            id: id,
            name: name,
            kind: '${item['kind'] ?? item['type'] ?? '人物'}',
            status: '${item['status'] ?? ''}',
            isSelf: item['isSelf'] == true,
            hostile: item['hostile'] == true,
            hp: item['hp']?.toString(),
            hpMax: item['hpMax']?.toString(),
            fields: {
              for (final entry in item.entries)
                '${entry.key}': '${entry.value}',
            },
            actions: item['actions'] is List
                ? [
                    for (final action in item['actions'] as List)
                      if (action is Map)
                        MudCommand.fromJson(Map<String, dynamic>.from(action)),
                  ]
                : _defaultEntityActions(id, profile: profile, person: item['kind'] != '物件'),
          );
        }
      }
    }
    final removed = '${event.data['removeObject'] ?? ''}'.trim();
    if (removed.isNotEmpty) {
      found.remove(removed);
      found.removeWhere(
        (id, entity) =>
            id.toLowerCase() == removed.toLowerCase() || entity.name == removed,
      );
    }
  }
  if (found.isEmpty) {
    final pattern = RegExp(
      r'^\s*([^\[\]（）()]{2,20})\s*[(（]([A-Za-z][A-Za-z0-9 _-]{1,24})[)）]',
    );
    final terminalLines = snapshot.displayTerminalLines;
    final recent = terminalLines.length > 40
        ? terminalLines.sublist(terminalLines.length - 40)
        : terminalLines;
    final inventoryIds = {
      for (final item in snapshot.inventory) item.id.toLowerCase(),
    };
    for (final line in recent) {
      final text = line.text.trim();
      if (text.isEmpty || text.startsWith('>') || text.contains('×')) continue;
      final match = pattern.firstMatch(text);
      if (match == null) continue;
      final name = match.group(1)!.trim();
      final id = match.group(2)!.trim().toLowerCase();
      if (inventoryIds.contains(id)) continue;
      found.putIfAbsent(
        id,
        () => MudRoomEntity(
          id: id,
          name: name,
          kind: text.contains('尸') || text.contains('箱') || text.contains('剑')
              ? '物件'
              : '人物',
          hostile: text.contains('敌') || text.contains('杀'),
          actions: _defaultEntityActions(id, profile: profile, person: true),
        ),
      );
      if (found.length >= 16) break;
    }
  }
  return found.values.toList(growable: false);
}

List<MudCommand> _defaultEntityActions(
  String id, {
  MudServerProfile? profile,
  bool person = true,
}) {
  final definitions = mudObjectActionDefinitions(
    profile?.metadata['objectActions'],
  );
  return [
    for (final action in mudObjectActions(
      id,
      person: person,
      definitions: definitions.isEmpty ? null : definitions,
    ))
      MudCommand.fromJson({
        ...action,
        'group': '对象',
      }),
  ];
}
