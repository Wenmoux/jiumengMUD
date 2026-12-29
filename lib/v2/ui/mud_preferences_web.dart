import 'dart:convert';
import 'dart:js_interop';

import 'mud_ui_models.dart';

const _storageKey = 'jiumeng_v2_ui_settings';

@JS('localStorage')
external _WebStorage? get _localStorage;

extension type _WebStorage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
}

Future<MudUiSettings> loadMudUiSettings() async {
  try {
    final raw = _localStorage?.getItem(_storageKey.toJS)?.toDart;
    if (raw == null || raw.trim().isEmpty) return const MudUiSettings();
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return MudUiSettings.fromJson(Map<String, dynamic>.from(decoded));
    }
  } on Object {
    return const MudUiSettings();
  }
  return const MudUiSettings();
}

Future<void> saveMudUiSettings(MudUiSettings settings) async {
  try {
    _localStorage?.setItem(_storageKey.toJS, settings.encode().toJS);
  } on Object {
    // 浏览器隐私模式降级
  }
}
