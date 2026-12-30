import 'dart:convert';
import 'dart:typed_data';

import 'package:enough_convert/gbk.dart';

import 'protocol.dart';

abstract interface class MudTextDecoder {
  String decode(Uint8List bytes);

  Uint8List encode(String text);

  ByteConversionSink startChunkedConversion(Sink<String> sink);
}

class Utf8MudDecoder implements MudTextDecoder {
  const Utf8MudDecoder();

  @override
  String decode(Uint8List bytes) =>
      const Utf8Decoder(allowMalformed: true).convert(bytes);

  @override
  Uint8List encode(String text) => Uint8List.fromList(utf8.encode(text));

  @override
  ByteConversionSink startChunkedConversion(Sink<String> sink) =>
      const Utf8Decoder(allowMalformed: true).startChunkedConversion(sink);
}

class GbkMudDecoder implements MudTextDecoder {
  const GbkMudDecoder();

  @override
  String decode(Uint8List bytes) =>
      const GbkDecoder(allowInvalid: true).convert(bytes);

  @override
  Uint8List encode(String text) => Uint8List.fromList(gbk.encode(text));

  @override
  ByteConversionSink startChunkedConversion(Sink<String> sink) =>
      const GbkDecoder(allowInvalid: true).startChunkedConversion(sink);
}

class Latin1MudDecoder implements MudTextDecoder {
  const Latin1MudDecoder();

  @override
  String decode(Uint8List bytes) => latin1.decode(bytes);

  @override
  Uint8List encode(String text) => Uint8List.fromList(latin1.encode(text));

  @override
  ByteConversionSink startChunkedConversion(Sink<String> sink) =>
      latin1.decoder.startChunkedConversion(sink);
}

class AutoMudDecoder implements MudTextDecoder {
  const AutoMudDecoder();

  @override
  String decode(Uint8List bytes) {
    final utf8Text = const Utf8Decoder(allowMalformed: true).convert(bytes);
    final malformed = '�'.allMatches(utf8Text).length;
    if (malformed == 0) return utf8Text;
    return const GbkDecoder(allowInvalid: true).convert(bytes);
  }

  @override
  Uint8List encode(String text) => Uint8List.fromList(utf8.encode(text));

  @override
  ByteConversionSink startChunkedConversion(Sink<String> sink) =>
      _AutoChunkedDecoderSink(sink);
}

/// Keeps a text decoder alive across network chunks.
///
/// TCP and WebSocket transports can split a Chinese character across separate
/// byte frames. The regular [Converter.convert] API has no state between
/// calls, so callers that decode a stream must use this wrapper instead.
class MudIncrementalTextDecoder {
  MudIncrementalTextDecoder(MudTextDecoder decoder) : _decoder = decoder {
    _resetSink();
  }

  MudTextDecoder _decoder;
  final _output = _StringChunkCollector();
  late ByteConversionSink _sink;

  String add(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    _sink.add(bytes);
    return _output.take();
  }

  String finish() {
    _sink.close();
    final result = _output.take();
    _resetSink();
    return result;
  }

  void reset() {
    _sink.close();
    _output.take();
    _resetSink();
  }

  void setDecoder(MudTextDecoder decoder) {
    _sink.close();
    _output.take();
    _decoder = decoder;
    _resetSink();
  }

  void _resetSink() {
    _sink = _decoder.startChunkedConversion(_output);
  }
}

class _StringChunkCollector implements Sink<String> {
  final _chunks = <String>[];

  @override
  void add(String chunk) {
    if (chunk.isNotEmpty) _chunks.add(chunk);
  }

  String take() {
    if (_chunks.isEmpty) return '';
    final value = _chunks.join();
    _chunks.clear();
    return value;
  }

  @override
  void close() {}
}

/// Auto encoding uses UTF-8 for ASCII/UTF-8 streams and switches to GBK when
/// the first complete non-UTF-8 sequence is observed. Bytes stay buffered
/// until the encoding is known, which preserves split UTF-8 prefixes.
class _AutoChunkedDecoderSink extends ByteConversionSink {
  _AutoChunkedDecoderSink(Sink<String> output) : _output = output;

  final Sink<String> _output;
  final _pending = <int>[];
  ByteConversionSink? _delegate;
  bool _closed = false;

  @override
  void add(List<int> chunk) {
    addSlice(chunk, 0, chunk.length, false);
  }

  @override
  void addSlice(List<int> chunk, int startIndex, int endIndex, bool isLast) {
    if (_closed) return;
    if (_delegate != null) {
      _delegate!.addSlice(chunk, startIndex, endIndex, isLast);
      if (isLast) _closed = true;
      return;
    }
    _pending.addAll(chunk.sublist(startIndex, endIndex));
    _selectDecoder(isLast: isLast);
  }

  @override
  void close() {
    if (_closed) return;
    _selectDecoder(isLast: true);
    _delegate?.close();
    _closed = true;
  }

  void _selectDecoder({required bool isLast}) {
    if (_pending.isEmpty && !isLast) return;
    final bytes = Uint8List.fromList(_pending);
    if (_isAscii(bytes)) {
      if (bytes.isNotEmpty) _output.add(String.fromCharCodes(bytes));
      _pending.clear();
      return;
    }
    final utf8Text = _tryStrictUtf8(bytes);
    if (utf8Text != null || (!isLast && _isIncompleteUtf8(bytes))) {
      if (utf8Text != null || isLast) {
        final decoder = const Utf8Decoder(allowMalformed: true);
        _delegate = decoder.startChunkedConversion(_output);
        _delegate!.add(bytes);
        _pending.clear();
      }
      return;
    }
    final decoder = const GbkDecoder(allowInvalid: true);
    _delegate = decoder.startChunkedConversion(_output);
    _delegate!.add(bytes);
    _pending.clear();
  }

  bool _isAscii(List<int> bytes) => bytes.every((value) => value < 0x80);

  String? _tryStrictUtf8(List<int> bytes) {
    try {
      return const Utf8Decoder(allowMalformed: false).convert(bytes);
    } on FormatException {
      return null;
    }
  }

  bool _isIncompleteUtf8(List<int> bytes) {
    if (bytes.isEmpty) return false;
    var continuation = 0;
    for (var index = bytes.length - 1; index >= 0; index--) {
      final value = bytes[index];
      if (value >= 0x80 && value <= 0xbf) {
        continuation++;
        continue;
      }
      if (value >= 0xc2 && value <= 0xf4) {
        final expected = value <= 0xdf
            ? 1
            : value <= 0xef
            ? 2
            : 3;
        return continuation < expected;
      }
      return false;
    }
    return false;
  }
}

MudTextDecoder decoderFor(MudEncoding encoding) {
  return switch (encoding) {
    MudEncoding.utf8 => const Utf8MudDecoder(),
    MudEncoding.gbk => const GbkMudDecoder(),
    MudEncoding.latin1 => const Latin1MudDecoder(),
    MudEncoding.auto => const AutoMudDecoder(),
  };
}
