// [INPUT]: 端点绑定、随包适配资源、个人频道、ANSI 字符分片与查询回包。
// [OUTPUT]: 生效的区服规则、登录提示默认值、菜单、个人频道与目录回执。
// [POS]: ANSI 适配包运行态；服从会话代次与原有查询收发边界。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

// 缓存资源声明。每个会话独立持有菜单、路由和匹配计数。
final _bundledAdapters = <AssetBundle, Future<List<Map<String, dynamic>>>>{};

Future<List<Map<String, dynamic>>> _readAdapterAssets(
  AssetBundle bundle,
) async {
  final manifest = await AssetManifest.loadFromAssetBundle(bundle);
  final result = <Map<String, dynamic>>[];
  for (final path in manifest.listAssets()) {
    if (!path.startsWith('assets/ansi-adapters/') || !path.endsWith('.json'))
      continue;
    final source = await bundle.loadString(path);
    final data = jsonDecode(source) as Map<String, dynamic>;
    result.add(data);
  }
  return result;
}

extension GameSessionAnsiRules on GameSession {
  String ansiInventoryCommand() => ansiCommand('inventory') ?? 'inventory';

  bool ansiStatusCommand(String order) {
    final family = matchAnsiAdapter(order)?.rule.family;
    if (family == 'status' || family == 'character') {
      return ansiActorTarget(order) == null;
    }
    final configured = ansiCommand('status');
    if (configured != null &&
        normalizeAdapterCommand(order) == normalizeAdapterCommand(configured)) {
      return true;
    }
    return false;
  }

  AnsiPanelType? ansiPanelType(String order) {
    final rule = matchAnsiAdapter(order)?.rule;
    if (rule != null && !rule.panel && !rule.builtin) return null;
    if (rule?.panel != true && ansiPanels.storageFor(order) != null) {
      return AnsiPanelType.inventory;
    }
    if (rule == null &&
        _effectiveAnsiAdapter?.json['panels']?['unmatched'] == 'text') {
      return null;
    }
    final configured = switch (rule?.family) {
      'status' || 'character' => AnsiPanelType.character,
      'inventory' || 'equipment' => AnsiPanelType.inventory,
      'skills' => AnsiPanelType.skills,
      'players' => AnsiPanelType.players,
      'person' =>
        ansiActorTarget(order) == null
            ? AnsiPanelType.players
            : AnsiPanelType.text,
      'map' => AnsiPanelType.map,
      'shop' || 'commerce' => AnsiPanelType.commerce,
      'activation' => AnsiPanelType.activation,
      'environment' => AnsiPanelType.environment,
      _ => null,
    };
    if (configured != null) return configured;
    final queries = ansiPanels.actorQueries;
    if (rule == null && queries != null) {
      final vendor = queries.seller(order);
      if (vendor != null && AnsiActor.validTarget(vendor)) {
        return AnsiPanelType.commerce;
      }
      final question = queries.question(order);
      if (question != null && AnsiActor.validTarget(question[1]!)) {
        return AnsiPanelType.text;
      }
    }
    final skills = _ansiRefresh.skills.commands;
    if (skills != null && rule == null) {
      if (order == skills.list) return AnsiPanelType.skills;
      if (order == skills.current ||
          order == skills.choices ||
          skills.changesActivation(order)) {
        return AnsiPanelType.activation;
      }
    }
    if (rule?.panel == true) return AnsiPanelType.text;
    final command = normalizeAdapterCommand(order);
    final configuredStatus = ansiCommand('status');
    if (configuredStatus != null &&
        command == normalizeAdapterCommand(configuredStatus)) {
      return AnsiPanelType.character;
    }
    return _isInventoryCommand(command) ? AnsiPanelType.inventory : null;
  }

  bool _isInventoryCommand(String normalized) {
    if (ansiPanels.storageFor(normalized) != null) return true;
    for (final purpose in const ['inventory', 'equipment', 'ampInventory']) {
      final command = ansiCommand(purpose);
      if (command != null && normalizeAdapterCommand(command) == normalized) {
        return true;
      }
    }
    return false;
  }

  String ansiCatalogKey(String order) {
    final family = matchAnsiAdapter(order)?.rule.family;
    if (family == 'inventory' ||
        family == 'equipment' ||
        _isInventoryCommand(normalizeAdapterCommand(order))) {
      return 'inventory';
    }
    return order;
  }

  List<GameAction> ansiActorActions(String target, {bool vendor = false}) {
    if (!isAnsi || usesStructuredTransport) return const [];
    final rules = _ansiRefresh.selection;
    final configured = _effectiveAnsiAdapter?.lines;
    final defaults = rules.generic?.lines;
    final actions = <String, GameAction>{};
    for (final source in {defaults, configured}.whereType<AnsiLineRules>()) {
      for (final action in source.actions(target, true, vendor: vendor)) {
        final merchant = ansiPanels.actorQueries?.merchant;
        if (merchant != null &&
            action.key == defaults?.actorQueries?.merchant &&
            merchant != action.key &&
            action.operation == null) {
          actions['shopping'] = GameAction(
            key: merchant,
            label: action.label,
            command: merchant.replaceFirst('{target}', target),
          );
        } else {
          final key = action.key == merchant
              ? 'shopping'
              : AnsiActor.actionKey(action);
          actions[key] = action;
        }
      }
    }
    if (AnsiActor.validTarget(target)) {
      actions.putIfAbsent(
        'give',
        () => AnsiActor.giveAction(target, query: ansiInventoryCommand()),
      );
    }
    return actions.values.toList();
  }

  String? ansiActorTarget(String? order) {
    if (order == null || !isAnsi || usesStructuredTransport) return null;
    return _effectiveAnsiAdapter?.personTarget(order) ??
        _ansiRefresh.selection.generic?.personTarget(order);
  }

  Future<_AnsiAdapterSelection> _selectAnsiAdapter([
    AnsiAdapterPackage? imported,
  ]) async {
    final profile = ansiProfile;
    final host = connectionAddress;
    final port = connectionPort;
    try {
      final bundled = await _bundledAdapters.putIfAbsent(
        rootBundle,
        () => _readAdapterAssets(rootBundle),
      );
      final genericData = bundled
          .where(
            (a) =>
                a['connection'] == null &&
                (a['scope']['profiles'] as List).contains(
                  AnsiProfile.generic.name,
                ),
          )
          .singleOrNull;
      if (genericData == null) throw const FormatException('通用 ANSI 规则缺失或重复');
      final generic = AnsiAdapterPackage.parse(genericData);
      final candidates = bundled
          .where(
            (a) =>
                !identical(a, genericData) &&
                (a['scope']['profiles'] as List).contains(profile.name),
          )
          .map(AnsiAdapterPackage.parse)
          .toList();
      final preset =
          candidates
              .where((a) => a.declaresEndpoint(host, port))
              .singleOrNull ??
          candidates.where((a) => a.connection == null).singleOrNull;
      final defaults =
          preset ??
          candidates
              .where(
                (a) =>
                    a.id == imported?.id ||
                    profile != AnsiProfile.generic &&
                        a.preferredProfile == profile.name,
              )
              .singleOrNull;
      final namedPreset = profile != AnsiProfile.generic ? defaults : null;
      var effective = imported ?? preset ?? namedPreset ?? generic;
      if (imported != null &&
          defaults != null &&
          imported.id == defaults.id &&
          imported.version < defaults.version &&
          imported.storage.isNotEmpty &&
          !imported.storage.any((item) => item.combined) &&
          defaults.storage.any((item) => item.combined)) {
        final storage = imported.inheritStorage(defaults);
        effective = AnsiAdapterPackage.parse({
          ...imported.json,
          'storage': storage,
        });
      }
      // 已保存的结构化包可能仅声明投影，沿用同源随包查询，保留用户的独立规则。
      if (imported != null &&
          preset != null &&
          imported.connection?.protocol == 'evennia' &&
          imported.projectionId == preset.projectionId &&
          imported.rules.every((r) => r.snapshotTopic == null)) {
        final ids = imported.rules.map((r) => r.id).toSet();
        final routes = (preset.json['rules'] as List).where(
          (r) =>
              !ids.contains(r['id']) &&
              !(r['match']['exact'] as List? ?? const []).any(
                (cmd) => imported.match(cmd) != null,
              ) &&
              !imported.rules.any(
                (other) =>
                    other.template != null &&
                    other.spec['match']['template'] == r['match']['template'],
              ),
        );
        effective = AnsiAdapterPackage.parse({
          ...imported.json,
          'rules': [...imported.json['rules'] as List, ...routes],
          'commands': {
            ...?preset.json['commands'] as Map?,
            ...?imported.json['commands'] as Map?,
          },
        });
      }
      if (imported != null &&
          defaults != null &&
          imported.id == defaults.id &&
          imported.version < defaults.version &&
          imported.hasCapability('advancedAnsiTools') &&
          imported.autoMoves == null &&
          defaults.autoMoves != null) {
        effective = AnsiAdapterPackage.parse({
          ...effective.json,
          'autoMoves': defaults.json['autoMoves'],
        });
      }
      if (effective.evenniaMapping == null && effective.projectionId != null) {
        final known = bundled
            .map((a) => a['projection'])
            .whereType<Map>()
            .where((p) => p['id'] == effective.projectionId)
            .singleOrNull;
        if (known != null) {
          effective = AnsiAdapterPackage.parse({
            ...effective.json,
            'projection': known,
          });
        }
      }
      var gmcp = effective.gmcpMapping;
      final projectionId = effective.gmcpProjection;
      if (gmcp == null && projectionId != null) {
        final known = bundled
            .map((a) => a['gmcpProjection'])
            .whereType<Map>()
            .where((spec) => spec['id'] == projectionId)
            .singleOrNull;
        if (known != null) gmcp = GmcpMapping.parse(known);
      }
      return (
        gmcp: gmcp,
        package: effective,
        imported: imported != null,
        generic: generic,
        loginDefaults: identical(defaults, effective) ? null : defaults?.lines,
      );
    } on FlutterError {
      _bundledAdapters.remove(rootBundle);
      return (
        package: imported,
        gmcp: imported?.gmcpMapping,
        imported: imported != null,
        generic: null,
        loginDefaults: null,
      );
    }
  }

  ({int generation, String scope}) get ansiAdapterContext =>
      (generation: _generation, scope: ansiShortcutScope());

  Map<String, ChatCategory?> get ansiChannelOverrides =>
      _ansiRefresh.adapterGeneration == _generation
      ? _ansiRefresh.channelOverrides
      : const {};

  Future<void> setAnsiChannels(Map<String, ChatCategory?> channels) async {
    if (!isAnsi) return;
    final context = ansiAdapterContext;
    final frozen = Map<String, ChatCategory?>.unmodifiable(channels);
    await ClientPreferences.instance.saveAnsiChannels(context.scope, frozen);
    if (_disposed || context != ansiAdapterContext) return;
    _ansiRefresh.channelOverrides = frozen;
    _ansiRefresh.refreshChannels();
    _notify();
  }

  AnsiAdapterPackage? get ansiAdapter =>
      _ansiRefresh.selection.imported ? _effectiveAnsiAdapter : null;
  bool get ansiAdapterImported => ansiAdapter != null;
  AnsiAdapterPackage? get activeAnsiAdapter => _effectiveAnsiAdapter;
  AnsiAdapterPackage? get _effectiveAnsiAdapter =>
      _ansiRefresh.adapterGeneration == _generation && isAnsi
      ? _ansiRefresh.selection.package
      : null;
  List<AnsiCommandGroup> get ansiAdapterMenus =>
      _effectiveAnsiAdapter?.menus ?? const [];
  List<String> get ansiStatusFields =>
      (_effectiveAnsiAdapter?.json['statusFields'] as List?)?.cast<String>() ??
      const [];
  int get ansiRuleEvaluationCount => _ansiRefresh.ruleEvaluations;
  Set<String> get ansiStorageIds => {
    for (final storage in _effectiveAnsiAdapter?.storage ?? const [])
      storage.id,
  };

  void _runConnectCommands() {
    final state = _ansiRefresh;
    if (state.connectCommandsStarted ||
        !state.entered ||
        ansiLoginPending ||
        !canSend ||
        _ansiQueryBusy)
      return;
    state.connectCommandsStarted = true;
    final adapter = _effectiveAnsiAdapter;
    final orders = adapter?.json['connectCommands'] as List?;
    if (adapter == null || orders == null || orders.isEmpty) return;
    final generation = _generation;
    scheduleMicrotask(() async {
      for (final order in orders.cast<String>()) {
        if (_disposed ||
            generation != _generation ||
            !canSend ||
            !identical(adapter, _effectiveAnsiAdapter))
          return;
        try {
          final rule = matchAnsiAdapter(order)?.rule;
          if (rule != null && (rule.panel || rule.builtin)) {
            await _beginAnsiAutomationQuery(order, 6000).reply;
          } else if (!await automation.executeCommands([order])) {
            return;
          }
        } on Object catch (error) {
          if (!_disposed && generation == _generation) {
            notice = '连接指令已停止：$error';
            _notify();
          }
          return;
        }
      }
    });
  }

  void _updateAdapterStatus(
    AnsiAdapterMatch match,
    AnsiRuleParseResult parsed,
  ) {
    if (!parsed.readOnly &&
        (match.rule.family == 'status' || match.rule.family == 'character') &&
        match.captures.isEmpty) {
      _ansiRefresh.status.updateFields(parsed.fields);
    }
  }

  void _receiveAnsiDeclaredRecords(
    String text,
    AnsiAdapterPackage adapter,
    AnsiByteDecoder decoder,
    AnsiTerminalBuffer terminal,
  ) {
    final end = adapter.recordEnd!;
    var remaining = _ansiRefresh.recordSuffix + text;
    _ansiRefresh.recordSuffix = '';
    var at = remaining.indexOf(end);
    while (at >= 0) {
      final stop = at + end.length;
      _receiveAnsiChunk(
        [],
        decoder,
        terminal,
        decodedText: remaining.substring(0, stop),
      );
      if (terminal.canEndRecord &&
          !terminal.hasExtendedLine &&
          AnsiRendition.text(terminal.current) == adapter.recordEndText) {
        terminal.finishInput();
        _replaceAnsiTail(null);
        _finishAnsiTelnetRecord();
      }
      remaining = remaining.substring(stop);
      at = remaining.indexOf(end);
    }
    // Only a possible delimiter prefix is retained; body text remains streaming.
    var held = remaining.length < end.length
        ? remaining.length
        : end.length - 1;
    while (held > 0 &&
        !end.startsWith(remaining.substring(remaining.length - held))) {
      held--;
    }
    final bodyLength = remaining.length - held;
    _ansiRefresh.recordSuffix = remaining.substring(bodyLength);
    if (bodyLength > 0) {
      _receiveAnsiChunk(
        [],
        decoder,
        terminal,
        decodedText: remaining.substring(0, bodyLength),
      );
    }
  }

  Future<void> loadAnsiAdapter() async {
    if (_disposed || !isAnsi) return;
    final context = ansiAdapterContext;
    final state = _ansiRefresh;
    if (state.adapterGeneration != _generation) {
      state.clearAdapter();
      state.adapterGeneration = _generation;
    }
    if (state.adapterActivationPending) return;
    final revision = ++state.adapterRevision;
    bool current() =>
        !_disposed &&
        context == ansiAdapterContext &&
        revision == state.adapterRevision;
    final previousChannels = state.channelOverrides;
    try {
      final channels = await ClientPreferences.instance.loadAnsiChannels(
        context.scope,
      );
      if (!current()) return;
      if (identical(previousChannels, state.channelOverrides)) {
        state.channelOverrides = channels;
      }
      final adapter = await const AnsiAdapterStorage().load(
        context.scope,
        ansiProfile.name,
      );
      if (!current()) return;
      final selection = await _selectAnsiAdapter(adapter);
      if (!current()) return;
      state.selection = selection;
    } on FormatException catch (error) {
      if (!current()) return;
      state.selection = _noAnsiAdapter;
      notice = 'ANSI 适配包未启用：${error.message}';
    } on FileSystemException catch (error) {
      if (!current()) return;
      state.selection = _noAnsiAdapter;
      notice = 'ANSI 适配包读取失败：${error.message}';
    } finally {
      if (current()) {
        state.bindSkills();
        state.refreshChannels();
      }
    }
  }

  Future<AnsiAdapterPackage> installAnsiAdapter(
    String source, {
    List<AnsiCommandGroup>? groups,
  }) async {
    if (!isAnsi) throw const FormatException('ANSI 适配包只能绑定 ANSI 端点');
    final context = ansiAdapterContext;
    if (_evennia != null) {
      final candidate = AnsiAdapterPackage.decode(source);
      final selection = await _selectAnsiAdapter(candidate);
      if (_disposed || context != ansiAdapterContext)
        throw const FormatException('连接已切换，请在当前区服重新导入');
      if (selection.package?.evenniaMapping == null ||
          candidate.connection?.protocol != 'evennia' ||
          !candidate.declaresEndpoint(connectionAddress, connectionPort)) {
        throw const FormatException('请选择当前结构化线路的适配包');
      }
    }
    final adapter = await const AnsiAdapterStorage().install(
      context.scope,
      ansiProfile.name,
      source,
      groups: groups,
    );
    if (_disposed || context != ansiAdapterContext) return adapter;
    final revision = ++_ansiRefresh.adapterRevision;
    final selection = await _selectAnsiAdapter(adapter);
    if (_disposed ||
        context != ansiAdapterContext ||
        revision != _ansiRefresh.adapterRevision) {
      return adapter;
    }
    _ansiRefresh.pendingAdapter = selection;
    _activatePendingAnsiAdapter();
    _notify();
    return adapter;
  }

  Future<void> uninstallAnsiAdapter() async {
    if (!isAnsi) return;
    final context = ansiAdapterContext;
    await const AnsiAdapterStorage().uninstall(context.scope);
    if (_disposed || context != ansiAdapterContext) return;
    final revision = ++_ansiRefresh.adapterRevision;
    final builtin = await _selectAnsiAdapter();
    if (_disposed ||
        context != ansiAdapterContext ||
        revision != _ansiRefresh.adapterRevision) {
      return;
    }
    if (_evennia != null &&
        (builtin.package?.evenniaMapping == null ||
            builtin.package?.declaresEndpoint(
                  connectionAddress,
                  connectionPort,
                ) !=
                true)) {
      _failed('结构化线路的适配包已移除，请重新选择区服。');
      return;
    }
    _ansiRefresh.pendingAdapter = builtin;
    _activatePendingAnsiAdapter();
    _notify();
  }

  AnsiAdapterMatch? matchAnsiAdapter(String command) {
    final adapter = _effectiveAnsiAdapter;
    if (adapter == null) return null;
    AnsiAdapterMatch? evaluate(AnsiAdapterPackage source) {
      final before = source.evaluations;
      try {
        return source.match(command);
      } finally {
        _ansiRefresh.ruleEvaluations += source.evaluations - before;
      }
    }

    final match = evaluate(adapter);
    final generic = _ansiRefresh.selection.generic;
    if (match != null ||
        ansiPanels.storageFor(command) != null ||
        generic == null ||
        identical(adapter, generic) ||
        usesStructuredTransport ||
        adapter.json['panels']?['unmatched'] == 'text') {
      return match;
    }
    return evaluate(generic);
  }

  void _activatePendingAnsiAdapter() {
    if (!_ansiRefresh.adapterActivationPending) return;
    if (ansiPanels.waiting ||
        ansiPanels.paging ||
        _ansiRefresh.actorProbe?.sent == true ||
        _ansiRefresh.automationQuery != null ||
        ansiPanels.confirmationPrompt != null ||
        _ansiRefresh.catalogRequest?.result == CatalogResult.reading) {
      notice = '适配包已保存，当前查询结束后启用。';
      return;
    }
    final raw = ansiPanels.source;
    final title = ansiPanels.title;
    final suffix = _ansiRefresh.recordSuffix;
    _ansiRefresh.recordSuffix = '';
    final decoder = _ansiDecoder, terminal = _ansiTerminal;
    if (suffix.isNotEmpty && decoder != null && terminal != null) {
      _receiveAnsiChunk([], decoder, terminal, decodedText: suffix);
      if (!_ansiRefresh.adapterActivationPending) return;
    }
    final previousMapping = _ansiRefresh.selection.gmcp;
    _stopAnsiAutoMoves();
    _ansiRefresh.activatePendingAdapter();
    _ansiRefresh.capturePublicChat = ansiCapability('capturePublicChat');
    _ansiRefresh.status.clear();
    if (_ansiTerminal != null &&
        !identical(previousMapping, _ansiRefresh.selection.gmcp)) {
      _bindGmcpProjection();
    }
    final scene = _evennia;
    if (scene != null) {
      scene.bindPanels(activeAnsiAdapter);
      _gmcpState.clearActive();
      _objectVitals.clear();
      exits = objects = const [];
      _inventory = const [];
      room = description = roomNotice = '';
      roomRevision++;
      _syncCatalogScope();
    }
    shortcuts = [];
    _cancelAnsiPanel();
    if (panel != null) {
      _mergePanel(
        GameEvent(
          EventKind.panel,
          '$title\n$raw\n适配包已切换，请重新读取后操作。',
          panelPart: PanelPart.body,
        ),
      );
    }
    notice = 'ANSI 适配包已切换。';
  }

  bool routeAnsiAdapterCommand(String command, AnsiAdapterMatch match) {
    if (match.rule.builtin) return requestAnsiPanel(command, manual: true);
    if (!match.rule.panel) {
      return _writeAnsiCommand(match.wireCommand);
    }
    return requestAnsiPanel(
      command,
      title: match.rule.title,
      manual: true,
      adapterMatch: match,
    );
  }

  bool _publishAnsiAdapterPanel() {
    if (!isAnsi) return false;
    var match = _ansiRefresh.ruleMatch;
    if (match == null && !ansiPanels.waiting && ansiPanels.failure == null) {
      final rule = _effectiveAnsiAdapter?.inspectionItem;
      final target = ansiActorTarget(ansiPanels.command);
      if (rule != null &&
          target != null &&
          !AnsiActor.living(ansiPanels.source) &&
          AnsiItems.hasHeading(ansiPanels.source, target)) {
        final captures = rule.captures(ansiPanels.command!);
        if (captures != null) {
          match = AnsiAdapterMatch(
            _effectiveAnsiAdapter!,
            rule,
            ansiPanels.command!,
            captures,
          );
          _ansiRefresh.ruleMatch = match;
        }
      }
    }
    if (match == null) return false;
    if (ansiPanels.confirmationPrompt != null) {
      for (final event in _bindCatalogEvents(ansiPanels.snapshot())) {
        _mergePanel(event);
      }
      _ansiRefresh.anchor = panel;
      _notify();
      return true;
    }
    if (ansiPanels.paging) {
      final facts =
          match.rule.spec['presentation']['localOverview'] == true &&
              _localCommandMenu
          ? ansiPanels.overviewFacts
          : const <CatalogEntry>[];
      for (final event in _bindCatalogEvents([
        GameEvent(
          EventKind.panel,
          '${match.rule.title}\n${ansiPanels.source}\n本页尚未收齐，当前仅显示原文。',
          panelPart: PanelPart.body,
          catalog: CatalogSnapshot(
            title: match.rule.title,
            raw: ansiPanels.source,
            entries: facts,
          ),
        ),
        if (ansiPanels.relatedActions.isNotEmpty)
          GameEvent(
            EventKind.panel,
            '',
            panelPart: PanelPart.secondaryActions,
            actions: ansiPanels.relatedActions,
          ),
      ])) {
        _mergePanel(event);
      }
      _ansiRefresh.anchor = panel;
      _notify();
      return true;
    }
    if (ansiPanels.waiting) {
      final facts =
          match.rule.spec['presentation']['localOverview'] == true &&
              _localCommandMenu
          ? ansiPanels.overviewFacts
          : const <CatalogEntry>[];
      if (_ansiRefresh.anchor == null || facts.isNotEmpty) {
        _mergePanel(
          GameEvent(
            EventKind.panel,
            '${match.rule.title}\n${facts.isEmpty ? '正在读取完整回包…' : facts.map((e) => '${e.name}　${e.detail}').join('\n')}',
            panelPart: PanelPart.body,
          ),
        );
        _ansiRefresh.anchor = panel;
      }
      _notify();
      return true;
    }
    final revision = ansiPanels.revision;
    if (_ansiRefresh.ruleParseRevision == revision) return true;
    _ansiRefresh.ruleParseRevision = revision;
    final request = _ansiRefresh.catalogRequest;
    final generation = _generation, scene = roomRevision;
    final raw = ansiPanels.source;
    final expected = panel;
    final frozen = match;
    final failure = ansiPanels.failure;
    unawaited(() async {
      AnsiRuleParseResult parsed;
      try {
        parsed = failure != null
            ? AnsiRuleParseResult(
                raw: raw,
                body: raw,
                readOnly: true,
                failure: failure,
              )
            : await parseAnsiRuleReply(
                frozen.package,
                frozen.rule.spec['parserRef'] as String,
                raw,
              );
      } catch (error) {
        parsed = AnsiRuleParseResult(
          raw: raw,
          body: raw,
          readOnly: true,
          failure: '解析结果无效：$error',
        );
      }
      _syncCatalogScope();
      if (_disposed ||
          generation != _generation ||
          revision != ansiPanels.revision ||
          !identical(expected, panel) ||
          !identical(frozen, _ansiRefresh.ruleMatch) ||
          request == null ||
          !identical(request, _ansiRefresh.catalogRequest))
        return;
      if (scene != roomRevision || !catalogLedger.current(request)) {
        // 已收完的回包仍可阅读，过期请求不能一直占用查询通道。
        _ansiRefresh.catalogRequest = null;
        _ansiRefresh.catalogActions.clear();
        _mergePanel(
          GameEvent(
            EventKind.panel,
            '${ansiPanels.title}\n$raw',
            panelPart: PanelPart.body,
          ),
        );
        _ansiRefresh.anchor = panel;
        _activatePendingAnsiAdapter();
        _notify();
        return;
      }
      if (parsed.readOnly && frozen.rule.fallbackToText) {
        _fallbackAnsiQuery(parsed.failure ?? '无法识别回包，已保留原文。');
        return;
      }
      List<GameEvent> events;
      try {
        events = ansiAdapterEvents(frozen, parsed);
        _updateAdapterStatus(frozen, parsed);
      } on FormatException catch (error) {
        if (frozen.rule.fallbackToText) {
          _fallbackAnsiQuery(error.message);
          return;
        }
        events = [
          GameEvent(
            EventKind.panel,
            '${frozen.rule.title}\n$raw\n${error.message}',
            panelPart: PanelPart.body,
          ),
        ];
      }
      for (final event in _bindCatalogEvents(events)) {
        _mergePanel(event);
      }
      _ansiRefresh.anchor = panel;
      _activatePendingAnsiAdapter();
      _notify();
    }());
    return true;
  }

  List<GameEvent> ansiAdapterEvents(
    AnsiAdapterMatch match,
    AnsiRuleParseResult parsed, {
    CatalogRequest? requestContext,
  }) {
    final presentation = match.rule.spec['presentation'] as Map;
    final title =
        requestContext == null &&
            ansiPanels.command == match.command &&
            ansiPanels.title.isNotEmpty
        ? ansiPanels.title
        : match.rule.title;
    final kind = presentation['kind'] as String;
    final copy = StringBuffer('$title\n${parsed.body}');
    if (parsed.failure != null) copy.write('\n${parsed.failure}');
    if (parsed.explicitEmpty) copy.write('\n空目录');
    final entries = <CatalogEntry>[];
    final entryActions = <String?, List<GameAction>>{};
    final entryActionId = presentation['entryAction'] as String?;
    if (!parsed.readOnly) {
      for (final entry in parsed.entries) {
        final name = entry['name'] as String? ?? entry['id'] as String? ?? '条目';
        final id = entry['id'] as String?;
        final suffix = [
          if (entry['count'] != null) '数量 ${entry['count']}',
          if (entry['status'] != null) '${entry['status']}',
          if (entry['detail'] != null) '${entry['detail']}',
        ].where((s) => s.isNotEmpty).join(' · ');
        final declaredActions = [
          if (id != null && match.rule.family == 'inventory')
            for (final operation in AnsiItems.storageOperations(
              id,
              match.package.storage,
            ))
              GameAction(
                key: operation.opensCatalog ? 'open-container' : 'storage-put',
                label: operation.label,
                command: '',
                operation: operation,
              ),
          for (final spec in (match.rule.spec['actions'] as List).cast<Map>())
            if (spec['placement'] == 'entry')
              ..._ansiRuleAction(
                match,
                parsed,
                spec,
                target: id,
                requestContext: requestContext,
              ),
        ];
        entryActions[id] = declaredActions;
        entries.add(
          CatalogEntry(
            name: name,
            id: id,
            count: entry['count'] as int?,
            level: entry['level'] as int?,
            type: entry['type'] as String? ?? '',
            status: entry['status'] as String? ?? '',
            detail: suffix,
            price: entry['price'] as String? ?? '',
            operations: [
              ...(entry['operations'] as List? ?? const [])
                  .cast<CatalogOperation>(),
              ...declaredActions
                  .map((a) => a.operation)
                  .whereType<CatalogOperation>(),
            ],
          ),
        );
      }
    }
    final panelCandidates = [
      if (!parsed.readOnly)
        for (final (index, operation) in parsed.operations.indexed)
          GameAction(
            key: 'declared-$index',
            label: operation.label,
            command: '',
            operation: operation,
          ),
      for (final spec in (match.rule.spec['actions'] as List).cast<Map>())
        if (spec['placement'] != 'entry' && spec['placement'] != 'primary')
          ..._ansiRuleAction(
            match,
            parsed,
            spec,
            requestContext: requestContext,
          ),
      ...ansiPanels.relatedActions,
    ];
    final declaredPrimaryActions = [
      for (final spec in (match.rule.spec['actions'] as List).cast<Map>())
        if (spec['placement'] == 'primary')
          ..._ansiRuleAction(
            match,
            parsed,
            spec,
            requestContext: requestContext,
          ),
    ];
    final seenActions = <(String, bool)>{};
    final panelActions = [
      for (final action in panelCandidates)
        if (seenActions.add((
          action.operation?.commandTemplate ?? action.command,
          action.operation?.sendsOnly ?? false,
        )))
          action,
    ];
    final inventory = presentation['kind'] == 'inventory';
    final actions = [
      for (final entry in entries)
        GameAction(
          key: '${match.rule.id}-${entry.id}',
          label: entry.name,
          command: '',
          entry: entry,
          operation: entryActions[entry.id]
              ?.where((a) => a.key == entryActionId)
              .firstOrNull
              ?.operation,
          subtitle: entry.detail.isEmpty ? null : entry.detail,
        ),
    ];
    final declaredTabs = presentation['tabs'] as List?;
    final tabs =
        presentation['localOverview'] == true &&
            _localCommandMenu &&
            parsed.sections.values.any((s) => s.fields.isNotEmpty)
        ? declaredTabs?.where((t) => t['kind'] == 'fields').take(1).toList()
        : declaredTabs;
    final snapshot = CatalogSnapshot(
      title: title,
      raw: parsed.raw,
      entries: [
        ...entries,
        for (final e in parsed.fields.entries)
          CatalogEntry(
            name: e.key,
            type: presentation['factType'] as String? ?? title,
            detail: e.value,
          ),
        for (final section in parsed.sections.entries)
          for (final e in section.value.fields.entries)
            CatalogEntry(
              name: e.key,
              detail: e.value,
              type:
                  presentation['factType'] as String? ??
                  (tabs ?? const [])
                          .where(
                            (t) => t['source'] == 'sections.${section.key}',
                          )
                          .firstOrNull?['name']
                      as String? ??
                  section.key,
            ),
      ],
      operations: parsed.readOnly
          ? const []
          : [
              ...parsed.operations,
              for (final section in parsed.sections.values)
                if (!section.readOnly) ...section.operations,
            ],
    );
    return [
      GameEvent(
        EventKind.panel,
        copy.toString(),
        panelPart: PanelPart.body,
        catalog: snapshot,
        presentation: PanelPresentation(
          kind: kind,
          columns: presentation['columns'] as int?,
          fields: [for (final e in parsed.fields.entries) (e.key, e.value)],
        ),
        actions: inventory ? panelActions : const [],
        inventory: inventory && !parsed.readOnly
            ? [
                for (final entry in entries)
                  InventoryItem(
                    entry.name,
                    entry.id ?? '',
                    entry.type,
                    entry.detail,
                    entry.count,
                    [
                      for (final action
                          in entryActions[entry.id] ?? const <GameAction>[])
                        GameAction(
                          key: action.key == 'open-container'
                              ? 'open-container'
                              : action.key == entryActionId
                              ? 'look'
                              : 'operation-${action.key}',
                          label: action.label,
                          command: action.command,
                          operation: action.operation,
                          entry: entry,
                        ),
                    ],
                    entry: entry,
                  ),
              ]
            : null,
      ),
      if (tabs != null && !parsed.readOnly)
        GameEvent(
          EventKind.panel,
          '',
          panelPart: PanelPart.primaryActions,
          actions: [
            for (final (index, tab) in tabs.indexed)
              GameAction(
                key: 'section-$index',
                label: tab['name'] as String,
                command: '',
                subtitle: _ansiRuleTabText(parsed, tab['source'] as String),
                menu: tab['source'] == 'actions'
                    ? panelActions
                    : tab['source'] == 'entries'
                    ? actions
                    : _ansiRuleTabActions(parsed, tab['source'] as String),
                presentation: _ansiRuleTabPresentation(parsed, tab),
              ),
          ],
        )
      else if (!inventory && actions.isNotEmpty)
        GameEvent(
          EventKind.panel,
          '',
          actions: actions,
          columns: presentation['columns'] as int? ?? 2,
          presentation: PanelPresentation(
            kind: kind,
            columns: presentation['columns'] as int?,
          ),
          panelPart: PanelPart.primaryActions,
        ),
      if (declaredPrimaryActions.isNotEmpty)
        GameEvent(
          EventKind.panel,
          '',
          actions: declaredPrimaryActions,
          columns: presentation['columns'] as int?,
          panelPart: PanelPart.primaryActions,
        ),
      if (!inventory &&
          panelActions.isNotEmpty &&
          (tabs == null || !tabs.any((t) => t['source'] == 'actions')))
        GameEvent(
          EventKind.panel,
          '',
          actions: panelActions,
          columns: presentation['columns'] as int?,
          panelPart: PanelPart.secondaryActions,
        ),
    ];
  }

  String _ansiRuleTabText(AnsiRuleParseResult parsed, String source) {
    final section = source.startsWith('sections.')
        ? parsed.sections[source.substring(9)]
        : null;
    return section?.body ?? (source == 'body' ? parsed.body : '');
  }

  PanelPresentation _ansiRuleTabPresentation(
    AnsiRuleParseResult parsed,
    dynamic tab,
  ) {
    final source = tab['source'] as String;
    final fields = source.startsWith('sections.')
        ? parsed.sections[source.substring(9)]?.fields
        : source == 'fields'
        ? parsed.fields
        : null;
    return PanelPresentation(
      kind: tab['kind'] as String,
      columns: tab['columns'] as int?,
      fields: [
        for (final e in (fields ?? const <String, String>{}).entries)
          (e.key, e.value),
      ],
    );
  }

  List<GameAction> _ansiRuleTabActions(
    AnsiRuleParseResult parsed,
    String source,
  ) {
    final section = source.startsWith('sections.')
        ? parsed.sections[source.substring(9)]
        : null;
    if (parsed.readOnly || section == null || section.readOnly) return const [];
    return [
      for (final (index, op) in section.operations.indexed)
        GameAction(
          key: 'declared-$index',
          label: op.label,
          command: '',
          operation: op,
        ),
    ];
  }

  List<GameAction> _ansiRuleAction(
    AnsiAdapterMatch match,
    AnsiRuleParseResult parsed,
    Map spec, {
    String? target,
    CatalogRequest? requestContext,
  }) {
    final request = requestContext ?? _ansiRefresh.catalogRequest;
    final capturedTarget = match.captures['target'];
    final values = <String, Object?>{
      'entry.target': target,
      for (final e in match.captures.entries) 'captures.${e.key}': e.value,
      'origin.current': request != null && catalogLedger.current(request),
      'origin.kind': _ansiRefresh.ruleOrigins[request] ?? 'query',
      'context.targetMatches':
          capturedTarget != null &&
          AnsiItems.hasHeading(parsed.raw, capturedTarget),
      'context.itemConfirmed':
          !parsed.readOnly && !AnsiActor.living(parsed.raw),
    };
    for (final condition in spec['when'] as List? ?? const []) {
      final value = values[condition['field']];
      if (condition.containsKey('exists')
          ? (value != null) != condition['exists']
          : value != condition['equals'])
        return const [];
    }
    final kind = spec['kind'];
    final label = spec['name'] as String;
    final key = spec['id'] as String;
    if (kind == 'back') {
      final root = _ansiRefresh.catalogRootRequest;
      return root == null
          ? const []
          : [
              GameAction(
                key: key,
                label: label,
                command: '_catalog_back ${root.id}',
              ),
            ];
    }
    if (kind == 'close')
      return [
        GameAction(key: key, label: label, command: '_ansi_adapter_close'),
      ];
    if (kind == 'refresh') {
      final command = match.package.refresh[spec['family']];
      return command == null
          ? const []
          : [GameAction(key: key, label: label, command: command)];
    }
    if (parsed.readOnly) return const [];
    var command = spec['commandTemplate'] as String;
    for (final binding in (spec['bindings'] as Map? ?? const {}).entries) {
      final value = values[binding.value['from']];
      if (value is! String) return const [];
      CatalogParameter(
        name: binding.key as String,
        kind: CatalogValue.identifier,
      ).validate(value, const []);
      command = command.replaceAll('{${binding.key}}', value);
    }
    final parameters = [
      for (final p in spec['parameters'] as List? ?? const [])
        CatalogParameter(
          name: p['name'] as String,
          kind: CatalogValue.values.byName(p['kind'] as String? ?? 'text'),
          source: CatalogSource.values.byName(
            p['source'] as String? ?? 'input',
          ),
          optional: p['optional'] == true,
          maximum: p['maximum'] as int?,
          catalogKey: p['catalogKey'] as String?,
          query: p['query'] as String?,
        ),
    ];
    final operation = CatalogOperation(
      label: label,
      commandTemplate: command,
      parameters: parameters,
      confirm: spec['confirm'] == true,
      sendsOnly: kind == 'send',
    );
    return [
      GameAction(key: key, label: label, command: '', operation: operation),
    ];
  }
}
