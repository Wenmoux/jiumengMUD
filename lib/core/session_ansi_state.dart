// [INPUT]: ANSI 端点适配包、个人频道、目录、查询、登录和房间采集状态。
// [OUTPUT]: 当前及待切换适配包、登录提示默认值、频道归属、使命请求与查询状态。
// [POS]: 与 ANSI 收包、目录、人物和面板 part 共用的生命周期状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

typedef _AnsiAdapterSelection = ({
  AnsiAdapterPackage? package,
  bool imported,
  AnsiLineRules? loginDefaults,
});
const _noAnsiAdapter = (package: null, imported: false, loginDefaults: null);

class _AnsiRefresh {
  AnsiPanelType? Function(String order)? classifyCommand;
  String Function(String order)? catalogKeyForCommand;
  String? Function(String? order)? targetOfCommand;
  String Function()? inventoryCommand;
  bool capturePublicChat = false;
  Map<String, ChatCategory?> channelOverrides = const {};
  Map<String, ChatCategory?> channels = const {};
  ChatCategory? channelOf(String line) {
    final querying =
        panels.waiting ||
        automationQuery != null ||
        actorProbe != null ||
        autoHealth.waiting;
    final visible = AnsiRendition.text(line);
    final numericReply =
        querying &&
        RegExp(r'^\s*>?\s*【[^】]+】\s*[:：]?\s*[+-]?\d').hasMatch(visible);
    // 查询中无发言人分隔的未知括号行属于正文，避免把字段误当成公频。
    final publicReply = RegExp(r'^\s*>?\s*【[^】]+】\s*[^:：\r\n]+[:：]')
        .hasMatch(visible);
    return ansiChatCategory(
      line,
      matchLine: numericReply ? null : selection.package?.lines.chat,
      overrides: numericReply
          ? {
              for (final entry in channels.entries)
                if (!entry.key.contains('*')) entry.key: entry.value,
            }
          : channels,
      fallbackUnknown:
          capturePublicChat && !numericReply && (!querying || publicReply),
    );
  }

  void refreshChannels() {
    channels = {...?selection.package?.channels, ...channelOverrides};
    panels.channelOf = channelOf;
    panels.classifyCommand = classifyCommand;
    panels.catalogKeyForCommand = catalogKeyForCommand;
    panels.targetOfCommand = targetOfCommand;
    panels.inventoryCommand = inventoryCommand?.call() ?? 'inventory';
    panels.storageDefinitions = selection.package?.storage ?? const [];
    panels.clientActions = selection.package?.clientActions ?? const {};
    inventory.equipmentActions = selection.package?.equipmentActions;
    panels.actorActions = (target, vendor) {
      final defaults = AnsiActor.actions(target, vendor: vendor);
      final configured =
          selection.package?.lines.actions(target, true, vendor: vendor) ??
          const <GameAction>[];
      final merged = <String, GameAction>{
        for (final action in defaults) AnsiActor.actionKey(action): action,
        for (final action in configured) AnsiActor.actionKey(action): action,
      };
      return merged.values.toList();
    };
  }

  String recordSuffix = '';
  int adapterGeneration = -1;
  int adapterRevision = 0;
  _AnsiAdapterSelection selection = _noAnsiAdapter;
  _AnsiAdapterSelection? pendingAdapter;
  bool get adapterActivationPending => pendingAdapter != null;

  void activatePendingAdapter() {
    selection = pendingAdapter!;
    pendingAdapter = null;
    refreshChannels();
  }

  void clearAdapter() {
    selection = _noAnsiAdapter;
    pendingAdapter = null;
    channelOverrides = const {};
    ruleEvaluations = 0;
    refreshChannels();
  }

  AnsiAdapterMatch? ruleMatch;
  int ruleParseRevision = -1;
  int ruleEvaluations = 0;
  final ruleOrigins = <CatalogRequest, String>{};
  _AnsiAutomationQuery? automationQuery;
  CatalogRequest? catalogRequest;
  CatalogRequest? catalogRootRequest;
  final catalogActions = <int, GameAction>{};
  int catalogActionSerial = 0;
  int catalogFormEpoch = 0;
  List<CatalogEntry>? formObjects;
  List<GameEvent> catalogRootEvents = const [];
  List<GameAction> catalogRootNavigation = const [];
  CatalogEntry? catalogSubject;
  Map<String, int> catalogVersions = const {};
  Timer? drainTimeout;
  bool waitingEquipmentChange = false;
  bool ampCatalog = false;
  bool get queryDraining => drainTimeout != null;
  bool rawMode = false, manualRaw = false;
  bool recoveringQuery = false;
  bool queryDispatch = false;
  bool ampDrain = false;
  final roomCandidate = <String>[];
  bool queryRoom = false;
  void Function()? queuedPanel;
  bool queuedReadOnly = false;
  _AnsiPanelRepeat? repeat;
  bool backgroundSkillQuery = false;
  int actorFactsRevision = -1;
  final actorVendors = <String, bool>{};
  final actorTopics = <String, List<GameAction>>{};
  _AnsiActorProbe? actorProbe;
  final inventory = AnsiAmpInventory();
  bool ampInventoryQuery = false,
      ampInventoryUnavailable = false,
      ampAdvertised = false;
  String? inventoryFallback;
  final autoHealth = _AnsiAutoHealth();
  final skills = AnsiSkills();
  final status = AnsiStatusObserver();
  bool initialStatus = false;
  bool connectCommandsStarted = false;
  final panels = AnsiPanels();
  GameEvent? anchor;
  Timer? panelTimeout;
  Timer? equipmentReceiptTimer;
  final environment = AnsiEnvironment();
  Timer? environmentTimeout;
  bool entered = false;
  String loginSuffix = '';
  int loginPosition = 0;
  final takeoverMarkers = <String, int>{};
  Timer? look;
  void reset({bool keepAdapter = false}) {
    recordSuffix = '';
    automationQuery?.timeout?.cancel();
    automationQuery = null;
    catalogRequest = null;
    catalogRootRequest = null;
    catalogActions.clear();
    catalogActionSerial = 0;
    catalogFormEpoch++;
    formObjects = null;
    catalogRootEvents = const [];
    catalogRootNavigation = const [];
    catalogSubject = null;
    catalogVersions = const {};
    drainTimeout?.cancel();
    drainTimeout = null;
    waitingEquipmentChange = false;
    ampCatalog = false;
    equipmentReceiptTimer?.cancel();
    equipmentReceiptTimer = null;
    rawMode = manualRaw = false;
    recoveringQuery = false;
    queryDispatch = false;
    ampDrain = false;
    roomCandidate.clear();
    queryRoom = false;
    queuedPanel = null;
    queuedReadOnly = false;
    repeat?.next?.cancel();
    repeat = null;
    backgroundSkillQuery = false;
    actorFactsRevision = -1;
    actorVendors.clear();
    actorTopics.clear();
    actorProbe?.timeout?.cancel();
    actorProbe = null;
    inventory.clear();
    ampInventoryQuery = ampInventoryUnavailable = ampAdvertised = false;
    inventoryFallback = null;
    autoHealth.reset();
    skills.clear();
    skills.probing = false;
    status.clear();
    initialStatus = false;
    connectCommandsStarted = false;
    panelTimeout?.cancel();
    panelTimeout = null;
    equipmentReceiptTimer?.cancel();
    equipmentReceiptTimer = null;
    panels.clear();
    if (!keepAdapter) {
      clearAdapter();
    } else if (adapterActivationPending) {
      activatePendingAdapter();
    } else {
      refreshChannels();
    }
    ruleMatch = null;
    ruleParseRevision = -1;
    ruleOrigins.clear();
    anchor = null;
    environmentTimeout?.cancel();
    environmentTimeout = null;
    environment.clear();
    look?.cancel();
    look = null;
    entered = false;
    loginSuffix = '';
    loginPosition = 0;
    takeoverMarkers.clear();
  }
}
