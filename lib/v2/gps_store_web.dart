import 'dart:js_interop';

const _storageKey = 'jiumeng_v2_gps_maps';

@JS('localStorage')
external _WebStorage? get _localStorage;

extension type _WebStorage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
}

Future<String?> loadMudGpsMapSource(String worldKey) async {
  try {
    final raw = _localStorage?.getItem('$_storageKey:$worldKey'.toJS)?.toDart;
    return raw == null || raw.trim().isEmpty ? null : raw;
  } on Object {
    return null;
  }
}

Future<void> saveMudGpsMapSource(String worldKey, String source) async {
  try {
    _localStorage?.setItem('$_storageKey:$worldKey'.toJS, source.toJS);
  } on Object {
    // 浏览器存储不可用时保留当前会话地图。
  }
}
