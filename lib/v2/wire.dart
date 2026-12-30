/*
 * [INPUT]: 原始 TCP/WebSocket 字节、区服协议配置与文本解码器。
 * [OUTPUT]: Telnet、GMCP、ZJ 和普通文本的统一协议帧与 MudEvent。
 * [POS]: 传输层和会话层之间的协议边界。它过滤控制字节并把结构化数据映射到快照模型。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:convert';
import 'dart:typed_data';

import 'decoder.dart';
import 'events.dart';
import 'protocol.dart';
import 'regex.dart';
import 'terminal.dart';

part 'wire_mapper.dart';

enum MudWireFrameKind { text, zj, gmcp, telnet }

String _mudWireDisplayText(Iterable<MudEvent> events) {
  return events
      .where(
        (event) =>
            event.kind == MudEventKind.text ||
            event.kind == MudEventKind.unknown ||
            event.kind == MudEventKind.prompt,
      )
      .map((event) => event.text)
      .where((text) => text.isNotEmpty)
      .join('\n');
}

String _mudWireEventText(Iterable<MudEvent> events) {
  return events
      .map((event) => event.text)
      .where((text) => text.isNotEmpty)
      .join('\n');
}

class MudWireFrame {
  const MudWireFrame({
    required this.kind,
    required this.text,
    this.cleanText = '',
    this.events = const [],
    this.displayText = '',
    this.responses = const [],
    this.receivedAt,
  });

  final MudWireFrameKind kind;
  final String text;
  final String cleanText;
  final List<MudEvent> events;
  final String displayText;
  final List<Uint8List> responses;
  final DateTime? receivedAt;

  MudWireFrame withResponses(List<Uint8List> nextResponses) {
    return MudWireFrame(
      kind: kind,
      text: text,
      cleanText: cleanText,
      events: events,
      displayText: displayText,
      responses: List.unmodifiable(nextResponses),
      receivedAt: receivedAt,
    );
  }
}

class MudWireParser {
  MudWireParser(this.profile)
    : _decoder = MudIncrementalTextDecoder(decoderFor(profile.encoding));

  static const _iac = 255;
  static const _will = 251;
  static const _wont = 252;
  static const _do = 253;
  static const _dont = 254;
  static const _sb = 250;
  static const _se = 240;
  static const _gmcp = 201;

  final MudServerProfile profile;
  final MudIncrementalTextDecoder _decoder;
  final _pendingBytes = <int>[];
  final _textFramer = _MudWireTextFramer();

  List<MudWireFrame> push(Uint8List bytes, {DateTime? receivedAt}) {
    if (bytes.isEmpty) return const [];
    final now = receivedAt ?? DateTime.now();
    _pendingBytes.addAll(bytes);
    final plain = <int>[];
    final responses = <Uint8List>[];
    final frames = <MudWireFrame>[];
    var index = 0;

    void addGenerated(List<MudWireFrame> generated) {
      if (generated.isEmpty) return;
      if (responses.isNotEmpty) {
        generated[0] = generated.first.withResponses([
          ...responses,
          ...generated.first.responses,
        ]);
        responses.clear();
      }
      frames.addAll(generated);
    }

    void flushPlain() {
      if (plain.isEmpty) return;
      final text = _decoder.add(Uint8List.fromList(plain));
      plain.clear();
      addGenerated(
        _textFramer.push(
          text,
          protocol: profile.protocol,
          profile: profile,
          receivedAt: now,
        ),
      );
    }

    while (index < _pendingBytes.length) {
      final value = _pendingBytes[index];
      if (value != _iac) {
        plain.add(value);
        index++;
        continue;
      }
      if (index + 1 >= _pendingBytes.length) break;
      final command = _pendingBytes[index + 1];
      if (command == _iac) {
        plain.add(_iac);
        index += 2;
        continue;
      }
      if (command == _sb) {
        final end = _findSubNegotiationEnd(index + 2);
        if (end < 0) break;
        flushPlain();
        final payload = _pendingBytes.sublist(index + 2, end);
        final gmcp = _gmcpFrame(payload, now);
        if (gmcp != null) addGenerated([gmcp]);
        index = end + 2;
        continue;
      }
      if (command == _will ||
          command == _wont ||
          command == _do ||
          command == _dont) {
        if (index + 2 >= _pendingBytes.length) break;
        flushPlain();
        final option = _pendingBytes[index + 2];
        final response = _negotiationResponse(command, option);
        if (response != null) responses.add(response);
        index += 3;
        continue;
      }
      flushPlain();
      index += 2;
    }

    flushPlain();
    if (responses.isNotEmpty) {
      frames.add(
        MudWireFrame(
          kind: MudWireFrameKind.telnet,
          text: '',
          cleanText: '',
          responses: List.unmodifiable(responses),
          receivedAt: now,
        ),
      );
    }
    final remaining = _pendingBytes.sublist(index);
    _pendingBytes
      ..clear()
      ..addAll(remaining);
    return List.unmodifiable(frames);
  }

  /// Flushes a decoder and text framer when a connection closes.
  ///
  /// A server can close immediately after sending a prompt without a newline.
  /// The final partial character and prompt must still reach the snapshot.
  List<MudWireFrame> finish({DateTime? receivedAt}) {
    final now = receivedAt ?? DateTime.now();
    final frames = <MudWireFrame>[];
    final text = _decoder.finish();
    if (text.isNotEmpty) {
      frames.addAll(
        _textFramer.push(
          text,
          protocol: profile.protocol,
          profile: profile,
          receivedAt: now,
        ),
      );
    }
    frames.addAll(_textFramer.finish(profile: profile, receivedAt: now));
    _pendingBytes.clear();
    return List.unmodifiable(frames);
  }

  void reset() {
    _pendingBytes.clear();
    _textFramer.reset();
    _decoder.reset();
  }

  int _findSubNegotiationEnd(int start) {
    for (var index = start; index + 1 < _pendingBytes.length; index++) {
      if (_pendingBytes[index] == _iac && _pendingBytes[index + 1] == _se) {
        return index;
      }
    }
    return -1;
  }

  Uint8List? _negotiationResponse(int command, int option) {
    if (option == _gmcp && command == _will) {
      return Uint8List.fromList([_iac, _do, _gmcp]);
    }
    if (option == _gmcp && command == _do) {
      return Uint8List.fromList([_iac, _will, _gmcp]);
    }
    if (command == _will) {
      return Uint8List.fromList([_iac, _dont, option]);
    }
    if (command == _do) {
      return Uint8List.fromList([_iac, _wont, option]);
    }
    return null;
  }

  MudWireFrame? _gmcpFrame(List<int> payload, DateTime receivedAt) {
    if (payload.isEmpty || payload.first != _gmcp) return null;
    final raw = utf8.decode(
      _unescapeSubNegotiation(payload.sublist(1)),
      allowMalformed: true,
    );
    final events = MudProtocolEventMapper.fromGmcp(raw, receivedAt: receivedAt);
    return MudWireFrame(
      kind: MudWireFrameKind.gmcp,
      text: raw,
      cleanText: _mudWireEventText(events),
      events: events,
      displayText: _mudWireDisplayText(events),
      receivedAt: receivedAt,
    );
  }

  List<int> _unescapeSubNegotiation(List<int> values) {
    final result = <int>[];
    for (var index = 0; index < values.length; index++) {
      result.add(values[index]);
      if (values[index] == _iac &&
          index + 1 < values.length &&
          values[index + 1] == _iac) {
        index++;
      }
    }
    return result;
  }
}

class _MudWireTextFramer {
  String _pending = '';

  List<MudWireFrame> push(
    String text, {
    required MudProtocol protocol,
    required MudServerProfile profile,
    required DateTime receivedAt,
  }) {
    if (text.isEmpty) return const [];
    _pending += text;
    final frames = <MudWireFrame>[];
    while (_pending.isNotEmpty) {
      final jsonStart = _firstNonWhitespace(_pending);
      if (protocol != MudProtocol.ansi &&
          jsonStart > 0 &&
          _looksLikeJson(_pending)) {
        _pending = _pending.substring(jsonStart);
        continue;
      }
      if (protocol != MudProtocol.ansi &&
          jsonStart == 0 &&
          _looksLikeJson(_pending)) {
        final length = _jsonLength(_pending);
        if (length == null) {
          final newline = _pending.indexOf('\n');
          if (newline < 0) break;
        } else {
          final jsonText = _pending.substring(0, length);
          _pending = _pending.substring(length);
          frames.add(_structuredFrame(jsonText, receivedAt));
          continue;
        }
      }

      final newline = _pending.indexOf('\n');
      final marker = _nextZjMarker(_pending);
      if (marker > 0 && (newline < 0 || marker < newline)) {
        final prefix = _pending.substring(0, marker);
        _pending = _pending.substring(marker);
        if (prefix.isNotEmpty) frames.add(_textFrame(prefix, receivedAt));
        continue;
      }
      if (newline >= 0) {
        final line = _pending.substring(0, newline);
        _pending = _pending.substring(newline + 1);
        if (line.isNotEmpty) {
          frames.add(_textFrame('$line\n', receivedAt));
        }
        continue;
      }

      final isZjFrame = RegExp(r'^\x1b\d{3}').hasMatch(_pending);
      if (isZjFrame ||
          protocol == MudProtocol.ansi ||
          !_looksLikeJson(_pending)) {
        frames.add(_frameForText(_pending, protocol, profile, receivedAt));
        _pending = '';
      }
      break;
    }
    return frames;
  }

  List<MudWireFrame> finish({
    required MudServerProfile profile,
    required DateTime receivedAt,
  }) {
    if (_pending.isEmpty) return const [];
    final value = _pending;
    _pending = '';
    return [_frameForText(value, profile.protocol, profile, receivedAt)];
  }

  void reset() => _pending = '';

  int _firstNonWhitespace(String value) {
    for (var index = 0; index < value.length; index++) {
      if (value[index].trim().isNotEmpty) return index;
    }
    return value.length;
  }

  bool _looksLikeJson(String value) {
    final start = _firstNonWhitespace(value);
    return start < value.length && (value[start] == '{' || value[start] == '[');
  }

  int? _jsonLength(String value) {
    final start = _firstNonWhitespace(value);
    if (start != 0 || value.isEmpty) return null;
    final opening = value[0];
    if (opening != '{' && opening != '[') return null;
    final closing = opening == '{' ? '}' : ']';
    var depth = 0;
    var quoted = false;
    var escaped = false;
    for (var index = 0; index < value.length; index++) {
      final current = value[index];
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (current == '\\') {
          escaped = true;
        } else if (current == '"') {
          quoted = false;
        }
        continue;
      }
      if (current == '"') {
        quoted = true;
      } else if (current == '{' || current == '[') {
        depth++;
      } else if (current == '}' || current == ']') {
        depth--;
        if (depth == 0 && current == closing) return index + 1;
      }
    }
    return null;
  }

  int _nextZjMarker(String value) {
    for (var index = 1; index + 3 < value.length; index++) {
      if (value.codeUnitAt(index) != 0x1b) continue;
      if (_isDigit(value.codeUnitAt(index + 1)) &&
          _isDigit(value.codeUnitAt(index + 2)) &&
          _isDigit(value.codeUnitAt(index + 3))) {
        return index;
      }
    }
    return -1;
  }

  bool _isDigit(int value) => value >= 48 && value <= 57;

  MudWireFrame _frameForText(
    String text,
    MudProtocol protocol,
    MudServerProfile profile,
    DateTime receivedAt,
  ) {
    final match = RegExp(r'^\x1b(\d{3})([\s\S]*)$').firstMatch(text);
    if (match == null || protocol == MudProtocol.ansi) {
      return _textFrame(text, receivedAt);
    }
    final body = match.group(2) ?? '';
    final events = MudProtocolEventMapper.fromZj(
      match.group(1)!,
      body,
      profile: profile,
      receivedAt: receivedAt,
    );
    return MudWireFrame(
      kind: MudWireFrameKind.zj,
      text: text,
      cleanText: MudAnsiTerminal.stripAnsi(body),
      events: events,
      displayText: _mudWireDisplayText(events),
      receivedAt: receivedAt,
    );
  }

  MudWireFrame _structuredFrame(String text, DateTime receivedAt) {
    try {
      final value = jsonDecode(text);
      final events = MudProtocolEventMapper.fromJson(
        value,
        receivedAt: receivedAt,
      );
      return MudWireFrame(
        kind: MudWireFrameKind.zj,
        text: text,
        cleanText: _mudWireEventText(events),
        events: events,
        displayText: _mudWireDisplayText(events),
        receivedAt: receivedAt,
      );
    } on FormatException {
      return _textFrame(text, receivedAt);
    }
  }

  MudWireFrame _textFrame(String text, DateTime receivedAt) {
    return MudWireFrame(
      kind: MudWireFrameKind.text,
      text: text,
      cleanText: MudAnsiTerminal.stripAnsi(text),
      receivedAt: receivedAt,
    );
  }
}
