// [INPUT]: 399r 地图、武器及默认木箱规则，逐帧读取方向和瞄准输入。
// [OUTPUT]: 固定60Hz的本地战斗、实际击杀与通关结果。
// [POS]: 纯Dart小游戏规则，不联网、不发奖励，不向机器人暴露通关接口。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:math';

import 'shooter_rules.dart';

final _rules = jsonDecode(shooterRulesJson) as Map<String, dynamic>;
const shooterCooldown = Duration(minutes: 30);
const shooterFrame = Duration(microseconds: 16667);

class ShooterWeapon {
  ShooterWeapon(Map<String, dynamic> data)
    : name = data['name'] as String,
      damage = (data['dmg'] as num).toDouble(),
      rate = (data['rate'] as num).toDouble(),
      range = (data['range'] as num).toDouble(),
      spread = (data['spread'] as num).toDouble(),
      speed = (data['speed'] as num).toDouble(),
      pellets = (data['pellets'] as num?)?.toInt() ?? 1,
      area = (data['aoe'] as num?)?.toDouble() ?? 0,
      slow = (data['slow'] as num?)?.toDouble() ?? 0,
      stun = (data['stun'] as num?)?.toDouble() ?? 0;
  final String name;
  final double damage, rate, range, spread, speed, area, slow, stun;
  final int pellets;
  double get power => damage * pellets * 1000 / rate;
}

final shooterWeapons = List<ShooterWeapon>.unmodifiable(
  (_rules['weapons'] as List).map(
    (e) => ShooterWeapon(Map<String, dynamic>.from(e as Map)),
  ),
);

class ShooterActor {
  ShooterActor(
    this.x,
    this.y,
    this.health,
    this.speed,
    this.weapon, {
    this.boss = false,
  });
  double x, y, health, speed, angle = 0, lastShot = 0, vx = 0, vy = 0;
  ShooterWeapon weapon;
  final bool boss;
  int slow = 0, stun = 0, invulnerable = 0, dodgeCooldown = 0;
  ShooterActor? retaliation;
  double retaliateUntil = 0;
}

class ShooterShot {
  double x = 0, y = 0, angle = 0, speed = 0, life = 0, damage = 0, area = 0;
  bool enemy = false, slow = false, stun = false;
}

class ShooterWall {
  ShooterWall(
    this.x,
    this.y,
    this.width,
    this.height,
    this.health,
    this.explosive,
  );
  final double x, y, width, height;
  double health;
  final bool explosive;
  bool contains(double px, double py) =>
      px > x && px < x + width && py > y && py < y + height;
}

typedef ShooterPickup = ({double x, double y, ShooterWeapon weapon});
typedef ShooterRoom = ({double x, double y, double width, double height});

class ShooterInput {
  const ShooterInput({
    this.x = 0,
    this.y = 0,
    this.aimX,
    this.aimY,
    this.fire = false,
    this.dodge = false,
  });
  final double x, y;
  final double? aimX, aimY;
  final bool fire, dodge;
}

class ShooterArena {
  ShooterArena({Random? random}) : random = random ?? Random() {
    final maps = _rules['maps'] as List;
    final map = maps[this.random.nextInt(maps.length)] as Map;
    mapName = map['name'] as String;
    _obstacleTypes = (map['obs'] as String).split(',');
    width = 400 + this.random.nextInt(200).toDouble();
    height = 400 + this.random.nextInt(200).toDouble();
    _generateMap();
    final corner = this.random.nextInt(4);
    final x = corner == 0 || corner == 2 ? 30.0 : width - 30;
    final y = corner < 2 ? 30.0 : height - 30;
    player = ShooterActor(
      x,
      y,
      (_rules['playerHealth'] as num).toDouble(),
      (_rules['playerSpeed'] as num).toDouble(),
      shooterWeapons.first,
    );
    final exit = atan2(height / 2 - y, width / 2 - x);
    for (var i = 0; i < 8; i++) {
      final angle = exit + pi * .4 + i / 7 * pi * 1.2;
      _wall(
        (x + cos(angle) * 28).clamp(8, width - 30),
        (y + sin(angle) * 28).clamp(8, height - 30),
        centered: true,
      );
    }
    _nextWave();
  }

  final Random random;
  late final double width, height;
  late final String mapName;
  late final List<String> _obstacleTypes;
  late final ShooterActor player;
  final enemies = <ShooterActor>[];
  final walls = <ShooterWall>[];
  final pickups = <ShooterPickup>[];
  final shots = <ShooterShot>[];
  final _pool = List.generate(512, (_) => ShooterShot());
  final _rooms = <ShooterRoom>[];
  int _wave = 0, _kills = 0, _bossKills = 0, _frames = 0;
  double _nextWaveAt = double.infinity;
  bool _finished = false, _won = false;
  int get wave => _wave;
  int get kills => _kills;
  int get bossKills => _bossKills;
  int get maxWave => _rules['maxWave'] as int;
  int get expectedKills => maxWave * (_rules['enemiesPerWave'] as int);
  bool get finished => _finished;
  bool get won => _finished && _won;
  double get elapsedMs => _frames * 1000 / 60;
  int get reward => won
      ? (5000000 + 5000000 * min(1, .5 + kills / (maxWave * 25) * .5)).round()
      : 0;

  void _generateMap() {
    final count = 3 + random.nextInt(4);
    for (var i = 0; i < count; i++) {
      final room = (
        x: 40 + random.nextDouble() * (width - 120),
        y: 40 + random.nextDouble() * (height - 120),
        width: 60 + random.nextDouble() * 80,
        height: 60 + random.nextDouble() * 80,
      );
      _rooms.add(room);
      final obstacles = 2 + random.nextInt(4);
      for (var j = 0; j < obstacles; j++) {
        _wall(
          room.x + random.nextDouble() * room.width,
          room.y + random.nextDouble() * room.height,
        );
      }
    }
    for (var i = 0; i < 15; i++) {
      _wall(
        20 + random.nextDouble() * (width - 40),
        20 + random.nextDouble() * (height - 40),
      );
    }
  }

  void _wall(double x, double y, {bool centered = false}) {
    final type = _obstacleTypes[random.nextInt(_obstacleTypes.length)];
    final obstacles = _rules['obstacles'] as Map;
    final data = (obstacles[type] ?? obstacles['crate']) as Map;
    if (centered) {
      x -= (data['w'] as num) / 2;
      y -= (data['h'] as num) / 2;
    }
    walls.add(
      ShooterWall(
        x,
        y,
        (data['w'] as num).toDouble(),
        (data['h'] as num).toDouble(),
        (data['hp'] as num).toDouble(),
        data['explode'] == true,
      ),
    );
  }

  void _nextWave() {
    _wave++;
    _nextWaveAt = double.infinity;
    for (var i = 0; i < (_rules['enemiesPerWave'] as int); i++) {
      final room = _rooms[random.nextInt(_rooms.length)];
      var x = room.x + random.nextDouble() * room.width;
      var y = room.y + random.nextDouble() * room.height;
      final dx = x - player.x, dy = y - player.y;
      if (sqrt(dx * dx + dy * dy) < 80) {
        x = (player.x + (dx > 0 ? 100 : -100) + random.nextDouble() * 60).clamp(
          10,
          width - 10,
        );
        y = (player.y + (dy > 0 ? 100 : -100) + random.nextDouble() * 60).clamp(
          10,
          height - 10,
        );
      }
      final boss = i == 0;
      var index = boss ? 10 + random.nextInt(15) : 1 + random.nextInt(8);
      if (boss && random.nextDouble() < .3) index = 12;
      enemies.add(
        ShooterActor(
          x,
          y,
          boss ? 150 + wave * 20.0 : 40 + wave * 5.0,
          boss ? 2 + wave * .1 : .8 + random.nextDouble() * .6,
          shooterWeapons[min(index, shooterWeapons.length - 1)],
          boss: boss,
        ),
      );
    }
  }

  // 固定步进保持原版按帧计量，不因任务窗口收起而加速或跳帧结算。
  void step(ShooterInput input) {
    if (_finished) return;
    _frames++;
    if (elapsedMs >= _nextWaveAt) _nextWave();
    final p = player;
    if (p.dodgeCooldown > 0) p.dodgeCooldown--;
    if (p.invulnerable > 0) p.invulnerable--;
    final dx = input.x.clamp(-1.0, 1.0), dy = input.y.clamp(-1.0, 1.0);
    p.x = (p.x + dx * p.speed).clamp(8, width - 8);
    p.y = (p.y + dy * p.speed).clamp(8, height - 8);
    if (dx != 0 || dy != 0) p.angle = atan2(dy, dx);
    if (input.dodge && p.dodgeCooldown == 0) {
      p.invulnerable = 30;
      p.dodgeCooldown = 60;
      p.x = (p.x + (dx != 0 ? dx : cos(p.angle)) * 6).clamp(8, width - 8);
      p.y = (p.y + (dy != 0 ? dy : sin(p.angle)) * 6).clamp(8, height - 8);
    }
    if (input.aimX != null && input.aimY != null) {
      p.angle = atan2(input.aimY! - p.y, input.aimX! - p.x);
    }
    final retaliation = p.retaliation;
    if (retaliation != null &&
        retaliation.health > 0 &&
        elapsedMs < p.retaliateUntil) {
      p.angle = atan2(retaliation.y - p.y, retaliation.x - p.x);
    } else {
      p.retaliation = null;
    }
    if (input.fire || p.retaliation != null) _fire(p, enemy: false);
    for (var i = 0; i < enemies.length; i++) {
      final e = enemies[i];
      e.vx = e.vy = 0;
      if (e.stun > 0) {
        e.stun--;
        continue;
      }
      final speed = e.slow > 0 ? e.speed * .5 : e.speed;
      if (e.slow > 0) e.slow--;
      final ex = p.x - e.x, ey = p.y - e.y;
      final distance = max(.001, sqrt(ex * ex + ey * ey));
      e.angle = atan2(ey, ex);
      if (distance > e.weapon.range * .7) {
        e.vx = ex / distance * speed;
        e.vy = ey / distance * speed;
      } else if (distance < e.weapon.range * .3) {
        e.vx = -ex / distance * speed * .5;
        e.vy = -ey / distance * speed * .5;
      } else {
        final side = sin(elapsedMs * .003 + i) > 0 ? 1 : -1;
        e.vx = -ey / distance * speed * .5 * side;
        e.vy = ex / distance * speed * .5 * side;
      }
      e.x = (e.x + e.vx).clamp(8, width - 8);
      e.y = (e.y + e.vy).clamp(8, height - 8);
      if (distance < e.weapon.range) {
        _fire(
          e,
          enemy: true,
          angle: e.angle + (random.nextDouble() - .5) * e.weapon.spread,
        );
      }
    }
    _advanceShots();
    for (var i = pickups.length - 1; i >= 0; i--) {
      final item = pickups[i];
      if ((p.x - item.x).abs() < 15 && (p.y - item.y).abs() < 15) {
        p.weapon = item.weapon;
        pickups.removeAt(i);
      }
    }
    if (p.health <= 0) {
      _finished = true;
      return;
    }
    if (enemies.isEmpty && _nextWaveAt.isInfinite) {
      if (wave == maxWave && kills == expectedKills) {
        _finished = _won = true;
      } else {
        _nextWaveAt = elapsedMs + 1500;
      }
    }
  }

  void _fire(ShooterActor actor, {required bool enemy, double? angle}) {
    final weapon = actor.weapon;
    if (elapsedMs - actor.lastShot < weapon.rate) return;
    actor.lastShot = elapsedMs;
    for (var i = 0; i < weapon.pellets; i++) {
      // 有界池只抑制过量在途弹丸，不修改命中和结算数值。
      if (_pool.isEmpty) break;
      final shot = _pool.removeLast()
        ..x = actor.x
        ..y = actor.y
        ..angle =
            (angle ?? actor.angle) + (random.nextDouble() - .5) * weapon.spread
        ..speed = weapon.speed
        ..life = weapon.range / weapon.speed
        ..damage = weapon.damage
        ..enemy = enemy
        ..area = weapon.area
        ..slow = weapon.slow != 0
        ..stun = weapon.stun != 0;
      shots.add(shot);
    }
  }

  void _releaseShot(int index) => _pool.add(shots.removeAt(index));

  void _advanceShots() {
    for (var i = shots.length - 1; i >= 0; i--) {
      final b = shots[i];
      b.x += cos(b.angle) * b.speed;
      b.y += sin(b.angle) * b.speed;
      b.life--;
      if (b.life <= 0 || b.x < 0 || b.x > width || b.y < 0 || b.y > height) {
        _releaseShot(i);
        continue;
      }
      final wall = walls.where((w) => w.contains(b.x, b.y)).firstOrNull;
      if (wall != null) {
        wall.health -= b.damage;
        if (wall.health <= 0) {
          walls.remove(wall);
          if (wall.explosive) {
            _explode(wall.x + wall.width / 2, wall.y + wall.height / 2, 40, 50);
          }
        }
        _releaseShot(i);
        continue;
      }
      if (b.enemy) {
        if ((b.x - player.x).abs() < 10 && (b.y - player.y).abs() < 10) {
          if (player.invulnerable == 0) {
            player.health -= b.damage;
            ShooterActor? owner;
            var distance = 3600.0;
            for (final e in enemies) {
              final d = pow(e.x - b.x, 2) + pow(e.y - b.y, 2);
              if (d < distance) {
                distance = d.toDouble();
                owner = e;
              }
            }
            player.retaliation = owner;
            player.retaliateUntil = elapsedMs + 3000;
            if (b.area > 0) _explode(b.x, b.y, b.area, b.damage);
          }
          _releaseShot(i);
        }
      } else {
        final target = enemies
            .where((e) => (e.x - b.x).abs() < 10 && (e.y - b.y).abs() < 10)
            .firstOrNull;
        if (target == null) continue;
        target.health -= b.damage;
        if (b.slow) target.slow = 60;
        if (b.stun) target.stun = 30;
        if (target.health <= 0) _removeEnemy(target, drop: true);
        if (b.area > 0) _explode(b.x, b.y, b.area, b.damage);
        _releaseShot(i);
      }
    }
  }

  void _removeEnemy(ShooterActor actor, {bool drop = false}) {
    if (!enemies.remove(actor)) return;
    _kills++;
    if (actor.boss) _bossKills++;
    if (drop && random.nextDouble() < .3) {
      pickups.add((
        x: actor.x,
        y: actor.y,
        weapon: shooterWeapons[1 + random.nextInt(shooterWeapons.length - 1)],
      ));
    }
  }

  void _explode(double x, double y, double radius, double damage) {
    for (var i = enemies.length - 1; i >= 0; i--) {
      final e = enemies[i];
      if (sqrt(pow(e.x - x, 2) + pow(e.y - y, 2)) >= radius) continue;
      e.health -= damage;
      if (e.health <= 0) _removeEnemy(e);
    }
    if (player.invulnerable == 0 &&
        sqrt(pow(player.x - x, 2) + pow(player.y - y, 2)) < radius) {
      player.health -= damage * .5;
    }
  }
}
