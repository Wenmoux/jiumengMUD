// [INPUT]: 适配包的连接预设、菜单、解析描述、展示、规则及动作声明。
// [OUTPUT]: ANSI 连接预设、菜单资源与引用图和只读解析、展示、操作契约。
// [POS]: ANSI 适配包编译器的结构校验，与运行态线路隔离。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'ansi_adapter_rules.dart';

AnsiAdapterConnection _connection(dynamic raw) {
  final c = adapterObject(raw, {
    'name',
    'host',
    'port',
    'protocol',
    'encoding',
    'lineEnding',
    'autoLogin',
    'url',
  }, 'connection');
  if (c['name'] != null) {
    adapterString(c['name'], 'connection name', limit: 128);
  }
  final host = adapterString(c['host'], 'connection host', limit: 256).trim();
  if (host.isEmpty || RegExp(r'[\s/\\@?#]').hasMatch(host)) {
    throw const FormatException('connection host 请填写域名或 IP，端口单独填写');
  }
  if (host.contains(':')) {
    try {
      Uri.parseIPv6Address(host);
    } on FormatException {
      throw const FormatException('connection host 请填写有效的 IPv6 地址或单独的主机名');
    }
  }
  final port = c['port'];
  if (port is! int || port < 1 || port > 65535) {
    throw const FormatException('connection port 无效');
  }
  _choice(c['protocol'], {'ansi', 'evennia'}, 'connection protocol');
  _choice(c['encoding'], {
    'auto',
    'utf8',
    'gbk',
    'latin1',
  }, 'connection encoding');
  _choice(c['lineEnding'], {'\r\n', '\n', '\r'}, 'connection lineEnding');
  if (c['autoLogin'] != null && c['autoLogin'] is! bool) {
    throw const FormatException('connection autoLogin 须为布尔值');
  }
  if (c['url'] != null) {
    final url = adapterString(c['url'], 'connection url', limit: 512);
    final parsed = Uri.tryParse(url);
    if (parsed == null || !{'ws', 'wss'}.contains(parsed.scheme)) {
      throw const FormatException('connection url 须为 ws 或 wss 地址');
    }
  }
  if (c['protocol'] == 'evennia') {
    final uri = Uri.tryParse(c['url'] as String? ?? '');
    if (uri == null ||
        uri.host.isEmpty ||
        uri.host != host.toLowerCase() ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        (uri.hasPort
                ? uri.port
                : uri.scheme == 'wss'
                ? 443
                : 80) !=
            port ||
        c['encoding'] != 'utf8' ||
        c['autoLogin'] == false) {
      throw const FormatException(
        'Evennia 需要同主机、同端口的 WebSocket 地址、UTF-8 和自动登录',
      );
    }
  }
  return (
    name: (c['name'] as String?)?.trim(),
    host: host,
    port: port,
    protocol: c['protocol'] as String,
    encoding: c['encoding'] as String,
    lineEnding: c['lineEnding'] as String,
    autoLogin: c['autoLogin'] as bool? ?? true,
    url: c['url'] as String?,
  );
}

void _checkMenus(List raw, List<AnsiCommandGroup> menus, List assets) {
  final targets = {
    for (final menu in menus)
      if (menu.id != null) menu.id!: menu,
  };
  final assetIds = <String>{};
  for (final raw in assets) {
    final asset = adapterObject(raw, {
      'id',
      'asset',
      'title',
      'hint',
    }, 'menuAsset');
    final id = _id(asset['id'], 'menuAsset id');
    if (targets.containsKey(id) || !assetIds.add(id)) {
      throw FormatException('菜单资源编号重复：$id');
    }
    if (!validAnsiName(asset['title'])) throw FormatException('菜单资源 $id 标题无效');
    if (asset.containsKey('hint')) {
      adapterString(asset['hint'], 'menuAsset hint');
    }
    final file = adapterString(asset['asset'], 'menuAsset asset');
    if (!file.startsWith('assets/') ||
        !file.endsWith('.json') ||
        file.contains('\\') ||
        file.split('/').any((s) => s.isEmpty || s == '..' || s == '.')) {
      throw const FormatException('menuAsset asset 必须是 assets 下的 JSON 文件');
    }
  }
  if (menus.length + assetIds.length > 64) {
    throw const FormatException('分类和列表合计最多 64 个');
  }
  for (final menu in raw) {
    adapterObject(menu, {
      'id',
      'name',
      'commands',
      'tabs',
      'listOnly',
      'popup',
    }, '菜单');
    for (final cell in menu['commands'] as List) {
      adapterObject(cell, {'name', 'command'}, '菜单按钮');
    }
    for (final tab in menu['tabs'] as List? ?? []) {
      adapterObject(tab, {'name', 'commands'}, '菜单页签');
    }
  }
  final visiting = <AnsiCommandGroup>{};
  final checked = <AnsiCommandGroup>{};
  void visit(AnsiCommandGroup menu) {
    if (checked.contains(menu)) return;
    if (!visiting.add(menu)) throw const FormatException('菜单引用缺失或循环');
    for (final target in menu.listTargets) {
      if (assetIds.contains(target)) continue;
      final child = targets[target];
      if (child == null) throw const FormatException('菜单引用缺失或循环');
      visit(child);
    }
    visiting.remove(menu);
    checked.add(menu);
  }

  menus.forEach(visit);
}

Map<String, dynamic> _parser(dynamic raw) {
  final p = adapterObject(raw, {
    'kind',
    'formats',
    'requirePattern',
    'emptyPattern',
    'failurePattern',
    'splitCellsPattern',
    'rowPattern',
    'rowLikePattern',
    'fields',
    'identity',
    'regions',
    'summaryMerge',
    'quantityPrefix',
    'requireAtLeastOne',
    'unmatched',
    'entryType',
    'headingPattern',
    'titleGroup',
    'sectionNames',
    'itemParserRef',
    'sectionParserRefs',
    'initialSection',
    'rootCommands',
    'declarationPattern',
    'syntaxGroup',
    'labelGroup',
    'numberedSources',
    'confirmCommands',
    'commandDeclarations',
    'linePrefixPattern',
    'lineSuffixPattern',
    'catalogMode',
    'fieldParserRef',
    'allowedCommands',
    'blockPattern',
  }, 'ParserSpec');
  final kind = p['kind'];
  _choice(kind, {
    'raw',
    'rows',
    'fields',
    'facts',
    'sections',
    'declaredCommands',
  }, 'parser kind');
  final specific = switch (kind) {
    'rows' => {
      'splitCellsPattern',
      'rowPattern',
      'rowLikePattern',
      'fields',
      'identity',
      'regions',
      'summaryMerge',
      'quantityPrefix',
      'requireAtLeastOne',
      'unmatched',
      'entryType',
    },
    'fields' => {'fields'},
    'facts' => {'formats', 'entryType'},
    'sections' => {
      'headingPattern',
      'titleGroup',
      'sectionNames',
      'itemParserRef',
      'sectionParserRefs',
      'initialSection',
    },
    'declaredCommands' => {
      'rootCommands',
      'declarationPattern',
      'syntaxGroup',
      'labelGroup',
      'numberedSources',
      'confirmCommands',
      'commandDeclarations',
      'linePrefixPattern',
      'lineSuffixPattern',
      'catalogMode',
      'fieldParserRef',
      'allowedCommands',
      'blockPattern',
    },
    _ => <String>{},
  };
  for (final key in p.keys) {
    if (!{
      'kind',
      'requirePattern',
      'emptyPattern',
      'failurePattern',
      ...specific,
    }.contains(key)) {
      throw FormatException('$kind 不支持字段 $key');
    }
    if (key.endsWith('Pattern')) _pattern(p[key], key);
  }
  if (kind == 'rows') {
    if (p.containsKey('quantityPrefix') && p['quantityPrefix'] is! bool) {
      throw const FormatException('quantityPrefix 须为布尔值');
    }
    if (p['entryType'] != null)
      adapterString(p['entryType'], 'entryType', limit: 64);
    _pattern(p['rowPattern'], 'rowPattern');
    if (p['fields'] is! Map || (p['fields'] as Map).isEmpty)
      throw const FormatException('rows fields 须为非空对象');
    for (final entry in (p['fields'] as Map).entries) {
      _choice(entry.key, {
        'name',
        'id',
        'count',
        'level',
        'type',
        'status',
        'price',
        'detail',
      }, 'rows field');
      final field = adapterObject(entry.value, {
        'group',
        'transforms',
      }, 'rows 字段');
      _positive(field['group'], 'group', 32);
      _transforms(field['transforms'], 'transforms');
    }
    if (!(p['fields'] as Map).containsKey('name'))
      throw const FormatException('rows 必须声明 name');
    final identity = adapterObject(p['identity'], {
      'field',
      'duplicate',
    }, 'identity');
    if (identity['field'] != 'id' || !(p['fields'] as Map).containsKey('id'))
      throw const FormatException('identity 必须引用 id');
    _choice(identity['duplicate'], {'reject', 'occurrenceSuffix'}, 'duplicate');
    for (final region in adapterList(p['regions'] ?? [], 'regions', 16)) {
      final r = adapterObject(region, {
        'name',
        'startPattern',
        'endPattern',
        'contentGroup',
      }, 'region');
      _id(r['name'], 'region name');
      _pattern(r['startPattern'], 'startPattern');
      if (r.containsKey('endPattern')) _pattern(r['endPattern'], 'endPattern');
      if (r.containsKey('contentGroup'))
        _positive(r['contentGroup'], 'contentGroup', 32);
    }
    if (p.containsKey('summaryMerge'))
      _choice(p['summaryMerge'], {'byIdNameMaximum'}, 'summaryMerge');
    if (p.containsKey('requireAtLeastOne') && p['requireAtLeastOne'] is! bool)
      throw const FormatException('requireAtLeastOne 须为布尔值');
    if (p.containsKey('unmatched'))
      _choice(p['unmatched'], {'preserve'}, 'unmatched');
  } else if (kind == 'facts') {
    _validateFacts(p);
  } else if (kind == 'fields') {
    for (final rawField in adapterList(p['fields'], 'fields', 128)) {
      final f = adapterObject(rawField, {
        'name',
        'pattern',
        'group',
        'transforms',
      }, 'field');
      adapterString(f['name'], 'field name', limit: 64);
      _pattern(f['pattern'], 'field pattern');
      _positive(f['group'], 'field group', 32);
      _transforms(f['transforms'], 'field transforms');
    }
  } else if (kind == 'sections') {
    _pattern(p['headingPattern'], 'headingPattern');
    _positive(p['titleGroup'], 'titleGroup', 32);
    if (p['itemParserRef'] != null) _id(p['itemParserRef'], 'itemParserRef');
    final refs = p['sectionParserRefs'];
    if (refs != null) {
      if (refs is! Map || refs.length > 128)
        throw const FormatException('sectionParserRefs 须为最多128项的对象');
      for (final entry in refs.entries) {
        adapterString(entry.key, 'section name', limit: 64);
        _id(entry.value, 'section parser ref');
      }
    }
    if (refs == null && p['itemParserRef'] == null)
      throw const FormatException('sections 缺少栏目解析器');
    if (p['initialSection'] != null)
      adapterString(p['initialSection'], 'initialSection', limit: 64);
    final names = adapterList(p['sectionNames'] ?? [], 'sectionNames', 128);
    for (final name in names) {
      adapterString(name, 'section name', limit: 64);
    }
    if (names.toSet().length != names.length)
      throw const FormatException('sectionNames 重复');
  } else if (kind == 'declaredCommands') {
    if (p['allowedCommands'] != null) {
      final allowed = adapterList(p['allowedCommands'], 'allowedCommands', 512);
      for (final command in allowed)
        if (!(p['commandDeclarations'] as Map? ?? const {}).containsKey(
          command,
        ))
          throw const FormatException('allowedCommands 缺少声明映射');
    }
    if (p['fieldParserRef'] != null) _id(p['fieldParserRef'], 'fieldParserRef');
    final roots = adapterList(p['rootCommands'], 'rootCommands', 32);
    if (roots.isEmpty) throw const FormatException('rootCommands 不能为空');
    for (final root in roots) {
      _id(root, 'root command');
    }
    if (p['catalogMode'] != null)
      _choice(p['catalogMode'], {'products'}, 'catalogMode');
    if (p['commandDeclarations'] == null && p['catalogMode'] == null) {
      _pattern(p['declarationPattern'], 'declarationPattern');
      _positive(p['syntaxGroup'], 'syntaxGroup', 32);
      _positive(p['labelGroup'], 'labelGroup', 32);
    } else if (p['commandDeclarations'] != null) {
      final declarations = p['commandDeclarations'];
      if (declarations is! Map || declarations.length > 512)
        throw const FormatException('commandDeclarations 须为最多512项的对象');
      for (final entry in declarations.entries) {
        adapterString(entry.key, 'command syntax', limit: 2048);
        if (!roots.contains((entry.key as String).split(' ').first))
          throw const FormatException('声明命令不在 rootCommands 中');
        for (final raw in adapterList(entry.value, 'command expansions', 16)) {
          final expansion = adapterObject(raw, {
            'template',
            'label',
            'parameters',
            'confirm',
            'requirePattern',
            'rejectPattern',
          }, 'command declaration');
          for (final key in ['requirePattern', 'rejectPattern'])
            if (expansion[key] != null) _pattern(expansion[key], key);
          if (expansion['confirm'] != null && expansion['confirm'] is! bool)
            throw const FormatException('声明 confirm 须为布尔值');
          CatalogOperation(
            label: expansion['label'] == null
                ? '声明'
                : adapterString(expansion['label'], '声明label', limit: 128),
            commandTemplate: adapterString(
              expansion['template'],
              '声明template',
              limit: 8192,
            ),
            parameters: adapterList(
              expansion['parameters'] ?? [],
              '声明参数',
              12,
            ).map(_parameter),
            confirm: expansion['confirm'] == true,
          );
        }
      }
    }
    if (p['numberedSources'] != null && p['numberedSources'] is! Map)
      throw const FormatException('numberedSources 须为对象');
    for (final source in (p['numberedSources'] as Map? ?? {}).values) {
      final s = adapterObject(source, {
        'parameter',
        'catalogKey',
        'query',
      }, 'numberedSource');
      for (final key in s.keys) {
        adapterString(s[key], key);
      }
      if (s.length != 3) throw const FormatException('numberedSource 字段不完整');
    }
    for (final c in adapterList(
      p['confirmCommands'] ?? [],
      'confirmCommands',
      128,
    )) {
      adapterString(c, 'confirm command');
    }
  }
  return _freeze(p);
}

AnsiAdapterRule _rule(dynamic raw, Map<String, Map<String, dynamic>> parsers) {
  final r = adapterObject(raw, {
    'id',
    'family',
    'match',
    'mode',
    'priority',
    'wireCommand',
    'snapshotTopic',
    'refreshOnOpen',
    'completion',
    'timeoutMs',
    'onFailure',
    'parserRef',
    'presentation',
    'actions',
    'refreshCommand',
    'attachment',
    'effects',
  }, 'Rule');
  _id(r['id'], 'rule id');
  _id(r['family'], 'family');
  _choice(r['mode'], {'panel', 'send', 'builtin'}, 'mode');
  for (final effect in adapterList(r['effects'] ?? [], 'rule effects', 8)) {
    _choice(effect, {'equipment-change', 'inventory-operation'}, 'rule effect');
  }
  if (r.containsKey('snapshotTopic')) {
    final topic = adapterString(r['snapshotTopic'], 'snapshotTopic', limit: 96);
    if (r['mode'] != 'builtin' ||
        !RegExp(r'^[A-Za-z][A-Za-z0-9_.-]*$').hasMatch(topic)) {
      throw const FormatException('snapshotTopic 需要 builtin 和合法主题名');
    }
    _choice(r['family'], {'inventory', 'status', 'skills'}, '快照解析器');
  }
  if (r.containsKey('refreshOnOpen') &&
      (r['refreshOnOpen'] is! bool || r['snapshotTopic'] == null)) {
    throw const FormatException('refreshOnOpen 需要快照主题和布尔值');
  }
  if (r['mode'] == 'builtin' &&
      (r['wireCommand'] != null && r['snapshotTopic'] == null ||
          r['attachment'] != null ||
          r['actions'] != null)) {
    throw const FormatException('内置面板由命令选择解析器和动作');
  }
  final m = adapterObject(r['match'], {
    'exact',
    'template',
    'parameters',
  }, 'match');
  if (r.containsKey('priority')) {
    final priority = r['priority'];
    if (m['template'] == null ||
        priority is! int ||
        priority < -10000 ||
        priority > 10000) {
      throw const FormatException('priority 仅用于模板，取 -10000 至 10000 的整数');
    }
  }
  final exact = <String>[];
  final parameters = <CatalogParameter>[];
  RegExp? template;
  if (m.containsKey('exact')) {
    if (m.length != 1)
      throw const FormatException('exact 与 template/parameters 互斥');
    for (final command in adapterList(m['exact'], 'exact', 64)) {
      final c = adapterString(command, 'exact command', limit: 8192);
      CatalogOperation(label: '路由', commandTemplate: c);
      exact.add(normalizeAdapterCommand(c));
    }
    if (exact.isEmpty || exact.toSet().length != exact.length)
      throw const FormatException('exact 须非空且不重复');
  } else {
    final t = adapterString(m['template'], 'template', limit: 8192);
    parameters.addAll(
      adapterList(m['parameters'], 'parameters', 12).map(_parameter),
    );
    CatalogOperation(label: '路由', commandTemplate: t, parameters: parameters);
    final slots = _slots.allMatches(t).toList();
    if (slots.isEmpty ||
        t.startsWith('{') ||
        RegExp(r'\}\s*\{').hasMatch(t) ||
        parameters.any((p) => p.optional || p.source != CatalogSource.input) ||
        slots.map((s) => s[1]).join(',') !=
            parameters.map((p) => p.name).join(',')) {
      throw const FormatException('模板须含固定首词及无歧义、按顺序声明的必填输入参数');
    }
    var pattern = '', cursor = 0;
    for (final slot in slots) {
      pattern += RegExp.escape(t.substring(cursor, slot.start));
      pattern += '(.+?)';
      cursor = slot.end;
    }
    pattern += RegExp.escape(t.substring(cursor));
    template = RegExp('^$pattern\$');
  }
  if (r['snapshotTopic'] != null && exact.isEmpty) {
    throw const FormatException('结构化快照须使用 exact 查询，避免不同目标共用快照');
  }
  if (r['wireCommand'] != null) {
    CatalogOperation(
      label: '线路命令',
      commandTemplate: r['wireCommand'] as String,
      parameters: parameters,
    );
  }
  if (r['refreshCommand'] != null &&
      !exact.contains(normalizeAdapterCommand(r['refreshCommand'] as String))) {
    throw const FormatException('refreshCommand 须属于该规则 exact');
  }
  RegExp? endPattern;
  if (r['mode'] == 'panel') {
    if (r['completion'] != 'prompt') {
      final completion = adapterObject(r['completion'], {
        'endPattern',
        'matchTail',
      }, 'completion');
      endPattern = AnsiLineRules._compile(completion['endPattern'], 0);
      if (completion.containsKey('matchTail') &&
          completion['matchTail'] is! bool) {
        throw const FormatException('completion.matchTail 须为布尔值');
      }
    }
    if (r.containsKey('onFailure'))
      _choice(r['onFailure'], {'panel', 'text'}, 'onFailure');
    if (r.containsKey('timeoutMs')) {
      _positive(r['timeoutMs'], 'timeoutMs', 120000);
      if (r['timeoutMs'] < 500)
        throw const FormatException('timeoutMs 至少为 500');
    }
    if (!parsers.containsKey(r['parserRef']))
      throw const FormatException('parserRef 不存在');
    _presentation(r['presentation']);
    final parser = parsers[r['parserRef']]!;
    for (final tab in (r['presentation'] as Map)['tabs'] as List? ?? const []) {
      final source = tab['source'] as String;
      if (source.startsWith('sections.')) {
        final name = source.substring(9);
        final names = {
          ...(parser['sectionNames'] as List? ?? const []),
          ...(parser['sectionParserRefs'] as Map? ?? const {}).keys,
        };
        if (parser['kind'] != 'sections' ||
            name.isEmpty ||
            names.isNotEmpty && !names.contains(name))
          throw const FormatException('Tab 引用的栏目不存在');
      } else {
        final kind = {
          'body': 'text',
          'fields': 'fields',
          'entries': 'list',
          'actions': 'buttons',
        }[source];
        if (kind != tab['kind'])
          throw const FormatException('Tab source 与布局 kind 不一致');
      }
    }
  } else if (r.containsKey('parserRef') ||
      r.containsKey('presentation') ||
      r.containsKey('onFailure') ||
      r.containsKey('timeoutMs') ||
      r.containsKey('completion')) {
    throw const FormatException('仅 panel 规则可声明解析、布局或收包策略');
  }
  if (r.containsKey('attachment')) {
    final a = adapterObject(r['attachment'], {
      'provider',
      'slot',
    }, 'attachment');
    if (a['provider'] != 'inspection' ||
        a['slot'] != 'item' ||
        m['template'] != 'look {target}' ||
        r['mode'] != 'panel' ||
        parsers[r['parserRef']]?['kind'] != 'raw')
      throw const FormatException('仅支持 inspection.item 的物品 look 子规则');
  } else if (r['mode'] != 'builtin' &&
      (exact.any((c) => c.split(' ').first == 'look') ||
          m['template']?.startsWith('look ') == true)) {
    throw const FormatException('look 必须挂载 inspection.item，不能抢占人物 provider');
  }
  r['actions'] = adapterList(
    r['actions'] ?? [],
    'actions',
    128,
  ).map(_action).toList();
  final actions = r['actions'] as List;
  if (parsers[r['parserRef']]?['kind'] == 'facts' &&
      actions.any((a) => a['placement'] == 'entry')) {
    throw const FormatException('facts 只读条目不能绑定操作');
  }
  if (actions.map((a) => a['id']).toSet().length != actions.length)
    throw const FormatException('action id 重复');
  final entryAction = (r['presentation'] as Map?)?['entryAction'];
  if (entryAction != null &&
      !actions.any(
        (a) => a['id'] == entryAction && a['placement'] == 'entry',
      )) {
    throw const FormatException('entryAction 必须引用 entry 动作');
  }
  return AnsiAdapterRule._(
    _freeze(r),
    List.unmodifiable(exact),
    List.unmodifiable(parameters),
    template,
    endPattern,
  );
}

void _presentation(dynamic raw, {bool tab = false}) {
  final p = adapterObject(
    raw,
    tab
        ? {'id', 'name', 'source', 'kind', 'columns'}
        : {
            'kind',
            'title',
            'columns',
            'entryAction',
            'tabs',
            'localOverview',
            'factType',
          },
    'presentation',
  );
  _choice(
    p['kind'],
    tab
        ? {'text', 'fields', 'list', 'buttons'}
        : {'text', 'fields', 'list', 'buttons', 'inventory', 'tabs'},
    'presentation kind',
  );
  if (p.containsKey('columns')) _positive(p['columns'], 'columns', 4);
  if (tab) {
    _id(p['id'], 'tab id');
    adapterString(p['name'], 'tab name', limit: 64);
    final source = adapterString(p['source'], 'tab source');
    if (!{'body', 'fields', 'entries', 'actions'}.contains(source) &&
        !source.startsWith('sections.')) {
      throw const FormatException('非法展示 source');
    }
  } else {
    adapterString(p['title'], 'presentation title', limit: 128);
    if (p['factType'] != null)
      adapterString(p['factType'], 'factType', limit: 64);
    if (p['localOverview'] != null && p['localOverview'] is! bool)
      throw const FormatException('localOverview 须为布尔值');
    if (p['entryAction'] != null) _id(p['entryAction'], 'entryAction');
    if (p['kind'] == 'tabs') {
      final tabs = adapterList(p['tabs'], 'tabs', 64);
      if (tabs.isEmpty) throw const FormatException('tabs 不能为空');
      for (final t in tabs) {
        _presentation(t, tab: true);
      }
      if (tabs.map((t) => t['id']).toSet().length != tabs.length)
        throw const FormatException('tab id 重复');
    } else if (p.containsKey('tabs'))
      throw const FormatException('只有 tabs 布局可声明 tabs');
  }
}

bool _validPath(String path) =>
    {
      'entry.target',
      'origin.kind',
      'origin.current',
      'context.targetMatches',
      'context.itemConfirmed',
    }.contains(path) ||
    RegExp(r'^captures\.[A-Za-z0-9_\u3400-\u9fff]{1,32}$').hasMatch(path);

Map<String, dynamic> _action(dynamic raw) {
  final a = adapterObject(raw, {
    'id',
    'name',
    'kind',
    'placement',
    'when',
    'commandTemplate',
    'bindings',
    'parameters',
    'confirm',
    'target',
    'family',
  }, 'action');
  _id(a['id'], 'action id');
  adapterString(a['name'], 'action name', limit: 128);
  final kind = a['kind'];
  _choice(kind, {'query', 'send', 'refresh', 'back', 'close'}, 'action kind');
  if (a.containsKey('placement'))
    _choice(a['placement'], {
      'panel',
      'primary',
      'secondary',
      'entry',
    }, 'placement');
  for (final c in adapterList(a['when'] ?? [], 'when', 16)) {
    final condition = adapterObject(c, {
      'field',
      'equals',
      'exists',
    }, 'condition');
    if (condition['field'] is! String ||
        !_validPath(condition['field']) ||
        condition.length != 2 ||
        condition.containsKey('exists') && condition['exists'] is! bool ||
        condition.containsKey('equals') &&
            condition['equals'] is! String &&
            condition['equals'] is! bool &&
            condition['equals'] is! num) {
      throw const FormatException('when 路径、类型或比较方式无效');
    }
  }
  if (kind == 'query' || kind == 'send') {
    if (a.containsKey('target') || a.containsKey('family'))
      throw const FormatException('命令动作不支持 target/family');
    final bound = a['bindings'] ?? <String, dynamic>{};
    if (bound is! Map || bound.length > 12)
      throw const FormatException('bindings 无效');
    final parameters = adapterList(
      a['parameters'] ?? [],
      'action parameters',
      12,
    ).map(_parameter).toList();
    for (final entry in bound.entries) {
      final b = adapterObject(entry.value, {'from'}, 'binding');
      if (b['from'] is! String || !_validPath(b['from']))
        throw const FormatException('binding 来源不支持');
      parameters.add(
        CatalogParameter(
          name: entry.key as String,
          kind: CatalogValue.identifier,
        ),
      );
    }
    if (a.containsKey('confirm') && (kind != 'send' || a['confirm'] is! bool))
      throw const FormatException('仅 send 支持布尔 confirm');
    CatalogOperation(
      label: a['name'],
      commandTemplate: a['commandTemplate'],
      parameters: parameters,
    );
  } else {
    if ([
      'commandTemplate',
      'bindings',
      'parameters',
      'confirm',
    ].any(a.containsKey))
      throw const FormatException('导航动作不能声明发令字段');
    if (kind == 'refresh') {
      _choice(a['target'], {'parent', 'family'}, 'refresh target');
      if (a['target'] == 'family') _id(a['family'], 'refresh family');
    } else if (kind == 'back') {
      if (a['target'] != 'parent' || a.containsKey('family'))
        throw const FormatException('back 只支持 parent');
    } else if (a.containsKey('target') || a.containsKey('family'))
      throw const FormatException('close 不支持 target/family');
  }
  return _freeze(a);
}
