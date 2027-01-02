// [INPUT]: 人物补查模板、人物查看回包、房间代次和服务器查询通道。
// [OUTPUT]: 按目标发布人物话题、购物资格及同一房间的 GPS 货单。
// [POS]: ANSI 人物补查出口；学习次数由共享目录与逐次查询执行。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAnsiActor on GameSession {
  Iterable<String> get _ansiReplyNames => [
    ansiPlayerAccount,
    for (final value in statusValues)
      if (const {'姓名', '名字', '角色名'}.contains(value.name)) value.value,
  ];

  void _probeAnsiActorFacts() {
    if (_ansiRefresh.adapterActivationPending ||
        _ansiRefresh.queuedPanel != null ||
        _ansiRefresh.automationQuery != null) {
      return;
    }
    final queries = ansiPanels.actorQueries;
    final target = ansiActorTarget(ansiPanels.command);
    if (queries == null ||
        target == null ||
        !AnsiActor.validTarget(target) ||
        ansiPanels.waiting ||
        !ansiPanels.characterInspection ||
        ansiPanels.sourceRoomRevision != roomRevision ||
        panel == null) {
      return;
    }
    final state = _ansiRefresh;
    if (state.actorFactsRevision != roomRevision) {
      state.actorFactsRevision = roomRevision;
      state.actorVendors.clear();
      state.actorTopics.clear();
    }
    final inquiry =
        queries.probeTopics && !state.actorTopics.containsKey(target);
    if ((!inquiry &&
            (!queries.probeVendor || state.actorVendors.containsKey(target))) ||
        state.actorProbe != null) {
      return;
    }
    final probe = _AnsiActorProbe(
      target,
      roomRevision,
      panel!,
      queries: queries,
      inquiry: inquiry,
      selfNames: _ansiReplyNames,
    );
    final generation = _generation;
    probe.reply.channelOf = state.channelOf;
    state.actorProbe = probe;
    scheduleMicrotask(() {
      if (_disposed ||
          generation != _generation ||
          probe.revision != roomRevision ||
          !canSend ||
          state.automationQuery != null ||
          !identical(panel, probe.owner) ||
          !identical(state.actorProbe, probe)) {
        if (identical(state.actorProbe, probe)) state.actorProbe = null;
        return;
      }
      _ansiTerminal?.finishInput();
      probe.sent = true;
      _ansiRefresh.queryDispatch = true;
      final sent = _writeAnsiCommand(probe.command);
      _ansiRefresh.queryDispatch = false;
      if (!sent) {
        state.actorProbe = null;
        return;
      }
      probe.timeout = Timer(const Duration(seconds: 5), () {
        if (identical(state.actorProbe, probe)) {
          state.actorProbe = null;
          _beginAnsiDrain();
          _activatePendingAnsiAdapter();
          notice = '人物补查超时，正在结束上次查询。';
          _notify();
        }
      });
    });
  }

  bool _readAnsiActorProbe(String text, {bool tail = false}) {
    final probe = _ansiRefresh.actorProbe;
    if (probe == null || !probe.sent) return false;
    if (probe.reply.isPrompt(text) &&
        (probe.inquiry
            ? probe.reply.awaitingInquiryBody()
            : _effectiveAnsiAdapter?.recordEnd != null &&
                  AnsiRendition.text(probe.reply.source).trim().isEmpty)) {
      return true;
    }
    final accepted = tail
        ? probe.reply.updateTail(text)
        : probe.reply.line(text);
    if (!probe.reply.waiting) {
      probe.timeout?.cancel();
      _ansiRefresh.actorProbe = null;
      if (probe.revision == roomRevision) {
        if (probe.inquiry) {
          _ansiRefresh.actorTopics[probe.target] = probe.reply
              .snapshot()
              .where((e) => e.panelPart == PanelPart.primaryActions)
              .expand((e) => e.actions)
              .toList();
        } else {
          final catalog = AnsiCommerce.read(
            probe.command,
            probe.reply.source,
            queries: probe.reply.actorQueries,
          );
          _ansiRefresh.actorVendors[probe.target] = catalog != null;
          _gpsGoods(probe.command, probe.reply.source, probe.revision);
        }
        if (identical(panel, probe.owner)) _publishAnsiPanel();
      }
      _activatePendingAnsiAdapter();
      final queued = _ansiRefresh.queuedPanel;
      if (queued != null) {
        _ansiRefresh.queuedPanel = null;
        _ansiRefresh.queuedReadOnly = false;
        scheduleMicrotask(queued);
      } else {
        _probeAnsiActorFacts();
      }
    }
    return accepted;
  }

  void _ansiActorInput(String title, String prompt, String order) {
    _cancelAnsiPanel();
    ansiPanels.title = title;
    ansiPanels.literal = false;
    _mergePanel(
      GameEvent(
        EventKind.panel,
        '$prompt\$zj#$order',
        panelPart: PanelPart.inputTemplate,
      ),
    );
    _notify();
  }
}

class _AnsiActorProbe {
  _AnsiActorProbe(
    this.target,
    this.revision,
    this.owner, {
    required AnsiActorQueries queries,
    required this.inquiry,
    Iterable<String> selfNames = const [],
  }) : command = inquiry
           ? queries.ask(target, queries.all)
           : queries.goods(target) {
    reply.actorQueries = queries;
    reply.begin(command, roomRevision: revision, selfNames: selfNames);
  }
  final String target;
  final int revision;
  final GameEvent owner;
  final bool inquiry;
  bool sent = false;
  final String command;
  final reply = AnsiPanels();
  Timer? timeout;
}
