// [INPUT]: 小游戏战场快照、时钟、连接门槛和冷却持久化回调。
// [OUTPUT]: 自动闯关、独立启停、冷却和带时刻的有界战斗日志。
// [POS]: 不改战场实体属性；不联网，不影响普通触发器及其他自动任务。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'shooter_arena.dart';

class ShooterPilot {
  ShooterInput decide(ShooterArena game) {
    final p = game.player;
    ShooterActor? target;
    var nearest = double.infinity;
    for (final e in game.enemies) {
      final d = pow(e.x - p.x, 2) + pow(e.y - p.y, 2);
      if (d < nearest) {
        nearest = d.toDouble();
        target = e;
      }
    }
    if (target == null) return const ShooterInput();
    var moveX = target.x, moveY = target.y;
    var distance = sqrt(nearest);
    final preferred = min(160.0, p.weapon.range * .6);
    for (final item in game.pickups) {
      final d = sqrt(pow(item.x - p.x, 2) + pow(item.y - p.y, 2));
      if (item.weapon.power > p.weapon.power * 1.2 && d < 220) {
        moveX = item.x;
        moveY = item.y;
        distance = d;
        break;
      }
    }
    var dx = moveX - p.x, dy = moveY - p.y;
    final loot = moveX != target.x || moveY != target.y;
    if (!loot && distance < preferred) {
      if (distance < 65) {
        dx = -dx;
        dy = -dy;
      } else {
        dx = 0;
        dy = 0;
      }
    }
    final length = max(1.0, sqrt(dx * dx + dy * dy));
    final lead = min(30.0, sqrt(nearest) / p.weapon.speed);
    final danger = game.shots.any(
      (s) => s.enemy && (s.x - p.x).abs() < 45 && (s.y - p.y).abs() < 45,
    );
    return ShooterInput(
      x: dx / length,
      y: dy / length,
      aimX: target.x + target.vx * lead,
      aimY: target.y + target.vy * lead,
      fire: true,
      dodge: danger && p.dodgeCooldown == 0,
    );
  }
}

class ShooterRobot extends ChangeNotifier {
  ShooterRobot({
    required this.ready,
    required this.saveCooldown,
    required this.onVictory,
    DateTime Function()? now,
    ShooterArena Function()? createArena,
  }) : now = now ?? DateTime.now,
       createArena = createArena ?? ShooterArena.new;
  final bool Function() ready;
  final Future<void> Function(DateTime) saveCooldown;
  final Future<void> Function(int) onVictory;
  final DateTime Function() now;
  final ShooterArena Function() createArena;
  final pilot = ShooterPilot();
  ShooterArena? arena;
  DateTime? cooldownUntil;
  Timer? _timer;
  bool active = false, _finishing = false, _disposed = false;
  int _generation = 0, completed = 0, failed = 0, _notificationTicks = 0;
  static const logLimit = 100;
  final _logs = <String>[];
  List<String> get logs => List.unmodifiable(_logs);
  double _lastCombatLogMs = 0;
  String message = '尚未启动';
  Duration get remaining {
    final value = cooldownUntil?.difference(now()) ?? Duration.zero;
    return value.isNegative ? Duration.zero : value;
  }

  void start({DateTime? savedCooldown, bool schedule = true}) {
    if (_disposed || active) return;
    if (savedCooldown != null &&
        (cooldownUntil == null || savedCooldown.isAfter(cooldownUntil!))) {
      cooldownUntil = savedCooldown;
    }
    active = true;
    _generation++;
    _publish('已启动', force: true);
    _timer?.cancel();
    // 每50ms只推进三帧，不追赶后台积压，不重建整个工作台。
    if (schedule) {
      _timer = Timer.periodic(
        const Duration(milliseconds: 50),
        (_) => advance(),
      );
    }
    advance();
  }

  void advance() {
    if (_disposed || !active || _finishing) return;
    if (!ready()) {
      _publish('等待连接或输入问询结束');
      return;
    }
    if (remaining > Duration.zero) {
      _publish('冷却中，到时自动开始下一局');
      return;
    }
    if (arena == null) {
      arena = createArena();
      _lastCombatLogMs = 0;
      record('进入战场：${arena!.mapName}，第1/${arena!.maxWave}波');
    }
    final game = arena!;
    final kills = game.kills, bosses = game.bossKills, wave = game.wave;
    final weapon = game.player.weapon.name;
    for (var i = 0; i < 3 && !game.finished; i++) {
      game.step(pilot.decide(game));
    }
    if (game.kills > kills) {
      record(
        '击杀敌人×${game.kills - kills}，累计${game.kills}/${game.expectedKills}',
      );
    }
    if (game.bossKills > bosses) {
      record(
        '击杀首领×${game.bossKills - bosses}，累计${game.bossKills}/${game.maxWave}',
      );
    }
    if (game.wave != wave) record('进入第${game.wave}/${game.maxWave}波');
    if (game.player.weapon.name != weapon) {
      record('拾取武器：${game.player.weapon.name}');
    }
    if (!game.finished && game.elapsedMs - _lastCombatLogMs >= 2000) {
      _lastCombatLogMs = game.elapsedMs;
      record(
        '交战${game.elapsedMs ~/ 1000}秒 · 第${game.wave}波 · '
        '余敌${game.enemies.length} · 气血${game.player.health.round()} · '
        '${game.player.weapon.name}',
      );
    }
    if (game.finished) {
      if (game.won) {
        unawaited(_finish(game));
      } else {
        failed++;
        arena = null;
        cooldownUntil = now().add(const Duration(seconds: 5));
        _publish('本局失败，稍后重新开始', force: true);
      }
    } else {
      _publish('自动瞄准、移动与射击');
    }
  }

  void _publish(String value, {bool force = false}) {
    final changed = message != value;
    message = value;
    if (changed || force) record(value);
    if (force || changed || ++_notificationTicks >= 20) {
      _notificationTicks = 0;
      if (!_disposed) notifyListeners();
    }
  }

  void record(String content) {
    if (_disposed) return;
    final time = now().toIso8601String().substring(11, 19);
    _logs.insert(0, '$time $content');
    if (_logs.length > logLimit) _logs.removeLast();
    notifyListeners();
  }

  Future<void> _finish(ShooterArena game) async {
    _finishing = true;
    final stamp = _generation;
    cooldownUntil = now().add(shooterCooldown);
    completed++;
    _publish('十波通关，正在保存30分钟冷却', force: true);
    try {
      // 先记冷却，再申请一次奖励；重连和重开不得补发同局申请。
      await saveCooldown(cooldownUntil!);
      if (_disposed || !active || stamp != _generation) return;
      record('冷却已保存，正在准备结算请求');
      if (!ready()) {
        _publish('连接或输入状态变化，本局结算未排队；不会自动补发', force: true);
        return;
      }
      await onVictory(game.reward);
      if (!_disposed && stamp == _generation) {
        _publish('通关结算已排队，到账以服务器为准', force: true);
      }
    } catch (_) {
      if (!_disposed && stamp == _generation) {
        active = false;
        _timer?.cancel();
        _publish('冷却保存或结算失败，请检查后手动启动；不会自动补发', force: true);
      }
    } finally {
      _finishing = false;
      if (!_disposed) {
        arena = null;
        notifyListeners();
      }
    }
  }

  void stop() {
    if (_disposed) return;
    active = false;
    _generation++;
    _timer?.cancel();
    _timer = null;
    arena = null;
    _publish('已手动停止，未发送的结算请求已取消', force: true);
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    super.dispose();
  }
}
