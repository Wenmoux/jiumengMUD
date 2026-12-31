// [INPUT]: ANSI SGR 的数字参数。
// [OUTPUT]: 当前字色、底色、闪烁标记、仅字色与完整 SGR。
// [POS]: 行终端和文字舆图共读样式；其余文字字面保留。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

class AnsiRendition {
  static final marker = RegExp(r'\x1b\[([0-9;]*)m');
  static String text(String source) =>
      source.contains('\x1b') ? source.replaceAll(marker, '') : source;

  String _foreground = '', _background = '', _blink = '';
  String escape = '';
  String get foregroundEscape =>
      _foreground.isEmpty ? '\x1b[0m' : '\x1b[${_foreground}m';
  bool get marked => _background.isNotEmpty || _blink.isNotEmpty;
  bool get yellow => _foreground == '33' || _foreground == '93';

  void apply(String input) {
    final codes = input
        .split(';')
        .map((value) => int.tryParse(value) ?? 0)
        .toList();
    for (var i = 0; i < codes.length; i++) {
      final code = codes[i];
      if (code == 0) {
        _foreground = _background = _blink = '';
      } else if (code == 5 || code == 6 || code == 25) {
        _blink = code == 25 ? '' : '$code';
      } else if (code == 39 ||
          code >= 30 && code <= 37 ||
          code >= 90 && code <= 97) {
        _foreground = code == 39 ? '' : '$code';
      } else if (code == 49 ||
          code >= 40 && code <= 47 ||
          code >= 100 && code <= 107) {
        _background = code == 49 ? '' : '$code';
      } else if (code == 38 || code == 48) {
        if (++i >= codes.length) break;
        final mode = codes[i];
        final count = switch (mode) {
          5 => 1,
          2 => 3,
          _ => 0,
        };
        if (count == 0 || i + count >= codes.length) break;
        final values = codes
            .getRange(i + 1, i + count + 1)
            .map((n) => n.clamp(0, 255))
            .join(';');
        final color = '$code;$mode;$values';
        if (code == 38) {
          _foreground = color;
        } else {
          _background = color;
        }
        i += count;
      }
    }
    final active = [
      if (_blink.isNotEmpty) _blink,
      if (_foreground.isNotEmpty) _foreground,
      if (_background.isNotEmpty) _background,
    ];
    escape = active.isEmpty ? '' : '\x1b[${active.join(';')}m';
  }
}
