import 'dart:convert';

enum MudProtocol { ansi, zj, gmcp, evennia }

enum MudEncoding { utf8, gbk, latin1, auto }

enum MudViewMode { workbench, terminal }

enum MudEventKind { text, status, inventory, chat, popup, room, unknown }

MudProtocol mudProtocolFromJson(Object? value) {
  return MudProtocol.values.firstWhere(
    (item) => item.name == value,
    orElse: () => MudProtocol.ansi,
  );
}

MudEncoding mudEncodingFromJson(Object? value) {
  return MudEncoding.values.firstWhere(
    (item) => item.name == value,
    orElse: () => MudEncoding.auto,
  );
}

MudEventKind mudEventKindFromJson(Object? value) {
  return MudEventKind.values.firstWhere(
    (item) => item.name == value,
    orElse: () => MudEventKind.unknown,
  );
}

class MudEndpoint {
  const MudEndpoint({required this.host, required this.port, this.tls = false});

  final String host;
  final int port;
  final bool tls;

  factory MudEndpoint.fromJson(Map<String, dynamic> json) {
    return MudEndpoint(
      host: json['host'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? 0,
      tls: json['tls'] as bool? ?? false,
    );
  }

  Map<String, Object> toJson() => {'host': host, 'port': port, 'tls': tls};
}

class MudCommand {
  const MudCommand({
    required this.id,
    required this.label,
    required this.command,
  });

  final String id;
  final String label;
  final String command;

  factory MudCommand.fromJson(Map<String, dynamic> json) {
    return MudCommand(
      id: json['id'] as String? ?? '',
      label: json['label'] as String? ?? '',
      command: json['command'] as String? ?? '',
    );
  }
}

class MudFieldRule {
  const MudFieldRule({required this.pattern, this.group = 1, this.transform});

  final String pattern;
  final int group;
  final String? transform;

  factory MudFieldRule.fromJson(Map<String, dynamic> json) {
    return MudFieldRule(
      pattern: json['pattern'] as String? ?? '',
      group: (json['group'] as num?)?.toInt() ?? 1,
      transform: json['transform'] as String?,
    );
  }
}

class MudParserRule {
  const MudParserRule({
    required this.id,
    required this.kind,
    this.pattern,
    this.rowPattern,
    this.fields = const {},
    this.caseSensitive = true,
    this.metadata = const {},
  });

  final String id;
  final MudEventKind kind;
  final String? pattern;
  final String? rowPattern;
  final Map<String, MudFieldRule> fields;
  final bool caseSensitive;
  final Map<String, Object?> metadata;

  factory MudParserRule.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'] as Map<String, dynamic>? ?? const {};
    return MudParserRule(
      id: json['id'] as String? ?? '',
      kind: mudEventKindFromJson(json['kind']),
      pattern: json['pattern'] as String?,
      rowPattern: json['rowPattern'] as String?,
      fields: {
        for (final entry in rawFields.entries)
          entry.key: MudFieldRule.fromJson(entry.value as Map<String, dynamic>),
      },
      caseSensitive: json['caseSensitive'] as bool? ?? true,
      metadata: Map<String, Object?>.from(json['metadata'] as Map? ?? const {}),
    );
  }
}

class MudServerProfile {
  const MudServerProfile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.encoding,
    required this.endpoint,
    this.commands = const [],
    this.parsers = const [],
    this.viewMode = MudViewMode.workbench,
    this.metadata = const {},
  });

  final String id;
  final String name;
  final MudProtocol protocol;
  final MudEncoding encoding;
  final MudEndpoint endpoint;
  final List<MudCommand> commands;
  final List<MudParserRule> parsers;
  final MudViewMode viewMode;
  final Map<String, Object?> metadata;

  factory MudServerProfile.fromJson(Map<String, dynamic> json) {
    final rawCommands = json['commands'] as List<dynamic>? ?? const [];
    final rawParsers = json['parsers'] as List<dynamic>? ?? const [];
    return MudServerProfile(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      protocol: mudProtocolFromJson(json['protocol']),
      encoding: mudEncodingFromJson(json['encoding']),
      endpoint: MudEndpoint.fromJson(
        json['endpoint'] as Map<String, dynamic>? ?? const {},
      ),
      commands: [
        for (final item in rawCommands)
          MudCommand.fromJson(item as Map<String, dynamic>),
      ],
      parsers: [
        for (final item in rawParsers)
          MudParserRule.fromJson(item as Map<String, dynamic>),
      ],
      viewMode: MudViewMode.values.firstWhere(
        (item) => item.name == json['viewMode'],
        orElse: () => MudViewMode.workbench,
      ),
      metadata: Map<String, Object?>.from(json['metadata'] as Map? ?? const {}),
    );
  }

  factory MudServerProfile.decode(String source) {
    return MudServerProfile.fromJson(
      jsonDecode(source) as Map<String, dynamic>,
    );
  }
}
