part of 'wire.dart';

class MudProtocolEventMapper {
  const MudProtocolEventMapper._();

  static List<MudEvent> fromJson(Object? value, {DateTime? receivedAt}) {
    if (value is List) {
      return [
        for (final item in value) ...fromJson(item, receivedAt: receivedAt),
      ];
    }
    final json = _map(value);
    if (json.isEmpty) return const [];
    final code = _string(json['code'] ?? json['type']);
    final rawData = json['data'] ?? json;
    final data = _map(rawData);
    final normalizedCode = code.trim().toLowerCase();
    if (code == 'beibao_system') {
      final context = data['context'] ?? _map(data['data'])['context'];
      return _inventoryEvents(context, receivedAt: receivedAt);
    }
    if (code == 'myscore' ||
        code == 'stats' ||
        code == 'hp' ||
        normalizedCode == 'status' ||
        normalizedCode == 'attribute' ||
        normalizedCode == 'attributes') {
      return [
        MudEvent(
          kind: MudEventKind.status,
          source: code,
          text: _string(json['title'], '人物属性'),
          fields: _scalarFields(data),
          receivedAt: receivedAt,
        ),
      ];
    }
    if (code == 'room' ||
        code == 'room_info' ||
        code == 'Room.Info' ||
        normalizedCode == 'roominfo') {
      return [_roomEvent(data, code, receivedAt)];
    }
    if (normalizedCode == 'inventory' ||
        normalizedCode == 'items' ||
        normalizedCode == 'inventory.list') {
      return _inventoryEvents(
        data['items'] ?? data['inventory'] ?? rawData,
        receivedAt: receivedAt,
      );
    }
    if (normalizedCode == 'shortcuts' ||
        normalizedCode == 'quickcommands' ||
        normalizedCode == 'commands' ||
        normalizedCode == 'menu') {
      final rawItems = data['items'] ?? data['commands'] ?? rawData;
      return [
        MudEvent(
          kind: MudEventKind.shortcuts,
          source: code.isEmpty ? 'json' : code,
          text: '',
          data: {
            'replace': data['replace'] == true || json['replace'] == true,
            'items': rawItems is List ? rawItems : const [],
          },
          receivedAt: receivedAt,
        ),
      ];
    }
    if (normalizedCode == 'popup' ||
        normalizedCode == 'dialog' ||
        normalizedCode == 'modal') {
      final rawActions = data['actions'] ?? json['actions'];
      return [
        MudEvent(
          kind: MudEventKind.popup,
          source: code.isEmpty ? 'json' : code,
          text: _string(data['text'] ?? json['text'] ?? json['message']),
          fields: {
            'title': _string(data['title'] ?? json['title'], '提示'),
            'type': _string(data['kind'] ?? json['kind'], 'info'),
          },
          data: {'actions': rawActions is List ? rawActions : const []},
          receivedAt: receivedAt,
        ),
      ];
    }
    if (code == 'chat' || code == 'channel') {
      return [
        MudEvent(
          kind: MudEventKind.chat,
          source: code,
          text: _string(data['text'] ?? json['msg'], jsonEncode(data)),
          fields: {
            'channel': _string(data['channel'] ?? json['channel'], 'all'),
            if (data['sender'] != null) 'sender': _string(data['sender']),
          },
          receivedAt: receivedAt,
        ),
      ];
    }
    if (code == 'Char.Vitals') {
      return [
        MudEvent(
          kind: MudEventKind.status,
          source: code,
          text: '人物状态',
          fields: _scalarFields(data),
          receivedAt: receivedAt,
        ),
      ];
    }
    if (code == 'message' || code == '405' || code == '299') {
      return [
        MudEvent(
          kind: MudEventKind.text,
          source: code,
          text: _string(json['msg'] ?? data['msg'] ?? json['title']),
          receivedAt: receivedAt,
        ),
      ];
    }
    final context = data['context'];
    if (context is List) {
      return _inventoryEvents(context, receivedAt: receivedAt);
    }
    if (json['text'] != null) {
      return [
        MudEvent(
          kind: MudEventKind.text,
          source: code.isEmpty ? 'json' : code,
          text: _string(json['text']),
          receivedAt: receivedAt,
        ),
      ];
    }
    return [
      MudEvent(
        kind: MudEventKind.unknown,
        source: code.isEmpty ? 'json' : code,
        text: const JsonEncoder.withIndent('  ').convert(json),
        data: json,
        receivedAt: receivedAt,
      ),
    ];
  }

  static List<MudEvent> fromGmcp(String raw, {DateTime? receivedAt}) {
    final separator = raw.indexOf(' ');
    final module = separator < 0 ? raw : raw.substring(0, separator);
    final body = separator < 0 ? '{}' : raw.substring(separator + 1);
    try {
      final data = _map(jsonDecode(body));
      if (module == 'Char.Vitals') {
        return [
          MudEvent(
            kind: MudEventKind.status,
            source: module,
            text: '人物状态',
            fields: _scalarFields(data),
            receivedAt: receivedAt,
          ),
        ];
      }
      if (module == 'Room.Info') {
        return [_roomEvent(data, module, receivedAt)];
      }
      if (module == 'Char.Items.List' || module == 'Char.Items') {
        final items = data['items'] ?? data['inventory'];
        return _inventoryEvents(items, receivedAt: receivedAt);
      }
      if (module.startsWith('Comm.') || module == 'channel') {
        return [
          MudEvent(
            kind: MudEventKind.chat,
            source: module,
            text: _string(data['text'] ?? data['message'], jsonEncode(data)),
            fields: {
              'channel': _string(data['channel'], module),
              if (data['sender'] != null) 'sender': _string(data['sender']),
            },
            receivedAt: receivedAt,
          ),
        ];
      }
      return [
        MudEvent(
          kind: MudEventKind.unknown,
          source: module,
          text: 'GMCP $raw',
          data: data,
          receivedAt: receivedAt,
        ),
      ];
    } on FormatException {
      return [
        MudEvent(
          kind: MudEventKind.unknown,
          source: module,
          text: 'GMCP $raw',
          receivedAt: receivedAt,
        ),
      ];
    }
  }

  static List<MudEvent> fromZj(
    String code,
    String body, {
    DateTime? receivedAt,
  }) {
    final cleanBody = MudAnsiTerminal.stripAnsi(body);
    switch (code) {
      case '002':
        return [
          MudEvent(
            kind: MudEventKind.room,
            source: code,
            text: cleanBody,
            fields: {'name': cleanBody},
            receivedAt: receivedAt,
          ),
        ];
      case '003':
        return [
          MudEvent(
            kind: MudEventKind.room,
            source: code,
            text: cleanBody,
            data: {'exits': _pairCommands(cleanBody, keyed: true)},
            receivedAt: receivedAt,
          ),
        ];
      case '004':
        return [
          MudEvent(
            kind: MudEventKind.room,
            source: code,
            text: cleanBody,
            fields: {'description': cleanBody},
            receivedAt: receivedAt,
          ),
        ];
      case '006':
      case '021':
        return [
          MudEvent(
            kind: MudEventKind.shortcuts,
            source: code,
            text: '',
            data: {
              'replace': true,
              'items': _pairCommands(cleanBody, keyed: true),
            },
            receivedAt: receivedAt,
          ),
        ];
      case '012':
        return [
          MudEvent(
            kind: MudEventKind.status,
            source: code,
            text: cleanBody,
            fields: _zjStats(cleanBody),
            receivedAt: receivedAt,
          ),
        ];
      case '100':
        return [
          MudEvent(
            kind: MudEventKind.chat,
            source: code,
            text: cleanBody,
            fields: {'channel': 'all'},
            receivedAt: receivedAt,
          ),
        ];
      case '001':
      case '007':
      case '008':
      case '009':
      case '010':
      case '013':
      case '020':
        return [
          MudEvent(
            kind: MudEventKind.popup,
            source: code,
            text: cleanBody,
            fields: {'title': code, 'type': code == '020' ? 'menu' : 'dialog'},
            data: {'actions': _popupCommands(cleanBody, code)},
            receivedAt: receivedAt,
          ),
        ];
      case '015':
      case '016':
        return [
          MudEvent(
            kind: MudEventKind.text,
            source: code,
            text: cleanBody,
            receivedAt: receivedAt,
          ),
        ];
      default:
        return [
          MudEvent(
            kind: MudEventKind.unknown,
            source: code,
            text: cleanBody.isEmpty ? code : cleanBody,
            receivedAt: receivedAt,
          ),
        ];
    }
  }

  static MudEvent _roomEvent(
    Map<String, Object?> data,
    String source,
    DateTime? receivedAt,
  ) {
    final rawExits = data['exits'];
    final exits = rawExits is Map
        ? rawExits.keys.map((key) => '$key').toList(growable: false)
        : rawExits is List
        ? rawExits.map((item) => '$item').toList(growable: false)
        : const <String>[];
    return MudEvent(
      kind: MudEventKind.room,
      source: source,
      text: _string(data['description'] ?? data['desc']),
      fields: {
        if (data['id'] != null) 'id': _string(data['id']),
        if (data['name'] != null) 'name': _string(data['name']),
        if (data['title'] != null && data['name'] == null)
          'name': _string(data['title']),
        if (data['description'] != null)
          'description': _string(data['description'])
        else if (data['desc'] != null)
          'description': _string(data['desc']),
      },
      data: {'exits': exits},
      receivedAt: receivedAt,
    );
  }

  static List<MudEvent> _inventoryEvents(
    Object? value, {
    DateTime? receivedAt,
  }) {
    if (value is! List) return const [];
    final events = <MudEvent>[];
    for (var index = 0; index < value.length; index++) {
      final item = _map(value[index]);
      final name = _string(item['name'] ?? item['label'] ?? item['text']);
      if (name.isEmpty) continue;
      events.add(
        MudEvent(
          kind: MudEventKind.inventory,
          source: 'structured-inventory',
          text: name,
          fields: {
            'id': _string(item['id'] ?? item['key'], name),
            'name': name,
            'count': _string(
              item['count'] ?? item['amount'] ?? item['quantity'],
              '1',
            ),
            if (item['category'] != null) 'category': _string(item['category']),
            if (item['location'] != null) 'location': _string(item['location']),
          },
          data: {'replace': index == 0},
          receivedAt: receivedAt,
        ),
      );
    }
    return events;
  }

  static List<Map<String, Object?>> _pairCommands(
    String body, {
    bool keyed = false,
  }) {
    final clean = body.replaceFirst(RegExp(r'^\$[\d,]+#'), '');
    return [
      for (final item in clean.split('\$zj#'))
        if (item.isNotEmpty) _commandMapFromPair(item, keyed: keyed),
    ];
  }

  static Map<String, Object?> _commandMapFromPair(
    String item, {
    required bool keyed,
  }) {
    final first = item.indexOf(':');
    if (first < 0) {
      return {'id': item, 'label': item, 'command': ''};
    }
    if (!keyed) {
      return {
        'id': item.substring(first + 1),
        'label': item.substring(0, first),
        'command': item.substring(first + 1),
      };
    }
    final second = item.indexOf(':', first + 1);
    final key = item.substring(0, first);
    final label = item.substring(first + 1, second < 0 ? item.length : second);
    final command = second < 0 ? key : item.substring(second + 1);
    return {'id': key, 'label': label, 'command': command};
  }

  static List<Map<String, Object?>> _popupCommands(String body, String code) {
    final separator = code == '020' ? '\$z2#' : '\$zj#';
    final commands = <Map<String, Object?>>[];
    for (final item
        in body.replaceFirst(RegExp(r'^\$[\d,]+#'), '').split(separator)) {
      final at = item.indexOf('|');
      if (at >= 0 && item.substring(at + 1).isNotEmpty) {
        commands.add({
          'id': item.substring(at + 1),
          'label': item.substring(0, at),
          'command': item.substring(at + 1),
        });
      }
    }
    return commands;
  }

  static Map<String, String> _zjStats(String body) {
    final clean = body.replaceFirst(RegExp(r'^\$[^#]*#'), '');
    final fields = <String, String>{};
    for (final cell in clean.split('║')) {
      if (cell.isEmpty) continue;
      final parts = cell.split(':');
      final raw = parts.first;
      final domain = parts.length > 1 ? parts[1] : '';
      final absolute = raw.startsWith('·');
      final labelMatch = RegExp(r'^(.*?)([万亿兆京]?)\.(\d+)$')
          .firstMatch(raw.replaceFirst('·', ''));
      final label = labelMatch == null
          ? raw.replaceFirst('·', '')
          : '${labelMatch.group(1)}${labelMatch.group(2)!.isEmpty ? '' : '（${labelMatch.group(2)}）'}';
      if (label.isEmpty) continue;
      final numbers = domain.split('/');
      if (absolute) {
        fields[label] = labelMatch?.group(3) ?? domain;
      } else if (numbers.length >= 2 && numbers.first.isNotEmpty) {
        fields[label] = '${numbers.first} / ${numbers.last}';
      } else {
        fields[label] = domain.isEmpty ? label : domain;
      }
    }
    return fields;
  }

  static Map<String, String> _scalarFields(Map<String, Object?> data) {
    final fields = <String, String>{};
    void visit(Map<String, Object?> values, [String prefix = '']) {
      for (final entry in values.entries) {
        if (entry.key == 'code' || entry.key == 'type' || entry.key == 'data') {
          continue;
        }
        final key = prefix.isEmpty ? entry.key : '$prefix.${entry.key}';
        final value = entry.value;
        if (value is Map) {
          visit(_map(value), key);
        } else if (value is String || value is num || value is bool) {
          fields[key] = '$value';
          fields.putIfAbsent(entry.key, () => '$value');
        }
      }
    }

    visit(data);
    return fields;
  }

  static Map<String, Object?> _map(Object? value) {
    if (value is Map<String, Object?>) return value;
    if (value is Map) {
      return {for (final entry in value.entries) '${entry.key}': entry.value};
    }
    return const {};
  }

  static String _string(Object? value, [String fallback = '']) {
    if (value == null) return fallback;
    final text = '$value';
    return text.isEmpty ? fallback : text;
  }
}
