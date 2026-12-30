import 'dart:convert';
import 'dart:io';

Future<String?> loadMudGpsMapSource(String worldKey) async {
  try {
    final file = _mapFile(worldKey);
    if (!await file.exists()) return null;
    final source = await file.readAsString();
    return source.trim().isEmpty ? null : source;
  } on Object {
    return null;
  }
}

Future<void> saveMudGpsMapSource(String worldKey, String source) async {
  final file = _mapFile(worldKey);
  final temporary = File('${file.path}.tmp');
  try {
    await file.parent.create(recursive: true);
    await temporary.writeAsString(source);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  } on Object {
    if (await temporary.exists()) await temporary.delete();
  }
}

File _mapFile(String worldKey) {
  final environment = Platform.environment;
  final base =
      environment['LOCALAPPDATA'] ??
      environment['XDG_CONFIG_HOME'] ??
      environment['HOME'] ??
      Directory.systemTemp.path;
  final safeKey = base64Url
      .encode(utf8.encode(worldKey.trim()))
      .replaceAll('=', '');
  return File(
    '$base${Platform.pathSeparator}jiumeng-v2${Platform.pathSeparator}maps${Platform.pathSeparator}$safeKey.json',
  );
}
