/*
 * [INPUT]: 用户在工作台、功能中心、设置中心、弹窗中触发的交互意图。
 * [OUTPUT]: 统一的回调契约 MudWorkspaceActions，隔离展示层与会话宿主管控。
 * [POS]: V2 UI 交互接口层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'package:flutter/foundation.dart';

import '../protocol.dart';
import '../remote_common.dart';
import '../update.dart';
import 'mud_ui_models.dart';

class MudRealmCredentials {
  const MudRealmCredentials({
    this.account = '',
    this.passcode = '',
    this.verify = '',
    this.register = false,
    this.realmKey = '',
    this.accountEmail = '',
  });

  final String account;
  final String passcode;
  final String verify;
  final bool register;
  final String realmKey;
  final String accountEmail;
}

class MudWorkspaceActions {
  const MudWorkspaceActions({
    this.onSelectSession,
    this.onCloseSession,
    this.onReconnectSession,
    this.onDisconnectSession,
    this.onNewSessionForProfile,
    this.onSelectProfile,
    this.onEnterProfile,
    this.onImportProfileJson,
    this.onSaveProfile,
    this.onDeleteProfile,
    this.onTestProfile,
    this.onSettingsChanged,
    this.onClearTerminal,
    this.onClearChat,
    this.onClearLogs,
    this.onClearDiagnostics,
    this.onClearReplay,
    this.onToggleRule,
    this.onSaveRule,
    this.onDeleteRule,
    this.onStartRobot,
    this.onPauseRobot,
    this.onStopRobot,
    this.onSaveRobot,
    this.onDeleteRobot,
    this.onTogglePlugin,
    this.onSavePluginConfig,
    this.onImportPlugin,
    this.onDeletePlugin,
    this.onSaveVariable,
    this.onDeleteVariable,
    this.onGpsLocate,
    this.onImportGpsMap,
    this.onGpsNavigate,
    this.onGpsStop,
    this.onStartRemote,
    this.onStopRemote,
    this.onRefreshRemoteToken,
    this.onDisconnectRemoteClients,
    this.onCheckUpdate,
    this.onDownloadUpdate,
  });

  final ValueChanged<String>? onSelectSession;
  final ValueChanged<String>? onCloseSession;
  final ValueChanged<String>? onReconnectSession;
  final ValueChanged<String>? onDisconnectSession;
  final ValueChanged<MudServerProfile>? onNewSessionForProfile;
  final ValueChanged<MudServerProfile>? onSelectProfile;
  final Future<void> Function(
    MudServerProfile profile,
    MudRealmCredentials credentials,
  )?
  onEnterProfile;
  final Future<String?> Function(String jsonText)? onImportProfileJson;
  final ValueChanged<MudServerProfile>? onSaveProfile;
  final ValueChanged<String>? onDeleteProfile;
  final Future<String> Function(MudServerProfile profile)? onTestProfile;
  final ValueChanged<MudUiSettings>? onSettingsChanged;
  final VoidCallback? onClearTerminal;
  final VoidCallback? onClearChat;
  final VoidCallback? onClearLogs;
  final VoidCallback? onClearDiagnostics;
  final VoidCallback? onClearReplay;
  final void Function(String ruleId, bool enabled)? onToggleRule;
  final ValueChanged<MudAutomationRule>? onSaveRule;
  final ValueChanged<String>? onDeleteRule;
  final ValueChanged<String>? onStartRobot;
  final ValueChanged<String>? onPauseRobot;
  final ValueChanged<String>? onStopRobot;
  final ValueChanged<MudRobotPlan>? onSaveRobot;
  final ValueChanged<String>? onDeleteRobot;
  final void Function(String pluginId, bool enabled)? onTogglePlugin;
  final Future<String?> Function(String pluginId, Map<String, Object?> cfg)?
  onSavePluginConfig;
  final Future<String?> Function(MudPluginDefinition def, String source)?
  onImportPlugin;
  final ValueChanged<String>? onDeletePlugin;
  final ValueChanged<MudRuntimeVariable>? onSaveVariable;
  final ValueChanged<String>? onDeleteVariable;
  final VoidCallback? onGpsLocate;
  final Future<String?> Function(String source)? onImportGpsMap;
  final ValueChanged<String>? onGpsNavigate;
  final VoidCallback? onGpsStop;
  final Future<MudRemoteAccessInfo?> Function()? onStartRemote;
  final Future<void> Function()? onStopRemote;
  final Future<MudRemoteAccessInfo?> Function()? onRefreshRemoteToken;
  final Future<void> Function()? onDisconnectRemoteClients;
  final Future<MudUpdateInfo?> Function()? onCheckUpdate;
  final Future<MudUpdateDownload?> Function(MudUpdateInfo info)?
  onDownloadUpdate;
}

class MudRemoteClientStatus {
  const MudRemoteClientStatus({
    required this.id,
    required this.address,
    required this.connectedAt,
  });

  final String id;
  final String address;
  final DateTime connectedAt;
}

class MudRemoteUiSnapshot {
  const MudRemoteUiSnapshot({
    this.running = false,
    this.info,
    this.clients = const [],
    this.lastError,
  });

  final bool running;
  final MudRemoteAccessInfo? info;
  final List<MudRemoteClientStatus> clients;
  final String? lastError;
}
