// [INPUT]: ANSI 端点的用户选择。
// [OUTPUT]: 档案线路、端点校验、存储作用域与缺省查询指令。
// [POS]: 连接偏好、适配包与会话共用的 ANSI 档案表。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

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

class AnsiProfile {
  const AnsiProfile(this.name, this.label, this.shortLabel);

  final String name;
  final String label;
  final String shortLabel;
  String get scope => 'ansi';

  static const generic = AnsiProfile('generic', '通用 ANSI', '通用');
  static const xianlv = AnsiProfile('xianlv', '仙侣', '仙侣');
  static const pkuxkx = AnsiProfile('pkuxkx', '北大侠客行', '北侠');
  static const fengyun = AnsiProfile('fengyun', '风云2026', '风云');
  static const fantatopia = AnsiProfile('fantatopia', '幻想國度', '幻想');

  static const values = <AnsiProfile>[
    generic,
    xianlv,
    pkuxkx,
    fengyun,
    fantatopia,
  ];

  static final _validId = RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,63}$');

  static bool isValidId(Object? id) => id is String && _validId.hasMatch(id);

  static AnsiProfile? lookup(Object? id) {
    if (!isValidId(id)) return null;
    final value = id as String;
    return values.where((item) => item.name == value).firstOrNull ??
        AnsiProfile(value, value, value);
  }

  static AnsiProfile fromId(Object? id) => lookup(id) ?? generic;

  static String scopeFor(String mode, Object? profile) =>
      mode == 'ansi' ? lookup(profile)?.scope ?? mode : mode;

  static final ids = Set<String>.unmodifiable(values.map((item) => item.name));

  static String badge(String id) {
    final profile = fromId(id);
    return 'ANSI · ${profile.shortLabel}';
  }

  @override
  bool operator ==(Object other) =>
      other is AnsiProfile && other.name == name;

  @override
  int get hashCode => name.hashCode;
}
