import 'dart:convert';
import 'dart:io';

import 'mud_ui_models.dart';

Future<MudUiSettings> loadMudUiSettings() async {
  try {
    final file = _settingsFile();
    if (!await file.exists()) return const MudUiSettings();
    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return MudUiSettings.fromJson(decoded);
    }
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
    final file = _settingsFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(settings.encode());
  } on Object {
    // 测试或受限目录静默降级为内存态
  }
}

File _settingsFile() {
  final env = Platform.environment;
  final base =
      env['LOCALAPPDATA'] ??
      env['XDG_CONFIG_HOME'] ??
      env['HOME'] ??
      Directory.systemTemp.path;
  final sep = Platform.pathSeparator;
  return File('$base${sep}jiumeng-v2${sep}ui_settings.json');
}
