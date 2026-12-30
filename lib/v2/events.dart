import 'dart:collection';

import 'protocol.dart';
import 'terminal.dart';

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
  });

  final String id;
  final String title;
  final String text;
  final String kind;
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
        nextRoom = MudRoomSnapshot(
          id: event.fields['id'] ?? current.id,
          name: event.fields['name'] ?? current.name,
          description: event.fields['description'] ?? current.description,
          exits: rawExits is List
              ? rawExits.map((item) => '$item').toList(growable: false)
              : current.exits,
        );
      }
    }

    if (lines.isNotEmpty) {
      nextLines = _tail([...terminalLines, ...lines], maxTerminalLines);
    }
    if (incomingEvents.isNotEmpty) {
      nextEvents = _tail([...events, ...incomingEvents], maxEvents);
    }

    return MudSnapshot(
      attributes: nextAttributes == null
          ? attributes
          : UnmodifiableMapView(nextAttributes!),
      inventory: nextInventory == null
          ? inventory
          : List.unmodifiable(_tail(nextInventory!, maxInventory)),
      chats: nextChats == null
          ? chats
          : List.unmodifiable(_tail(nextChats!, maxChats)),
      popups: nextPopups == null
          ? popups
          : List.unmodifiable(_tail(nextPopups!, maxPopups)),
      quickCommands: nextQuickCommands == null
          ? quickCommands
          : List.unmodifiable(_tail(nextQuickCommands!, maxQuickCommands)),
      terminalLines: nextLines == null
          ? terminalLines
          : List.unmodifiable(nextLines),
      events: nextEvents == null ? events : List.unmodifiable(nextEvents),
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
      terminalLines: List.unmodifiable(
        _tail([
          ...terminalLines,
          MudTerminalLine(text: text),
        ], maxTerminalLines),
      ),
      events: List.unmodifiable(
        _tail([
          ...events,
          MudEvent(kind: MudEventKind.text, source: 'local', text: text),
        ], maxEvents),
      ),
      room: room,
      revision: revision + 1,
    );
  }

  static List<T> _tail<T>(List<T> values, int max) {
    if (values.length <= max) return values;
    return values.sublist(values.length - max);
  }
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
