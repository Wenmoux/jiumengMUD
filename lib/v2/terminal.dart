class MudTerminalLine {
  const MudTerminalLine({required this.text, this.raw = ''});

  final String text;
  final String raw;

  bool get isEmpty => text.isEmpty;
}

class MudAnsiTerminal {
  MudAnsiTerminal({this.maxLines = 4000});

  final int maxLines;
  String _pending = '';
  String _pendingRaw = '';

  MudTerminalLine? get pendingLine => _pending.isEmpty
      ? null
      : MudTerminalLine(text: _pending, raw: _pendingRaw);

  List<MudTerminalLine> append(String input) {
    if (input.isEmpty) return const [];
    final raw = _pending + input;
    _pending = '';
    final clean = stripAnsi(raw)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final rawParts = raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    final cleanParts = clean.split('\n');
    if (cleanParts.isEmpty) return const [];
    _pending = cleanParts.removeLast();
    _pendingRaw = rawParts.isNotEmpty ? rawParts.removeLast() : _pending;
    final lines = <MudTerminalLine>[];
    for (var i = 0; i < cleanParts.length; i++) {
      lines.add(
        MudTerminalLine(
          text: cleanParts[i],
          raw: i < rawParts.length ? rawParts[i] : cleanParts[i],
        ),
      );
    }
    return List.unmodifiable(lines);
  }

  List<MudTerminalLine> finish() {
    if (_pending.isEmpty) return const [];
    final line = MudTerminalLine(text: _pending, raw: _pendingRaw);
    _pending = '';
    _pendingRaw = '';
    return [line];
  }

  void clear() {
    _pending = '';
    _pendingRaw = '';
  }

  static String stripAnsi(String value) {
    var result = value;
    result = result.replaceAll(
      RegExp(r'\x1B(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*(?:\x07|\x1B\\))'),
      '',
    );
    return result.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '');
  }
}
