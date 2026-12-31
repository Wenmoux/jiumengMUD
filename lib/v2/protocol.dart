import 'dart:convert';

enum MudProtocol { auto, ansi, zj, gmcp, evennia, telnet }

enum MudTransportKind { tcp, websocket, simulator }

enum MudEncoding { utf8, gbk, latin1, auto }

enum MudLineEnding { lf, crlf, cr }

enum MudViewMode { jiumeng, workbench, terminal }

enum MudTerminalTheme { jiumeng, jiumengDark, classic, clean, compact }

enum MudEventKind {
  text,
  status,
  attribute,
  inventory,
  chat,
  popup,
  room,
  shortcuts,
  prompt,
  telnet,
  unknown,
}

enum MudAutomationKind { trigger, alias, timer }

enum MudScriptLanguage { lua, javascript }

MudProtocol mudProtocolFromJson(Object? value) {
  final name = value?.toString().trim().toLowerCase();
  return MudProtocol.values.firstWhere(
    (item) => item.name == name,
    orElse: () => MudProtocol.auto,
  );
}

MudTransportKind mudTransportKindFromJson(Object? value) {
  final name = value?.toString().trim().toLowerCase();
  return MudTransportKind.values.firstWhere(
    (item) => item.name == name,
    orElse: () => MudTransportKind.tcp,
  );
}

MudEncoding mudEncodingFromJson(Object? value) {
  final name = value?.toString().trim().toLowerCase();
  return MudEncoding.values.firstWhere(
    (item) => item.name == name,
    orElse: () => MudEncoding.auto,
  );
}

MudLineEnding mudLineEndingFromJson(Object? value) {
  return switch (value?.toString().trim().toLowerCase()) {
    'crlf' => MudLineEnding.crlf,
    'cr' => MudLineEnding.cr,
    _ => MudLineEnding.lf,
  };
}

MudTerminalTheme mudTerminalThemeFromJson(Object? value) {
  return switch (value?.toString().trim().toLowerCase()) {
    'jiumeng' || 'paper' || 'jiumengpaper' => MudTerminalTheme.jiumeng,
    'jiumengdark' || 'gold' || 'jiumenggold' => MudTerminalTheme.jiumengDark,
    'classic' => MudTerminalTheme.classic,
    'compact' => MudTerminalTheme.compact,
    _ => MudTerminalTheme.clean,
  };
}

MudEventKind mudEventKindFromJson(Object? value) {
  final name = value?.toString().trim().toLowerCase();
  return MudEventKind.values.firstWhere(
    (item) => item.name == name,
    orElse: () => MudEventKind.unknown,
  );
}

MudAutomationKind mudAutomationKindFromJson(Object? value) {
  final name = value?.toString().trim().toLowerCase();
  return MudAutomationKind.values.firstWhere(
    (item) => item.name == name,
    orElse: () => MudAutomationKind.trigger,
  );
}

MudScriptLanguage mudScriptLanguageFromJson(Object? value) {
  final name = value?.toString().trim().toLowerCase();
  return MudScriptLanguage.values.firstWhere(
    (item) => item.name == name,
    orElse: () => MudScriptLanguage.lua,
  );
}

Map<String, dynamic> _objectMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, value) => MapEntry('$key', value));
  }
  return <String, dynamic>{};
}

List<dynamic> _objectList(Object? value) {
  return value is List ? List<dynamic>.from(value) : const <dynamic>[];
}

List<String> _stringList(Object? value) {
  if (value is List) {
    return [
      for (final item in value)
        if ('$item'.trim().isNotEmpty) '$item'.trim(),
    ];
  }
  final text = _text(value).trim();
  return text.isEmpty ? const <String>[] : [text];
}

String _text(Object? value, [String fallback = '']) {
  return value is String ? value : value?.toString() ?? fallback;
}

bool _boolean(Object? value, [bool fallback = false]) {
  return value is bool ? value : fallback;
}

int _integer(Object? value, [int fallback = 0]) {
  return value is num ? value.toInt() : int.tryParse('$value') ?? fallback;
}

int _boundedInt(Object? value, int fallback, int min, int max) {
  final result = _integer(value, fallback);
  return result.clamp(min, max).toInt();
}

String? _nullableText(Object? value) {
  final text = _text(value).trim();
  return text.isEmpty ? null : text;
}

class MudEndpoint {
  const MudEndpoint({
    required this.host,
    required this.port,
    this.tls = false,
    this.path = '',
    this.headers = const {},
  });

  final String host;
  final int port;
  final bool tls;
  final String path;
  final Map<String, String> headers;

  Uri get websocketUri {
    final scheme = tls ? 'wss' : 'ws';
    final normalizedPath = path.isEmpty
        ? '/'
        : path.startsWith('/')
        ? path
        : '/$path';
    return Uri(scheme: scheme, host: host, port: port, path: normalizedPath);
  }

  factory MudEndpoint.fromJson(Map<String, dynamic> json) {
    return MudEndpoint(
      host: _text(json['host'], _text(json['ip'])),
      port: _integer(json['port']),
      tls: _boolean(json['tls'], _boolean(json['secure'])),
      path: _text(json['path']),
      headers: {
        for (final entry in _objectMap(json['headers']).entries)
          entry.key: _text(entry.value),
      },
    );
  }

  Map<String, Object> toJson() => {
    'host': host,
    'port': port,
    'tls': tls,
    if (path.isNotEmpty) 'path': path,
    if (headers.isNotEmpty) 'headers': headers,
  };
}

/// A command-group declaration is optional metadata for the command deck.
/// Commands still carry their own `group` value, so a profile can declare
/// empty groups, ordering, visibility and presentation without coupling the
/// parser or UI to a fixed category list.
class MudCommandGroupDefinition {
  const MudCommandGroupDefinition({
    required this.id,
    required this.label,
    this.order = 0,
    this.visible = true,
    this.collapsed = false,
    this.icon,
    this.commands = const [],
  });

  final String id;
  final String label;
  final int order;
  final bool visible;
  final bool collapsed;
  final String? icon;
  final List<MudCommand> commands;

  factory MudCommandGroupDefinition.fromJson(Map<String, dynamic> json) {
    final label = _text(
      json['label'],
      _text(json['name'], _text(json['id'], '')),
    ).trim();
    final id = _text(json['id'], label).trim();
    return MudCommandGroupDefinition(
      id: id.isEmpty ? 'group' : id,
      label: label.isEmpty ? id : label,
      order: _integer(json['order']),
      visible: _boolean(json['visible'], true),
      collapsed: _boolean(json['collapsed']),
      icon: _nullableText(json['icon']),
      commands: [
        for (final item in _objectList(json['commands'] ?? json['items']))
          if (item is Map) MudCommand.fromJson(_objectMap(item)),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    if (order != 0) 'order': order,
    if (!visible) 'visible': false,
    if (collapsed) 'collapsed': true,
    if (icon != null) 'icon': icon,
    if (commands.isNotEmpty)
      'commands': [for (final command in commands) command.toJson()],
  };
}

class MudCommand {
  const MudCommand({
    required this.id,
    required this.label,
    required this.command,
    this.group = '常用',
    this.icon,
    this.action,
    this.confirm = false,
    this.visible = true,
    this.interactive = false,
    this.localOnly = false,
    this.popup,
    this.task,
  });

  final String id;
  final String label;
  final String command;
  final String group;
  final String? icon;
  final String? action;
  final bool confirm;
  final bool visible;
  final bool interactive;
  final bool localOnly;
  final MudCommandPopup? popup;
  final MudCommandTask? task;

  factory MudCommand.fromJson(Map<String, dynamic> json) {
    final command = _text(json['command'], _text(json['send']));
    final id = _text(json['id'], command);
    final action =
        _nullableText(json['action'] ?? json['uiAction']) ??
        switch (id.trim().toLowerCase()) {
          'status' || 'hp' || 'score' || 'equip' => 'open_attributes',
          'inventory' || 'i' || 'inv' || '_inv' => 'open_inventory',
          'map' => 'open_map',
          _ => null,
        };
    return MudCommand(
      id: id,
      label: _text(json['label'], command),
      command: command,
      group: _text(json['group'], '常用'),
      icon: json['icon'] == null ? null : _text(json['icon']),
      action: action,
      confirm: _boolean(json['confirm']),
      visible: _boolean(json['visible'], true),
      interactive: _boolean(json['interactive']),
      localOnly: _boolean(json['localOnly']),
      popup: json['popup'] is Map
          ? MudCommandPopup.fromJson(_objectMap(json['popup']))
          : null,
      task: json['task'] is Map
          ? MudCommandTask.fromJson(_objectMap(json['task']))
          : null,
    );
  }

  bool get requiresInput => command.contains(r'$txt#');

  bool get opensInteraction =>
      interactive || popup != null || task != null || requiresInput;

  MudCommand copyWith({
    String? id,
    String? label,
    String? command,
    String? group,
    String? icon,
    bool clearIcon = false,
    String? action,
    bool clearAction = false,
    bool? confirm,
    bool? visible,
    bool? interactive,
    bool? localOnly,
    MudCommandPopup? popup,
    bool clearPopup = false,
    MudCommandTask? task,
    bool clearTask = false,
  }) {
    return MudCommand(
      id: id ?? this.id,
      label: label ?? this.label,
      command: command ?? this.command,
      group: group ?? this.group,
      icon: clearIcon ? null : (icon ?? this.icon),
      action: clearAction ? null : (action ?? this.action),
      confirm: confirm ?? this.confirm,
      visible: visible ?? this.visible,
      interactive: interactive ?? this.interactive,
      localOnly: localOnly ?? this.localOnly,
      popup: clearPopup ? null : (popup ?? this.popup),
      task: clearTask ? null : (task ?? this.task),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'command': command,
    'group': group,
    if (icon != null) 'icon': icon,
    if (action != null) 'action': action,
    if (confirm) 'confirm': true,
    if (!visible) 'visible': false,
    if (interactive) 'interactive': true,
    if (localOnly) 'localOnly': true,
    if (popup != null) 'popup': popup!.toJson(),
    if (task != null) 'task': task!.toJson(),
  };
}

class MudCommandPopup {
  const MudCommandPopup({
    this.title = '',
    this.submitLabel = '执行',
    this.submit = true,
    this.notice = '',
    this.fields = const [],
    this.actions = const [],
  });

  final String title;
  final String submitLabel;
  final bool submit;
  final String notice;
  final List<MudCommandField> fields;
  final List<MudCommand> actions;

  factory MudCommandPopup.fromJson(Map<String, dynamic> json) {
    return MudCommandPopup(
      title: _text(json['title']),
      submitLabel: _text(json['submitLabel'], '执行'),
      submit: _boolean(json['submit'], true),
      notice: _text(json['notice']),
      fields: [
        for (final item in _objectList(json['fields']))
          if (item is Map) MudCommandField.fromJson(_objectMap(item)),
      ],
      actions: [
        for (final item in _objectList(json['actions']))
          if (item is Map) MudCommand.fromJson(_objectMap(item)),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    if (title.isNotEmpty) 'title': title,
    if (submitLabel != '执行') 'submitLabel': submitLabel,
    if (!submit) 'submit': false,
    if (notice.isNotEmpty) 'notice': notice,
    if (fields.isNotEmpty)
      'fields': [for (final field in fields) field.toJson()],
    if (actions.isNotEmpty)
      'actions': [for (final action in actions) action.toJson()],
  };
}

class MudCommandTask {
  const MudCommandTask({
    this.start,
    this.stop,
    this.status,
    this.countCommand,
    this.countMin = 1,
    this.countMax = 999999999,
    this.notice = '',
  });

  final String? start;
  final String? stop;
  final String? status;
  final String? countCommand;
  final int countMin;
  final int countMax;
  final String notice;

  factory MudCommandTask.fromJson(Map<String, dynamic> json) {
    final count = _objectMap(json['count']);
    return MudCommandTask(
      start: _nullableText(json['start']),
      stop: _nullableText(json['stop']),
      status: _nullableText(json['status']),
      countCommand: _nullableText(json['countCommand'] ?? count['command']),
      countMin: _boundedInt(json['countMin'] ?? count['min'], 1, 0, 999999999),
      countMax: _boundedInt(
        json['countMax'] ?? count['max'],
        999999999,
        0,
        999999999,
      ),
      notice: _text(json['notice']),
    );
  }

  Map<String, Object?> toJson() => {
    if (start != null) 'start': start,
    if (stop != null) 'stop': stop,
    if (status != null) 'status': status,
    if (countCommand != null)
      'count': {'command': countCommand, 'min': countMin, 'max': countMax},
    if (notice.isNotEmpty) 'notice': notice,
  };
}

class MudCommandField {
  const MudCommandField({
    required this.id,
    required this.label,
    this.kind = 'text',
    this.required = true,
    this.initialValue = '',
    this.placeholder = '',
    this.options = const [],
    this.min,
    this.max,
    this.maxLength = 500,
    this.catalogKey = '',
    this.query = '',
    this.source = '',
  });

  final String id;
  final String label;
  final String kind;
  final bool required;
  final String initialValue;
  final String placeholder;
  final List<MudCommandOption> options;
  final int? min;
  final int? max;
  final int maxLength;
  final String catalogKey;
  final String query;
  final String source;

  factory MudCommandField.fromJson(Map<String, dynamic> json) {
    return MudCommandField(
      id: _text(json['id'], _text(json['key'], 'value')),
      label: _text(json['label'], _text(json['name'], '输入')),
      kind: _text(json['kind'], 'text'),
      required: _boolean(json['required'], true),
      initialValue: _text(json['initialValue'], _text(json['value'])),
      placeholder: _text(json['placeholder']),
      options: [
        for (final item in _objectList(json['options']))
          if (item is Map) MudCommandOption.fromJson(_objectMap(item)),
      ],
      min: json['min'] is num ? (json['min'] as num).toInt() : null,
      max: json['max'] is num ? (json['max'] as num).toInt() : null,
      maxLength: _boundedInt(json['maxLength'], 500, 1, 10000),
      catalogKey: _text(json['catalogKey'] ?? json['catalog']).trim(),
      query: _text(json['query']).trim(),
      source: _text(json['source']).trim(),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    if (kind != 'text') 'kind': kind,
    if (!required) 'required': false,
    if (initialValue.isNotEmpty) 'initialValue': initialValue,
    if (placeholder.isNotEmpty) 'placeholder': placeholder,
    if (options.isNotEmpty)
      'options': [for (final item in options) item.toJson()],
    if (min != null) 'min': min,
    if (max != null) 'max': max,
    if (maxLength != 500) 'maxLength': maxLength,
    if (catalogKey.isNotEmpty) 'catalogKey': catalogKey,
    if (query.isNotEmpty) 'query': query,
    if (source.isNotEmpty) 'source': source,
  };
}

class MudCommandOption {
  const MudCommandOption({
    required this.id,
    required this.label,
    this.disabled = false,
  });

  final String id;
  final String label;
  final bool disabled;

  factory MudCommandOption.fromJson(Map<String, dynamic> json) {
    return MudCommandOption(
      id: _text(json['id'], _text(json['value'], _text(json['label']))),
      label: _text(json['label'], _text(json['name'], _text(json['value']))),
      disabled: _boolean(json['disabled']),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    if (disabled) 'disabled': true,
  };
}

class MudFieldRule {
  const MudFieldRule({
    required this.pattern,
    this.group = 1,
    this.transform,
    this.label,
  });

  final String pattern;
  final int group;
  final String? transform;
  final String? label;

  factory MudFieldRule.fromJson(Map<String, dynamic> json) {
    final transforms = _objectList(json['transforms']);
    final transform = _text(
      json['transform'],
      transforms.isEmpty ? '' : _text(transforms.first),
    );
    return MudFieldRule(
      pattern: _text(json['pattern']),
      group: _boundedInt(json['group'], 1, 0, 100),
      transform: transform.isEmpty ? null : transform,
      label: json['label'] == null ? null : _text(json['label']),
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
    this.requirePattern,
    this.emptyPattern,
    this.replace = false,
    this.priority = 0,
    this.presentation = 'native',
    this.popup = const {},
  });

  final String id;
  final MudEventKind kind;
  final String? pattern;
  final String? rowPattern;
  final Map<String, MudFieldRule> fields;
  final bool caseSensitive;
  final Map<String, Object?> metadata;
  final String? requirePattern;
  final String? emptyPattern;
  final bool replace;
  final int priority;
  final String presentation;
  final Map<String, Object?> popup;

  factory MudParserRule.fromJson(Map<String, dynamic> json) {
    final rawFields = _objectMap(json['fields']);
    final fields = <String, MudFieldRule>{};
    for (final entry in rawFields.entries) {
      final field = _objectMap(entry.value);
      if (_text(field['pattern']).isNotEmpty) {
        fields[entry.key] = MudFieldRule.fromJson(field);
      }
    }
    final rawKind = mudEventKindFromJson(json['kind']);
    final explicitPresentation = _text(
      json['presentation'] ?? json['display'] ?? json['ui'],
    ).trim().toLowerCase();
    return MudParserRule(
      id: _text(json['id'], _text(json['name'], 'rule')),
      kind: mudEventKindFromJson(json['kind']),
      pattern: _nullableText(json['pattern']),
      rowPattern: _nullableText(json['rowPattern']),
      fields: fields,
      caseSensitive: _boolean(json['caseSensitive'], true),
      metadata: Map<String, Object?>.from(_objectMap(json['metadata'])),
      requirePattern: _nullableText(json['requirePattern']),
      emptyPattern: _nullableText(json['emptyPattern']),
      replace: _boolean(json['replace']) || _text(json['identity']).isNotEmpty,
      priority: _integer(json['priority']),
      presentation: explicitPresentation.isEmpty
          ? (rawKind == MudEventKind.popup ? 'popup' : 'native')
          : explicitPresentation,
      popup: Map.unmodifiable(_objectMap(json['popup'])),
    );
  }
}

class MudZjFieldDefinition {
  const MudZjFieldDefinition({
    this.source = 'text',
    this.pattern,
    this.group = 1,
    this.transform,
    this.fallback,
  });

  final String source;
  final String? pattern;
  final int group;
  final String? transform;
  final String? fallback;

  factory MudZjFieldDefinition.fromJson(Object? value) {
    if (value is String) {
      return MudZjFieldDefinition(source: value);
    }
    final json = _objectMap(value);
    return MudZjFieldDefinition(
      source: _text(json['source'], 'text'),
      pattern: _nullableText(json['pattern']),
      group: _boundedInt(json['group'], 1, 0, 100),
      transform: _nullableText(json['transform']),
      fallback: json['fallback'] == null ? null : _text(json['fallback']),
    );
  }

  Map<String, Object?> toJson() => {
    'source': source,
    if (pattern != null) 'pattern': pattern,
    'group': group,
    if (transform != null) 'transform': transform,
    if (fallback != null) 'fallback': fallback,
  };
}

class MudZjMessageDefinition {
  const MudZjMessageDefinition({
    required this.code,
    required this.kind,
    this.parser = 'text',
    this.title,
    this.type,
    this.channel,
    this.replace = false,
    this.keyed = false,
    this.separator = r'\$zj#',
    this.actionSeparator = '|',
    this.bodyPrefixPattern = r'^\$[\d,]+#',
    this.fields = const {},
    this.metadata = const {},
  });

  final String code;
  final MudEventKind kind;
  final String parser;
  final String? title;
  final String? type;
  final String? channel;
  final bool replace;
  final bool keyed;
  final String separator;
  final String actionSeparator;
  final String bodyPrefixPattern;
  final Map<String, MudZjFieldDefinition> fields;
  final Map<String, Object?> metadata;

  factory MudZjMessageDefinition.fromJson(
    String code,
    Map<String, dynamic> json,
  ) {
    final rawFields = _objectMap(json['fields']);
    return MudZjMessageDefinition(
      code: code,
      kind: mudEventKindFromJson(json['kind']),
      parser: _text(json['parser'], 'text').trim().toLowerCase(),
      title: _nullableText(json['title']),
      type: _nullableText(json['type']),
      channel: _nullableText(json['channel']),
      replace: _boolean(json['replace']),
      keyed: _boolean(json['keyed']),
      separator: _text(json['separator'], r'\$zj#'),
      actionSeparator: _text(json['actionSeparator'], '|'),
      bodyPrefixPattern: _text(
        json['bodyPrefixPattern'] ?? json['prefixPattern'],
        r'^\$[\d,]+#',
      ),
      fields: Map.unmodifiable({
        for (final entry in rawFields.entries)
          entry.key: MudZjFieldDefinition.fromJson(entry.value),
      }),
      metadata: Map.unmodifiable(
        Map<String, Object?>.from(_objectMap(json['metadata'])),
      ),
    );
  }

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'parser': parser,
    if (title != null) 'title': title,
    if (type != null) 'type': type,
    if (channel != null) 'channel': channel,
    if (replace) 'replace': true,
    if (keyed) 'keyed': true,
    'separator': separator,
    'actionSeparator': actionSeparator,
    'bodyPrefixPattern': bodyPrefixPattern,
    if (fields.isNotEmpty)
      'fields': {
        for (final entry in fields.entries) entry.key: entry.value.toJson(),
      },
    if (metadata.isNotEmpty) 'metadata': metadata,
  };
}

class MudPanelField {
  const MudPanelField({
    required this.key,
    required this.label,
    this.format,
    this.maxKey,
    this.kind = 'text',
    this.color,
    this.visible = true,
  });

  final String key;
  final String label;
  final String? format;
  final String? maxKey;
  final String kind;
  final String? color;
  final bool visible;

  factory MudPanelField.fromJson(Map<String, dynamic> json) {
    return MudPanelField(
      key: _text(json['key'], _text(json['name'])),
      label: _text(json['label'], _text(json['name'], _text(json['key']))),
      format: json['format'] == null ? null : _text(json['format']),
      maxKey: json['maxKey'] == null ? null : _text(json['maxKey']),
      kind: _text(json['kind'], 'text'),
      color: json['color'] == null ? null : _text(json['color']),
      visible: _boolean(json['visible'], true),
    );
  }
}

class MudChatChannelDefinition {
  const MudChatChannelDefinition({
    required this.id,
    required this.label,
    this.matches = const [],
    this.sendCommand,
    this.includeAll = false,
    this.visible = true,
  });

  final String id;
  final String label;
  final List<String> matches;
  final String? sendCommand;
  final bool includeAll;
  final bool visible;

  factory MudChatChannelDefinition.fromJson(Map<String, dynamic> json) {
    final matches = _stringList(json['matches'] ?? json['match']);
    return MudChatChannelDefinition(
      id: _text(json['id'], _text(json['channel'], 'all')),
      label: _text(json['label'], _text(json['name'], _text(json['id'], '全部'))),
      matches: List.unmodifiable(matches),
      sendCommand: json['sendCommand'] == null
          ? null
          : _text(json['sendCommand']),
      includeAll: _boolean(json['includeAll'] ?? json['all']),
      visible: _boolean(json['visible'], true),
    );
  }

  bool matchesChannel(String channel) {
    return id == channel || matches.any((item) => item == channel);
  }
}

class MudDirectionDefinition {
  const MudDirectionDefinition({
    required this.id,
    required this.label,
    required this.command,
    this.matches = const [],
    this.order = 0,
    this.dx,
    this.dy,
    this.visible = true,
  });

  final String id;
  final String label;
  final String command;
  final List<String> matches;
  final int order;
  final int? dx;
  final int? dy;
  final bool visible;

  factory MudDirectionDefinition.fromJson(Map<String, dynamic> json) {
    final matches = _stringList(json['matches'] ?? json['match']);
    final delta = _objectList(json['delta']);
    return MudDirectionDefinition(
      id: _text(json['id'], _text(json['command'], 'direction')),
      label: _text(json['label'], _text(json['id'], '移动')),
      command: _text(json['command'], _text(json['id'])),
      matches: List.unmodifiable(matches),
      order: _integer(json['order']),
      dx: json['dx'] == null
          ? delta.isEmpty
                ? null
                : _integer(delta.first)
          : _integer(json['dx']),
      dy: json['dy'] == null
          ? delta.length < 2
                ? null
                : _integer(delta[1])
          : _integer(json['dy']),
      visible: _boolean(json['visible'], true),
    );
  }

  bool matchesExit(String exit) {
    final normalized = exit.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return [
      id,
      command,
      ...matches,
    ].any((item) => item.trim().toLowerCase() == normalized);
  }
}

/// Framework-level movement vocabulary shared by ANSI, ZJ, GMCP and the web
/// remote view. A server profile may override or extend an entry, while the
/// normal compass remains available without per-server direction JSON.
const mudGenericDirections = <MudDirectionDefinition>[
  MudDirectionDefinition(
    id: 'north',
    label: '北',
    command: 'north',
    matches: ['n', 'north', '北'],
    order: 10,
    dx: 0,
    dy: -1,
  ),
  MudDirectionDefinition(
    id: 'south',
    label: '南',
    command: 'south',
    matches: ['s', 'south', '南'],
    order: 20,
    dx: 0,
    dy: 1,
  ),
  MudDirectionDefinition(
    id: 'east',
    label: '东',
    command: 'east',
    matches: ['e', 'east', '东'],
    order: 30,
    dx: 1,
    dy: 0,
  ),
  MudDirectionDefinition(
    id: 'west',
    label: '西',
    command: 'west',
    matches: ['w', 'west', '西'],
    order: 40,
    dx: -1,
    dy: 0,
  ),
  MudDirectionDefinition(
    id: 'northeast',
    label: '东北',
    command: 'northeast',
    matches: ['ne', 'northeast', '东北'],
    order: 50,
    dx: 1,
    dy: -1,
  ),
  MudDirectionDefinition(
    id: 'northwest',
    label: '西北',
    command: 'northwest',
    matches: ['nw', 'northwest', '西北'],
    order: 60,
    dx: -1,
    dy: -1,
  ),
  MudDirectionDefinition(
    id: 'southeast',
    label: '东南',
    command: 'southeast',
    matches: ['se', 'southeast', '东南'],
    order: 70,
    dx: 1,
    dy: 1,
  ),
  MudDirectionDefinition(
    id: 'southwest',
    label: '西南',
    command: 'southwest',
    matches: ['sw', 'southwest', '西南'],
    order: 80,
    dx: -1,
    dy: 1,
  ),
  MudDirectionDefinition(
    id: 'up',
    label: '上',
    command: 'up',
    matches: ['u', 'up', '上'],
    order: 90,
  ),
  MudDirectionDefinition(
    id: 'down',
    label: '下',
    command: 'down',
    matches: ['d', 'down', '下'],
    order: 100,
  ),
  MudDirectionDefinition(
    id: 'in',
    label: '入',
    command: 'in',
    matches: ['in', 'enter', '入'],
    order: 110,
  ),
  MudDirectionDefinition(
    id: 'out',
    label: '出',
    command: 'out',
    matches: ['out', 'leave', '出'],
    order: 120,
  ),
];

List<MudDirectionDefinition> mudEffectiveDirections(
  Iterable<MudDirectionDefinition> configured,
) {
  final merged = <String, MudDirectionDefinition>{
    for (final direction in mudGenericDirections)
      direction.id.trim().toLowerCase(): direction,
  };
  for (final direction in configured) {
    final key = direction.id.trim().toLowerCase();
    if (key.isNotEmpty) merged[key] = direction;
  }
  final result = merged.values.where((direction) => direction.visible).toList();
  result.sort((a, b) => a.order.compareTo(b.order));
  return result;
}

class MudWorkbenchDefinition {
  const MudWorkbenchDefinition({
    this.labels = const {},
    this.commands = const {},
    this.topActions = const [],
    this.chatChannels = const [],
    this.directions = const [],
    this.statusPanelId = 'status',
    this.playerNameKey = 'name',
    this.playerLevelKey = 'level',
    this.playerTitleKey = 'title',
  });

  final Map<String, String> labels;
  final Map<String, String> commands;
  final List<MudCommand> topActions;
  final List<MudChatChannelDefinition> chatChannels;
  final List<MudDirectionDefinition> directions;
  final String statusPanelId;
  final String playerNameKey;
  final String playerLevelKey;
  final String playerTitleKey;

  factory MudWorkbenchDefinition.fromJson(Map<String, dynamic> json) {
    final labels = <String, String>{};
    for (final entry in _objectMap(json['labels']).entries) {
      final value = _text(entry.value).trim();
      if (value.isNotEmpty) labels[entry.key] = value;
    }
    final commands = <String, String>{};
    for (final entry in _objectMap(json['commands']).entries) {
      final value = _text(entry.value).trim();
      if (value.isNotEmpty) commands[entry.key] = value;
    }
    final topActions = [
      for (final item in _objectList(json['topActions'] ?? json['actions']))
        if (item is Map) MudCommand.fromJson(_objectMap(item)),
    ];
    final chatChannels = [
      for (final item in _objectList(json['chatChannels'] ?? json['channels']))
        if (item is Map) MudChatChannelDefinition.fromJson(_objectMap(item)),
    ];
    final directions = [
      for (final item in _objectList(json['directions'] ?? json['map']))
        if (item is Map) MudDirectionDefinition.fromJson(_objectMap(item)),
    ]..sort((a, b) => a.order.compareTo(b.order));
    return MudWorkbenchDefinition(
      labels: Map.unmodifiable(labels),
      commands: Map.unmodifiable(commands),
      topActions: List.unmodifiable(topActions),
      chatChannels: List.unmodifiable(chatChannels),
      directions: List.unmodifiable(directions),
      statusPanelId: _text(json['statusPanelId'], 'status'),
      playerNameKey: _text(json['playerNameKey'], 'name'),
      playerLevelKey: _text(json['playerLevelKey'], 'level'),
      playerTitleKey: _text(json['playerTitleKey'], 'title'),
    );
  }

  String label(String key, String fallback) => labels[key] ?? fallback;

  String command(String key, String fallback) => commands[key] ?? fallback;
}

class MudPanelDefinition {
  const MudPanelDefinition({
    required this.id,
    required this.title,
    required this.kind,
    this.region = 'right',
    this.fields = const [],
    this.columns = 1,
    this.maxItems = 200,
    this.visible = true,
    this.order = 0,
  });

  final String id;
  final String title;
  final String kind;
  final String region;
  final List<MudPanelField> fields;
  final int columns;
  final int maxItems;
  final bool visible;
  final int order;

  factory MudPanelDefinition.fromJson(String id, Map<String, dynamic> json) {
    final fields = [
      for (final item in _objectList(json['fields']))
        if (item is Map) MudPanelField.fromJson(_objectMap(item)),
    ];
    return MudPanelDefinition(
      id: id,
      title: _text(json['title'], id),
      kind: _text(json['kind'], 'fields'),
      region: _text(
        json['region'],
        _text(json['side'], 'right'),
      ).trim().toLowerCase(),
      fields: List.unmodifiable(fields),
      columns: _boundedInt(json['columns'], 1, 1, 4),
      maxItems: _boundedInt(json['maxItems'], 200, 1, 5000),
      visible: _boolean(json['visible'], true),
      order: _integer(json['order']),
    );
  }
}

class MudAutomationRule {
  const MudAutomationRule({
    required this.id,
    required this.name,
    required this.kind,
    this.pattern,
    this.command,
    this.commands = const [],
    this.enabled = true,
    this.cooldownMs = 0,
    this.stopPropagation = false,
    this.intervalMs = 0,
    this.runOnStart = false,
  });

  final String id;
  final String name;
  final MudAutomationKind kind;
  final String? pattern;
  final String? command;
  final List<String> commands;
  final bool enabled;
  final int cooldownMs;
  final bool stopPropagation;
  final int intervalMs;
  final bool runOnStart;

  factory MudAutomationRule.fromJson(Map<String, dynamic> json) {
    final commandList = [
      for (final item in _objectList(json['commands'])) _text(item),
    ].where((item) => item.isNotEmpty).toList(growable: false);
    return MudAutomationRule(
      id: _text(json['id'], _text(json['name'], 'automation')),
      name: _text(json['name'], _text(json['id'], '自动化')),
      kind: mudAutomationKindFromJson(json['kind']),
      pattern: _nullableText(json['pattern']),
      command: _nullableText(json['command']),
      commands: commandList,
      enabled: _boolean(json['enabled'], true),
      cooldownMs: _boundedInt(json['cooldownMs'], 0, 0, 86400000),
      stopPropagation: _boolean(json['stopPropagation']),
      intervalMs: _boundedInt(
        json['intervalMs'] ?? json['interval'],
        0,
        0,
        86400000,
      ),
      runOnStart: _boolean(json['runOnStart']),
    );
  }
}

class MudPluginDefinition {
  const MudPluginDefinition({
    required this.id,
    required this.name,
    required this.language,
    this.source,
    this.asset,
    this.enabled = true,
    this.entry = 'on_frame',
    this.cfg = const {},
  });

  final String id;
  final String name;
  final MudScriptLanguage language;
  final String? source;
  final String? asset;
  final bool enabled;
  final String entry;
  final Map<String, Object?> cfg;

  MudPluginDefinition copyWith({
    String? id,
    String? name,
    MudScriptLanguage? language,
    String? source,
    String? asset,
    bool? enabled,
    String? entry,
    Map<String, Object?>? cfg,
  }) {
    return MudPluginDefinition(
      id: id ?? this.id,
      name: name ?? this.name,
      language: language ?? this.language,
      source: source ?? this.source,
      asset: asset ?? this.asset,
      enabled: enabled ?? this.enabled,
      entry: entry ?? this.entry,
      cfg: cfg ?? this.cfg,
    );
  }

  factory MudPluginDefinition.fromJson(Map<String, dynamic> json) {
    return MudPluginDefinition(
      id: _text(json['id'], _text(json['name'], 'plugin')),
      name: _text(json['name'], _text(json['id'], '插件')),
      language: mudScriptLanguageFromJson(json['language'] ?? json['type']),
      source: _nullableText(json['source']),
      asset: _nullableText(json['asset']),
      enabled: _boolean(json['enabled'], true),
      entry: _text(json['entry'], 'on_frame'),
      cfg: Map.unmodifiable(_objectMap(json['cfg'])),
    );
  }
}

class MudLayoutDefinition {
  const MudLayoutDefinition({
    this.leftPanelWidth = 238,
    this.rightPanelWidth = 300,
    this.showLeftPanel = true,
    this.showRightPanel = true,
    this.showAttributes = true,
    this.showInventory = true,
    this.showChat = true,
    this.showRoom = true,
    this.showQuickCommands = true,
  });

  final int leftPanelWidth;
  final int rightPanelWidth;
  final bool showLeftPanel;
  final bool showRightPanel;
  final bool showAttributes;
  final bool showInventory;
  final bool showChat;
  final bool showRoom;
  final bool showQuickCommands;

  factory MudLayoutDefinition.fromJson(Map<String, dynamic> json) {
    return MudLayoutDefinition(
      leftPanelWidth: _boundedInt(json['leftPanelWidth'], 238, 190, 360),
      rightPanelWidth: _boundedInt(json['rightPanelWidth'], 300, 220, 520),
      showLeftPanel: _boolean(json['showLeftPanel'], true),
      showRightPanel: _boolean(json['showRightPanel'], true),
      showAttributes: _boolean(json['showAttributes'], true),
      showInventory: _boolean(json['showInventory'], true),
      showChat: _boolean(json['showChat'], true),
      showRoom: _boolean(json['showRoom'], true),
      showQuickCommands: _boolean(json['showQuickCommands'], true),
    );
  }
}

const mudServerProfileSchemaVersion = 2;

class MudServerProfile {
  const MudServerProfile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.encoding,
    required this.endpoint,
    this.schemaVersion = mudServerProfileSchemaVersion,
    this.transport = MudTransportKind.tcp,
    this.lineEnding = MudLineEnding.lf,
    this.commands = const [],
    this.commandGroups = const [],
    this.defaultCommandGroup = '常用指令',
    this.parsers = const [],
    this.panels = const [],
    this.automations = const [],
    this.plugins = const [],
    this.viewMode = MudViewMode.jiumeng,
    this.terminalTheme = MudTerminalTheme.jiumeng,
    this.layout = const MudLayoutDefinition(),
    this.workbench = const MudWorkbenchDefinition(),
    this.connectCommands = const [],
    this.zjMappings = const {},
    this.metadata = const {},
  });

  final int schemaVersion;
  final String id;
  final String name;
  final MudProtocol protocol;
  final MudEncoding encoding;
  final MudEndpoint endpoint;
  final MudTransportKind transport;
  final MudLineEnding lineEnding;
  final List<MudCommand> commands;
  final List<MudCommandGroupDefinition> commandGroups;
  final String defaultCommandGroup;
  final List<MudParserRule> parsers;
  final List<MudPanelDefinition> panels;
  final List<MudAutomationRule> automations;
  final List<MudPluginDefinition> plugins;
  final MudViewMode viewMode;
  final MudTerminalTheme terminalTheme;
  final MudLayoutDefinition layout;
  final MudWorkbenchDefinition workbench;
  final List<String> connectCommands;
  final Map<String, MudZjMessageDefinition> zjMappings;
  final Map<String, Object?> metadata;

  MudPanelDefinition? panelById(String id) {
    for (final panel in panels) {
      if (panel.id == id) return panel;
    }
    return null;
  }

  String get lineSeparator => switch (lineEnding) {
    MudLineEnding.crlf => '\r\n',
    MudLineEnding.cr => '\r',
    MudLineEnding.lf => '\n',
  };

  MudZjMessageDefinition? zjMapping(String code) {
    final normalized = code.trim().toLowerCase();
    for (final entry in zjMappings.entries) {
      if (entry.key.trim().toLowerCase() == normalized) return entry.value;
    }
    return null;
  }

  factory MudServerProfile.fromJson(Map<String, dynamic> json) {
    json = _normalizeLegacyAnsiAdapter(json);
    final rawCommands = json['commands'] ?? json['bottomCommands'];
    final rawCommandGroups =
        json['commandGroups'] ?? json['commandCategories'] ?? json['groups'];
    final rawParsers = json['parsers'] ?? json['parserRules'];
    final rawPanels = json['panels'];
    final rawAutomations = json['automations'] ?? json['triggers'];
    final rawPlugins = json['plugins'] ?? json['scripts'];
    final rawZjMappings =
        json['zjMappings'] ??
        _objectMap(json['protocolMappings'])['zj'] ??
        _objectMap(json['wire'])['zj'];
    final rawEndpoint = _objectMap(json['endpoint']);
    if (rawEndpoint.isEmpty) {
      rawEndpoint.addAll({
        'host': json['host'] ?? json['ip'],
        'port': json['port'],
        'tls': json['tls'],
      });
    }

    final panelEntries = <String, dynamic>{};
    if (rawPanels is Map) {
      for (final entry in rawPanels.entries) {
        panelEntries['${entry.key}'] = entry.value;
      }
    }
    if (rawPanels is List) {
      for (final item in rawPanels) {
        final map = _objectMap(item);
        final id = _text(map['id'], _text(map['name'], 'panel'));
        panelEntries[id] = map;
      }
    }

    final parsedPanels = [
      for (final entry in panelEntries.entries)
        MudPanelDefinition.fromJson(entry.key, _objectMap(entry.value)),
    ]..sort((a, b) => a.order.compareTo(b.order));

    final commandGroupMaps = <Map<String, dynamic>>[];
    if (rawCommandGroups is List) {
      for (final item in rawCommandGroups) {
        if (item is Map) commandGroupMaps.add(_objectMap(item));
      }
    } else if (rawCommandGroups is Map) {
      for (final entry in rawCommandGroups.entries) {
        final id = '${entry.key}';
        final value = entry.value;
        if (value is Map) {
          final map = _objectMap(value);
          map.putIfAbsent('id', () => id);
          map.putIfAbsent('label', () => id);
          commandGroupMaps.add(map);
        } else if (value is List) {
          commandGroupMaps.add({'id': id, 'label': id, 'commands': value});
        }
      }
    }
    final commandGroups = [
      for (final item in commandGroupMaps)
        MudCommandGroupDefinition.fromJson(item),
    ]..sort((a, b) => a.order.compareTo(b.order));

    final commands = <MudCommand>[
      for (final item in _objectList(rawCommands))
        if (item is Map) MudCommand.fromJson(_objectMap(item)),
    ];
    final commandIds = {for (final command in commands) command.id};
    for (final group in commandGroups) {
      for (final command in group.commands) {
        if (command.command.trim().isEmpty) continue;
        if (!commandIds.add(command.id)) continue;
        commands.add(
          command.group == '常用'
              ? MudCommand(
                  id: command.id,
                  label: command.label,
                  command: command.command,
                  group: group.label,
                  icon: command.icon,
                  action: command.action,
                  confirm: command.confirm,
                  visible: command.visible,
                  interactive: command.interactive,
                  localOnly: command.localOnly,
                  popup: command.popup,
                  task: command.task,
                )
              : command,
        );
      }
    }

    return MudServerProfile(
      schemaVersion: (() {
        final version = _integer(json['schemaVersion']);
        return version < 1 ? 1 : version;
      })(),
      id: _text(json['id'], 'server'),
      name: _text(json['name'], _text(json['id'], '区服')),
      protocol: mudProtocolFromJson(json['protocol'] ?? json['mode']),
      encoding: mudEncodingFromJson(json['encoding']),
      endpoint: MudEndpoint.fromJson(rawEndpoint),
      transport: mudTransportKindFromJson(
        json['transport'] ?? json['transportType'],
      ),
      lineEnding: mudLineEndingFromJson(json['lineEnding']),
      commands: List.unmodifiable(commands),
      commandGroups: List.unmodifiable(commandGroups),
      defaultCommandGroup: _text(
        json['defaultCommandGroup'] ?? json['commandGroupFallback'],
        '常用指令',
      ).trim(),
      parsers: [
        for (final item in _objectList(rawParsers))
          if (item is Map) MudParserRule.fromJson(_objectMap(item)),
      ]..sort((a, b) => a.priority.compareTo(b.priority)),
      panels: List.unmodifiable(parsedPanels),
      automations: [
        for (final item in _objectList(rawAutomations))
          if (item is Map) MudAutomationRule.fromJson(_objectMap(item)),
      ],
      plugins: [
        for (final item in _objectList(rawPlugins))
          if (item is Map) MudPluginDefinition.fromJson(_objectMap(item)),
      ],
      viewMode: MudViewMode.values.firstWhere(
        (item) => item.name == _text(json['viewMode']),
        orElse: () => MudViewMode.jiumeng,
      ),
      terminalTheme: mudTerminalThemeFromJson(json['terminalTheme']),
      layout: MudLayoutDefinition.fromJson(_objectMap(json['layout'])),
      workbench: MudWorkbenchDefinition.fromJson(_objectMap(json['workbench'])),
      connectCommands: [
        for (final item in _objectList(json['connectCommands']))
          if (_text(item).trim().isNotEmpty) _text(item),
      ],
      zjMappings: Map.unmodifiable({
        for (final entry in _objectMap(rawZjMappings).entries)
          entry.key: MudZjMessageDefinition.fromJson(
            entry.key,
            _objectMap(entry.value),
          ),
      }),
      metadata: Map<String, Object?>.from(_objectMap(json['metadata'])),
    );
  }

  factory MudServerProfile.decode(String source) {
    return MudServerProfile.fromJson(
      jsonDecode(source) as Map<String, dynamic>,
    );
  }
}

/// 把旧梦 ANSI 适配包转换为 V2 的通用区服配置。
///
/// 旧适配包仍是用户可导入的配置来源。字段和行解析可以直接投影到
/// V2 事件模型，声明式命令则转换为可编辑的快捷命令。分段菜单保留原文
/// 的显示路径，等待用户在 V2 的弹窗/命令规则中继续补充行为。
Map<String, dynamic> _normalizeLegacyAnsiAdapter(Map<String, dynamic> source) {
  if (source['format'] != 'jiumeng-ansi-adapter') return source;
  final parsers = _objectMap(source['parsers']);
  final commands = <Map<String, Object?>>[];
  final commandIds = <String>{};
  final convertedParsers = <Map<String, Object?>>[];
  final commandGroups = <Map<String, Object?>>[];

  Map<String, Object?> legacyParameterField(Object? raw) {
    final parameter = _objectMap(raw);
    final name = _text(parameter['name'], '参数');
    final kind = _text(parameter['kind'], 'text').trim().toLowerCase();
    final sourceKind = _text(parameter['source'], 'input').trim().toLowerCase();
    final fieldKind = switch (kind) {
      'integer' || 'number' || 'positiveint' => 'number',
      'choice' || 'enum' => 'choice',
      'message' => 'message',
      _ => 'text',
    };
    final field = <String, Object?>{
      'id': name,
      'label': name,
      'kind': fieldKind,
      'required': parameter['optional'] != true,
      if (sourceKind == 'server') 'placeholder': '填写区服返回的内容',
    };
    if (parameter['maximum'] is num) {
      field['max'] = (parameter['maximum'] as num).toInt();
      if (fieldKind == 'number') field['min'] = 1;
    }
    if (parameter['catalogKey'] != null) {
      field['catalogKey'] = _text(parameter['catalogKey']);
    }
    if (parameter['query'] != null) {
      field['query'] = _text(parameter['query']);
    }
    return field;
  }

  Map<String, Object?> legacyCommand(
    String label,
    Map<String, dynamic> definition, {
    String? group,
    String? fallbackCommand,
    List<Map<String, Object?>> popupActions = const [],
  }) {
    final command = _text(
      definition['template'],
      fallbackCommand ?? label,
    ).trim();
    final parameters = _objectList(definition['parameters']);
    final fields = [
      for (final parameter in parameters)
        if (parameter is Map) legacyParameterField(parameter),
    ];
    final popup = <String, Object?>{
      'title': label.trim().isEmpty ? command : label.trim(),
      if (fields.isNotEmpty) 'fields': fields,
      if (popupActions.isNotEmpty) 'actions': popupActions,
      if (_text(definition['requirePattern']).isNotEmpty)
        'notice': '输入需满足：${_text(definition['requirePattern'])}',
      if (_text(definition['rejectPattern']).isNotEmpty)
        'notice': '输入限制：${_text(definition['rejectPattern'])}',
    };
    return {
      'id': 'legacy_${commandIds.length + 1}',
      'label': label.trim().isEmpty ? command : label.trim(),
      'command': command,
      'group': group ?? '旧梦适配',
      if (definition['confirm'] == true) 'confirm': true,
      if (fields.isNotEmpty || popupActions.isNotEmpty) ...{
        'interactive': true,
        'popup': popup,
      },
    };
  }

  void addCommand(
    String label,
    String command, {
    bool confirm = false,
    List<dynamic> parameters = const [],
    String? group,
    String? requirePattern,
    String? rejectPattern,
  }) {
    final normalized = command.trim();
    if (normalized.isEmpty) return;
    final signature = jsonEncode({
      'command': normalized,
      'parameters': parameters,
      'requirePattern': requirePattern,
      'rejectPattern': rejectPattern,
    });
    if (!commandIds.add(signature)) return;
    final definition = <String, dynamic>{
      'template': normalized,
      'parameters': parameters,
      'confirm': confirm,
      if (requirePattern != null) 'requirePattern': requirePattern,
      if (rejectPattern != null) 'rejectPattern': rejectPattern,
    };
    commands.add(
      legacyCommand(
        label,
        definition,
        group: group,
        fallbackCommand: normalized,
      )..['id'] = 'legacy_${commands.length + 1}',
    );
  }

  String? transform(List<dynamic> values) {
    for (final value in values) {
      switch ('$value'.trim()) {
        case 'trim':
          return 'trim';
        case 'collapseSpaces':
          return 'collapseSpaces';
        case 'lowerAscii':
          return 'lower';
        case 'upper':
          return 'upper';
        case 'positiveInt':
          return 'integer';
      }
    }
    return null;
  }

  Map<String, Object?> fieldMap(Object? raw) {
    final result = <String, Object?>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final field = _objectMap(entry.value);
        final pattern = _text(field['pattern']);
        if (pattern.isEmpty) continue;
        result['${entry.key}'] = {
          'pattern': pattern,
          'group': field['group'] is num ? (field['group'] as num).toInt() : 1,
          if (transform(_objectList(field['transforms'])) != null)
            'transform': transform(_objectList(field['transforms'])),
        };
      }
    } else if (raw is List) {
      for (final item in raw) {
        final field = _objectMap(item);
        final name = _text(field['name']);
        final pattern = _text(field['pattern']);
        if (name.isEmpty || pattern.isEmpty) continue;
        result[name] = {
          'pattern': pattern,
          'group': field['group'] is num ? (field['group'] as num).toInt() : 1,
          if (transform(_objectList(field['transforms'])) != null)
            'transform': transform(_objectList(field['transforms'])),
        };
      }
    }
    return result;
  }

  for (final entry in parsers.entries) {
    final parser = _objectMap(entry.value);
    final kind = _text(parser['kind']).toLowerCase();
    if (kind == 'sections') {
      final sections = <String, Object?>{};
      final refs = _objectMap(parser['sectionParserRefs']);
      for (final section in refs.entries) {
        final ref = _objectMap(parsers[section.value]);
        if (_text(ref['kind']).toLowerCase() != 'declaredcommands') continue;
        sections[section.key] = {
          'declarationPattern': _text(ref['declarationPattern']),
          'syntaxGroup': ref['syntaxGroup'] is num
              ? (ref['syntaxGroup'] as num).toInt()
              : 1,
          'labelGroup': ref['labelGroup'] is num
              ? (ref['labelGroup'] as num).toInt()
              : 2,
          'allowedCommands': _stringList(ref['allowedCommands']),
          'commandDeclarations': {
            for (final declaration in _objectMap(
              ref['commandDeclarations'],
            ).entries)
              declaration.key: [
                for (final item in _objectList(declaration.value))
                  if (item is Map)
                    legacyCommand(
                      declaration.key,
                      _objectMap(item),
                      group: section.key,
                    ),
              ],
          },
        };
      }
      if (sections.isNotEmpty && _text(parser['headingPattern']).isNotEmpty) {
        convertedParsers.add({
          'id': _text(entry.key, 'legacy_sections'),
          'kind': 'shortcuts',
          'pattern': _text(
            parser['requirePattern'],
            _text(parser['headingPattern']),
          ),
          'metadata': {
            'legacySections': true,
            'headingPattern': _text(parser['headingPattern']),
            'titleGroup': parser['titleGroup'] is num
                ? (parser['titleGroup'] as num).toInt()
                : 1,
            'sections': sections,
          },
        });
      }
      continue;
    }
    if (kind == 'declaredcommands') {
      final declarations = _objectMap(parser['commandDeclarations']);
      for (final declaration in declarations.entries) {
        final items = _objectList(declaration.value);
        if (items.isEmpty) {
          addCommand(declaration.key, declaration.key);
          continue;
        }
        for (final item in items) {
          final definition = _objectMap(item);
          addCommand(
            declaration.key,
            _text(definition['template'], declaration.key),
            confirm: definition['confirm'] == true,
            parameters: _objectList(definition['parameters']),
            requirePattern: _nullableText(definition['requirePattern']),
            rejectPattern: _nullableText(definition['rejectPattern']),
          );
        }
      }
      for (final command in _stringList(parser['rootCommands'])) {
        addCommand(command, command);
      }
      final numberedSources = _objectMap(parser['numberedSources']);
      for (final item in numberedSources.entries) {
        final source = _objectMap(item.value);
        final parameter = _text(source['parameter'], '编号');
        final command = item.key.replaceAll(RegExp(r'<[^>]+>'), '{$parameter}');
        addCommand(
          item.key,
          command,
          parameters: [
            {
              'name': parameter,
              'kind': 'identifier',
              'source': 'server',
              'optional': false,
              if (source['catalogKey'] != null)
                'catalogKey': source['catalogKey'],
              if (source['query'] != null) 'query': source['query'],
            },
          ],
        );
      }
      if (_text(parser['catalogMode']).toLowerCase() == 'products') {
        for (final raw in _stringList(parser['confirmCommands'])) {
          final command = raw
              .replaceAll(RegExp(r'<编号>'), '{编号}')
              .replaceAll(RegExp(r'<数量>'), '{数量}')
              .replaceAll('[数量]', '{数量}');
          final parameters = <Map<String, Object?>>[
            if (command.contains('{编号}') || raw.contains('编号'))
              {
                'name': '编号',
                'kind': 'identifier',
                'source': 'server',
                'optional': false,
                'catalogKey': 'products',
                'query': 'sgshop',
              },
            if (command.contains('{数量}'))
              {
                'name': '数量',
                'kind': 'integer',
                'source': 'input',
                'optional': true,
              },
          ];
          addCommand(raw, command, confirm: true, parameters: parameters);
        }
      }
      continue;
    }
    if (kind != 'fields' && kind != 'rows') continue;
    final fields = fieldMap(parser['fields']);
    for (final reference in [
      _text(parser['fieldParserRef']),
      _text(parser['itemParserRef']),
    ]) {
      if (reference.isEmpty) continue;
      fields.addAll(fieldMap(_objectMap(parsers[reference])['fields']));
    }
    if (fields.isEmpty && kind == 'fields') continue;
    final id = _text(entry.key, 'legacy_rule');
    final firstField = fields.values.firstOrNull as Map<String, Object?>?;
    convertedParsers.add({
      'id': id,
      'kind': kind == 'rows'
          ? (_text(entry.key)
                    .contains(RegExp(r'bag|item|inventory|roster|shop'))
                ? 'inventory'
                : 'attribute')
          : 'status',
      if (_text(parser['pattern']).isNotEmpty)
        'pattern': _text(parser['pattern'])
      else if (_text(parser['requirePattern']).isNotEmpty)
        'pattern': _text(parser['requirePattern'])
      else if (firstField != null)
        'pattern': firstField['pattern'],
      if (_text(parser['rowPattern']).isNotEmpty)
        'rowPattern': _text(parser['rowPattern']),
      if (fields.isNotEmpty) 'fields': fields,
      if (kind == 'rows') 'replace': true,
    });
  }

  final scope = _objectMap(source['scope']);
  final profiles = _stringList(scope['profiles']);
  final rawMenus = source['menus'];
  if (rawMenus is List) {
    for (final rawMenu in rawMenus) {
      if (rawMenu is! Map) continue;
      final menu = _objectMap(rawMenu);
      final menuCommands = <Map<String, Object?>>[];
      for (final rawCommand in _objectList(menu['commands'])) {
        final item = _objectMap(rawCommand);
        final command = _text(item['command']).trim();
        if (command.isEmpty || command.startsWith('_ansi_group')) continue;
        final converted = legacyCommand(_text(item['name'], command), {
          'template': command,
        }, group: _text(menu['name'], '旧梦适配'));
        menuCommands.add(converted);
        final signature = jsonEncode({'command': command, 'menu': menu['id']});
        if (commandIds.add(signature)) {
          commands.add({...converted, 'id': 'legacy_${commands.length + 1}'});
        }
      }
      if (menuCommands.isNotEmpty) {
        commandGroups.add({
          'id': _text(menu['id'], 'legacy_group'),
          'label': _text(menu['name'], '旧梦适配'),
          if (menu['listOnly'] == true) 'collapsed': true,
          'commands': menuCommands,
        });
      }
    }
  }

  final refreshCommandsByFamily = <String, String>{};
  for (final rawRule in _objectList(source['rules'])) {
    final rule = _objectMap(rawRule);
    final family = _text(rule['family']);
    final refresh = _text(rule['refreshCommand']);
    if (family.isNotEmpty && refresh.isNotEmpty) {
      refreshCommandsByFamily[family] = refresh;
    }
  }
  for (final rawRule in _objectList(source['rules'])) {
    final rule = _objectMap(rawRule);
    final match = _objectMap(rule['match']);
    final family = _text(rule['family'], _text(rule['id'], '旧梦操作'));
    final title = _text(_objectMap(rule['presentation'])['title'], family);
    final actions = <Map<String, Object?>>[];
    for (final rawAction in _objectList(rule['actions'])) {
      final action = _objectMap(rawAction);
      final command = _text(
        action['command'],
        refreshCommandsByFamily[_text(action['family'])] ?? '',
      );
      if (command.trim().isEmpty) continue;
      actions.add({
        'id': _text(action['id'], command),
        'label': _text(action['name'], command),
        'command': command,
      });
    }
    final exact = _stringList(match['exact']);
    for (final command in exact) {
      final definition = <String, dynamic>{
        'template': command,
        if (actions.isNotEmpty) 'actions': actions,
      };
      final converted = legacyCommand(
        title,
        definition,
        group: '旧梦适配',
        popupActions: actions,
      );
      final signature = jsonEncode({'command': command, 'rule': rule['id']});
      if (commandIds.add(signature)) {
        commands.add({...converted, 'id': 'legacy_${commands.length + 1}'});
      }
    }
    final template = _text(match['template']);
    if (template.isNotEmpty) {
      final parameters = _objectList(match['parameters']);
      final convertedTemplate = template.replaceAllMapped(
        RegExp(r'\{([A-Za-z0-9_\u3400-\u9fff]+)\}'),
        (match) => '{${match.group(1)}}',
      );
      final definition = <String, dynamic>{
        'template': convertedTemplate,
        'parameters': parameters,
      };
      final converted = legacyCommand(
        title,
        definition,
        group: '旧梦适配',
        popupActions: actions,
      );
      final signature = jsonEncode({
        'command': convertedTemplate,
        'rule': rule['id'],
      });
      if (commandIds.add(signature)) {
        commands.add({...converted, 'id': 'legacy_${commands.length + 1}'});
      }
    }
  }
  return {
    'id': _text(source['id'], 'legacy-ansi-adapter'),
    'name': _text(source['name'], _text(source['id'], '旧梦 ANSI 适配')),
    'protocol': 'ansi',
    'encoding': 'auto',
    'transport': 'tcp',
    'lineEnding': 'crlf',
    'endpoint': {'host': '', 'port': 0},
    'commandGroups': commandGroups,
    'commands': commands,
    'parsers': convertedParsers,
    'metadata': {
      'legacyAdapter': true,
      'legacyAdapterId': _text(source['id']),
      'legacyAdapterProfile': profiles.isEmpty ? '' : profiles.first,
      'legacyAdapterParserCount': parsers.length,
      'legacyAdapterMenuCount': _objectList(source['menus']).length,
      'endpointRequired': true,
      'custom': true,
    },
  };
}
