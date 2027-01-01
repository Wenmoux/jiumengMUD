// [INPUT]: 本人武学、武器 AMP 快照、气血事实与独立内置运行器。
// [OUTPUT]: 激发选择、备招、遗忘确认与串行后台查询。
// [POS]: 仅用于 ANSI；招式独立启停，和普通触发器共用限速出口。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAnsiSkills on GameSession {
  bool get ansiAutoMovesRunning =>
      isAnsi && automation.auxiliary.hasActiveTrigger('ansi-auto-moves');

  bool handleAnsiSkillAction(String order) {
    if (!ansiCapability('advancedAnsiTools') ||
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
              intervalMs: 5000,
            ),
            health(
              'ansi-auto-health-start',
              [
                if (weapons.isNotEmpty) 'bei ${weapons.join(' ')}',
                'hp',
              ].join('\n'),
            ),
            health('ansi-auto-health-poll', '#wait 12000\nhp'),
            health('ansi-auto-health-cooldown', '#wait 6000\nhp'),
            health(
              'ansi-auto-health-recover',
              'exert recover1\nexert recover1\nexert refresh\n'
                  'exert recover\n#wait 3000\nhp',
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
        if (ansiAutoMovesRunning) automation.auxiliary.pauseTriggers();
        _ansiRefresh.autoHealth.reset();
        _showAnsiAutoMoves();
        return true;
    }
    return false;
  }

  void _showAnsiAutoMoves() {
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
        const GameAction(key: 'skills', label: '返回技能列表', command: 'skills'),
      ],
      copy:
          '${ansiAutoMovesRunning ? '运行中，每5秒一轮。' : '已停止，手动启动后才出招。'}\n'
          '${moves.isEmpty ? '尚未取得可执行绝招。' : moves.map((m) => '${m.label}：${m.command}').join('\n')}\n'
          '武器门类：${_ansiRefresh.skills.weaponTypes.isEmpty ? '未取得，使用已核验激发' : _ansiRefresh.skills.weaponTypes.join('、')}。\n'
          '每12秒巡检气血；低于50%时最多连续回气两轮，仍不足则等6秒再查。'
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
    if (ansiAutoMovesRunning) automation.auxiliary.pauseTriggers();
    final book = _ansiRefresh.skills;
    book.clear();
    book.probing = true;
    try {
      _ansiRefresh.inventory.begin();
      final inventoryCommand = ansiCommand('ampInventory');
      if (inventoryCommand == null || !await _readAnsiQuery(inventoryCommand)) {
        return;
      }
      book.weaponTypes = _ansiRefresh.inventory.weaponTypes;
      _ansiRefresh.inventory.waiting = false;
      if (!await _readAnsiQuery('skills') || !await _readAnsiQuery('enable')) {
        return;
      }
      if (book.current.isNotEmpty) {
        if (!await _readAnsiQuery('enable ?')) return;
        final ids = {
          for (final type in book.current.keys) ?book.currentId(type),
        };
        for (final id in ids.take(20)) {
          if (!await _readAnsiQuery('chskill $id')) return;
        }
      }
      if (!canSend || _disposed) return;
      _showAnsiAutoMoves();
    } finally {
      book.probing = false;
    }
  }

  void _onAnsiAutoHealth() {
    final health = _ansiRefresh.autoHealth;
    if (!health.waiting) return;
    health.waiting = false;
    if (!ansiAutoMovesRunning) return;
    final status = _ansiRefresh.status;
    final hp = status.values.where((v) => v.name == '气血').firstOrNull;
    if (health.revision == status.hpRevision ||
        hp?.current == null ||
        hp?.maximum == null ||
        hp!.maximum! <= 0) {
      automation.auxiliary.invokeTrigger('ansi-auto-health-poll');
      return;
    }
    if (hp.current! / hp.maximum! >= 0.5) {
      health.rounds = 0;
      automation.auxiliary.invokeTrigger('ansi-auto-health-poll');
    } else if (health.rounds < 2) {
      health.rounds++;
      automation.auxiliary.invokeTrigger('ansi-auto-health-recover');
    } else {
      health.rounds = 0;
      automation.auxiliary.invokeTrigger('ansi-auto-health-cooldown');
    }
  }
}

class _AnsiAutoHealth {
  bool waiting = false;
  int revision = 0, rounds = 0;
  void reset() {
    waiting = false;
    revision = rounds = 0;
  }
}
