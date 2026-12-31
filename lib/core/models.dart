// [INPUT]: 协议适配器识别的文本、内容类型及来源。
// [OUTPUT]: 区服名册、互动区段、声明布局、目录契约与场景属性。
// [POS]: 界面与协议共用的数据契约，属性数值由 ZJ 适配器解析。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'catalog.dart';
export 'catalog.dart';

enum ChatCategory { all, system, player, rumor, activity }

enum GameConnectionMode { zj, ansi }

class ChatMessage {
  const ChatMessage(this.text, this.category, this.receivedAt);

  final String text;
  final ChatCategory category;
  final DateTime receivedAt;
}

class Realm {
  const Realm({
    required this.raw,
    required this.name,
    required this.host,
    required this.port,
    this.key = '',
    this.accountEmail,
  });

  final String raw;
  final String name;
  final String host;
  final int port;
  final String key;
  final String? accountEmail;

  String get displayName => raw.split('&').first.trim();
}

List<Realm> parseRealmPage(String input, {bool trailingEmail = false}) {
  if (!input.startsWith(r'$l#')) return const [];
  final entries = input.substring(3).trim().split('|');
  if (entries.length < 2) return const [];
  final realms = <Realm>[];
  final realmEntries = trailingEmail
      ? entries.take(entries.length - 1)
      : entries;
  final email = trailingEmail ? entries.last.trim() : null;
  for (final raw in realmEntries) {
    final fields = raw.split('&');
    if (fields.length < 3) continue;
    final name = fields[0].trim();
    final host = fields[1].trim();
    final port = int.tryParse(fields[2].trim());
    if (name.isEmpty ||
        host.isEmpty ||
        host.contains(RegExp(r'[\s/\x00]')) ||
        port == null ||
        port < 1 ||
        port > 65535) {
      continue;
    }
    realms.add(
      Realm(
        raw: raw,
        name: name.replaceFirst(
          RegExp(r'^(?:第)?[一二三四五六七八九十百零〇两0-9]+区[ ·•・.、:：_—-]*'),
          '',
        ),
        host: host,
        port: port,
        key: fields.length > 5 ? fields[5] : '',
        accountEmail: email,
      ),
    );
  }
  return List.unmodifiable(realms);
}

extension ChatCategoryLabel on ChatCategory {
  String get label => switch (this) {
    ChatCategory.all => '综',
    ChatCategory.system => '系',
    ChatCategory.player => '玩',
    ChatCategory.rumor => '谣',
    ChatCategory.activity => '活',
  };
}

enum EventKind {
  text,
  control,
  room,
  description,
  exits,
  objects,
  objectVitals,
  shortcuts,
  titleActions,
  notice,
  status,
  chat,
  combat,
  map,
  panel,
  equipment,
  meridians,
  removeExit,
  clearExits,
  removeObject,
  requestCommand,
}

class GameAction {
  const GameAction({
    required this.key,
    required this.label,
    required this.command,
    this.menu = const [],
    this.subtitle,
    this.operation,
    this.entry,
    this.presentation,
  });

  final String key;
  final String label;
  final String command;
  final List<GameAction> menu;
  final String? subtitle;
  final CatalogOperation? operation;
  final CatalogEntry? entry;
  final PanelPresentation? presentation;
}

class PanelPresentation {
  const PanelPresentation({
    required this.kind,
    this.columns,
    this.fields = const [],
  });
  final String kind;
  final int? columns;
  final List<(String, String)> fields;
}

class ObjectVitals {
  const ObjectVitals(this.id, this.current, this.maximum, this.limit);

  final String id;
  final num current, maximum, limit;
}

class CharacterValue {
  const CharacterValue(
    this.name,
    this.value,
    this.color,
    this.command, {
    this.current,
    this.maximum,
    this.limit,
  });

  final String name;
  final String value;
  final String color;
  final String? command;
  final num? current;
  final num? maximum;
  final num? limit;
}

enum PanelPart {
  body,
  inputTemplate,
  primaryActions,
  secondaryActions,
  inventoryCategories,
  scroll,
  map,
}

class InventoryItem {
  const InventoryItem(
    this.name,
    this.id,
    this.category,
    this.description,
    this.count,
    this.actions, {
    this.entry,
  });

  final String name, id, category, description;
  final int? count;
  final List<GameAction> actions;
  final CatalogEntry? entry;
}

class GameConfirmation {
  const GameConfirmation(
    this.prompt,
    this.orders,
    this.cancel,
    this.quantity,
    this.initial,
  );

  final String prompt, cancel, initial;
  final bool quantity;
  final List<String> orders;
}

class GameEvent {
  const GameEvent(
    this.kind,
    this.text, {
    this.actions = const [],
    this.code,
    this.panelPart,
    this.inventory,
    this.confirmation,
    this.columns,
    this.objectVitals,
    this.meridians,
    this.catalog,
    this.catalogOperation,
    this.catalogRequest,
    this.presentation,
  });

  final EventKind kind;
  final String text;
  final List<GameAction> actions;
  final int? code;
  final PanelPart? panelPart;
  final List<InventoryItem>? inventory;
  final GameConfirmation? confirmation;
  final int? columns;
  final ObjectVitals? objectVitals;
  final MeridianProfile? meridians;
  final CatalogSnapshot? catalog;
  final CatalogOperation? catalogOperation;
  final CatalogRequest? catalogRequest;
  final PanelPresentation? presentation;
}

class MeridianProfile {
  const MeridianProfile({this.bonuses = const [], this.channels = const []});
  final List<(String, String)> bonuses;
  final List<(String, List<(String, bool)>, int, String)> channels;
}

String? compassDirection(String key) => switch (key) {
  'north' || 'northup' || 'northdown' => 'north',
  'south' || 'southup' || 'southdown' => 'south',
  'east' || 'eastup' || 'eastdown' => 'east',
  'west' || 'westup' || 'westdown' => 'west',
  'northwest' || 'northeast' || 'southwest' || 'southeast' => key,
  _ => null,
};

// 个别区服省略了 SGR 的 ESC。仅修复多段颜色参数，保留普通方括号。
String normalizeGameColors(String input) => input.replaceAllMapped(
  RegExp(r'(?<!\x1b)\[(?:\d{1,3};){1,4}\d{1,3}m|#[0-9A-Fa-f]{6}m'),
  (match) {
    final token = match[0]!;
    if (token.startsWith('#')) {
      final rgb = int.parse(token.substring(1, 7), radix: 16);
      return '\x1b[38;2;${rgb >> 16};${rgb >> 8 & 255};${rgb & 255}m';
    }
    return '\x1b$token';
  },
);

// 链接字段可嵌套颜色码或字号码，其右括号不结束外层链接。
final gameTextControl = RegExp(
  r'\x1b\[u:(?<link>(?:\x1b\[[0-9;]*m|\x1b\[(?:s:|p:)[^\]\r\n]*\]|[^\x1b\]\r\n])*)\]'
  r'|\x1b\[(?<sgr>[0-9;]*)m'
  r'|\x1b\[2J|\x1b\[H'
  r'|\x1b\[(?:s:|p:|img:|&)[^\]\r\n]*\]'
  r'|\x1b\[[0-9;?]*[a-zA-Z]|\x1b#[3456]'
  r'|\x1b(?:\][^\x07]*(?:\x07|\x1b\\)|[^\[\]].?)',
);

String visibleText(String input) =>
    normalizeGameColors(input)
        .replaceAll(gameTextControl, '')
        .replaceAll(r'$br#', '\n');
