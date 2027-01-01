// [INPUT]: ANSI 端点的用户选择。
// [OUTPUT]: 档案线路、主机规范化、结构化端点校验及存储作用域。
// [POS]: 连接偏好、适配包与会话共用的 ANSI 档案表。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

class EvenniaEndpoint {
  const EvenniaEndpoint(this.host, this.port, this.url);

  final String host, url;
  final int port;

  bool accepts(String address, int number, String encoding, bool autoLogin) =>
      AnsiProfile.endpointHost(address) == host.toLowerCase() &&
      (!address.contains('://') || address.trim() == url) &&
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
  static const values = <AnsiProfile>[generic];

  static final _validId = RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,63}$');

  static String endpointHost(String address) {
    final value = address.trim();
    final uri = Uri.tryParse(value);
    return (uri != null && uri.hasAuthority ? uri.host : value).toLowerCase();
  }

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

  static String badge(String id) {
    final profile = fromId(id);
    return 'ANSI · ${profile.shortLabel}';
  }

  @override
  bool operator ==(Object other) => other is AnsiProfile && other.name == name;

  @override
  int get hashCode => name.hashCode;
}
