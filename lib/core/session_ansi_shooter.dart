// [INPUT]: 本地小游戏机器人、当前ANSI账号身份及共享限速出口。
// [OUTPUT]: 状态和战斗日志面板；区分结算排队、实际发送与服务器到账。
// [POS]: 独立于普通触发器和自动招式；换账号不继承任务，重连不补发奖励。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

final _ansiShooterBindings = Expando<_AnsiShooterBinding>();

class _AnsiShooterBinding {
  _AnsiShooterBinding(this.scope, this.sender);
  final String scope;
  final SessionAutomation sender;
  late final ShooterRobot robot;
  int intent = 0;
  int settlementSent = 0;
  bool loading = false;
  void dispose() {
    intent++;
    robot.dispose();
    sender.dispose();
  }
}

extension GameSessionAnsiShooter on GameSession {
  ShooterRobot? get ansiShooterRobot => _ansiShooterBindings[this]?.robot;

  _AnsiShooterBinding _shooterBinding() {
    final scope = automationScope!;
    final old = _ansiShooterBindings[this];
    if (old != null && old.scope == scope) return old;
    old?.dispose();
    late final _AnsiShooterBinding binding;
    binding = _AnsiShooterBinding(
      scope,
      automation.createAuxiliary(
        onSent: (order) {
          binding.settlementSent++;
          binding.robot.record('结算已发送 ${binding.settlementSent}/3：$order');
        },
      ),
    );
    bool ready() =>
        !_disposed &&
        isAnsi &&
        canSend &&
        automationScope == scope &&
        _ansiRefresh.entered &&
        panel?.panelPart != PanelPart.inputTemplate &&
        panel?.panelPart != PanelPart.scroll &&
        panel?.confirmation == null;
    binding.robot = ShooterRobot(
      ready: ready,
      saveCooldown: (until) =>
          ClientPreferences.instance.saveShooterCooldown(scope, until),
      onVictory: (amount) async {
        if (!ready() || !binding.robot.active) return;
        binding.settlementSent = 0;
        binding.sender.enableTriggers([
          AutomationTrigger(
            id: 'ansi-shooter-settlement',
            name: '小游戏通关结算',
            pattern: '__local_shooter_victory__',
            match: AutomationMatch.exact,
            source: AutomationSource.scene,
            maxTimes: 1,
            cooldownMs: 0,
            script:
                'fysg add combat_exp $amount\nfysg add daoxing $amount\nfysg add potential $amount',
          ),
        ]);
        if (!binding.sender.invokeTrigger('ansi-shooter-settlement')) {
          throw StateError('本次结算未发出');
        }
        binding.robot.record('结算请求已排队：经验、道行、潜能各$amount；等待实际发送');
      },
    );
    _ansiShooterBindings[this] = binding;
    void refreshPanel() {
      if (_disposed || automationScope != scope) return;
      // 只刷新仍打开的任务面板，不抢回其他弹窗。
      if (ansiPanels.title == '自动小游戏' && panel != null) {
        _showAnsiShooter();
      }
    }

    binding.robot.addListener(refreshPanel);
    binding.sender.addListener(refreshPanel);
    return binding;
  }

  bool handleAnsiShooterAction(String order) {
    if (!ansiCapability('advancedAnsiTools') ||
        !canSend ||
        automationScope == null) {
      return false;
    }
    switch (order) {
      case '_ansi_shooter':
        _shooterBinding();
        _showAnsiShooter();
        return true;
      case '_ansi_shooter_start':
        unawaited(_startAnsiShooter());
        return true;
      case '_ansi_shooter_stop':
        _stopAnsiShooter();
        _showAnsiShooter();
        return true;
      default:
        return false;
    }
  }

  Future<void> _startAnsiShooter() async {
    final binding = _shooterBinding();
    if (binding.loading || binding.robot.active) return;
    binding.loading = true;
    final intent = ++binding.intent;
    try {
      // 先替换旧面板，避免异步读取被通用提交逻辑当成完成后关闭。
      _showAnsiShooter();
      final until = await ClientPreferences.instance.loadShooterCooldown(
        binding.scope,
      );
      if (_disposed ||
          intent != binding.intent ||
          automationScope != binding.scope) {
        return;
      }
      binding.robot.start(savedCooldown: until);
    } on Object {
      if (!_disposed && intent == binding.intent) {
        notice = '无法读取小游戏冷却，未启动';
        binding.robot.record(notice);
      }
    } finally {
      if (intent == binding.intent) {
        binding.loading = false;
        if (!_disposed && ansiPanels.title == '自动小游戏' && panel != null) {
          _showAnsiShooter();
        }
      }
    }
  }

  void _showAnsiShooter() {
    final binding = _ansiShooterBindings[this];
    if (binding == null || _disposed) return;
    final robot = binding.robot, game = robot.arena;
    final seconds = robot.remaining.inSeconds;
    showAnsiPanel(
      '自动小游戏',
      [
        if (!robot.active && !binding.loading)
          const GameAction(
            key: 'start',
            label: '启动自动闯关',
            command: '_ansi_shooter_start',
          ),
        if (robot.active || binding.loading)
          const GameAction(
            key: 'stop',
            label: '停止小游戏',
            command: '_ansi_shooter_stop',
          ),
        const GameAction(
          key: 'refresh',
          label: '刷新状态',
          command: '_ansi_shooter',
        ),
      ],
      copy: [
        binding.loading ? '正在读取已保存的冷却，请稍候' : robot.message,
        if (game != null) '${game.mapName} · 第 ${game.wave}/${game.maxWave} 波',
        if (game != null)
          '击杀 ${game.kills}/${game.expectedKills} · 首领 ${game.bossKills}',
        if (game != null)
          '小游戏气血 ${game.player.health.round()} · ${game.player.weapon.name}',
        if (game != null)
          '本局用时 ${game.elapsedMs ~/ 1000}秒 · 余敌 ${game.enemies.length}',
        '本次通关 ${robot.completed} 局 · 失败 ${robot.failed} 局',
        if (robot.completed > 0)
          '最近通关结算实际发送 ${binding.settlementSent}/3 条；到账以服务器回包为准',
        if (seconds > 0) '下局冷却 ${seconds ~/ 60}分${seconds % 60}秒',
        '关闭面板继续运行，停止只作用于小游戏。',
        '',
        '运行日志（最新在前，保留${ShooterRobot.logLimit}条）',
        if (robot.logs.isEmpty) '暂无日志，启动后显示战斗与击杀进度。',
        ...robot.logs,
        '',
        '按当前规则自动操作；通关冷却30分钟。',
        '角色奖励只提交当前结算指令，到账以服务器为准。',
        if (binding.sender.logs.isNotEmpty) ...[
          '',
          '结算队列日志（不代表奖励到账）',
          ...binding.sender.logs
              .take(6)
              .map((line) => line.replaceAll('触发器', '结算队列')),
        ],
      ].join('\n'),
    );
  }

  void _stopAnsiShooter() {
    final binding = _ansiShooterBindings[this];
    if (binding == null) return;
    binding.intent++;
    binding.loading = false;
    binding.sender.pauseTriggers();
    binding.robot.stop();
  }

  void _suspendAnsiShooter() {
    // 取消旧连接上的结算队列；同账号重连只恢复闯关，不重放申请。
    final binding = _ansiShooterBindings[this];
    binding?.sender.pauseTriggers();
    if (binding?.robot.active == true) {
      binding!.robot.record('连接已断开，等待重连；未发送的旧结算请求已取消');
    }
  }

  void _disposeAnsiShooter() {
    _ansiShooterBindings[this]?.dispose();
    _ansiShooterBindings[this] = null;
  }
}
