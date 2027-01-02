// [INPUT]: ANSI 完整正文、预览已换行文本和预检后的解析器。
// [OUTPUT]: 完整目录、无编号只读条目或已确认的栏目预览。
// [POS]: 规则解析 worker；不读取线路、不发送指令，不推断缺失数据。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:isolate';

import '../ansi_adapter_rules.dart';
import '../catalog.dart';
import '../message_regex.dart';
import 'ansi_catalog.dart';
import 'ansi_grouped_menu.dart';
import 'ansi_items.dart';
import 'ansi_rendition.dart';

const ansiRuleParseBudget = Duration(milliseconds: 250);

class AnsiRuleParseResult {
  const AnsiRuleParseResult({
    required this.raw,
    required this.body,
    this.entries = const [],
    this.fields = const {},
    this.sections = const {},
    this.operations = const [],
    this.readOnly = false,
    this.failure,
    this.explicitEmpty = false,
  });

  final String raw, body;
  final List<Map<String, Object?>> entries;
  final Map<String, String> fields;
  final Map<String, AnsiRuleParseResult> sections;
  final List<CatalogOperation> operations;
  final bool readOnly, explicitEmpty;
  final String? failure;
}

Future<AnsiRuleParseResult> parseAnsiRuleReply(
  AnsiAdapterPackage adapter,
  String parserRef,
  String raw,
) => _parseReply(adapter.parsers, parserRef, raw);

// 预览仅投影页签引用的字段，不解析操作。完整性正则留给最终回包。
Future<Map<String, String>> parseAnsiOverview(
  AnsiAdapterMatch match,
  String raw,
) async {
  final parsers = match.package.parsers;
  final ref = match.rule.spec['parserRef'] as String;
  final root = parsers[ref]!;
  final selected = <String, Map<String, dynamic>>{};
  String? fieldRef(String? name) {
    final spec = parsers[name];
    if (spec == null) return null;
    final key = spec['kind'] == 'fields'
        ? name
        : spec['fieldParserRef'] as String?;
    if (key == null || parsers[key]?['kind'] != 'fields') return null;
    selected[key] = {...parsers[key]!, '_preview': true};
    return key;
  }

  String? entry;
  if (root['kind'] == 'sections') {
    final refs = <String, String>{};
    for (final tab
        in match.rule.spec['presentation']['tabs'] as List? ?? const []) {
      if (tab['kind'] != 'fields') continue;
      final source = tab['source'] as String;
      if (!source.startsWith('sections.')) continue;
      final section = source.substring('sections.'.length);
      final name =
          (root['sectionParserRefs'] as Map?)?[section] ??
          root['itemParserRef'];
      final field = fieldRef(name as String?);
      if (field != null) refs[section] = field;
    }
    if (refs.isEmpty) return const {};
    selected[ref] =
        {...root, 'sectionNames': refs.keys.toList(), 'sectionParserRefs': refs}
          ..remove('requirePattern')
          ..remove('itemParserRef');
    entry = ref;
  } else {
    entry = fieldRef(ref);
    if (entry == null) return const {};
    selected[entry] = {...selected[entry]!}..remove('requirePattern');
  }
  final parsed = await _parseReply(selected, entry, raw);
  if (parsed.readOnly) return const {};
  final facts = <String, String>{};
  final conflicts = <String>{};
  for (final section in [parsed, ...parsed.sections.values]) {
    if (section.readOnly) continue;
    for (final field in section.fields.entries) {
      final previous = facts[field.key];
      if (previous != null && previous != field.value) conflicts.add(field.key);
      facts[field.key] = field.value;
    }
  }
  facts.removeWhere((name, _) => conflicts.contains(name));
  return facts;
}

Future<AnsiRuleParseResult> _parseReply(
  Map<String, Map<String, dynamic>> parsers,
  String parserRef,
  String raw,
) async {
  if (raw.length > 1024 * 1024) {
    return AnsiRuleParseResult(
      raw: raw,
      body: raw,
      readOnly: true,
      failure: '回包超过 1 MiB 字符上限',
    );
  }
  final parser = parsers[parserRef];
  if (parser == null) {
    return AnsiRuleParseResult(
      raw: raw,
      body: raw,
      readOnly: true,
      failure: '解析器引用不存在',
    );
  }
  final port = ReceivePort();
  Isolate? worker;
  try {
    worker = await Isolate.spawn(_parseWorker, (
      port.sendPort,
      raw,
      parserRef,
      parsers,
    ));
    final result = await port.first.timeout(ansiRuleParseBudget);
    if (result is! Map<String, dynamic>) {
      throw const FormatException('规则 worker 返回格式无效');
    }
    return _result(raw, result);
  } on TimeoutException {
    return AnsiRuleParseResult(
      raw: raw,
      body: raw,
      readOnly: true,
      failure: 'ANSI 规则解析超过 250 ms，已回退原文',
    );
  } on FormatException catch (error) {
    return AnsiRuleParseResult(
      raw: raw,
      body: raw,
      readOnly: true,
      failure: error.message,
    );
  } finally {
    port.close();
    worker?.kill(priority: Isolate.immediate);
  }
}

AnsiRuleParseResult _result(String raw, Map<String, dynamic> wire) {
  final sections = <String, AnsiRuleParseResult>{};
  for (final entry
      in (wire['sections'] as Map? ?? const <dynamic, dynamic>{}).entries) {
    sections[entry.key as String] = _result(
      raw,
      Map<String, dynamic>.from(entry.value as Map),
    );
  }
  return AnsiRuleParseResult(
    raw: raw,
    body: wire['body'] as String? ?? raw,
    entries: [
      for (final value in wire['entries'] as List? ?? const [])
        Map<String, Object?>.unmodifiable(
          Map<String, Object?>.from(value as Map),
        ),
    ],
    fields: Map<String, String>.unmodifiable(
      (wire['fields'] as Map? ?? const {}).map(
        (key, value) => MapEntry(key as String, value as String),
      ),
    ),
    sections: Map.unmodifiable(sections),
    operations: List<CatalogOperation>.unmodifiable(
      (wire['operations'] as List? ?? const []).cast<CatalogOperation>(),
    ),
    readOnly: wire['readOnly'] == true,
    explicitEmpty: wire['explicitEmpty'] == true,
    failure: wire['failure'] as String?,
  );
}

void _parseWorker(
  (SendPort, String, String, Map<String, Map<String, dynamic>>) input,
) {
  final (port, raw, ref, parsers) = input;
  try {
    port.send(_parse(raw, ref, parsers, <String>{}));
  } on FormatException catch (error) {
    port.send({'body': raw, 'readOnly': true, 'failure': error.message});
  } catch (error, stack) {
    port.send({
      'body': raw,
      'readOnly': true,
      'failure': '解析规则失败：$error\n$stack',
    });
  }
}

Map<String, dynamic> _parse(
  String raw,
  String ref,
  Map<String, Map<String, dynamic>> parsers,
  Set<String> stack,
) {
  if (!stack.add(ref) || stack.length > 4)
    throw const FormatException('解析器循环或嵌套过深');
  final spec = parsers[ref];
  if (spec == null) throw const FormatException('解析器引用缺失');
  final plain = AnsiRendition.text(raw)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '');
  final fail = spec['failurePattern'];
  if (fail != null && _hasLine(plain, fail as String)) {
    return {'body': raw, 'readOnly': true, 'failure': '命中服务端拒绝或失败文本'};
  }
  final empty = spec['emptyPattern'];
  if (empty != null && _hasLine(plain, empty as String)) {
    final rowLike = spec['rowLikePattern'] as String?;
    if (rowLike == null ||
        !compileMessageRegex(rowLike, multiline: true).hasMatch(plain)) {
      return {'body': raw, 'entries': <Object>[], 'explicitEmpty': true};
    }
    return {'body': raw, 'readOnly': true, 'failure': '空清单声明与目录记录冲突'};
  }
  final required = spec['requirePattern'];
  if (required != null &&
      !compileMessageRegex(
        required as String,
        multiline: true,
      ).hasMatch(plain)) {
    return {'body': raw, 'readOnly': true, 'failure': '回包缺少结构证明'};
  }
  final result = switch (spec['kind']) {
    'raw' => {'body': raw},
    'rows' => _rows(raw, plain, spec),
    'fields' => _fields(raw, plain, spec),
    'facts' => _facts(raw, plain, spec),
    'sections' => _sections(raw, plain, spec, parsers, stack),
    'declaredCommands' => _declared(raw, plain, spec),
    _ => throw const FormatException('未知提取原语'),
  };
  if (spec['fieldParserRef'] != null) {
    final fields = _parse(raw, spec['fieldParserRef'] as String, parsers, {
      ...stack,
    });
    if (fields['readOnly'] == true)
      return {'body': raw, 'readOnly': true, 'failure': fields['failure']};
    result['fields'] = fields['fields'];
  }
  return result;
}

bool _hasLine(String source, String pattern) {
  final regex = compileMessageRegex(pattern);
  return source.split('\n').any((line) {
    final match = regex.firstMatch(line);
    return match != null && match.start == 0 && match.end == line.length;
  });
}

Map<String, dynamic> _rows(
  String raw,
  String plain,
  Map<String, dynamic> spec,
) {
  final rowPattern = compileMessageRegex(spec['rowPattern'] as String);
  final split = spec['splitCellsPattern'] == null
      ? null
      : compileMessageRegex(spec['splitCellsPattern'] as String);
  final fields = spec['fields'] as Map;
  final entries = <Map<String, Object?>>[];
  final unknown = <String>[];
  final regions = [
    for (final region in (spec['regions'] as List? ?? const []).cast<Map>())
      (
        region,
        compileMessageRegex(region['startPattern'] as String),
        region['endPattern'] == null
            ? null
            : compileMessageRegex(region['endPattern'] as String),
      ),
  ];
  final rowLike = spec['rowLikePattern'] == null
      ? null
      : compileMessageRegex(spec['rowLikePattern'] as String);
  String? activeRegion;
  RegExp? regionEnd;
  for (var line in plain.split('\n')) {
    if (regionEnd?.hasMatch(line) == true) {
      activeRegion = null;
      regionEnd = null;
    }
    for (final (region, pattern, end) in regions) {
      final heading = pattern.firstMatch(line);
      if (heading == null || heading.start != 0 || heading.end != line.length)
        continue;
      activeRegion = region['name'] as String;
      regionEnd = end;
      line = region['contentGroup'] == null
          ? ''
          : heading.group(region['contentGroup'] as int) ?? '';
      break;
    }
    if (line.trim().isEmpty) continue;
    if (regions.isNotEmpty && activeRegion == null) continue;
    final cells = split == null ? [line] : line.split(split);
    for (final cell in cells) {
      if (cell.trim().isEmpty) continue;
      final match = rowPattern.firstMatch(cell);
      if (match == null || match.start != 0 || match.end != cell.length) {
        if (rowLike?.hasMatch(cell) == true) {
          unknown.add(cell);
        }
        continue;
      }
      final value = <String, Object?>{};
      for (final field in fields.entries) {
        final contract = field.value as Map;
        final captured = match.group(contract['group'] as int);
        if (captured != null)
          value[field.key as String] = _transform(
            captured,
            contract['transforms'] as List? ?? const [],
          );
      }
      if (value['name'] is! String ||
          (value['name'] as String).isEmpty ||
          value['id'] is! String) {
        unknown.add(cell);
      } else {
        for (final key in ['count', 'level']) {
          if (value[key] is String)
            value[key] = int.parse(value[key] as String);
        }
        if (spec['quantityPrefix'] == true) {
          final item = AnsiItems.parseQuantity(
            value['name'] as String,
            value['count'] as int?,
          );
          value['name'] = item.name;
          value['count'] = item.count;
        }
        if (activeRegion != null) value['region'] = activeRegion;
        if (spec['entryType'] != null) value['type'] = spec['entryType'];
        entries.add(value);
      }
    }
  }
  final identity = spec['identity'] as Map;
  final field = identity['field'] as String;
  if (spec['summaryMerge'] == 'byIdNameMaximum') {
    final originalEntries = [...entries];
    final grouped = <String, Map<String, List<Map<String, Object?>>>>{};
    for (final entry in entries) {
      final key =
          '${(entry[field] as String).toLowerCase()}\u0000${entry['name']}';
      (grouped
              .putIfAbsent(key, () => {})
              .putIfAbsent(entry['region'] as String? ?? 'bag', () => []))
          .add(entry);
    }
    final selected = <Map<String, Object?>>{};
    for (final group in grouped.values) {
      final candidates = group.values.toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      final chosen = candidates.first;
      for (var i = 0; i < chosen.length; i++) {
        final entry = chosen[i];
        for (final region in candidates) {
          if (i < region.length &&
              region[i]['count'] is int &&
              (entry['count'] == null ||
                  (region[i]['count'] as int) > (entry['count'] as int)))
            entry['count'] = region[i]['count'];
        }
        selected.add(entry);
      }
    }
    entries
      ..clear()
      ..addAll(originalEntries.where(selected.contains));
  }
  final counts = <String, int>{};
  final targets = <String>{};
  for (final entry in entries) {
    final id = entry[field] as String;
    final occurrence = counts.update(
      id.toLowerCase(),
      (n) => n + 1,
      ifAbsent: () => 1,
    );
    if (occurrence > 1 && identity['duplicate'] == 'reject') {
      return {'body': raw, 'readOnly': true, 'failure': '目录含重复编号，操作候选撤销'};
    }
    entry['rawId'] = id;
    entry['occurrence'] = occurrence;
    if (occurrence > 1) entry['id'] = '$id $occurrence';
    if (!targets.add((entry['id'] as String).toLowerCase())) {
      return {'body': raw, 'readOnly': true, 'failure': '目录目标编号冲突，操作候选撤销'};
    }
  }
  final require = spec['requireAtLeastOne'] == true;
  final incomplete =
      unknown.isNotEmpty || entries.length > 1200 || require && entries.isEmpty;
  return {
    'body': raw,
    'entries': incomplete ? <Map<String, Object?>>[] : entries,
    'readOnly': incomplete,
    if (incomplete)
      'failure': unknown.isNotEmpty ? '存在未识别的疑似记录，候选已撤销' : '回包没有可靠目录记录',
  };
}

// 依次尝试整段和带标题的逐行格式。整份匹配成功才提供只读条目。
Map<String, dynamic> _facts(
  String raw,
  String plain,
  Map<String, dynamic> spec,
) {
  final lines = plain
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final text = lines.join('\n');
  for (final format in (spec['formats'] as List).cast<Map>()) {
    final heading = format['headingPattern'] as String?;
    if (heading != null &&
        (lines.length < 2 || !_hasLine(lines.first, heading))) {
      continue;
    }
    final pattern = compileMessageRegex(format['pattern'] as String);
    final entries = <Map<String, Object?>>[];
    final rows = heading == null ? [text] : lines.skip(1);
    for (final row in rows) {
      final match = pattern.matchAsPrefix(row);
      if (match == null || match.end != row.length || row.isEmpty) break;
      String? read(String key) {
        final value = format[key];
        return value is int ? match[value] : value as String;
      }

      final name = read('name');
      final state = read('status') ?? format['defaultStatus'] as String?;
      if (name == null || name.isEmpty || state == null || state.isEmpty) break;
      entries.add({
        'name': name,
        'type': spec['entryType'],
        'status': state,
        'detail': heading == null ? raw : row,
      });
    }
    if (entries.isNotEmpty && entries.length == rows.length) {
      return {'body': raw, 'entries': entries};
    }
  }
  return {'body': raw, 'readOnly': true, 'failure': '回包与只读条目格式不符'};
}

Map<String, dynamic> _fields(
  String raw,
  String plain,
  Map<String, dynamic> spec,
) {
  final values = <String, String>{};
  final preview = spec['_preview'] == true;
  final conflicts = <String>{};
  final matchedLines = <int>{};
  final starts = <int>[0];
  if (!preview) {
    var newline = plain.indexOf('\n');
    while (newline >= 0) {
      starts.add(newline + 1);
      newline = plain.indexOf('\n', newline + 1);
    }
  }
  for (final field in spec['fields'] as List) {
    final contract = field as Map;
    final matches = compileMessageRegex(
      contract['pattern'] as String,
      multiline: true,
    ).allMatches(plain);
    // 同一正则的匹配按起点递增。游标只向前走，每个字段至多遍历一次行首。
    var line = 0;
    for (final match in matches) {
      final value = match.group(contract['group'] as int);
      if (value == null) continue;
      final name = contract['name'] as String;
      final normalized = _transform(
        value,
        contract['transforms'] as List? ?? const [],
      );
      if (conflicts.contains(name)) continue;
      if (values.containsKey(name) && values[name] != normalized) {
        if (preview) {
          conflicts.add(name);
          values.remove(name);
          continue;
        }
        return {
          'body': raw,
          'fields': values,
          'readOnly': true,
          'failure': '字段 $name 重复且值冲突',
        };
      }
      values[name] = normalized;
      if (preview) continue;
      while (line + 1 < starts.length && starts[line + 1] <= match.start) {
        line++;
      }
      for (var i = line; i < starts.length && starts[i] < match.end; i++) {
        matchedLines.add(i);
      }
    }
  }
  if (preview) return {'body': '', 'fields': values};
  if (values.isEmpty) {
    return {'body': raw, 'readOnly': true, 'failure': '没有匹配的字段，已保留原文'};
  }
  final rows = raw.replaceAll('\r\n', '\n').replaceAll('\r', '').split('\n');
  return {
    'body': [
      for (var i = 0; i < rows.length; i++)
        if (!matchedLines.contains(i)) rows[i],
    ].join('\n'),
    'fields': values,
  };
}

Map<String, dynamic> _sections(
  String raw,
  String plain,
  Map<String, dynamic> spec,
  Map<String, Map<String, dynamic>> parsers,
  Set<String> stack,
) {
  final heading = compileMessageRegex(spec['headingPattern'] as String);
  final names = (spec['sectionNames'] as List? ?? const [])
      .cast<String>()
      .toSet();
  final sections = <String, Map<String, dynamic>>{};
  String? active = spec['initialSection'] as String?;
  var contents = <String>[];
  var failed = false;
  void close() {
    if (active == null) return;
    if (sections.containsKey(active)) {
      failed = true;
    } else if (names.isEmpty || names.contains(active)) {
      final ref =
          (spec['sectionParserRefs'] as Map?)?[active] ?? spec['itemParserRef'];
      sections[active!] = ref == null
          ? {'body': contents.join('\n')}
          : _parse(contents.join('\n'), ref as String, parsers, {...stack});
    }
    active = null;
    contents = [];
  }

  for (final original
      in raw.replaceAll('\r\n', '\n').replaceAll('\r', '').split('\n')) {
    final line = AnsiRendition.text(original);
    final match = heading.firstMatch(line);
    if (match != null && match.start == 0 && match.end == line.length) {
      close();
      active = match.group(spec['titleGroup'] as int);
    } else if (active != null) {
      contents.add(original);
    }
  }
  close();
  if (failed) return {'body': raw, 'readOnly': true, 'failure': '栏目重复，结构结果撤销'};
  return {'body': raw, 'sections': sections};
}

Map<String, dynamic> _declared(
  String raw,
  String plain,
  Map<String, dynamic> spec,
) {
  if (spec['catalogMode'] == 'products') {
    final roots = (spec['rootCommands'] as List).cast<String>().toSet();
    final snapshot = AnsiCatalog.read(roots.first, '货单', raw);
    bool allowed(CatalogOperation op) =>
        roots.contains(op.commandTemplate.split(' ').first);
    return {
      'body': snapshot.raw,
      'entries': [
        for (final entry in snapshot.entries)
          {
            'name': entry.name,
            'id': entry.id,
            'level': entry.level,
            'count': entry.count,
            'type': entry.type,
            'status': entry.status,
            'detail': entry.detail,
            'price': entry.price,
            'operations': entry.operations.where(allowed).toList(),
          },
      ],
      'operations': snapshot.operations.where(allowed).toList(),
    };
  }
  if (spec['commandDeclarations'] != null)
    return _configuredDeclarations(raw, plain, spec);
  final declarations = compileMessageRegex(
    spec['declarationPattern'] as String,
  );
  final roots = (spec['rootCommands'] as List).cast<String>().toSet();
  final numberedSources = <String, AnsiNumberedSource>{
    for (final entry in (spec['numberedSources'] as Map? ?? const {}).entries)
      entry.key as String: (
        parameter: entry.value['parameter'] as String,
        catalogKey: entry.value['catalogKey'] as String,
        query: entry.value['query'] as String,
      ),
  };
  final confirmations = (spec['confirmCommands'] as List? ?? const [])
      .cast<String>()
      .toSet();
  final lines = plain.split('\n');
  final heading = lines.indexWhere(
    (line) => spec['blockPattern'] == null
        ? _declarationHeading(line)
        : compileMessageRegex(spec['blockPattern'] as String).hasMatch(line),
  );
  if (heading < 0) {
    return {'body': raw, 'readOnly': true, 'failure': '缺少指令格式声明块'};
  }
  final operations = <CatalogOperation>[];
  final seen = <String>{};
  int? indentation;
  for (final line in lines.skip(heading + 1)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    if (_exampleHeading.hasMatch(trimmed) || _declarationHeading(line)) break;
    final leading = line.length - line.trimLeft().length;
    if (indentation != null && leading < indentation) break;
    final match = declarations.firstMatch(line);
    if (match == null || match.start != 0 || match.end != line.length) {
      if (roots.any((root) => trimmed.startsWith('$root '))) continue;
      if (indentation != null && leading <= indentation) break;
      continue;
    }
    final syntax = match.group(spec['syntaxGroup'] as int)?.trim();
    final description = match.group(spec['labelGroup'] as int)?.trim();
    if (syntax == null || description == null) continue;
    final operation = AnsiCatalog.declaration(
      syntax,
      description,
      roots: roots,
      numberedSources: numberedSources,
      confirm: confirmations.contains(syntax),
    );
    if (operation == null) continue;
    indentation ??= leading;
    if (leading != indentation || !seen.add(syntax)) continue;
    operations.add(operation);
    if (operations.length > 1200) {
      return {'body': raw, 'readOnly': true, 'failure': '声明块超过 1200 个操作'};
    }
  }
  if (operations.length < 2) {
    return {'body': raw, 'readOnly': true, 'failure': '声明块不足两个有效命令'};
  }
  return {'body': raw, 'operations': operations};
}

Map<String, dynamic> _configuredDeclarations(
  String raw,
  String plain,
  Map<String, dynamic> spec,
) {
  final declarations = spec['commandDeclarations'] as Map;
  final allowed =
      (spec['allowedCommands'] as List? ?? declarations.keys.toList())
          .cast<String>()
          .toList()
        ..sort((a, b) => b.length.compareTo(a.length));
  final operations = <CatalogOperation>[];
  final seen = <String>{};
  String? parent;
  for (var row in plain.split('\n')) {
    final originalRow = row;
    row = row.trim();
    if (spec['linePrefixPattern'] != null)
      row = row.replaceFirst(
        compileMessageRegex(spec['linePrefixPattern'] as String),
        '',
      );
    if (spec['lineSuffixPattern'] != null) {
      final suffix = compileMessageRegex(spec['lineSuffixPattern'] as String)
          .firstMatch(row);
      if (suffix != null) row = row.substring(0, suffix.start);
    }
    final nested = RegExp(r'^子命令[：:]\s*').matchAsPrefix(row);
    final owner = nested == null ? null : parent;
    parent = null;
    if (nested != null && owner == null) continue;
    final prefix = owner == null ? '' : '$owner ';
    final candidates = owner == null
        ? allowed
        : [
            for (final c in allowed)
              if (c.startsWith(prefix)) c.substring(prefix.length),
          ];
    final pairs = AnsiGroupedMenu.declarations(
      row.substring(nested?.end ?? 0),
      candidates,
    ).toList();
    if (nested == null && pairs.length == 1 && !pairs.single.$1.contains(' '))
      parent = pairs.single.$1;
    for (final (syntax, label) in pairs) {
      for (final expansion in declarations['$prefix$syntax'] as List) {
        if (expansion['requirePattern'] != null &&
            !compileMessageRegex(expansion['requirePattern'] as String)
                .hasMatch(originalRow))
          continue;
        if (expansion['rejectPattern'] != null &&
            compileMessageRegex(expansion['rejectPattern'] as String)
                .hasMatch(originalRow))
          continue;
        final operation = CatalogOperation(
          label: expansion['label'] as String? ?? label,
          commandTemplate: expansion['template'] as String,
          confirm: expansion['confirm'] == true,
          parameters: [
            for (final p in expansion['parameters'] as List? ?? const [])
              CatalogParameter(
                name: p['name'] as String,
                kind: CatalogValue.values.byName(
                  p['kind'] as String? ?? 'text',
                ),
                source: CatalogSource.values.byName(
                  p['source'] as String? ?? 'input',
                ),
                optional: p['optional'] == true,
                maximum: p['maximum'] as int?,
                catalogKey: p['catalogKey'] as String?,
                query: p['query'] as String?,
              ),
          ],
        );
        if (seen.add(operation.commandTemplate)) operations.add(operation);
      }
    }
  }
  return {'body': raw, 'operations': operations};
}

final _exampleHeading = RegExp(r'^(?:示例|例如|例子|举例|Examples?)\s*[:：]?');
final _declarationTitle = RegExp(
  r'^\s*(?:指令格式(?:[：:].*)?|【[^【】\n]{1,32}指令】)\s*$',
);

bool _declarationHeading(String line) =>
    _declarationTitle.hasMatch(line) && !line.contains('示例');

String _transform(String value, List transforms) {
  var result = value;
  for (final transform in transforms) {
    switch (transform) {
      case 'trim':
        result = result.trim();
      case 'collapseSpaces':
        result = result.trim().replaceAll(RegExp(r'\s+'), ' ');
      case 'lowerAscii':
        result = result.replaceAllMapped(
          RegExp(r'[A-Z]'),
          (m) => m[0]!.toLowerCase(),
        );
      case 'positiveInt':
        final number = int.tryParse(result.trim());
        if (number == null || number < 1 || number > 999999999)
          throw const FormatException('数量不是正整数');
        result = '$number';
    }
  }
  return result;
}
