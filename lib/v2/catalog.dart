import 'package:flutter/services.dart';

import 'protocol.dart';

class MudProfileCatalog {
  const MudProfileCatalog({this.assets = defaultAssets});

  static const defaultAssets = <String>[
    'assets/ansi-adapters/jiumeng-v2-example.json',
    'assets/ansi-adapters/xianlv-v2.json',
    'assets/ansi-adapters/fengyun-v2.json',
    'assets/ansi-adapters/pkuxkx-v2.json',
    'assets/ansi-adapters/fantatopia-v2.json',
  ];

  final List<String> assets;

  Future<List<MudServerProfile>> loadBuiltIns([AssetBundle? bundle]) async {
    final assetBundle = bundle ?? rootBundle;
    final profiles = <MudServerProfile>[];
    for (final asset in assets) {
      final source = await assetBundle.loadString(asset);
      profiles.add(MudServerProfile.decode(source));
    }
    return List.unmodifiable(profiles);
  }

  MudServerProfile decodeUserJson(String source) {
    final profile = MudServerProfile.decode(source);
    if (profile.id.trim().isEmpty) {
      throw const FormatException('区服配置缺少 id');
    }
    if (profile.name.trim().isEmpty) {
      throw const FormatException('区服配置缺少 name');
    }
    if (profile.transport == MudTransportKind.tcp &&
        (profile.endpoint.host.trim().isEmpty || profile.endpoint.port <= 0)) {
      throw const FormatException('TCP 区服必须填写 host 和 port');
    }
    if (profile.transport == MudTransportKind.websocket &&
        profile.endpoint.host.trim().isEmpty) {
      throw const FormatException('WebSocket 区服必须填写 host');
    }
    return profile;
  }
}
