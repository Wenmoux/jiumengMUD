// [INPUT]: ANSI 分类、独立菜单包、按键面板数据和共享目录契约。
// [OUTPUT]: 可编辑分类与页签、停用按钮迁移、本地机器人入口、宏序列展开及稳定编号菜单合并。
// [POS]: ANSI 专用按钮模型；不读取或迁移 ZJ 服务端菜单。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'catalog.dart';
import 'ansi_command_macro.dart';
export 'ansi_command_macro.dart'
    show expandAnsiCommandMacro, hasAnsiCommandMacro;

const maxAnsiCommandImportBytes = 16 * 1024 * 1024;

typedef MuderMenuImport = ({
  Map<String, dynamic> package,
  List<String> notices,
});

bool isMuderButtonPanel(dynamic wire) =>
    wire is Map &&
    !wire.containsKey('format') &&
    wire.containsKey('pages') &&
    wire.containsKey('rows') &&
    wire.containsKey('cols');

MuderMenuImport convertMuderButtonPanel(
  dynamic wire, {
  String id = 'muder-buttons-v1',
  String name = '自定按键',
  String entryGroup = '我的',
}) {
  final panel = _menuFields(wire, const {
    'version',
    'rows',
    'cols',
    'pages',
    'currentPageIndex',
    'window',
  }, '按键配置');
  final rows = panel['rows'], cols = panel['cols'], pages = panel['pages'];
  if (panel['version'] is! String ||
      !RegExp(r'^1\.\d+\.\d+$').hasMatch(panel['version'] as String) ||
      rows is! int ||
      rows < 1 ||
      rows > 20 ||
      cols is! int ||
      cols < 1 ||
      cols > 10 ||
      pages is! List ||
      pages.isEmpty ||
      pages.length > 16) {
    throw const FormatException('按键配置须有 1–20 行、1–10 列及 1–16 页');
  }
  final selected = panel['currentPageIndex'];
  if (selected != null &&
      (selected is! int || selected < 0 || selected >= pages.length)) {
    throw const FormatException('当前页编号超出页签范围');
  }
  if (panel['window'] != null) {
    final window = _menuFields(panel['window'], const {
      'width',
      'height',
      'left',
      'top',
    }, '窗口');
    if (window.values.any((value) => value is! num || !value.isFinite)) {
      throw const FormatException('窗口位置和尺寸须为有限数值');
    }
  }
  var empty = 0, actions = 0;
  final tabs = <Map<String, dynamic>>[];
  for (final (pageIndex, rawPage) in pages.indexed) {
    final page = _menuFields(rawPage, const {'name', 'buttons'}, '页签');
    final buttons = page['buttons'];
    if (!validAnsiName(page['name']) ||
        buttons is! List ||
        buttons.length != rows * cols) {
      throw FormatException('第 ${pageIndex + 1} 页的名称或按键格数无效');
    }
    final commands = <Map<String, String>>[];
    for (final (buttonIndex, rawButton) in buttons.indexed) {
      final button = _menuFields(rawButton, const {
        'name',
        'cmd',
        'color',
      }, '按键');
      final label = button['name'], command = button['cmd'];
      if (label is! String ||
          command is! String ||
          button['color'] != null && button['color'] is! String) {
        throw FormatException('第 ${pageIndex + 1} 页第 ${buttonIndex + 1} 格字段无效');
      }
      if (command.trim().isEmpty) {
        empty++;
        continue;
      }
      if (command.trimLeft().startsWith('_')) {
        throw FormatException('按键「$label」含应用内部命令');
      }
      if (command.contains(';') || hasAnsiCommandMacro(command)) {
        try {
          expandAnsiCommandMacro(command);
        } on FormatException {
          throw FormatException('按键「$label」的指令组格式无效');
        }
      }
      commands.add({'name': label.trim(), 'command': command.trim()});
      actions++;
    }
    tabs.add({'name': (page['name'] as String).trim(), 'commands': commands});
  }
  if (actions > 256) throw const FormatException('按键合计超过 256 条操作');
  final package = <String, dynamic>{
    'format': 'jiumeng-ansi-menu',
    'version': 1,
    'entry': {'name': name, 'command': id, 'group': entryGroup},
    'menu': {
      'id': id,
      'name': name,
      'listOnly': true,
      'commands': <Map<String, String>>[],
      'tabs': tabs,
    },
  };
  AnsiCommandGroup.parse([package['menu']]);
  return (
    package: package,
    notices: List.unmodifiable([
      '页序和可发令按键顺序已保留，窗口与配色使用旧梦主题',
      if (empty > 0) '$empty 个无指令格按空位略过',
    ]),
  );
}

class AnsiCommandTab {
  AnsiCommandTab(this.name, Iterable<CatalogOperation> operations)
    : operations = List.unmodifiable(operations);
  final String name;
  final List<CatalogOperation> operations;

  Map<String, dynamic> toJson() => {
    'name': name,
    'commands': [
      for (final op in operations)
        {
          'name': op.label,
          'command': op.commandTemplate,
          if (op.confirm) 'confirm': true,
          if (op.parameters.isNotEmpty)
            'parameters': [
              for (final p in op.parameters)
                {
                  'name': p.name,
                  if (p.kind != CatalogValue.text) 'kind': p.kind.name,
                  if (p.source != CatalogSource.input) 'source': p.source.name,
                  if (p.catalogKey != null) 'catalogKey': p.catalogKey,
                  if (p.query != null) 'query': p.query,
                  if (p.optional) 'optional': true,
                  if (p.maximum != null) 'maximum': p.maximum,
                },
            ],
        },
    ],
  };
}

Map _menuFields(dynamic wire, Set<String> fields, String label) {
  if (wire is! Map) throw FormatException('$label 须为对象');
  for (final key in wire.keys) {
    if (!fields.contains(key)) throw FormatException('$label 含未知字段 $key');
  }
  return wire;
}

bool _menuFlag(Map wire, String key) {
  if (!wire.containsKey(key)) return false;
  if (wire[key] is! bool) throw FormatException('$key 须为 true 或 false');
  return wire[key] as bool;
}

T _menuEnum<T extends Enum>(Map wire, String key, List<T> options, T fallback) {
  if (!wire.containsKey(key)) return fallback;
  return options.where((option) => option.name == wire[key]).firstOrNull ??
      (throw FormatException(
        '$key 须为 ${options.map((v) => v.name).join(" / ")}',
      ));
}

CatalogParameter _menuParameter(dynamic raw) {
  final p = _menuFields(raw, const {
    'name',
    'source',
    'kind',
    'query',
    'catalogKey',
    'optional',
    'maximum',
  }, '操作参数');
  final name = p['name'];
  if (name is! String) throw const FormatException('操作参数须有名称');
  for (final key in ['query', 'catalogKey']) {
    if (p.containsKey(key) &&
        (!validAnsiCommand(p[key]) || (p[key] as String).contains(';'))) {
      throw FormatException('参数 $name 的 $key 须为有效的单行目录键或查询');
    }
  }
  if (p.containsKey('maximum') && p['maximum'] is! int) {
    throw FormatException('参数 $name 的 maximum 须为整数');
  }
  final source = _menuEnum(
    p,
    'source',
    CatalogSource.values,
    CatalogSource.input,
  );
  final query = (p['query'] as String?)?.trim();
  final catalogKey = (p['catalogKey'] as String?)?.trim() ?? query;
  if (source == CatalogSource.server && catalogKey == null) {
    throw FormatException('参数 $name 以服务器为来源，须声明 catalogKey 或 query');
  }
  return CatalogParameter(
    name: name,
    kind: _menuEnum(p, 'kind', CatalogValue.values, CatalogValue.text),
    source: source,
    catalogKey: catalogKey,
    query: query,
    optional: _menuFlag(p, 'optional'),
    maximum: p['maximum'] as int?,
  );
}

CatalogOperation _menuOperation(dynamic raw) {
  final op = _menuFields(raw, const {
    'name',
    'command',
    'confirm',
    'parameters',
  }, '页签操作');
  final params = op.containsKey('parameters') ? op['parameters'] : const [];
  if (!validAnsiName(op['name']) ||
      params is! List ||
      params.length > 12 ||
      !_validMenuCommand(op['command'], params)) {
    throw const FormatException('页签按钮名称或指令无效');
  }
  return CatalogOperation(
    label: op['name'] as String,
    commandTemplate: (op['command'] as String).trim(),
    confirm: _menuFlag(op, 'confirm'),
    parameters: params.map(_menuParameter),
  );
}

bool _validMenuCommand(Object? raw, List parameters) {
  if (raw is! String) return false;
  final command = raw.trim();
  if (!command.contains(';') && !hasAnsiCommandMacro(command)) {
    return validAnsiCommand(command);
  }
  if (parameters.isNotEmpty || command.startsWith('_')) return false;
  try {
    expandAnsiCommandMacro(command);
    return true;
  } on FormatException {
    return false;
  }
}

List<AnsiCommandTab> _menuTabs(Map group, String? id) {
  if (!group.containsKey('tabs')) return const [];
  _menuFields(group, const {
    'name',
    'commands',
    'tabs',
    'listOnly',
    'popup',
    'id',
  }, '页签菜单');
  final wire = group['tabs'];
  if (wire is! List || wire.length > 16)
    throw const FormatException('每个本地菜单最多 16 个页签');
  if (wire.isEmpty) return const [];
  if (id == null ||
      group['listOnly'] != true ||
      group['popup'] == true ||
      (group['commands'] as List).isNotEmpty) {
    throw const FormatException(
      '页签菜单须有稳定 id、listOnly:true 和空 commands，不能同时启用 popup',
    );
  }
  var actions = 0;
  final names = <String>{};
  return List.unmodifiable(
    wire.map((value) {
      final tab = _menuFields(value, const {'name', 'commands'}, '页签');
      final name = tab['name'], cmds = tab['commands'];
      if (!validAnsiName(name) ||
          !names.add((name as String).trim()) ||
          cmds is! List) {
        throw const FormatException('页签名称须唯一且 commands 须为数组');
      }
      actions += cmds.length;
      if (actions > 256) throw const FormatException('每个本地菜单合计最多 256 条操作');
      try {
        return AnsiCommandTab(name, cmds.map(_menuOperation));
      } on FormatException catch (error) {
        throw FormatException('页签 $name：${error.message}');
      }
    }),
  );
}

class AnsiCommandGroup {
  const AnsiCommandGroup(
    this.name,
    this.commands, {
    this.popup = false,
    this.listOnly = false,
    this.id,
    this.tabs = const [],
  });
  final String name;
  final List<(String, String)> commands;
  final bool popup;
  final bool listOnly;
  final String? id;
  final List<AnsiCommandTab> tabs;
  String get entry => '_ansi_group ${id ?? name}';
  AnsiCommandGroup copyWith({
    String? name,
    List<(String, String)>? commands,
    String? id,
    List<AnsiCommandTab>? tabs,
  }) => AnsiCommandGroup(
    name ?? this.name,
    commands ?? this.commands,
    popup: popup,
    listOnly: listOnly,
    id: id ?? this.id,
    tabs: tabs ?? this.tabs,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    if (popup) 'popup': true,
    if (listOnly) 'listOnly': true,
    if (id != null) 'id': id,
    if (tabs.isNotEmpty) 'tabs': [for (final tab in tabs) tab.toJson()],
    'commands': [
      for (final item in commands) {'name': item.$1, 'command': item.$2},
    ],
  };

  static bool isRetiredCommand(String order) => const {
    '_ansi_shooter',
    '_ansi_shooter_start',
    '_ansi_shooter_stop',
  }.contains(order.trim());

  static List<AnsiCommandGroup> parse(dynamic json) {
    if (json is! List || json.length > 64) {
      throw const FormatException('分类格式无效');
    }
    final ids = <String>{};
    final groups = List<AnsiCommandGroup>.unmodifiable(
      json.map((item) {
        if (item is! Map ||
            !validAnsiName(item['name']) ||
            item['commands'] is! List) {
          throw const FormatException('分类格式无效');
        }
        final commands = item['commands'] as List;
        if (commands.length > 256) throw const FormatException('每类最多 256 条');
        if (item.containsKey('popup') && item['popup'] is! bool) {
          throw const FormatException('弹窗选项必须为 true 或 false');
        }
        if (item.containsKey('listOnly') && item['listOnly'] is! bool) {
          throw const FormatException('列表选项必须为 true 或 false');
        }
        final id = item['id'];
        if (id != null &&
            (id is! String ||
                !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id) ||
                !ids.add(id))) {
          throw const FormatException('列表标识无效或重复');
        }
        return AnsiCommandGroup(
          item['name'] as String,
          List.unmodifiable(
            commands.map((cell) {
              if (cell is! Map ||
                  !validAnsiName(cell['name']) ||
                  !validAnsiCommand(cell['command'])) {
                throw const FormatException('指令格式无效');
              }
              return (cell['name'] as String, cell['command'] as String);
            }),
          ),
          popup: item['popup'] == true,
          listOnly: item['listOnly'] == true,
          id: id as String?,
          tabs: _menuTabs(item, id),
        );
      }),
    );
    return _migrateGroups(groups);
  }

  static List<AnsiCommandGroup> _migrateGroups(List<AnsiCommandGroup> groups) {
    List<AnsiCommandGroup>? result;
    for (final (index, group) in groups.indexed) {
      if (!group.commands.any((item) => isRetiredCommand(item.$2))) continue;
      result ??= List.of(groups);
      result[index] = group.copyWith(
        commands: List.unmodifiable(
          group.commands.where((item) => !isRetiredCommand(item.$2)),
        ),
      );
    }
    if (result == null) return groups;
    // 数字跳转依赖位置，按编号和名称引用的目标也保留。
    final targets = <String>{
      for (final group in result)
        for (final item in group.commands) ?ansiListTarget(item.$2),
    };
    if (targets.any((key) => int.tryParse(key) != null)) {
      return List.unmodifiable(result);
    }
    return List.unmodifiable([
      for (final (index, group) in result.indexed)
        if (identical(group, groups[index]) ||
            group.commands.isNotEmpty ||
            group.listOnly ||
            targets.contains(group.id) ||
            targets.contains(group.name))
          group,
    ]);
  }
}

bool sameAnsiGroupContents(AnsiCommandGroup a, AnsiCommandGroup b) =>
    a.name == b.name &&
    a.id == b.id &&
    a.popup == b.popup &&
    a.listOnly == b.listOnly &&
    a.tabs.isEmpty &&
    b.tabs.isEmpty &&
    a.commands.length == b.commands.length &&
    a.commands.indexed.every((item) => item.$2 == b.commands[item.$1]);

const robotListCommand = '_robots';
const robotImportCommand = '_robot_import';
const ansiRobotButtons = [
  ('任务列表', robotListCommand),
  ('导入方案', robotImportCommand),
];

bool isRobotMenuCommand(String input) {
  final command = input.trim();
  return command == robotListCommand || command == robotImportCommand;
}

final _robotMenuOrder = RegExp(
  r'(?:^|[;\r\n])\s*_(?:robots|robot_import)(?=\s|;|$)',
);

bool containsRobotMenuCommand(String input) =>
    input.contains('_robot') && _robotMenuOrder.hasMatch(input);

// 适配包只更新自身提供的按钮，保留用户决定显示的本地入口。
AnsiCommandGroup withoutDefaultRobotButtons(AnsiCommandGroup group) =>
    group.copyWith(
      commands: [
        for (final button in group.commands)
          if (!ansiRobotButtons.contains(button)) button,
      ],
    );

bool isBuiltinAnsiGroup(AnsiCommandGroup group) {
  // 编辑器为无编号的内置分类分配临时编号。仅精确匹配原始内容时可替换。
  if (group.id != null &&
      !RegExp(r'^group_[a-z0-9]+_\d+$').hasMatch(group.id!)) {
    return false;
  }
  final firstLocal = group.commands.indexWhere(ansiRobotButtons.contains);
  if (firstLocal >= 0 &&
      !group.commands.skip(firstLocal).every(ansiRobotButtons.contains)) {
    return false;
  }
  final comparable = AnsiCommandGroup(
    group.name,
    withoutDefaultRobotButtons(group).commands,
    popup: group.popup,
    listOnly: group.listOnly,
    tabs: group.tabs,
  );
  return [
    if (firstLocal == 0) const AnsiCommandGroup('常用指令', []),
    ...commonAnsiGroups,
    ...defaultAnsiGroups,
    ...legacyDefaultAnsiGroups,
  ].any(
    (candidate) => sameAnsiGroupContents(
      withoutDefaultRobotButtons(candidate),
      comparable,
    ),
  );
}

List<AnsiCommandGroup> addAnsiRobotButtons(
  List<AnsiCommandGroup> groups, {
  Iterable<(String, String)> buttons = ansiRobotButtons,
}) {
  final index = groups.indexWhere(
    (g) => !g.listOnly && currentAnsiDefaultName(g.name) == '常用指令',
  );
  if (groups.isEmpty || index < 0 && groups.length >= 64) return groups;
  final existing = groups.expand((g) => g.commands);
  final missing = buttons.where(
    (button) => !existing.any(
      (item) => item.$1.trim() == button.$1 || item.$2.trim() == button.$2,
    ),
  );
  final target = index < 0 ? const AnsiCommandGroup('常用指令', []) : groups[index];
  final commands = [
    ...target.commands,
    ...missing.take(256 - target.commands.length),
  ];
  if (commands.length == target.commands.length) return groups;
  final updated = target.copyWith(commands: List.unmodifiable(commands));
  return List.unmodifiable([
    for (final (i, group) in groups.indexed) i == index ? updated : group,
    if (index < 0) updated,
  ]);
}

List<AnsiCommandGroup> importAnsiCommandGroups(
  dynamic wire,
  List<AnsiCommandGroup> existing,
) {
  if (isMuderButtonPanel(wire)) {
    wire = convertMuderButtonPanel(wire).package;
  }
  if (wire is List) {
    final imported = AnsiCommandGroup.parse(wire);
    if (imported.any((g) => g.id != null)) return imported;
    final names = imported.map((g) => g.name).toSet();
    final result = [
      ...imported,
      ...existing.where((g) => g.listOnly && !names.contains(g.name)),
    ];
    if (result.length > 64) throw const FormatException('分类和列表合计最多 64 个');
    return List.unmodifiable(result);
  }
  final package = _menuFields(wire, const {
    'format',
    'version',
    'menu',
    'entry',
  }, '单菜单包');
  if (package['format'] != 'jiumeng-ansi-menu' ||
      package['version'] is! int ||
      package['version'] != 1) {
    throw const FormatException('不支持的 ANSI 菜单包格式或版本');
  }
  final menu = AnsiCommandGroup.parse([package['menu']]).singleOrNull;
  if (menu == null || menu.tabs.isEmpty) {
    throw const FormatException('独立菜单包须包含至少一个本地页签');
  }
  final entry = _menuFields(package['entry'], const {
    'name',
    'command',
    'group',
  }, '菜单入口');
  final targetName = entry.containsKey('group') ? entry['group'] : '我的';
  if (!validAnsiName(targetName)) throw const FormatException('菜单入口的目标分类名无效');
  final anchor = _menuOperation({
    'name': entry['name'],
    'command': entry['command'],
  });

  final result = [...existing];
  final installed = result.indexWhere((g) => g.id == menu.id);
  final targets = {menu.id!};
  if (installed >= 0) {
    if (!result[installed].listOnly) {
      throw FormatException('菜单编号 ${menu.id} 已属于普通分类');
    }
    for (final old in [result[installed].name, '$installed']) {
      if (ansiCommandGroupIndex(existing, old) == installed) targets.add(old);
    }
    result[installed] = menu;
  } else {
    result.add(menu);
  }

  (int, int)? linked, ordinary;
  for (final (i, group) in result.indexed) {
    if (group.id == menu.id) continue;
    List<(String, String)>? migrated;
    for (final (j, item) in group.commands.indexed) {
      if (targets.contains(ansiListTarget(item.$2))) {
        linked ??= (i, j);
        if (item.$2 != menu.entry) {
          migrated ??= [...group.commands];
          migrated[j] = (item.$1, menu.entry);
        }
      }
      if (item.$2 == anchor.commandTemplate) ordinary ??= (i, j);
    }
    if (migrated != null)
      result[i] = group.copyWith(commands: List.unmodifiable(migrated));
  }
  final found = linked ?? ordinary;
  if (found != null) {
    final (i, j) = found;
    final commands = [...result[i].commands];
    commands[j] = (anchor.label, menu.entry);
    result[i] = result[i].copyWith(commands: List.unmodifiable(commands));
  } else {
    int category(String name) =>
        result.indexWhere((g) => !g.listOnly && g.name == name);
    var i = category(targetName as String);
    if (i < 0) i = category('我的');
    if (i < 0) {
      i = result.length;
      result.add(const AnsiCommandGroup('我的', []));
    }
    if (result[i].commands.length >= 256) {
      throw FormatException('分类 ${result[i].name} 已有 256 条指令');
    }
    result[i] = result[i].copyWith(
      commands: List.unmodifiable([
        ...result[i].commands,
        (anchor.label, menu.entry),
      ]),
    );
  }
  if (result.length > 64) throw const FormatException('分类和列表合计最多 64 个');
  return List.unmodifiable(result);
}

int ansiCommandGroupIndex(List<AnsiCommandGroup> groups, String target) {
  final identified = groups.indexWhere((g) => g.id == target);
  if (identified >= 0) return identified;
  final named = groups.indexWhere((g) => g.name == target);
  if (named >= 0) return named;
  final index = int.tryParse(target);
  return index != null && index >= 0 && index < groups.length ? index : -1;
}

// 只为旧导出保留别名；新按钮统一引用列表标识。
String? ansiListTarget(String order) => switch (order.trim()) {
  '_fly' || '_ansi_flight' => 'flight',
  '_ansi_tasks' => 'tasks',
  final value when value.startsWith('_ansi_group ') =>
    value.substring(12).trim(),
  _ => null,
};

bool validAnsiName(dynamic value) =>
    value is String &&
    value.trim().isNotEmpty &&
    value.runes.length <= 24 &&
    !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value);
bool validAnsiCommand(dynamic value) =>
    value is String &&
    value.trim().isNotEmpty &&
    value.runes.length <= 240 &&
    !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value);

List<(String, String)> parseAnsiCommandLines(String text) {
  final result = <(String, String)>[];
  for (final (index, raw) in text.split('\n').indexed) {
    if (raw.trim().isEmpty) continue;
    final line = raw.trim();
    final comma = line.indexOf(RegExp('[,，]'));
    if (comma <= 0 ||
        !validAnsiName(line.substring(0, comma).trim()) ||
        !validAnsiCommand(line.substring(comma + 1).trim())) {
      throw FormatException('第 ${index + 1} 行请填写 名称,指令；指令 ≤240 字');
    }
    result.add((
      line.substring(0, comma).trim(),
      line.substring(comma + 1).trim(),
    ));
  }
  if (result.length > 256) throw const FormatException('每个列表最多 256 条指令');
  return List.unmodifiable(result);
}

enum AnsiButtonMode { automatic, command, list }

// 草稿借用同一模型；listOnly 区分直接指令和延迟执行的子列表。
AnsiCommandGroup parseAnsiButtonDraft(
  String name,
  String source, {
  AnsiButtonMode mode = AnsiButtonMode.automatic,
}) {
  final lines = source.split('\n').where((s) => s.trim().isNotEmpty).toList();
  final asList =
      mode == AnsiButtonMode.list ||
      mode == AnsiButtonMode.automatic && lines.length > 1;
  if (asList) {
    if (!validAnsiName(name.trim())) throw const FormatException('请填写列表按钮名称');
    final rows = parseAnsiCommandLines(source);
    if (rows.isEmpty) throw const FormatException('列表至少填写一条 名称,指令');
    return AnsiCommandGroup(name.trim(), rows, listOnly: true);
  }
  if (lines.length != 1) throw const FormatException('直接指令只填写一行');
  var label = name.trim();
  var order = lines.single.trim();
  if (!(mode == AnsiButtonMode.command && label.isNotEmpty) &&
      RegExp('[,，]').hasMatch(order)) {
    final row = parseAnsiCommandLines(order).single;
    label = label.isEmpty ? row.$1 : label;
    order = row.$2;
  }
  if (!validAnsiName(label)) throw const FormatException('请填写按钮名称，或使用 名称,指令');
  if (!validAnsiCommand(order)) throw const FormatException('指令为单行，最多 240 字');
  return AnsiCommandGroup(label, [(label, order)]);
}

const _ansiBasicCommands = [
  ('查看环境', 'look'),
  ('健康状态', 'hp'),
  ('综合属性', 'score'),
  ('查看背包', 'inventory'),
  ('查看地图', 'map'),
  ('游戏指南', 'help'),
  ('参数设定', '_ansi_settings'),
  ('环境变量', '_ansi_environment'),
];

const commonAnsiGroups = [
  AnsiCommandGroup('常用指令', [..._ansiBasicCommands, ...ansiRobotButtons]),
  AnsiCommandGroup('技能相关', [('查看技能', 'skills')]),
  AnsiCommandGroup('聊天频道', [('在线玩家', 'who')]),
];

const defaultAnsiGroups = [
  AnsiCommandGroup('常用指令', [
    ..._ansiBasicCommands,
    ('乘雕飞行', '_ansi_flight'),
    ('自动任务', '_ansi_tasks'),
    ...ansiRobotButtons,
  ]),
  AnsiCommandGroup('战斗相关', [('内力回血', 'exert recover'), ('激发武功', 'enable')]),
  AnsiCommandGroup('技能相关', [('查看技能', 'skills'), ('日常练功', 'practice')]),
  AnsiCommandGroup('聊天频道', [('在线玩家', 'who')]),
];

const legacyDefaultAnsiGroups = [
  AnsiCommandGroup('常用', [
    ('看环境', 'look'),
    ('看状态', 'hp'),
    ('人物', 'score'),
    ('行囊', 'inventory'),
    ('看地图', 'map'),
    ('帮助', 'help'),
    ('参数设置', '_ansi_settings'),
    ('环境变量', '_ansi_environment'),
  ]),
  AnsiCommandGroup('常用', [
    ('看环境', 'look'),
    ('看状态', 'hp'),
    ('人物', 'score'),
    ('行囊', 'inventory'),
    ('看地图', 'map'),
    ('帮助', 'help'),
    ('参数设置', '_ansi_settings'),
    ('环境变量', '_ansi_environment'),
    ('飞行', '_ansi_flight'),
    ('自动任务', '_ansi_tasks'),
  ]),
  AnsiCommandGroup('战斗', [('恢复', 'exert recover'), ('激发', 'enable')]),
  AnsiCommandGroup('学习', [('武学', 'skills')]),
  AnsiCommandGroup('学习', [('武学', 'skills'), ('练习', 'practice')]),
  AnsiCommandGroup('社交', [('在线', 'who')]),
];

String currentAnsiDefaultName(String name) =>
    const {
      '常用': '常用指令',
      '学习': '技能相关',
      '社交': '聊天频道',
      '战斗': '战斗相关',
      '任务': '功能相关',
    }[name] ??
    name;
