import 'dart:collection';

import 'object_actions.dart';
import 'protocol.dart';
import 'terminal.dart';

/*
 * [INPUT]: 协议事件、终端行和会话快照更新。
 * [OUTPUT]: 统一的 MUD 事件模型与有界快照集合。
 * [POS]: 连接解析层与界面投影层之间的不可变状态边界。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

class MudEvent {
  const MudEvent({
    required this.kind,
    required this.source,
    required this.text,
    this.fields = const {},
    this.data = const {},
    this.receivedAt,
  });

  final MudEventKind kind;
  final String source;
  final String text;
  final Map<String, String> fields;
  final Map<String, Object?> data;
  final DateTime? receivedAt;
}

class MudInventoryItem {
  const MudInventoryItem({
    required this.id,
    required this.name,
    this.count = 1,
    this.category = '',
    this.location = 'inventory',
    this.fields = const {},
    this.actions = const [],
  });

  final String id;
  final String name;
  final int count;
  final String category;
  final String location;
  final Map<String, String> fields;
  final List<MudCommand> actions;
}

class MudChatMessage {
  const MudChatMessage({
    required this.channel,
    required this.text,
    this.sender,
    this.receivedAt,
  });

  final String channel;
  final String text;
  final String? sender;
  final DateTime? receivedAt;
}

class MudCatalogEntry {
  const MudCatalogEntry({
    required this.id,
    required this.label,
    this.subtitle = '',
    this.kind = '',
    this.command,
    this.disabled = false,
    this.fields = const {},
  });

  final String id;
  final String label;
  final String subtitle;
  final String kind;
  final String? command;
  final bool disabled;
  final Map<String, String> fields;

  factory MudCatalogEntry.fromJson(Object? raw) {
    if (raw is! Map) {
      final value = '$raw'.trim();
      return MudCatalogEntry(id: value, label: value);
    }
    final id =
        '${raw['id'] ?? raw['key'] ?? raw['value'] ?? raw['name'] ?? raw['label'] ?? ''}'
            .trim();
    final label =
        '${raw['label'] ?? raw['name'] ?? raw['text'] ?? raw['value'] ?? id}'
            .trim();
    return MudCatalogEntry(
      id: id.isEmpty ? label : id,
      label: label.isEmpty ? id : label,
      subtitle: '${raw['subtitle'] ?? raw['detail'] ?? raw['status'] ?? ''}'
          .trim(),
      kind: '${raw['kind'] ?? raw['type'] ?? ''}'.trim(),
      command: raw['command'] == null ? null : '${raw['command']}',
      disabled: raw['disabled'] == true,
      fields: {
        for (final entry in raw.entries)
          if (entry.key is String && entry.value != null)
            '${entry.key}': '${entry.value}',
      },
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    if (subtitle.isNotEmpty) 'subtitle': subtitle,
    if (kind.isNotEmpty) 'kind': kind,
    if (command != null) 'command': command,
    if (disabled) 'disabled': true,
    if (fields.isNotEmpty) 'fields': fields,
  };
}

class MudPopup {
  const MudPopup({
    required this.id,
    required this.title,
    required this.text,
    this.kind = 'info',
    this.actions = const [],
    this.confirmationOrders = const [],
    this.cancelCommand,
    this.quantity = false,
    this.quantityInitial = 1,
    this.fields = const [],
    this.options = const [],
    this.data = const {},
  });

  final String id;
  final String title;
  final String text;
  final String kind;
  final List<MudCommand> actions;
  final List<String> confirmationOrders;
  final String? cancelCommand;
  final bool quantity;
  final int quantityInitial;
  final List<MudPopupField> fields;
  final List<MudPopupOption> options;
  final Map<String, Object?> data;
}

class MudPopupField {
  const MudPopupField({
    required this.id,
    required this.label,
    this.kind = 'text',
    this.required = true,
    this.initialValue = '',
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
  final List<MudPopupOption> options;
  final int? min;
  final int? max;
  final int maxLength;
  final String catalogKey;
  final String query;
  final String source;
}

class MudPopupOption {
  const MudPopupOption({
    required this.id,
    required this.label,
    this.command,
    this.disabled = false,
  });

  final String id;
  final String label;
  final String? command;
  final bool disabled;
}

class MudRoomEntitySnapshot {
  const MudRoomEntitySnapshot({
    required this.id,
    required this.name,
    this.kind = '人物',
    this.status = '',
    this.isSelf = false,
    this.hostile = false,
    this.hp,
    this.hpMax,
    this.fields = const {},
    this.actions = const [],
  });

  final String id;
  final String name;
  final String kind;
  final String status;
  final bool isSelf;
  final bool hostile;
  final String? hp;
  final String? hpMax;
  final Map<String, String> fields;
  final List<MudCommand> actions;
}

class MudRoomSnapshot {
  const MudRoomSnapshot({
    this.id = '',
    this.name = '',
    this.description = '',
    this.exits = const [],
  });

  final String id;
  final String name;
  final String description;
  final List<String> exits;
}

class MudSnapshot {
  const MudSnapshot({
    this.attributes = const {},
    this.inventory = const [],
    this.chats = const [],
    this.popups = const [],
    this.quickCommands = const [],
    this.terminalLines = const [],
    this.terminalPending,
    this.events = const [],
    this.room,
    this.roomEntities = const [],
    this.catalogs = const {},
    this.mapData,
    this.revision = 0,
  });

  static const maxChats = 200;
  static const maxPopups = 32;
  static const maxTerminalLines = 4000;
  static const maxEvents = 300;
  static const maxInventory = 5000;
  static const maxQuickCommands = 500;
  static const maxRoomEntities = 500;
  static const maxCatalogEntries = 5000;

  static const Object _keepTerminalPending = Object();

  List<MudTerminalLine> get displayTerminalLines => [
    ...terminalLines,
    if (terminalPending != null && terminalPending!.text.isNotEmpty)
      terminalPending!,
  ];

  final Map<String, String> attributes;
  final List<MudInventoryItem> inventory;
  final List<MudChatMessage> chats;
  final List<MudPopup> popups;
  final List<MudCommand> quickCommands;
  final List<MudTerminalLine> terminalLines;
  final MudTerminalLine? terminalPending;
  final List<MudEvent> events;
  final MudRoomSnapshot? room;
  final List<MudRoomEntitySnapshot> roomEntities;
  final Map<String, List<MudCatalogEntry>> catalogs;
  final Map<String, Object?>? mapData;
  final int revision;

  MudSnapshot apply(
    Iterable<MudEvent> incoming, {
    Iterable<MudTerminalLine> lines = const [],
    Object? terminalPending = _keepTerminalPending,
  }) {
    final incomingEvents = List<MudEvent>.of(incoming);
    Map<String, String>? nextAttributes;
    List<MudInventoryItem>? nextInventory;
    List<MudChatMessage>? nextChats;
    List<MudPopup>? nextPopups;
    List<MudCommand>? nextQuickCommands;
    List<MudTerminalLine>? nextLines;
    List<MudEvent>? nextEvents;
    MudRoomSnapshot? nextRoom = room;
    List<MudRoomEntitySnapshot>? nextEntities;
    Map<String, List<MudCatalogEntry>>? nextCatalogs;
    Map<String, Object?>? nextMapData = mapData == null
        ? null
        : Map<String, Object?>.from(mapData!);

    Map<String, String> mutableAttributes() =>
        nextAttributes ??= Map<String, String>.from(attributes);
    List<MudInventoryItem> mutableInventory() =>
        nextInventory ??= List<MudInventoryItem>.of(inventory);
    List<MudChatMessage> mutableChats() =>
        nextChats ??= List<MudChatMessage>.of(chats);
    List<MudPopup> mutablePopups() => nextPopups ??= List<MudPopup>.of(popups);
    List<MudCommand> mutableQuickCommands() =>
        nextQuickCommands ??= List<MudCommand>.of(quickCommands);
    List<MudRoomEntitySnapshot> mutableEntities() =>
        nextEntities ??= List<MudRoomEntitySnapshot>.of(roomEntities);
    Map<String, List<MudCatalogEntry>> mutableCatalogs() => nextCatalogs ??= {
      for (final entry in catalogs.entries)
        entry.key: List<MudCatalogEntry>.of(entry.value),
    };

    void applyCatalog(MudEvent event) {
      final rawKey = event.data['catalogKey'] ?? event.data['catalog'];
      final key = rawKey == null ? '' : '$rawKey'.trim();
      if (key.isEmpty) return;
      final target = mutableCatalogs();
      final entries = List<MudCatalogEntry>.of(target[key] ?? const []);
      if (event.data['catalogReplace'] == true ||
          event.data['catalogEmpty'] == true) {
        entries.clear();
      }
      final rawEntries = event.data['catalogEntries'] ?? event.data['entries'];
      if (rawEntries is List) {
        for (final raw in rawEntries) {
          final entry = MudCatalogEntry.fromJson(raw);
          if (entry.id.isEmpty || entry.label.isEmpty) continue;
          entries.removeWhere((item) => item.id == entry.id);
          entries.add(entry);
        }
      } else {
        final id = '${event.fields['id'] ?? event.fields['key'] ?? ''}'.trim();
        final label =
            '${event.fields['name'] ?? event.fields['label'] ?? event.text}'
                .trim();
        if (id.isNotEmpty && label.isNotEmpty) {
          entries.removeWhere((item) => item.id == id);
          entries.add(
            MudCatalogEntry(
              id: id,
              label: label,
              subtitle:
                  event.fields['subtitle'] ??
                  event.fields['detail'] ??
                  event.fields['status'] ??
                  '',
              kind: event.fields['kind'] ?? event.fields['type'] ?? '',
              command: event.fields['command'],
              fields: event.fields,
            ),
          );
        }
      }
      if (entries.length > maxCatalogEntries) {
        entries.removeRange(0, entries.length - maxCatalogEntries);
      }
      target[key] = entries;
    }

    for (final event in incomingEvents) {
      applyCatalog(event);
      if (event.kind == MudEventKind.status ||
          event.kind == MudEventKind.attribute) {
        mutableAttributes().addAll(event.fields);
      }
      if (event.kind == MudEventKind.chat) {
        mutableChats().add(
          MudChatMessage(
            channel: event.fields['channel'] ?? 'all',
            sender: event.fields['sender'],
            text: event.fields['text'] ?? event.text,
            receivedAt: event.receivedAt,
          ),
        );
      }
      if (event.kind == MudEventKind.inventory) {
        final target = mutableInventory();
        final location =
            event.fields['location'] ??
            '${event.data['location'] ?? 'inventory'}';
        final category =
            event.fields['category'] ?? '${event.data['category'] ?? ''}';
        final replaceScope = '${event.data['replaceScope'] ?? location}'
            .trim()
            .toLowerCase();
        if (event.data['empty'] == true) {
          if (replaceScope.isEmpty || replaceScope == 'all') {
            target.clear();
          } else {
            target.removeWhere(
              (item) => item.location.trim().toLowerCase() == replaceScope,
            );
          }
          continue;
        }
        if (event.data['replace'] == true) {
          if (replaceScope.isEmpty || replaceScope == 'all') {
            target.clear();
          } else {
            target.removeWhere(
              (item) => item.location.trim().toLowerCase() == replaceScope,
            );
          }
        }
        final rawActions = event.data['actions'];
        final actionDefinitions = rawActions is List
            ? [
                for (final raw in rawActions)
                  if (raw is Map)
                    Map<String, Object?>.from(
                      raw.map((key, value) => MapEntry('$key', value)),
                    ),
              ]
            : null;
        final id = event.fields['id'] ?? event.fields['name'] ?? event.text;
        final name = event.fields['name'] ?? event.text;
        final item = MudInventoryItem(
          id: id,
          name: name,
          count:
              int.tryParse((event.fields['count'] ?? '').replaceAll(',', '')) ??
              1,
          category: category,
          location: location,
          fields: UnmodifiableMapView(Map<String, String>.from(event.fields)),
          actions: [
            for (final raw
                in actionDefinitions ?? mudInventoryActions(id, name: name))
              MudCommand.fromJson(Map<String, dynamic>.from(raw)),
          ],
        );
        target.removeWhere((current) => current.id == item.id);
        target.add(item);
      }
      if (event.kind == MudEventKind.popup) {
        final rawActions = event.data['actions'];
        final target = mutablePopups();
        target.add(
          MudPopup(
            id:
                event.fields['id'] ??
                '${event.source}:${event.receivedAt?.microsecondsSinceEpoch ?? 0}:${target.length}',
            title: event.fields['title'] ?? event.source,
            text: event.fields['text'] ?? event.text,
            kind: event.fields['type'] ?? 'info',
            actions: rawActions is List
                ? [
                    for (final item in rawActions)
                      if (item is Map)
                        MudCommand.fromJson(Map<String, dynamic>.from(item)),
                  ]
                : const [],
            confirmationOrders: [
              for (final item
                  in event.data['confirmationOrders'] is List
                      ? event.data['confirmationOrders'] as List
                      : const [])
                if ('$item'.trim().isNotEmpty) '$item',
            ],
            cancelCommand: event.data['cancelCommand'] == null
                ? null
                : '${event.data['cancelCommand']}',
            quantity: event.data['quantity'] == true,
            quantityInitial:
                int.tryParse('${event.data['quantityInitial'] ?? 1}') ?? 1,
            fields: _popupFields(event.data['fields']),
            options: _popupOptions(event.data['options']),
            data: {
              for (final entry in event.data.entries)
                if (entry.key != 'actions' &&
                    entry.key != 'fields' &&
                    entry.key != 'options')
                  entry.key: entry.value,
            },
          ),
        );
      }
      if (event.kind == MudEventKind.shortcuts) {
        final rawItems = event.data['items'];
        final target = mutableQuickCommands();
        if (event.data['empty'] == true) {
          target.clear();
          continue;
        }
        final commands = <MudCommand>[];
        if (rawItems is List) {
          for (final item in rawItems) {
            if (item is! Map) continue;
            commands.add(MudCommand.fromJson(Map<String, dynamic>.from(item)));
          }
        }
        if (event.data['replace'] == true) target.clear();
        target.addAll(commands);
      }
      if (event.kind == MudEventKind.room) {
        final current = nextRoom ?? const MudRoomSnapshot();
        final nextId = event.fields['id'] ?? current.id;
        final nextName = event.fields['name'] ?? current.name;
        if ((nextId.isNotEmpty && nextId != current.id) ||
            (nextName.isNotEmpty && nextName != current.name)) {
          mutableEntities().clear();
        }
        final rawExits = event.data['exits'];
        final removeExit = event.data['removeExit'];
        final currentExits = event.data['clearExits'] == true
            ? <String>[]
            : List<String>.of(current.exits);
        if (removeExit is String && removeExit.trim().isNotEmpty) {
          currentExits.removeWhere(
            (exit) =>
                exit.trim().toLowerCase() == removeExit.trim().toLowerCase(),
          );
        }
        nextRoom = MudRoomSnapshot(
          id: nextId,
          name: nextName,
          description: event.fields['description'] ?? current.description,
          exits: rawExits is List
              ? rawExits.map((item) => '$item').toList(growable: false)
              : currentExits,
        );
      }
      final rawEntities = event.data['entities'] ?? event.data['objects'];
      if (rawEntities is List) {
        final target = mutableEntities();
        if (event.data['replaceObjects'] != false) target.clear();
        for (final raw in rawEntities) {
          if (raw is! Map) continue;
          final name = '${raw['name'] ?? raw['label'] ?? ''}'.trim();
          if (name.isEmpty) continue;
          final id = '${raw['id'] ?? raw['key'] ?? name}'.trim();
          final fields = <String, String>{
            for (final item in raw.entries) '${item.key}': '${item.value}',
          };
          target.removeWhere((item) => item.id == id);
          target.add(
            MudRoomEntitySnapshot(
              id: id,
              name: name,
              kind: '${raw['kind'] ?? raw['type'] ?? '人物'}',
              status: '${raw['status'] ?? ''}',
              isSelf: raw['isSelf'] == true,
              hostile: raw['hostile'] == true,
              hp: raw['hp']?.toString(),
              hpMax: raw['hpMax']?.toString(),
              fields: fields,
              actions: [
                for (final action
                    in raw['actions'] is List
                        ? raw['actions'] as List
                        : const [])
                  if (action is Map)
                    MudCommand.fromJson(Map<String, dynamic>.from(action)),
              ],
            ),
          );
        }
      }
      final removedObject = '${event.data['removeObject'] ?? ''}'.trim();
      if (removedObject.isNotEmpty) {
        mutableEntities().removeWhere(
          (item) =>
              item.id.toLowerCase() == removedObject.toLowerCase() ||
              item.name == removedObject,
        );
      }
      final rawObjectHp = event.data['objectHp'];
      if (rawObjectHp is Map) {
        final id = '${rawObjectHp['id'] ?? rawObjectHp['key'] ?? ''}'.trim();
        final name = '${rawObjectHp['name'] ?? ''}'.trim();
        final hp = '${rawObjectHp['hp'] ?? ''}'.trim();
        final hpMax = '${rawObjectHp['hpMax'] ?? ''}'.trim();
        final target = mutableEntities();
        final index = target.indexWhere(
          (item) =>
              (id.isNotEmpty && item.id == id) ||
              (name.isNotEmpty && item.name == name),
        );
        if (index >= 0) {
          final old = target[index];
          target[index] = MudRoomEntitySnapshot(
            id: old.id,
            name: old.name,
            kind: old.kind,
            status: old.status,
            isSelf: old.isSelf,
            hostile: old.hostile,
            hp: hp.isEmpty ? old.hp : hp,
            hpMax: hpMax.isEmpty ? old.hpMax : hpMax,
            fields: {
              ...old.fields,
              if (hp.isNotEmpty) 'hp': hp,
              if (hpMax.isNotEmpty) 'hpMax': hpMax,
            },
            actions: old.actions,
          );
        }
      }
      final rawMap = event.data['mapData'] ?? event.data['map'];
      if (rawMap is Map) {
        nextMapData = Map<String, Object?>.from(
          rawMap.map((key, value) => MapEntry('$key', value)),
        );
      }
    }

    if (lines.isNotEmpty) {
      nextLines = _appendBounded(terminalLines, lines, maxTerminalLines);
    }
    if (incomingEvents.isNotEmpty) {
      nextEvents = _appendBounded(events, incomingEvents, maxEvents);
    }

    return MudSnapshot(
      attributes: nextAttributes == null
          ? attributes
          : UnmodifiableMapView(nextAttributes!),
      inventory: nextInventory == null
          ? inventory
          : _boundedList(nextInventory!, maxInventory),
      chats: nextChats == null ? chats : _boundedList(nextChats!, maxChats),
      popups: nextPopups == null
          ? popups
          : _boundedList(nextPopups!, maxPopups),
      quickCommands: nextQuickCommands == null
          ? quickCommands
          : _boundedList(nextQuickCommands!, maxQuickCommands),
      terminalLines: nextLines == null ? terminalLines : nextLines,
      terminalPending: identical(terminalPending, _keepTerminalPending)
          ? this.terminalPending
          : terminalPending as MudTerminalLine?,
      events: nextEvents == null ? events : nextEvents,
      room: nextRoom,
      roomEntities: nextEntities == null
          ? roomEntities
          : _boundedList(nextEntities!, maxRoomEntities),
      catalogs: nextCatalogs == null
          ? catalogs
          : Map<String, List<MudCatalogEntry>>.unmodifiable({
              for (final entry in nextCatalogs!.entries)
                entry.key: List<MudCatalogEntry>.unmodifiable(entry.value),
            }),
      mapData: nextMapData,
      revision: revision + 1,
    );
  }

  MudSnapshot appendLocalLine(String text) {
    if (text.isEmpty) return this;
    return MudSnapshot(
      attributes: attributes,
      inventory: inventory,
      chats: chats,
      popups: popups,
      quickCommands: quickCommands,
      terminalLines: _appendBounded(terminalLines, [
        MudTerminalLine(text: text),
      ], maxTerminalLines),
      terminalPending: terminalPending,
      events: _appendBounded(events, [
        MudEvent(kind: MudEventKind.text, source: 'local', text: text),
      ], maxEvents),
      room: room,
      roomEntities: roomEntities,
      catalogs: catalogs,
      mapData: mapData,
      revision: revision + 1,
    );
  }
}

List<MudPopupField> _popupFields(Object? value) {
  if (value is! List) return const [];
  return [
    for (final raw in value)
      if (raw is Map)
        MudPopupField(
          id: '${raw['id'] ?? raw['key'] ?? 'field'}',
          label: '${raw['label'] ?? raw['name'] ?? raw['id'] ?? '输入'}',
          kind: '${raw['kind'] ?? 'text'}',
          required: raw['required'] != false,
          initialValue: '${raw['initialValue'] ?? raw['value'] ?? ''}',
          min: raw['min'] is num ? (raw['min'] as num).toInt() : null,
          max: raw['max'] is num ? (raw['max'] as num).toInt() : null,
          maxLength: raw['maxLength'] is num
              ? (raw['maxLength'] as num).toInt()
              : 500,
          catalogKey: '${raw['catalogKey'] ?? raw['catalog'] ?? ''}'.trim(),
          query: '${raw['query'] ?? ''}'.trim(),
          source: '${raw['source'] ?? ''}'.trim(),
          options: _popupOptions(raw['options']),
        ),
  ];
}

List<MudPopupOption> _popupOptions(Object? value) {
  if (value is! List) return const [];
  return [
    for (final raw in value)
      if (raw is Map)
        MudPopupOption(
          id: '${raw['id'] ?? raw['value'] ?? raw['label'] ?? ''}',
          label: '${raw['label'] ?? raw['name'] ?? raw['value'] ?? ''}',
          command: raw['command'] == null ? null : '${raw['command']}',
          disabled: raw['disabled'] == true,
        ),
  ];
}

List<T> _appendBounded<T>(List<T> current, Iterable<T> additions, int max) {
  if (max <= 0) return const [];
  if (additions.isEmpty) return current;
  final bounded = current is _PersistentBoundedList<T>
      ? current
      : _PersistentBoundedList.from(current, max);
  return bounded.append(additions, max);
}

List<T> _boundedList<T>(Iterable<T> values, int max) {
  if (max <= 0) return const [];
  return _PersistentBoundedList.from(values, max);
}

class _PersistentBoundedList<T> extends ListBase<T> {
  _PersistentBoundedList._(this._chunks, this._length);

  static const _chunkSize = 64;

  factory _PersistentBoundedList.from(Iterable<T> values, int max) {
    final chunks = <List<T>>[];
    var chunk = <T>[];
    for (final value in values) {
      if (chunk.length == _chunkSize) {
        chunks.add(List.unmodifiable(chunk));
        chunk = <T>[];
      }
      chunk.add(value);
    }
    if (chunk.isNotEmpty) chunks.add(List.unmodifiable(chunk));
    final result = _PersistentBoundedList<T>._(
      List.unmodifiable(chunks),
      chunks.fold<int>(0, (sum, item) => sum + item.length),
    );
    return result._trim(max);
  }

  final List<List<T>> _chunks;
  final int _length;

  @override
  int get length => _length;

  @override
  T operator [](int index) {
    if (index < 0 || index >= _length) {
      throw RangeError.index(index, this);
    }
    var offset = index;
    for (final chunk in _chunks) {
      if (offset < chunk.length) return chunk[offset];
      offset -= chunk.length;
    }
    throw RangeError.index(index, this);
  }

  @override
  void operator []=(int index, T value) => _immutable();

  @override
  set length(int value) => _immutable();

  @override
  Iterator<T> get iterator => _chunks.expand<T>((chunk) => chunk).iterator;

  _PersistentBoundedList<T> append(Iterable<T> additions, int max) {
    final chunks = <List<T>>[..._chunks];
    var tail = chunks.isEmpty ? <T>[] : List<T>.from(chunks.removeLast());
    var length = _length;
    for (final value in additions) {
      if (tail.length == _chunkSize) {
        chunks.add(List.unmodifiable(tail));
        tail = <T>[];
      }
      tail.add(value);
      length++;
    }
    if (tail.isNotEmpty) chunks.add(List.unmodifiable(tail));
    return _PersistentBoundedList<T>._(
      List.unmodifiable(chunks),
      length,
    )._trim(max);
  }

  _PersistentBoundedList<T> _trim(int max) {
    if (_length <= max) return this;
    final chunks = <List<T>>[..._chunks];
    var length = _length;
    while (length > max && chunks.isNotEmpty) {
      final excess = length - max;
      final first = chunks.first;
      if (first.length <= excess) {
        chunks.removeAt(0);
        length -= first.length;
      } else {
        chunks[0] = List.unmodifiable(first.sublist(excess));
        length -= excess;
      }
    }
    return _PersistentBoundedList<T>._(List.unmodifiable(chunks), length);
  }

  Never _immutable() => throw UnsupportedError('快照集合不可变');
}

class MudFrame {
  const MudFrame({
    required this.text,
    required this.cleanText,
    required this.events,
    required this.lines,
    required this.snapshot,
    required this.receivedAt,
  });

  final String text;
  final String cleanText;
  final List<MudEvent> events;
  final List<MudTerminalLine> lines;
  final MudSnapshot snapshot;
  final DateTime receivedAt;
}
