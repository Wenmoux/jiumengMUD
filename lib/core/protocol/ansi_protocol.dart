// [INPUT]: ANSI MUD 字节、选定字符集和终端控制字符。
// [OUTPUT]: UTF-8、GBK 和 Latin-1 字节流、终端字符列宽与有界预览。
// [POS]: CRLF 提交原行，独立 CR 在下一次写字时覆写。其余控制串被完整丢弃。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import 'package:enough_convert/gbk.dart';

import '../models.dart';
import 'game_protocol.dart' show GameProtocol;
import 'ansi_rendition.dart';

enum AnsiEncoding { auto, utf8, gbk, latin1 }

class AnsiProtocol implements GameProtocol {
  @override
  String get id => 'ansi';
  @override
  List<GameEvent> decode(String text) => [GameEvent(EventKind.text, text)];
  @override
  String encodeCommand(String command, {required String lineEnding}) =>
      '$command$lineEnding';
}

class AnsiByteDecoder {
  AnsiByteDecoder(this.encoding) {
    _reset();
  }
  AnsiEncoding encoding;
  late Sink<List<int>> _sink;
  final _output = StringBuffer();
  void _reset() {
    final decoder = switch (encoding) {
      AnsiEncoding.gbk => const GbkDecoder(allowInvalid: true),
      AnsiEncoding.latin1 => latin1.decoder,
      _ => const Utf8Decoder(allowMalformed: true),
    };
    _sink = decoder.startChunkedConversion(
      StringConversionSink.fromStringSink(_output),
    );
  }

  String add(List<int> bytes) {
    _output.clear();
    _sink.add(bytes);
    return _output.toString();
  }

  void clear() {
    _output.clear();
    _reset();
  }

  void setEncoding(AnsiEncoding value) {
    encoding = value == AnsiEncoding.auto ? AnsiEncoding.utf8 : value;
    _reset();
  }

  static List<int> encode(String input, AnsiEncoding encoding) {
    if (encoding == AnsiEncoding.latin1) {
      if (input.codeUnits.any((unit) => unit > 255)) {
        throw const FormatException('Latin-1 无法表示输入');
      }
      return latin1.encode(input);
    }
    if (encoding != AnsiEncoding.gbk) return utf8.encode(input);
    final bytes = gbk.encode(input);
    if (gbk.decode(bytes, allowInvalid: true) != input) {
      throw const FormatException('GBK 无法表示输入');
    }
    return bytes;
  }
}

typedef AnsiTerminalLine = ({String display, String? logical});

class AnsiTerminalBuffer {
  static const maxColumns = 4096;
  static const maxLineUnits = 1024 * 1024;
  static const lineLimitReason =
      'ANSI 单行超过 $maxLineUnits 个 UTF-16 单元（含颜色标记），仅显示前缀，已撤销本行操作。';
  static const maxControlLength = 256;
  static const controlLifetime = Duration(seconds: 2);
  final _runes = <int>[];
  final _styles = <(int, String)>[];
  String _control = '';
  String _kind = '';
  bool _stringEscape = false;
  DateTime? _controlStarted;
  final _style = AnsiRendition();
  int _columns = 0;
  int _units = 0;
  bool _discarding = false;
  bool _displayChanged = false;
  int widestColumn = 0;
  bool _pendingCarriageReturn = false;

  bool get hasExtendedLine => _discarding || _runes.length > maxColumns;
  bool get displayChanged => _displayChanged;
  bool get hasText => _runes.isNotEmpty;
  bool get canEndRecord => !_discarding && _kind.isEmpty;

  String get current =>
      _render(_runes.length > maxColumns ? maxColumns : _runes.length);

  String _render(int end) {
    if (_styles.isEmpty) return String.fromCharCodes(_runes, 0, end);
    final result = StringBuffer();
    var start = 0, active = false;
    for (final (at, sgr) in _styles) {
      if (at >= end) break;
      result.write(String.fromCharCodes(_runes, start, at));
      if (active) result.write('\x1b[0m');
      result.write(sgr);
      active = sgr.isNotEmpty;
      start = at;
    }
    result.write(String.fromCharCodes(_runes, start, end));
    return result.toString();
  }

  List<String> push(String input, {DateTime? now, StringBuffer? plainOutput}) =>
      [
        for (final line in pushLines(input, now: now, plainOutput: plainOutput))
          if (line.logical == null)
            throw const FormatException(lineLimitReason)
          else
            line.display,
      ];

  List<AnsiTerminalLine> pushLines(
    String input, {
    DateTime? now,
    StringBuffer? plainOutput,
  }) {
    _displayChanged = false;
    final time = now ?? DateTime.now();
    if (_controlStarted != null &&
        time.difference(_controlStarted!) > controlLifetime) {
      _endControl();
    }
    final lines = <AnsiTerminalLine>[];
    for (final rune in input.runes) {
      if (_kind.isNotEmpty) {
        _consumeControl(rune, time);
        continue;
      }
      switch (rune) {
        case 0x1b:
          _kind = 'escape';
          _controlStarted = time;
          continue;
        case 0x90 || 0x98 || 0x9d || 0x9e || 0x9f:
          _kind = 'string';
          _controlStarted = null;
          continue;
        case 0x9b:
          _kind = 'csi';
          _controlStarted = time;
          continue;
      }
      if (_discarding) {
        if (rune == 0x0a) _resetLine();
        continue;
      }
      if (plainOutput != null &&
          (rune >= 0x20 && !(rune >= 0x7f && rune < 0xa0) ||
              rune >= 8 && rune <= 13)) {
        plainOutput.writeCharCode(rune);
      }
      switch (rune) {
        case 0x0a:
          final display = current;
          lines.add((
            display: display,
            logical: hasExtendedLine ? _render(_runes.length) : display,
          ));
          _resetLine();
        case 0x0d:
          // 等待下一字符，避免把 CRLF 中的 CR 当作清行。
          _pendingCarriageReturn = true;
        case 0x08:
          if (_runes.isNotEmpty) {
            final removed = _runes.removeLast();
            if (_runes.length < maxColumns) _displayChanged = true;
            _columns -= cellWidth(removed);
            _units -= removed > 0xffff ? 2 : 1;
            if (_styles.isNotEmpty && _styles.last.$1 == _runes.length) {
              _units -= _styles.removeLast().$2.length;
              if (_styles.isNotEmpty && _styles.last.$2.isNotEmpty) _units -= 4;
            }
          }
        case 0x09:
          if (_pendingCarriageReturn) _resetLine();
          final count = 8 - _columns % 8;
          for (var i = 0; i < count && !_discarding; i++) {
            _put(0x20);
          }
        default:
          if (rune >= 0x20 && !(rune >= 0x7f && rune < 0xa0)) {
            _put(rune);
          }
      }
      if (_discarding) {
        _displayChanged = true;
        lines.add((display: current, logical: null));
        _runes.clear();
        _styles.clear();
      }
    }
    return lines;
  }

  void _put(int rune) {
    if (_pendingCarriageReturn) _resetLine();
    final sgr = _style.escape;
    final previous = _styles.isEmpty ? '' : _styles.last.$2;
    _units += rune > 0xffff ? 2 : 1;
    if (previous != sgr) _units += sgr.length + (previous.isEmpty ? 0 : 4);
    if (_units > maxLineUnits) {
      _discarding = true;
      return;
    }
    if (previous != sgr) {
      _styles.add((_runes.length, sgr));
    }
    if (_runes.length < maxColumns) _displayChanged = true;
    _runes.add(rune);
    _columns += cellWidth(rune);
    if (_runes.length <= maxColumns && _columns > widestColumn)
      widestColumn = _columns;
  }

  static int cellWidth(int rune) {
    return rune >= 0x1100 &&
            (rune <= 0x115f ||
                rune >= 0x2e80 && rune <= 0xa4cf ||
                rune >= 0xac00 && rune <= 0xd7a3 ||
                rune >= 0xf900 && rune <= 0xfaff ||
                rune >= 0xff01 && rune <= 0xff60 ||
                rune >= 0x1f300)
        ? 2
        : 1;
  }

  void _consumeControl(int rune, DateTime time) {
    if (_kind == 'escape') {
      _kind = switch (rune) {
        0x5b => 'csi',
        0x5d || 0x50 || 0x58 || 0x5e || 0x5f => 'string',
        >= 0x20 && <= 0x2f => 'intermediate',
        _ => '',
      };
      if (_kind == 'string')
        _controlStarted = null; // 字符串到 BEL/ST 才结束，分片延迟不会释放内部文字。
      if (_kind.isEmpty) _endControl();
      return;
    }
    if (_kind == 'string') {
      if (rune == 7 || rune == 0x9c || _stringEscape && rune == 0x5c) {
        _endControl();
      } else {
        _stringEscape = rune == 0x1b;
      }
      return;
    }
    if (_kind == 'discard') {
      if (rune >= 0x40 && rune <= 0x7e) _endControl();
      return;
    }
    if (rune == 0x1b) {
      _endControl();
      _kind = 'escape';
      _controlStarted = time;
      return;
    }
    if (rune >= 0x40 && rune <= 0x7e) {
      if (_kind == 'csi' &&
          rune == 0x6d &&
          RegExp(r'^[0-9;]*$').hasMatch(_control)) {
        _style.apply(_control);
      }
      _endControl();
      return;
    }
    if (_control.length < maxControlLength) {
      _control += String.fromCharCode(rune);
    } else {
      _control = '';
      _kind = 'discard';
    }
  }

  void _endControl() {
    _control = _kind = '';
    _stringEscape = false;
    _controlStarted = null;
  }

  void finishInput() {
    // 长行只能由线路换行或覆写结束，客户端发令不能把半行变成下一条回执。
    if (!hasExtendedLine) _resetLine();
  }

  void _resetLine() {
    _displayChanged = true;
    _runes.clear();
    _styles.clear();
    _columns = _units = 0;
    _discarding = false;
    _pendingCarriageReturn = false;
  }

  void clear() {
    _resetLine();
    _style.apply('0');
    widestColumn = 0;
    _endControl();
  }
}
