// [INPUT]: 服务器名册、JSON 适配包、连接草稿与角色直连档案。
// [OUTPUT]: 选区、连接预填、空白角色表单、入境指令预览与端点适配包绑定。
// [POS]: 入境页选区分部。账号和口令仅由角色表单填写。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'entry.dart';

extension _CustomRealmSelection on _EntryState {
  String _importProfile(AnsiAdapterPackage adapter) {
    final profiles = adapter.profiles;
    if (adapter.declaresEndpoint(fengyunHost, fengyunPort) &&
        profiles.contains(AnsiProfile.fengyun.name)) {
      return AnsiProfile.fengyun.name;
    }
    return profiles.contains(AnsiProfile.generic.name)
        ? AnsiProfile.generic.name
        : profiles.first;
  }

  Future<void> _importRealmAdapter() async {
    if (!enabled || !customProfilesReady || editingCustomKey != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _refresh(() => readingCustomForm = true);
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'JSON',
            extensions: ['json'],
            mimeTypes: ['application/json'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > maxAnsiAdapterBytes) {
        throw const FormatException('适配包超过 4 MiB');
      }
      final source = await file.readAsString();
      final adapter = AnsiAdapterPackage.decode(source);
      if (!mounted || page != _Page.custom || editingCustomKey != null) return;
      final preset = adapter.connection;
      _refresh(() {
        _applyCustomConnectionData({
          'name': preset?.name ?? adapter.name,
          'host': preset?.host ?? '',
          'port': preset?.port,
          'mode': preset?.protocol ?? GameConnectionMode.ansi.name,
          'encoding': preset?.encoding ?? AnsiEncoding.auto.name,
          'lineEnding': preset?.lineEnding,
          'autoLogin': preset?.autoLogin ?? true,
          'profile': _importProfile(adapter),
          'remember': rememberCustom,
        });
        pendingRealmAdapter = (adapter: adapter, source: source);
        selectedServer = null;
        customFormOpen = true;
        customReveal = false;
        feedback = '';
      });
    } on FormatException catch (error) {
      if (mounted) _refresh(() => feedback = '适配包读取失败：${error.message}');
    } catch (_) {
      if (mounted) _refresh(() => feedback = '无法读取适配包，请选择 UTF-8 JSON 文件。');
    } finally {
      if (mounted) _refresh(() => readingCustomForm = false);
    }
  }

  Widget _adapterImportButton() => TextButton.icon(
    key: const ValueKey('custom-import-adapter'),
    onPressed: enabled && customProfilesReady ? _importRealmAdapter : null,
    icon: const Icon(Icons.file_open_outlined, size: 16),
    label: const Text('导入适配包'),
  );

  String _connectCommandPreview(AnsiAdapterPackage adapter) {
    final commands = (adapter.json['connectCommands'] as List?)?.cast<String>();
    if (commands == null || commands.isEmpty) return '';
    return [
      '每次入境后将依次自动执行以下 ${commands.length} 条指令',
      for (final (index, command) in commands.indexed) '${index + 1}. $command',
    ].join('\n');
  }

  Widget _adapterDraft(AnsiAdapterPackage adapter) {
    final preview = _connectCommandPreview(adapter);
    final summary = adapter.connection == null
        ? '${adapter.name} · 请手填主机和端口，保存时绑定'
        : '${adapter.name} · 保存时绑定此区服';
    return Container(
      decoration: Jianghu.wellDecoration(context, radius: 7),
      padding: const EdgeInsets.only(left: 10, top: 5, bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                preview.isEmpty ? summary : '$summary\n$preview',
                style: TextStyle(fontSize: 12, color: Jianghu.ink(context)),
              ),
            ),
          ),
          IconButton(
            tooltip: '取消待绑定，保留表单',
            icon: const Icon(Icons.close, size: 16),
            onPressed: enabled
                ? () => _refresh(() {
                    pendingRealmAdapter = null;
                    feedback = '';
                  })
                : null,
          ),
        ],
      ),
    );
  }

  Future<bool> _saveRealmDraft(CustomRealm realm, {String? accountKey}) async {
    final draft = pendingRealmAdapter;
    final prefs = ClientPreferences.instance;
    final newAccount = accountKey != null && accountKey != editingCustomKey;
    final profiles = draft != null || newAccount
        ? await prefs.savedConnectionProfiles()
        : savedCustomProfiles;
    if (!mounted) return false;
    if (newAccount && profiles.any((p) => p.key == accountKey)) {
      throw FormatException(
        draft == null ? '该区服已有此账号，请从已存账号进入编辑。' : '该区服已有此账号，请选择「只保存服务器」绑定适配包。',
      );
    }
    if (draft == null) {
      await prefs.saveRealm(realm);
      return true;
    }
    const storage = AnsiAdapterStorage();
    final binding = await storage.realmBinding(realm, draft.adapter);
    if (!mounted) return false;
    final shared = {
      for (final profile in profiles)
        if (CustomRealm.fromProfile(profile).key == realm.key)
          profile.key: profile.profile,
    };
    if (!shared.values.every(draft.adapter.profiles.contains)) {
      throw const FormatException('适配包与此端点已有账号的区服档案不兼容，请核对区服。');
    }
    final preview = _connectCommandPreview(draft.adapter);
    final existing =
        binding != null ||
        shared.isNotEmpty ||
        servers.any((s) => s.key == realm.key);
    if (existing) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(existing ? '更新已有区服？' : '确认入境指令'),
          content: Text(
            [
              '「${draft.adapter.name}」\n${realm.host}:${realm.port}',
              if (existing) '保存将更新区服名册。此端点的所有账号共用该适配包，已保存的自定义分类优先。',
              if (preview.isNotEmpty) preview,
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保存并绑定'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true || pendingRealmAdapter != draft) {
        return false;
      }
    }
    await storage.bindRealm(
      realm,
      draft.source,
      expectedProfiles: shared,
      autoLogin: ansiAutoLogin,
      expectedBinding: binding,
    );
    pendingRealmAdapter = null;
    return true;
  }

  CustomRealm _currentServer() => CustomRealm(
    name: realmName.text.trim(),
    host: host.text.trim(),
    port: webSocket ? 0 : int.parse(port.text.trim()),
    mode: connectionMode.name,
    webSocket: webSocket,
    encoding: ansiEncoding.name,
    profile: ansiProfile.name,
    lineEnding: ansiLineEnding,
  );

  void _chooseServer() {
    _refresh(() {
      pendingRealmAdapter = null;
      selectedServer = null;
      editingCustomKey = null;
      selectingServer = true;
      customFormOpen = false;
      feedback = '';
      secret.clear();
      verification.clear();
      character.clear();
      customReveal = restoredCustomSecret = false;
    });
  }

  Future<void> _useServer(CustomRealm realm) async {
    if (!enabled) return;
    _refresh(() => readingCustomForm = true);
    try {
      final autoLogin = await ClientPreferences.instance.realmAutoLogin(realm);
      if (!mounted) return;
      _refresh(() {
        _applyCustomConnectionData({
          ...realm.toJson(),
          'remember': true,
          'autoLogin': autoLogin,
        });
        selectedServer = realm;
        customReveal = false;
        customFormOpen = true;
        feedback = '';
      });
    } finally {
      if (mounted) _refresh(() => readingCustomForm = false);
    }
  }

  Future<void> _saveServerOnly() async {
    if (!enabled) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final state = form.currentState!;
    savingServerOnly = true;
    final valid = state.validate();
    savingServerOnly = false;
    if (!valid) return;
    _refresh(() => savingConnection = true);
    try {
      if (!await _saveRealmDraft(_currentServer())) return;
      await _reloadSavedCustomProfiles();
      if (mounted) _chooseServer();
    } on FormatException catch (error) {
      if (mounted) _refresh(() => feedback = error.message);
    } catch (_) {
      if (mounted) _refresh(() => feedback = '区服保存失败，请检查地址与端口。');
    } finally {
      if (mounted) _refresh(() => savingConnection = false);
    }
  }

  String _serverSummary(CustomRealm server) => [
    if (server.profile == AnsiProfile.fantatopia.name)
      'WSS'
    else
      server.mode.toUpperCase(),
    if (server.name.isNotEmpty) server.host,
    if (server.port > 0) '${server.port}',
  ].join(' · ');

  Widget _customDirectory(double width) {
    if (!selectingServer) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextButton.icon(
            onPressed: enabled ? _chooseServer : null,
            icon: const Icon(Icons.person_add_alt_outlined, size: 18),
            label: const Text('选区添加账号'),
          ),
          _customSavedListView(width),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final realm in servers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DecoratedBox(
              decoration: Jianghu.tileDecoration(context),
              child: Material(
                color: Colors.transparent,
                child: ListTile(
                  key: ValueKey(('server', realm.key)),
                  enabled: enabled,
                  onTap: () => _useServer(realm),
                  leading: Icon(
                    Icons.dns_outlined,
                    color: Jianghu.gold(context),
                  ),
                  title: Text(
                    realm.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    _serverSummary(realm),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing:
                      savedCustomProfiles.any(
                        (p) => CustomRealm.fromProfile(p).key == realm.key,
                      )
                      ? const Icon(Icons.chevron_right)
                      : IconButton(
                          tooltip: '移除区服',
                          onPressed: enabled
                              ? () async {
                                  await ClientPreferences.instance.saveRealm(
                                    realm,
                                    remove: true,
                                  );
                                  await _reloadSavedCustomProfiles();
                                  if (mounted && !hasServers) {
                                    _openNewCustomForm();
                                  }
                                }
                              : null,
                          icon: const Icon(Icons.delete_outline),
                        ),
                ),
              ),
            ),
          ),
        if (savedCustomProfiles.isNotEmpty)
          TextButton(
            onPressed: enabled
                ? () => _refresh(() => selectingServer = false)
                : null,
            child: const Text('已存账号'),
          ),
      ],
    );
  }
}
