// [INPUT]: 以中文数字表达的非负整数。
// [OUTPUT]: 分节校验十、百、千、万和亿，返回整数。
// [POS]: 背包数量与脚本数字转换共用解析。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

int chineseNumber(String raw) {
  final source = raw.replaceAll('〇', '零').replaceAll('两', '二');
  const digits = '零一二三四五六七八九';
  const units = {'十': 10, '百': 100, '千': 1000, '万': 10000, '亿': 100000000};
  const invalid = FormatException('数字格式无效');
  if (source.isEmpty || source.length > 32) throw invalid;
  final tokens = source.split('');
  if (tokens.every(digits.contains)) {
    if (tokens.length > 17) throw invalid;
    final value = int.tryParse(tokens.map(digits.indexOf).join());
    if (value == null || value > 9007199254740991) throw invalid;
    return value;
  }
  var total = 0, part = 0, digit = 0, previous = 10000, section = 1000000000;
  for (final token in tokens) {
    final found = digits.indexOf(token);
    if (found >= 0) {
      if (digit != 0) throw invalid;
      digit = found;
      continue;
    }
    final unit = units[token];
    if (unit == null) throw invalid;
    if (unit < 10000) {
      // Chinese MUD rewards may omit the leading 一 in a tens group:
      // 九百十八 == 918. Keep other implicit digits invalid.
      if (unit >= previous || digit == 0 && unit != 10) {
        throw invalid;
      }
      part += (digit == 0 ? 1 : digit) * unit;
      previous = unit;
    } else {
      if (unit >= section || part + digit == 0) throw invalid;
      total += (part + digit) * unit;
      part = 0;
      previous = 10000;
      section = unit;
    }
    digit = 0;
  }
  return total + part + digit;
}
