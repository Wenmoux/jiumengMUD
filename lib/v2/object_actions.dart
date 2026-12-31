/*
 * [INPUT]: 统一对象编号、查看命令和对象类型。
 * [OUTPUT]: ANSI 与 ZJ 共用的人物和物件操作菜单。
 * [POS]: 协议无关的场景对象动作工厂。协议解析器只负责提供对象事实。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

List<Map<String, Object?>> mudObjectActionDefinitions(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map)
        Map<String, Object?>.from(
          item.map((key, value) => MapEntry('$key', value)),
        ),
  ];
}

List<Map<String, Object?>> mudObjectActions(
  String target, {
  String? lookCommand,
  bool person = true,
  bool vendor = false,
  List<Map<String, Object?>>? definitions,
}) {
  final source = definitions ?? _defaultDefinitions;
  final actions = <Map<String, Object?>>[];
  for (final definition in source) {
    if (definition['personOnly'] == true && !person) continue;
    if (definition['vendorOnly'] == true && !vendor) continue;
    final action = _expandObjectAction(definition, target);
    if (action['command'] == 'look $target' &&
        lookCommand?.trim().isNotEmpty == true) {
      action['command'] = lookCommand!.trim();
    }
    if (action['id'] != null && action['label'] != null) actions.add(action);
  }
  if (actions.isEmpty) {
    actions.add({
      'id': 'look_$target',
      'label': '查看描述',
      'command': 'look $target',
    });
  }
  if (!person && definitions == null) return actions.take(1).toList();
  return actions;
}

List<Map<String, Object?>> mudInventoryActions(
  String target, {
  String name = '',
  List<Map<String, Object?>>? definitions,
}) {
  final source = definitions ?? _defaultInventoryDefinitions;
  final actions = <Map<String, Object?>>[];
  for (final definition in source) {
    final action = _expandInventoryAction(definition, target, name);
    if (action['id'] != null && action['label'] != null) actions.add(action);
  }
  return actions;
}

final List<Map<String, Object?>> _defaultDefinitions = [
  {'id': 'look_{target}', 'label': '查看描述', 'command': 'look {target}'},
  {
    'id': 'hp_{target}',
    'label': '人物状态',
    'command': 'hp {target}',
    'action': 'open_attributes',
    'personOnly': true,
  },
  {
    'id': 'score_{target}',
    'label': '综合属性',
    'command': 'score {target}',
    'action': 'open_attributes',
    'personOnly': true,
  },
  {
    'id': 'fight_{target}',
    'label': '切磋',
    'command': 'fight {target}',
    'confirm': true,
    'personOnly': true,
  },
  {
    'id': 'kill_{target}',
    'label': '击杀',
    'command': 'kill {target}',
    'confirm': true,
    'personOnly': true,
  },
  {
    'id': 'give_{target}',
    'label': '给予',
    'command': r'give $txt# to {target}',
    'interactive': true,
    'personOnly': true,
    'popup': {
      'title': '给予 · {target}',
      'notice': '填写物品编号，可在前面填写数量。',
      'fields': [
        {
          'id': 'item',
          'label': '物品与数量',
          'placeholder': '例如：1 sword',
          'required': true,
        },
      ],
    },
  },
  {
    'id': 'skills_{target}',
    'label': '查看技能',
    'command': 'skills {target}',
    'personOnly': true,
  },
  {
    'id': 'shopping_{target}',
    'label': '购物',
    'command': 'list {target}',
    'personOnly': true,
    'vendorOnly': true,
  },
  {
    'id': 'apprentice_{target}',
    'label': '拜师',
    'command': 'apprentice {target}',
    'confirm': true,
    'personOnly': true,
  },
];

final List<Map<String, Object?>> _defaultInventoryDefinitions = [
  {'id': 'look_{id}', 'label': '查看', 'command': 'look {id}'},
  {'id': 'wear_{id}', 'label': '装备', 'command': 'wear {id}'},
  {'id': 'wield_{id}', 'label': '持握', 'command': 'wield {id}'},
  {'id': 'use_{id}', 'label': '使用', 'command': 'use {id}'},
  {'id': 'eat_{id}', 'label': '吃', 'command': 'eat {id}'},
  {'id': 'drink_{id}', 'label': '喝', 'command': 'drink {id}'},
  {'id': 'remove_{id}', 'label': '脱下', 'command': 'remove {id}'},
  {'id': 'unwield_{id}', 'label': '收起', 'command': 'unwield {id}'},
  {'id': 'drop_{id}', 'label': '丢弃', 'command': 'drop {id}', 'confirm': true},
  {'id': 'uput_{id}', 'label': '存入随身格', 'command': 'uput {id}'},
  {'id': 'qput_{id}', 'label': '存入任务囊', 'command': 'qput {id}'},
  {'id': 'mput_{id}', 'label': '存入材料囊', 'command': 'mput {id}'},
  {
    'id': 'give_{id}',
    'label': '给予',
    'command': 'give {id} to {target}',
    'interactive': true,
    'popup': {
      'title': '给予 · {name}',
      'fields': [
        {'id': 'target', 'label': '人物代号', 'required': true},
      ],
    },
  },
];

Map<String, Object?> _expandObjectAction(
  Map<String, Object?> source,
  String target,
) {
  Object? expand(Object? value) {
    if (value is String) {
      return value
          .replaceAll('{{target}}', target)
          .replaceAll('{target}', target);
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

Map<String, Object?> _expandInventoryAction(
  Map<String, Object?> source,
  String target,
  String name,
) {
  Object? expand(Object? value) {
    if (value is String) {
      return value
          .replaceAll('{{id}}', target)
          .replaceAll('{id}', target)
          .replaceAll('{{name}}', name)
          .replaceAll('{name}', name);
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
