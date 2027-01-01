// [INPUT]: ZJ/ANSI 原文、AnsiRendition 字色状态与 Flutter 明暗主题。
// [OUTPUT]: 明暗主题的 16 色、扩展色和真彩富文本，保留正文指令和可见前缀。
// [POS]: 手机和 PC 共用富文本；按纯文本行号恢复原文，不重新拼接指令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/protocol/ansi_rendition.dart';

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
  AnsiRendition? rendition;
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
          backgroundColor: rendition == null
              ? null
              : _ansiBackground(rendition, brightness),
          fontWeight: rendition?.bold == true ? FontWeight.w700 : null,
          decoration: rendition?.underline == true || action != null
              ? TextDecoration.underline
              : null,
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
      final style = rendition ??= AnsiRendition();
      style.apply(sgr);
      color = _ansiColor(style, brightness, surface, fallback);
      if (style.reset) action = null;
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

// 标准色、亮色和 256 色表的前 16 项共用主题色。绿偏草绿，青偏天青。
const _lightAnsi = [
  Color(0xff554a40),
  Color(0xffb34035),
  Color(0xff266e21),
  Color(0xff875c00),
  Color(0xff3253b6),
  Color(0xff90318a),
  Color(0xff00667a),
  Color(0xff6e665b),
  Color(0xff716759),
  Color(0xffd01121),
  Color(0xff007300),
  Color(0xff905500),
  Color(0xff003cff),
  Color(0xffae008b),
  Color(0xff006987),
  Color(0xff60584d),
];
const _darkAnsi = [
  Color(0xffbdb4a4),
  Color(0xffef766c),
  Color(0xff73c856),
  Color(0xffd6b66a),
  Color(0xff86a6f9),
  Color(0xffd18dcd),
  Color(0xff40c5d8),
  Color(0xfff0e7d7),
  Color(0xffa49a8b),
  Color(0xffff6868),
  Color(0xff57f24b),
  Color(0xffffdb35),
  Color(0xff799bff),
  Color(0xffff79ed),
  Color(0xff00efff),
  Color(0xffffffff),
];

Color _ansiColor(
  AnsiRendition style,
  Brightness brightness,
  Color surface,
  Color fallback,
) {
  final rgb = style.rgb;
  if (rgb != null) {
    return _ensureContrast(Color(0xff000000 | rgb), surface, fallback);
  }
  final index = style.paletteIndex;
  if (index == null) return fallback;
  if (index < 16) {
    return (brightness == Brightness.dark ? _darkAnsi : _lightAnsi)[index];
  }
  return _ensureContrast(_extendedColor(index), surface, fallback);
}

Color? _ansiBackground(AnsiRendition style, Brightness brightness) {
  final rgb = style.backgroundRgb;
  if (rgb != null) return Color(0xff000000 | rgb);
  final index = style.backgroundPaletteIndex;
  if (index == null) return null;
  if (index < 16) {
    return (brightness == Brightness.dark ? _darkAnsi : _lightAnsi)[index];
  }
  return _extendedColor(index);
}

Color _extendedColor(int code) {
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
