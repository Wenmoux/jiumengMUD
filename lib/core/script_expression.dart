// [INPUT]: 中文数字、方向、表达式、模块变量、捕获、原行与有限历史。
// [OUTPUT]: 文字、列表、条件、原行与扩展返回求值；缺值和异步调用支持续行。
// [POS]: 脚本的本地表达式边界。替换结果只作数据，不解析为指令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'chinese_number.dart';
import 'script_directions.dart';

import 'dart:math' show Random;
import 'dart:convert';

import 'models.dart' show visibleText;

class ScriptExpression {
  const ScriptExpression(
    this.variables,
    this.captures,
    this.line, {
    this.module = '',
    this.item,
    this.legacyValues = false,
    this.rawLine,
    this.luaValues,
    this.rawHistory = const [],
  });

  final Map<String, String> variables;
  final List<String?> captures;
  final String line, module;
  final String? item;
  final bool legacyValues;
  final String? rawLine;
  final Map<String, String>? luaValues;
  final List<String> rawHistory;

  static const _validator = ScriptExpression({}, [], '');
  static const _limit = 2048;
  static final _variable = RegExp(
    r'@((?:[\w\u3400-\u9fff]+::)?(?:[\w]+|[\u3400-\u9fff]+)(?:\.(?:[\w]+|[\u3400-\u9fff]+))*)',
  );
  static RegExp get variablePattern => _variable;
  static final _function = RegExp(r'%([a-zA-Z_][a-zA-Z_0-9]*)\(');
  static final luaFunction = RegExp(
    r'%%(?:([\w\u3400-\u9fff]{1,40})::)?([A-Za-z_][A-Za-z0-9_]*)\(',
  );
  static final _capture = RegExp(r'%(\d+)');
  static final _item = RegExp(r'%i\b(?!\()', caseSensitive: false);
  static final _digits = RegExp(r'\d+');
  static final _integer = RegExp(r'^[+-]?\d+$');
  static final _max = BigInt.from(9007199254740991);
  static final _ticks = Stopwatch()..start();
  static final _random = Random();
  static final _key = RegExp(
    r'^(?:[\w\u3400-\u9fff]+::)?[\w\u3400-\u9fff★]+(?:\.[\w\u3400-\u9fff★]+)*$',
  );

  static void validate(String raw) => _validator._text(raw, 0, true);
  static void validateMath(String raw) => _validator._math(raw, 0, true);
  static void validateCondition(String raw) =>
      _validator._condition(raw, 0, true);

  String text(String raw, {String path = "text"}) => _text(raw, 0, false, path);
  static Set<String> luaModules(String raw, String module) {
    final modules = <String>{};
    for (var at = 0; at < raw.length; at++) {
      if (raw[at] == '"' || raw[at] == "'") {
        at = _quoteEnd(raw, at);
        continue;
      }
      final call = luaFunction.matchAsPrefix(raw, at);
      if (call != null) {
        modules.add((call[1] ?? module).toLowerCase());
        at = call.end - 1;
      }
    }
    return modules;
  }

  String? optionalText(String raw) {
    try {
      return text(raw);
    } on ScriptMissingValue catch (error) {
      return null;
    }
  }

  // 依赖分析与实际取值共用变量边界；引号内的 @ 和变量后的中文单位不属于变量名。
  static Iterable<String> references(
    String raw,
    String module, {
    bool guarded = true,
  }) sync* {
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] == '"' || raw[i] == "'") {
        i = _quoteEnd(raw, i);
        continue;
      }
      if (raw[i] == '%') {
        final call = _function.matchAsPrefix(raw, i);
        if (call == null) continue;
        final function = call[1]!.toLowerCase();
        if (!guarded && function == 'null') {
          i = _close(raw, call.end - 1);
          continue;
        }
        if (function == 'var') {
          final arg = raw
              .substring(call.end, _close(raw, call.end - 1))
              .trim()
              .toLowerCase();
          if (_key.hasMatch(arg)) {
            yield arg.contains('::')
                ? arg.replaceFirst(RegExp('^self::'), '$module::')
                : '$module::$arg';
          }
        }
      }
      if (raw[i] != '@') continue;
      final variable = _variable.matchAsPrefix(raw, i);
      if (variable == null) continue;
      final key = variable[1]!.toLowerCase();
      yield key.contains('::') ? key : '$module::$key';
      i = variable.end - 1;
    }
  }

  String math(String raw) => _math(raw, 0, false).toString();
  bool condition(String raw) => _condition(raw, 0, false);

  static void _check(String raw, int depth) {
    if (depth > 16 || raw.length > 8192) {
      throw const FormatException('表达式超过 16 层或 8192 字');
    }
  }

  static String _bounded(String value) {
    if (value.length > _limit) throw const FormatException('表达式结果超过 2048 字');
    return value;
  }

  static int _quoteEnd(String raw, int start) {
    for (var at = start + 1; at < raw.length; at++) {
      if (raw[at] == '\\') {
        at++;
      } else if (raw[at] == raw[start]) {
        return at;
      }
    }
    throw const FormatException('表达式引号未闭合');
  }

  static int _close(String raw, int start) {
    var level = 1;
    for (var at = start + 1; at < raw.length; at++) {
      final char = raw[at];
      if (char == '"' || char == "'") {
        at = _quoteEnd(raw, at);
      } else if (char == '(') {
        if (++level > 16) throw const FormatException('括号嵌套超过 16 层');
      } else if (char == ')' && --level == 0) {
        return at;
      }
    }
    throw const FormatException('表达式括号未闭合');
  }

  static Iterable<int> _outside(String raw) sync* {
    for (var at = 0; at < raw.length; at++) {
      final char = raw[at];
      if (char == '(') {
        at = _close(raw, at);
      } else if (char == '"' || char == "'") {
        at = _quoteEnd(raw, at);
      } else if (char == ')') {
        throw const FormatException('表达式右括号多余');
      } else {
        yield at;
      }
    }
  }

  static List<String> _split(String raw, String separator) {
    final parts = <String>[];
    var start = 0;
    for (final at in _outside(raw)) {
      if (at < start || raw[at] != separator) continue;
      parts.add(raw.substring(start, at).trim());
      if (parts.length >= 64) throw const FormatException('表达式分项超过 64 个');
      start = at + 1;
      if (separator != ',' && raw.startsWith(separator, start)) start++;
    }
    parts.add(raw.substring(start).trim());
    if (parts.any((part) => part.isEmpty)) {
      throw const FormatException('表达式缺少参数');
    }
    return parts;
  }

  static void _checkKey(String name) {
    if (name.length > 138 || !_key.hasMatch(name)) {
      throw const FormatException('变量名格式无效');
    }
  }

  String _lookup(String name) {
    _checkKey(name);
    var key = name.toLowerCase();
    if (module.isNotEmpty) {
      if (key.startsWith('self::')) key = key.substring(6);
      if (!key.contains('::')) key = '${module.toLowerCase()}::$key';
    }
    final value = variables[key];
    if (value == null) throw ScriptMissingValue(key);
    return _bounded(value);
  }

  String _text(String raw, int depth, bool checkOnly, [String path = "text"]) {
    _check(raw, depth);
    final result = StringBuffer();
    for (var at = 0; at < raw.length;) {
      final char = raw[at];
      if (char == '"' || char == "'") {
        final end = _quoteEnd(raw, at);
        result.write(
          raw
              .substring(at + 1, end)
              .replaceAllMapped(
                RegExp(r'''\\(["'\\])'''),
                (match) => match[1]!,
              ),
        );
        at = end + 1;
      } else if (char == '@' || char == '%') {
        final (value, next) = _atom(raw, at, depth, checkOnly, "$path/$at");
        result.write(value);
        at = next;
      } else {
        result.write(char);
        at++;
      }
      if (result.length > _limit) throw const FormatException('表达式结果超过 2048 字');
    }
    return result.toString();
  }

  (String, int) _atom(
    String raw,
    int at,
    int depth,
    bool checkOnly, [
    String path = "atom",
  ]) {
    final lua = luaFunction.matchAsPrefix(raw, at);
    if (lua != null) {
      final end = _close(raw, lua.end - 1);
      final source = raw.substring(lua.end, end);
      final args = source.trim().isEmpty ? <String>[] : _split(source, ',');
      final owner = (lua[1] ?? module).toLowerCase();
      final key = jsonEncode([owner, lua[2], path]);
      if (!checkOnly && luaValues?.containsKey(key) == true)
        return (_bounded(luaValues![key]!), end + 1);
      final values = [
        for (final (index, arg) in args.indexed)
          _text(arg, depth + 1, checkOnly, "$path/lua/$index"),
      ];
      if (checkOnly) return ('', end + 1);
      throw ScriptPendingLua(owner, lua[2]!, values, key);
    }
    final current = _item.matchAsPrefix(raw, at);
    if (current != null) {
      if (!checkOnly && item == null) throw const FormatException('当前不在列表遍历中');
      return (item ?? '', current.end);
    }
    final variable = _variable.matchAsPrefix(raw, at);
    if (variable != null) {
      return (checkOnly ? '' : _lookup(variable[1]!), variable.end);
    }
    final group = _capture.matchAsPrefix(raw, at);
    if (group != null) {
      final index = int.tryParse(group[1]!);
      if (index == null || index > 99) throw const FormatException('捕获组超限');
      if (checkOnly) return ('', group.end);
      if (index >= captures.length) {
        if (legacyValues) return ('', group.end);
        throw FormatException('捕获组不存在：$index');
      }
      return (_bounded(captures[index] ?? ''), group.end);
    }
    final function = _function.matchAsPrefix(raw, at);
    if (function == null) throw const FormatException('变量或函数格式无效');
    final end = _close(raw, function.end - 1);
    final source = raw.substring(function.end, end).trim();
    final args = source.isEmpty ? <String>[] : _split(source, ',');
    final value = _call(
      function[1]!.toLowerCase(),
      args,
      depth + 1,
      checkOnly,
      path,
    );
    return (_bounded(value), end + 1);
  }

  String _call(
    String name,
    List<String> args,
    int depth,
    bool checkOnly,
    String path,
  ) {
    final (min, max) = switch (name) {
      'tick' => (0, 0),
      'line' || 'rawline' => (0, 2),
      'time' => (0, 1),
      'trim' ||
      'len' ||
      'char' ||
      'arbnum' ||
      'lower' ||
      'upper' ||
      'oppdir' ||
      'null' ||
      'var' ||
      'eval' ||
      'numitems' ||
      'itemcount' ||
      'int' => (1, 1),
      'item' ||
      'itemvalue' ||
      'delitem' ||
      'delnitem' ||
      'itemindex' ||
      'ismember' ||
      'pos' ||
      'mod' ||
      'div' ||
      'min' ||
      'match' ||
      'left' ||
      'right' ||
      'leftback' ||
      'rightback' ||
      'xright' => (2, 2),
      'replaceall' || 'replace' || 'copy' => (3, 3),
      'word' => (1, 3),
      'additem' || 'if' => (2, 3),
      'case' => (2, 64),
      'numwords' => (1, 2),
      'random' => (1, 2),
      'begins' => (2, 2),
      'concat' => (1, 64),
      _ => throw FormatException('未知表达式函数：%$name'),
    };
    if (args.length < min || args.length > max) {
      throw FormatException('%$name 参数数量无效');
    }
    if (name == 'line' || name == 'rawline') {
      if (args.length == 2 &&
          _text(args.last, depth, checkOnly, '$path/window').isNotEmpty) {
        throw const FormatException('原行取值仅支持当前会话');
      }
      if (args.isEmpty) {
        return checkOnly
            ? ''
            : name == 'line'
            ? line
            : rawLine ?? line;
      }
      final index = _math(args.first, depth, checkOnly, '$path/index');
      if (checkOnly) return '';
      if (index < BigInt.zero || index > BigInt.from(128))
        throw const FormatException('历史行序号须为0至128');
      if (index == BigInt.zero) return name == 'line' ? line : rawLine ?? line;
      if (index.toInt() > rawHistory.length) return '';
      final value = rawHistory[rawHistory.length - index.toInt()];
      return name == 'rawline' ? value : visibleText(value).trim();
    }
    if (name == 'random') {
      final first = _math(args.first, depth, checkOnly, "$path/0");
      final last = args.length == 1
          ? first - BigInt.one
          : _math(args.last, depth, checkOnly, "$path/${args.length - 1}");
      if (checkOnly) return '';
      final lower = args.length == 1 ? BigInt.zero : first;
      if (lower < BigInt.zero ||
          last < lower ||
          last > BigInt.from(2147483647)) {
        throw const FormatException('随机范围须在0至2147483647之间');
      }
      return (lower.toInt() + _random.nextInt((last - lower).toInt() + 1))
          .toString();
    }
    if (name == 'eval' || name == 'int') {
      return _math(args.first, depth, checkOnly, "$path/0").toString();
    }
    if (name == 'min' || name == 'div' || name == 'mod') {
      final left = _math(args.first, depth, checkOnly, "$path/0");
      final right = _math(
        args.last,
        depth,
        checkOnly,
        "$path/${args.length - 1}",
      );
      if (checkOnly) return '';
      if (name == 'min') return (left < right ? left : right).toString();
      if (right == BigInt.zero) throw const FormatException('除数不能为零');
      return (name == 'mod' ? left % right : left ~/ right).toString();
    }
    if (name == 'if' || name == 'case') {
      final selected = name == 'if'
          ? (_condition(args.first, depth, checkOnly, "$path/0") ? 1 : 2)
          : _math(args.first, depth, checkOnly, "$path/0").toInt();
      if (!checkOnly &&
          name == 'case' &&
          !legacyValues &&
          (selected < 1 || selected >= args.length)) {
        throw const FormatException('分支编号越界');
      }
      var result = '';
      for (var index = 1; index < args.length; index++) {
        final value = _text(
          args[index],
          depth,
          checkOnly || index != selected,
          "$path/$index",
        );
        if (index == selected) result = value;
      }
      return result;
    }
    if (name == 'match') {
      if (!const {'"%d"', "'%d'"}.contains(args.last)) {
        throw const FormatException('匹配函数仅支持固定的数字模式 "%d"');
      }
      final value = _text(args.first, depth, checkOnly, "$path/0");
      return _digits.matchAsPrefix(value)?.end == value.length ? '1' : '0';
    }
    if (name == 'time') {
      final pattern = args.isEmpty ? 'hh:nn:ss' : args.first;
      if (!const {
        'YYYY-MM-DD',
        'hh:nn:ss',
        'YYYY-MM-DD hh:nn:ss',
        'hh',
        'nn',
        'ss',
      }.contains(pattern)) {
        throw const FormatException('时间格式不支持');
      }
      if (checkOnly) return '';
      final now = DateTime.now().toIso8601String();
      return switch (pattern) {
        'YYYY-MM-DD' => now.substring(0, 10),
        'hh:nn:ss' => now.substring(11, 19),
        'hh' => now.substring(11, 13),
        'nn' => now.substring(14, 16),
        'ss' => now.substring(17, 19),
        _ => now.substring(0, 19).replaceFirst('T', ' '),
      };
    }
    if (name == 'char' && args.first != '32') {
      throw const FormatException('字符函数仅支持空格');
    }
    final values = <String>[];
    try {
      for (final (index, arg) in args.indexed) {
        if (name == 'additem' &&
            index == 1 &&
            _variable.firstMatch(arg)?.end == arg.length &&
            arg.startsWith('@')) {
          values.add(checkOnly ? '' : optionalText(arg) ?? '');
        } else {
          values.add(_text(arg, depth, checkOnly, "$path/$index"));
        }
      }
    } on ScriptMissingValue catch (error) {
      if (name == 'null') return '1';
      rethrow;
    }
    if (checkOnly) {
      if (name == 'var' && !args.first.contains(RegExp('[@%]'))) {
        _checkKey(values.first);
      }
      return '';
    }
    if (name == 'tick') return _ticks.elapsedMilliseconds.toString();
    final first = values.first;
    switch (name) {
      case 'begins':
        return first.startsWith(values[1]) ? '1' : '0';
      case 'oppdir':
        return scriptOpposites[first] ??
            (throw const FormatException('此方向没有对应的回程'));
      case 'len':
        return first.runes.length.toString();
      case 'char':
        return ' ';
      case 'arbnum':
        return _decimal(first);
      case 'itemindex':
        return (_items(first).indexOf(values[1]) + 1).toString();
      case 'ismember':
        return _items(values[1]).contains(first) ? '1' : '0';
      case 'delitem':
      case 'delnitem':
      case 'additem':
        final items = _items(values[1]);
        if (name == 'additem') {
          final index = values.length == 2
              ? items.length
              : _number(values[2]).toInt() - 1;
          if (index < 0 || index > items.length) {
            throw const FormatException('插入位置越界');
          }
          items.insert(index, first);
        } else if (name == 'delnitem') {
          final index = _number(first).toInt() - 1;
          if (index < 0 || index >= items.length) {
            throw const FormatException('删除位置越界');
          }
          items.removeAt(index);
        } else {
          items.remove(first);
        }
        return items.join('|');
      case 'var':
        return _lookup(first);
      case 'trim':
        return first.trim();
      case 'lower':
        return first.toLowerCase();
      case 'upper':
        return first.toUpperCase();
      case 'null':
        return first.isEmpty ? '1' : '0';
      case 'concat':
        return values.join();
      case 'pos':
        return (values[1].indexOf(first) + 1).toString();
      case 'left':
      case 'right':
      case 'leftback':
      case 'rightback':
      case 'copy':
      case 'xright':
        final width = _number(values.last).toInt();
        if (width < 0 || width > _limit) throw const FormatException('文字长度超限');
        final chars = first.runes;
        if (name == 'xright') {
          return first.padLeft(first.length + width - chars.length);
        }
        final start = name == 'copy' ? _number(values[1]).toInt() - 1 : 0;
        if (start < 0 || start > _limit) throw const FormatException('文字起点越界');
        final offset = (chars.length - width).clamp(0, _limit);
        return String.fromCharCodes(switch (name) {
          'left' => chars.take(width),
          'right' => chars.skip(offset),
          'leftback' => chars.take(offset),
          'rightback' => chars.skip(width),
          _ => chars.skip(start).take(width),
        });
      case 'replace':
      case 'replaceall':
        final from = values[1], to = values[2];
        if (from.isEmpty) throw const FormatException('替换目标不能为空');
        if (name == 'replace') return first.replaceFirst(from, to);
        if (to.length > from.length &&
            first.length +
                    from.allMatches(first).length * (to.length - from.length) >
                _limit) {
          throw const FormatException('替换结果超过 2048 字');
        }
        return first.replaceAll(from, to);
      default:
        final words = name == 'word' || name == 'numwords';
        final Pattern separator = !words
            ? '|'
            : values.length == max
            ? values.last
            : RegExp(r'\s+');
        if (separator == '') throw const FormatException('分隔符不能为空');
        final entries = _items(first, separator);
        if (name != 'item' && name != 'itemvalue' && name != 'word') {
          return entries.length.toString();
        }
        final index = name == 'word' && values.length == 1
            ? 1
            : _number(values[1]).toInt();
        if (index < 1 || index > entries.length) {
          if (legacyValues && name == 'word' && index > entries.length) {
            return '';
          }
          throw const FormatException('列表下标越界');
        }
        return entries[index - 1];
    }
  }

  static List<String> _items(String source, [Pattern separator = '|']) =>
      source.split(separator).where((entry) => entry.isNotEmpty).toList();

  static String _decimal(String raw) {
    // 原游戏奖励常把“点”作为数量后的单位，%x 捕获会连单位一起带入。
    // 只剥离末尾单位，保留其它非法文字继续走严格校验。
    final source = raw.trim().replaceFirst(RegExp(r'点$'), '');
    if (_integer.hasMatch(source)) return _number(source).toString();
    if (RegExp(r'^\d{1,3}(?:[,，]\d{3}){1,5}$').hasMatch(source)) {
      return _number(source.replaceAll(RegExp('[,，]'), '')).toString();
    }
    return chineseNumber(source).toString();
  }

  static BigInt _boundNumber(BigInt value) {
    if (value.abs() > _max) throw const FormatException('整数超出范围');
    return value;
  }

  static BigInt _number(String raw) {
    final value = raw.trim();
    if (value.length > 17 || !_integer.hasMatch(value)) {
      throw const FormatException('算式需要整数');
    }
    return _boundNumber(BigInt.parse(value, radix: 10));
  }

  BigInt _math(String raw, int depth, bool checkOnly, [String path = "math"]) {
    _check(raw, depth);
    var at = 0;
    void spaces() {
      while (at < raw.length && raw[at].trim().isEmpty) {
        at++;
      }
    }

    BigInt factor() {
      spaces();
      final negative = raw.startsWith('-', at);
      if (negative || raw.startsWith('+', at)) at++;
      spaces();
      BigInt value;
      if (raw.startsWith('(', at)) {
        final end = _close(raw, at);
        value = _math(
          raw.substring(at + 1, end),
          depth + 1,
          checkOnly,
          "$path/$at",
        );
        at = end + 1;
      } else if (raw.startsWith('@', at) || raw.startsWith('%', at)) {
        final (atom, next) = _atom(raw, at, depth, checkOnly, "$path/$at");
        value = checkOnly
            ? BigInt.one
            : legacyValues && atom.isEmpty
            ? BigInt.zero
            : _number(atom);
        at = next;
      } else {
        final digits = _digits.matchAsPrefix(raw, at);
        if (digits == null) throw const FormatException('算式缺少整数或变量');
        value = _number(digits[0]!);
        at = digits.end;
      }
      spaces();
      return negative ? -value : value;
    }

    BigInt term() {
      var value = factor();
      while (at < raw.length && '*/'.contains(raw[at])) {
        final operator = raw[at++];
        final operand = factor();
        if (checkOnly) continue;
        if (operator == '/' && operand == BigInt.zero) {
          throw const FormatException('除数不能为零');
        }
        value = _boundNumber(
          operator == '*' ? value * operand : value ~/ operand,
        );
      }
      return value;
    }

    var value = term();
    while (at < raw.length) {
      final operator = raw[at++];
      if (operator != '+' && operator != '-') {
        throw const FormatException('未知运算符');
      }
      final operand = term();
      if (!checkOnly) {
        value = _boundNumber(
          operator == '+' ? value + operand : value - operand,
        );
      }
    }
    return value;
  }

  static final _comparison = RegExp('<=|>=|<>|!=|==|=|<|>');
  bool _condition(
    String raw,
    int depth,
    bool checkOnly, [
    String path = "condition",
  ]) {
    _check(raw, depth);
    final source = raw.trim();
    for (final operator in ['|', '&']) {
      final parts = _split(source, operator);
      if (parts.length == 1) continue;
      final any = operator == '|';
      var result = !any;
      for (final (index, part) in parts.indexed) {
        final skip = checkOnly || result == any;
        final value = _condition(
          part,
          depth + 1,
          skip,
          "$path/$operator/$index",
        );
        if (!skip) result = value;
      }
      return result;
    }
    if (source.startsWith('(') && _close(source, 0) == source.length - 1) {
      return _condition(
        source.substring(1, source.length - 1),
        depth + 1,
        checkOnly,
        '$path/group',
      );
    }
    if (source.startsWith('!') && !source.startsWith('!=')) {
      return !_condition(
        source.substring(1),
        depth + 1,
        checkOnly,
        "$path/not",
      );
    }
    Match? comparison;
    for (final at in _outside(source)) {
      if (at < (comparison?.end ?? 0)) continue;
      final found = _comparison.matchAsPrefix(source, at);
      if (found == null) continue;
      if (comparison != null) throw const FormatException('条件中存在重复比较');
      comparison = found;
    }
    final left = source.substring(0, comparison?.start).trim();
    if (left.isEmpty) throw const FormatException('条件缺少左值');
    final first = _legacyText(left, depth, checkOnly, "$path/left");
    if (comparison == null) return first.isNotEmpty && first != '0';
    final right = source.substring(comparison.end).trim();
    if (right.isEmpty && comparison[0] != '=') {
      throw const FormatException('条件缺少右值');
    }
    final second = _legacyText(right, depth, checkOnly, "$path/right");
    if (checkOnly) return false;
    return switch (comparison[0]) {
      '=' || '==' => first == second,
      '<>' || '!=' => first != second,
      '>' => _number(first) > _number(second),
      '<' => _number(first) < _number(second),
      '>=' => _number(first) >= _number(second),
      _ => _number(first) <= _number(second),
    };
  }

  String _legacyText(
    String raw,
    int depth,
    bool checkOnly,
    String path,
  ) {
    try {
      return _text(raw, depth, checkOnly, path);
    } on ScriptMissingValue catch (error) {
      // Imported legacy callbacks often guard optional state with a numeric
      // condition before continuing their original command chain. A missing
      // value is zero for that comparison, while %null(...) still observes
      // the missing key through the normal lookup path.
      final key = error.variable.split('::').last;
      if (legacyValues &&
          !checkOnly &&
          (key.startsWith('rw.') ||
              key.startsWith('zt.') ||
              key.startsWith('hp.') ||
              key.startsWith('rden') ||
              key.startsWith('den'))) {
        return '0';
      }
      rethrow;
    }
  }
}

class ScriptMissingValue extends FormatException {
  ScriptMissingValue(this.variable) : super('变量未设置：$variable');
  final String variable;
}

class ScriptPendingLua extends FormatException {
  ScriptPendingLua(this.module, this.function, this.arguments, this.key)
    : super('扩展函数等待执行');
  final String module, function, key;
  final List<String> arguments;
}
