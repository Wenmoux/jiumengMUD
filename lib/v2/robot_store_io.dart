import 'dart:convert';
import 'dart:io';

import 'robot_store_json.dart';
import 'ui/mud_ui_models.dart';

Future<List<MudRobotPlan>> loadMudUserRobots(String profileId) async {
  try {
    final file = _robotFile();
    if (!await file.exists()) return const [];
    final decoded = jsonDecode(await file.readAsString());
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
    final file = _robotFile();
    await file.parent.create(recursive: true);
    Map<String, dynamic> all = {};
    if (await file.exists()) {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) all = Map<String, dynamic>.from(decoded);
    }
    all[profileId] = encodeMudRobotPlans(plans)['plans'];
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(all));
  } on Object {
    // 测试或受限目录下保持内存态。
  }
}

File _robotFile() {
  final environment = Platform.environment;
  final base =
      environment['LOCALAPPDATA'] ??
      environment['XDG_CONFIG_HOME'] ??
      environment['HOME'] ??
      Directory.systemTemp.path;
  return File(
    '$base${Platform.pathSeparator}jiumeng-v2${Platform.pathSeparator}robots.json',
  );
}
