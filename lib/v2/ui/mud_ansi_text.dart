/*
 * [INPUT]: MudTerminalLine（含原始 ANSI 序列 raw 与纯文本 text）、主题色板和搜索词。
 * [OUTPUT]: 保留 ANSI 前景/背景/粗体/斜体/下划线并自动适配亮暗对比度的 TextSpan。
 * [POS]: 终端模式与江湖见闻共用的文本渲染层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'package:flutter/material.dart';

import '../terminal.dart';

class MudAnsiSpanBuilder {
  const MudAnsiSpanBuilder._();

  static final _sgrPattern = RegExp(r'\x1B\[([0-9;]*)m');
  static final _otherEscPattern = RegExp(
    r'\x1B(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*(?:\x07|\x1B\\))',
  );

  static TextSpan build(
    MudTerminalLine line, {
    required TextStyle baseStyle,
    required bool isDark,
    bool contrastBoost = true,
    String searchQuery = '',
    Color? highlightBg,
    Color? highlightFg,
  }) {
    final source = line.raw.isNotEmpty ? line.raw : line.text;
    if (!source.contains('\x1B')) {
      return _withSearchHighlight(
        line.text,
        baseStyle,
        searchQuery: searchQuery,
        highlightBg: highlightBg,
        highlightFg: highlightFg,
      );
    }

    final spans = <InlineSpan>[];
    Color? fg;
    Color? bg;
    var bold = false;
    var dim = false;
    var italic = false;
    var underline = false;
    var inverse = false;

    void emitSegment(String chunk) {
      final clean = chunk.replaceAll(_otherEscPattern, '');
      if (clean.isEmpty) return;
      Color? effectiveFg = fg;
      Color? effectiveBg = bg;
      if (inverse) {
        effectiveFg =
            bg ?? (isDark ? const Color(0xff141210) : const Color(0xfff5f0e6));
        effectiveBg = fg ?? baseStyle.color;
      }
      if (effectiveFg != null && contrastBoost && !isDark) {
        effectiveFg = _boostForLightPaper(effectiveFg);
      }
      if (dim) {
        effectiveFg = (effectiveFg ?? baseStyle.color ?? Colors.black)
            .withValues(alpha: 0.62);
      }
      final style = baseStyle.copyWith(
        color: effectiveFg ?? baseStyle.color,
        backgroundColor: effectiveBg,
        fontWeight: bold ? FontWeight.w700 : baseStyle.fontWeight,
        fontStyle: italic ? FontStyle.italic : baseStyle.fontStyle,
        decoration: underline ? TextDecoration.underline : baseStyle.decoration,
      );
      spans.add(
        _withSearchHighlight(
          clean,
          style,
          searchQuery: searchQuery,
          highlightBg: highlightBg,
          highlightFg: highlightFg,
        ),
      );
    }

    var cursor = 0;
    for (final match in _sgrPattern.allMatches(source)) {
      if (match.start > cursor) {
        emitSegment(source.substring(cursor, match.start));
      }
      cursor = match.end;
      final paramStr = match.group(1) ?? '';
      final codes = paramStr.isEmpty
          ? const [0]
          : [for (final part in paramStr.split(';')) int.tryParse(part) ?? 0];
      for (var i = 0; i < codes.length; i++) {
        final code = codes[i];
        switch (code) {
          case 0:
            fg = null;
            bg = null;
            bold = false;
            dim = false;
            italic = false;
            underline = false;
            inverse = false;
          case 1:
            bold = true;
          case 2:
            dim = true;
          case 3:
            italic = true;
          case 4:
            underline = true;
          case 7:
            inverse = true;
          case 22:
            bold = false;
            dim = false;
          case 23:
            italic = false;
          case 24:
            underline = false;
          case 27:
            inverse = false;
          case 39:
            fg = null;
          case 49:
            bg = null;
          case 38 || 48:
            final isFg = code == 38;
            if (i + 2 < codes.length && codes[i + 1] == 5) {
              final color = _xterm256(codes[i + 2]);
              if (isFg) {
                fg = color;
              } else {
                bg = color;
              }
              i += 2;
            } else if (i + 4 < codes.length && codes[i + 1] == 2) {
              final color = Color.fromARGB(
                255,
                codes[i + 2].clamp(0, 255),
                codes[i + 3].clamp(0, 255),
                codes[i + 4].clamp(0, 255),
              );
              if (isFg) {
                fg = color;
              } else {
                bg = color;
              }
              i += 4;
            }
          default:
            if (code >= 30 && code <= 37) {
              fg = _ansi16(code - 30, bright: bold, isDark: isDark);
            } else if (code >= 90 && code <= 97) {
              fg = _ansi16(code - 90, bright: true, isDark: isDark);
            } else if (code >= 40 && code <= 47) {
              bg = _ansi16(code - 40, bright: false, isDark: isDark);
            } else if (code >= 100 && code <= 107) {
              bg = _ansi16(code - 100, bright: true, isDark: isDark);
            }
        }
      }
    }
    if (cursor < source.length) {
      emitSegment(source.substring(cursor));
    }
    if (spans.isEmpty) {
      return TextSpan(text: line.text, style: baseStyle);
    }
    return TextSpan(style: baseStyle, children: spans);
  }

  static TextSpan _withSearchHighlight(
    String text,
    TextStyle style, {
    required String searchQuery,
    Color? highlightBg,
    Color? highlightFg,
  }) {
    final query = searchQuery.trim();
    if (query.isEmpty) return TextSpan(text: text, style: style);
    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    var start = 0;
    var index = lowerText.indexOf(lowerQuery, start);
    if (index < 0) return TextSpan(text: text, style: style);
    final children = <TextSpan>[];
    while (index >= 0) {
      if (index > start) {
        children.add(
          TextSpan(text: text.substring(start, index), style: style),
        );
      }
      children.add(
        TextSpan(
          text: text.substring(index, index + query.length),
          style: style.copyWith(
            backgroundColor: highlightBg ?? const Color(0xffe7c56b),
            color: highlightFg ?? const Color(0xff1e1b17),
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      start = index + query.length;
      index = lowerText.indexOf(lowerQuery, start);
    }
    if (start < text.length) {
      children.add(TextSpan(text: text.substring(start), style: style));
    }
    return TextSpan(children: children);
  }

  static Color _ansi16(
    int index, {
    required bool bright,
    required bool isDark,
  }) {
    if (isDark) {
      const darkNormal = [
        Color(0xff545049),
        Color(0xffd86b60),
        Color(0xff7ec48c),
        Color(0xffe0be6c),
        Color(0xff72a9db),
        Color(0xffc989d6),
        Color(0xff6ec6c2),
        Color(0xffe6dfd2),
      ];
      const darkBright = [
        Color(0xff8e8577),
        Color(0xffff8477),
        Color(0xff9ce6a6),
        Color(0xffffde86),
        Color(0xff92c6ff),
        Color(0xffe5a8f2),
        Color(0xff8be8e3),
        Color(0xffffffff),
      ];
      return (bright ? darkBright : darkNormal)[index.clamp(0, 7)];
    }
    const lightNormal = [
      Color(0xff2a2622),
      Color(0xffa93226),
      Color(0xff2e6f4e),
      Color(0xff8c6318),
      Color(0xff295d8f),
      Color(0xff7b3c8a),
      Color(0xff1f6f70),
      Color(0xff4a4339),
    ];
    const lightBright = [
      Color(0xff5b5347),
      Color(0xffc43d2f),
      Color(0xff247a51),
      Color(0xff9e6b12),
      Color(0xff2266a8),
      Color(0xff8f40a3),
      Color(0xff197a7c),
      Color(0xff2a2622),
    ];
    return (bright ? lightBright : lightNormal)[index.clamp(0, 7)];
  }

  static Color _boostForLightPaper(Color color) {
    final hsl = HSLColor.fromColor(color);
    if (hsl.lightness > 0.48) {
      return hsl.withLightness(0.36).toColor();
    }
    return color;
  }

  static Color _xterm256(int n) {
    final code = n.clamp(0, 255);
    if (code < 16) {
      return _ansi16(code % 8, bright: code >= 8, isDark: true);
    }
    if (code >= 232) {
      final level = 8 + (code - 232) * 10;
      return Color.fromARGB(255, level, level, level);
    }
    final idx = code - 16;
    const steps = [0, 95, 135, 175, 215, 255];
    final r = steps[(idx ~/ 36) % 6];
    final g = steps[(idx ~/ 6) % 6];
    final b = steps[idx % 6];
    return Color.fromARGB(255, r, g, b);
  }
}
