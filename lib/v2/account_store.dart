/*
 * [INPUT]: 旧梦账号登录凭据与记住密码开关。
 * [OUTPUT]: V2 本地账号登录恢复与清除能力。
 * [POS]: 入口层本地存储边界，不把凭据写入区服 JSON 或运行日志。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:convert';
import 'dart:io';

class MudRememberedAccount {
  const MudRememberedAccount({
    this.account = '',
    this.passcode = '',
    this.remember = false,
  });

  final String account;
  final String passcode;
  final bool remember;
}

class MudRememberedRealm {
  const MudRememberedRealm({
    this.account = '',
    this.passcode = '',
    this.verify = '',
  });

  final String account;
  final String passcode;
  final String verify;
}

Future<MudRememberedAccount> loadMudRememberedAccount() async {
  try {
    final map = await _readAccountMap();
    final account = '${map['account'] ?? ''}'.trim();
    final passcode = _decode(map['passcode']);
    final remember = map['remember'] == true;
    return MudRememberedAccount(
      account: account,
      passcode: remember ? passcode : '',
      remember: remember,
    );
  } on Object {
    return const MudRememberedAccount();
  }
}

Future<void> saveMudRememberedAccount({
  required String account,
  required String passcode,
  required bool remember,
}) async {
  final map = await _readAccountMap();
  await _writeAccountMap({
    ...map,
    'account': account.trim(),
    'passcode': remember ? _encode(passcode) : '',
    'remember': remember,
  });
}

Future<MudRememberedRealm> loadMudRememberedRealm(String profileId) async {
  if (profileId.trim().isEmpty) return const MudRememberedRealm();
  try {
    final map = await _readAccountMap();
    final realms = map['realms'];
    if (realms is! Map) return const MudRememberedRealm();
    final raw = realms[profileId];
    if (raw is! Map) return const MudRememberedRealm();
    final item = Map<String, dynamic>.from(raw);
    final remember = item['remember'] == true;
    return MudRememberedRealm(
      account: '${item['account'] ?? ''}'.trim(),
      passcode: remember ? _decode(item['passcode']) : '',
      verify: remember ? _decode(item['verify']) : '',
    );
  } on Object {
    return const MudRememberedRealm();
  }
}

Future<void> saveMudRememberedRealm({
  required String profileId,
  required String account,
  required String passcode,
  required String verify,
  required bool remember,
}) async {
  if (profileId.trim().isEmpty) return;
  final map = await _readAccountMap();
  final realms = <String, dynamic>{
    if (map['realms'] is Map)
      ...Map<String, dynamic>.from(map['realms'] as Map),
  };
  realms[profileId] = {
    'account': account.trim(),
    'passcode': remember ? _encode(passcode) : '',
    'verify': remember ? _encode(verify) : '',
    'remember': remember,
  };
  await _writeAccountMap({...map, 'realms': realms});
}

Future<void> removeMudRememberedRealm(String profileId) async {
  if (profileId.trim().isEmpty) return;
  final map = await _readAccountMap();
  final realms = <String, dynamic>{
    if (map['realms'] is Map)
      ...Map<String, dynamic>.from(map['realms'] as Map),
  };
  realms.remove(profileId);
  await _writeAccountMap({...map, 'realms': realms});
}

String _encode(String value) => base64Encode(utf8.encode(value));

String _decode(Object? value) {
  final encoded = '$value';
  if (encoded.isEmpty) return '';
  try {
    return utf8.decode(base64Decode(encoded), allowMalformed: true);
  } on Object {
    return '';
  }
}

Future<Map<String, dynamic>> _readAccountMap() async {
  try {
    final file = _accountFile();
    if (!await file.exists()) return <String, dynamic>{};
    final decoded = jsonDecode(await file.readAsString());
    return decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
  } on Object {
    return <String, dynamic>{};
  }
}

Future<void> _writeAccountMap(Map<String, dynamic> map) async {
  final file = _accountFile();
  final temporary = File('${file.path}.tmp');
  try {
    await file.parent.create(recursive: true);
    await temporary.writeAsString(jsonEncode(map));
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  } on Object {
    if (await temporary.exists()) await temporary.delete();
  }
}

File _accountFile() {
  final environment = Platform.environment;
  final base =
      environment['LOCALAPPDATA'] ??
      environment['XDG_CONFIG_HOME'] ??
      environment['HOME'] ??
      Directory.systemTemp.path;
  return File(
    '$base${Platform.pathSeparator}jiumeng-v2${Platform.pathSeparator}account.json',
  );
}
