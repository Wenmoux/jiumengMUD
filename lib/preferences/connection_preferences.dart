// [INPUT]: ANSI 档案表、幻想國度固定线路、自定义连接表单、INI 与安全存储。
// [OUTPUT]: 区服名册、连接校验与按线路、端点、账号隔离的凭据索引。
// [POS]: 非敏感字段写 INI，密码与校验串只写安全存储；不改 ZJ 账号中心凭据。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'preferences.dart';

Future<void>? _credentialWrite;

Future<T> _withCredentials<T>(Future<T> Function() action) async {
  final previous = _credentialWrite;
  final finished = Completer<void>();
  _credentialWrite = finished.future;
  try {
    if (previous != null) await previous;
    return await action();
  } finally {
    if (identical(_credentialWrite, finished.future)) _credentialWrite = null;
    finished.complete();
  }
}

typedef SavedConnectionProfile = ({
  String key,
  String name,
  String account,
  String mode,
  String profile,
  String host,
  int port,
  bool webSocket,
  String encoding,
  String lineEnding,
  bool remember,
  bool autoLogin,
  bool isLast,
});

String defaultConnectionDisplayName(String name, String profile, String host) {
  final trimmed = name.trim();
  if (trimmed.isNotEmpty) return trimmed;
  if (profile == AnsiProfile.fengyun.name) return AnsiProfile.fengyun.label;
  if (profile == AnsiProfile.fantatopia.name)
    return AnsiProfile.fantatopia.label;
  final lowerHost = host.trim().toLowerCase();
  if (profile == 'pkuxkx' || lowerHost.contains('pkuxkx')) return '北大侠客行';
  if (profile == 'xianlv') return '仙侣区服';
  return host.trim();
}

bool validProfileTransport(Map<String, dynamic> config) {
  final endpoint = AnsiProfile.lookup(config['profile'])?.evennia;
  if (endpoint == null) return true;
  return config['mode'] == 'ansi' &&
      config['host'] is String &&
      config['port'] is int &&
      config['encoding'] is String &&
      (config['webSocket'] ?? false) == false &&
      endpoint.accepts(
        config['host'],
        config['port'],
        config['encoding'],
        (config['autoLogin'] ?? true) == true,
      );
}

String connectionCredentialKey(Map<String, dynamic> profile) {
  final identity = jsonEncode([
    AnsiProfile.scopeFor(profile['mode'], profile['profile']),
    (profile['host'] as String).trim().toLowerCase(),
    profile['port'],
    profile['account'],
  ]);
  return 'custom_${sha256.convert(utf8.encode(identity))}';
}

extension ConnectionPreferences on ClientPreferences {
  Future<List<CustomRealm>> customRealms(
    List<SavedConnectionProfile> profiles,
  ) async {
    final realms = <String, CustomRealm>{};
    try {
      final rows = jsonDecode(
        await _load('realms', '[]', section: 'customRealms'),
      );
      if (rows is List) {
        for (final raw in rows.whereType<Map<String, dynamic>>()) {
          final parsed = _parseSavedProfile('profile', {
            ...raw,
            'account': '',
          }, lastHashKey: null);
          if (parsed == null ||
              !parsed.webSocket && (parsed.port < 1 || parsed.port > 65535))
            continue;
          final realm = CustomRealm.fromProfile(parsed);
          realms[realm.key] = realm;
        }
      }
    } on FormatException {
      // 独立名册损坏时，仍可从历史账号恢复服务器。
    }
    for (final p in profiles) {
      if (!p.webSocket && (p.port < 1 || p.port > 65535)) continue;
      final realm = CustomRealm.fromProfile(p);
      realms.putIfAbsent(realm.key, () => realm);
    }
    return realms.values.toList();
  }

  Future<void> saveRealm(CustomRealm realm, {bool remove = false}) =>
      _withCredentials(() async {
        if (!remove && !validProfileTransport(realm.toJson())) {
          throw const FormatException('区服线路与档案不匹配');
        }
        final saved = await customRealms(const []);
        await _updateSection('customRealms', {
          'realms': jsonEncode([
            if (!remove) realm.toJson(),
            for (final other in saved)
              if (other.key != realm.key) other.toJson(),
          ]),
        }, reportFailure: true);
      });

  Future<({String account, String password, bool remember})>
  loadAccountLogin() => _withCredentials(() async {
    const store = FlutterSecureStorage();
    final id = await store.read(key: 'account') ?? '';
    final remember = await store.read(key: 'rememberPassword') == 'true';
    return (
      account: id,
      password: remember ? (await store.read(key: 'password') ?? '') : '',
      remember: remember,
    );
  });

  Future<void> saveAccountLogin(
    String account,
    String password, {
    required bool remember,
    required bool Function() current,
  }) => _withCredentials(() async {
    if (!current()) return;
    const store = FlutterSecureStorage();
    await store.delete(key: 'password');
    await store.write(key: 'account', value: account);
    await store.write(key: 'rememberPassword', value: '$remember');
    if (remember) await store.write(key: 'password', value: password);
  });
  Future<bool> loadAndroidKeepAlive() async =>
      await _load('androidKeepAlive', 'false', section: 'parameters') == 'true';
  Future<void> saveAndroidKeepAlive(bool value) => _updateSection(
    'parameters',
    {'androidKeepAlive': '$value'},
    reportFailure: true,
  );
  Future<({String host, int port, int page})?> loadSelectedRealm(
    String account,
  ) async {
    try {
      final data = jsonDecode(
        await _load(
          sha256.convert(utf8.encode(account.trim())).toString(),
          '{}',
          section: 'entryRealms',
        ),
      );
      if (data
          case {
            'host': final String host,
            'port': final int port,
            'page': final int page,
          }
          when host.isNotEmpty && port > 0 && port <= 65535 && page > 0) {
        return (host: host, port: port, page: page);
      }
    } on Object {
      /* 无法读取时保留默认名册。 */
    }
    return null;
  }

  Future<void> saveSelectedRealm(String account, Realm realm, int page) =>
      _updateSection('entryRealms', {
        sha256.convert(utf8.encode(account.trim())).toString(): jsonEncode({
          'host': realm.host,
          'port': realm.port,
          'page': page,
        }),
      }, reportFailure: true);

  SavedConnectionProfile? _parseSavedProfile(
    String entryKey,
    dynamic raw, {
    required String? lastHashKey,
  }) {
    if (raw is! Map<String, dynamic> || !validProfileTransport(raw))
      return null;
    if (raw case {
      'host': final String host,
      'account': final String account,
      'port': final int port,
      'mode': final String mode,
    }) {
      final safeHost = host.trim();
      if (safeHost.isEmpty ||
          RegExp(r'[\x00-\x1f]').hasMatch(safeHost) ||
          !{'zj', 'ansi'}.contains(mode)) {
        return null;
      }
      final hash = connectionCredentialKey(raw);
      if (entryKey != 'profile' && entryKey != hash) return null;
      final rawName = raw['name'] is String
          ? (raw['name'] as String).trim()
          : '';
      final safeName = RegExp(r'[\x00-\x1f]').hasMatch(rawName) ? '' : rawName;
      final profile = AnsiProfile.ids.contains(raw['profile'])
          ? raw['profile'] as String
          : 'xianlv';
      final encoding =
          {'auto', 'gbk', 'utf8', 'latin1'}.contains(raw['encoding'])
          ? raw['encoding'] as String
          : 'auto';
      final lineEnding = {'\r\n', '\n', '\r'}.contains(raw['lineEnding'])
          ? raw['lineEnding'] as String
          : '\r\n';
      final webSocket = mode == 'zj' && raw['webSocket'] == true;
      return (
        key: hash,
        name: safeName,
        account: account,
        mode: mode,
        profile: profile,
        host: safeHost,
        port: port,
        webSocket: webSocket,
        encoding: encoding,
        lineEnding: lineEnding,
        remember: raw['remember'] == true,
        autoLogin: raw['autoLogin'] is bool ? raw['autoLogin'] as bool : true,
        isLast: hash == lastHashKey,
      );
    }
    return null;
  }

  Future<List<SavedConnectionProfile>> savedConnectionProfiles() async {
    final file = await _resolveFile();
    if (!file.existsSync()) return [];
    var inProfiles = false;
    final entries = <String, Map<String, dynamic>>{};
    final knownKey = RegExp(r'^custom_[a-f0-9]{64}$');
    for (final line in const LineSplitter().convert(file.readAsStringSync())) {
      if (line.trimLeft().startsWith('[')) {
        inProfiles = line.trim() == '[customConnection]';
        continue;
      }
      final eq = line.indexOf('=');
      if (!inProfiles || eq < 1) continue;
      final key = line.substring(0, eq).trim();
      if (key != 'profile' && !knownKey.hasMatch(key)) continue;
      try {
        final data = jsonDecode(line.substring(eq + 1));
        if (data is Map<String, dynamic>) entries[key] = data;
      } on FormatException {
        continue;
      }
    }
    String? lastHashKey;
    final lastData = entries['profile'];
    if (lastData != null &&
        lastData['host'] is String &&
        lastData['account'] is String &&
        lastData['port'] is int &&
        {'zj', 'ansi'}.contains(lastData['mode'])) {
      lastHashKey = connectionCredentialKey(lastData);
    }
    final byHash = <String, SavedConnectionProfile>{};
    for (final e in entries.entries) {
      if (e.key == 'profile') continue;
      final parsed = _parseSavedProfile(
        e.key,
        e.value,
        lastHashKey: lastHashKey,
      );
      if (parsed != null) byHash[parsed.key] = parsed;
    }
    if (lastData != null) {
      final parsedLast = _parseSavedProfile(
        'profile',
        lastData,
        lastHashKey: lastHashKey,
      );
      if (parsedLast != null && !byHash.containsKey(parsedLast.key)) {
        byHash[parsedLast.key] = parsedLast;
      }
    }
    final list = byHash.values.toList();
    list.sort((a, b) {
      if (a.isLast != b.isLast) return a.isLast ? -1 : 1;
      return 0;
    });
    return list;
  }

  Future<List<({String key, String label})>> savedConnections() async {
    final profiles = await savedConnectionProfiles();
    return [
      for (final p in profiles)
        (
          key: p.key,
          label:
              '${p.account} · ${defaultConnectionDisplayName(p.name, p.profile, p.host)} · ${p.mode.toUpperCase()} · ${p.host}${p.port == 0 ? '' : ':${p.port}'}',
        ),
    ];
  }

  Future<Map<String, dynamic>> loadCustomConnection({
    String key = 'profile',
  }) async {
    try {
      final data = jsonDecode(
        await _load(key, '{}', section: 'customConnection'),
      );
      if (data is! Map<String, dynamic> ||
          !validProfileTransport(data) ||
          data['host'] is! String ||
          data['port'] is! int ||
          data['account'] is! String ||
          !{'zj', 'ansi'}.contains(data['mode']) ||
          (data['host'] as String).trim().isEmpty ||
          RegExp(r'[\x00-\x1f]').hasMatch(data['host'] as String) ||
          (data['webSocket'] != true &&
              ((data['port'] as int) < 1 || (data['port'] as int) > 65535)) ||
          (data.containsKey('profile') &&
              !AnsiProfile.ids.contains(data['profile'])) ||
          (data.containsKey('autoLogin') && data['autoLogin'] is! bool)) {
        return {};
      }
      if (key != 'profile' && key != connectionCredentialKey(data)) return {};
      final profile = Map<String, dynamic>.from(data)
        ..remove('password')
        ..remove('verification');
      if (profile['name'] is! String ||
          RegExp(r'[\x00-\x1f]').hasMatch(profile['name'] as String)) {
        profile.remove('name');
      } else {
        profile['name'] = (profile['name'] as String).trim();
      }
      if (profile['remember'] == true) {
        try {
          final secret = await const FlutterSecureStorage().read(
            key: connectionCredentialKey(profile),
          );
          final secure = secret == null ? null : jsonDecode(secret);
          if (secure is Map) {
            profile['password'] = secure['password'] is String
                ? secure['password']
                : '';
            profile['verification'] = secure['verification'] is String
                ? secure['verification']
                : '';
          }
        } on Object {
          /* 安全存储不可用时仍恢复区服和账号。 */
        }
      }
      return profile;
    } on Object {
      return {};
    }
  }

  Future<void> saveCustomConnection({
    required String host,
    required int port,
    required String mode,
    required bool webSocket,
    required String encoding,
    required String lineEnding,
    required String account,
    required String password,
    required String verification,
    required bool remember,
    String name = '',
    String profile = 'xianlv',
    bool autoLogin = true,
  }) async {
    final safeName = name.trim();
    if (RegExp(r'[\x00-\x1f]').hasMatch(safeName)) {
      throw const FormatException('区服名称无效');
    }
    final config = <String, dynamic>{
      'host': host.trim(),
      'port': port,
      'mode': mode,
      'webSocket': webSocket,
      'encoding': encoding,
      'lineEnding': lineEnding,
      'account': account.trim(),
      'remember': remember,
      'profile': profile,
      'autoLogin': autoLogin,
      if (safeName.isNotEmpty) 'name': safeName,
    };
    if (host.trim().isEmpty ||
        RegExp(r'[\x00-\x1f]').hasMatch(host) ||
        RegExp(r'[\x00-\x1f]').hasMatch(account) ||
        !{'zj', 'ansi'}.contains(mode) ||
        !{'auto', 'gbk', 'utf8', 'latin1'}.contains(encoding) ||
        !AnsiProfile.ids.contains(profile) ||
        !validProfileTransport(config) ||
        !{'\r\n', '\n', '\r'}.contains(lineEnding) ||
        (!webSocket && (port < 1 || port > 65535))) {
      throw const FormatException('连接配置无效');
    }
    final key = connectionCredentialKey(config);
    await _withCredentials(() async {
      if (remember) {
        await const FlutterSecureStorage().write(
          key: key,
          value: jsonEncode({
            'password': password,
            'verification': verification,
          }),
        );
      } else {
        await const FlutterSecureStorage().delete(key: key);
      }
      final serialized = jsonEncode(config);
      final old = await _load('profile', '{}', section: 'customConnection');
      final retained = <String, String>{};
      try {
        final data = jsonDecode(old);
        if (data is Map<String, dynamic> &&
            data['host'] is String &&
            data['account'] is String &&
            data['port'] is int) {
          final safe = {
            for (final field in config.keys)
              if (data.containsKey(field)) field: data[field],
          };
          retained[connectionCredentialKey(safe)] = jsonEncode(safe);
        }
      } on FormatException {
        /* 已损坏的旧档案无法作为登录候选。 */
      }
      await _updateSection('customConnection', {
        ...retained,
        'profile': serialized,
        key: serialized,
      }, reportFailure: true);
    });
  }

  Future<void> deleteCustomConnection(String key) async {
    await _withCredentials(() async {
      await const FlutterSecureStorage().delete(key: key);
      final file = await _resolveFile();
      if (!file.existsSync()) return;
      final lines = const LineSplitter().convert(file.readAsStringSync());
      final retained = <String, String>{};
      var inProfiles = false;
      for (final line in lines) {
        if (line.trimLeft().startsWith('[')) {
          inProfiles = line.trim() == '[customConnection]';
          continue;
        }
        final eq = line.indexOf('=');
        if (!inProfiles || eq < 1) continue;
        final k = line.substring(0, eq).trim();
        final v = line.substring(eq + 1).trim();
        if (k == key) continue;
        if (k == 'profile') {
          try {
            final data = jsonDecode(v);
            if (data is Map<String, dynamic> &&
                data['host'] is String &&
                data['account'] is String &&
                data['port'] is int &&
                connectionCredentialKey(data) == key) {
              continue;
            }
          } on FormatException {
            continue;
          }
        }
        retained[k] = v;
      }
      if (!retained.containsKey('profile')) {
        final firstHash = retained.entries
            .where((e) => e.key.startsWith('custom_'))
            .firstOrNull;
        if (firstHash != null) retained['profile'] = firstHash.value;
      }
      // Rewrite INI replacing the whole [customConnection] section cleanly
      final outLines = <String>[];
      var skipping = false;
      var replaced = false;
      void appendSection() {
        if (retained.isEmpty) return;
        outLines.add('[customConnection]');
        for (final e in retained.entries) {
          outLines.add('${e.key}=${e.value}');
        }
      }

      for (final line in lines) {
        if (line.trimLeft().startsWith('[')) {
          if (skipping) {
            skipping = false;
          }
          if (line.trim() == '[customConnection]') {
            skipping = true;
            replaced = true;
            appendSection();
            continue;
          }
        }
        if (!skipping) outLines.add(line);
      }
      if (!replaced) appendSection();
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync('${outLines.join('\r\n')}\r\n', flush: true);
      temp.renameSync(file.path);
    });
  }
}
