// [INPUT]: 已解码的脚本包入口、编号分组、回执条件与动作。
// [OUTPUT]: 根据原包执行证据匹配日常方案，生成携带本包路表的派送任务。
// [POS]: 自动化导入的方案识别层；不执行原包动作。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'lsu_archive.dart';
import 'lsu_routes.dart';
import 'automation_models.dart';

import 'dart:convert';

final _comments = RegExp(r'//[^\r\n]*|/\*.*?\*/', dotAll: true);
final _separators = RegExp(r'[;{}\r\n]+');
final _spaces = RegExp(r'\s+');
final _study = RegExp(r'\bxue\s+[^;{}\r\n]{1,200}\s+from\s+\S+');
final _health = RegExp(
  r'(?:^|[;\r\n}])\s*(?:hp\.qx|zt\.qx1|qi)\s*=\s*(?:%trim\()?%1\b',
);
final _spirit = RegExp(
  r'(?:^|[;\r\n}])\s*(?:hp\.js|zt\.js1|jing)\s*=\s*(?:%trim\()?%1\b',
);

Set<String> detectLsuJobs(List<int> bytes) =>
    identifyLsuJobs(decodeLsuArchive(bytes));

Set<String> identifyLsuJobs(List<LsuRecord> records) {
  final entries = <String>{};
  final receipts = <String>{};
  final health = <(String, String)>{}, spirit = <(String, String)>{};
  final meditation = <(String, String)>{}, breathing = <(String, String)>{};
  final commands = <String>{};
  var study = false, sortHerbs = false;
  var missedBird = false;
  for (final record in records) {
    if (!const {
      'Aliases',
      'Buttons',
      'Triggers',
      'Timers',
    }.contains(record.kind)) {
      continue;
    }
    final fields = record.fields;
    final alias = record.kind == 'Aliases';
    final script = (fields[alias ? 'Value' : 'CMD'] ?? '').replaceAll(
      _comments,
      '',
    );
    final orders = script
        .split(_separators)
        .map((part) => part.trim().replaceAll(_spaces, ' '))
        .toSet();
    commands.addAll(orders.map((order) => order.split(' ').first));
    if (alias || record.kind == 'Buttons') {
      final key = (fields[alias ? 'Key' : 'Caption'] ?? '')
          .trim()
          .toLowerCase();
      if (const {'打工赚钱', '打工', '开始', 'dagong'}.contains(key) &&
          orders.any(
            (order) => order == 'work' || order.startsWith('work #'),
          )) {
        entries.add('lsu-work');
      }
      if (const {'打鸟', 'daniao', 'godaniao'}.contains(key) &&
          orders.any((order) => order == 'da' || order.startsWith('da #'))) {
        entries.add('lsu-bird');
      }
      if (const {'自练技能', '技能', 'myself.lian.start'}.contains(key) &&
          (orders.any((order) => order.startsWith('lian @')) ||
              RegExp(r'kaishi\s+"(?:自练技能|练技能)"').hasMatch(script))) {
        entries.add('lsu-lian');
      }
      if (key == (alias ? 'gofenyao' : '分药') &&
          orders.contains('ask ping about 工作')) {
        entries.add('lsu-fenyao');
      }
      if (key == (alias ? 'gocopy' : '抄书') &&
          orders.contains('ask zhu about 抄书')) {
        entries.add('lsu-copy');
      }
      if (key == (alias ? 'gosew' : '裁缝') &&
          orders.contains('ask zeng about 裁缝')) {
        entries.add('lsu-sew');
      }
    }
    if (record.kind != 'Triggers') continue;
    final style = (fields['Style'] ?? '').trim();
    final group = (record.package, style);
    final trigger = fields['Trigger'] ?? '';
    switch (style) {
      case '打工':
        if (RegExp('这是你的工钱|你辛苦的工作终于结束了|你的钱庄存款增加').hasMatch(trigger)) {
          receipts.add('lsu-work');
        }
      case '打鸟':
        if (trigger.contains('你打到')) receipts.add('lsu-bird');
        if (trigger.contains('你什么也没打到') && orders.contains('da')) {
          missedBird = true;
        }
      case '自练技能' || '练技能' || '自练':
        if (trigger.contains('试着练习') &&
            trigger.contains('似乎有些心得') &&
            orders.any((order) => order.startsWith('lian @'))) {
          receipts.add('lsu-lian');
        }
      case '分药':
        if (trigger.contains('终于完成了，累死人了') &&
            orders.contains('ask ping about 报酬')) {
          receipts.add('lsu-fenyao');
        }
        if (orders.contains('fenyao')) sortHerbs = true;
      case '抄书':
        if (trigger.contains('你向朱熹打听有关『抄书』') && orders.contains('copy')) {
          receipts.add('lsu-copy');
        }
      case '裁缝':
        if (trigger.contains('你向曾柔打听有关『裁缝』') && orders.contains('sew')) {
          receipts.add('lsu-sew');
        }
      case '跟师傅学习' || '学习师傅' || '学习' || 'xue':
        if ((trigger.contains('这项技能你恐怕必须找别人学了') ||
                trigger.contains('你听了') && trigger.contains('指导')) &&
            _study.hasMatch(script)) {
          study = true;
        }
      case '基础数据' || '状态|hp' || '状态' || 'nj':
        if (trigger.contains('〖气血〗') &&
            trigger.contains('【内力】') &&
            _health.hasMatch(script)) {
          health.add(group);
        }
        if (trigger.contains('〖精神〗') &&
            trigger.contains('【精力】') &&
            _spirit.hasMatch(script)) {
          spirit.add(group);
        }
      case '打坐吐纳' || 'dztn':
        if (script.trim().isEmpty) continue;
        if (trigger.contains('只觉内息运转顺畅')) meditation.add(group);
        if (trigger.contains('吐纳完毕')) breathing.add(group);
    }
  }
  if (!sortHerbs) receipts.remove('lsu-fenyao');
  if (!missedBird) receipts.remove('lsu-bird');
  return {
    ...entries.intersection(receipts),
    if (study) 'ydzs-study',
    if (meditation.any(breathing.contains) &&
        commands.containsAll({'dazuo', 'tuna'}))
      'ydzs-breathe',
    if (health.any(spirit.contains)) 'ydzs-status',
  };
}

List<AutomationRobot> lsuRouteJobs(List<LsuRecord> records) {
  final carts = lsuCartRoutes(records), deliveries = lsuDeliveryRoutes(records);
  final signals = <String>{};
  final commands = <String>{};
  for (final record in records) {
    if (!const {'Triggers', 'Aliases', 'Buttons'}.contains(record.kind)) {
      continue;
    }
    final script =
        (record.fields[record.kind == 'Aliases' ? 'Value' : 'CMD'] ?? '')
            .replaceAll(_comments, '');
    final trigger = record.fields['Trigger'] ?? '';
    if (record.fields['Style'] == '押镖') {
      if (trigger.contains('将镖车运送到')) signals.add('cart');
      if (trigger.contains('赶着镖车驶了过来')) signals.add('move');
      if (trigger.contains('在此次运镖中，你获得了')) signals.add('paid');
    }
    if (record.fields['Style'] == '运镖' && trigger.contains('你成功地将镖银送到了')) {
      signals.add('delivery');
    }
    for (final piece in script.split(_separators)) {
      final order = piece.trim().replaceAll(_spaces, ' ');
      if (order.startsWith('gan che to ') ||
          order.startsWith('#run gan che to ')) {
        signals.add('drive');
      }
      if (order == 'ask lin about 运镖' || order == 'ask du about 运镖') {
        commands.add(order);
      }
    }
  }
  final plans = <Map<String, Object>>[];
  for (final cart in [true, false]) {
    final paths = cart ? carts : deliveries;
    final ask = cart ? 'ask du about 运镖' : 'ask lin about 运镖';
    if (paths.isEmpty ||
        !commands.contains(ask) ||
        !signals.containsAll(
          cart ? {'cart', 'move', 'paid', 'drive'} : {'delivery'},
        )) {
      continue;
    }
    plans.add({
      'id': cart ? 'lsu-cart' : 'lsu-delivery',
      'name': cart ? '镖车押送' : '镖银派送',
      'description': cart
          ? '先到都大锦面前接单。按本包 ${paths.length} 条路线逐步赶车，收到经验、潜能奖励才完成。仅跑一趟，遇敌或路线不符即停。'
          : '先到林震南面前。按本包 ${paths.length} 条路线飞行、步行，确认收件人在场后交付镖银。仅跑一趟，未收录的目标会停止。',
      'start': 'accept',
      'stopOnCombat': true,
      'stop': r'^(?:你还没有|你上次的镖|你刚运镖失败|你还是先把眼前|这个方向过不去|你没有|你想要把镖银交给谁|什么[？?]|都大锦说道[：:].*没有镖车|林震南说道[：:].*(?:已经不能|还有任务|印堂发黑))',
      'steps': [
        {
          'id': 'accept',
          'label': '领取任务',
          'command': ask,
          'prompt': true,
          'timeoutMs': 15000,
          'delayMs': cart ? 1000 : 500,
          'expect': cart
              ? r'^都大锦对你吩咐道[：:].*将镖车运送到([^。]{1,24})。一路多加小心'
              : r'^林震南说道[：:](.{1,180}?)的手里',
        },
      ],
      'route': {
        'paths': paths,
        'suffix': !cart,
        if (cart) ...{
          'prefix': 'gan che to ',
          'arrival': r'^(?:小桂子.+?)?你赶着镖车驶了过来',
          'busy': r'^你现在正忙着哩',
        },
        'reward': cart ? r'^在此次运镖中，你获得了\S+点经验、\S+点潜能' : r'^你成功地将镖银送到了',
      },
    });
  }
  return decodeAutomationRobots(
    jsonEncode({'format': 'ng-robot', 'version': 1, 'robots': plans}),
    allowEmpty: true,
  );
}
