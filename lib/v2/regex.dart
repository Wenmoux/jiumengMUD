/*
 * [INPUT]: 用户区服 JSON、插件和自动化提供的正则字符串。
 * [OUTPUT]: 兼容 MUD 配置常用内联标志的 Dart RegExp 构造器。
 * [POS]: 配置正则的统一编译边界，避免各模块分别解释同一套语法。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

RegExp compileMudRegExp(
  String pattern, {
  bool multiLine = false,
  bool caseSensitive = true,
  bool dotAll = false,
}) {
  var source = pattern;
  var inlineMultiLine = false;
  var inlineCaseInsensitive = false;
  var inlineDotAll = false;
  final flags = RegExp(r'^\(\?([ims]+)\)').firstMatch(source);
  if (flags != null) {
    final value = flags.group(1)!;
    inlineMultiLine = value.contains('m');
    inlineCaseInsensitive = value.contains('i');
    inlineDotAll = value.contains('s');
    source = source.substring(flags.end);
  }
  return RegExp(
    source,
    multiLine: multiLine || inlineMultiLine,
    caseSensitive: caseSensitive && !inlineCaseInsensitive,
    dotAll: dotAll || inlineDotAll,
  );
}
