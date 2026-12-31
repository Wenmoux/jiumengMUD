// [INPUT]: ClientPreferences INI、ANSI 区服端点与预检后的文字适配包。
// [OUTPUT]: 区服预设绑定、自动登录初值、端点频道、分类、方向及账号小游戏冷却。
// [POS]: ANSI 使用独立 section；ZJ shortcuts 与安全存储不迁移。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'preferences.dart';

const fantatopiaAnsiGroups = [
  AnsiCommandGroup('江湖', [
    ('环顾', 'look'),
    ('人物', 'score'),
    ('行囊', 'inventory'),
    ('武学', 'skills'),
    ('差事', 'mission'),
    ('回家', 'home'),
    ('在线', 'who'),
    ('看板', 'bbs'),
    ('小精灵', 'ask 小精靈 about 目錄'),
    ('帮助', 'help'),
  ], id: 'fantatopia_world'),
  AnsiCommandGroup('修行', [
    ('运功', 'exercise'),
    ('打坐', 'meditate'),
    ('收功', 'stop'),
    ('习武', 'train'),
    ('收势', 'train stop'),
    ('已运起', 'stance'),
    ('学艺', 'help learn'),
    ('研读', 'help study'),
    ('招式', 'help enable'),
    ('战斗', 'help combat'),
    ('逃跑', 'flee'),
  ], id: 'fantatopia_training'),
  AnsiCommandGroup('行旅', [
    ('货架', 'list'),
    ('打水', 'get water'),
    ('持火把', 'wield 火把'),
    ('点火', 'lit 火把'),
    ('航线', 'ask 船家 about 航線'),
    ('打工', 'help work'),
    ('钓鱼', 'help fish'),
    ('航海', 'help 航海'),
    ('股市', 'help stock'),
  ], id: 'fantatopia_travel'),
  AnsiCommandGroup('问路', [
    ('新手', 'ask 小精靈 about 新手'),
    ('变强', 'ask 小精靈 about 變強'),
    ('拜师', 'ask 小精靈 about 拜師'),
    ('赚钱', 'ask 小精靈 about 賺錢'),
    ('接差事', 'ask 小精靈 about 差事'),
    ('上页', 'previous'),
    ('下页', 'next'),
    ('末页', 'end'),
  ], id: 'fantatopia_guide'),
];

extension AnsiAdapterPreferences on ClientPreferences {
  String _realmScope(CustomRealm realm) => jsonEncode([
    AnsiProfile.scopeFor(realm.mode, realm.profile),
    realm.host.trim().toLowerCase(),
    realm.port,
  ]);

  Future<bool> realmAutoLogin(CustomRealm realm) async {
    if (realm.mode != 'ansi' || realm.webSocket) return true;
    final section = ansiSection(_realmScope(realm));
    return await _load('adapterAutoLogin', '', section: section) != 'false';
  }

  Future<Directory> get ansiAdapterDirectory async {
    final config = await _resolveFile();
    final generation = await _load('generation', '', section: 'storage');
    final restored = RegExp(r'^restore-[a-zA-Z0-9_-]+$').hasMatch(generation)
        ? '${generation}${Platform.pathSeparator}'
        : '';
    return Directory(
      '${config.parent.path}${Platform.pathSeparator}${restored}ansi-adapters',
    );
  }

  Future<String?> loadAnsiAdapterBinding(String scope) async => _load(
    'adapterBinding',
    '',
    section: ansiSection(scope),
  ).then((value) => value.isEmpty ? null : value);

  Future<void> saveAnsiAdapterBinding(String scope, String? digest) =>
      _updateSection(ansiSection(scope), {
        'adapterBinding': digest ?? '',
        if (digest == null) 'adapterAutoLogin': '',
      }, reportFailure: true);

  Future<void> saveAnsiAdapterConfiguration(
    String scope,
    String digest,
    List<AnsiCommandGroup> groups, {
    Map<String, String>? expected,
  }) => _updateSection(
    ansiSection(scope),
    {
      'adapterBinding': digest,
      'groups': jsonEncode([for (final group in groups) group.toJson()]),
      'robotButtons': '1',
    },
    reportFailure: true,
    expected: expected,
  );
}

extension AnsiPreferences on ClientPreferences {
  Future<Map<String, ChatCategory?>> loadAnsiChannels(String scope) async {
    try {
      return parseAnsiChannels(
        jsonDecode(await _load('channels', '{}', section: ansiSection(scope))),
      );
    } on FormatException {
      return const {};
    }
  }

  Future<void> saveAnsiChannels(
    String scope,
    Map<String, ChatCategory?> channels,
  ) {
    final raw = encodeAnsiChannels(channels);
    parseAnsiChannels(raw);
    return _updateSection(ansiSection(scope), {
      'channels': jsonEncode(raw),
    }, reportFailure: true);
  }

  Future<DateTime?> loadShooterCooldown(String scope) async {
    final value = int.tryParse(
      await _load('shooterCooldown', '', section: ansiSection(scope)),
    );
    return value == null ? null : DateTime.fromMillisecondsSinceEpoch(value);
  }

  Future<void> saveShooterCooldown(String scope, DateTime until) =>
      _updateSection(ansiSection(scope), {
        'shooterCooldown': '${until.millisecondsSinceEpoch}',
      }, reportFailure: true);

  Future<AnsiFilterOptions> loadAnsiFilters(String scope) async {
    final text = await _load('filters', '{}', section: ansiSection(scope));
    try {
      return AnsiFilterOptions.fromJson(jsonDecode(text));
    } on FormatException {
      return const AnsiFilterOptions();
    }
  }

  Future<void> saveAnsiFilters(String scope, AnsiFilterOptions options) =>
      _updateSection(ansiSection(scope), {
        'filters': jsonEncode(options.toJson()),
      }, reportFailure: true);
  Future<List<AnsiCommandGroup>> loadAnsiGroups(
    String scope, {
    List<AnsiCommandGroup> fallback = defaultAnsiGroups,
  }) async {
    final text = await _load('groups', '', section: ansiSection(scope));
    if (text.isEmpty) return fallback;
    try {
      final groups = AnsiCommandGroup.parse(jsonDecode(text));
      final saved = await _load(
        'robotButtons',
        '',
        section: ansiSection(scope),
      );
      return saved == '1' ? groups : addAnsiRobotButtons(groups);
    } on FormatException {
      return fallback;
    }
  }

  Future<void> saveAnsiGroups(String scope, List<AnsiCommandGroup> groups) {
    final json = [for (final group in groups) group.toJson()];
    AnsiCommandGroup.parse(json);
    return _updateSection(ansiSection(scope), {
      'groups': jsonEncode(json),
      'robotButtons': '1',
    }, reportFailure: true);
  }

  Future<Map<String, String>> loadAnsiDirections(String scope) async {
    final raw = await _load('directions', '{}', section: ansiSection(scope));
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return {};
      return {
        for (final entry in data.entries)
          if (entry.key is String &&
              entry.value is String &&
              (entry.value as String).length <= 240 &&
              !ClientPreferences._hasControl(entry.value as String))
            entry.key as String: entry.value as String,
      };
    } on FormatException {
      return {};
    }
  }

  Future<void> saveAnsiDirections(
    String scope,
    Map<String, String> directions,
  ) => _updateSection(ansiSection(scope), {
    'directions': jsonEncode(directions),
  }, reportFailure: true);

  Future<Map<String, dynamic>> loadAnsiConnection() async {
    try {
      final decoded = jsonDecode(
        await _load('server', '{}', section: 'ansiConnection'),
      );
      return decoded is Map<String, dynamic> ? decoded : {};
    } on FormatException {
      return {};
    }
  }

  Future<void> saveAnsiConnection({
    required String host,
    required int port,
    required String encoding,
    required String lineEnding,
  }) => _updateSection('ansiConnection', {
    'server': jsonEncode({
      'mode': 'ansi',
      'host': host,
      'port': port,
      'encoding': encoding,
      'lineEnding': lineEnding,
    }),
  }, reportFailure: true);

  Future<List<Map<String, dynamic>>?> loadCharacterFolioTabs(
    String scope,
  ) async {
    final raw = await _load(
      'characterFolioTabs',
      '',
      section: ansiSection(scope),
    );
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return [
        for (final item in decoded)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } on FormatException {
      return null;
    }
  }

  Future<void> saveCharacterFolioTabs(
    String scope,
    List<Map<String, dynamic>>? tabs,
  ) => _updateSection(ansiSection(scope), {
    'characterFolioTabs': tabs == null ? '' : jsonEncode(tabs),
  }, reportFailure: true);

  Future<String?> loadCharacterFolioSect(String scope) async {
    final raw = await _load(
      'characterFolioSect',
      '',
      section: ansiSection(scope),
    );
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> saveCharacterFolioSect(String scope, String? sect) =>
      _updateSection(ansiSection(scope), {
        'characterFolioSect': sect?.trim() ?? '',
      }, reportFailure: true);

  Future<Map<String, dynamic>?> loadGpsUiConfig(String worldKey) async {
    final raw = await _load(
      'gpsUiConfig',
      '',
      section: ansiSection('gps:$worldKey'),
    );
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> saveGpsUiConfig(String worldKey, Map<String, dynamic> config) =>
      _updateSection(ansiSection('gps:$worldKey'), {
        'gpsUiConfig': jsonEncode(config),
      }, reportFailure: true);

  String ansiSection(String scope) =>
      'ansi_${sha256.convert(utf8.encode(scope))}';
}

class AnsiAdapterStorage {
  const AnsiAdapterStorage();

  Future<String?> realmBinding(CustomRealm realm, AnsiAdapterPackage adapter) {
    _checkRealm(realm, adapter);
    final prefs = ClientPreferences.instance;
    return prefs.loadAnsiAdapterBinding(prefs._realmScope(realm));
  }

  void _checkRealm(CustomRealm realm, AnsiAdapterPackage adapter) {
    if (realm.mode != 'ansi' ||
        realm.webSocket ||
        !adapter.profiles.contains(realm.profile)) {
      throw const FormatException('请选择适配包支持的 ANSI 文字区服');
    }
    if (realm.host.trim().isEmpty || realm.port < 1 || realm.port > 65535) {
      throw const FormatException('请填写有效的主机和端口');
    }
    if (adapter.connection != null &&
        !adapter.declaresEndpoint(realm.host, realm.port)) {
      throw const FormatException('主机或端口与适配包声明不符，请核对或移除待绑定的适配包');
    }
  }

  // 区服页只绑定规则，工作台读取包内默认菜单并优先使用已保存的分类。
  Future<void> bindRealm(
    CustomRealm realm,
    String source, {
    required bool autoLogin,
    required String? expectedBinding,
    required Map<String, String> expectedProfiles,
  }) async {
    final adapter = AnsiAdapterPackage.decode(source);
    _checkRealm(realm, adapter);
    final prefs = ClientPreferences.instance;
    final section = prefs.ansiSection(prefs._realmScope(realm));
    final digest = await _store(source);
    final previous = {
      'adapterBinding': expectedBinding ?? '',
      'adapterAutoLogin': await prefs._load(
        'adapterAutoLogin',
        '',
        section: section,
      ),
    };
    final next = {'adapterBinding': digest, 'adapterAutoLogin': '$autoLogin'};
    final profiles = await prefs.savedConnectionProfiles();
    final shared = profiles.where(
      (p) => CustomRealm.fromProfile(p).key == realm.key,
    );
    if (shared.length != expectedProfiles.length ||
        shared.any((p) => expectedProfiles[p.key] != p.profile)) {
      throw const FormatException('区服账号已变化，请返回列表重新选择区服。');
    }
    await prefs._updateSection(
      section,
      next,
      expected: previous,
      reportFailure: true,
    );
    try {
      await prefs.saveRealm(realm);
    } catch (_) {
      await prefs._updateSection(
        section,
        previous,
        expected: next,
        reportFailure: true,
      );
      rethrow;
    }
  }

  Future<AnsiAdapterPackage?> load(String scope, String profile) async {
    final prefs = ClientPreferences.instance;
    final digest = await prefs.loadAnsiAdapterBinding(scope);
    if (digest == null) return null;
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      throw const FormatException('适配包绑定散列格式无效');
    }
    final file = File(
      '${(await prefs.ansiAdapterDirectory).path}${Platform.pathSeparator}$digest.json',
    );
    if (!await file.exists() || await file.length() > maxAnsiAdapterBytes) {
      throw const FormatException('绑定的 ANSI 适配包缺失或超限');
    }
    final source = await file.readAsString();
    if (sha256.convert(utf8.encode(source)).toString() != digest) {
      throw const FormatException('绑定的 ANSI 适配包散列不匹配');
    }
    final adapter = AnsiAdapterPackage.decode(source);
    if (!adapter.profiles.contains(profile)) {
      throw const FormatException('适配包不支持当前 ANSI 区服');
    }
    return adapter;
  }

  Future<AnsiAdapterPackage> install(
    String scope,
    String profile,
    String source, {
    List<AnsiCommandGroup>? groups,
  }) async {
    final adapter = AnsiAdapterPackage.decode(source);
    if (!adapter.profiles.contains(profile)) {
      throw const FormatException('适配包不支持当前 ANSI 区服');
    }
    final prefs = ClientPreferences.instance;
    final baseline = await prefs._load(
      'groups',
      '',
      section: prefs.ansiSection(scope),
    );
    final binding = await prefs.loadAnsiAdapterBinding(scope);
    AnsiAdapterPackage? previous;
    try {
      previous = await load(scope, profile);
    } on FormatException {
      // 损坏旧包由此次完整预检后的导入修复。
    }
    final merged = adapter.mergeMenus(
      groups ??
          await prefs.loadAnsiGroups(
            scope,
            fallback: profile == 'xianlv'
                ? defaultAnsiGroups
                : commonAnsiGroups,
          ),
      previous: previous,
    );
    final digest = await _store(source);
    await prefs.saveAnsiAdapterConfiguration(
      scope,
      digest,
      merged,
      expected: {'groups': baseline, 'adapterBinding': binding ?? ''},
    );
    return adapter;
  }

  Future<String> _store(String source) async {
    final digest = sha256.convert(utf8.encode(source)).toString();
    final directory = await ClientPreferences.instance.ansiAdapterDirectory;
    await directory.create(recursive: true);
    final target = File(
      '${directory.path}${Platform.pathSeparator}$digest.json',
    );
    if (!await target.exists() ||
        await target.length() > maxAnsiAdapterBytes ||
        sha256.convert(await target.readAsBytes()).toString() != digest) {
      final temporary = File(
        '${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      try {
        await temporary.writeAsString(source, flush: true);
        await temporary.rename(target.path);
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    }
    return digest;
  }

  Future<void> uninstall(String scope) =>
      ClientPreferences.instance.saveAnsiAdapterBinding(scope, null);
}
