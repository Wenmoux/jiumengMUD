// [INPUT]: ANSI SGR 的数字参数。
// [OUTPUT]: 高亮字色、索引色、真彩色、底色与闪烁标记。
// [POS]: 行终端、ZJ 标签、富文本和文字舆图共享 SGR 状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

class AnsiRendition {
  static final marker = RegExp(r'\x1b\[([0-9;]*)m');
  static String text(String source) =>
      source.contains('\x1b') ? source.replaceAll(marker, '') : source;

  String _blink = '';
  int? _basic, _index, _rgb;
  int? _backgroundBasic, _backgroundIndex, _backgroundRgb;
  bool _bright = false, _bold = false, _underline = false;
  bool _reset = false;
  bool get reset => _reset;

  int? get paletteIndex {
    final basic = _basic;
    if (basic == null) return _index;
    if (basic >= 90) return basic - 90 + 8;
    return basic - 30 + (_bright ? 8 : 0);
  }

  int? get rgb => _rgb;

  int? get backgroundPaletteIndex {
    final basic = _backgroundBasic;
    if (basic == null) return _backgroundIndex;
    if (basic >= 100) return basic - 100 + 8;
    return basic - 40;
  }

  int? get backgroundRgb => _backgroundRgb;
  bool get bold => _bold;
  bool get underline => _underline;
  bool get blink => _blink.isNotEmpty;

  String get _foreground {
    final rgb = _rgb;
    if (rgb != null) return '38;2;${rgb >> 16};${rgb >> 8 & 255};${rgb & 255}';
    if (_index != null) return '38;5;$_index';
    final index = paletteIndex;
    if (index == null) return '';
    return '${index < 8 ? 30 + index : 90 + index - 8}';
  }

  String? _escape;
  String get escape => _escape ??= _composeEscape();
  String get foregroundEscape {
    final foreground = _foreground;
    return foreground.isEmpty ? '\x1b[0m' : '\x1b[${foreground}m';
  }

  bool get marked =>
      _backgroundBasic != null ||
      _backgroundIndex != null ||
      _backgroundRgb != null ||
      _blink.isNotEmpty;
  bool get yellow => paletteIndex == 3 || paletteIndex == 11;

  void apply(String input) {
    _escape = null;
    _reset = false;
    final codes = input
        .split(';')
        .map((value) => int.tryParse(value) ?? 0)
        .toList();
    for (var i = 0; i < codes.length; i++) {
      final code = codes[i];
      if (code == 0) {
        _reset = true;
        _bright = _bold = _underline = false;
        _basic = _index = _rgb = null;
        _backgroundBasic = _backgroundIndex = _backgroundRgb = null;
        _blink = '';
      } else if (code == 1) {
        _bright = _bold = true;
      } else if (code == 2) {
        _bright = false;
      } else if (code == 4) {
        _underline = true;
      } else if (code == 22) {
        _bright = _bold = false;
      } else if (code == 24) {
        _underline = false;
      } else if (code == 5 || code == 6 || code == 25) {
        _blink = code == 25 ? '' : '$code';
      } else if (code == 39 ||
          code >= 30 && code <= 37 ||
          code >= 90 && code <= 97) {
        _basic = code == 39 ? null : code;
        _index = _rgb = null;
      } else if (code == 49 ||
          code >= 40 && code <= 47 ||
          code >= 100 && code <= 107) {
        _backgroundBasic = code == 49 ? null : code;
        _backgroundIndex = _backgroundRgb = null;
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
            .map((n) => n.clamp(0, 255));
        if (code == 38) {
          _basic = null;
          _index = mode == 5 ? values.single : null;
          _rgb = mode == 2
              ? values.reduce((rgb, value) => (rgb << 8) | value)
              : null;
        } else {
          _backgroundBasic = null;
          _backgroundIndex = mode == 5 ? values.single : null;
          _backgroundRgb = mode == 2
              ? values.reduce((rgb, value) => (rgb << 8) | value)
              : null;
        }
        i += count;
      }
    }
  }

  String _composeEscape() {
    final foreground = _foreground;
    final active = [
      if (_bold) '1',
      if (_underline) '4',
      if (_blink.isNotEmpty) _blink,
      if (foreground.isNotEmpty) foreground,
      if (backgroundEscape.isNotEmpty) backgroundEscape,
    ];
    return active.isEmpty ? '' : '\x1b[${active.join(';')}m';
  }

  String get backgroundEscape {
    final rgb = _backgroundRgb;
    if (rgb != null) {
      return '48;2;${rgb >> 16};${rgb >> 8 & 255};${rgb & 255}';
    }
    final index = _backgroundIndex;
    if (index != null) return '48;5;$index';
    return _backgroundBasic?.toString() ?? '';
  }
}
