import 'dart:convert';
import 'dart:js_interop';

import 'profile_json.dart';
import 'protocol.dart';

const _storageKey = 'jiumeng_v2_profiles';

@JS('localStorage')
external _WebStorage? get _localStorage;

extension type _WebStorage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
}

Future<List<MudServerProfile>> loadMudUserProfiles() async {
  try {
    final raw = _localStorage?.getItem(_storageKey.toJS)?.toDart;
    if (raw == null || raw.trim().isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [
      for (final item in decoded)
        if (item is Map)
          MudServerProfile.fromJson(Map<String, dynamic>.from(item)),
    ];
  } on Object {
    return const [];
  }
}

Future<void> saveMudUserProfiles(List<MudServerProfile> profiles) async {
  try {
    final content = jsonEncode([
      for (final profile in profiles) encodeMudServerProfile(profile),
    ]);
    _localStorage?.setItem(_storageKey.toJS, content.toJS);
  } on Object {
    // 浏览器隐私模式下保持内存态。
  }
}
