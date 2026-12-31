// [INPUT]: 查询计时器、信笺归属、排队请求和服务端结束提示。
// [OUTPUT]: 关闭排空、单次原文回退、保留人物来源的只读查询恢复与迟到提示隔离。
// [POS]: ANSI 会话查询恢复入口，与收包和面板共享同一查询状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAnsiRecovery on GameSession {
  bool get _canFinishAnsiPrompt =>
      !ansiEnvironment.waiting &&
      (!_ansiRefresh.recoveringQuery ||
          _ansiRefresh.waitingEquipmentChange ||
          ansiPanels.lines.any(
            (line) => AnsiRendition.text(line).trim().isNotEmpty,
          ));

  void _beginAnsiDrain() {
    final state = _ansiRefresh;
    if (state.rawMode || state.queryDraining) return;
    state.drainTimeout = Timer(const Duration(seconds: 2), () {
      final queued = state.queuedPanel;
      final resume = state.queuedReadOnly;
      if ((queued == null || resume) &&
          panel != null &&
          identical(panel, state.anchor) &&
          state.catalogRequest?.result == CatalogResult.complete &&
          !ansiPanels.waiting) {
        // 补查未响应不撤销已经显示的人物操作。
        state.drainTimeout = null;
        state.ampDrain = false;
        state.recoveringQuery = true;
        notice = '补查已超时，可继续操作。';
        if (queued != null) {
          state.queuedPanel = null;
          state.queuedReadOnly = false;
          scheduleMicrotask(queued);
        }
        _notify();
        return;
      }
      _enterAnsiRawMode('上次查询已超时。');
      _endAnsiFallback();
      if (resume && queued != null) scheduleMicrotask(queued);
      _notify();
    });
  }

  bool canUseAnsiRawPanel(GameEvent expected) =>
      isAnsi &&
      canSend &&
      identical(expected, panel) &&
      identical(expected, _ansiRefresh.anchor) &&
      ansiPanels.waiting &&
      !_ansiRefresh.backgroundSkillQuery &&
      _ansiRefresh.automationQuery == null;

  bool useAnsiRawPanel(GameEvent expected) {
    if (!canUseAnsiRawPanel(expected)) return false;
    _enterAnsiRawMode('已结束本次目录读取。', manual: true);
    closePanel();
    return true;
  }

  void _enterAnsiRawMode(String reason, {bool manual = false}) {
    final state = _ansiRefresh;
    if (!isAnsi || !canSend || state.rawMode) return;
    final show =
        panel != null &&
        identical(panel, state.anchor) &&
        !state.backgroundSkillQuery;
    final raw = ansiPanels.source, title = ansiPanels.title;
    state.rawMode = true;
    state.manualRaw = manual;
    state.recoveringQuery = true;
    state.drainTimeout?.cancel();
    state.drainTimeout = null;
    state.queuedPanel = null;
    state.queuedReadOnly = false;
    if (state.automationQuery case final query?) {
      _failAnsiAutomationQuery(query, reason, drain: false);
    }
    _automation?.reset(reason: '$reason 旧队列已撤销，触发监听保留。');
    if (state.catalogRequest case final request?) {
      catalogLedger.fail(request, reason);
    }
    _cancelAnsiRepeat();
    _cancelAnsiPanel();
    state.actorProbe?.timeout?.cancel();
    state.actorProbe = null;
    state.ampDrain = false;
    state.inventory.waiting = false;
    ansiPanels.failure = reason;
    notice = '$reason 本次只显示原文，可重新查询。';
    _append(log, GameEvent(EventKind.text, notice), 900);
    if (show) {
      ansiPanels.title = title;
      _mergePanel(
        GameEvent(
          EventKind.panel,
          '$title\n$raw\n$notice',
          panelPart: PanelPart.body,
        ),
      );
      state.anchor = panel;
    }
    _notify();
  }

  void _endAnsiFallback() {
    if (!_ansiRefresh.rawMode) return;
    _ansiRefresh.rawMode = false;
    _ansiRefresh.manualRaw = false;
    if (ansiPanels.failure != AnsiTerminalBuffer.lineLimitReason) notice = '';
  }

  void _finishAnsiDrain() {
    if (!ansiPanels.waiting) _ansiRefresh.recoveringQuery = false;
    _endAnsiFallback();
    if (!_ansiRefresh.queryDraining) return;
    _ansiRefresh.drainTimeout?.cancel();
    _ansiRefresh.drainTimeout = null;
    _ansiRefresh.ampDrain = false;
    final queued = _ansiRefresh.queuedPanel;
    if (queued != null) {
      _ansiRefresh.queuedPanel = null;
      _ansiRefresh.queuedReadOnly = false;
      scheduleMicrotask(queued);
    }
  }
}
