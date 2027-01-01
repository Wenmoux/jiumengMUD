// [INPUT]: 人物查询、目标 ID、武学命令、分栏和定宽技能表。
// [OUTPUT]: 人物动作、背包选物与数量校验、完整师傅 ID 绑定的技能动作。
// [POS]: ANSI 人物事实适配器；基础操作由共享目录绑定请求身份。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import '../ansi_adapter_rules.dart';

class AnsiGive extends CatalogOperation {
  AnsiGive(this.recipient, {String query = 'inventory'})
    : super(
        label: '给予',
        commandTemplate: 'give {数量} {物品} to $recipient',
        parameters: [
          CatalogParameter(
            name: '物品',
            source: CatalogSource.server,
            catalogKey: 'inventory',
            query: query,
            kind: CatalogValue.identifier,
          ),
          CatalogParameter(
            name: '数量',
            kind: CatalogValue.integer,
            optional: true,
          ),
        ],
      ) {
    if (!AnsiActor.validTarget(recipient)) {
      throw const FormatException('人物代号无效');
    }
  }

  final String recipient;

  static bool selectable(CatalogEntry entry) {
    final id = entry.id;
    return id != null &&
        entry.count != 0 &&
        AnsiActor.validTarget(id) &&
        id.toLowerCase() != 'all' &&
        !id.toLowerCase().contains(' to ');
  }

  @override
  String resolve(
    Map<String, String> input, {
    Map<String, String> player = const {},
    Map<String, String> scene = const {},
    List<CatalogEntry> Function(String)? directory,
  }) {
    final items = directory?.call('inventory') ?? const <CatalogEntry>[];
    final item = items
        .where((e) => e.id == input['物品'] && selectable(e))
        .singleOrNull;
    if (item == null) throw const FormatException('请从当前背包选择物品');
    final available = item.count ?? 1;
    final amount = input['数量'] ?? '1';
    final count = int.tryParse(amount);
    if (count == null ||
        count < 1 ||
        count > available ||
        !RegExp(r'^[1-9]\d{0,8}$').hasMatch(amount)) {
      throw FormatException('给予数量须为 1 至 $available 的整数');
    }
    // 省略数量会送出整叠；单件物品则不接受拆分语法。
    return super
        .resolve({
          ...input,
          '数量': available > 1 ? amount : '',
        }, directory: (_) => items)
        .replaceFirst('give  ', 'give ');
  }
}

class AnsiActor {
  static final _sgr = RegExp(r'\x1b\[[0-9;]*m');
  static final _target = RegExp(
    r'^[A-Za-z][A-Za-z0-9_-]{0,63}(?: [A-Za-z0-9_-]{1,64}){0,7}$',
  );
  static final _skill = RegExp(
    r'^[□▪■☆*+\s]*([^()（）]{1,100}?)\s*[(（]([A-Za-z][A-Za-z0-9_-]{0,63})[)）]\s*([-－┃│║|>＞])\s*(.*)$',
  );
  static final _levelPair = RegExp(
    r'(?:^|\s)(\d{1,9})\s*/\s*\d{1,9}(?=$|\s*\[)',
  );

  static bool validTarget(String target) =>
      target.length <= 120 && _target.hasMatch(target);
  static bool validSkill(String skill) =>
      RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$').hasMatch(skill);

  static String? targetOf(String? order, Set<String> verbs) {
    if (order == null) return null;
    final space = order.indexOf(' ');
    if (space < 0 || !verbs.contains(order.substring(0, space).toLowerCase())) {
      return null;
    }
    final target = order.substring(space + 1).trim();
    return validTarget(target) ? target : null;
  }

  static String skillTeacher(String? order, String source, String verb) {
    final target = targetOf(order, {verb});
    if (target == null) return '';
    // 查看同名人物的序号属于对象定位，不能被表头中的裸 ID 覆盖。
    if (RegExp(r' [0-9]+$').hasMatch(target)) return target;
    final match = RegExp(
      r'\bI[ \t]*D[ \t]*[：:][ \t]*[\[【]([^\]】\r\n]+)[\]】]',
      caseSensitive: false,
    ).firstMatch(source.replaceAll(_sgr, ''));
    final id = match?[1]?.trim().replaceAll(RegExp(r'[ \t]+'), ' ');
    return id != null && validTarget(id) ? id.toLowerCase() : target;
  }

  static bool living(String source) {
    final plain = source.replaceAll(_sgr, '');
    return RegExp(
      r'(?:他|她|你)(?:看起来|看上去|的武功|的体质|的内力|今年|大约|约有|[一二三四五六七八九十百0-9]+[多余]?岁)'
      r'|[气氣]血\s*[〗】\]:：]*\s*\d+\s*/\s*\d+',
    ).hasMatch(plain);
  }

  static GameAction giveAction(String target, {String query = 'inventory'}) =>
      GameAction(
        key: 'give',
        label: '给予',
        command: '',
        operation: AnsiGive(target, query: query),
      );

  static List<GameAction> actions(String target, {bool vendor = false}) {
    if (!validTarget(target)) {
      throw const FormatException('人物操作须绑定有效的服务端对象代号');
    }
    GameAction action(
      String key,
      String label,
      String command, {
      bool confirm = false,
    }) => GameAction(
      key: key,
      label: label,
      command: confirm ? '' : command,
      operation: CatalogOperation(
        label: label,
        commandTemplate: command,
        confirm: confirm,
        confirmationPrompt: switch (key) {
          'kill' => '确认击杀 $target？',
          'fight' => '确认与 $target 切磋？',
          'apprentice' => '确认向 $target 拜师？',
          _ => null,
        },
        opensCatalog: key != 'apprentice',
      ),
    );
    return [
      action('look', '查看描述', 'look $target'),
      action('hp', '人物状态', 'hp $target'),
      action('score', '综合属性', 'score $target'),
      action('kill', '击杀', 'kill $target', confirm: true),
      action('fight', '切磋', 'fight $target', confirm: true),
      giveAction(target),
      action('skills', '查看技能', 'skills $target'),
      if (vendor) action('shopping', '购物', 'list $target'),
      action('apprentice', '拜师', 'apprentice $target', confirm: true),
    ];
  }

  static String actionKey(GameAction action) {
    final command = action.operation?.commandTemplate ?? action.command;
    final verb = command.trim().split(RegExp(r'\s+')).first.toLowerCase();
    return verb == 'list' ? 'shopping' : verb;
  }

  static ({String id, String name, String details})? skill(String raw) {
    final plain = raw
        .replaceAll(_sgr, '')
        .replaceAll(RegExp(r'^[┃║│|\s]+|[┃║│|\s]+$'), '');
    final match = _skill.firstMatch(plain);
    if (match == null) return null;
    final details = match[4]!
        .replaceAll(RegExp(r'\s*[┃│║|]+\s*'), ' · ')
        .replaceAll(RegExp(r'(?:\s*·)+\s*$'), '')
        .trim();
    if ((match[3] == '>' || match[3] == '＞') && !_levelPair.hasMatch(details)) {
      return null;
    }
    return (id: match[2]!, name: match[1]!.trim(), details: details);
  }

  static Iterable<String> skillLines(String source) sync* {
    final rows = source.split('\n');
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i];
      if (skill(row) != null && i + 1 < rows.length) {
        final next = rows[i + 1]
            .replaceAll(_sgr, '')
            .replaceAll(RegExp(r'^[┃║│|\s]+|[┃║│|\s]+$'), '');
        if (RegExp(r'^\d+\s*-\s*\[\s*\d+%\]\s*$').hasMatch(next)) {
          row = '$row $next';
          i++;
        }
      }
      yield row;
    }
  }

  static String skillCopy(String raw) {
    final plain = raw.replaceAll(_sgr, '').trim();
    final section = RegExp(r'^\+\s*-{2,}\s*([「『【\[].{1,64}?[」』】\]])\s*-+\s*\+$')
        .firstMatch(plain);
    if (section != null) return section[1]!;
    if (RegExp(r'^\+\s*-{2,}\s*\+$').hasMatch(plain)) return '';
    if (RegExp(r'^[+┌┐└┘┏┓┗┛╔╗╚╝├┤┼┣┫╠╣╬][─━═=\-]{2}').hasMatch(plain)) {
      return '';
    }
    return plain
        .replaceAll(RegExp(r'^[┃║│|\s]+|[┃║│|\s]+$'), '')
        .replaceAll(RegExp(r'\s*[┃║│|]+\s*'), ' · ');
  }

  static GameAction skillAction(
    ({String id, String name, String details}) row,
    String teacher,
    AnsiSkillCommands orders,
  ) {
    final shown = presentation(row.name, row.details);
    final entry = CatalogEntry(
      name: row.name,
      id: row.id,
      level: int.tryParse(shown.level),
      type: teacher.isEmpty ? '本人武学' : '师傅武学',
      status: shown.subtitle,
      detail: '${row.details}${teacher.isEmpty ? '' : '\n师傅：$teacher'}',
      operations: [
        if (teacher.isEmpty)
          CatalogOperation(
            label: '练习${row.name}',
            commandTemplate: '${orders.practice} ${row.id}',
          ),
        if (teacher.isEmpty) learning(row.id, row.name, '', 'research'),
        if (teacher.isEmpty)
          row.name.startsWith('基本')
              ? CatalogOperation(
                  label: '只用${row.name}',
                  commandTemplate: '${orders.activate} ${row.id} none',
                )
              : CatalogOperation(
                  label: '激发${row.name}',
                  commandTemplate: '${orders.activate} {门类} ${row.id}',
                  parameters: [
                    CatalogParameter(
                      name: '门类',
                      source: CatalogSource.server,
                      kind: CatalogValue.identifier,
                      catalogKey: '_skill_types:${row.id}',
                      query: orders.choices,
                    ),
                  ],
                ),
        CatalogOperation(
          label: teacher.isEmpty ? '查看${row.name}' : '查看说明',
          commandTemplate: '${orders.inspect} ${row.id}',
        ),
        if (teacher.isNotEmpty) learning(row.id, row.name, teacher, 'learn'),
        if (teacher.isEmpty)
          CatalogOperation(
            label: '放弃${row.name}',
            commandTemplate: '${orders.abandon} ${row.id}',
            confirm: true,
            confirmationPrompt: '放弃${row.name}会丢失这门武学，确认继续？',
          ),
      ],
    );
    return GameAction(
      key: row.id,
      label: shown.label,
      subtitle: shown.subtitle,
      command: '',
      entry: entry,
    );
  }

  static CatalogOperation learning(
    String skill,
    String name,
    String teacher,
    String verb,
  ) {
    if (!validSkill(skill) ||
        !const {'learn', 'learnnew', 'research'}.contains(verb) ||
        (verb == 'research' ? teacher.isNotEmpty : !validTarget(teacher))) {
      throw const FormatException('学习操作须绑定有效技能、师傅及学习方式');
    }
    final research = verb == 'research', native = verb == 'learnnew';
    final shown = RegExp.escape(name);
    return CatalogOperation(
      label: research ? '研究$name' : '请教技能',
      continuationLabel: research ? '继续研究' : '继续请教',
      commandTemplate:
          '$verb $skill${research ? '' : ' from $teacher'}${native ? ' for {次数}' : ''}',
      parameters: [
        CatalogParameter(
          name: '次数',
          kind: CatalogValue.integer,
          maximum: 80,
          choices: [
            for (final n in [1, 10, 50, 80])
              CatalogEntry(name: '$n 次', id: '$n'),
          ],
        ),
      ],
      repetition: native
          ? null
          : (
              parameter: '次数',
              success: research
                  ? '^你的$shown熟练度增加了[零〇一二两三四五六七八九十百千万亿0-9]+点[！!。.]'
                  : '^你听了.+的指导，似乎有些心得[。！!]'
                        '|^恭喜，你的$shown达到第[0-9零〇一二两三四五六七八九十百千万亿]+级[。！!]',
            ),
    );
  }

  static ({String label, String subtitle, String level}) presentation(
    String name,
    String details,
  ) {
    final percent = RegExp(r'\[\s*(\d{1,3})\s*%\]').firstMatch(details)?[1];
    final cells = details.split(RegExp(r'\s*·\s*'));
    final level =
        cells.where((s) => RegExp(r'^\d+$').hasMatch(s)).firstOrNull ??
        _levelPair.firstMatch(details)?[1] ??
        '';
    final rating = cells
        .map((cell) => cell.replaceFirst(_levelPair, '').trim())
        .where((s) => RegExp(r'[\u3400-\u9fff]').hasMatch(s))
        .firstOrNull;
    return (
      label:
          '$name${level.isEmpty
              ? ''
              : percent == null
              ? '[$level级]'
              : '[$level/$percent%]'}',
      subtitle: rating == null ? details : '评价：[$rating]',
      level: level,
    );
  }
}
