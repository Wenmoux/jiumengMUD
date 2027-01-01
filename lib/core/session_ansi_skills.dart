// [INPUT]: 武学命令、自动招式策略、武器快照与本人查询结果。
// [OUTPUT]: 依照武学规则探测招式并串行巡检属性。
// [POS]: 仅用于 ANSI；招式独立启停，和普通触发器共用限速出口。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAnsiSkills on GameSession {
  bool get ansiAutoMovesRunning =>
      isAnsi &&
      _automation?.auxiliaryEnabled == true &&
      automation.auxiliary.hasActiveTrigger('ansi-auto-moves');

  bool handleAnsiSkillAction(String order) {
    final strategy = _ansiRefresh.skills.strategy;
    if (!isAnsi ||
        usesStructuredTransport ||
        strategy == null ||
        _ansiRefresh.skills.commands == null ||
        !canSend ||
        !order.startsWith('_ansi_skill_')) {
      return false;
    }
    switch (order) {
      case '_ansi_skill_auto':
        _showAnsiAutoMoves();
        return true;
      case '_ansi_skill_probe':
        if (_ansiRefresh.skills.probing) return false;
        unawaited(_probeAnsiAutoMoves());
        return true;
      case '_ansi_skill_start':
        final moves = _ansiRefresh.skills.autoMoves;
        if (moves.isEmpty) {
          notice = '请先探测当前激发和绝招。';
          _notify();
          return false;
        }
        try {
          _ansiRefresh.autoHealth.reset();
          AutomationTrigger health(String id, String script) =>
              AutomationTrigger(
                id: id,
                name: '自动招式回气',
                pattern: '__jiumeng_ansi_health_internal__',
                match: AutomationMatch.exact,
                source: AutomationSource.scene,
                cooldownMs: 0,
                script: script,
              );
          final weapons = _ansiRefresh.skills.weaponTypes;
          automation.auxiliary.enableTriggers([
            AutomationTrigger(
              id: 'ansi-auto-moves',
              name: '自动招式',
              pattern: '',
              script: moves.map((m) => m.command).join('\n'),
              intervalMs: strategy.intervalMs,
            ),
            health(
              'ansi-auto-health-start',
              [
                if (weapons.isNotEmpty)
                  '${strategy.prepare} ${weapons.join(' ')}',
                strategy.query,
              ].join('\n'),
            ),
            health(
              'ansi-auto-health-poll',
              '#wait ${strategy.pollMs}\n${strategy.query}',
            ),
            health(
              'ansi-auto-health-cooldown',
              '#wait ${strategy.cooldownMs}\n${strategy.query}',
            ),
            health(
              'ansi-auto-health-recover',
              [
                ...strategy.recovery,
                '#wait ${strategy.recheckMs}',
                strategy.query,
              ].join('\n'),
            ),
          ]);
          automation.auxiliary.invokeTrigger('ansi-auto-health-start');
        } on FormatException catch (error) {
          notice = error.message;
          _notify();
          return false;
        }
        _showAnsiAutoMoves();
        return true;
      case '_ansi_skill_stop':
        _stopAnsiAutoMoves();
        _showAnsiAutoMoves();
        return true;
    }
    return false;
  }

  void _stopAnsiAutoMoves() {
    if (ansiAutoMovesRunning) automation.auxiliary.pauseTriggers();
    _ansiRefresh.autoHealth.reset();
  }

  void _showAnsiAutoMoves() {
    final strategy = _ansiRefresh.skills.strategy;
    final commands = _ansiRefresh.skills.commands;
    if (strategy == null || commands == null) return;
    String seconds(int ms) =>
        (ms / 1000).toString().replaceFirst(RegExp(r'\.0$'), '');
    final moves = _ansiRefresh.skills.autoMoves;
    showAnsiPanel(
      '自动招式',
      [
        if (!ansiAutoMovesRunning && moves.isNotEmpty)
          const GameAction(
            key: 'start',
            label: '启动自动招式',
            command: '_ansi_skill_start',
          ),
        if (ansiAutoMovesRunning)
          const GameAction(
            key: 'stop',
            label: '停止自动招式',
            command: '_ansi_skill_stop',
          ),
        const GameAction(
          key: 'probe',
          label: '探测武学与绝招',
          command: '_ansi_skill_probe',
        ),
        GameAction(key: 'skills', label: '返回技能列表', command: commands.list),
      ],
      copy:
          '${ansiAutoMovesRunning ? '运行中，每${seconds(strategy.intervalMs)}秒一轮。' : '已停止，手动启动后才出招。'}\n'
          '${moves.isEmpty ? '尚未取得可执行绝招。' : moves.map((m) => '${m.label}：${m.command}').join('\n')}\n'
          '武器门类：${_ansiRefresh.skills.weaponTypes.isEmpty ? '未取得，使用已核验激发' : _ansiRefresh.skills.weaponTypes.join('、')}。\n'
          '每${seconds(strategy.pollMs)}秒检查${strategy.field}，低于${strategy.thresholdPercent}%时最多连续回气${strategy.maxRounds}轮。'
          '仍不足时等${seconds(strategy.cooldownMs)}秒再查。'
          '与普通触发器并行运行；断线和 stop 只停止自动招式，不关闭普通触发器。',
    );
  }

  Future<bool> _readAnsiQuery(
    String order, {
    String title = '探测武学与绝招',
    bool background = false,
    bool Function(String)? dispatch,
    CatalogRequest? origin,
    void Function()? onStarted,
  }) async {
    final done = Completer<bool>();
    final generation = _generation;
    void changed() {
      if (done.isCompleted) return;
      if (_disposed ||
          generation != _generation ||
          !canSend ||
          ansiPanels.command != order ||
          (!background && panel == null)) {
        done.complete(false);
      } else if (!ansiPanels.waiting) {
        done.complete(ansiPanels.failure == null);
      }
    }

    if (!requestAnsiPanel(
      order,
      title: title,
      background: background,
      dispatch: dispatch,
      origin: origin,
    )) {
      return false;
    }
    final request = _ansiRefresh.catalogRequest;
    onStarted?.call();
    addListener(changed);
    try {
      changed();
      final completed = await done.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () => false,
      );
      return completed && identical(request, _ansiRefresh.catalogRequest);
    } finally {
      removeListener(changed);
    }
  }

  Future<void> _probeAnsiAutoMoves() async {
    _stopAnsiAutoMoves();
    final book = _ansiRefresh.skills;
    final orders = book.commands;
    if (orders == null) return;
    Future<bool> query(String order) async =>
        identical(book, _ansiRefresh.skills) &&
        await _readAnsiQuery(order) &&
        identical(book, _ansiRefresh.skills);
    book.clear();
    book.probing = true;
    try {
      final inventoryCommand = ansiCommand('ampInventory');
      if (inventoryCommand != null) {
        if (!await query(inventoryCommand)) return;
        book.weaponTypes = _ansiRefresh.inventory.weaponTypes;
        _ansiRefresh.inventory.waiting = false;
      }
      if (!await query(orders.list) || !await query(orders.current)) {
        return;
      }
      if (book.current.isNotEmpty) {
        if (!await query(orders.choices)) return;
        final ids = {
          for (final type in book.current.keys) ?book.currentId(type),
        };
        for (final id in ids.take(20)) {
          if (!await query('${orders.inspect} $id')) return;
        }
      }
      if (!canSend || _disposed) return;
      _showAnsiAutoMoves();
    } finally {
      book.probing = false;
    }
  }

  bool _transmitAnsiSkill(String order) {
    final strategy = _ansiRefresh.skills.strategy;
    if (strategy == null || !ansiAutoMovesRunning) return false;
    if (order != strategy.query) return _write(order);
    final prior = _ansiRefresh.status.field(strategy.field);
    final turn = ++_ansiRefresh.autoHealth.turn;
    final query = _beginAnsiAutomationQuery(order, 6000);
    unawaited(_finishAnsiHealth(query, strategy, prior, turn));
    return true;
  }

  Future<void> _finishAnsiHealth(
    AutomationQuery query,
    AnsiAutoMoves strategy,
    CharacterValue? prior,
    int turn,
  ) async {
    CharacterValue? value;
    try {
      await query.reply;
      value = _ansiRefresh.status.field(strategy.field);
    } on FormatException {
      // 超时和格式错误均延后巡检，仅对本次完整回包执行恢复命令。
    }
    final health = _ansiRefresh.autoHealth;
    if (_disposed || health.turn != turn || !ansiAutoMovesRunning) return;
    final current = value?.current;
    final maximum = value?.maximum;
    final runtime = automation.auxiliary;
    if (identical(value, prior) ||
        current == null ||
        maximum == null ||
        maximum <= 0) {
      runtime.invokeTrigger('ansi-auto-health-poll');
    } else if (current * 100 >= maximum * strategy.thresholdPercent) {
      health.rounds = 0;
      runtime.invokeTrigger('ansi-auto-health-poll');
    } else if (health.rounds < strategy.maxRounds) {
      health.rounds++;
      runtime.invokeTrigger('ansi-auto-health-recover');
    } else {
      health.rounds = 0;
      runtime.invokeTrigger('ansi-auto-health-cooldown');
    }
  }
}

class _AnsiAutoHealth {
  int turn = 0, rounds = 0;
  void reset() {
    turn++;
    rounds = 0;
  }
}
