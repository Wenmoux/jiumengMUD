// [INPUT]: 账号别名 JSON、手输指令和当前运行器变量。
// [OUTPUT]: 保留脚本包归属的别名及有界的一次性参数展开。
// [POS]: 自动化的手输匹配入口；命令由共享运行器提交。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import 'automation_models.dart';

const maxAutomationAliases = 50;
const maxAutomationAliasBytes = 256 * 1024;

class AutomationAlias {
  AutomationAlias({
    String? id,
    required this.name,
    required this.pattern,
    required Iterable<String> commands,
    this.match = AutomationMatch.exact,
    this.enabled = true,
    this.scriptScope = '',
    this.scriptTitle = '',
    String group = '',
  }) : id = id ?? newAutomationId(),
       group = group.trim(),
       commands = List.unmodifiable(commands) {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(this.id) ||
        (scriptScope.isNotEmpty &&
            !RegExp(r'^[a-f0-9]{16}$').hasMatch(scriptScope)) ||
        scriptTitle.length > 80 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(scriptTitle) ||
        name.trim().isEmpty ||
        name.length > 60 ||
        group.length > 60 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch('$name$group') ||
        pattern.trim().isEmpty ||
        pattern.length > 512 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(pattern) ||
        !const {AutomationMatch.exact, AutomationMatch.regex}.contains(match) ||
        this.commands.isEmpty ||
        this.commands.length > 80 ||
        this.commands.any((command) => !_validAliasCommand(command)) ||
        this.commands.join(';').length > 8192) {
      throw const FormatException('别名的编号、名称、匹配或指令无效');
    }
    if (match == AutomationMatch.regex) {
      compileMessageRegex(pattern);
    }
  }

  final String id, name, pattern, group, scriptScope, scriptTitle;
  final List<String> commands;
  final AutomationMatch match;
  final bool enabled;

  AutomationAlias edited({
    String? name,
    String? pattern,
    Iterable<String>? commands,
    AutomationMatch? match,
    bool? enabled,
    String? group,
    String? scriptTitle,
  }) => AutomationAlias(
    id: id,
    name: name ?? this.name,
    pattern: pattern ?? this.pattern,
    commands: commands ?? this.commands,
    match: match ?? this.match,
    enabled: enabled ?? this.enabled,
    group: group ?? this.group,
    scriptScope: scriptScope,
    scriptTitle: scriptTitle ?? this.scriptTitle,
  );

  Future<List<String?>?> matchInput(String input) async {
    if (!enabled) return null;
    if (match == AutomationMatch.exact)
      return input == pattern ? [input] : null;
    return matchMessageRegex(pattern, input);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'pattern': pattern,
    'match': match.wire,
    'commands': commands,
    'enabled': enabled,
    if (group.isNotEmpty) 'group': group,
    if (scriptScope.isNotEmpty) 'scriptScope': scriptScope,
    if (scriptTitle.isNotEmpty) 'scriptTitle': scriptTitle,
  };
}

bool _validAliasCommand(String command) =>
    validAutomationCommand(command) &&
    !command.contains(';') &&
    !command.trimLeft().startsWith('_') &&
    !command.trimLeft().startsWith('#');

String encodeAutomationAliases(Iterable<AutomationAlias> aliases) {
  final entries = aliases.toList();
  if (entries.length > maxAutomationAliases ||
      entries.map((alias) => alias.id).toSet().length != entries.length) {
    throw const FormatException('每个账号最多 50 个别名，编号须唯一');
  }
  final source = const JsonEncoder.withIndent('  ').convert({
    'format': 'jiumeng-aliases',
    'version': 1,
    'aliases': entries.map((alias) => alias.toJson()).toList(),
  });
  if (utf8.encode(source).length > maxAutomationAliasBytes) {
    throw const FormatException('别名文件超过 256 KiB');
  }
  return source;
}

List<AutomationAlias> decodeAutomationAliases(String source) {
  if (utf8.encode(source).length > maxAutomationAliasBytes) {
    throw const FormatException('别名文件超过 256 KiB');
  }
  final root = jsonDecode(source.replaceFirst(RegExp('^\uFEFF'), '').trim());
  if (root is! Map<String, dynamic> ||
      root.keys.any(
        (key) => !const {'format', 'version', 'aliases'}.contains(key),
      ) ||
      root['format'] != 'jiumeng-aliases' ||
      root['version'] != 1 ||
      root['aliases'] is! List ||
      (root['aliases'] as List).length > maxAutomationAliases) {
    throw const FormatException('请选择 jiumeng-aliases v1 别名 JSON');
  }
  final aliases = <AutomationAlias>[];
  final ids = <String>{};
  for (final entry in root['aliases'] as List) {
    if (entry is! Map<String, dynamic> ||
        entry.keys.any(
          (key) => !const {
            'id',
            'name',
            'pattern',
            'match',
            'commands',
            'enabled',
            'group',
            'scriptScope',
            'scriptTitle',
          }.contains(key),
        ) ||
        entry['id'] != null && entry['id'] is! String ||
        entry['scriptScope'] != null && entry['scriptScope'] is! String ||
        entry['scriptTitle'] != null && entry['scriptTitle'] is! String ||
        entry['name'] is! String ||
        entry['pattern'] is! String ||
        entry['commands'] is! List ||
        !(entry['commands'] as List).every((command) => command is String) ||
        entry['enabled'] != null && entry['enabled'] is! bool ||
        entry['group'] != null && entry['group'] is! String) {
      throw const FormatException('别名字段或指令数组格式无效');
    }
    final match = entry['match'] == null
        ? AutomationMatch.exact
        : AutomationMatch.values
              .where((option) => option.wire == entry['match'])
              .firstOrNull;
    if (match == null) throw const FormatException('别名匹配须为 Exact 或 Regex');
    final alias = AutomationAlias(
      id: entry['id'] as String?,
      name: entry['name'] as String,
      pattern: entry['pattern'] as String,
      commands: (entry['commands'] as List).cast<String>(),
      match: match,
      enabled: entry['enabled'] as bool? ?? false,
      group: entry['group'] as String? ?? '',
      scriptScope: entry['scriptScope'] as String? ?? '',
      scriptTitle: entry['scriptTitle'] as String? ?? '',
    );
    if (!ids.add(alias.id)) throw const FormatException('别名编号重复');
    aliases.add(alias);
  }
  return List.unmodifiable(aliases);
}

Future<List<String>?> expandAutomationAliases(
  Iterable<AutomationAlias> aliases,
  String input, {
  Map<String, String> variables = const {},
}) async {
  if (input.length > 8192 || RegExp(r'[\x00-\x1f\x7f;]').hasMatch(input)) {
    throw const FormatException('别名输入须为 8192 字以内的单条指令');
  }
  for (final alias in aliases) {
    final captures = await alias.matchInput(input.trim());
    if (captures == null) continue;
    final commands = alias.commands
        .map((command) => expandAutomation(command, captures, variables).trim())
        .toList();
    if (commands.any((command) => !_validAliasCommand(command)) ||
        commands.join(';').length > 8192) {
      throw FormatException('别名「${alias.name}」展开后的整批指令无效，尚未发送');
    }
    return List.unmodifiable(commands);
  }
  return null;
}
