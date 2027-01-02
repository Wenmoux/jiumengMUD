// [INPUT]: 文本、XML、JavaScript 源码、ZIP 模块、定义与二进制脚本包。
// [OUTPUT]: 按来源序号还原流程，完整保存JavaScript源码与定义。
// [POS]: 旧规则只读转换入口。运行与发送复用原自动化模型。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:enough_convert/gbk.dart';

import 'automation_aliases.dart';
import 'automation_models.dart';
import 'lsu_archive.dart';
import 'lsu_pattern.dart';
import 'script_program.dart';
import 'script_expression.dart';
import 'script_lua_call.dart';
export 'lsu_archive.dart' show isLsuArchive;

part 'lsu_aliases.dart';
part 'lsu_branches.dart';
part 'lsu_choices.dart';
part 'lsu_import.dart';
part 'lsu_lists.dart';

typedef LegacyTriggers = ({
  String format,
  List<AutomationTrigger> rules,
  List<String> skipped,
});

typedef LegacyAutomation = ({
  String format,
  List<AutomationTrigger> rules,
  List<AutomationAlias> aliases,
  List<String> skipped,
});

// 原包和选出的流程共用来源序号。缺少来源的独立分享按内容恢复范围。
List<AutomationTrigger> importScriptFlows(String text) {
  final javascript = JavaScriptProgram.tryRead(text);
  if (javascript != null) return [_javascriptEntry(javascript)];
  final decoded = decodeAutomationTriggers(text);
  final scope = sha256
      .convert(utf8.encode(encodeAutomationTriggers(decoded)))
      .toString()
      .substring(0, 16);
  final ids = <String>{};
  final result = <AutomationTrigger>[];
  for (final (index, rule) in decoded.indexed) {
    final id = rule.id.startsWith('lsu-') ? rule.id : 'flow-$scope-$index';
    if (!ids.add(id)) throw const FormatException('脚本来源序号重复，无法合并');
    result.add(
      rule.edited(
        id: id,
        scriptScope: rule.scriptScope.isEmpty && rule.program != null
            ? scope
            : null,
        enabled: false,
      ),
    );
  }
  return result;
}

LegacyAutomation importLegacyAutomation(
  List<int> bytes, {
  int availableRules = maxAutomationTriggers,
  int availableAliases = maxAutomationAliases,
  String sourceName = '',
}) {
  if (isLsuArchive(bytes)) {
    return _importLsu(bytes, availableRules, availableAliases);
  }
  if (sourceName.toLowerCase().endsWith('.zip')) {
    if (availableRules < 1) throw const FormatException('当前账号没有剩余规则容量');
    final program = JavaScriptProgram.fromArchive(bytes);
    return (
      format: 'JavaScript',
      rules: [_javascriptEntry(program, sourceName: sourceName)],
      aliases: const [],
      skipped: const [],
    );
  }
  if (bytes.isNotEmpty &&
      bytes.length <= JavaScriptProgram.maxBytes &&
      !bytes.any((b) => b < 32 && !const [9, 10, 13].contains(b))) {
    final javascript = JavaScriptProgram.tryRead(
      _decodeLegacyText(bytes),
      topLevel: RegExp(
        r'\.(?:js|txt)$',
        caseSensitive: false,
      ).hasMatch(sourceName),
    );
    if (javascript != null) {
      if (availableRules < 1) throw const FormatException('当前账号没有剩余规则容量');
      return (
        format: 'JavaScript',
        rules: [_javascriptEntry(javascript, sourceName: sourceName)],
        aliases: const [],
        skipped: const [],
      );
    }
  }
  if (availableAliases < 0 || availableAliases > maxAutomationAliases) {
    throw RangeError.range(
      availableAliases,
      0,
      maxAutomationAliases,
      'availableAliases',
    );
  }
  final legacy = importLegacyTriggers(
    bytes,
    available: availableRules,
    preserveGroups: true,
  );
  if (legacy.format != 'MUSHclient XML') {
    return (
      format: legacy.format,
      rules: legacy.rules,
      aliases: const [],
      skipped: legacy.skipped,
    );
  }
  final root = _readXml(_decodeLegacyText(bytes));
  final rules = [...legacy.rules], aliases = <AutomationAlias>[];
  final skipped = legacy.skipped
      .where((message) => !RegExp(r'^(alias|timer)(?: | ·)').hasMatch(message))
      .toList();
  var failedAliasCanIntercept = false;
  final rawAliasNodes = <_Node>[
    for (final section in root.children)
      if (section.name == 'aliases') ...section.children,
  ];
  final aliasNodes = <({int index, int order, _Node node})>[];
  for (final (index, node) in rawAliasNodes.indexed) {
    final order = int.tryParse(node.attrs['sequence'] ?? '100');
    if (order == null || order < 0 || order > 10000) {
      throw const FormatException('别名触发顺序无效');
    }
    aliasNodes.add((index: index, order: order, node: node));
  }
  aliasNodes.sort((first, second) {
    return first.order == second.order
        ? first.index.compareTo(second.index)
        : first.order.compareTo(second.order);
  });
  for (final item in aliasNodes) {
    final node = item.node, index = item.index;
    final label = node.attrs['name'] ?? '别名 ${index + 1}';
    try {
      if (node.name != 'alias') throw const FormatException('未知别名类型');
      if (failedAliasCanIntercept) {
        throw const FormatException('前序别名可能先拦截输入，无法独立迁移');
      }
      final attrs = node.attrs;
      _plainLegacyAttributes(attrs, const {
        'name',
        'match',
        'enabled',
        'regexp',
        'ignore_case',
        'sequence',
        'group',
      });
      final raw = attrs['match'] ?? '';
      final regex = _yes(attrs['regexp']);
      final (pattern, count) = regex
          ? (raw, _regexCaptures(raw))
          : _wildcard(raw, mush: true);
      final commands = _plainCommands(_legacySend(node), count);
      aliases.add(
        AutomationAlias(
          id: _legacyId('alias', '$label\n$pattern\n${attrs['group'] ?? ''}'),
          name: label,
          pattern: (_yes(attrs['ignore_case']) ? '(?i)' : '') + pattern,
          match: AutomationMatch.regex,
          commands: commands,
          group: attrs['group'] ?? '',
          enabled: false,
        ),
      );
    } on FormatException catch (error) {
      skipped.add('$label · ${error.message}');
      if (_yes(node.attrs['enabled'])) failedAliasCanIntercept = true;
    }
  }
  for (final section in root.children) {
    if (section.name != 'timers') continue;
    for (final (index, node) in section.children.indexed) {
      final label = node.attrs['name'] ?? '计时器 ${index + 1}';
      try {
        if (node.name != 'timer') throw const FormatException('未知计时器类型');
        final attrs = node.attrs;
        _plainLegacyAttributes(attrs, const {
          'name',
          'enabled',
          'hour',
          'minute',
          'second',
          'one_shot',
          'group',
        });
        final hours = double.tryParse(attrs['hour'] ?? '0');
        final minutes = double.tryParse(attrs['minute'] ?? '0');
        final seconds = double.tryParse(attrs['second'] ?? '0');
        if (hours == null ||
            minutes == null ||
            seconds == null ||
            !hours.isFinite ||
            !minutes.isFinite ||
            !seconds.isFinite ||
            hours < 0 ||
            minutes < 0 ||
            seconds < 0) {
          throw const FormatException('计时器间隔无效');
        }
        final milliseconds = (hours * 3600 + minutes * 60 + seconds) * 1000;
        if (milliseconds < 1000 ||
            milliseconds > 3600000 ||
            milliseconds != milliseconds.round()) {
          throw const FormatException('计时间隔须为 1 秒至 1 小时的整毫秒值');
        }
        final commands = _plainCommands(_legacySend(node), 0);
        rules.add(
          AutomationTrigger(
            id: _legacyId('timer', '$label\n${attrs['group'] ?? ''}'),
            name: label,
            pattern: '',
            script: commands.map((command) => '#send $command').join('\n'),
            group: attrs['group'] ?? '',
            intervalMs: milliseconds.toInt(),
            maxTimes: _yes(attrs['one_shot']) ? 1 : 0,
            cooldownMs: 0,
            enabled: false,
          ),
        );
      } on FormatException catch (error) {
        skipped.add('$label · ${error.message}');
      }
    }
  }
  for (final alias in aliases.skip(availableAliases)) {
    skipped.add('${alias.name} · 当前账号最多 50 个别名');
  }
  for (final rule in rules.skip(availableRules)) {
    skipped.add('${rule.name} · 当前账号最多 $maxAutomationTriggers 条触发器');
  }
  return (
    format: legacy.format,
    rules: List.unmodifiable(rules.take(availableRules)),
    aliases: List.unmodifiable(aliases.take(availableAliases)),
    skipped: List.unmodifiable(skipped),
  );
}

AutomationTrigger _javascriptEntry(
  JavaScriptProgram javascript, {
  String sourceName = '',
}) {
  final scope = sha256
      .convert(utf8.encode(jsonEncode(javascript.toJson())))
      .toString()
      .substring(0, 16);
  final label = sourceName
      .split(RegExp(r'[/\\]'))
      .last
      .replaceFirst(RegExp(r'\.(?:json|js|txt|zip)$', caseSensitive: false), '')
      .trim();
  return AutomationTrigger(
    id: 'javascript-$scope',
    name: label.isEmpty
        ? '脚本方案'
        : label.substring(0, label.length > 60 ? 60 : label.length),
    pattern: '',
    script: '#javascript',
    scriptModule: 'main',
    scriptScope: scope,
    scriptTitle: label.isEmpty
        ? '脚本方案'
        : label.substring(0, label.length > 80 ? 80 : label.length),
    manual: true,
    scriptButton: true,
    cooldownMs: 0,
    enabled: false,
    javascript: javascript,
  );
}

String _legacyId(String kind, String source) =>
    'mush-$kind-${sha256.convert(utf8.encode(source)).toString().substring(0, 24)}';

void _plainLegacyAttributes(Map<String, String> attrs, Set<String> allowed) {
  for (final entry in attrs.entries) {
    if (!allowed.contains(entry.key) &&
        !_no.contains(entry.value.toLowerCase())) {
      throw FormatException('依赖 ${entry.key}，未迁移');
    }
  }
}

List<String> _legacySend(_Node node) {
  final send = node.children.singleOrNull;
  if (send == null ||
      send.name != 'send' ||
      send.children.isNotEmpty ||
      send.attrs.isNotEmpty) {
    throw const FormatException('需要单个纯文字 send');
  }
  return const LineSplitter().convert(send.text.toString());
}

String _decodeLegacyText(List<int> bytes) {
  String source;
  try {
    source = utf8.decode(bytes);
  } on FormatException {
    source = gbk.decode(bytes);
    if (!_sameBytes(gbk.encode(source), bytes)) {
      throw const FormatException('只接受可无损读取的 UTF-8 或 GBK 文本');
    }
  }
  return source.replaceFirst(RegExp('^\uFEFF'), '').trim();
}

LegacyTriggers importLegacyTriggers(
  List<int> bytes, {
  int available = maxAutomationTriggers,
  bool preserveGroups = false,
}) {
  if (available < 0 || available > maxAutomationTriggers) {
    throw RangeError.range(available, 0, maxAutomationTriggers, 'available');
  }
  if (bytes.isEmpty || bytes.length > 256 * 1024) {
    throw const FormatException('规则文件须在 256 KiB 内');
  }
  if (isLsuArchive(bytes)) {
    final result = _importLsu(bytes, available, 0);
    return (
      format: result.format,
      rules: result.rules,
      skipped: result.skipped,
    );
  }
  final binary =
      bytes.length >= 8 &&
      [0xa7, 0xd0].contains(bytes[0]) &&
      bytes[1] == 0x23 &&
      bytes[2] == 0x3b &&
      bytes[3] == 0x40;
  if (binary || bytes.any((b) => b < 32 && ![9, 10, 13].contains(b))) {
    return (
      format: binary ? 'ZMUD 二进制 .mud' : '二进制文件',
      rules: [],
      skipped: ['无法验证记录与发送命令的配对，请改用文本规则文件'],
    );
  }
  final source = _decodeLegacyText(bytes);
  final rules = <AutomationTrigger>[], skipped = <String>[];
  LegacyTriggers finish(String format) {
    if (rules.length > available) {
      for (final rule in rules.skip(available)) {
        skipped.add('${rule.name} · 当前账号最多 $maxAutomationTriggers 条规则');
      }
      rules.removeRange(available, rules.length);
    }
    return (format: format, rules: rules, skipped: skipped);
  }

  if (source.startsWith('<')) {
    _mush(source, rules, skipped, preserveGroups: preserveGroups);
    return finish('MUSHclient XML');
  }
  final lines = const LineSplitter().convert(source);
  final syntax = RegExp(
    r'^#tr(?:igger)?\s*\{([^{}]+)\}\s*\{([^{}]+)\}(?:\s*\{([^{}]*)\})?\s*$',
    caseSensitive: false,
  );
  var block = 0;
  for (final (index, raw) in lines.indexed) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('//')) continue;
    final label = '第 ${index + 1} 行';
    final nested = block > 0;
    for (final code in line.codeUnits) {
      if (code == 123) block++;
      if (code == 125 && --block < 0) {
        throw FormatException('$label · 规则花括号不配对');
      }
    }
    if (nested || block > 0) {
      if (!nested) skipped.add('$label · 多行宏块');
      continue;
    }
    final m = syntax.firstMatch(line);
    if (m == null || (m[3] ?? '').isNotEmpty) {
      skipped.add('$label · ${m == null ? '非文本触发器或含嵌套宏' : '规则依赖分组开关'}');
      continue;
    }
    try {
      final (pattern, captures) = _wildcard(m[1]!, mush: false);
      final sends = m[2]!.split(';');
      rules.add(_trigger(label, pattern, sends, captures));
    } on FormatException catch (e) {
      skipped.add('$label · ${e.message}');
    }
  }
  if (block != 0) throw const FormatException('规则多行宏缺少结尾');
  return finish('ZMUD 文本');
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

AutomationTrigger _trigger(
  String name,
  String pattern,
  Iterable<String> sends,
  int captures, {
  String group = '',
}) {
  final commands = _plainCommands(sends, captures);
  return AutomationTrigger(
    name: name,
    pattern: pattern,
    match: AutomationMatch.regex,
    source: AutomationSource.all,
    group: group,
    script: commands.map((command) => '#send $command').join('\n'),
    enabled: false,
    cooldownMs: 0,
  );
}

List<String> _plainCommands(Iterable<String> sends, int captures) {
  final commands = <String>[];
  for (final raw in sends) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9_-]*(?:\s|$)').hasMatch(line) ||
        RegExp(r'[\x00-\x1f\x7f${}@#]|%(?![0-9](?![0-9]))').hasMatch(line)) {
      throw const FormatException('含脚本、变量或特殊命令');
    }
    if (RegExp(r'%(\d)')
        .allMatches(line)
        .any((m) => int.parse(m[1]!) > captures)) {
      throw const FormatException('发送引用了不存在的捕获');
    }
    commands.add(line);
  }
  if (commands.isEmpty) throw const FormatException('缺少发送命令');
  return commands;
}

(String, int) _wildcard(String raw, {required bool mush}) {
  final anchoredStart = mush || raw.startsWith('^'),
      anchoredEnd = mush || raw.endsWith(r'$');
  var literal = raw;
  if (!mush && literal.startsWith('^')) literal = literal.substring(1);
  if (!mush && literal.endsWith(r'$')) {
    literal = literal.substring(0, literal.length - 1);
  }
  if (literal.isEmpty || RegExp(r'[?@#{}\\~\[\]]').hasMatch(literal)) {
    throw const FormatException('不支持此通配或变量');
  }
  final matches = RegExp(mush ? r'\*' : r'\*|%[1-9]').allMatches(literal);
  final pattern = StringBuffer(anchoredStart ? '^' : '');
  var offset = 0, captures = 0;
  for (final m in matches) {
    final part = literal.substring(offset, m.start);
    if (part.contains('%') ||
        ++captures > 9 ||
        (m[0]!.startsWith('%') && m[0] != '%$captures')) {
      throw const FormatException('捕获须按 1 至 9 依次出现');
    }
    pattern.write(RegExp.escape(part));
    pattern.write(m.end == literal.length ? '(.*)' : '(.*?)');
    offset = m.end;
  }
  if (literal.substring(offset).contains('%')) {
    throw const FormatException('未知通配符');
  }
  pattern.write(RegExp.escape(literal.substring(offset)));
  if (anchoredEnd) pattern.write(r'$');
  return (pattern.toString(), captures);
}

int _regexCaptures(String pattern) {
  var groups = 0, inClass = false;
  for (var i = 0; i < pattern.length; i++) {
    final ch = pattern[i];
    if (ch == r'\') {
      if (++i >= pattern.length ||
          !r'dDsSwWbB\.*+?^$()|[]{}-/'.contains(pattern[i])) {
        throw const FormatException('未支持的 PCRE 转义');
      }
      continue;
    }
    if (ch == '[') {
      inClass = true;
      continue;
    }
    if (ch == ']') {
      inClass = false;
      continue;
    }
    if (inClass) continue;
    if (ch == '(') {
      if (pattern.startsWith('(?:', i)) continue;
      if (pattern.startsWith('(?', i) ||
          pattern.startsWith('(*', i) ||
          ++groups > 9) {
        throw const FormatException('未支持的 PCRE 分组');
      }
    }
    if ('}*+?'.contains(ch) && pattern.startsWith('+', i + 1)) {
      throw const FormatException('未支持的 PCRE 量词');
    }
  }
  return groups;
}

bool _yes(String? value) =>
    const {'y', 'yes', '1', 'true'}.contains(value?.toLowerCase());
const _no = {'', '0', 'n', 'no', 'false'};

void _mush(
  String source,
  List<AutomationTrigger> rules,
  List<String> skipped, {
  bool preserveGroups = false,
}) {
  final root = _readXml(source);
  if (root.name != 'muclient') {
    throw const FormatException('请选择含 muclient 根节点的 XML');
  }
  final nodes = <({int order, int index, _Node node})>[];
  for (final section in root.children) {
    if (section.name != 'triggers') {
      if (section.name == 'plugin') continue;
      if (section.children.isEmpty) skipped.add('${section.name} · 无触发器映射');
      for (final item in section.children) {
        skipped.add(
          '${item.name} ${item.attrs['name'] ?? item.attrs['match'] ?? ''} · 无触发器映射',
        );
      }
      continue;
    }
    for (final item in section.children) {
      if (item.name != 'trigger') {
        skipped.add('${item.name} · 未知规则');
        continue;
      }
      final order = int.tryParse(item.attrs['sequence'] ?? '100');
      if (order == null || order < 0 || order > 10000) {
        throw const FormatException('触发顺序无效');
      }
      nodes.add((order: order, index: nodes.length, node: item));
    }
  }
  nodes.sort(
    (a, b) => a.order == b.order
        ? a.index.compareTo(b.index)
        : a.order.compareTo(b.order),
  );
  final stoppedExact = <String>{};
  var priorCanStopAny = false;
  for (final item in nodes) {
    final n = item.node, a = n.attrs;
    final match = a['match'] ?? '', label = a['name'] ?? '触发 ${item.index + 1}';
    final regex = _yes(a['regexp']);
    final exact = !regex && !match.contains(RegExp(r'[*?%]'));
    final blocked =
        priorCanStopAny ||
        (exact
            ? stoppedExact.contains(match.toLowerCase())
            : stoppedExact.isNotEmpty);
    if (!_yes(a['keep_evaluating']) && _yes(a['enabled'])) {
      if (exact) {
        stoppedExact.add(match.toLowerCase());
      } else {
        priorCanStopAny = true;
      }
    }
    try {
      if (blocked) throw const FormatException('优先规则可能阻断此项，无法独立迁移');
      for (final attr in a.entries) {
        if (preserveGroups && attr.key == 'group') continue;
        if (const {
          'name',
          'match',
          'sequence',
          'enabled',
          'regexp',
          'ignore_case',
          'keep_evaluating',
        }.contains(attr.key)) {
          continue;
        }
        if (!_no.contains(attr.value.toLowerCase())) {
          throw FormatException('依赖 ${attr.key}，未迁移');
        }
      }
      final send = n.children.singleOrNull;
      if (match.isEmpty ||
          send == null ||
          send.name != 'send' ||
          send.children.isNotEmpty ||
          send.attrs.isNotEmpty) {
        throw const FormatException('需要单个纯文字 send');
      }
      final (pattern, count) = regex
          ? (match, _regexCaptures(match))
          : _wildcard(match, mush: true);
      rules.add(
        _trigger(
          label,
          (_yes(a['ignore_case']) ? '(?i)' : '') + pattern,
          const LineSplitter().convert(send.text.toString()),
          count,
          group: preserveGroups ? a['group'] ?? '' : '',
        ),
      );
    } on FormatException catch (e) {
      skipped.add('$label · ${e.message}');
    }
  }
}

class _Node {
  _Node(this.name, this.attrs);
  final String name;
  final Map<String, String> attrs;
  final children = <_Node>[];
  final text = StringBuffer();
}

// 只读有界的 XML 规则子集，遇到外部声明、重复属性或错位结束标签整卷失败。
_Node _readXml(String xml) {
  final tag = RegExp(r'[A-Za-z_][\w.:-]*'),
      attr = RegExp(r'''\s+([A-Za-z_][\w.:-]*)\s*=\s*(["'])([^<]*?)\2'''),
      space = RegExp(r'\s*');
  final document = _Node('', {}), stack = [document];
  var p = 0, count = 0;
  Never invalid() => throw FormatException('XML 结构无效（位置 $p）');
  String until(String end, int start) {
    final at = xml.indexOf(end, start);
    if (at < 0) invalid();
    p = at + end.length;
    return xml.substring(start, at);
  }

  while (p < xml.length) {
    if (xml[p] != '<') {
      final next = xml.indexOf('<', p);
      final text = xml.substring(p, next < 0 ? xml.length : next);
      stack.last.text.write(_entities(text));
      p = next < 0 ? xml.length : next;
      continue;
    }
    if (xml.startsWith('<!--', p)) {
      until('-->', p + 4);
      continue;
    }
    if (xml.startsWith('<?', p)) {
      until('?>', p + 2);
      continue;
    }
    if (xml.startsWith('<![CDATA[', p)) {
      if (stack.length == 1) invalid();
      stack.last.text.write(until(']]>', p + 9));
      continue;
    }
    if (xml.startsWith('<!DOCTYPE muclient>', p)) {
      p += '<!DOCTYPE muclient>'.length;
      continue;
    }
    if (xml.startsWith('<!', p)) {
      throw const FormatException('XML 含外部声明、实体或不支持的文档类型');
    }
    final closing = xml.startsWith('</', p);
    p += closing ? 2 : 1;
    final name = tag.matchAsPrefix(xml, p);
    if (name == null) invalid();
    p = name.end;
    if (closing) {
      p = space.matchAsPrefix(xml, p)!.end;
      if (stack.length <= 1 ||
          stack.removeLast().name != name[0] ||
          !xml.startsWith('>', p)) {
        invalid();
      }
      p++;
      continue;
    }
    final attrs = <String, String>{};
    while (true) {
      final field = attr.matchAsPrefix(xml, p);
      if (field == null) break;
      if (attrs.containsKey(field[1]) || attrs.length >= 64) invalid();
      attrs[field[1]!] = _entities(field[3]!);
      p = field.end;
    }
    p = space.matchAsPrefix(xml, p)!.end;
    final empty = xml.startsWith('/>', p);
    if (!empty && !xml.startsWith('>', p)) invalid();
    p += empty ? 2 : 1;
    if (++count > 12000 || stack.length > 32) {
      throw const FormatException('XML 节点数量或嵌套过深');
    }
    final node = _Node(name[0]!, attrs);
    stack.last.children.add(node);
    if (!empty) stack.add(node);
  }
  if (stack.length != 1 ||
      document.text.toString().trim().isNotEmpty ||
      document.children.length != 1) {
    invalid();
  }
  return document.children.single;
}

String _entities(String source) {
  if (!source.contains('&')) return source;
  final reference = RegExp(r'&(amp|lt|gt|apos|quot|#x[0-9a-fA-F]+|#\d+);');
  return source.replaceAllMapped(RegExp(r'&[^;\s<&]*;?'), (m) {
    final name = reference.matchAsPrefix(m[0]!)?[1];
    if (name == null) throw const FormatException('XML 含未知或不完整的实体');
    const known = {'amp': '&', 'lt': '<', 'gt': '>', 'apos': "'", 'quot': '"'};
    if (known.containsKey(name)) return known[name]!;
    final hex = name.startsWith('#x'),
        value = int.tryParse(name.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
    if (value == null ||
        value > 0x10ffff ||
        value >= 0xd800 && value <= 0xdfff ||
        value < 32 && ![9, 10, 13].contains(value)) {
      throw const FormatException('XML 字符编号无效');
    }
    return String.fromCharCode(value);
  });
}
