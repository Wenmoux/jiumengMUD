// [INPUT]: ANSI 有序原文、本人角色名和三个隐藏选项。
// [OUTPUT]: 显示与查询共用的消息分段，尾行预览不推进状态。
// [POS]: 不删除原文；本人、场景、提示符及未知句式终止连续段。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'protocol/ansi_rendition.dart';

class AnsiFilterOptions {
  const AnsiFilterOptions({
    this.rewards = false,
    this.questions = false,
    this.battle = false,
    this.selfNames = '',
  });
  final bool rewards, questions, battle;
  final String selfNames;
  bool get hidesMessages => rewards || questions || battle;
  AnsiFilterOptions copyWith({
    bool? rewards,
    bool? questions,
    bool? battle,
    String? selfNames,
  }) => AnsiFilterOptions(
    rewards: rewards ?? this.rewards,
    questions: questions ?? this.questions,
    battle: battle ?? this.battle,
    selfNames: selfNames ?? this.selfNames,
  );
  Map<String, dynamic> toJson() => {
    'rewards': rewards,
    'questions': questions,
    'battle': battle,
    'selfNames': selfNames,
  };
  static AnsiFilterOptions fromJson(dynamic value) => value is Map
      ? AnsiFilterOptions(
          rewards: value['rewards'] == true,
          questions: value['questions'] == true,
          battle: value['battle'] == true,
          selfNames: value['selfNames'] is String
              ? value['selfNames'] as String
              : '',
        )
      : const AnsiFilterOptions();
}

final _tag = RegExp(r'^(?:\[[^\]]+\]|【[^】]+】|〖[^〗]+〗|『[^』]+』)\s*');
final _npcDialogue = RegExp(r'^(.{1,40}?)对(.{1,40}?)说道[：:]');
final _question = RegExp(r'^(.{1,40}?)(?:向|对)(.{1,40}?)(?:打听|询问|请教)');
final _reward = RegExp(r'^(.{1,40}?)(?:拿出|存进|存入|获得|领取|得到了|得到|取出|领到|获得了)');
final _battle = RegExp(
  r'^(.{1,40}?)(?:对.{1,40}?发动|发动|施展|使出|挥|一刀|一剑|一掌|一拳|出招|击中|命中|受伤|被击中|被打中|躲开|躲闪|运起|深深吸了|惨叫|死了|倒在|倒下|战胜|击败|杀死|杀了|扑向)',
);
final _rewards = RegExp(r'奖励|奖赏|获得|领取|存进|存入|点潜能|点道行|点武学|点经验|两黄金|点声望');
final _taskBroadcast = RegExp(
  r'^.{1,40}?(?:完成|通过|结束).{0,80}(?:NEWTASK|系列任务|自动任务|副本)',
  caseSensitive: false,
);
final _rewardContinuation = RegExp(
  r'^(?:经验|潜能|道行|武学|官职|黄金|银两|声望|修为|功德)\s*[:：]|'
  r'^[〇零一二三四五六七八九十百千万亿两\d，,]+(?:次|个)[,，].{0,60}(?:学习|绝技|又近)|'
  r'^(?:望以国为重|四海尊崇|功德无量|本次奖励|任务奖励|奖励如下)',
);
final _sceneOrPrompt = RegExp(
  r'^>\s*$|^这里|^房间|^出口|^任务说明|^物品说明|^技能说明|^任务等待时间|^惩罚任务等待时间|'
  r'^(?:\[[^\]]+\]|〖[^〗]+〗|【[^】]+】)\s*(?:-\s*/\S+)?$',
);

enum _MessageKind { boundary, notification, other }

List<Pattern> _identityPatterns(String names, String account) => [
  for (final name in {...names.split(RegExp(r'[,，、\s]+')), account})
    if (name.isNotEmpty)
      RegExp(r'[A-Za-z0-9_]').hasMatch(name)
          ? RegExp(
              r'(?<![A-Za-z0-9_])' + RegExp.escape(name) + r'(?![A-Za-z0-9_])',
              caseSensitive: false,
            )
          : name,
];

List<T> ansiVisibleMessages<T>(
  Iterable<T> messages,
  String Function(T) text,
  AnsiFilterOptions options, {
  String account = '',
  Iterable<String> selfNames = const [],
}) {
  if (!options.hidesMessages) {
    return messages.toList();
  }
  options = options.copyWith(
    selfNames: [options.selfNames, ...selfNames].join(','),
  );
  final filter = AnsiMessageFilter(options, account: account);
  return [
    for (final message in messages)
      if (filter.accepts(text(message))) message,
  ];
}

class AnsiMessageFilter {
  AnsiMessageFilter(this.options, {this.account = ''})
    : _identities = _identityPatterns(options.selfNames, account);
  final List<Pattern> _identities;
  final AnsiFilterOptions options;
  final String account;
  int _remaining = 0;

  void clear() => _remaining = 0;

  bool accepts(String text, {bool commit = true}) {
    if (!options.hidesMessages) return true;
    var remaining = _remaining;
    var hidden = false;
    // 一个事件可以含多行。整条事件只在全部非空行被确认隐藏时移除。
    final lines = text.split('\n');
    var keep = false;
    for (final raw in lines) {
      final plain = AnsiRendition.text(raw).trim();
      final body = plain.replaceFirst(_tag, '');
      final kind = _classify(plain, body, options, _identities);
      if (kind == _MessageKind.boundary) {
        remaining = 0;
        keep = true;
      } else if (kind == _MessageKind.notification) {
        remaining = 12;
        hidden = true;
      } else if (remaining > 0 && plain.isEmpty) {
        remaining--;
        hidden = true;
      } else if (remaining > 0 &&
          options.rewards &&
          _rewardContinuation.hasMatch(body)) {
        remaining--;
        hidden = true;
      } else {
        remaining = 0;
        keep = true;
      }
    }
    if (commit) _remaining = remaining;
    return keep || !hidden;
  }
}

bool ansiShouldHide(
  String raw,
  AnsiFilterOptions options, {
  String account = '',
}) {
  if (!options.rewards && !options.questions && !options.battle) return false;
  final plain = AnsiRendition.text(raw).trim();
  return _classify(
        plain,
        plain.replaceFirst(_tag, ''),
        options,
        _identityPatterns(options.selfNames, account),
      ) ==
      _MessageKind.notification;
}

_MessageKind _classify(
  String plain,
  String body,
  AnsiFilterOptions options,
  List<Pattern> identities,
) {
  if (plain.isEmpty) return _MessageKind.other;
  if (_sceneOrPrompt.hasMatch(plain)) return _MessageKind.boundary;
  final dialogue = _npcDialogue.firstMatch(body);
  final speaker = dialogue == null ? body : body.substring(0, dialogue.end);
  if (RegExp(r'你|您|自己|^我').hasMatch(speaker) || identities.any(body.contains))
    return _MessageKind.boundary;
  if (options.rewards && _taskBroadcast.hasMatch(body))
    return _MessageKind.notification;
  if (options.battle && RegExp(r'^(?:【恢复精灵】|\[恢复精灵\])').hasMatch(plain)) {
    return _MessageKind.notification;
  }
  if (dialogue != null && options.rewards && _rewards.hasMatch(body)) {
    return _MessageKind.notification;
  }
  if (dialogue != null &&
      options.rewards &&
      RegExp(r'特赐|加封|封为|官职|军功|功勋').hasMatch(body)) {
    return _MessageKind.notification;
  }
  if (options.questions && _question.hasMatch(body))
    return _MessageKind.notification;
  if (options.questions &&
      dialogue != null &&
      RegExp(r'打听|询问|请教|问道|总共|任务怪|件功').hasMatch(body)) {
    return _MessageKind.notification;
  }
  if (options.rewards && _reward.hasMatch(body) && _rewards.hasMatch(body)) {
    return _MessageKind.notification;
  }
  // 频道广播需同时有姓名或冒号与明确奖励信息，普通属性说明不算广播。
  if (options.rewards &&
      _tag.hasMatch(plain) &&
      body.contains(RegExp('[：:]')) &&
      _rewards.hasMatch(body)) {
    return _MessageKind.notification;
  }
  if (options.battle && _battle.hasMatch(body))
    return _MessageKind.notification;
  if (options.battle &&
      _tag.hasMatch(plain) &&
      body.contains(RegExp('[：:]')) &&
      RegExp(r'击败|击杀|打败|杀死|战胜|战斗|击中|暴击|点气血|点血气|(?:损|扣|伤|造成).{0,30}(?:血气|气血)')
          .hasMatch(body)) {
    return _MessageKind.notification;
  }
  return _MessageKind.other;
}
