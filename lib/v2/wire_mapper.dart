part of 'wire.dart';

class MudProtocolEventMapper {
  const MudProtocolEventMapper._();

  static List<MudEvent> fromAnsiAmp(String payload, {DateTime? receivedAt}) {
    final match = RegExp(r'^jsoninv_chunk\s+(\d+)\/(\d+)\s+([\s\S]*)$')
        .firstMatch(payload.trim());
    if (match == null) return const [];
    final index = int.tryParse(match.group(1) ?? '');
    final total = int.tryParse(match.group(2) ?? '');
    if (index == null || total == null || index < 1 || total < index) {
      return const [];
    }
    try {
      final value = jsonDecode(match.group(3)!);
      if (value is! Map) return const [];
      return _ansiAmpInventoryEvents(
        Map<String, Object?>.from(
          value.map((key, item) => MapEntry('$key', item)),
        ),
        receivedAt: receivedAt,
      );
    } on FormatException {
      return const [];
    }
  }

  static List<MudEvent> _ansiAmpInventoryEvents(
    Map<String, Object?> snapshot, {
    DateTime? receivedAt,
  }) {
    final rawItems = <({Map<String, Object?> value, String location})>[];
    final equipped = snapshot['equipped'];
    if (equipped is Map) {
      void addEquipped(Object? raw) {
        if (raw is Map) {
          rawItems.add((
            value: Map<String, Object?>.from(
              raw.map((key, item) => MapEntry('$key', item)),
            ),
            location: 'equipment',
          ));
        }
      }

      for (final item in equipped.values) {
        if (item is List) {
          for (final value in item) {
            addEquipped(value);
          }
        } else {
          addEquipped(item);
        }
      }
    }
    final bag = snapshot['bag'];
    if (bag is List) {
      for (final item in bag) {
        if (item is Map) {
          rawItems.add((
            value: Map<String, Object?>.from(
              item.map((key, value) => MapEntry('$key', value)),
            ),
            location: 'inventory',
          ));
        }
      }
    }
    if (rawItems.isEmpty) {
      return [
        MudEvent(
          kind: MudEventKind.inventory,
          source: 'ansi-amp-jsoninv',
          text: '',
          data: const {
            'empty': true,
            'location': 'inventory',
            'replaceScope': 'all',
          },
          receivedAt: receivedAt,
        ),
      ];
    }
    final events = <MudEvent>[];
    for (var index = 0; index < rawItems.length; index++) {
      final item = rawItems[index];
      final id = _string(item.value['id'] ?? item.value['key']).trim();
      final name = _string(item.value['name'] ?? id).trim();
      if (id.isEmpty || name.isEmpty) continue;
      final category = item.location == 'equipment'
          ? _ansiAmpEquipmentCategory(item.value)
          : _string(item.value['category'], '随身物品');
      final fields = _scalarFields(item.value);
      final actions = item.location == 'equipment'
          ? _ansiAmpEquipmentActions(id, item.value)
          : mudInventoryActions(id, name: name);
      events.add(
        MudEvent(
          kind: MudEventKind.inventory,
          source: 'ansi-amp-jsoninv',
          text: name,
          fields: {
            'id': id,
            'name': name,
            'category': category,
            'location': item.location,
            if (item.value['count'] != null)
              'count': _string(item.value['count']),
            ...fields,
          },
          data: {
            'replace': index == 0,
            'replaceScope': 'all',
            'actions': actions,
            'location': item.location,
            'category': category,
          },
          receivedAt: receivedAt,
        ),
      );
    }
    return events;
  }

  static String _ansiAmpEquipmentCategory(Map<String, Object?> item) {
    if (item['is_faxiang'] == true) return '已装备·法相';
    if (item['is_yihuo'] == true) return '已装备·异火';
    if (item['is_traditional_fabao'] == true) return '已装备·法宝';
    if (item['is_soulring'] == true) return '已装备·魂环';
    if (item['is_weapon'] == true || item['weapon_type_name'] != null) {
      return '已装备·武器';
    }
    return '已装备·防具';
  }

  static List<Map<String, Object?>> _ansiAmpEquipmentActions(
    String id,
    Map<String, Object?> item,
  ) {
    if (item['is_yihuo'] == true && item['yihuo_slot'] != null) {
      return [
        {
          'id': 'unequip_$id',
          'label': '卸下',
          'command': 'yihuo unequip ${_string(item['yihuo_slot'])}',
        },
      ];
    }
    if (item['is_soulring'] == true) {
      return [
        {'id': 'unequip_$id', 'label': '卸下', 'command': 'soulring unequip'},
      ];
    }
    return [
      {'id': 'unequip_$id', 'label': '卸下', 'command': 'remove $id'},
    ];
  }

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
    if (normalizedCode == 'region_map' || normalizedCode == 'map') {
      return [
        MudEvent(
          kind: MudEventKind.room,
          source: code.isEmpty ? 'map' : code,
          text: '',
          data: {'map': data},
          receivedAt: receivedAt,
        ),
      ];
    }
    if (normalizedCode == 'world_object_button' ||
        normalizedCode == 'world_object') {
      final items = rawData is List ? rawData : [rawData];
      return [
        MudEvent(
          kind: MudEventKind.room,
          source: code,
          text: '',
          data: {
            'entities': [
              for (final item in items)
                if (item is Map)
                  {
                    ..._map(item),
                    if (_map(item)['cmd'] != null) 'id': _map(item)['cmd'],
                    if (_map(item)['name'] != null) 'name': _map(item)['name'],
                  },
            ],
          },
          receivedAt: receivedAt,
        ),
      ];
    }
    if (normalizedCode == 'remove_world_object_button') {
      return [
        MudEvent(
          kind: MudEventKind.room,
          source: code,
          text: '',
          data: {'removeObject': _string(json['cmd'] ?? data['cmd'])},
          receivedAt: receivedAt,
        ),
      ];
    }
    if (normalizedCode == 'update_obj_data') {
      return [
        MudEvent(
          kind: MudEventKind.room,
          source: code,
          text: '',
          data: {
            'entities': [data],
            'replaceObjects': false,
          },
          receivedAt: receivedAt,
        ),
      ];
    }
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
          data: {
            'actions': rawActions is List ? rawActions : const [],
            if (data['fields'] is List) 'fields': data['fields'],
            if (data['options'] is List) 'options': data['options'],
          },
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
    MudServerProfile? profile,
    DateTime? receivedAt,
  }) {
    final configured = profile?.zjMapping(code);
    if (configured != null) {
      return _fromConfiguredZj(configured, body, receivedAt: receivedAt);
    }
    return _fromLegacyZj(code, body, profile: profile, receivedAt: receivedAt);
  }

  static List<MudEvent> _fromConfiguredZj(
    MudZjMessageDefinition definition,
    String body, {
    DateTime? receivedAt,
  }) {
    final cleanBody = MudAnsiTerminal.stripAnsi(body);
    final commandBody = _preserveZjMenuMarkers(body);
    final parser = definition.parser;
    final kind = definition.kind == MudEventKind.unknown
        ? switch (parser) {
            'stats' || 'status' => MudEventKind.status,
            'commands' || 'shortcuts' => MudEventKind.shortcuts,
            'popup' || 'dialog' || 'meridians' => MudEventKind.popup,
            'chat' => MudEventKind.chat,
            'room' => MudEventKind.room,
            'inventory' => MudEventKind.inventory,
            _ => MudEventKind.text,
          }
        : definition.kind;
    final fields = <String, String>{};
    final data = <String, Object?>{...definition.metadata};

    if (parser == 'stats' || parser == 'status') {
      fields.addAll(
        _zjStats(cleanBody, prefixPattern: definition.bodyPrefixPattern),
      );
    }
    if (parser == 'meridians') {
      final meridians = _parseMeridianData(cleanBody);
      if (meridians != null) data.addAll(meridians);
    }
    fields.addAll(_zjFields(definition, body, cleanBody));

    if (parser == 'commands' || parser == 'shortcuts') {
      final items = _pairCommands(
        commandBody,
        keyed: definition.keyed,
        separator: definition.separator,
        prefixPattern: definition.bodyPrefixPattern,
      );
      data['items'] = items;
      data['replace'] = definition.replace;
      data['catalogKey'] =
          '${definition.metadata['catalogKey'] ?? definition.code}'.trim();
      data['catalogEntries'] = items;
      if (kind == MudEventKind.room) {
        data['exits'] = [
          for (final item in items)
            _string(item['command'] ?? item['id'] ?? item['label']),
        ];
      }
    } else if (parser == 'popup' || parser == 'dialog') {
      data['actions'] = _popupCommands(
        commandBody,
        separator: definition.separator,
        actionSeparator: definition.actionSeparator,
        prefixPattern: definition.bodyPrefixPattern,
      );
    } else if (kind == MudEventKind.room && fields['exits'] != null) {
      data['exits'] = _splitExitNames(fields['exits']!);
    }

    final text = fields['text'] ?? cleanBody;
    if (kind == MudEventKind.inventory && parser == 'inventory') {
      return _configuredZjInventory(
        definition,
        cleanBody,
        receivedAt: receivedAt,
      );
    }
    if (kind == MudEventKind.shortcuts) {
      return [
        MudEvent(
          kind: kind,
          source: definition.code,
          text: '',
          fields: fields,
          data: data,
          receivedAt: receivedAt,
        ),
      ];
    }
    if (kind == MudEventKind.chat) {
      fields.putIfAbsent('channel', () => definition.channel ?? 'all');
    }
    return [
      MudEvent(
        kind: kind,
        source: definition.code,
        text: text,
        fields: {
          ...fields,
          if (kind == MudEventKind.popup && definition.title != null)
            'title': definition.title!,
          if (kind == MudEventKind.popup && definition.type != null)
            'type': definition.type!,
          if (kind == MudEventKind.chat && definition.channel != null)
            'channel': definition.channel!,
        },
        data: data,
        receivedAt: receivedAt,
      ),
    ];
  }

  static List<MudEvent> _fromLegacyZj(
    String code,
    String body, {
    MudServerProfile? profile,
    DateTime? receivedAt,
  }) {
    final cleanBody = MudAnsiTerminal.stripAnsi(body);
    final commandBody = _preserveZjMenuMarkers(body);
    if (cleanBody.contains('穴道') || cleanBody.contains('奇经八脉属性')) {
      final meridians = _parseMeridianData(cleanBody);
      if (meridians != null) {
        return [
          MudEvent(
            kind: MudEventKind.popup,
            source: code,
            text: cleanBody,
            fields: {'title': '经脉', 'type': 'meridians'},
            data: {
              ...meridians,
              'actions': _legacyZjCommands(code, commandBody),
            },
            receivedAt: receivedAt,
          ),
        ];
      }
    }
    switch (code) {
      case '000':
        return [
          MudEvent(
            kind: MudEventKind.unknown,
            source: code,
            text: cleanBody,
            data: {'control': cleanBody.trim()},
            receivedAt: receivedAt,
          ),
        ];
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
            data: {'exits': _pairExitNames(cleanBody, keyed: true)},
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
              'items': _pairCommands(commandBody, keyed: true),
            },
            receivedAt: receivedAt,
          ),
        ];
      case '005':
        return [
          MudEvent(
            kind: MudEventKind.room,
            source: code,
            text: cleanBody,
            data: {'objects': _pairObjects(cleanBody, profile: profile)},
            receivedAt: receivedAt,
          ),
        ];
      case '905':
        return [
          MudEvent(
            kind: MudEventKind.unknown,
            source: code,
            text: cleanBody,
            data: {'removeObject': cleanBody.trim()},
            receivedAt: receivedAt,
          ),
        ];
      case '903':
        return [
          MudEvent(
            kind: MudEventKind.room,
            source: code,
            text: '',
            data: {'removeExit': cleanBody.trim()},
            receivedAt: receivedAt,
          ),
        ];
      case '913':
        return [
          MudEvent(
            kind: MudEventKind.room,
            source: code,
            text: '',
            data: const {'clearExits': true, 'exits': <String>[]},
            receivedAt: receivedAt,
          ),
        ];
      case '011':
      case '286':
        return [
          MudEvent(
            kind: MudEventKind.room,
            source: code,
            text: cleanBody,
            data: {'map': cleanBody, 'mapData': _parseMapPayload(cleanBody)},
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
      case '014':
        return [
          MudEvent(
            kind: MudEventKind.popup,
            source: code,
            text: '服务端请求执行一条指令。',
            fields: {'title': '服务端请求', 'type': 'request'},
            data: {
              'actions': [
                {
                  'id': 'zj_request_$code',
                  'label': '执行请求',
                  'command': cleanBody,
                },
              ],
            },
            receivedAt: receivedAt,
          ),
        ];
      case '017':
        return [
          MudEvent(
            kind: MudEventKind.unknown,
            source: code,
            text: cleanBody,
            data: {'combatActive': false},
            receivedAt: receivedAt,
          ),
        ];
      case '022':
        return [
          MudEvent(
            kind: MudEventKind.room,
            source: code,
            text: cleanBody,
            data: {'objectHp': _parseObjectHp(cleanBody)},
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
        final fields = _isZjStatsBody(cleanBody)
            ? _zjStats(cleanBody)
            : const <String, String>{};
        if (fields.isNotEmpty) {
          return [
            MudEvent(
              kind: MudEventKind.status,
              source: code,
              text: cleanBody,
              fields: fields,
              receivedAt: receivedAt,
            ),
          ];
        }
        return [
          MudEvent(
            kind: MudEventKind.popup,
            source: code,
            text: cleanBody,
            fields: {'title': code, 'type': 'dialog'},
            data: {'actions': _legacyZjCommands(code, commandBody)},
            receivedAt: receivedAt,
          ),
        ];
      case '007':
        final fields = _isZjStatsBody(cleanBody)
            ? _zjStats(cleanBody)
            : const <String, String>{};
        return [
          if (fields.isNotEmpty)
            MudEvent(
              kind: MudEventKind.status,
              source: code,
              text: cleanBody,
              fields: fields,
              receivedAt: receivedAt,
            )
          else
            MudEvent(
              kind: MudEventKind.popup,
              source: code,
              text: cleanBody,
              fields: {'title': code, 'type': 'dialog'},
              data: {'actions': _legacyZjCommands(code, commandBody)},
              receivedAt: receivedAt,
            ),
        ];
      case '008':
      case '009':
        final items = _legacyZjCommands(code, commandBody);
        return [
          MudEvent(
            kind: MudEventKind.shortcuts,
            source: code,
            text: '',
            data: {
              'replace': code == '008',
              'items': items,
              'actions': items,
              'catalogKey': 'zj_$code',
              'catalogEntries': items,
              'catalogReplace': code == '008',
            },
            receivedAt: receivedAt,
          ),
        ];
      case '020':
        final items = _legacyZjCommands(code, commandBody);
        return [
          MudEvent(
            kind: MudEventKind.popup,
            source: code,
            text: cleanBody,
            fields: {'title': code, 'type': code == '020' ? 'menu' : 'dialog'},
            data: {
              'actions': items,
              'catalogKey': 'zj_$code',
              'catalogEntries': items,
              'catalogReplace': true,
            },
            receivedAt: receivedAt,
          ),
        ];
      case '010':
        final confirmation = _zjConfirmation(cleanBody);
        return [
          MudEvent(
            kind: MudEventKind.popup,
            source: code,
            text: confirmation['title'] as String,
            fields: {'title': '确认行事', 'type': 'confirmation'},
            data: confirmation,
            receivedAt: receivedAt,
          ),
        ];
      case '013':
        return [
          MudEvent(
            kind: MudEventKind.popup,
            source: code,
            text: cleanBody,
            fields: {'title': '江湖长卷', 'type': 'page'},
            data: {
              'actions': const [
                {'id': 'page_prev', 'label': '上一页', 'command': 'b'},
                {'id': 'page_next', 'label': '下一页', 'command': 'n'},
              ],
              'cancelCommand': 'q',
            },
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

  static Map<String, String> _zjFields(
    MudZjMessageDefinition definition,
    String body,
    String cleanBody,
  ) {
    final fields = <String, String>{};
    for (final entry in definition.fields.entries) {
      final rule = entry.value;
      final source = switch (rule.source.trim().toLowerCase()) {
        'body' || 'raw' => body,
        'code' => definition.code,
        _ => cleanBody,
      };
      var value = source;
      if (rule.pattern != null && rule.pattern!.isNotEmpty) {
        try {
          final match = RegExp(
            rule.pattern!,
            multiLine: true,
          ).firstMatch(source);
          if (match == null) {
            value = rule.fallback ?? '';
          } else {
            value = match.group(rule.group) ?? rule.fallback ?? '';
          }
        } on FormatException {
          value = rule.fallback ?? '';
        }
      } else if (rule.fallback != null && value.isEmpty) {
        value = rule.fallback!;
      }
      value = _transformZjValue(value, rule.transform);
      if (value.isNotEmpty) fields[entry.key] = value;
    }
    return fields;
  }

  static List<MudEvent> _configuredZjInventory(
    MudZjMessageDefinition definition,
    String body, {
    DateTime? receivedAt,
  }) {
    final clean = _stripZjPrefix(body, definition.bodyPrefixPattern);
    final rows = clean.split(RegExp(r'\r?\n'));
    final events = <MudEvent>[];
    for (final row in rows) {
      if (row.trim().isEmpty) continue;
      final fields = _zjFields(definition, row, row);
      final name = fields['name'] ?? row.trim();
      final eventFields = <String, String>{
        ...fields,
        'id': fields['id'] ?? name,
        'name': name,
        'count': fields['count'] ?? '1',
      };
      events.add(
        MudEvent(
          kind: MudEventKind.inventory,
          source: definition.code,
          text: name,
          fields: eventFields,
          data: {
            ...definition.metadata,
            'replace': definition.replace && events.isEmpty,
            if (definition.metadata['actions'] is List)
              'actions': definition.metadata['actions'],
          },
          receivedAt: receivedAt,
        ),
      );
    }
    return events;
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
      final rawActions = item['actions'] ?? item['cmds'];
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
          data: {
            'replace': index == 0,
            if (rawActions is List) 'actions': rawActions,
          },
          receivedAt: receivedAt,
        ),
      );
    }
    return events;
  }

  static List<Map<String, Object?>> _pairCommands(
    String body, {
    bool keyed = false,
    String separator = r'\$zj#',
    String prefixPattern = r'^\$[\d,]+#',
  }) {
    final clean = _stripZjPrefix(body, prefixPattern);
    RegExp splitPattern;
    try {
      splitPattern = compileMudRegExp(separator);
    } on FormatException {
      splitPattern = RegExp(r'\$zj#');
    }
    return [
      for (final item in clean.split(splitPattern))
        if (item.isNotEmpty) _commandMapFromPair(item, keyed: keyed),
    ];
  }

  static Map<String, Object?> _parseMapPayload(String body) {
    final trimmed = _stripZjPrefix(body, r'^\$[\d,]+#').trim();
    if (trimmed.isEmpty) return const {};
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries) '${entry.key}': entry.value,
        };
      }
    } on FormatException {
      // 文本地图保留原文，GPS 层仍可依据房间和出口逐步建图。
    }
    final regionMap = _parseTextRegionMap(trimmed);
    if (regionMap != null) return regionMap;
    return {'text': trimmed};
  }

  /// 解析旧 ZJ 服返回的 ANSI 区域地图。
  ///
  /// 旧服地图使用房名与连线字符排版，没有稳定的 JSON 外壳。这里保留
  /// 房名、网格坐标和可证明的相邻连线，后续 GPS 仍可继续合并实时房间数据。
  static Map<String, Object?>? _parseTextRegionMap(String source) {
    final lines = source.replaceAll(r'$br#', '\n').split(RegExp(r'\r?\n'));
    final heading = lines.indexWhere(
      (line) =>
          RegExp(r'即时地图显示|实时地图显示|即时地图v[\d.]+.*地图大小')
              .hasMatch(MudAnsiTerminal.stripAnsi(line)),
    );
    if (heading < 0 || heading + 1 >= lines.length) return null;

    const connectors = '—─━－-|｜│┃|／/\\↑↓←→↖↗↘↙';
    bool isConnector(String value) => connectors.contains(value);
    bool isSpace(String value) => value == ' ' || value == '\u3000';

    final rooms = <Map<String, Object?>>[];
    final glyphs = <(int, int, String)>[];
    final roomByPosition = <String, int>{};
    final maxRows = RegExp(r'地图大小[：:]\s*(\d+)\/(\d+)')
        .firstMatch(MudAnsiTerminal.stripAnsi(lines[heading]));
    final rowLimit = maxRows == null
        ? lines.length - heading - 1
        : (int.tryParse(maxRows.group(2) ?? '') ?? 0) * 2 + 1;

    for (
      var row = 0;
      row < rowLimit && heading + 1 + row < lines.length;
      row++
    ) {
      final line = MudAnsiTerminal.stripAnsi(lines[heading + 1 + row]);
      if (RegExp(r'^(?:提示|说明|>\s*=?未完继续)').hasMatch(line.trim())) break;
      var column = 0;
      while (column < line.length) {
        final rune = line.substring(column, column + 1);
        if (isSpace(rune)) {
          column++;
          continue;
        }
        if (isConnector(rune)) {
          glyphs.add((column, row, rune));
          column++;
          continue;
        }
        final start = column;
        while (column < line.length) {
          final next = line.substring(column, column + 1);
          if (isSpace(next) || isConnector(next)) break;
          column++;
        }
        final name = line.substring(start, column).trim();
        if (name.isEmpty) continue;
        final index = rooms.length;
        rooms.add({'id': 'zj-map-$index', 'name': name, 'x': start, 'y': row});
        roomByPosition['$start,$row'] = index;
        if (rooms.length >= 600) return null;
      }
    }
    if (rooms.length < 2) return null;

    final edges = <Map<String, Object?>>[];
    for (final glyph in glyphs) {
      final (x, y, value) = glyph;
      final diagonal = '／/\\↖↗↘↙'.contains(value);
      final horizontal = '—─━－-|←→'.contains(value);
      final dx = horizontal || diagonal ? 1 : 0;
      final dy = horizontal ? 0 : 1;
      final first = roomByPosition['${x - dx},${y - dy}'];
      final second = roomByPosition['${x + dx},${y + dy}'];
      if (first == null || second == null || first == second) continue;
      edges.add({
        'from': rooms[first]['id'],
        'to': rooms[second]['id'],
        'direction': value,
      });
    }
    if (edges.isEmpty) return null;
    return {'rooms': rooms, 'edges': edges, 'text': source};
  }

  static Map<String, Object?> _parseObjectHp(String body) {
    final trimmed = body.trim();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final map = _map(decoded);
        return {
          'id': _string(map['id'] ?? map['key'] ?? map['cmd']),
          'name': _string(map['name'] ?? map['label']),
          'hp': _string(map['hp'] ?? map['current'] ?? map['value']),
          'hpMax': _string(map['hpMax'] ?? map['max'] ?? map['maximum']),
        };
      }
    } on FormatException {
      // 旧 ZJ 服常用对象代号:当前/上限或对象名:当前/上限。
    }
    final match = RegExp(r'^\s*([^:：=]+)\s*[:：=]\s*(\d+)\s*(?:/|／)\s*(\d+)\s*$')
        .firstMatch(trimmed);
    if (match != null) {
      return {
        'id': match.group(1)!.trim(),
        'name': match.group(1)!.trim(),
        'hp': match.group(2)!,
        'hpMax': match.group(3)!,
      };
    }
    final numbers = RegExp(r'\d+').allMatches(trimmed).toList();
    return {
      'id': trimmed.split(RegExp(r'[|,， ]')).first,
      'name': trimmed.split(RegExp(r'[|,， ]')).first,
      if (numbers.isNotEmpty) 'hp': numbers.first.group(0),
      if (numbers.length > 1) 'hpMax': numbers[1].group(0),
    };
  }

  static Map<String, Object?>? _parseMeridianData(String source) {
    final clean = source
        .replaceAll(r'$br#', '\n')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return null;

    final bonuses = <Map<String, Object?>>[];
    for (final line
        in source.replaceAll(r'$br#', '\n').split(RegExp(r'\r?\n'))) {
      final match = RegExp(r'^\s*([^：:]{2,12})\s*[：:]\s*(.+?)\s*$')
          .firstMatch(MudAnsiTerminal.stripAnsi(line));
      if (match == null) continue;
      final name = match.group(1)!.trim();
      final value = match.group(2)!.trim();
      if (name.contains('脉') && value.isNotEmpty) {
        bonuses.add({'name': name, 'value': value});
      }
    }
    if (clean.contains('奇经八脉属性') && bonuses.isNotEmpty) {
      return {'meridianBonuses': bonuses};
    }

    final heading = RegExp(r'[\[【](.+?)[\]】]\s*共\s*(\d+)\s*个穴道')
        .firstMatch(source);
    final progress = RegExp(r'已经冲开\s*(\d+)\s*个\s*还有\s*(\d+)\s*个未冲开')
        .firstMatch(source);
    if (heading == null || progress == null) return null;
    final total = int.tryParse(heading.group(2)!);
    final opened = int.tryParse(progress.group(1)!);
    if (total == null || opened == null || total < 1 || opened < 0) return null;
    final body = source.substring(heading.end, progress.start);
    final points = RegExp(r'([^\s、，,]+?)穴')
        .allMatches(body)
        .map((match) => match.group(1)!.trim())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (points.isEmpty) return null;
    return {
      'meridians': [
        {
          'name': heading.group(1)!.trim(),
          'total': total,
          'opened': opened.clamp(0, total),
          'points': [
            for (var index = 0; index < points.length; index++)
              {'name': points[index], 'opened': index < opened},
          ],
        },
      ],
    };
  }

  static List<String> _pairExitNames(String body, {bool keyed = false}) {
    return [
      for (final item in _pairCommands(body, keyed: keyed))
        _string(item['command'] ?? item['id'] ?? item['label']),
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

  static List<Map<String, Object?>> _popupCommands(
    String body, {
    String separator = r'\$zj#',
    String actionSeparator = '|',
    String prefixPattern = r'^\$[\d,]+#',
  }) {
    final commands = <Map<String, Object?>>[];
    final clean = _stripZjPrefix(body, prefixPattern);
    RegExp splitPattern;
    try {
      splitPattern = compileMudRegExp(separator);
    } on FormatException {
      splitPattern = RegExp(r'\$zj#');
    }
    for (final item in clean.split(splitPattern)) {
      final at = item.indexOf(actionSeparator);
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

  static List<Map<String, Object?>> _legacyZjCommands(
    String code,
    String body,
  ) {
    final separator = code == '020' ? r'\$z2#' : r'\$(?:zj|z2)#';
    final clean = _stripZjPrefix(body, r'^\$[\d,]+#');
    RegExp splitPattern;
    try {
      splitPattern = compileMudRegExp(separator);
    } on FormatException {
      splitPattern = RegExp(r'\$zj#');
    }
    final items = <Map<String, Object?>>[];
    for (final raw in clean.split(splitPattern)) {
      final item = raw.replaceAll(r'$br#', '\n').trim();
      if (item.isEmpty) continue;
      final pipe = item.indexOf('|');
      if (pipe > 0 && pipe + 1 < item.length) {
        final command = item.substring(pipe + 1).trim();
        final label = item.substring(0, pipe).trim();
        items.add(_legacyZjCommandMap(label, command));
        continue;
      }
      final first = item.indexOf(':');
      if (first < 1) continue;
      final key = item.substring(0, first).trim();
      final second = item.indexOf(':', first + 1);
      final label = item
          .substring(first + 1, second < 0 ? item.length : second)
          .trim();
      final command = (second < 0 ? key : item.substring(second + 1)).trim();
      if (label.isEmpty || command.isEmpty) continue;
      items.add(_legacyZjCommandMap(label, command, id: key));
    }
    return items;
  }

  static Map<String, Object?> _legacyZjCommandMap(
    String label,
    String command, {
    String? id,
  }) {
    final menuStart = command.indexOf('\x1b020');
    if (menuStart < 0) {
      return {'id': id ?? command, 'label': label, 'command': command};
    }
    final parentCommand = command.substring(0, menuStart).trim();
    final menu = _legacyZjCommands('020', command.substring(menuStart + 4));
    return {
      'id': id ?? parentCommand,
      'label': label,
      'command': parentCommand,
      if (menu.isNotEmpty) 'popup': {'title': label, 'actions': menu},
    };
  }

  static bool _isZjStatsBody(String body) {
    final clean = _stripZjPrefix(body, r'^\$[^#]*#');
    return clean.contains('║') &&
        RegExp(r'[^║:：]+[:：][^║:：]+[:：]').hasMatch(clean);
  }

  static Map<String, Object?> _zjConfirmation(String payload) {
    final hasDh = payload.contains(r'$dh#');
    final parts = payload.split(hasDh ? r'$dh#' : r'$zj#');
    final orders = <String>[];
    String? cancel;
    var initial = '1';
    var titleParts = <String>[];
    for (final part in parts) {
      if (part.startsWith('ok11.')) {
        orders.add(part.substring(5));
      } else if (part.startsWith('no11.')) {
        cancel = part.substring(5);
      } else if (part.startsWith('numb.')) {
        final value = part.substring(5).trim();
        if (RegExp(r'^[1-9]\d*$').hasMatch(value)) initial = value;
      } else {
        titleParts.add(part);
      }
    }
    if (!hasDh && parts.length > 1 && orders.isEmpty) {
      orders.add(parts[1]);
      titleParts = [parts.first];
      if (parts.length > 2 && RegExp(r'^[1-9]\d*$').hasMatch(parts[2])) {
        initial = parts[2];
      }
    }
    final title = titleParts
        .join('\n')
        .replaceAll(r'$br#', '\n')
        .replaceAll(r'$exp#', '经验：')
        .replaceAll(r'$god#', '金钱：')
        .replaceAll(r'$obj#', '物品：');
    return {
      'confirmationOrders': orders,
      if (cancel != null) 'cancelCommand': cancel,
      'quantity':
          orders.any((order) => order.contains(r'$N')) ||
          parts.any((part) => part.startsWith('numb.')),
      'quantityInitial': int.tryParse(initial) ?? 1,
      'title': title.isEmpty ? '请确认当前操作' : title,
    };
  }

  static List<Map<String, Object?>> _pairObjects(
    String body, {
    MudServerProfile? profile,
  }) {
    final values = _pairCommands(body, keyed: false);
    return [for (final item in values) _objectFromPair(item, profile: profile)];
  }

  static Map<String, Object?> _objectFromPair(
    Map<String, Object?> item, {
    MudServerProfile? profile,
  }) {
    final command = _string(item['command'] ?? item['label']).trim();
    final target = command.replaceFirst(RegExp(r'^look\s+'), '').trim();
    final name = _string(item['label']).trim();
    final kind = _string(item['kind'] ?? item['type'], '人物').trim();
    final vendor =
        item['vendor'] == true ||
        kind.toLowerCase().contains('vendor') ||
        kind.contains('商店') ||
        kind.contains('掌柜');
    final definitions = mudObjectActionDefinitions(
      profile?.metadata['objectActions'],
    );
    return {
      'id': target,
      'name': name,
      'kind': kind,
      if (target.isNotEmpty)
        'actions': mudObjectActions(
          target,
          vendor: vendor,
          lookCommand: command.startsWith('look ') ? command : null,
          definitions: definitions.isEmpty ? null : definitions,
        ),
    };
  }

  static Map<String, String> _zjStats(
    String body, {
    String prefixPattern = r'^\$[^#]*#',
  }) {
    final clean = _stripZjPrefix(body, prefixPattern);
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

  static String _stripZjPrefix(String body, String pattern) {
    try {
      return body.replaceFirst(compileMudRegExp(pattern), '');
    } on FormatException {
      return body;
    }
  }

  static String _preserveZjMenuMarkers(String body) {
    const placeholder = '\uE020';
    return MudAnsiTerminal.stripAnsi(body.replaceAll('\x1b020', placeholder))
        .replaceAll(placeholder, '\x1b020');
  }

  static String _transformZjValue(String value, String? transform) {
    return switch (transform) {
      'trim' => value.trim(),
      'lower' || 'lowerAscii' => value.toLowerCase(),
      'upper' => value.toUpperCase(),
      'integer' => value.replaceAll(',', '').trim(),
      'collapseSpaces' => value.trim().replaceAll(RegExp(r'\s+'), ' '),
      _ => value,
    };
  }

  static List<String> _splitExitNames(String value) {
    return value
        .split(RegExp(r'[,，、|/\\\s]+'))
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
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
