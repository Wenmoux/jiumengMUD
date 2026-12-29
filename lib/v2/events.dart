import 'dart:collection';

import 'protocol.dart';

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
  });

  final String id;
  final String name;
  final int count;
}

class MudChatMessage {
  const MudChatMessage({
    required this.channel,
    required this.text,
    this.sender,
  });

  final String channel;
  final String text;
  final String? sender;
}

class MudSnapshot {
  const MudSnapshot({
    this.attributes = const {},
    this.inventory = const [],
    this.chats = const [],
    this.events = const [],
  });

  final Map<String, String> attributes;
  final List<MudInventoryItem> inventory;
  final List<MudChatMessage> chats;
  final List<MudEvent> events;

  MudSnapshot apply(Iterable<MudEvent> incoming) {
    final nextAttributes = <String, String>{...attributes};
    final nextInventory = [...inventory];
    final nextChats = [...chats];
    final nextEvents = [...events, ...incoming];

    for (final event in incoming) {
      if (event.kind == MudEventKind.status) {
        nextAttributes.addAll(event.fields);
      }
      if (event.kind == MudEventKind.chat) {
        nextChats.add(
          MudChatMessage(
            channel: event.fields['channel'] ?? 'all',
            sender: event.fields['sender'],
            text: event.fields['text'] ?? event.text,
          ),
        );
      }
      if (event.kind == MudEventKind.inventory) {
        final item = MudInventoryItem(
          id: event.fields['id'] ?? event.fields['name'] ?? event.text,
          name: event.fields['name'] ?? event.text,
          count: int.tryParse(event.fields['count'] ?? '') ?? 1,
        );
        nextInventory.removeWhere((current) => current.id == item.id);
        nextInventory.add(item);
      }
    }

    return MudSnapshot(
      attributes: UnmodifiableMapView(nextAttributes),
      inventory: List.unmodifiable(nextInventory),
      chats: List.unmodifiable(nextChats),
      events: List.unmodifiable(
        nextEvents.length > 200
            ? nextEvents.sublist(nextEvents.length - 200)
            : nextEvents,
      ),
    );
  }
}

class MudFrame {
  const MudFrame({
    required this.text,
    required this.events,
    required this.snapshot,
  });

  final String text;
  final List<MudEvent> events;
  final MudSnapshot snapshot;
}
