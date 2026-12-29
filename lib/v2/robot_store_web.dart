import 'dart:convert';
import 'dart:js_interop';

import 'robot_store_json.dart';
import 'ui/mud_ui_models.dart';

const _storageKey = 'jiumeng_v2_robots';

@JS('localStorage')
external _WebStorage? get _localStorage;

extension type _WebStorage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
}

Future<List<MudRobotPlan>> loadMudUserRobots(String profileId) async {
  try {
    final raw = _localStorage?.getItem(_storageKey.toJS)?.toDart;
    if (raw == null || raw.trim().isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const [];
    return decodeMudRobotPlans(decoded[profileId]);
  } on Object {
    return const [];
  }
}

Future<void> saveMudUserRobots(
  String profileId,
  List<MudRobotPlan> plans,
) async {
  try {
    Map<String, dynamic> all = {};
    final raw = _localStorage?.getItem(_storageKey.toJS)?.toDart;
    if (raw != null && raw.trim().isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map) all = Map<String, dynamic>.from(decoded);
    }
    all[profileId] = encodeMudRobotPlans(plans)['plans'];
    _localStorage?.setItem(_storageKey.toJS, jsonEncode(all).toJS);
  } on Object {
    // 浏览器隐私模式下保持内存态。
  }
}
