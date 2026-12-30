import 'dart:convert';

import 'package:flutter/services.dart';

import 'profile_validator.dart';
import 'protocol.dart';

class MudProfileCatalog {
  const MudProfileCatalog({this.assets = defaultAssets});

  static const defaultAssets = <String>[
    'assets/ansi-adapters/106-realms-v2.json',
    'assets/ansi-adapters/xianlv-v2.json',
    'assets/ansi-adapters/fengyun-v2.json',
    'assets/ansi-adapters/pkuxkx-v2.json',
    'assets/ansi-adapters/fantatopia-v2.json',
    'assets/ansi-adapters/jiumeng-v2-example.json',
  ];

  final List<String> assets;

  Future<List<MudServerProfile>> loadBuiltIns([AssetBundle? bundle]) async {
    final assetBundle = bundle ?? rootBundle;
    final profiles = <MudServerProfile>[];
    for (final asset in assets) {
      final source = await assetBundle.loadString(asset);
      final decoded = jsonDecode(source);
      final values = decoded is List ? decoded : [decoded];
      for (final value in values) {
        if (value is! Map) {
          throw FormatException('$asset\n区服配置必须是 JSON 对象或对象数组');
        }
        final profile = MudServerProfile.fromJson(
          Map<String, dynamic>.from(value),
        );
        final validation = validateMudServerProfile(profile);
        if (!validation.isValid) {
          throw FormatException('$asset\n${validation.format()}');
        }
        profiles.add(profile);
      }
    }
    return List.unmodifiable(profiles);
  }

  MudServerProfile decodeUserJson(String source) {
    final profile = MudServerProfile.decode(source);
    final validation = validateMudServerProfile(profile);
    if (!validation.isValid) {
      throw FormatException(validation.format());
    }
    return profile;
  }
}
