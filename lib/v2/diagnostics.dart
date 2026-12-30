/*
 * [INPUT]: MudWireFrame、原始输入字节与文本解析追踪结果。
 * [OUTPUT]: 可展示、可复制、可序列化的协议诊断记录。
 * [POS]: 会话引擎与功能中心之间的诊断数据模型，不参与协议解析决策。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:typed_data';

import 'parser.dart';
import 'wire.dart';

class MudProtocolDiagnostic {
  const MudProtocolDiagnostic({
    required this.receivedAt,
    required this.inputBytes,
    required this.inputHex,
    required this.decodedText,
    required this.cleanText,
    required this.frameKind,
    required this.source,
    required this.eventKinds,
    required this.matchedRules,
    required this.failedRules,
    required this.fields,
    required this.snapshotRevision,
  });

  factory MudProtocolDiagnostic.fromFrame({
    required Uint8List input,
    required MudWireFrame frame,
    MudParseResult? parseResult,
    required int snapshotRevision,
  }) {
    final events = parseResult?.events ?? frame.events;
    final matchedRules = <String>{
      ...?parseResult?.matchedRules,
      for (final event in events)
        if (event.source.trim().isNotEmpty && event.source != 'raw')
          event.source,
    };
    final failedRules = <String>{...?parseResult?.failedRules};
    final fields = <String, String>{};
    for (final event in events) {
      fields.addAll(event.fields);
    }
    return MudProtocolDiagnostic(
      receivedAt: frame.receivedAt ?? DateTime.now(),
      inputBytes: input.length,
      inputHex: _hexPreview(input),
      decodedText: _textPreview(frame.text),
      cleanText: _textPreview(frame.cleanText),
      frameKind: frame.kind.name,
      source: events.isEmpty
          ? frame.kind.name
          : events.map((event) => event.source).toSet().join(', '),
      eventKinds: <String>{for (final event in events) event.kind.name}
          .toList(growable: false),
      matchedRules: matchedRules.toList(growable: false),
      failedRules: failedRules.toList(growable: false),
      fields: Map.unmodifiable(fields),
      snapshotRevision: snapshotRevision,
    );
  }

  final DateTime receivedAt;
  final int inputBytes;
  final String inputHex;
  final String decodedText;
  final String cleanText;
  final String frameKind;
  final String source;
  final List<String> eventKinds;
  final List<String> matchedRules;
  final List<String> failedRules;
  final Map<String, String> fields;
  final int snapshotRevision;

  bool get hasEvents => eventKinds.isNotEmpty;

  bool get hasFailures => failedRules.isNotEmpty;

  Map<String, Object?> toJson() => {
    'receivedAt': receivedAt.toIso8601String(),
    'inputBytes': inputBytes,
    'inputHex': inputHex,
    'decodedText': decodedText,
    'cleanText': cleanText,
    'frameKind': frameKind,
    'source': source,
    'eventKinds': eventKinds,
    'matchedRules': matchedRules,
    'failedRules': failedRules,
    'fields': fields,
    'snapshotRevision': snapshotRevision,
  };
}

String _hexPreview(Uint8List bytes) {
  const maxBytes = 256;
  final preview = bytes
      .take(maxBytes)
      .map((value) {
        return value.toRadixString(16).padLeft(2, '0');
      })
      .join(' ');
  return bytes.length > maxBytes ? '$preview …' : preview;
}

String _textPreview(String text) {
  const maxCharacters = 4096;
  if (text.length <= maxCharacters) return text;
  return '${text.substring(0, maxCharacters)} …';
}
