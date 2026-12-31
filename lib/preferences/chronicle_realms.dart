// [INPUT]: 区服备注名册、档案线路作用域、地址与端口。
// [OUTPUT]: 行迹区服键、无歧义的旧键映射与不含地址的显示名。
// [POS]: 行迹采集与排行共享的区服身份索引。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../core/protocol/ansi_profile.dart';
import 'preferences.dart';

class ChronicleRealms {
  ChronicleRealms(Iterable<SavedConnectionProfile> profiles, String account) {
    final preferred = <String>{};
    for (final p in profiles) {
      final key = register(AnsiProfile.scopeFor(p.mode, p.profile), p.host, p.port);
      final name = safeName(p.name);
      if (name != null && p.account == account) {
        _names[key] = name;
        preferred.add(key);
      } else if (name != null && !preferred.contains(key)) {
        _names.putIfAbsent(key, () => name);
      }
      if (p.mode == 'ansi') {
        final fallback = defaultConnectionDisplayName('', p.profile, p.host);
        if (fallback != p.host) _fallbacks[key] = fallback;
      }
    }
  }

  final _names = <String, String>{};
  final _fallbacks = <String, String>{};
  final _legacy = <String, Set<String>>{};
  final _endpoints = <(String, String, int), String>{};

  String register(String protocol, String host, int port) {
    final address = host.trim().toLowerCase();
    return _endpoints.putIfAbsent((protocol, address, port), () {
      final digest = sha256.convert(
        utf8.encode(jsonEncode([protocol, address, port])),
      );
      final key = '${protocol}_endpoint_$digest';
      (_legacy['${protocol}_$address'] ??= {}).add(key);
      return key;
    });
  }

  String keyOf(String key) => _legacy[key]?.singleOrNull ?? key;
  String? nameOf(String key) => _names[key] ?? _fallbacks[key];

  static final _address = RegExp(
    r'(?:\d{1,3}\.){3}\d{1,3}|(?:[\da-f]{0,4}:){2,}[\da-f:]+|://|^[a-z0-9.-]+\.[a-z]{2,}(:\d+)?$',
    caseSensitive: false,
  );

  static String? safeName(String source) {
    final name = source.trim();
    if (name.isEmpty ||
        _address.hasMatch(name) ||
        InternetAddress.tryParse(name) != null) {
      return null;
    }
    return name;
  }
}
