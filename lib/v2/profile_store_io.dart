import 'dart:convert';
import 'dart:io';

import 'profile_json.dart';
import 'protocol.dart';

Future<List<MudServerProfile>> loadMudUserProfiles() async {
  try {
    final file = _profileFile();
    if (!await file.exists()) return const [];
    final decoded = jsonDecode(await file.readAsString());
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
  final file = _profileFile();
  final temporary = File('${file.path}.tmp');
  try {
    await file.parent.create(recursive: true);
    final content = const JsonEncoder.withIndent('  ').convert([
      for (final profile in profiles) encodeMudServerProfile(profile),
    ]);
    await temporary.writeAsString(content);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  } on Object {
    if (await temporary.exists()) await temporary.delete();
  }
}

File _profileFile() {
  final environment = Platform.environment;
  final base =
      environment['LOCALAPPDATA'] ??
      environment['XDG_CONFIG_HOME'] ??
      environment['HOME'] ??
      Directory.systemTemp.path;
  return File(
    '$base${Platform.pathSeparator}jiumeng-v2${Platform.pathSeparator}profiles.json',
  );
}
