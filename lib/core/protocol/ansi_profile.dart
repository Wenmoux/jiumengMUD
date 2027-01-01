// [INPUT]: ANSI 端点的用户选择。
// [OUTPUT]: 档案线路、端点校验、存储作用域与缺省查询指令。
// [POS]: 连接偏好、适配包与会话共用的 ANSI 档案表。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

const fengyunHost = 'fengyun2026.top';
const fengyunPort = 6666;
const fantatopiaHost = 'mud.kangatnewyork.com';
const fantatopiaPort = 443;
const fantatopiaUrl = 'wss://$fantatopiaHost/webclientws';

class EvenniaEndpoint {
  const EvenniaEndpoint(this.host, this.port, this.url);

  final String host, url;
  final int port;

  bool accepts(String address, int number, String encoding, bool autoLogin) =>
      (Uri.tryParse(address.trim())?.host ?? address.trim().toLowerCase()) ==
          host &&
      number == port &&
      encoding == 'utf8' &&
      autoLogin;
}

enum AnsiProfile {
  generic('通用 ANSI', '通用'),
  xianlv('仙侣', '仙侣'),
  pkuxkx('北大侠客行', '北侠'),
  fengyun('风云2026', '风云'),
  fantatopia(
    '幻想國度',
    '幻想',
    evennia: EvenniaEndpoint(fantatopiaHost, fantatopiaPort, fantatopiaUrl),
  );

  const AnsiProfile(this.label, this.shortLabel, {this.evennia});

  final String label;
  final String shortLabel;
  final EvenniaEndpoint? evennia;
  String get scope => evennia == null ? 'ansi' : 'evennia:$name';

  // 已保存的早期适配包只含标识，显式声明的查询和移动规则优先。
  static const _yidaiId = 'ydzs-ansi';
  static bool? movementFallback(String? adapterId) =>
      adapterId == _yidaiId ? true : null;

  String equipmentFallback(String? adapterId) => switch (this) {
    xianlv => 'jsoninv full',
    pkuxkx => 'i2',
    fantatopia => 'score',
    generic when adapterId == _yidaiId || adapterId == 'yidai-zongshi' => 'arm',
    _ => 'equip',
  };

  static AnsiProfile? lookup(Object? id) =>
      values.where((item) => item.name == id).firstOrNull;

  static String scopeFor(String mode, Object? profile) =>
      mode == 'ansi' ? lookup(profile)?.scope ?? mode : mode;

  static final ids = Set<String>.unmodifiable(values.map((item) => item.name));
  static final textAdapterIds = Set<String>.unmodifiable(
    values.where((item) => item.evennia == null).map((item) => item.name),
  );

  static String badge(String id) {
    final profile = lookup(id) ?? generic;
    return '${profile.evennia == null ? 'ANSI' : 'WSS'} · ${profile.shortLabel}';
  }
}
