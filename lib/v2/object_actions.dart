/*
 * [INPUT]: 统一对象编号、查看命令和对象类型。
 * [OUTPUT]: ANSI 与 ZJ 共用的人物和物件操作菜单。
 * [POS]: 协议无关的场景对象动作工厂。协议解析器只负责提供对象事实。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

List<Map<String, Object?>> mudObjectActions(
  String target, {
  String? lookCommand,
  bool person = true,
}) {
  final actions = <Map<String, Object?>>[
    {
      'id': 'look_$target',
      'label': '查看描述',
      'command': lookCommand?.trim().isNotEmpty == true
          ? lookCommand!.trim()
          : 'look $target',
    },
  ];
  if (!person) return actions;
  actions.addAll([
    {
      'id': 'hp_$target',
      'label': '人物状态',
      'command': 'hp $target',
      'action': 'open_attributes',
    },
    {
      'id': 'score_$target',
      'label': '综合属性',
      'command': 'score $target',
      'action': 'open_attributes',
    },
    {
      'id': 'fight_$target',
      'label': '切磋',
      'command': 'fight $target',
      'confirm': true,
    },
    {
      'id': 'kill_$target',
      'label': '击杀',
      'command': 'kill $target',
      'confirm': true,
    },
    {
      'id': 'give_$target',
      'label': '给予',
      'command': r'give $txt# to ' + target,
      'interactive': true,
      'popup': {
        'title': '给予 · $target',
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
    {'id': 'skills_$target', 'label': '查看技能', 'command': 'skills $target'},
    {'id': 'shopping_$target', 'label': '购物', 'command': 'list $target'},
    {
      'id': 'apprentice_$target',
      'label': '拜师',
      'command': 'apprentice $target',
      'confirm': true,
    },
  ]);
  return actions;
}
