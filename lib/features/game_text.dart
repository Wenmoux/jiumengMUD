// [INPUT]: ZJ/ANSI MUD 消息原文与 Flutter 明暗主题。
// [OUTPUT]: 补足 SGR 对比度。支持替换可见前缀和限制行数，保留正文指令。
// [POS]: 手机和 PC 共用富文本；按纯文本行号恢复原文，不重新拼接指令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/models.dart';

/// 从整段富文本中截取对应纯文本的一行，保留 ANSI 颜色和 ZJ 指令。
String rawGameLine(String input, int targetLine) {
  var plainLine = 0;
  var rawStart = 0;
  var index = 0;
  while (index < input.length) {
    final control = gameTextControl.matchAsPrefix(input, index);
    if (control != null) {
      index = control.end;
      continue;
    }
    if (input.startsWith(r'$br#', index)) {
      if (plainLine == targetLine) {
        return input.substring(rawStart, index);
      }
      plainLine++;
      index += 4;
      rawStart = index;
      continue;
    }
    if (input.codeUnitAt(index) == 10) {
      if (plainLine == targetLine) {
        return input.substring(rawStart, index);
      }
      plainLine++;
      index++;
      rawStart = index;
      continue;
    }
    index++;
  }
  return plainLine == targetLine ? input.substring(rawStart) : '';
}

String gamePlainText(String input) => visibleText(input);

String visibleMUDText(String input) => visibleText(input);

TextSpan gameTextSpan(
  String input,
  Brightness brightness, {
  GestureRecognizer? Function(String)? link,
  TextSpan? leading,
  bool ansiOnly = false,
}) {
  if (!ansiOnly) input = normalizeGameColors(input);
  final fallback = brightness == Brightness.dark
      ? const Color(0xffe8e0d2)
      : const Color(0xff2a2622);
  final surface = brightness == Brightness.dark
      ? const Color(0xff2c2e26)
      : const Color(0xfff1ece0);
  final children = <InlineSpan>[?leading];
  var skip = leading?.toPlainText().length ?? 0;
  var color = fallback;
  var start = 0;
  GestureRecognizer? action;
  void emit(int end) {
    if (end <= start) return;
    final raw = input.substring(start, end);
    final visible = ansiOnly ? raw : raw.replaceAll(r'$br#', '\n');
    if (skip >= visible.length) {
      skip -= visible.length;
      return;
    }
    children.add(
      TextSpan(
        text: visible.substring(skip),
        recognizer: action,
        style: TextStyle(
          color: color,
          decoration: action == null ? null : TextDecoration.underline,
        ),
      ),
    );
    skip = 0;
  }

  for (final match in (ansiOnly ? _ansiOnlySgr : gameTextControl).allMatches(
    input,
  )) {
    emit(match.start);
    final sgr = match.namedGroup('sgr');
    final target = ansiOnly ? null : match.namedGroup('link');
    if (sgr != null) {
      color = _ensureContrast(
        _ansiColor(sgr, fallback, color, brightness),
        surface,
        fallback,
      );
      if (sgr.isEmpty ||
          sgr.split(';').contains('0') &&
              !sgr.startsWith('38;') &&
              !sgr.startsWith('48;')) {
        action = null;
      }
    } else if (target != null) {
      final command = target.startsWith('cmds:')
          ? target.substring(5).replaceAll(gameTextControl, '').trim()
          : '';
      action = command.isEmpty || _invalidCommand.hasMatch(command)
          ? null
          : link?.call(command);
    }
    start = match.end;
  }
  emit(input.length);
  return TextSpan(children: children);
}

final _invalidCommand = RegExp(r'[\x00-\x1f\x7f]');
final _ansiOnlySgr = RegExp(r'\x1b\[(?<sgr>[0-9;]*)m');

class GameRichText extends StatefulWidget {
  const GameRichText(
    this.text, {
    super.key,
    this.onCommand,
    this.style,
    this.softWrap = true,
    this.selectable = true,
    this.textAlign,
    this.leading,
    this.maxLines,
    this.ansiOnly = false,
  });

  final String text;
  final ValueChanged<String>? onCommand;
  final TextStyle? style;
  final bool softWrap, selectable;
  final TextAlign? textAlign;
  final TextSpan? leading;
  final int? maxLines;
  final bool ansiOnly;

  @override
  State<GameRichText> createState() => _GameRichTextState();
}

class _GameRichTextState extends State<GameRichText> {
  final _links = <String, TapGestureRecognizer>{};

  void _clearLinks() {
    for (final recognizer in _links.values) {
      recognizer.dispose();
    }
    _links.clear();
  }

  @override
  void didUpdateWidget(GameRichText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || widget.onCommand == null) {
      _clearLinks();
    }
  }

  @override
  void dispose() {
    _clearLinks();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final span = gameTextSpan(
      widget.text,
      Theme.of(context).brightness,
      leading: widget.leading,
      ansiOnly: widget.ansiOnly,
      link: widget.onCommand == null
          ? null
          : (command) => _links.putIfAbsent(
              command,
              () =>
                  TapGestureRecognizer()
                    ..onTap = () => widget.onCommand?.call(command),
            ),
    );
    return widget.selectable && _links.isEmpty
        ? SelectableText.rich(
            span,
            style: widget.style,
            textAlign: widget.textAlign,
            maxLines: widget.maxLines,
          )
        : Text.rich(
            span,
            style: widget.style,
            softWrap: widget.softWrap,
            textAlign: widget.textAlign,
            maxLines: widget.maxLines,
            overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
          );
  }
}

Color _ansiColor(
  String sequence,
  Color fallback,
  Color previous,
  Brightness brightness,
) {
  final codes = sequence
      .split(';')
      .map((code) => int.tryParse(code) ?? 0)
      .toList();
  if (codes.length >= 5 && codes[1] == 2) {
    return Color.fromARGB(
      255,
      codes[2].clamp(0, 255),
      codes[3].clamp(0, 255),
      codes[4].clamp(0, 255),
    );
  }
  if (codes.length >= 3 && codes[1] == 5) {
    return _ansiPalette(codes[2], brightness);
  }
  if (codes.contains(0) || codes.contains(39)) return fallback;
  final code = codes.last;
  const lightNormal = [
    Color(0xff554a40),
    Color(0xffb34035),
    Color(0xff39724f),
    Color(0xff94702c),
    Color(0xff38668c),
    Color(0xff845285),
    Color(0xff387a7a),
    Color(0xffbdb4a4),
  ];
  const bright = [
    Color(0xff857568),
    Color(0xffd85b4d),
    Color(0xff57936a),
    Color(0xffb99146),
    Color(0xff5886ae),
    Color(0xffa26ca1),
    Color(0xff53a0a0),
    Color(0xfff0e7d7),
  ];
  const darkNormal = [
    Color(0xffbdb4a4),
    Color(0xffef766c),
    Color(0xff83c693),
    Color(0xffd6b66a),
    Color(0xff80b1d8),
    Color(0xffc493c4),
    Color(0xff80c6c6),
    Color(0xfff0e7d7),
  ];
  if (code >= 30 && code <= 37) {
    return brightness == Brightness.dark
        ? darkNormal[code - 30]
        : lightNormal[code - 30];
  }
  if (code >= 90 && code <= 97) return bright[code - 90];
  return previous;
}

Color _ansiPalette(int code, Brightness brightness) {
  if (code < 0 || code > 255) {
    return brightness == Brightness.dark
        ? const Color(0xffe8e0d2)
        : const Color(0xff2a2622);
  }
  const base = [
    0xff000000,
    0xffaa0000,
    0xff00aa00,
    0xffaa5500,
    0xff0000aa,
    0xffaa00aa,
    0xff00aaaa,
    0xffaaaaaa,
    0xff555555,
    0xffff5555,
    0xff55ff55,
    0xffffff55,
    0xff5555ff,
    0xffff55ff,
    0xff55ffff,
    0xffffffff,
  ];
  if (code < 16) return Color(base[code]);
  if (code < 232) {
    final n = code - 16;
    int channel(int digit) => digit == 0 ? 0 : 55 + digit * 40;
    return Color.fromARGB(
      255,
      channel(n ~/ 36),
      channel(n ~/ 6 % 6),
      channel(n % 6),
    );
  }
  final gray = 8 + (code - 232) * 10;
  return Color.fromARGB(255, gray, gray, gray);
}

Color _ensureContrast(Color foreground, Color surface, Color fallback) {
  if (foreground == fallback) return foreground;
  final background = surface.computeLuminance();
  bool readable(Color color) {
    final ink = color.computeLuminance();
    return (math.max(ink, background) + .05) /
            (math.min(ink, background) + .05) >=
        4.5;
  }

  if (readable(foreground)) return foreground;
  // 向正文颜色靠拢，尽量保留区服原来的颜色区别。
  var low = 0.0;
  var high = 1.0;
  for (var step = 0; step < 8; step++) {
    final mix = (low + high) / 2;
    if (readable(Color.lerp(foreground, fallback, mix)!)) {
      high = mix;
    } else {
      low = mix;
    }
  }
  return Color.lerp(foreground, fallback, high)!;
}
