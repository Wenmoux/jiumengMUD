// [INPUT]: ANSI 完整目录请求、行囊线路适配与连接和场景代次。
// [OUTPUT]: 过滤规则查询的前置空提示，提供目录、来源校验与单次确认。
// [POS]: 机器人后台查询出口；复用 AnsiPanels 和目录台账，不打开界面。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAnsiQuery on GameSession {
  AutomationQuery _beginAnsiAutomationQuery(
    String command,
    int timeoutMs, {
    String confirmation = '',
    void Function(String)? onReceipt,
  }) {
    if (ansiRawMode) throw const FormatException('当前连接只有原文，自动操作无法核验完整回执。');
    if (!isAnsi ||
        !canSend ||
        _ansiQueryBusy ||
        !_validLine(command) ||
        command.startsWith('_') ||
        timeoutMs < 500 ||
        timeoutMs > 120000) {
      throw const FormatException('完整目录查询未就绪或参数无效，未发送命令');
    }
    final route = matchAnsiAdapter(command);
    final matched = route?.rule.builtin == true ? null : route;
    if (matched != null && !matched.rule.panel)
      throw const FormatException('发送规则不能作为完整目录查询，指令未发送');
    _syncCatalogScope();
    final request = catalogLedger.begin(command);
    final generation = _generation, scene = roomRevision;
    final query = _AnsiAutomationQuery(
      request,
      generation,
      scene,
      confirmation,
      onReceipt,
      matched,
    );
    _ansiRefresh.configureCollector(query.collector);
    query.collector.begin(
      command,
      rule: matched?.rule,
      roomRevision: roomRevision,
      selfNames: _ansiReplyNames,
    );
    if (query.match != null) query.collector.type = AnsiPanelType.text;
    _ansiRefresh.ruleOrigins[request] = ansiCatalogKey(command) == 'inventory'
        ? 'inventory'
        : 'query';
    _ansiRefresh.automationQuery = query;
    _ansiRefresh.look?.cancel();
    final limit = matched?.rule.timeoutMs;
    final deadline = limit != null && limit < timeoutMs ? limit : timeoutMs;
    query.timeout = Timer(Duration(milliseconds: deadline), () {
      _failAnsiAutomationQuery(query, '完整目录查询超时：未收到结束提示符', timedOut: true);
    });
    _ansiRefresh.queryDispatch = true;
    try {
      if (!_writeAnsiCommand(
        query.match?.wireCommand ??
            _ansiInventoryOrder(command, background: true),
      )) {
        _failAnsiAutomationQuery(query, '完整目录指令未能发送', drain: false);
      }
    } finally {
      _ansiRefresh.queryDispatch = false;
    }
    return _queryHandle(request, generation, scene, query.done.future);
  }

  // 目录来源在后续阶段只持有编号和代次，不持有完成器与整份回包。
  AutomationQuery _queryHandle(
    CatalogRequest request,
    int generation,
    int scene,
    Future<CatalogSnapshot> reply,
  ) => (
    reply: reply,
    cancel: () {
      final active = _ansiRefresh.automationQuery;
      if (active != null && identical(active.request, request)) {
        _failAnsiAutomationQuery(active, '完整目录查询已取消');
      } else if (request.result == CatalogResult.complete) {
        catalogLedger.retire(request);
      }
    },
    current: () =>
        !_disposed &&
        generation == _generation &&
        scene == roomRevision &&
        catalogLedger.current(request) &&
        request.result == CatalogResult.complete,
  );

  void _failAnsiAutomationQuery(
    _AnsiAutomationQuery query,
    String reason, {
    bool drain = true,
    bool timedOut = false,
  }) {
    if (!identical(_ansiRefresh.automationQuery, query)) return;
    final input = query.collector.paging
        ? 'q'
        : query.collector.confirmationPrompt != null
        ? 'n'
        : null;
    if (input != null && canSend && query.generation == _generation) {
      _ansiRefresh.queryDispatch = true;
      try {
        _writeAnsiCommand(input);
      } finally {
        _ansiRefresh.queryDispatch = false;
      }
    }
    _ansiRefresh.automationQuery = null;
    query.timeout?.cancel();
    catalogLedger.fail(query.request, reason);
    if (drain) _beginAnsiDrain();
    query.done.completeError(
      timedOut ? AutomationReplyTimeout(reason) : FormatException(reason),
    );
  }

  void _readAnsiAutomationQuery(String text, {bool tail = false}) {
    final query = _ansiRefresh.automationQuery;
    if (query?.parsing == true) return;
    if (query == null) return;
    final read = query.collector;
    if (query.confirming) {
      final received = visibleText(text).trim();
      if (received.isEmpty || _ansiRefresh.channelOf(text) != null) return;
      if (received.replaceFirst(_ansiPromptPrefix, '') ==
              read.confirmationPrompt &&
          (tail || !query.questionCommitted)) {
        if (!tail) query.questionCommitted = true;
        return;
      }
      // 匹配隔离线程返回前，服务器已撤销或替换问题。等新输入边界再退出。
      query.confirming = false;
      query.questionReplaced = true;
      read.begin(
        query.request.query,
        rule: query.match?.rule,
        roomRevision: query.scene,
        selfNames: _ansiReplyNames,
      );
    }
    if (query.echo != null) {
      if (visibleText(text).trim() == query.echo) {
        if (!tail) query.echo = null;
        return;
      }
      query.echo = null;
    }
    if (query.match != null &&
        !query.questionReplaced &&
        !query.confirmed &&
        read.isPrompt(text) &&
        AnsiRendition.text(read.source).trim().isEmpty) {
      return;
    }
    if (tail) {
      read.updateTail(text);
    } else {
      read.line(text);
    }
    if (read.waiting) return;
    if (query.questionReplaced) {
      _failAnsiAutomationQuery(
        query,
        '确认期间服务端已撤销或替换问询，未确认操作',
        drain: !read.isPrompt(text),
      );
      return;
    }
    if (read.confirmationPrompt != null &&
        query.confirmation.isNotEmpty &&
        !query.confirmed) {
      query.confirming = true;
      query.questionCommitted = !tail;
      unawaited(_confirmAnsiAutomationQuery(query, read.confirmationPrompt!));
      return;
    }
    final cancelledInput = read.paging
        ? 'q'
        : read.confirmationPrompt != null
        ? 'n'
        : null;
    if (cancelledInput != null) {
      _failAnsiAutomationQuery(
        query,
        read.paging ? '完整目录遇到分页，已发送q退出，未提交半张名册' : '完整目录遇到确认问询，已发送n取消，未执行确认操作',
      );
      return;
    }
    if (read.failure != null) {
      _failAnsiAutomationQuery(query, read.failure!);
      return;
    }
    if (_disposed ||
        query.generation != _generation ||
        query.scene != roomRevision ||
        !catalogLedger.current(query.request)) {
      _failAnsiAutomationQuery(query, '目录来源已变化，拒绝旧回包', drain: false);
      return;
    }
    if (query.match != null) {
      query.parsing = true;
      unawaited(_completeAnsiRuleQuery(query));
      return;
    }
    try {
      final skills = AnsiSkills(commands: read.skillCommands);
      if (read.type == AnsiPanelType.activation) {
        skills.observe(query.request.query, read.source);
      }
      final snapshot =
          read
              .snapshot(skills: skills)
              .map((event) => event.catalog)
              .whereType<CatalogSnapshot>()
              .firstOrNull ??
          CatalogSnapshot(title: read.title, raw: read.source);
      if (read.failure case final reason?) {
        _failAnsiAutomationQuery(query, reason, drain: false);
        return;
      }
      catalogLedger.complete(
        query.request,
        snapshot.entries.isEmpty && snapshot.operations.isEmpty
            ? null
            : snapshot,
      );
      _ansiRefresh.automationQuery = null;
      query.timeout?.cancel();
      query.done.complete(snapshot);
      _activatePendingAnsiAdapter();
    } on Object catch (error) {
      _failAnsiAutomationQuery(
        query,
        '完整目录解析失败：${error is FormatException ? error.message : error.runtimeType}',
        drain: false,
      );
    }
  }

  Future<void> _completeAnsiRuleQuery(_AnsiAutomationQuery query) async {
    try {
      final match = query.match!;
      final parsed = await parseAnsiRuleReply(
        match.package,
        match.rule.spec['parserRef'] as String,
        query.collector.source,
      );
      _syncCatalogScope();
      if (_disposed ||
          query.generation != _generation ||
          query.scene != roomRevision ||
          !identical(_ansiRefresh.automationQuery, query) ||
          !catalogLedger.current(query.request))
        return;
      if (parsed.readOnly) {
        _failAnsiAutomationQuery(
          query,
          parsed.failure ?? '规则回包不可操作',
          drain: false,
        );
        return;
      }
      final events = ansiAdapterEvents(
        match,
        parsed,
        requestContext: query.request,
      );
      final snapshot = events
          .map((e) => e.catalog)
          .whereType<CatalogSnapshot>()
          .first;
      catalogLedger.complete(query.request, snapshot);
      _updateAdapterStatus(match, parsed);
      for (final event in events) {
        if (event.inventory case final items?)
          _inventory = List.unmodifiable(items);
      }
      _ansiRefresh.automationQuery = null;
      query.timeout?.cancel();
      query.done.complete(snapshot);
      _activatePendingAnsiAdapter();
      _notify();
    } catch (error) {
      _failAnsiAutomationQuery(query, '完整规则目录解析失败：$error', drain: false);
    }
  }

  Future<void> _confirmAnsiAutomationQuery(
    _AnsiAutomationQuery query,
    String prompt,
  ) async {
    try {
      final matches = await matchMessageRegex(query.confirmation, prompt);
      if (!identical(_ansiRefresh.automationQuery, query) ||
          query.questionReplaced) {
        return;
      }
      if (matches == null ||
          _disposed ||
          !canSend ||
          query.generation != _generation ||
          query.scene != roomRevision ||
          !catalogLedger.current(query.request)) {
        _failAnsiAutomationQuery(query, '问询不匹配声明或来源已变化，未确认操作');
        return;
      }
      query.onReceipt?.call(prompt);
      if (!identical(_ansiRefresh.automationQuery, query)) return;
      if (!canSend ||
          query.generation != _generation ||
          query.scene != roomRevision ||
          !catalogLedger.current(query.request)) {
        _failAnsiAutomationQuery(query, '问询回调后来源已变化，未确认操作');
        return;
      }
      query.echo = query.questionCommitted || query.collector.tail.isEmpty
          ? null
          : visibleText(query.collector.tail).trim();
      query.collector.begin(
        query.request.query,
        rule: query.match?.rule,
        roomRevision: query.scene,
        selfNames: _ansiReplyNames,
      );
      query.confirmed = true;
      query.confirming = false;
      _ansiRefresh.queryDispatch = true;
      try {
        if (!_writeAnsiCommand('y')) {
          _failAnsiAutomationQuery(query, '确认回复未能发送', drain: false);
        }
      } finally {
        _ansiRefresh.queryDispatch = false;
      }
    } on Object catch (error) {
      final reason = error is FormatException
          ? error.message
          : error.runtimeType;
      _failAnsiAutomationQuery(query, '问询匹配失败（$reason），未确认操作');
    }
  }
}

class _AnsiAutomationQuery {
  _AnsiAutomationQuery(
    this.request,
    this.generation,
    this.scene,
    this.confirmation,
    this.onReceipt,
    this.match,
  );
  final CatalogRequest request;
  final int generation, scene;
  final String confirmation;
  final void Function(String)? onReceipt;
  final AnsiAdapterMatch? match;
  bool parsing = false;
  bool confirming = false, confirmed = false;
  bool questionCommitted = false, questionReplaced = false;
  String? echo;
  final collector = AnsiPanels();
  final done = Completer<CatalogSnapshot>();
  Timer? timeout;
}
