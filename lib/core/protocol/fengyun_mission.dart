// [INPUT]: 风云 taskloc 完整逻辑行与本次查询范围。
// [OUTPUT]: 地区和物品清单、定位结果、心神需求与查询失败原因。
// [POS]: 使命适配器按 ##TL|E 封闭单次回包，供会话提交。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

enum MissionMode { catalog, area, find, selection }

typedef MissionRow = ({String name, String area, String brief, String full});

class MissionReply {
  const MissionReply({
    this.areas = const {},
    this.items = const [],
    this.rows = const [],
    this.error,
  });

  final Map<String, int> areas;
  final List<String> items;
  final List<MissionRow> rows;
  final String? error;
  static const costPerItem = 5;
  int get cost =>
      rows.where((row) => row.brief.isNotEmpty).length * costPerItem;
}

class MissionQuery {
  MissionQuery(
    this.mode, [
    Iterable<String> names = const [],
    this.commandRoot = 'taskloc',
  ]) : names = Set.unmodifiable(names) {
    if (!this.names.every(validName) ||
        !(switch (mode) {
          MissionMode.catalog => this.names.isEmpty,
          MissionMode.area || MissionMode.find => this.names.length == 1,
          MissionMode.selection =>
            this.names.isNotEmpty && this.names.length <= itemLimit,
        })) {
      throw const FormatException('使命查询的名称或数量无效');
    }
  }

  final MissionMode mode;
  final Set<String> names;
  final String commandRoot;
  static const itemLimit = 256;
  static final _separator = RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029,，;；|]');
  static bool validName(Object? name) =>
      name is String &&
      name.isNotEmpty &&
      name.length <= 80 &&
      name == name.trim() &&
      !_separator.hasMatch(name);

  String get command => switch (mode) {
    MissionMode.catalog => commandRoot,
    MissionMode.area => '$commandRoot area ${names.single}',
    MissionMode.find => '$commandRoot find ${names.single}',
    MissionMode.selection => '$commandRoot sel ${names.join(",")}',
  };

  MissionQuery withCommandRoot(String root) => MissionQuery(mode, names, root);
}

class MissionCollector {
  MissionCollector(this.query, {this.prefix = '##TL|', this.end = '##TL|E'});
  final MissionQuery query;
  final String prefix;
  final String end;
  final _areas = <String, int>{};
  final _items = <String>{};
  final _rows = <String, MissionRow>{};
  String? _failure;
  MissionReply? read(String line) {
    final catalog = query.mode == MissionMode.catalog;
    if (line == end) {
      if (catalog && (_areas.isEmpty || _items.isEmpty)) {
        _failure ??= '未收到完整的地区和使命清单';
      }
      if (_failure != null) return MissionReply(error: _failure);
      return MissionReply(
        areas: Map.unmodifiable(_areas),
        items: List.unmodifiable(_items),
        rows: List.unmodifiable(_rows.values),
      );
    }
    if (_failure != null) return null;
    switch (line.split('|')) {
      case ['##TL', 'A', final name, final rooms]
          when catalog &&
              MissionQuery.validName(name) &&
              _areas.length < 512 &&
              (int.tryParse(rooms) ?? -1) >= 0:
        _areas[name] = int.parse(rooms);
      case ['##TL', 'N', final name]
          when catalog && MissionQuery.validName(name) && _items.length < 1024:
        _items.add(name);
      case ['##TL', 'R', final name, final area, final brief, final full]
          when !catalog &&
              MissionQuery.validName(name) &&
              _rows.length < 1024 &&
              (query.mode == MissionMode.area
                  ? area == query.names.single || area == '-'
                  : query.names.contains(name)) &&
              (area == '-'
                  ? brief.isEmpty && full.isEmpty
                  : MissionQuery.validName(area) && brief.isNotEmpty) &&
              brief.length + full.length <= 2048:
        _rows[name] = (name: name, area: area, brief: brief, full: full);
      case ['##TL', 'X', final need, final have]
          when !catalog &&
              int.tryParse(need) != null &&
              int.tryParse(have) != null:
        _failure = '心神不足：本次需要 $need 点，当前有 $have 点。';
      default:
        _failure = '使命回包与查询不符，已停止。';
    }
    return null;
  }
}
