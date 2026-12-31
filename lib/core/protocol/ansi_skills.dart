// [INPUT]: 本人的武学回包和 AMP 快照中的主副武器门类。
// [OUTPUT]: 武学卡片、带服务器参数候选的激发目录、备招与绝招代号。
// [POS]: ANSI 武学事实缓存；门类取服务端候选，未激发仍可选择。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_actor.dart';

class AnsiSkills {
  final learned = <String, ({String name, String details})>{};
  final types = <String, String>{};
  final current = <String, ({String name, String level})>{};
  final available = <String, Map<String, String>>{};
  final abilities = <String, List<({String verb, String id, String name})>>{};
  String lastEnableReply = '';
  bool probing = false;
  List<String> weaponTypes = const [];
  static final _sgr = RegExp(r'\x1b\[[0-9;]*m');
  static final _availableHeader = RegExp(r'^以下是可以使用特殊技能的种类(?:和你会的特殊技能)?[：:]$');
  static String plain(String s) => s.replaceAll(_sgr, '').trim();
  static bool isCurrentReply(String source) => source
      .split('\n')
      .map(plain)
      .any(const {'以下是你目前使用中的特殊技能。', '你现在没有使用任何特殊技能。'}.contains);

  void clear() {
    learned.clear();
    types.clear();
    current.clear();
    available.clear();
    abilities.clear();
    lastEnableReply = '';
    weaponTypes = const [];
  }

  void observe(String order, String source) {
    final rows = source.split('\n').map(plain).toList();
    if (order == 'skills') {
      final found = [
        for (final line in AnsiActor.skillLines(source)) ?AnsiActor.skill(line),
      ];
      if (found.isNotEmpty) {
        learned.clear();
        for (final row in found) {
          learned[row.id] = (name: row.name, details: row.details);
        }
      } else if (rows.any(
        (s) => RegExp(r'^你(?:目前|现在).*没有.*(?:技能|武功)').hasMatch(s),
      )) {
        clear();
      }
    } else if (order == 'enable' && isCurrentReply(source)) {
      current.clear();
      for (final line in rows) {
        final m = RegExp(
          r'^([^():：]+?)\s*\(([A-Za-z][A-Za-z0-9_-]{0,63})\)\s*[：:]\s*(.+?)\s+有效等级[：:]\s*(\d+)$',
        ).firstMatch(line);
        if (m == null) continue;
        types[m[2]!] = m[1]!.trim();
        current[m[2]!] = (name: m[3]!.trim(), level: m[4]!);
      }
    } else if (order == 'enable ?') {
      available.clear();
      final start = rows.indexWhere(_availableHeader.hasMatch);
      if (start < 0) return;
      String? type;
      for (final line in rows.skip(start + 1)) {
        final head = RegExp(
          r'^([^():：]+?)\s*\(([A-Za-z][A-Za-z0-9_-]{0,63})\)(.*)$',
        ).firstMatch(line);
        if (head != null) {
          type = head[2]!;
          if (available.containsKey(type)) {
            available.clear();
            return;
          }
          types[type] = head[1]!.trim();
          available[type] = {};
        }
        final rest = head?[3] ?? line;
        if (type == null || rest.isEmpty) continue;
        final skill = RegExp(
          r'^\s*[：:]\s*([^():：]+?)\s*\(([A-Za-z][A-Za-z0-9_-]{0,63})\)\s*$',
        ).firstMatch(rest);
        if (skill != null) {
          if (available[type]!.containsKey(skill[2])) {
            available.clear();
            return;
          }
          available[type]![skill[2]!] = skill[1]!.trim();
        } else if (rest.trim().isNotEmpty) {
          type = null;
        }
      }
    } else if (order.startsWith('chskill ')) {
      final id = AnsiActor.targetOf(order, {'chskill'});
      if (id == null || !AnsiActor.validSkill(id)) return;
      final start = rows.indexWhere((s) => RegExp(r'^┌【.+功能表】').hasMatch(s));
      final end = rows.indexWhere((s) => RegExp(r'^└[─━-]+').hasMatch(s));
      if (start < 0 || end <= start) return;
      final found = <({String verb, String id, String name})>[];
      List<String> verbs = [];
      for (final row in rows.sublist(start + 1, end)) {
        final section = RegExp(
          r'^│?\s*[^│()：:]{1,16}方面\(\s*((?:perform|cast|conjure|exert)(?:\s*/\s*(?:perform|cast|conjure|exert))*)\s*\+\s*\)\s*[：:]?\s*│?$',
        ).firstMatch(row);
        if (section != null) {
          verbs = section[1]!.split(RegExp(r'\s*/\s*'));
          continue;
        }
        if (RegExp(r'^[├┤]|特殊技能[：:]').hasMatch(row)) {
          verbs = [];
          continue;
        }
        if (verbs.isEmpty) continue;
        final content = row.replaceAll(RegExp(r'^[│\s]+|[│\s]+$'), '');
        final named = RegExp(r'([^│()（）]+?)\(([A-Za-z][A-Za-z0-9_-]{0,63})\)')
            .allMatches(content)
            .toList();
        final remaining = content
            .replaceAll(
              RegExp(r'[^│()（）]+?\([A-Za-z][A-Za-z0-9_-]{0,63}\)'),
              '',
            )
            .replaceAll(RegExp(r'[│\s]'), '');
        if (named.isNotEmpty && remaining.isEmpty) {
          for (final m in named) {
            final label = m[1]!.trim();
            if (RegExp(r'[;$#<>\x00-\x1f]').hasMatch(label)) continue;
            for (final verb in verbs) {
              found.add((verb: verb, id: m[2]!, name: label));
            }
          }
        } else {
          final tokens = content.split(RegExp(r'\s+'));
          if (tokens.every(AnsiActor.validSkill)) {
            for (final token in tokens) {
              for (final verb in verbs) {
                found.add((verb: verb, id: token, name: token));
              }
            }
          }
        }
      }
      abilities[id] = found;
    }
  }

  String? currentId(String type) {
    final name = current[type]?.name;
    if (name == null) return null;
    final candidates = <String>{
      for (final entry in learned.entries)
        if (entry.value.name == name) entry.key,
      for (final entry in (available[type] ?? {}).entries)
        if (entry.value == name) entry.key,
    };
    return candidates.length == 1 ? candidates.single : null;
  }

  List<({String label, String command})> get autoMoves {
    final moves = <({String label, String command})>[];
    final categories = weaponTypes.isEmpty
        ? current.keys
        : {...weaponTypes, 'dodge', 'iron-cloth', 'parry'};
    for (final type in categories) {
      final id = currentId(type);
      if (id == null) continue;
      final perform = abilities[id]
          ?.where((a) => a.verb == 'perform')
          .firstOrNull;
      if (perform == null) continue;
      moves.add((
        label: '${types[type] ?? type} · ${perform.name}',
        command: 'perform $type.${perform.id}',
      ));
    }
    return moves.take(5).toList();
  }

  List<GameEvent>? enableEvents(String order, String source) {
    if (order == 'enable ?') {
      if (available.isEmpty ||
          !source.split('\n').map(plain).any(_availableHeader.hasMatch)) {
        return null;
      }
    } else if (order != 'enable' || !isCurrentReply(source)) {
      return null;
    }
    final entries = <CatalogEntry>[];
    final actions = <GameAction>[];
    for (final type
        in order == 'enable ?'
            ? available.keys
            : {...available.keys, ...current.keys}) {
      final active = current[type];
      final candidates = <GameAction>[];
      final choices = <CatalogEntry>[];
      for (final skill
          in (available[type] ?? const <String, String>{}).entries) {
        final level = AnsiActor.presentation(
          skill.value,
          learned[skill.key]?.details ?? '',
        ).level;
        final label =
            '${types[type] ?? type}：${skill.value}${level.isEmpty ? '' : ' [$level级]'}';
        choices.add(CatalogEntry(id: skill.key, name: skill.value));
        candidates.add(
          GameAction(
            key: '$type-${skill.key}',
            label: label,
            command: '',
            operation: CatalogOperation(
              label: label,
              commandTemplate: 'enable $type ${skill.key}',
            ),
          ),
        );
      }
      entries.add(
        CatalogEntry(
          name: types[type] ?? type,
          id: type,
          type: '激发门类',
          status: active?.name ?? '未激发',
          level: int.tryParse(active?.level ?? ''),
          operations: [
            if (choices.isNotEmpty)
              CatalogOperation(
                label: '激发',
                commandTemplate: 'enable $type {skill}',
                parameters: [
                  CatalogParameter(
                    name: 'skill',
                    source: CatalogSource.server,
                    kind: CatalogValue.identifier,
                    choices: choices,
                  ),
                ],
              ),
          ],
        ),
      );
      actions.add(
        GameAction(
          key: type,
          label: '${types[type] ?? type}：${active?.name ?? '未激发'}',
          subtitle: active == null ? '点击选择激发技能' : '有效等级：${active.level}',
          command: '',
          menu: candidates,
          operation: candidates.isEmpty && order == 'enable'
              ? CatalogOperation(
                  label: '读取激发候选',
                  commandTemplate: 'enable ?',
                  opensCatalog: true,
                )
              : null,
        ),
      );
    }
    final navigation = [
      GameAction(
        key: 'all',
        label: '返回全部',
        command: 'enable ?',
        operation: CatalogOperation(
          label: '返回全部',
          commandTemplate: 'enable ?',
          opensCatalog: true,
        ),
      ),
      GameAction(
        key: 'skills',
        label: '返回技能列表',
        command: 'skills',
        operation: CatalogOperation(
          label: '返回技能列表',
          commandTemplate: 'skills',
          opensCatalog: true,
        ),
      ),
    ];
    return [
      GameEvent(
        EventKind.panel,
        '当前激发\n${lastEnableReply.isEmpty ? '' : '$lastEnableReply\n'}'
        '${current.isEmpty ? '你现在没有使用任何特殊技能。点击门类选择激发。' : '你的武功分配如下，点击门类选择激发。'}',
        panelPart: PanelPart.body,
        catalog: CatalogSnapshot(
          title: '当前激发',
          raw: source,
          entries: entries,
          operations: [for (final a in navigation) a.operation!],
        ),
      ),
      GameEvent(
        EventKind.panel,
        '',
        actions: actions,
        columns: 4,
        panelPart: PanelPart.primaryActions,
      ),
      GameEvent(
        EventKind.panel,
        '',
        actions: navigation,
        columns: 2,
        panelPart: PanelPart.secondaryActions,
      ),
    ];
  }
}
