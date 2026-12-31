// [INPUT]: ZJ 适配器和既有离线演示帧。
// [OUTPUT]: 保留原离线房间、菜单与动作预览。
// [POS]: 从 session.dart 原样移出的演示扩展。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionDemo on GameSession {
  List<String> _demoShortcuts(String command) => switch (command) {
    'mycmds ofen' => const [
      '\x1b006b1:观察:look\$zj#b2:行囊:inventory\$zj#b3:人物:score',
    ],
    'mycmds skill' => const ['\x1b006b1:查看武学:skills\$zj#b2:请教:learn \$txt#'],
    'mycmds fight' => const [
      '\x1b006b1:点击选择1:mycmds reset 1\$zj#b2:扬刀:perform blade.strike\$zj#b11:战斗\$br#设置:taolu',
    ],
    'mycmds quest' => const ['\x1b006b1:任务进度:quest'],
    'mycmds help' => const ['\x1b006b1:江湖指南:help'],
    'mycmds reset 1' => const [
      '\x1b007你想设定按钮一为什么功能？',
      '\x1b009\$2,2,9,30#凝神诀:zuoyou 1 凝神诀：perform force.focus',
    ],
    'zuoyou 1 凝神诀：perform force.focus' => const [
      '\x1b007是否将这项招式设定为使用左右互博？',
      '\x1b009是:mycmds reset 1 凝神诀：perform force.focus twice\$zj#否:mycmds reset 1 凝神诀：perform force.focus',
    ],
    'mycmds reset 1 凝神诀：perform force.focus twice' => const [
      '\x1b006b1:凝神诀:perform force.focus twice',
    ],
    'mycmds reset 1 凝神诀：perform force.focus' => const [
      '\x1b006b1:凝神诀:perform force.focus',
    ],
    'taolu' => const ['\x1b007自动招式系统：', '\x1b009设置招式:taolu reset'],
    'taolu reset' => const [
      '\x1b006b1:第一招式:taolu reset 1\$zj#b11:返回\$br#页面:mycmds fight',
    ],
    'taolu reset 1' => const [
      '\x1b007你想设定的招式一',
      '\x1b009内力回气:taolu reset 1 exert recover',
    ],
    _ => const [],
  };

  void demo() {
    disconnect();
    _clear();
    phase = SessionPhase.demo;
    for (final line in [
      '\x1b002渡口·听雨亭',
      '\x1b003north:青石小径:north\$zj#east:临江码头:east\$zj#halt:停止',
      '\x1b004石阶尽头一座小亭临江而立，细雨落入深碧的江水。',
      '\x1b005渡船艄公:boatman\$zj#青衫旅人:traveler',
      '\x1b006b1:观察:look\$zj#b2:行囊:inventory\$zj#b3:武学:skills',
      '\x1b021附近:maphere -m\$zj#邮箱:email',
      '\x1b012姓名:青衫客:白║气血:920/1000:红║内力:740/800:蓝║精神:820/900:紫║精力:680/800:青║经验:18600:绿║潜能:320:金║修为:初窥门径:白',
      '\x1b015江风拂过竹帘，亭中木牌轻轻作响。',
      '你乘着一叶扁舟抵达听雨亭。',
      '\x1b100【系统】欢迎来到离线演示。',
      '\x1b100【世界】白露：有人同去钓鱼吗？',
      '\x1b100【科举】今日试题已经放出。',
    ]) {
      for (final event in protocol.decode(line)) {
        _apply(event);
      }
    }
    _notify();
  }
}
