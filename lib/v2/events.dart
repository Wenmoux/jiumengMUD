import 'dart:collection';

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
  });

  final String id;
  final String name;
  final int count;
  final String category;
  final String location;
  final Map<String, String> fields;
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
  });

  final String id;
  final String title;
  final String text;
  final String kind;
  final List<MudCommand> actions;
  final List<String> confirmationOrders;
  final String? cancelCommand;
  final bool quantity;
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
    this.events = const [],
    this.room,
    this.revision = 0,
  });

  static const maxChats = 200;
  static const maxPopups = 32;
  static const maxTerminalLines = 4000;
  static const maxEvents = 300;
  static const maxInventory = 5000;
  static const maxQuickCommands = 500;

  final Map<String, String> attributes;
  final List<MudInventoryItem> inventory;
  final List<MudChatMessage> chats;
  final List<MudPopup> popups;
  final List<MudCommand> quickCommands;
  final List<MudTerminalLine> terminalLines;
  final List<MudEvent> events;
  final MudRoomSnapshot? room;
  final int revision;

  MudSnapshot apply(
    Iterable<MudEvent> incoming, {
    Iterable<MudTerminalLine> lines = const [],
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

    Map<String, String> mutableAttributes() =>
        nextAttributes ??= Map<String, String>.from(attributes);
    List<MudInventoryItem> mutableInventory() =>
        nextInventory ??= List<MudInventoryItem>.of(inventory);
    List<MudChatMessage> mutableChats() =>
        nextChats ??= List<MudChatMessage>.of(chats);
    List<MudPopup> mutablePopups() => nextPopups ??= List<MudPopup>.of(popups);
    List<MudCommand> mutableQuickCommands() =>
        nextQuickCommands ??= List<MudCommand>.of(quickCommands);

    for (final event in incomingEvents) {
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
        if (event.data['empty'] == true) {
          target.clear();
          continue;
        }
        final item = MudInventoryItem(
          id: event.fields['id'] ?? event.fields['name'] ?? event.text,
          name: event.fields['name'] ?? event.text,
          count:
              int.tryParse((event.fields['count'] ?? '').replaceAll(',', '')) ??
              1,
          category: event.fields['category'] ?? '',
          location: event.fields['location'] ?? 'inventory',
          fields: UnmodifiableMapView(Map<String, String>.from(event.fields)),
        );
        if (event.data['replace'] == true) target.clear();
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
                '${event.source}:${event.receivedAt?.microsecondsSinceEpoch ?? target.length}',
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
          id: event.fields['id'] ?? current.id,
          name: event.fields['name'] ?? current.name,
          description: event.fields['description'] ?? current.description,
          exits: rawExits is List
              ? rawExits.map((item) => '$item').toList(growable: false)
              : currentExits,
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
      events: nextEvents == null ? events : nextEvents,
      room: nextRoom,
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
      events: _appendBounded(events, [
        MudEvent(kind: MudEventKind.text, source: 'local', text: text),
      ], maxEvents),
      room: room,
      revision: revision + 1,
    );
  }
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
