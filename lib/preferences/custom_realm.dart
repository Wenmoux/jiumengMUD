// [INPUT]: 独立区服设置或旧角色档案中的连接字段。
// [OUTPUT]: 按线路作用域与端点去重的区服，以及新角色表单初值。
// [POS]: 自定义选区和连接档案之间的无账号数据边界。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'preferences.dart';

class CustomRealm {
  const CustomRealm({
    required this.name,
    required this.host,
    required this.port,
    required this.mode,
    required this.webSocket,
    required this.encoding,
    required this.lineEnding,
    required this.profile,
  });

  factory CustomRealm.fromProfile(SavedConnectionProfile p) => CustomRealm(
    name: p.name,
    host: p.host,
    port: p.port,
    mode: p.mode,
    webSocket: p.webSocket,
    encoding: p.encoding,
    lineEnding: p.lineEnding,
    profile: p.profile,
  );

  final String name, host, mode, encoding, lineEnding, profile;
  final int port;
  final bool webSocket;
  String get key => jsonEncode([
    AnsiProfile.scopeFor(mode, profile),
    webSocket,
    webSocket ? host : host.toLowerCase(),
    port,
  ]);
  String get label => defaultConnectionDisplayName(name, profile, host);
  Map<String, dynamic> toJson() => {
    'name': name,
    'host': host,
    'port': port,
    'mode': mode,
    'webSocket': webSocket,
    'encoding': encoding,
    'lineEnding': lineEnding,
    'profile': profile,
  };
}
