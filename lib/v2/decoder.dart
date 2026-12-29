import 'dart:convert';
import 'dart:typed_data';

import 'package:enough_convert/gbk.dart';

import 'protocol.dart';

abstract interface class MudTextDecoder {
  String decode(Uint8List bytes);

  Uint8List encode(String text);
}

class Utf8MudDecoder implements MudTextDecoder {
  const Utf8MudDecoder();

  @override
  String decode(Uint8List bytes) =>
      const Utf8Decoder(allowMalformed: true).convert(bytes);

  @override
  Uint8List encode(String text) => Uint8List.fromList(utf8.encode(text));
}

class GbkMudDecoder implements MudTextDecoder {
  const GbkMudDecoder();

  @override
  String decode(Uint8List bytes) =>
      const GbkDecoder(allowInvalid: true).convert(bytes);

  @override
  Uint8List encode(String text) => Uint8List.fromList(gbk.encode(text));
}

class Latin1MudDecoder implements MudTextDecoder {
  const Latin1MudDecoder();

  @override
  String decode(Uint8List bytes) => latin1.decode(bytes);

  @override
  Uint8List encode(String text) => Uint8List.fromList(latin1.encode(text));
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
}

MudTextDecoder decoderFor(MudEncoding encoding) {
  return switch (encoding) {
    MudEncoding.utf8 => const Utf8MudDecoder(),
    MudEncoding.gbk => const GbkMudDecoder(),
    MudEncoding.latin1 => const Latin1MudDecoder(),
    MudEncoding.auto => const AutoMudDecoder(),
  };
}
