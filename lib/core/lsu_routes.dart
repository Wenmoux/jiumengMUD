// [INPUT]: 同模块的目的地捕获、查表字段、判路别名与派送条件。
// [OUTPUT]: 押镖目的地到方向序列、运镖收件人到完整派送序列的映射。
// [POS]: 导入阶段提取线路；方向词来自通用场景，重复次数由宏解析器校验。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'ansi_command_macro.dart';
import 'lsu_archive.dart';
import 'script_directions.dart';
import 'protocol/ansi_room.dart';

const _field = r'[\w\u3400-\u9fff][\w.\u3400-\u9fff]{0,95}';
const _destination = r'([\u3400-\u9fff]{1,24})';
final _place = RegExp(
  '#var\\s+($_field)\\.$_destination'
  r'\s+([^;{}]{1,2048});',
  caseSensitive: false,
);
final _condition = RegExp(
  r'#if\s+%pos\(\s*@'
  '($_field)'
  r'\s*,\s*'
  '$_destination'
  r'\s*\)\s*=\s*1\s*\{\s*#var\s+'
  '($_field)'
  r'\s+([^;{}]{1,2048});\s*\};?',
  caseSensitive: false,
);
final _lookup = RegExp(
  '^(?:#var\\s+$_field\\s+|$_field\\s*=\\s*)'
  r'%var\(\s*%concat\(\s*'
  '($_field)'
  r'\.\s*,\s*%[1-9]\s*\)\s*\)$',
);
final _assignment = RegExp(
  '^(?:#(?:var|set|unvar)\\s+($_field)\\s*|($_field)\\s*=\\s*)'
  r'(.*)$',
);
final _capture = RegExp(r'^%[1-9]$');
final _aliasCall = RegExp(
  '^$_field'
  r';?$',
);
final _notes = RegExp(r'//[^\r\n]*|/\*.*?\*/', dotAll: true);
final _oldTarget = RegExp(
  r'^\^\?{0,6}林震南说道[：:]%x([\u3400-\u9fff「」\] ]{1,80})的手里[。.]?$',
);
final _name = RegExp(r'^[\u3400-\u9fff]{1,24}$');
final _targets = RegExp(
  r'^\^(?:\[　\| \]\*)?林震南说道[：:]\.\*\(([\u3400-\u9fff|]{1,1024})\)的手里[。.]?\$?$',
);
final _switch = RegExp(
  r'^(?:check\.idle 30 job\.starta;\s*)?(?:yunbiao\.npc\s*=\s*%1;\s*)?#casedo\s+%1\s*',
);
final _branch = RegExp(
  r'\{\s*"([\u3400-\u9fff]{1,24})"\s*:\s*((?:[^{}]|\{[^{}]*\})*)\}\s*',
);
final _wrapper = RegExp(r'^walk\s*\{([^{}]*)\}\s*;?$', dotAll: true);
final _fly = RegExp(r'^fly [a-z]{1,12}$');
final _give = RegExp(
  r'^give biao(?: yin)? to [a-z][a-z0-9_-]{0,31}(?: [a-z][a-z0-9_-]{0,31}){0,3}$',
);

class _Routes {
  final valid = <String, List<String>>{};
  final _seen = <String>{};

  void add(String target, List<String>? route) {
    if (!_seen.add(target)) {
      valid.remove(target);
    } else if (route != null) {
      valid[target] = List.unmodifiable(route);
    }
    if (_seen.length > 128) throw const FormatException('路线目标超过 128 项');
  }
}

Map<String, List<String>> lsuCartRoutes(List<LsuRecord> records) {
  final lookups = <(String, String)>{};
  final calls = <(String, String, String)>{};
  final selectors = <(String, String), String>{};
  for (final alias in records.where((r) => r.kind == 'Aliases')) {
    final fields = alias.fields;
    final text = (fields['Value'] ?? '').trim();
    if (text.length > 12000) continue;
    final first = _condition.matchAsPrefix(text);
    if (first != null) {
      selectors[(
        alias.package.toLowerCase(),
        (fields['Key'] ?? '').trim().toLowerCase(),
      )] = first[1]!
          .toLowerCase();
    }
  }
  var hasTriggers = false;
  for (final record in records.where((r) => r.kind == 'Triggers')) {
    hasTriggers = true;
    final module = record.package.toLowerCase();
    final source = (record.fields['CMD'] ?? '')
        .replaceAll(_notes, '')
        .toLowerCase();
    final captured = <String>{};
    for (final raw in source.split(RegExp(r'[;\r\n]+'))) {
      final line = raw.trim();
      if (_assignment.firstMatch(line) case final write?) {
        final name = write[1] ?? write[2]!;
        if (_capture.hasMatch(write[3]!) && !line.startsWith('#unvar ')) {
          captured.add(name);
        } else {
          captured.remove(name);
        }
        if (_lookup.firstMatch(line) case final match?) {
          lookups.add((module, match[1]!));
        }
      } else if (selectors[(module, line)] case final name?) {
        if (captured.contains(name)) {
          calls.add((module, name, line));
        }
      }
    }
  }
  Map<String, List<String>>? selected;
  for (final record in records.where((r) => r.kind == 'Aliases')) {
    final fields = record.fields;
    final text = (fields['Value'] ?? '').trim();
    if (text.isEmpty || text.length > 12000) continue;
    final legacy = _condition.matchAsPrefix(text) != null;
    final row = legacy ? _condition : _place;
    final first = row.matchAsPrefix(text);
    if (first == null) continue;
    final module = record.package.toLowerCase();
    final name = first[1]!.toLowerCase();
    final key = (fields['Key'] ?? '').trim().toLowerCase();
    if (hasTriggers &&
        !(legacy
            ? calls.contains((module, name, key))
            : lookups.contains((module, name)))) {
      continue;
    }
    if (selected != null) return const {};
    selected = _directions(text, row, legacy, first);
  }
  return selected ?? const {};
}

Map<String, List<String>> _directions(
  String text,
  RegExp row,
  bool legacy,
  Match first,
) {
  final routes = _Routes();
  var offset = 0;
  for (final match in row.allMatches(text)) {
    if (text.substring(offset, match.start).trim().isNotEmpty) return const {};
    if (first[1] != match[1] || legacy && first[3] != match[3]) return const {};
    offset = match.end;
    final target = match[2]!;
    final route = match[legacy ? 4 : 3]!
        .split('|')
        .map((part) => part.trim())
        .toList();
    final valid =
        route.length <= 80 &&
        route.every(
          (part) =>
              ansiDirectionLabels.containsKey(part) &&
              part != 'enter' &&
              part != 'out',
        );
    routes.add(target, valid ? route : null);
  }
  final rest = text.substring(offset).trim();
  if (rest.isNotEmpty && !(legacy && _aliasCall.hasMatch(rest)))
    return const {};
  return Map.unmodifiable(routes.valid);
}

List<String>? _delivery(String body) {
  if (body.length > 2048) return null;
  final source = _wrapper.firstMatch(body)?[1] ?? body;
  if (RegExp(r'[{}]').hasMatch(source)) return null;
  final orders = source
      .split(RegExp(r'[;\r\n]+'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (orders.length < 2 ||
      !_fly.hasMatch(orders.first) ||
      !_give.hasMatch(orders.last)) {
    return null;
  }
  final result = [orders.first];
  if (orders.length > 2) {
    try {
      for (final token in expandAnsiCommandMacro(
        orders.sublist(1, orders.length - 1).join(';'),
      )) {
        final direction = scriptDirections[token] ?? token;
        if (!ansiDirectionLabels.containsKey(direction)) return null;
        result.add(direction);
      }
    } on FormatException {
      return null;
    }
  }
  return [...result, orders.last];
}

Map<String, List<String>> lsuDeliveryRoutes(List<LsuRecord> records) {
  final routes = _Routes();
  bool? regex;
  for (final record in records) {
    final fields = record.fields;
    if (record.kind != 'Triggers' || fields['Style'] != '运镖') continue;
    final trigger = fields['Trigger'] ?? '';
    if (!trigger.contains('林震南说道') || !trigger.contains('的手里')) continue;
    final body = (fields['CMD'] ?? '').trim();
    if (trigger.length > 1200 || body.length > 12000) return const {};
    final useCases = fields['AsRegEx'] == '1';
    if (regex != null && regex != useCases) return const {};
    regex = useCases;
    if (!useCases) {
      final title = _oldTarget.firstMatch(trigger)?[1];
      if (title == null) continue;
      final name = title.trim().split(RegExp(r'[ 」\]]')).last;
      if (_name.hasMatch(name)) routes.add(name, _delivery(body));
      continue;
    }
    final targets = _targets.firstMatch(trigger)?[1]?.split('|');
    if (targets == null ||
        targets.length > 128 ||
        targets.any((name) => !_name.hasMatch(name))) {
      continue;
    }
    final source = body.replaceAll(RegExp(r'//[^\r\n]*'), '');
    final prefix = _switch.firstMatch(source);
    if (prefix == null) continue;
    var offset = prefix.end;
    while (offset < source.length && source[offset] == '{') {
      final match = _branch.matchAsPrefix(source, offset);
      if (match == null) return const {};
      offset = match.end;
      final name = match[1]!;
      if (targets.contains(name)) routes.add(name, _delivery(match[2]!.trim()));
    }
    final rest = source.substring(offset).trim();
    if (rest.isNotEmpty && rest != ';') return const {};
  }
  return Map.unmodifiable(routes.valid);
}
