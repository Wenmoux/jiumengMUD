// [INPUT]: 服务器名册、连接草稿、幻想國度线路与角色直连档案。
// [OUTPUT]: 选区、新账号空表单和单独保存服务器。
// [POS]: 入境页选区分部。账号和口令仅由角色表单填写。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'entry.dart';

extension _CustomRealmSelection on _EntryState {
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

  void _useServer(CustomRealm realm) => _refresh(() {
    _applyCustomConnectionData({
      ...realm.toJson(),
      'remember': true,
      'autoLogin': true,
    });
    selectedServer = realm;
    customReveal = false;
    customFormOpen = true;
    feedback = '';
  });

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
      await ClientPreferences.instance.saveRealm(_currentServer());
      await _reloadSavedCustomProfiles();
      if (mounted) _chooseServer();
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
