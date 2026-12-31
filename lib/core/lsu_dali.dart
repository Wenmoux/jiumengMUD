// [INPUT]: 原包大理入口、升职条件、收件路线及已保存的同包规则。
// [OUTPUT]: 识别、还原或生成大理任务。三个起点共用进度、回执和次数。
// [POS]: 从同组密函和静态别名提取单收件路线，再编译成会话脚本。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'automation_models.dart';
import 'lsu_archive.dart';
import 'protocol/ansi_room.dart' show ansiDirectionLabels;

const _group = '大理任务';
const _starts = {
  '种茶花': 'ask hua about chahua',
  '挖药': 'ask ba about wayao',
  '送信': 'ask fan about letter',
};
const _promotion = '你的官职太大啦，不要申请这么简单的任务';

bool _opensLetter(LsuRecord r) =>
    r.kind == 'Triggers' &&
    (r.fields['Trigger'] ?? '').contains('给了你一封密函') &&
    _tokens(r.fields['CMD'] ?? '').contains('look letter');

bool hasDaliFlow(Iterable<LsuRecord> records) {
  final buttons = <String>{}, transitions = <String>{};
  for (final record in records) {
    final fields = record.fields;
    final text = fields['CMD'] ?? '';
    if (record.kind == 'Buttons') {
      final name = fields['Caption']?.trim();
      final ask = _starts[name];
      if (name != null && ask != null && text.contains(ask)) buttons.add(name);
    } else if (record.kind == 'Triggers') {
      final reply = fields['Trigger'] ?? '';
      final step = fields['Style'];
      if (step == 'chahua' &&
          reply.contains('华赫艮说道：$_promotion') &&
          text.contains(_starts['挖药']!)) {
        transitions.add('挖药');
      }
      if (step == 'wayao' &&
          reply.contains('巴天石说道：$_promotion') &&
          text.contains(_starts['送信']!)) {
        transitions.add('送信');
      }
      if (_opensLetter(record)) {
        transitions.add('读信');
      }
    }
  }
  return buttons.length == _starts.length && transitions.length == 3;
}

// 旧存档的通用转换会丢失含 job 调度的投递分支。只对已核实的原包恢复路表。
const _knownScope = '2e162070615b53ca';
const _legacyLetters = {
  '长孙无忌': 'move;fei changan;n;n;e;e;song zhangsun wuji',
  '雷欧纳德': 'move;fei hsl;song lei ounade',
  '守城武将': 'move;fei changan;w;w;w;w;song wu jiang',
  '掌厨僧': 'move;fei putuo;n;e;song zhangchu seng',
  '西门吹雪': 'move;fei wanmei;e;e;e;e;e;e;e;song master ximen',
  '孙小二': 'fei wudidong;wu;sd;sw;wu;w;w;w;w;w;w;w;w;w;w;w;w;w;w;w;#wa 1000;song sun',
  '白眉上人': 'fei changan;s;w;song master baimei',
  '黄汤': 'fei tianzhu;#7 w;s;e;song huang tang',
  '汉克斯': 'fei hsl;song hankesi',
  '谢晓峰': 'fei shenjian;n;n;n;n;n;nu;song xiexiao feng',
  '马元帅': 'fei stone;eu;nu;n;song ma yuanshuai',
  '马夫': 'fei shenjian;s;w;song mafu',
  '李掌柜': 'fei dali;e;e;e;e;ne;ne;ne;ne;#5 s;e;song li',
  '香香': 'fei stone;eu;nu;n;n;song xiang xiang',
  '董朴升': 'fei changan;s;w;song dong pusheng',
  '张长生': 'fei changan;s;song gong gong',
  '剃度僧': 'fei putuo;n;song tidu seng',
  '张小二': 'fei wudidong;sd;sw;wu;w;w;s;song waiter',
  '刁钻古怪': 'fei baotou;se;ed;ed;nw;nw;nw;nu;nu;song diaozuan guguai',
  '太上老君': 'fei wuzhuang;nu;nu;n;nu;song taishang laojun',
  '轿夫': 'fei moon;e;song jiaofu',
  '铁拐李': 'fei wuzhuang;nu;nu;n;nu;song tieguai li',
  '郑寡妇': 'fei wudidong;wu;sd;sw;wu;w;w;w;w;w;w;w;w;w;w;w;w;w;n;#wa 1000;song zheng',
  '马官': 'fei kaifeng;w;s;song ma guan',
  '武林大豪杰': 'fei dali;e;e;e;e;ne;ne;ne;ne;s;w;n;song toughman 2',
  '古怪刁钻': 'fei baotou;nu;nu;nw;sd;sd;nw;nw;wu;wu;nw;song guguai diaozuan',
  '胡敬德': 'fei kaifeng;se;s;eu;s;se;song hu',
  '程咬金': 'fei changan;n;w;song cheng',
};

final _address = RegExp(
  r'^\^?(?:请送(?:\(song\)|（song）)\s*)?([\u3400-\u9fff]{1,24})亲启[。！]?\$?$',
);
final _jump = RegExp(r'^(?:fei|fly) [a-z][a-z0-9_-]{0,31}$');
final _delivery = RegExp(
  r'^song [a-z][a-z0-9_-]{0,31}(?: [a-z][a-z0-9_-]{0,31}){0,3}(?: [1-9][0-9]?)?$',
);
final _shortcut = RegExp(r'^[a-z\u3400-\u9fff][\w.\u3400-\u9fff-]{0,59}$');
final _delay = RegExp(r'^#wa(?:it)? ([0-9]{1,4}|10000)$');
final _direction = RegExp(r'^(?:#([1-9]|[1-4][0-9]|50) )?([a-z]+)$');
final _shortDirection = RegExp(r'^(?:[ns](?:[ewud])?|[ew][ud]?|[ud])$');

List<String> _tokens(String source) => source
    .split(RegExp(r'[;\r\n]+'))
    .map((s) => s.trim().replaceAll(RegExp(r'[ \t]+'), ' ').toLowerCase())
    .where((s) => s.isNotEmpty)
    .toList();

// 只展开同一模块的无参、无冷却、唯一静态别名。调度和计时不属于移动路线。
String? _letterRoute(String source, Map<String, String> aliases) {
  final orders = <String>[];
  final stack = <String>{};
  var budget = 96;
  bool expand(String body) {
    if (body.isEmpty || body.length > 2048 || stack.length > 8) return false;
    final tokens = _tokens(body);
    if (tokens.isEmpty) return false;
    for (final action in tokens) {
      if (--budget < 0) return false;
      final key = action.replaceFirst(RegExp(r'^#run '), '');
      final value = aliases[key];
      if (value != null && key != 'job') {
        if (!stack.add(key) || !expand(value)) return false;
        stack.remove(key);
      } else {
        orders.add(action);
      }
    }
    return true;
  }

  if (!expand(source) || orders.isEmpty || orders.length > 48) return null;
  if (orders.last == 'job') orders.removeLast();
  if (orders.isNotEmpty && _delay.hasMatch(orders.last)) orders.removeLast();
  if (orders.length < 2 || !_delivery.hasMatch(orders.last)) return null;
  final handoff = orders.removeLast();
  if (orders.first == '#ts 20') orders.removeAt(0);
  final route = <String>[];
  if (orders.firstOrNull == 'move') route.add(orders.removeAt(0));
  final jumped = orders.isNotEmpty && _jump.hasMatch(orders.first);
  if (jumped) route.add(orders.removeAt(0));
  var distance = 0, delay = 0;
  for (final step in orders) {
    final wait = _delay.firstMatch(step);
    if (wait != null) {
      delay += int.parse(wait[1]!);
      if (delay > 15000) return null;
      route.add('#wa ${wait[1]}');
      continue;
    }
    final move = _direction.firstMatch(step);
    if (move == null) return null;
    final direction = move[2]!;
    if (!_shortDirection.hasMatch(direction) &&
        !ansiDirectionLabels.containsKey(direction)) {
      return null;
    }
    distance += int.parse(move[1] ?? '1');
    if (distance > 64) return null;
    route.add(step);
  }
  return !jumped && distance == 0 ? null : [...route, handoff].join(';');
}

Map<String, String> _readLetters(Iterable<LsuRecord> records) {
  final group = records
      .where(_opensLetter)
      .map((r) => (r.package, r.fields['Style']))
      .toSet()
      .singleOrNull;
  if (group == null) return const {};
  final aliases = <String, String>{};
  for (final r in records) {
    if (r.kind != 'Aliases' || r.package != group.$1) continue;
    final key = (r.fields['Key'] ?? '').trim().toLowerCase();
    if (!_shortcut.hasMatch(key)) continue;
    aliases[key] = aliases.containsKey(key) || (r.fields['CD'] ?? '0') != '0'
        ? ''
        : r.fields['Value'] ?? '';
  }
  final result = <String, String>{}, seen = <String>{};
  for (final r in records) {
    if (r.kind != 'Triggers' || (r.package, r.fields['Style']) != group) {
      continue;
    }
    final reply = (r.fields['Trigger'] ?? '').trim();
    final target = _address.firstMatch(reply)?[1];
    if (target == null) continue;
    if (!seen.add(target)) {
      result.remove(target);
      continue;
    }
    if (seen.length > 128) throw const FormatException('送信收件人超过 128 项');
    final route = _letterRoute(r.fields['CMD'] ?? '', aliases);
    if (route != null) result[target] = route;
  }
  return result;
}

List<AutomationTrigger> daliFlowRules(
  Iterable<LsuRecord> records,
  String scope,
) {
  if (!hasDaliFlow(records)) return const [];
  return _flow(scope, _readLetters(records));
}

List<AutomationTrigger> restoreDaliFlow(List<AutomationTrigger> rules) {
  if (rules.isEmpty) return const [];
  final scope = rules.first.scriptScope;
  if (scope.isEmpty || rules.any((r) => r.scriptScope != scope)) {
    return const [];
  }
  final saved = rules
      .where((r) => r.group == _group && r.id.startsWith('dali-$scope-'))
      .toList();
  if (saved.isNotEmpty) return saved;
  for (final button in _starts.entries) {
    if (!rules.any(
      (r) =>
          r.manual &&
          r.name == button.key &&
          r.orderPreview.contains(button.value),
    )) {
      return const [];
    }
  }
  for (final (group, npc, next) in [
    ('chahua', '华赫艮', '挖药'),
    ('wayao', '巴天石', '送信'),
  ]) {
    if (!rules.any(
      (r) =>
          r.group == group &&
          r.pattern.contains('$npc说道：$_promotion') &&
          r.orderPreview.contains(_starts[next]),
    )) {
      return const [];
    }
  }
  return _flow(
    scope,
    scope == _knownScope ? _legacyLetters : const {},
    restoring: true,
  );
}

String _finish(String reason) =>
    '#var dali.phase 结束;#var dali.status $reason;#var dali.done 1;#sh @dali.status;#stop';
String _stage(String phase, String status) =>
    '#var dali.phase $phase;#var dali.status $status;#var dali.deadline %eval(%tick()+45000);#sh @dali.status';
const _live = '#if %null(@dali.done) | @dali.done<>0 {#stop}';

// 移动期间暂时关闭上一阶段。最终命令发出前再打开对应的回执入口。
String _travel(String phase, String status, String path) {
  final steps = path.split(';');
  final last = steps.removeLast();
  return [
    _stage('行进', status),
    for (final step in steps) ...[step, _live],
    '#var dali.phase $phase',
    last,
  ].join(';');
}

List<AutomationTrigger> _flow(
  String scope,
  Map<String, String> letters, {
  bool restoring = false,
}) {
  final rules = <AutomationTrigger>[];
  void add(
    String name,
    String pattern,
    String script, {
    bool manual = false,
    bool regex = false,
    int interval = 0,
  }) {
    rules.add(
      AutomationTrigger(
        id: 'dali-$scope-${rules.length}',
        name: name,
        group: _group,
        scriptTitle: _group,
        scriptScope: scope,
        scriptModule: 'main',
        script: script,
        pattern: pattern,
        cooldownMs: 0,
        enabled: false,
        match: regex ? AutomationMatch.regex : AutomationMatch.exact,
        manual: manual,
        intervalMs: interval,
      ),
    );
  }

  void on(
    String phase,
    String name,
    String pattern,
    String body, {
    bool regex = false,
  }) {
    add(
      name,
      pattern,
      '$_live;#if @dali.phase<>"$phase" {#stop};$body',
      regex: regex,
    );
  }

  final missing = letters.isEmpty;
  final startHerb = _travel(
    '接药',
    '向巴天石领取药锄',
    'fly dali;n;e;ask ba about wayao',
  );
  final startMail = missing
      ? _finish(restoring ? '送信路线缺失，请重新导入原脚本包' : '未识别可用的送信路线，请核对脚本包')
      : _travel('接信', '向范骅领取密函', 'fly dali;n;n;e;ask fan about letter');
  final startTea = _travel(
    '接花',
    '购买喷壶，向华赫艮领取花盆',
    'fei dali;e;e;s;buy huapot from zahuoboss;#wa 1000;n;fly dali;n;w;ask hua about chahua',
  );
  for (final (name, entry) in [
    ('种茶花', startTea),
    ('挖药', startHerb),
    (
      '送信',
      missing
          ? startMail
          : _travel(
              '接信',
              '向范骅领取密函',
              'move;fly dali;n;n;e;ask fan about letter',
            ),
    ),
  ]) {
    add(name, '', '''
#if %null(@dali.done)=0 & @dali.done=0 {#stop}
#var dali.count 0
#if %null(@rounds) | %match(@rounds,"%d")=0 | %len(@rounds)>3 | @rounds<1 | @rounds>100 {${_finish('完成次数须为 1 至 100')}}
#var dali.done 0
#var dali.herbs 0
#var dali.target 未指定
#var dali.steps 0
#var dali.deadline %eval(%tick()+45000)
$entry
''', manual: true);
  }
  final reward =
      '#add dali.count 1;#if @dali.count>=@rounds {${_finish('已完成 @dali.count 次')}};#sh 已完成 @dali.count / @rounds 次';
  on('接花', '转入挖药', '^华赫艮说道：$_promotion', startHerb, regex: true);
  on(
    '接花',
    '挖苗栽种',
    '^华赫艮说道：既然你对养茶花感兴趣，我就把这项重要的工作交付给你了',
    _travel('栽花', '挖取五棵幼苗并栽种', '#wa 500;e;s;s;s;w;#5 dig tree;zhai'),
    regex: true,
  );
  on(
    '栽花',
    '取水浇花',
    '你小心翼翼的把花苗栽在花盆中。',
    _travel('浇花', '取水浇灌茶花', 'w;fill pot;jiao'),
  );
  on(
    '浇花',
    '继续浇花',
    '花苗好象长高了一些！！||花苗好象没什么变化。||喷壶是空的。',
    '#add dali.steps 1;#if @dali.steps>60 {${_finish('浇花超过 60 次，请查看花苗')}};${_travel('浇花', '继续浇灌茶花', '#wa 1000;fill pot;jiao')}',
  );
  on(
    '浇花',
    '交付茶花',
    '经过你的精心栽培，茶花成活了！！！',
    _travel('交花', '将茶花交给华赫艮', '#wa 1000;e;e;n;n;n;w;give tea flower to hua'),
  );
  on(
    '交花',
    '茶花奖励',
    '华赫艮说道：你为国家做出了贡献，给你应该得到奖励！',
    '$reward;#var dali.steps 0;${_travel('接花', '再次领取花盆', '#wa 500;ask hua about chahua')}',
  );
  on('交花', '茶花退回', '华赫艮说道：大理皇宫会需要这种烂茶花吗？', _finish('茶花被退回，请自行处理后重新启程'));

  on('接药', '转入送信', '^巴天石说道：$_promotion', startMail, regex: true);
  on(
    '接药',
    '开始挖药',
    '^巴天石说道：既然你对挖药感兴趣，我就把这项重要的工作交付给你了',
    _travel('采药', '已领取药锄，开始挖药', 'fly dali;wa yaocai'),
    regex: true,
  );
  on('采药', '寻找药材', r'^你或许可以去(east|west|north|south)的方向碰碰运气！$', '''
#add dali.steps 1
#if @dali.steps>200 {${_finish('挖药超过 200 步，请查看当前位置')}}
#var dali.phase 探路
#wa 3000
#if @dali.phase<>"探路" {#stop}
#casedo %1 {"east":east} {"west":w} {"north":n} {"south":s}
$_live
${_stage('采药', '向提示方向继续挖药')}
wa yaocai
''', regex: true);
  add(
    '辨认药材',
    '你的药锄象是碰到了些什么，这东西看上去象是药材，你毫不犹豫地把它揣在怀里！',
    '$_live;#if @dali.phase<>"采药" & @dali.phase<>"探路" {#stop};${_stage('辨药', '辨认新挖到的药材')};l yao cai',
  );
  on('辨药', '药材交付', r'^(千年人参|成型淮山|何首乌精|珍贵北芪)(?:\s*[（(].*)?$', '''
#add dali.herbs 1
#if %1="珍贵北芪" | @dali.herbs>=5 | @dali.herbs>=%eval(@rounds-@dali.count) {${_travel('交药', '向巴天石交付药材', 'move;fei dali;n;e;give yao cai to ba')}} {${_stage('采药', '已采药 @dali.herbs 份，继续挖药')};wa yaocai}
''', regex: true);
  on(
    '辨药',
    '药材留存',
    r'^(?:一般杂草|一般树根|一般药材)(?:\s*[（(].*)?$',
    '${_stage('采药', '保留普通药材，继续挖药')};wa yaocai',
    regex: true,
  );
  on('交药', '挖药奖励', '巴天石说道：你为国家做出了贡献，给你应该得到奖励！', '''
$reward
#add dali.herbs -1
#var dali.steps 0
#if @dali.herbs>0 {${_travel('交药', '继续交付药材', '#wa 500;give yao cai to ba')}} {${_travel('采药', '继续挖药', 'fei dali;#4 e;se;wa yaocai')}}
''');

  on(
    '接信',
    '查看密函',
    '一个神秘蒙面人给了你一封密函。',
    _travel('读信', '读取密函收件人', '#wa 4000;look letter'),
  );
  on(
    '接信',
    '继续旧信',
    '范骅说道：你的上一封信还没送到，怎么还来问我要？！',
    _travel('读信', '继续上次未送的密函', 'er;#wa 6000;look letter'),
  );
  on(
    '接信',
    '功德圆满',
    r'^范骅说道：你(?:作为非?大理弟子)?在大理的修练已经功德圆满了。$',
    _finish('大理任务已功德圆满'),
    regex: true,
  );
  for (final route in letters.entries) {
    final name = route.key;
    on(
      '读信',
      '送往$name',
      '$name亲启||请送(song)$name亲启||请送(song) $name亲启||请送（song）$name亲启||$name亲启。',
      '#var dali.target $name;${_travel('投递', '送交密函：$name', route.value)}',
    );
  }
  on(
    '读信',
    '未知收件人',
    r'^.*亲启[。！]?$',
    _finish('没有唯一投递路线，请手动送信：%line()'),
    regex: true,
  );
  on(
    '投递',
    '收取回函',
    r'^(.{1,60}?)说(?:道)?[：:]\s*[「“"]?感谢这位远道把密函送来，这是给你的回函[,，]切记要保管好[!！]+[」”"]?$',
    '#if %right(%trim(%1),%len(@dali.target))<>@dali.target {${_finish('回函人与收件人不符，请核对密函')}};'
        '${_travel('回函', '已收到回函，返回范骅处', 'move;#wa 5000;fei dali;n;n;w;give fan huihan')}',
    regex: true,
  );
  on(
    '回函',
    '送信奖励',
    r'^.{0,32}范骅说(?:道)?[：:]\s*[「“"]?好[!！]\s*为国家做出了贡献，应该得到奖励！[」”"]?$',
    '$reward;${_travel('接信', '继续向范骅领取密函', '#wa 500;ask fan about letter')}',
    regex: true,
  );
  add(
    '任务受阻',
    r'^(?:这里没有这个人|你要向谁|你身上没有花盆|你已经没有力气再挖|都被人挖光了|你已经没力气挖了|你现在头脑不太清醒|你想飞起来，可是体力|这个方向没有出路|你没有足够的|你现在正忙|什么[?？]|.*发现密函已经不见了|.*说道[：:]这不是我想要的|巴天石说道[:：]这药材不是你挖出来的)',
    '$_live;${_finish('任务已停止：%line()')}',
    regex: true,
  );
  add(
    '回执计时',
    '',
    '$_live;#if %tick()>@dali.deadline {${_finish('等待回执超时：@dali.phase')}}',
    interval: 5000,
  );
  return List.unmodifiable(rules);
}
