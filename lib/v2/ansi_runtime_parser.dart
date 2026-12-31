/*
 * [INPUT]: 已解码的 ANSI 文本帧、用户 JSON 规则产生的事件与会话命令。
 * [OUTPUT]: 房间、属性、背包和聊天的跨帧统一事件。
 * [POS]: ANSI 协议运行时状态层。它补足 JSON 正则无法表达的连续采集状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'events.dart';
import 'object_actions.dart';
import 'protocol.dart';
import 'terminal.dart';

class MudAnsiRuntimeParser {
  MudAnsiRuntimeParser([MudServerProfile? profile])
    : _objectActionDefinitions = _readObjectActionDefinitions(profile),
      _inventoryActionDefinitions = _readActionDefinitions(
        profile,
        'inventoryActions',
      ),
      _skillActionDefinitions = _readActionDefinitions(profile, 'skillActions'),
      _shopActionDefinitions = _readActionDefinitions(profile, 'shopActions'),
      _vendorPatterns = _readVendorPatterns(profile),
      _personPatterns = _readPatterns(profile, 'personPatterns'),
      _interaction = _AnsiInteractionState(),
      _environment = _AnsiEnvironmentState();

  final _room = _AnsiRoomState();
  final _status = _AnsiStatusState();
  final _inventory = _AnsiInventoryState();
  final _skills = _AnsiSkillState();
  final _shop = _AnsiShopState();
  final _AnsiInteractionState _interaction;
  final _AnsiEnvironmentState _environment;
  final List<Map<String, Object?>> _objectActionDefinitions;
  final List<Map<String, Object?>> _inventoryActionDefinitions;
  final List<Map<String, Object?>> _skillActionDefinitions;
  final List<Map<String, Object?>> _shopActionDefinitions;
  final List<RegExp> _vendorPatterns;
  final List<RegExp> _personPatterns;

  static List<Map<String, Object?>> _readObjectActionDefinitions(
    MudServerProfile? profile,
  ) => mudObjectActionDefinitions(profile?.metadata['objectActions']);

  static List<Map<String, Object?>> _readActionDefinitions(
    MudServerProfile? profile,
    String key,
  ) => mudObjectActionDefinitions(profile?.metadata[key]);

  static List<RegExp> _readVendorPatterns(MudServerProfile? profile) {
    return _readPatterns(profile, 'vendorPatterns');
  }

  static List<RegExp> _readPatterns(MudServerProfile? profile, String key) {
    final raw = profile?.metadata[key];
    final values = raw is List
        ? raw
        : raw is String
        ? [raw]
        : const [];
    final patterns = <RegExp>[];
    for (final item in values) {
      try {
        patterns.add(RegExp('$item'));
      } on FormatException {
        // Ignore one invalid optional profile pattern and keep other rules.
      }
    }
    return patterns;
  }

  void beginCommand(String command) {
    final value = command.trim().toLowerCase();
    _status.begin(value);
    _inventory.begin(value);
    _interaction.begin(
      value,
      _objectActionDefinitions,
      _inventoryActionDefinitions,
      _vendorPatterns,
    );
    _skills.begin(value, _skillActionDefinitions);
    _shop.begin(value, _shopActionDefinitions);
    _environment.begin(value);
  }

  List<MudEvent> parse(
    String text, {
    required List<MudEvent> configuredEvents,
    DateTime? receivedAt,
  }) {
    if (text.isEmpty) return configuredEvents;
    final clean = MudAnsiTerminal.stripAnsi(text)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final runtime = <MudEvent>[];
    final roomEvents = <MudEvent>[];
    final statusFields = <String, String>{};
    final inventoryEvents = <MudEvent>[];
    final skillEvents = <MudEvent>[];
    final shopEvents = <MudEvent>[];
    final chatEvents = <MudEvent>[];
    final interactionEvents = <MudEvent>[];
    final environmentEvents = <MudEvent>[];

    for (final rawLine in clean.split('\n')) {
      final line = rawLine.trimRight();
      final roomOutput = _room.observe(
        line,
        objectActionDefinitions: _objectActionDefinitions,
        inventoryActionDefinitions: _inventoryActionDefinitions,
        vendor: _isVendorLine(line),
        person: _isPersonLine(line),
      );
      if (roomOutput != null) {
        roomEvents.add(
          MudEvent(
            kind: MudEventKind.room,
            source: 'ansi-runtime-room',
            text: line,
            fields: {
              if (roomOutput.name != null) 'name': roomOutput.name!,
              if (roomOutput.description != null)
                'description': roomOutput.description!,
              if (roomOutput.id != null) 'id': roomOutput.id!,
            },
            data: {
              if (roomOutput.exits != null) 'exits': roomOutput.exits!,
              if (roomOutput.entities != null) 'entities': roomOutput.entities!,
              if (roomOutput.entities != null)
                'replaceObjects': roomOutput.replaceObjects,
            },
            receivedAt: receivedAt,
          ),
        );
      }

      final values = _status.observe(line);
      if (values.isNotEmpty) statusFields.addAll(values);

      final item = _inventory.observe(line);
      if (item != null) inventoryEvents.add(item);

      final skill = _skills.observe(line, receivedAt: receivedAt);
      if (skill != null) skillEvents.add(skill);

      final shop = _shop.observe(line, receivedAt: receivedAt);
      if (shop != null) shopEvents.add(shop);

      final chat = _parseChat(line, receivedAt);
      if (chat != null) chatEvents.add(chat);

      final interaction = _interaction.observe(line, receivedAt: receivedAt);
      if (interaction != null) interactionEvents.add(interaction);

      final environment = _environment.observe(line, receivedAt: receivedAt);
      if (environment != null) environmentEvents.add(environment);
    }

    if (roomEvents.isNotEmpty) {
      if (configuredEvents.any((event) => event.kind == MudEventKind.room)) {
        runtime.addAll(
          roomEvents.where(
            (event) =>
                event.data['entities'] is List ||
                event.data['object'] is Map ||
                event.data['objectHp'] is Map,
          ),
        );
      } else {
        runtime.addAll(roomEvents);
      }
    }
    if (statusFields.isNotEmpty) {
      if (!configuredEvents.any(
        (event) =>
            event.kind == MudEventKind.status ||
            event.kind == MudEventKind.attribute,
      )) {
        runtime.add(
          MudEvent(
            kind: MudEventKind.status,
            source: 'ansi-runtime-status-fallback',
            text: text,
            fields: statusFields,
            receivedAt: receivedAt,
          ),
        );
      }
    }
    if (inventoryEvents.isNotEmpty) {
      if (!configuredEvents.any(
        (event) => event.kind == MudEventKind.inventory,
      )) {
        runtime.addAll(inventoryEvents);
      }
    }
    if (skillEvents.isNotEmpty &&
        !configuredEvents.any(
          (event) =>
              event.kind == MudEventKind.popup ||
              event.kind == MudEventKind.shortcuts,
        )) {
      runtime.addAll(skillEvents);
    }
    if (shopEvents.isNotEmpty &&
        !configuredEvents.any(
          (event) =>
              event.kind == MudEventKind.popup ||
              event.kind == MudEventKind.shortcuts,
        )) {
      runtime.addAll(shopEvents);
    }
    if (chatEvents.isNotEmpty &&
        !configuredEvents.any((event) => event.kind == MudEventKind.chat)) {
      runtime.addAll(chatEvents);
    }
    if (interactionEvents.isNotEmpty &&
        !configuredEvents.any((event) => event.kind == MudEventKind.popup)) {
      runtime.addAll(interactionEvents);
    }
    if (environmentEvents.isNotEmpty &&
        !configuredEvents.any((event) => event.kind == MudEventKind.popup)) {
      runtime.addAll(environmentEvents);
    }
    return [...configuredEvents, ...runtime];
  }

  void clear() {
    _room.clear();
    _status.clear();
    _inventory.clear();
    _skills.clear();
    _shop.clear();
    _interaction.clear();
    _environment.clear();
  }

  bool _isVendorLine(String line) =>
      _vendorPatterns.any((pattern) => pattern.hasMatch(line));

  bool _isPersonLine(String line) =>
      _personPatterns.any((pattern) => pattern.hasMatch(line));
}

class _AnsiSkillState {
  static final _row = RegExp(
    r'^\s*[□▪■☆*+\s]*([^()（）\r\n]{1,100}?)\s*[(（]([A-Za-z][A-Za-z0-9 _-]{0,79})[)）]\s*[-－┃│║|>＞]\s*(.*?)\s*$',
  );

  bool _active = false;
  List<Map<String, Object?>> _definitions = const [];
  final _lines = <String>[];

  void begin(String command, List<Map<String, Object?>> definitions) {
    _active = command.split(RegExp(r'\s+')).firstOrNull == 'skills';
    _definitions = definitions;
    _lines.clear();
  }

  MudEvent? observe(String line, {DateTime? receivedAt}) {
    if (!_active) return null;
    if (line.trim() == '>') {
      final event = _finish(receivedAt);
      clear();
      return event;
    }
    if (line.trim().isNotEmpty && _lines.length < 600) _lines.add(line);
    return null;
  }

  MudEvent? _finish(DateTime? receivedAt) {
    final rows = <({String name, String id, String detail})>[];
    for (final line in _lines) {
      final match = _row.firstMatch(line);
      if (match == null) continue;
      rows.add((
        name: match.group(1)!.trim(),
        id: match.group(2)!.trim(),
        detail: match.group(3)!.trim(),
      ));
    }
    if (rows.isEmpty) return null;
    final actions = <Map<String, Object?>>[];
    for (final row in rows) {
      final definitions = _definitions.isEmpty
          ? _defaultActions(row)
          : [
              for (final definition in _definitions)
                _expandAnsiDefinition(definition, {
                  'id': row.id,
                  'name': row.name,
                  'detail': row.detail,
                }),
            ];
      actions.addAll(definitions);
    }
    final body = _lines.join('\n').trim();
    return MudEvent(
      kind: MudEventKind.popup,
      source: 'ansi-runtime-skills',
      text: body,
      fields: {
        'id': 'ansi-skills',
        'title': '武学技能',
        'type': 'skills',
        'text': body,
      },
      data: {
        'actions': actions,
        'skills': [
          for (final row in rows)
            {'id': row.id, 'name': row.name, 'detail': row.detail},
        ],
      },
      receivedAt: receivedAt,
    );
  }

  List<Map<String, Object?>> _defaultActions(
    ({String name, String id, String detail}) row,
  ) => [
    {
      'id': 'practice_${row.id}',
      'label': '练习',
      'command': 'practice ${row.id}',
    },
    {
      'id': 'research_${row.id}',
      'label': '研究',
      'command': 'research ${row.id}',
    },
    {
      'id': 'enable_${row.id}',
      'label': '激发',
      'command': 'enable {category} ${row.id}',
      'interactive': true,
      'popup': {
        'title': '激发 · ${row.name}',
        'fields': [
          {'id': 'category', 'label': '激发门类', 'required': true},
        ],
      },
    },
    {
      'id': 'chskill_${row.id}',
      'label': '查看说明',
      'command': 'chskill ${row.id}',
    },
    {
      'id': 'abandon_${row.id}',
      'label': '放弃',
      'command': 'abandon ${row.id}',
      'confirm': true,
    },
  ];

  void clear() {
    _active = false;
    _definitions = const [];
    _lines.clear();
  }
}

class _AnsiShopState {
  static final _row = RegExp(
    r'^\s*(?:[（(]?\s*\d+\s*[）)]?\s*)?(.+?)\s*[(（]([A-Za-z][A-Za-z0-9 _-]{0,79})[)）]\s*(?:[:：]\s*|\s+)(.+?)\s*$',
  );
  static final _idRow = RegExp(
    r'^\s*(?:\d+[.、)]\s*)?(.+?)\s+ID\s*[:：]\s*([A-Za-z][A-Za-z0-9 _-]{0,79})(?:\s+(.+))?$',
    caseSensitive: false,
  );

  bool _active = false;
  String _merchant = '';
  List<Map<String, Object?>> _definitions = const [];
  final _lines = <String>[];

  void begin(String command, List<Map<String, Object?>> definitions) {
    final parts = command.trim().split(RegExp(r'\s+'));
    _active = parts.firstOrNull == 'shop' || parts.firstOrNull == 'list';
    _merchant = parts.length < 2
        ? ''
        : command.trim().substring(parts.first.length).trim();
    _definitions = definitions;
    _lines.clear();
  }

  MudEvent? observe(String line, {DateTime? receivedAt}) {
    if (!_active) return null;
    if (line.trim() == '>') {
      final event = _finish(receivedAt);
      clear();
      return event;
    }
    if (line.trim().isNotEmpty && _lines.length < 800) _lines.add(line);
    return null;
  }

  MudEvent? _finish(DateTime? receivedAt) {
    final products = <({String name, String id, String price})>[];
    for (final raw in _lines) {
      final line = raw.trim();
      var match = _row.firstMatch(line);
      if (match != null) {
        products.add((
          name: match.group(1)!.trim(),
          id: match.group(2)!.trim(),
          price: match.group(3)!.trim(),
        ));
        continue;
      }
      match = _idRow.firstMatch(line);
      if (match != null) {
        products.add((
          name: match.group(1)!.trim(),
          id: match.group(2)!.trim(),
          price: match.group(3)?.trim() ?? '',
        ));
      }
    }
    if (products.isEmpty) return null;
    final actions = <Map<String, Object?>>[];
    final entries = <Map<String, Object?>>[];
    for (final product in products) {
      final command = _purchaseCommand(product);
      entries.add({
        'id': product.id,
        'label': product.name,
        'subtitle': product.price,
        'command': command,
      });
      if (command.isEmpty) continue;
      if (_definitions.isEmpty) {
        actions.add({
          'id': 'buy_${product.id}',
          'label': '购买 · ${product.name}',
          'command': command,
        });
      } else {
        actions.addAll([
          for (final definition in _definitions)
            _expandAnsiDefinition(definition, {
              'id': product.id,
              'name': product.name,
              'price': product.price,
              'merchant': _merchant,
            }),
        ]);
      }
    }
    for (final line in _lines) {
      if (line.contains('[shop next]')) {
        actions.add({
          'id': 'shop_next',
          'label': '下一页',
          'command': 'shop next',
        });
      }
      if (line.contains('[shop prev]')) {
        actions.add({
          'id': 'shop_prev',
          'label': '上一页',
          'command': 'shop prev',
        });
      }
    }
    final body = _lines.join('\n').trim();
    return MudEvent(
      kind: MudEventKind.popup,
      source: 'ansi-runtime-shop',
      text: body,
      fields: {
        'id': 'ansi-shop',
        'title': _merchant.isEmpty ? '商店货单' : '商店货单 · $_merchant',
        'type': 'shop',
        'text': body,
      },
      data: {
        'actions': actions,
        'catalogKey': 'shop',
        'catalogReplace': true,
        'catalogEntries': entries,
      },
      receivedAt: receivedAt,
    );
  }

  String _purchaseCommand(({String name, String id, String price}) product) {
    if (product.price.contains('售罄') || product.price.contains('无货')) return '';
    return _merchant.isEmpty
        ? 'buy ${product.id}'
        : 'buy ${product.id} from $_merchant';
  }

  void clear() {
    _active = false;
    _merchant = '';
    _definitions = const [];
    _lines.clear();
  }
}

Map<String, Object?> _expandAnsiDefinition(
  Map<String, Object?> source,
  Map<String, String> values,
) {
  Object? expand(Object? value) {
    if (value is String) {
      var result = value;
      for (final entry in values.entries) {
        result = result
            .replaceAll('{{${entry.key}}}', entry.value)
            .replaceAll('{${entry.key}}', entry.value);
      }
      return result;
    }
    if (value is List) return [for (final item in value) expand(item)];
    if (value is Map) {
      return {
        for (final entry in value.entries) '${entry.key}': expand(entry.value),
      };
    }
    return value;
  }

  return Map<String, Object?>.from(expand(source) as Map);
}

class _AnsiInteractionState {
  static final _player = RegExp(
    r'^\s*(?:\d+[.、)]\s*)?(.{1,300}?)\s*[(（]([A-Za-z][A-Za-z0-9_-]{0,31}(?: [A-Za-z0-9_-]{1,31}){0,7})[)）](?:\s*[(（][Ll][Vv]\.?\s*\d{1,5}[)）])?\s*$',
  );
  static final _border = RegExp(r'^[\s─━═┄┈┉┅≡=+\-|丨┃║│┌┐└┘├┤┼·]*$');

  String _command = '';
  String _target = '';
  String _mode = '';
  List<Map<String, Object?>> _objectActions = const [];
  List<Map<String, Object?>> _inventoryActions = const [];
  List<RegExp> _vendorPatterns = const [];
  final _lines = <String>[];
  final _players = <String, Map<String, String>>{};

  void begin(
    String command,
    List<Map<String, Object?>> definitions,
    List<Map<String, Object?>> inventoryDefinitions,
    List<RegExp> vendorPatterns,
  ) {
    _command = command.trim();
    _target = '';
    _mode = '';
    _objectActions = definitions;
    _inventoryActions = inventoryDefinitions;
    _vendorPatterns = vendorPatterns;
    _lines.clear();
    _players.clear();
    if (_command.isEmpty) return;
    final parts = _command.split(RegExp(r'\s+'));
    final verb = parts.first.toLowerCase();
    if (verb == 'who') {
      _mode = 'who';
      return;
    }
    if (const {'look', 'hp', 'score', 'skills'}.contains(verb) &&
        parts.length > 1) {
      _target = _command.substring(parts.first.length).trim();
      if (_target.isNotEmpty) _mode = 'inspection';
    }
  }

  MudEvent? observe(String line, {DateTime? receivedAt}) {
    if (_mode.isEmpty) return null;
    final trimmed = line.trim();
    if (trimmed == '>') {
      final event = _finish(receivedAt);
      clear();
      return event;
    }
    if (trimmed.isEmpty || _lines.length >= 600) return null;
    _lines.add(line);
    if (_mode == 'who') _readPlayer(line);
    return null;
  }

  MudEvent? _finish(DateTime? receivedAt) {
    if (_lines.isEmpty) return null;
    final body = _lines.join('\n').trim();
    if (body.isEmpty) return null;
    if (_mode == 'who') {
      final actions = [
        for (final player in _players.values)
          {
            'id': 'look_${player['id']}',
            'label': '${player['name']} (${player['id']})',
            'command': 'look ${player['id']}',
          },
      ];
      return MudEvent(
        kind: MudEventKind.popup,
        source: 'ansi-runtime-who',
        text: body,
        fields: {
          'id': 'ansi-who',
          'title': '在线人物',
          'type': 'players',
          'text': body,
        },
        data: {'actions': actions},
        receivedAt: receivedAt,
      );
    }
    final person = _isPersonInspection(body);
    return MudEvent(
      kind: MudEventKind.popup,
      source: 'ansi-runtime-inspection',
      text: body,
      fields: {
        'id': 'ansi-inspection-$_target',
        'title': '${_command.split(RegExp(r'\s+')).first} · $_target',
        'type': person ? 'person' : 'object',
        'text': body,
      },
      data: {
        'actions': person
            ? mudObjectActions(
                _target,
                person: true,
                vendor: _vendorPatterns.any(
                  (pattern) => pattern.hasMatch(body),
                ),
                definitions: _objectActions.isEmpty ? null : _objectActions,
              )
            : mudInventoryActions(
                _target,
                definitions: _inventoryActions.isEmpty
                    ? null
                    : _inventoryActions,
              ),
      },
      receivedAt: receivedAt,
    );
  }

  void _readPlayer(String line) {
    final plain = line.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '').trim();
    if (plain.isEmpty || _border.hasMatch(plain)) return;
    final match = _player.firstMatch(plain);
    if (match == null) return;
    final id = match.group(2)!.trim().toLowerCase();
    _players.putIfAbsent(id, () => {'id': id, 'name': match.group(1)!.trim()});
  }

  bool _isPersonInspection(String body) {
    final verb = _command.split(RegExp(r'\s+')).first.toLowerCase();
    if (verb == 'hp' || verb == 'score' || verb == 'skills') return true;
    return RegExp(r'气血|氣血|内力|內力|玩家|人物|他|她|岁|歲|\bID\b').hasMatch(body);
  }

  void clear() {
    _command = '';
    _target = '';
    _mode = '';
    _objectActions = const [];
    _inventoryActions = const [];
    _vendorPatterns = const [];
    _lines.clear();
    _players.clear();
  }
}

class _AnsiEnvironmentState {
  static final _heading = RegExp(r'^你目前设定的环境(?:变数|变量)有[：:]$');
  static final _empty = RegExp(r'^(?:你目前)?没有设定任何环境(?:变数|变量)[。.]?$');
  static final _field = RegExp(r'^([A-Za-z][A-Za-z0-9_/-]{0,49})\s+(.+)$');
  static final _number = RegExp(r'^-?\d+(?:\.\d+)?$');

  bool _active = false;
  bool _collecting = false;
  final _values = <String, String>{};

  void begin(String command) {
    _active = command.trim().toLowerCase() == 'set';
    _collecting = false;
    _values.clear();
  }

  MudEvent? observe(String line, {DateTime? receivedAt}) {
    if (!_active) return null;
    final text = line.trim();
    if (text == '>') {
      if (!_collecting) return null;
      final event = _build(receivedAt);
      clear();
      return event;
    }
    if (_heading.hasMatch(text) || _empty.hasMatch(text)) {
      _collecting = true;
      return null;
    }
    if (!_collecting || text.isEmpty) return null;
    final match = _field.firstMatch(text);
    if (match == null || _values.length >= 200) return null;
    final raw = match.group(2)!.trim();
    String? value;
    if (raw.startsWith('"') && raw.endsWith('"')) {
      value = raw.substring(1, raw.length - 1);
    } else if (_number.hasMatch(raw)) {
      value = raw;
    }
    if (value != null && value.length <= 512) {
      _values[match.group(1)!] = value;
    }
    return null;
  }

  MudEvent _build(DateTime? receivedAt) {
    final lines = [
      for (final entry in _values.entries) '${entry.key} = ${entry.value}',
    ];
    final actions = <Map<String, Object?>>[
      for (final entry in _values.entries) ...[
        {
          'id': 'env_edit_${entry.key}',
          'label': '修改 ${entry.key}',
          'command': "set ${entry.key} ${r'$txt#'}",
          'interactive': true,
          'popup': {
            'title': '修改环境变量 · ${entry.key}',
            'fields': [
              {
                'id': 'value',
                'label': '变量值',
                'initialValue': entry.value,
                'required': true,
              },
            ],
          },
        },
        {
          'id': 'env_delete_${entry.key}',
          'label': '删除 ${entry.key}',
          'command': 'unset ${entry.key}',
          'confirm': true,
        },
      ],
      {
        'id': 'env_add',
        'label': '新增变量',
        'command': 'set {key} {value}',
        'interactive': true,
        'popup': {
          'title': '新增环境变量',
          'fields': [
            {'id': 'key', 'label': '变量名', 'required': true},
            {'id': 'value', 'label': '变量值', 'required': true},
          ],
        },
      },
      {'id': 'env_refresh', 'label': '刷新列表', 'command': 'set'},
    ];
    final body = lines.isEmpty ? '当前没有设定环境变量。' : lines.join('\n');
    return MudEvent(
      kind: MudEventKind.popup,
      source: 'ansi-runtime-environment',
      text: body,
      fields: {
        'id': 'ansi-environment',
        'title': '环境变量',
        'type': 'environment',
        'text': body,
      },
      data: {'actions': actions},
      receivedAt: receivedAt,
    );
  }

  void clear() {
    _active = false;
    _collecting = false;
    _values.clear();
  }
}

class _AnsiRoomOutput {
  const _AnsiRoomOutput({
    this.id,
    this.name,
    this.description,
    this.exits,
    this.entities,
    this.replaceObjects = false,
  });

  final String? id;
  final String? name;
  final String? description;
  final List<String>? exits;
  final List<Map<String, Object?>>? entities;
  final bool replaceObjects;
}

class _AnsiRoomState {
  static final _heading = RegExp(r'^[〖【\[「『]([^〗】\]」』\r\n]{1,80})[〗】\]」』]\s*$');
  static final _regionHeading = RegExp(
    r'^([\u3400-\u9fffA-Za-z0-9·]{1,80})\s+-\s*[(（]([\u3400-\u9fffA-Za-z0-9·]{1,80})[)）]\s*$',
  );
  static final _pkuxkxHeading = RegExp(
    r'^[★☆∞㊣\s]*([^\[\]\r\n]{1,80}?)\s+-\s*(?:\[[^\[\]\r\n]{1,36}\]\s*)+[★☆∞㊣\s]*$',
  );
  static final _exit = RegExp(
    r'^(?:(?:这里(?:明显|唯一)的(?:出口|出路|方向)(?:是|有))|(?:唯一|明显的\s*)?[〖【\[「『]\s*出口\s*[〗】\]」』]\s*[:：])\s*(.+?)\s*[。. ]*$',
  );
  static final _object = RegExp(
    r'^(.+?)\s*[(（]([A-Za-z][A-Za-z0-9 _-]{0,79})[)）](\s*[(（][Ll][Vv]\.?\s*\d{1,9}[)）])?(?:\s*[\[【][^\r\n]*[\]】])?\s*$',
  );
  static final _noExit = RegExp(r'^这里没有(?:任何)?明显的(?:出口|出路)。?$');

  String _name(String line) {
    final direct = _heading.firstMatch(line)?.group(1)?.trim();
    if (direct != null && direct != '输入时暂存讯息') return direct;
    return _regionHeading.firstMatch(line)?.group(1)?.trim() ??
        _pkuxkxHeading.firstMatch(line)?.group(1)?.trim() ??
        '';
  }

  bool collecting = false;
  bool exitsKnown = false;
  String roomName = '';
  final description = <String>[];
  final entities = <Map<String, Object?>>[];
  final occurrences = <String, int>{};

  _AnsiRoomOutput? observe(
    String raw, {
    List<Map<String, Object?>> objectActionDefinitions = const [],
    List<Map<String, Object?>> inventoryActionDefinitions = const [],
    bool vendor = false,
    bool person = false,
  }) {
    final isPrompt = raw.trim() == '>';
    final line = raw.replaceFirst(RegExp(r'^>\s*'), '').trim();
    if (isPrompt) {
      collecting = false;
      return null;
    }
    if (line.isEmpty) return null;
    final name = _name(line);
    if (name.isNotEmpty) {
      roomName = name;
      collecting = true;
      exitsKnown = false;
      description.clear();
      entities.clear();
      occurrences.clear();
      return _AnsiRoomOutput(
        id: name,
        name: name,
        description: '',
        exits: const [],
        entities: const [],
        replaceObjects: true,
      );
    }
    if (_noExit.hasMatch(line)) {
      exitsKnown = true;
      return _AnsiRoomOutput(
        id: roomName,
        name: roomName,
        description: description.join('\n').trim(),
        exits: const [],
      );
    }
    final exitMatch = _exit.firstMatch(line);
    if (exitMatch != null) {
      exitsKnown = true;
      final exits = _splitExitText(exitMatch.group(1)!);
      return _AnsiRoomOutput(
        id: roomName,
        name: roomName,
        description: description.join('\n').trim(),
        exits: exits,
      );
    }
    if (collecting && !exitsKnown) {
      if (description.length < 120) description.add(raw);
      return _AnsiRoomOutput(
        id: roomName,
        description: description.join('\n').trim(),
      );
    }
    if (collecting && exitsKnown && entities.length < 500) {
      final match = _object.firstMatch(line);
      if (match != null) {
        final baseId = match.group(2)!.trim().toLowerCase();
        final occurrence = (occurrences[baseId] ?? 0) + 1;
        occurrences[baseId] = occurrence;
        final id = occurrence == 1 ? baseId : '$baseId $occurrence';
        final isPerson = match.group(3) != null || vendor || person;
        final entityActions = isPerson
            ? mudObjectActions(
                id,
                person: true,
                vendor: vendor,
                definitions: objectActionDefinitions.isEmpty
                    ? null
                    : objectActionDefinitions,
              )
            : mudInventoryActions(
                id,
                name: match.group(1)!.trim(),
                definitions: inventoryActionDefinitions.isEmpty
                    ? null
                    : inventoryActionDefinitions,
              );
        final entity = <String, Object?>{
          'id': id,
          'name': match.group(1)!.trim(),
          'kind': isPerson ? '人物' : '物件',
          'actions': entityActions,
        };
        entities.add(entity);
        return _AnsiRoomOutput(
          id: roomName,
          entities: [entity],
          replaceObjects: false,
        );
      }
    }
    return null;
  }

  List<String> _splitExitText(String value) {
    return value
        .replaceFirst(RegExp(r'[。.]\s*$'), '')
        .split(RegExp(r'[、,，/|]|\s+(?:和|以及|and)\s+'))
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
  }

  void clear() {
    collecting = false;
    exitsKnown = false;
    roomName = '';
    description.clear();
    entities.clear();
    occurrences.clear();
  }
}

class _AnsiStatusState {
  static const _labels =
      r'中文\s*(?:姓名|名)|姓\s*名|名字|昵称|角色名|玩家名|等\s*级|级别|称\s*号|头衔|气\s*血|体\s*力|内\s*力|精\s*神|心\s*神|精\s*力|法\s*力|潜\s*能|战斗经验|经\s*验|武学|修为|道行|修炼|食物|饮水|福缘|根骨|悟性|身法|臂力|杀气|资历|玄关';
  static final _field = RegExp(
    '(?:^|[\\s┃║│｜])(?:[〖【\\[]\\s*)?($_labels)(?:\\s*[〗】\\]]\\s*)?(?:[:：]\\s*|\\s+)([^\\r\\n┃║│｜]+)',
  );
  static final _number = RegExp(
    r'^[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?(?:\s*/\s*[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?)?',
  );

  bool reading = false;

  void begin(String command) {
    reading = command == 'hp' || command == 'score' || command == 'stat';
  }

  Map<String, String> observe(String raw) {
    if (!reading) return const {};
    final line = raw.trim();
    if (line == '>') {
      reading = false;
      return const {};
    }
    final result = <String, String>{};
    for (final match in _field.allMatches(line)) {
      var name = (match.group(1) ?? '').replaceAll(RegExp(r'\s'), '');
      var value = (match.group(2) ?? '').trim();
      if (const {
        '中文姓名',
        '中文名',
        '姓名',
        '名字',
        '昵称',
        '角色名',
        '玩家名',
      }.contains(name)) {
        value = value.replaceFirst(RegExp(r'^\['), '').split(']').first;
        name = '姓名';
      } else if (const {'道行', '修为', '称号', '头衔', '等级', '级别'}.contains(name)) {
        value = value.split(RegExp(r'\s{2,}|[〖【]')).first.trim();
      } else {
        final number = _number.firstMatch(value);
        if (number == null) continue;
        value = number.group(0)!;
      }
      name = switch (name) {
        '武学' || '战斗经验' => '经验',
        '心神' => '精神',
        '体力' => '气血',
        '级别' => '等级',
        '头衔' => '称号',
        '修炼' => '修为',
        _ => name,
      };
      if (value.isNotEmpty) {
        result[name] = value;
      }
    }
    return result;
  }

  void clear() {
    reading = false;
  }
}

class _AnsiInventoryState {
  static final _heading = RegExp(r'^\s*(?:你的)?(?:行囊|背包|随身物品|物品栏)\s*(?:[：:]|$)');
  static final _row = RegExp(
    r'^\s*(?:\d+[.、)]\s*)?([^()（）\r\n]{1,100}?)\s*[（(]([A-Za-z][A-Za-z0-9_-]*(?: [A-Za-z0-9_-]+){0,7})[）)](?:\s*[（(][^()（）\r\n]{0,40}[）)])*(?:\s*[×xX]\s*([1-9]\d{0,8}))?\s*$',
  );
  static final _border = RegExp(r'^[\s─━═┄┈┉┅≡=+\-|丨┃║│┌┐└┘├┤┼·]*$');
  static final _chineseAmount = RegExp(
    r'^\s*([零〇一二两三四五六七八九十百千万亿]+|\d+)\s*[两文锭枚颗粒瓶块个张份包只件碗串朵根本把袋盒条壶付副匹支滴丸片枝]\s*(?=\S)',
  );
  bool capturing = false;
  bool emittedItem = false;
  final occurrences = <String, int>{};

  void begin(String command) {
    if (command == 'inventory' ||
        command == 'i' ||
        command == 'inv' ||
        command == 'bag' ||
        command == 'beibao') {
      capturing = true;
      emittedItem = false;
      occurrences.clear();
    }
  }

  MudEvent? observe(String raw) {
    final line = raw.trimRight();
    if (_heading.hasMatch(line)) {
      capturing = true;
      emittedItem = false;
      occurrences.clear();
      return MudEvent(
        kind: MudEventKind.inventory,
        source: 'ansi-runtime-inventory',
        text: line,
        data: const {'empty': true},
      );
    }
    if (!capturing) return null;
    if (line.trim() == '>' || line.trim().isEmpty) {
      if (line.trim() == '>') capturing = false;
      return null;
    }
    if (_border.hasMatch(line.trim())) return null;
    final match = _row.firstMatch(line);
    if (match == null) return null;
    final rawName = match.group(1)!.trim();
    final amount = _chineseAmount.firstMatch(rawName);
    final name = amount == null
        ? rawName
        : rawName.substring(amount.end).trim();
    final baseId = match.group(2)!.trim().toLowerCase();
    final occurrence = (occurrences[baseId] ?? 0) + 1;
    occurrences[baseId] = occurrence;
    final id = occurrence == 1 ? baseId : '$baseId $occurrence';
    final count =
        int.tryParse(match.group(3) ?? '') ??
        (amount == null ? 1 : _chineseNumber(amount.group(1)!));
    final event = MudEvent(
      kind: MudEventKind.inventory,
      source: 'ansi-runtime-inventory',
      text: name,
      fields: {'id': id, 'name': name, 'count': '$count', 'category': '随身物品'},
      data: {
        'replace': !emittedItem,
        'actions': mudInventoryActions(id, name: name),
      },
    );
    emittedItem = true;
    return event;
  }

  void clear() {
    capturing = false;
    emittedItem = false;
    occurrences.clear();
  }

  int _chineseNumber(String source) {
    final digits = <String, int>{
      '零': 0,
      '〇': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    final units = <String, int>{
      '十': 10,
      '百': 100,
      '千': 1000,
      '万': 10000,
      '亿': 100000000,
    };
    var total = 0;
    var section = 0;
    var number = 0;
    for (final character in source.split('')) {
      final digit = digits[character];
      if (digit != null) {
        number = digit;
        continue;
      }
      final unit = units[character];
      if (unit == null) continue;
      if (unit < 10000) {
        section += (number == 0 ? 1 : number) * unit;
      } else {
        total += (section + number) * unit;
        section = 0;
      }
      number = 0;
    }
    return total + section + number;
  }
}

MudEvent? _parseChat(String raw, DateTime? receivedAt) {
  final match = RegExp(
    r'^\s*>?\s*(?:\d{1,2}:\d{2}(?::\d{2})?\s*)?(?:\[|【|〖|『)([^\]】〗』\r\n]{1,40})(?:\]|】|〗|』)\s*(.+?)\s*$',
  ).firstMatch(raw);
  if (match == null) return null;
  final channel = match.group(1)!.trim();
  final body = match.group(2)!.trim();
  final senderMatch = RegExp(r'^([^:：\s]{1,40})\s*[:：]\s*(.*)$')
      .firstMatch(body);
  return MudEvent(
    kind: MudEventKind.chat,
    source: 'ansi-runtime-chat',
    text: body,
    fields: {
      'channel': channel,
      'text': senderMatch?.group(2)?.trim() ?? body,
      if (senderMatch != null) 'sender': senderMatch.group(1)!.trim(),
    },
    receivedAt: receivedAt,
  );
}
