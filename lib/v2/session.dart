import 'dart:async';
import 'dart:typed_data';

import 'decoder.dart';
import 'events.dart';
import 'parser.dart';
import 'protocol.dart';

class MudSessionEngine {
  MudSessionEngine(this.profile)
    : _decoder = decoderFor(profile.encoding),
      _parser = MudParser(profile.parsers);

  final MudServerProfile profile;
  final MudTextDecoder _decoder;
  final MudParser _parser;
  final StreamController<MudFrame> _frames =
      StreamController<MudFrame>.broadcast();
  MudSnapshot _snapshot = const MudSnapshot();

  MudSnapshot get snapshot => _snapshot;

  Stream<MudFrame> get frames => _frames.stream;

  void feed(Uint8List bytes, {DateTime? receivedAt}) {
    final text = _decoder.decode(bytes);
    final events = _parser.parse(text, receivedAt: receivedAt);
    _snapshot = _snapshot.apply(events);
    _frames.add(MudFrame(text: text, events: events, snapshot: _snapshot));
  }

  Uint8List encodeCommand(String command) => _decoder.encode('$command\n');

  Future<void> dispose() => _frames.close();
}
