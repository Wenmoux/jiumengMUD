// [INPUT]: 区服适配包、服务端菜单、会话面板和日志、门派姿态与端点偏好。
// [OUTPUT]: 青竹经卷人物志状态控制器：自定义分栏、按命令采集回包、按模板分配快照及离线演示。
// [POS]: 人物志 UI 的独立状态管理层；不修改 lib/core 协议状态，关闭时释放监听与定时器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/ansi_adapter_rules.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../preferences/preferences.dart';
import 'character_folio_models.dart';
import 'character_folio_parser.dart';
import 'cultivation_models.dart';
import 'cultivation_wheel.dart';

class CharacterFolioController extends ChangeNotifier {
  CharacterFolioController({
    required this.session,
    this.cultivation,
    this.onNotice,
  }) {
    session.addListener(_onSessionChanged);
    cultivation?.addListener(_onCultivationChanged);
    _generation = session.ansiAdapterContext.generation;
    _tabs = _defaultTabs();
    _activeTabId = _tabs.first.id;
  }

  final GameSession session;
  final CultivationController? cultivation;
  final ValueChanged<String>? onNotice;

  bool _isOpen = false;
  bool _showRaw = false;
  bool _disposed = false;
  List<CharacterFolioTab> _tabs = const [];
  String _activeTabId = 'vitals';
  String? _loadedScope;
  bool _customTabs = false;
  late int _generation;
  AnsiAdapterPackage? _tabAdapter;
  Map<String, String> _serverCommands = const {};
  (List<GameAction>, List<GameAction>, String)? _serverInputs;
  bool _loading = false;
  VoidCallback? _afterLoad;
  String? _customSect;
  CultivationPose? _manualPreviewPose;
  String? _selectedEquipSlotKey;
  final Map<String, FolioTabSnapshot> _snapshots = {};

  // 实时回包抓取状态（同时兼容面板型与日志流型指令）
  String? _pendingTabId;
  String? _pendingCommand;
  int _captureLogStart = 0;
  Timer? _settleTimer;
  Timer? _timeoutTimer;
  Timer? _queueTimer;
  final List<String> _refreshQueue = [];
  int _loadRevision = 0;

  bool get isOpen => _isOpen;
  bool get showRaw => _showRaw;
  bool get isRefreshingAll => _refreshQueue.isNotEmpty;
  List<CharacterFolioTab> get tabs => List.unmodifiable(_tabs);
  List<CharacterFolioTab> get visibleTabs {
    final enabled = _tabs.where((t) => t.enabled).toList();
    return enabled.isEmpty ? List.unmodifiable(_tabs) : enabled;
  }

  String get activeTabId => _activeTabId;
  CharacterFolioTab get activeTab => visibleTabs.firstWhere(
    (t) => t.id == _activeTabId,
    orElse: () => visibleTabs.first,
  );
  FolioTabSnapshot get activeSnapshot =>
      _snapshots[activeTab.id] ?? const FolioTabSnapshot();
  CultivationPose get displayPose =>
      _manualPreviewPose ?? cultivation?.effectivePose ?? CultivationPose.idle;
  String? get selectedEquipSlotKey => _selectedEquipSlotKey;

  FolioTabSnapshot snapshotFor(String tabId) =>
      _snapshots[tabId] ?? const FolioTabSnapshot();

  Iterable<FolioParsedData> _parsedFor(FolioTabTemplate template) sync* {
    final active = activeTab;
    if (active.template == template) yield activeSnapshot.parsed;
    for (final tab in visibleTabs) {
      if (tab.id != active.id && tab.template == template) {
        yield snapshotFor(tab.id).parsed;
      }
    }
  }

  Iterable<FolioParsedData> get _identity sync* {
    yield* _parsedFor(FolioTabTemplate.profile);
    yield* _parsedFor(FolioTabTemplate.attributes);
    yield* _parsedFor(FolioTabTemplate.vitals);
  }

  String get characterName {
    for (final data in _identity) {
      final parsedName = data.characterName?.trim();
      if (parsedName != null && parsedName.isNotEmpty) return parsedName;
    }
    for (final item in session.statusValues) {
      final label = item.name.split(RegExp(r'[.：:]')).first.trim();
      if (const {'姓名', '名字', '角色名'}.contains(label)) {
        final v = visibleText(item.value).trim();
        if (v.isNotEmpty) return v;
      }
    }
    return '行者';
  }

  String? get customSect => _customSect;

  String? get matchedSect {
    for (final data in _identity) {
      final parsedSect = data.sect?.trim();
      if (parsedSect != null && parsedSect.isNotEmpty) return parsedSect;
    }
    for (final item in session.statusValues) {
      final label = item.name.split(RegExp(r'[.：:]')).first.trim();
      if (const {'门派', '所属门派', '师承', '宗门', '帮派'}.contains(label)) {
        final v = visibleText(item.value).trim();
        if (v.isNotEmpty && v != '-' && v != '—' && v != '无') return v;
      }
    }
    return null;
  }

  String get sectLabel {
    final custom = _customSect?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    final matched = matchedSect;
    if (matched != null && matched.isNotEmpty) return matched;
    return '未定门派';
  }

  Future<void> setCustomSect(String? sect) async {
    final trimmed = sect?.trim() ?? '';
    _customSect = trimmed.isEmpty
        ? null
        : (trimmed.length > 16 ? trimmed.substring(0, 16) : trimmed);
    notifyListeners();
    try {
      await ClientPreferences.instance.saveCharacterFolioSect(
        _currentScope(),
        _customSect,
      );
    } catch (_) {
      onNotice?.call('门派设置保存失败，请检查配置目录权限。');
    }
  }

  String get titleLabel {
    for (final data in _identity) {
      final parsedTitle = data.title?.trim();
      if (parsedTitle != null && parsedTitle.isNotEmpty) return parsedTitle;
    }
    for (final item in session.statusValues) {
      final label = item.name.split(RegExp(r'[.：:]')).first.trim();
      if (const {'称号', '头衔', '称谓'}.contains(label)) {
        final v = visibleText(item.value).trim();
        if (v.isNotEmpty) return v;
      }
    }
    return displayPose.verb;
  }

  String? get realmLevelLabel {
    for (final data in _identity) {
      final lv = data.realmLevel?.trim();
      if (lv != null && lv.isNotEmpty) return lv;
    }
    for (final item in session.statusValues) {
      final label = item.name.split(RegExp(r'[.：:]')).first.trim();
      if (label == '等级') {
        final v = visibleText(item.value).trim();
        if (v.isNotEmpty) return v;
      }
    }
    return null;
  }

  List<FolioVital> get sidebarVitals {
    final source =
        _parsedFor(FolioTabTemplate.vitals)
            .map((data) => data.vitals)
            .where((vitals) => vitals.isNotEmpty)
            .firstOrNull ??
        CharacterFolioParser.parseVitals(liveStatus: session.statusValues)
            .vitals;
    if (source.isEmpty) return const [];
    const preferred = ['气血', '内力', '精神', '法力', '精气', '精力'];
    final ordered = <FolioVital>[];
    for (final name in preferred) {
      final found = source.where((v) => v.name == name).firstOrNull;
      if (found != null) ordered.add(found);
    }
    for (final v in source) {
      if (!ordered.any((item) => item.name == v.name)) ordered.add(v);
    }
    return ordered.take(3).toList();
  }

  List<FolioAttrPair> get sidebarSeals {
    final map = <String, String>{};
    void put(String label, String value) {
      final clean = visibleText(value).trim();
      if (clean.isEmpty || clean == '—') return;
      map.putIfAbsent(label, () => clean);
    }

    for (final item in session.statusValues) {
      final label = item.name.split(RegExp(r'[.：:]')).first.trim();
      if (const {'修为', '道行', '境界', '等级', '潜能', '经验'}.contains(label)) {
        put(label, item.value);
      }
    }
    for (final data in _identity) {
      for (final pair in data.metrics) {
        put(pair.label, pair.value);
      }
      for (final group in data.groups) {
        for (final pair in group.items) {
          put(pair.label, pair.value);
        }
      }
    }

    const order = ['修为', '境界', '道行', '等级', '潜能', '经验'];
    final seals = <FolioAttrPair>[];
    for (final key in order) {
      final val = map[key];
      if (val != null) seals.add(FolioAttrPair(label: key, value: val));
      if (seals.length >= 2) break;
    }
    return seals;
  }

  bool get _demo => session.phase == SessionPhase.demo;

  List<CharacterFolioTab> _defaultTabs() {
    if (_demo) {
      return CharacterFolioTab.defaultsFor(
        statusCommand: 'hp',
        profileCommand: 'score',
        attributesCommand: 'score1',
        equipmentCommand: 'equipment',
      );
    }
    final adapter = session.activeAnsiAdapter;
    _tabAdapter = adapter;
    _serverInputs = _currentServerInputs;
    _serverCommands = _readServerCommands();
    return CharacterFolioTab.defaultsFor(
      isAnsi: session.isAnsi,
      structured: session.isAnsi && session.usesStructuredTransport,
      statusCommand:
          adapter?.commandFor('status') ?? adapter?.refresh['status'],
      profileCommand:
          adapter?.commandFor('profile') ?? adapter?.commandFor('character'),
      equipmentCommand:
          adapter?.commandFor('equipment') ?? adapter?.refresh['equipment'],
      attributesCommand:
          adapter?.commandFor('attributes') ?? adapter?.refresh['attributes'],
      structuredCommands: _serverCommands,
    );
  }

  (List<GameAction>, List<GameAction>, String)? get _currentServerInputs {
    if (session.isAnsi && !session.usesStructuredTransport) return null;
    return (session.shortcuts, session.titleActions, session.status);
  }

  Map<String, String> _readServerCommands() {
    if (_serverInputs == null) return const {};
    return CharacterFolioTab.serverCommands(
      session.shortcuts.followedBy(session.titleActions),
      status: session.isAnsi ? const [] : session.statusValues,
      queries: _tabAdapter?.folioQueries,
    );
  }

  String _currentScope() => _demo ? 'zj-demo' : session.ansiShortcutScope();

  void _replaceTabs(List<CharacterFolioTab> next, {bool fromServer = false}) {
    if (!fromServer) {
      _cancelRefreshQueue();
      _clearCapture();
    }
    final previous = {for (final tab in _tabs) tab.id: tab};
    _tabs = next;
    _ensureActiveTabValid();
    final retained = {
      for (final tab in visibleTabs)
        if (previous[tab.id]?.command == tab.command) tab.id,
    };
    _refreshQueue.removeWhere((id) => !retained.contains(id));
    if (_pendingTabId != null && !retained.contains(_pendingTabId)) {
      _cancelRefreshQueue();
      _clearCapture();
    }
    _snapshots.removeWhere((id, _) => !retained.contains(id));
    for (final tab in visibleTabs) {
      final old = previous[tab.id];
      final snapshot = _snapshots[tab.id];
      if (!_demo && snapshot != null && old?.template != tab.template) {
        _storeParsedSnapshot(
          tab,
          rawText: snapshot.rawText,
          inventory: snapshot.inventory,
          actions: snapshot.actions,
          configuredFields: snapshot.configuredFields,
          loading: false,
        );
      }
    }
    if (_demo) {
      _seedDemoSnapshots();
    } else {
      _syncLiveVitals();
    }
    _ensureEquipSelection();
  }

  Future<void> load() async {
    final revision = ++_loadRevision;
    final scope = _currentScope();
    if (_loadedScope != scope) {
      _afterLoad = null;
      _customTabs = false;
      _customSect = null;
      _snapshots.clear();
      _replaceTabs(_defaultTabs());
    }
    _loadedScope = scope;
    _loading = true;
    List<CharacterFolioTab>? restored;
    String? savedSect;
    try {
      final raw = await ClientPreferences.instance.loadCharacterFolioTabs(
        scope,
      );
      if (raw != null && raw.isNotEmpty) {
        final parsed = raw
            .map(CharacterFolioTab.fromJson)
            .whereType<CharacterFolioTab>()
            .toList();
        if (parsed.isNotEmpty) restored = parsed;
      }
      savedSect = await ClientPreferences.instance.loadCharacterFolioSect(
        scope,
      );
    } catch (_) {
      if (_disposed || revision != _loadRevision) return;
      _afterLoad = null;
      onNotice?.call('人物志设置读取失败，请检查配置目录权限。');
    }
    if (_disposed || revision != _loadRevision || scope != _currentScope()) {
      return;
    }
    _loading = false;
    _customTabs = restored != null;
    _customSect = savedSect;
    _replaceTabs(restored ?? _defaultTabs());
    final resume = _afterLoad;
    _afterLoad = null;
    if (resume != null) {
      resume();
    } else {
      notifyListeners();
    }
  }

  void _applyUserTabs(List<CharacterFolioTab>? tabs) {
    ++_loadRevision;
    _loading = false;
    _afterLoad = null;
    _loadedScope = _currentScope();
    _customTabs = tabs != null;
    _replaceTabs(tabs ?? _defaultTabs());
    notifyListeners();
  }

  Future<void> updateTabs(List<CharacterFolioTab> next) async {
    if (next.isEmpty) return;
    final sanitized = List<CharacterFolioTab>.from(next);
    if (!sanitized.any((t) => t.enabled)) {
      sanitized[0] = sanitized[0].copyWith(enabled: true);
    }
    _applyUserTabs(sanitized);
    try {
      await ClientPreferences.instance.saveCharacterFolioTabs(_currentScope(), [
        for (final tab in sanitized) tab.toJson(),
      ]);
    } catch (_) {
      onNotice?.call('人物分栏设置保存失败，请检查配置目录权限。');
    }
  }

  Future<void> resetDefaultTabs() async {
    _applyUserTabs(null);
    try {
      await ClientPreferences.instance.saveCharacterFolioTabs(
        _currentScope(),
        null,
      );
    } catch (_) {
      onNotice?.call('恢复默认分栏失败，请检查配置目录权限。');
    }
  }

  bool _deferOpen(VoidCallback resume) {
    if (_loadedScope != _currentScope()) unawaited(load());
    _isOpen = true;
    _showRaw = false;
    if (!_loading) return false;
    _afterLoad = resume;
    notifyListeners();
    return true;
  }

  void open({String? tabId, bool refresh = true}) {
    if (_deferOpen(() => open(tabId: tabId, refresh: refresh))) return;
    _syncDefaults();
    if (tabId != null && visibleTabs.any((t) => t.id == tabId)) {
      _activeTabId = tabId;
    } else {
      _ensureActiveTabValid();
    }
    if (session.phase == SessionPhase.demo) {
      _seedDemoSnapshots();
      _ensureEquipSelection();
      notifyListeners();
      return;
    }
    _syncLiveVitals();
    _ensureEquipSelection();
    notifyListeners();
    if (_isOpen &&
        refresh &&
        CharacterFolioTab.validCommand(activeTab.command) &&
        (activeSnapshot.isEmpty ||
            activeTab.template == FolioTabTemplate.vitals)) {
      refreshActiveTab();
    }
  }

  /// 从现有服务端人物信笺跳入青竹经卷并复用已到回包。
  void openFromPanel({
    required String command,
    String rawText = '',
    List<InventoryItem> inventory = const [],
    List<GameAction> actions = const [],
  }) {
    if (_deferOpen(
      () => openFromPanel(
        command: command,
        rawText: rawText,
        inventory: inventory,
        actions: actions,
      ),
    )) {
      return;
    }
    _syncDefaults();
    final normalized = normalizeAdapterCommand(command);
    final exact = visibleTabs.where(
      (tab) => normalizeAdapterCommand(tab.command) == normalized,
    );
    final exactTab = exact.firstOrNull;
    final family = session.matchAnsiAdapter(command)?.rule.family;
    final template =
        exactTab?.template ??
        switch (family) {
          'equipment' => FolioTabTemplate.equipment,
          'status' => FolioTabTemplate.vitals,
          'character' || 'profile' || 'score' => FolioTabTemplate.profile,
          _ => null,
        };
    final target =
        exact
            .where((tab) => template == null || tab.template == template)
            .firstOrNull ??
        exactTab ??
        visibleTabs.where((tab) => tab.template == template).firstOrNull ??
        visibleTabs
            .where((tab) => tab.template == FolioTabTemplate.raw)
            .firstOrNull;
    if (target == null) {
      open(refresh: false);
      return;
    }
    _activeTabId = target.id;
    if (rawText.trim().isNotEmpty ||
        inventory.isNotEmpty ||
        actions.isNotEmpty) {
      _storeParsedSnapshot(
        target,
        rawText: rawText,
        inventory: inventory,
        actions: actions,
        loading: false,
      );
    }
    open(tabId: target.id, refresh: false);
  }

  void close() {
    if (!_isOpen) return;
    _isOpen = false;
    _afterLoad = null;
    _manualPreviewPose = null;
    _cancelRefreshQueue();
    _clearCapture();
    notifyListeners();
  }

  void selectTab(String id, {bool refreshIfEmpty = true}) {
    if (!visibleTabs.any((t) => t.id == id)) return;
    _afterLoad = null;
    _activeTabId = id;
    _showRaw = false;
    _ensureEquipSelection();
    notifyListeners();
    if (refreshIfEmpty &&
        (activeSnapshot.isEmpty || activeSnapshot.updatedAt == null)) {
      refreshActiveTab();
    }
  }

  void toggleRaw() {
    _showRaw = !_showRaw;
    notifyListeners();
  }

  void setPreviewPose(CultivationPose pose) {
    _manualPreviewPose = pose;
    notifyListeners();
  }

  void selectEquipSlot(String? slotKey) {
    _selectedEquipSlotKey = slotKey;
    notifyListeners();
  }

  /// 触发装备详情卡上的服务端动作（如查看 look / 卸下 remove/unwield）。
  bool runActionCommand(String command) {
    final trimmed = command.trim();
    if (!_isOpen ||
        _loading ||
        _pendingTabId != null ||
        session.panel != null) {
      return false;
    }
    if (!CharacterFolioTab.validCommand(command)) return false;
    final action = activeSnapshot.parsed.equipment
        .where((item) => item.slotKey == _selectedEquipSlotKey)
        .expand((item) => item.actions)
        .where((item) => item.command == command)
        .firstOrNull;
    if (action == null) {
      return false;
    }
    if (session.phase == SessionPhase.demo) {
      onNotice?.call('离线体验模式已模拟指令：$trimmed');
      return true;
    }
    if (!session.canSend) {
      onNotice?.call('连接不可用，未能发送「$trimmed」。');
      return false;
    }
    final sent = session.send(trimmed);
    if (!sent) {
      onNotice?.call(
        session.notice.isNotEmpty ? session.notice : '指令「$trimmed」未能发送。',
      );
      return false;
    }
    final route = session.matchAnsiAdapter(trimmed);
    final refreshEquipment =
        route?.rule.hasEffect('equipment-change') == true ||
        route?.rule.hasEffect('inventory-operation') == true ||
        const {'remove', 'unwield', 'unequip'}.contains(action.key);
    if (refreshEquipment) {
      onNotice?.call('已发送卸下指令，正在同步兵甲…');
      final tab = activeTab;
      final generation = _generation;
      Timer(const Duration(milliseconds: 800), () {
        if (!_disposed &&
            _isOpen &&
            _generation == generation &&
            identical(activeTab, tab) &&
            _pendingTabId == null &&
            !isRefreshingAll) {
          refreshActiveTab();
        }
      });
    } else {
      onNotice?.call('已发送「$trimmed」，回执见江湖见闻。');
    }
    return true;
  }

  void refreshActiveTab() {
    _cancelRefreshQueue();
    _refreshTab(activeTab);
  }

  /// 一键错峰串行刷新全部已启用分栏（自动齐备脉象、门派名录、五行玄机与兵甲）。
  void refreshAllTabs() {
    if (session.phase == SessionPhase.demo) {
      _seedDemoSnapshots();
      _ensureEquipSelection();
      notifyListeners();
      return;
    }
    if (!session.canSend) {
      _syncLiveVitals();
      onNotice?.call('尚未连接区服，当前仅显示已缓存数据。');
      notifyListeners();
      return;
    }
    _cancelRefreshQueue();
    final commands = <String>{if (_pendingCommand != null) _pendingCommand!};
    for (final tab in [activeTab, ...visibleTabs]) {
      if (CharacterFolioTab.validCommand(tab.command) &&
          commands.add(tab.command)) {
        _refreshQueue.add(tab.id);
      }
    }
    if (_pendingTabId != null) return;
    if (_refreshQueue.isEmpty) {
      onNotice?.call('等待服务端下发人物查询指令。');
      return;
    }
    final firstId = _refreshQueue.removeAt(0);
    _refreshTab(visibleTabs.firstWhere((tab) => tab.id == firstId));
  }

  void _cancelRefreshQueue() {
    _refreshQueue.clear();
    _queueTimer?.cancel();
    _queueTimer = null;
  }

  void _scheduleNextQueuedRefresh() {
    if (_disposed || !_isOpen || _refreshQueue.isEmpty) {
      _cancelRefreshQueue();
      return;
    }
    _queueTimer?.cancel();
    _queueTimer = Timer(const Duration(milliseconds: 380), () {
      if (_disposed || !_isOpen || _refreshQueue.isEmpty) {
        _cancelRefreshQueue();
        return;
      }
      final nextId = _refreshQueue.removeAt(0);
      final nextTab = visibleTabs.where((t) => t.id == nextId).firstOrNull;
      if (nextTab == null || !CharacterFolioTab.validCommand(nextTab.command)) {
        _scheduleNextQueuedRefresh();
        return;
      }
      _refreshTab(nextTab);
    });
  }

  void _refreshTab(CharacterFolioTab tab) {
    if (!_isOpen || _loading || _loadedScope != _currentScope()) {
      _cancelRefreshQueue();
      return;
    }
    if (session.phase == SessionPhase.demo) {
      _seedDemoSnapshots();
      _ensureEquipSelection();
      notifyListeners();
      return;
    }
    if (!session.canSend) {
      _syncLiveVitals();
      _cancelRefreshQueue();
      onNotice?.call('尚未连接区服，当前仅显示已缓存数据。');
      notifyListeners();
      return;
    }
    if (!CharacterFolioTab.validCommand(tab.command)) {
      onNotice?.call(tab.command.isEmpty ? '等待服务端下发人物查询指令。' : '请检查分栏绑定指令。');
      return;
    }
    if (_pendingTabId != null) {
      if (_pendingCommand != tab.command && !_refreshQueue.contains(tab.id)) {
        _refreshQueue.insert(0, tab.id);
      }
      return;
    }
    if (session.panel != null) {
      _cancelRefreshQueue();
      onNotice?.call('请先关闭区服弹窗。');
      return;
    }
    _pendingTabId = tab.id;
    _pendingCommand = tab.command;
    _captureLogStart = session.log.length;

    final prev = _snapshots[tab.id] ?? const FolioTabSnapshot();
    _snapshots[tab.id] = prev.copyWith(loading: true);

    final ok = session.send(tab.command);
    if (_disposed || _pendingTabId != tab.id) return;
    if (!ok) {
      _snapshots[tab.id] = prev.copyWith(loading: false);
      _clearCapture();
      _cancelRefreshQueue();
      onNotice?.call(
        session.notice.isNotEmpty ? session.notice : '未能发送「${tab.command}」。',
      );
      notifyListeners();
      return;
    }
    _timeoutTimer = Timer(const Duration(milliseconds: 3600), () {
      if (_disposed || _pendingTabId != tab.id) return;
      _finalizeLogCapture(tab);
    });
    notifyListeners();
  }

  void _onCultivationChanged() {
    if (!_disposed && _isOpen) notifyListeners();
  }

  void _syncDefaults() {
    if (_customTabs || _demo) return;
    if (identical(_tabAdapter, session.activeAnsiAdapter)) {
      final current = _currentServerInputs;
      if (current == _serverInputs) return;
      _serverInputs = current;
      if (mapEquals(_serverCommands, _readServerCommands())) return;
    }
    _replaceTabs(_defaultTabs(), fromServer: true);
  }

  void _onSessionChanged() {
    if (_disposed) return;
    final generation = session.ansiAdapterContext.generation;
    if (_generation != generation || _loadedScope != _currentScope()) {
      _generation = generation;
      _loadedScope = null;
      unawaited(load());
      notifyListeners();
      return;
    }
    _syncDefaults();
    if (_demo) {
      if (_isOpen) notifyListeners();
      return;
    }
    if (!_isOpen && _pendingTabId == null) return;
    _syncLiveVitals();

    final pendingId = _pendingTabId;
    if (pendingId == null) {
      if (_isOpen) notifyListeners();
      return;
    }
    final tab = _tabs.where((t) => t.id == pendingId).firstOrNull;
    if (tab == null) {
      _clearCapture();
      return;
    }

    // 通道 1：协议分类面板回包（如 ANSI hp/score/jsoninv/i2/arm 或 ZJ score/hp/wear）
    final panel = session.panel;
    if (panel != null) {
      if (panel.confirmation != null ||
          panel.panelPart == PanelPart.inputTemplate ||
          panel.panelPart == PanelPart.scroll ||
          panel.panelPart == PanelPart.map ||
          (session.panelCommand != null &&
              session.panelCommand != _pendingCommand)) {
        _cancelRefreshQueue();
        _clearCapture();
        notifyListeners();
        return;
      }
      final events = session.panelOutput;
      final body = events
          .where((e) => e.panelPart == PanelPart.body)
          .firstOrNull;
      final raw = body?.catalog?.raw ?? panel.catalog?.raw;
      final rawText =
          (raw != null && raw.trim().isNotEmpty
                  ? raw
                  : body?.text ?? panel.text)
              .trim();
      final inventory =
          panel.inventory ?? body?.inventory ?? const <InventoryItem>[];
      final actions = [for (final e in events) ...e.actions];
      final configuredFields = <String, String>{
        for (final field
            in body?.presentation?.fields ?? const <(String, String)>[])
          field.$1: field.$2,
      };
      final hasPayload =
          rawText.isNotEmpty ||
          inventory.isNotEmpty ||
          actions.isNotEmpty ||
          configuredFields.isNotEmpty;
      final reading = session.isAnsi && session.ansiPanelReading;
      if (hasPayload) {
        _storeParsedSnapshot(
          tab,
          rawText: rawText,
          inventory: inventory,
          actions: actions,
          configuredFields: configuredFields,
          loading: reading,
        );
      }
      if (!reading && hasPayload) {
        _clearCapture();
        if (_isOpen) {
          // 收纳到底层经卷后静默收起旧弹窗，避免关闭经卷后叠窗。
          session.closePanel();
        }
        _scheduleNextQueuedRefresh();
      }
      notifyListeners();
      return;
    }

    // 通道 2：未分类指令和自定义指令流式落在 session.log 中
    final isClassifiedAnsi =
        session.isAnsi &&
        _pendingCommand != null &&
        session.ansiPanelType(_pendingCommand!) != null;
    if (!isClassifiedAnsi && session.log.length > _captureLogStart) {
      final lines = _collectCapturedLogLines();
      if (lines.isNotEmpty) {
        _storeParsedSnapshot(tab, rawText: lines.join('\n'), loading: true);
        _settleTimer?.cancel();
        _settleTimer = Timer(const Duration(milliseconds: 900), () {
          if (_disposed || _pendingTabId != tab.id) return;
          _finalizeLogCapture(tab);
        });
        notifyListeners();
      }
    }
  }

  List<String> _collectCapturedLogLines() {
    if (_captureLogStart >= session.log.length) return const [];
    final cmd = _pendingCommand?.trim() ?? '';
    final lines = <String>[];
    for (var i = _captureLogStart; i < session.log.length; i++) {
      final event = session.log[i];
      if (event.kind != EventKind.text && event.kind != EventKind.room) {
        continue;
      }
      final text = event.text;
      final plain = visibleText(text).trim();
      if (plain.isEmpty) continue;
      if (cmd.isNotEmpty &&
          (plain == '› $cmd' ||
              plain == '> $cmd' ||
              plain == cmd ||
              plain == '>')) {
        continue;
      }
      lines.add(text);
    }
    return lines;
  }

  void _finalizeLogCapture(CharacterFolioTab tab) {
    final lines = session.isAnsi && session.ansiPanelType(tab.command) != null
        ? const <String>[]
        : _collectCapturedLogLines();
    if (lines.isNotEmpty) {
      _storeParsedSnapshot(tab, rawText: lines.join('\n'), loading: false);
    } else {
      final prev = _snapshots[tab.id] ?? const FolioTabSnapshot();
      _snapshots[tab.id] = prev.copyWith(loading: false);
    }
    _clearCapture();
    _scheduleNextQueuedRefresh();
    notifyListeners();
  }

  void _storeParsedSnapshot(
    CharacterFolioTab tab, {
    required String rawText,
    List<InventoryItem> inventory = const [],
    List<GameAction> actions = const [],
    Map<String, String> configuredFields = const {},
    required bool loading,
  }) {
    // 同一查询可同时供给多个模板，只在收到完整回包后分发。
    final targets = !loading && _pendingTabId == tab.id
        ? visibleTabs.where((item) => item.command == tab.command)
        : [tab];
    for (final target in targets) {
      final parsed = switch (target.template) {
        FolioTabTemplate.vitals => CharacterFolioParser.parseVitals(
          liveStatus: session.statusValues,
          rawText: rawText,
          configuredFields: configuredFields,
        ),
        FolioTabTemplate.profile => CharacterFolioParser.parseAttributes(
          rawText: rawText,
          liveStatus: session.statusValues,
          prioritizeProfile: true,
          configuredFields: configuredFields,
        ),
        FolioTabTemplate.attributes => CharacterFolioParser.parseAttributes(
          rawText: rawText,
          liveStatus: session.statusValues,
          prioritizeProfile: false,
          configuredFields: configuredFields,
        ),
        FolioTabTemplate.equipment => CharacterFolioParser.parseEquipment(
          inferActions: session.isAnsi,
          inventory: inventory,
          actions: actions,
          rawText: rawText,
        ),
        FolioTabTemplate.raw => const FolioParsedData(),
      };
      _snapshots[target.id] = FolioTabSnapshot(
        rawText: rawText,
        parsed: parsed,
        updatedAt: DateTime.now(),
        loading: loading,
        isDemo: false,
        configuredFields: configuredFields,
        inventory: inventory,
        actions: actions,
      );
    }
    _ensureEquipSelection();
  }

  void _syncLiveVitals() {
    final live = session.statusValues;
    if (live.isEmpty) return;
    for (final tab in visibleTabs) {
      if (tab.template != FolioTabTemplate.vitals) continue;
      final prev = snapshotFor(tab.id);
      _snapshots[tab.id] = prev.copyWith(
        parsed: CharacterFolioParser.parseVitals(
          liveStatus: live,
          rawText: prev.rawText,
          configuredFields: prev.configuredFields,
        ),
      );
    }
  }

  void _ensureActiveTabValid() {
    final list = visibleTabs;
    if (list.isEmpty) return;
    if (!list.any((t) => t.id == _activeTabId)) {
      _activeTabId = list.first.id;
    }
  }

  void _ensureEquipSelection() {
    final eq = activeSnapshot.parsed.equipment;
    if (eq.isEmpty) {
      _selectedEquipSlotKey = null;
      return;
    }
    if (_selectedEquipSlotKey == null ||
        !eq.any((e) => e.slotKey == _selectedEquipSlotKey)) {
      _selectedEquipSlotKey = eq.first.slotKey;
    }
  }

  void _clearCapture() {
    final id = _pendingTabId;
    if (id != null && _snapshots[id]?.loading == true) {
      _snapshots[id] = _snapshots[id]!.copyWith(loading: false);
    }
    _pendingTabId = null;
    _pendingCommand = null;
    _settleTimer?.cancel();
    _settleTimer = null;
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
  }

  void _seedDemoSnapshots() {
    final now = DateTime.now();
    final live = session.statusValues;
    final demoName =
        live
            .where((v) => const {'姓名', '名字', '角色名'}.contains(v.name))
            .firstOrNull
            ?.value ??
        '青衫客';
    final cleanName = visibleText(demoName).trim().isEmpty
        ? '青衫客'
        : visibleText(demoName).trim();

    const hpRaw = '''
╭──────────────────────────────╮
│ 【气血】 920 / 1000 / 1000 [92%] (+120) │ 【内力】 740 / 800 [92%] (+80) │
│ 【精神】 820 / 900 / 900 [91%]          │ 【精力】 680 / 800 [85%]       │
│ 【食物】 280 / 300                      │ 【饮水】 265 / 300             │
│ 【修为】 初窥门径                        │ 【道行】 六十四万二千年        │
│ 【潜能】 320                            │ 【杀气】 0                     │
╰──────────────────────────────╯''';
    final vitals = FolioTabSnapshot(
      rawText: hpRaw,
      parsed: CharacterFolioParser.parseVitals(
        liveStatus: live,
        rawText: hpRaw,
      ),
      updatedAt: now,
      isDemo: true,
    );

    final scoreRaw =
        '''
【姓名】 $cleanName    【门派】 武当派    【师承】 宋远桥
【称号】 烟雨剑客      【年龄】 二十四岁  【等级】 118
【臂力】 28 : 46       【悟性】 32 : 54   【根骨】 30 : 52
【身法】 26 : 48       【福缘】 25 : 38   【容貌】 29 : 36
【物理攻击】 4820      【人物防御】 3150  【人物命中】 2980
【人物闪避】 1840      【暴击率】 28.5%   【破防】 620
【道行】 64.25万年     【门派贡献】 3,420 【江湖威望】 18,600''';
    final profile = FolioTabSnapshot(
      rawText: scoreRaw,
      parsed: CharacterFolioParser.parseAttributes(
        rawText: scoreRaw,
        liveStatus: live,
        prioritizeProfile: true,
      ),
      updatedAt: now,
      isDemo: true,
    );

    const score1Raw = '''
【物理伤害】 +1840     【法术威力】 +2460
【暴击率】 28.5%       【破防】 620
【命中】 1240          【闪避】 890
【金抗】 42%           【木抗】 38%       【水抗】 51%
【火抗】 68%           【土抗】 35%
【战斗祝福】 +120      【幸运值】 85
【套装共鸣】 6/6       【门派贡献】 3,420''';
    final attributes = FolioTabSnapshot(
      rawText: score1Raw,
      parsed: CharacterFolioParser.parseAttributes(
        rawText: score1Raw,
        liveStatus: live,
        prioritizeProfile: false,
      ),
      updatedAt: now,
      isDemo: true,
    );

    const demoEquip = <FolioEquipItem>[
      FolioEquipItem(
        slotKey: 'weapon_0',
        slotLabel: '主手',
        name: '朱雀焚天剑',
        id: 'zhuque jian',
        category: FolioEquipCategory.weapon,
        rarity: FolioEquipRarity.darkGold,
        gradeTag: '暗金神兵',
        forgeStars: 10,
        suitName: '暗金套装',
        suitCount: '6/6',
        properties: [
          FolioAttrPair(label: '物理伤害', value: '+1280'),
          FolioAttrPair(label: '暴击率', value: '+14.5%'),
          FolioAttrPair(label: '火系穿透', value: '+22%'),
          FolioAttrPair(label: '根骨', value: '+12'),
        ],
        description: '剑身缠绕离火篆纹，挥出时伴随朱雀清鸣，6件套激活筋骨+15、内功+50。',
        actions: [
          GameAction(key: 'look', label: '查看', command: 'look zhuque jian'),
          GameAction(
            key: 'unwield',
            label: '卸下',
            command: 'unwield zhuque jian',
          ),
        ],
      ),
      FolioEquipItem(
        slotKey: 'weapon_1',
        slotLabel: '副手',
        name: '青竹烟雨扇',
        id: 'bamboo fan',
        category: FolioEquipCategory.weapon,
        rarity: FolioEquipRarity.legendary,
        gradeTag: '仙品',
        forgeStars: 7,
        suitName: '暗金套装',
        suitCount: '6/6',
        properties: [
          FolioAttrPair(label: '法术威力', value: '+860'),
          FolioAttrPair(label: '身法', value: '+10'),
        ],
        description: '湘妃竹骨所制，轻摇间烟雨随行，化劲卸力。',
        actions: [
          GameAction(key: 'look', label: '查看', command: 'look bamboo fan'),
          GameAction(
            key: 'unwield',
            label: '卸下',
            command: 'unwield bamboo fan',
          ),
        ],
      ),
      FolioEquipItem(
        slotKey: 'armor_2',
        slotLabel: '护甲',
        name: '墨玉太极玄衣',
        id: 'taiji robe',
        category: FolioEquipCategory.armor,
        rarity: FolioEquipRarity.darkGold,
        gradeTag: '暗金',
        forgeStars: 10,
        suitName: '暗金套装',
        suitCount: '6/6',
        properties: [
          FolioAttrPair(label: '人物防御', value: '+1450'),
          FolioAttrPair(label: '气血上限', value: '+3200'),
          FolioAttrPair(label: '水抗', value: '+18%'),
        ],
        description: '玄蚕金丝织就道袍，太极八卦暗纹护体。',
        actions: [
          GameAction(key: 'look', label: '查看', command: 'look taiji robe'),
          GameAction(key: 'remove', label: '卸下', command: 'remove taiji robe'),
        ],
      ),
      FolioEquipItem(
        slotKey: 'armor_3',
        slotLabel: '头部',
        name: '青玉莲花冠',
        id: 'lotus crown',
        category: FolioEquipCategory.armor,
        rarity: FolioEquipRarity.epic,
        gradeTag: '玄品',
        forgeStars: 5,
        suitName: '暗金套装',
        suitCount: '6/6',
        properties: [
          FolioAttrPair(label: '悟性', value: '+8'),
          FolioAttrPair(label: '精神上限', value: '+960'),
        ],
        description: '温润青玉雕琢而成，凝神静气，不易走火入魔。',
        actions: [
          GameAction(key: 'look', label: '查看', command: 'look lotus crown'),
          GameAction(key: 'remove', label: '卸下', command: 'remove lotus crown'),
        ],
      ),
      FolioEquipItem(
        slotKey: 'armor_4',
        slotLabel: '足部',
        name: '踏云鹤影靴',
        id: 'cloud boots',
        category: FolioEquipCategory.armor,
        rarity: FolioEquipRarity.rare,
        gradeTag: '珍品',
        forgeStars: 4,
        suitName: '暗金套装',
        suitCount: '6/6',
        properties: [
          FolioAttrPair(label: '闪避', value: '+420'),
          FolioAttrPair(label: '轻功', value: '+35'),
        ],
        description: '步履轻盈如鹤掠寒潭。',
        actions: [
          GameAction(key: 'look', label: '查看', command: 'look cloud boots'),
          GameAction(key: 'remove', label: '卸下', command: 'remove cloud boots'),
        ],
      ),
      FolioEquipItem(
        slotKey: 'accessory_5',
        slotLabel: '玉佩',
        name: '太极阴阳灵佩',
        id: 'jade pendant',
        category: FolioEquipCategory.accessory,
        rarity: FolioEquipRarity.legendary,
        gradeTag: '仙品',
        forgeStars: 8,
        suitName: '暗金套装',
        suitCount: '6/6',
        properties: [
          FolioAttrPair(label: '内力回复', value: '+160/息'),
          FolioAttrPair(label: '幸运值', value: '+25'),
        ],
        description: '武当镇山宝玉，调和阴阳二气。',
        actions: [
          GameAction(key: 'look', label: '查看', command: 'look jade pendant'),
          GameAction(
            key: 'remove',
            label: '卸下',
            command: 'remove jade pendant',
          ),
        ],
      ),
      FolioEquipItem(
        slotKey: 'spirit_6',
        slotLabel: '法相',
        name: '真武太极法相',
        id: 'zhenwu faxiang',
        category: FolioEquipCategory.spirit,
        rarity: FolioEquipRarity.legendary,
        gradeTag: '仙品法相',
        forgeStars: 9,
        properties: [
          FolioAttrPair(label: '全系抗性', value: '+15%'),
          FolioAttrPair(label: '护体真元', value: '+2800'),
        ],
        description: '周身浮现阴阳鱼阵纹，受击时有几率化劲反弹。',
        isSpirit: true,
        actions: [
          GameAction(key: 'look', label: '查看', command: 'look zhenwu faxiang'),
        ],
      ),
      FolioEquipItem(
        slotKey: 'spirit_7',
        slotLabel: '异火',
        name: '南明离火',
        id: 'nanming fire',
        category: FolioEquipCategory.spirit,
        rarity: FolioEquipRarity.darkGold,
        gradeTag: '天阶异火',
        forgeStars: 10,
        properties: [
          FolioAttrPair(label: '火抗', value: '+45%'),
          FolioAttrPair(label: '灼烧伤害', value: '+920'),
        ],
        description: '天地至阳灵焰，炼丹铸兵皆有奇效。',
        isSpirit: true,
        actions: [
          GameAction(key: 'look', label: '查看', command: 'look nanming fire'),
        ],
      ),
    ];
    final equip = FolioTabSnapshot(
      rawText: [
        for (final item in demoEquip)
          '[${item.slotLabel}]: ${item.name} (${item.id}) — ${item.gradeTag}',
      ].join('\n'),
      parsed: const FolioParsedData(
        equipment: demoEquip,
        suitSummary: '暗金套装 ×6 · 筋骨+15 根骨+12 内功+50',
      ),
      updatedAt: now,
      isDemo: true,
    );
    for (final tab in visibleTabs) {
      _snapshots[tab.id] = switch (tab.template) {
        FolioTabTemplate.vitals => vitals,
        FolioTabTemplate.profile => profile,
        FolioTabTemplate.attributes => attributes,
        FolioTabTemplate.equipment => equip,
        FolioTabTemplate.raw => FolioTabSnapshot(
          rawText: scoreRaw,
          updatedAt: now,
          isDemo: true,
        ),
      };
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRefreshQueue();
    _clearCapture();
    session.removeListener(_onSessionChanged);
    cultivation?.removeListener(_onCultivationChanged);
    super.dispose();
  }
}
