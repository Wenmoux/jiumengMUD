// [INPUT]: 入境草稿、待绑定适配包、ANSI 档案、固定端点与线路编码。
// [OUTPUT]: 角色直连列表、支持导入 JSON 的连接表单和选区后的账号表单。
// [POS]: Entry 的连接表单分部；沿用同一草稿和主题。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'entry.dart';

extension _EntryConnection on _EntryState {
  bool get _structuredEntry {
    final scheme = Uri.tryParse(host.text.trim())?.scheme;
    return connectionMode == GameConnectionMode.ansi &&
        {'ws', 'wss'}.contains(scheme);
  }

  void _selectProfile(AnsiProfile next) {
    final previous = ansiProfile;
    _customIdentityChanged();
    final previousStructured = _structuredEntry;
    final nextStructured =
        builtInAnsiConnections[next.name]?.protocol == 'evennia';
    if (previousStructured || nextStructured) {
      secret.clear();
      verification.clear();
      customReveal = false;
      realmName.clear();
      host.clear();
      port.clear();
      ansiAutoLogin = true;
      ansiEncoding = AnsiEncoding.auto;
    }
    ansiProfile = next;
    final preset = builtInAnsiConnections[next.name];
    if (preset == null) return;
    if (realmName.text.trim().isEmpty || realmName.text == previous.label) {
      realmName.text = next.label;
    }
    host.text = preset.protocol == 'evennia'
        ? preset.url ?? preset.host
        : preset.host;
    port.text = preset.port.toString();
    ansiEncoding = AnsiEncoding.values.firstWhere(
      (value) => value.name == preset.encoding,
      orElse: () => AnsiEncoding.auto,
    );
    ansiLineEnding = preset.lineEnding;
    ansiAutoLogin = preset.autoLogin;
  }

  void _openNewCustomForm() {
    _refresh(() {
      pendingRealmAdapter = null;
      realmName.clear();
      host.clear();
      port.clear();
      character.clear();
      secret.clear();
      verification.clear();
      connectionMode = GameConnectionMode.ansi;
      webSocket = false;
      ansiProfile = AnsiProfile.generic;
      ansiAutoLogin = true;
      ansiEncoding = AnsiEncoding.auto;
      ansiLineEnding = '\r\n';
      rememberCustom = true;
      restoredCustomSecret = false;
      customReveal = false;
      editingCustomKey = null;
      selectedServer = null;
      feedback = '';
      customFormOpen = true;
    });
  }

  Future<void> _connectSavedProfile(
    SavedConnectionProfile profile, {
    bool enableLogin = false,
  }) async {
    if (!enabled) return;
    _refresh(() {
      feedback = '';
      readingCustomForm = true;
    });
    try {
      await _restoreSavedProfile(profile, enableLogin);
    } finally {
      if (mounted) _refresh(() => readingCustomForm = false);
    }
  }

  Future<void> _restoreSavedProfile(
    SavedConnectionProfile profile,
    bool enableLogin,
  ) async {
    final loaded = await ClientPreferences.instance.loadCustomConnection(
      key: profile.key,
    );
    if (!mounted) return;
    if (loaded.isEmpty) {
      await _reloadSavedCustomProfiles();
      if (mounted) _refresh(() => feedback = '该区服记录已失效，请重新配置。');
      return;
    }
    if (enableLogin) loaded['autoLogin'] = true;
    _applyCustomConnectionData(loaded);
    final pwd = loaded['password'] as String? ?? '';
    final ver = loaded['verification'] as String? ?? '';
    if (pwd.isEmpty || profile.account.isEmpty) {
      _refresh(() {
        editingCustomKey = profile.key;
        customFormOpen = true;
        feedback = '此区服未保存口令，请输入口令后进入。';
      });
      return;
    }
    final mode = profile.mode == 'ansi'
        ? GameConnectionMode.ansi
        : GameConnectionMode.zj;
    final encoding =
        AnsiEncoding.values
            .where((e) => e.name == profile.encoding)
            .firstOrNull ??
        AnsiEncoding.auto;
    final adapter = AnsiProfile.fromId(profile.profile);
    try {
      await ClientPreferences.instance.saveCustomConnection(
        host: profile.host,
        port: profile.port,
        mode: profile.mode,
        webSocket: profile.webSocket,
        encoding: profile.encoding,
        lineEnding: profile.lineEnding,
        account: profile.account,
        password: pwd,
        verification: ver,
        remember: profile.remember,
        name: profile.name,
        profile: profile.profile,
        autoLogin: enableLogin || profile.autoLogin,
      );
    } on Object {
      /* 即使未更新最近记录仍可继续连接。 */
    }
    if (!mounted) return;
    await _reloadSavedCustomProfiles();
    if (!mounted) return;
    session.connectWithMode(
      (address: profile.host, port: profile.port),
      (account: profile.account, password: pwd, verification: ver),
      mode: mode,
      encoding: encoding,
      lineEnding: profile.lineEnding,
      profile: adapter,
      autoLogin: enableLogin || profile.autoLogin,
    );
  }

  Future<void> _editSavedProfile(SavedConnectionProfile profile) async {
    if (!enabled) return;
    _refresh(() => readingCustomForm = true);
    final loaded = await ClientPreferences.instance.loadCustomConnection(
      key: profile.key,
    );
    if (!mounted) return;
    _refresh(() {
      readingCustomForm = false;
      if (loaded.isNotEmpty) {
        _applyCustomConnectionData(loaded, editingKey: profile.key);
      } else {
        _applyCustomConnectionData({
          ...CustomRealm.fromProfile(profile).toJson(),
          'account': profile.account,
          'autoLogin': profile.autoLogin,
          'remember': profile.remember,
        }, editingKey: profile.key);
      }
      customReveal = false;
      feedback = '';
      customFormOpen = true;
    });
  }

  Future<void> _deleteSavedProfile(SavedConnectionProfile profile) async {
    if (!enabled) return;
    final display = defaultConnectionDisplayName(
      profile.name,
      profile.profile,
      profile.host,
    );
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除此区服记录？'),
        content: Text('将移除「$display (${profile.account})」的直连档案及本地口令。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await ClientPreferences.instance.deleteCustomConnection(profile.key);
    await _reloadSavedCustomProfiles();
  }

  String _profileBadge(SavedConnectionProfile p) {
    if (p.mode == 'zj') {
      return p.webSocket ? 'ZJ · WS' : 'ZJ · Telnet';
    }
    return AnsiProfile.badge(p.profile);
  }

  Widget _customSavedListView(double formWidth) {
    final cols = formWidth >= 430 ? 2 : 1;
    const gap = 10.0;
    final cardWidth = (formWidth - gap * (cols - 1)) / cols;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cinnabar = Jianghu.cinnabar(context);
    final gold = Jianghu.gold(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (idx, p) in savedCustomProfiles.indexed)
              SizedBox(
                width: cardWidth,
                child: _savedProfileCard(
                  p,
                  idx: idx,
                  dark: dark,
                  cinnabar: cinnabar,
                  gold: gold,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: Jianghu.wellDecoration(context, radius: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '已存 ${savedCustomProfiles.length} 处直连区服 · 点击名帖即可入境',
                  style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
                ),
              ),
              Text(
                '单页直达',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: dark ? gold : cinnabar,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _savedProfileCard(
    SavedConnectionProfile p, {
    required int idx,
    required bool dark,
    required Color cinnabar,
    required Color gold,
  }) {
    final title = defaultConnectionDisplayName(p.name, p.profile, p.host);
    final badge = _profileBadge(p);
    final accent = dark ? gold : cinnabar;
    return DecoratedBox(
      decoration: Jianghu.tileDecoration(
        context,
        selected: p.isLast,
        radius: 8,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('custom-realm-${p.key}'),
          onTap: enabled ? () => _connectSavedProfile(p) : null,
          child: CustomPaint(
            painter: _CustomCardWatermarkPainter(
              variant: idx % 3,
              color: accent.withValues(alpha: dark ? .14 : .12),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Row(
                    spacing: 6,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            fontFamilyFallback: Jianghu.serif,
                            color: Jianghu.ink(context),
                          ),
                        ),
                      ),
                      if (p.isLast)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: cinnabar,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '上次入境',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      _miniBadge(
                        context,
                        badge,
                        highlight: p.mode == 'zj'
                            ? cinnabar
                            : const Color(0xff2f6657),
                      ),
                      if (p.mode == 'ansi')
                        _miniBadge(
                          context,
                          p.encoding.toUpperCase(),
                          highlight: Jianghu.muted(context),
                        ),
                    ],
                  ),
                  Text(
                    '账号：${p.account.isEmpty ? '（未填）' : p.account}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Jianghu.ink(context),
                    ),
                  ),
                  Text(
                    '${p.host}${p.port == 0 ? '' : ':${p.port}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: Jianghu.muted(context),
                    ),
                  ),
                  Divider(
                    height: 6,
                    color: Jianghu.line(context).withValues(alpha: .65),
                  ),
                  Row(
                    children: [
                      if (p.mode == 'ansi' && !p.autoLogin)
                        InkWell(
                          key: ValueKey('enable-login-${p.key}'),
                          onTap: enabled
                              ? () => _connectSavedProfile(p, enableLogin: true)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Text(
                              '开启自动登录并进入',
                              style: TextStyle(fontSize: 11, color: accent),
                            ),
                          ),
                        )
                      else
                        Text(
                          '点击直连 →',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      const Spacer(),
                      InkWell(
                        key: ValueKey('custom-edit-${p.key}'),
                        onTap: enabled ? () => _editSavedProfile(p) : null,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          child: Text(
                            '编辑',
                            style: TextStyle(
                              fontSize: 11,
                              color: Jianghu.muted(context),
                            ),
                          ),
                        ),
                      ),
                      Text(
                        '·',
                        style: TextStyle(
                          fontSize: 11,
                          color: Jianghu.muted(context),
                        ),
                      ),
                      InkWell(
                        key: ValueKey('custom-delete-${p.key}'),
                        onTap: enabled ? () => _deleteSavedProfile(p) : null,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          child: Text(
                            '删除',
                            style: TextStyle(
                              fontSize: 11,
                              color: cinnabar.withValues(alpha: .85),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniBadge(
    BuildContext context,
    String label, {
    required Color highlight,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
    decoration: BoxDecoration(
      color: highlight.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: highlight,
      ),
    ),
  );

  List<Widget> _customFields(double formWidth) {
    final twoCol = formWidth >= 420;
    final pending = pendingRealmAdapter?.adapter;
    final protocolField = _labeledControl(
      '连接协议',
      SegmentedButton<GameConnectionMode>(
        style: SegmentedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        segments: const [
          ButtonSegment(value: GameConnectionMode.zj, label: Text('ZJ')),
          ButtonSegment(value: GameConnectionMode.ansi, label: Text('ANSI')),
        ],
        selected: {connectionMode},
        onSelectionChanged: enabled && pending == null
            ? (value) => _refresh(() {
                if (_structuredEntry && value.first != connectionMode) {
                  _selectProfile(AnsiProfile.generic);
                }
                _customIdentityChanged();
                connectionMode = value.first;
                if (connectionMode == GameConnectionMode.ansi)
                  webSocket = false;
              })
            : null,
      ),
    );

    final profileOptions =
        <AnsiProfile>{
          ...AnsiProfile.values,
          ...builtInAnsiProfiles,
          ansiProfile,
          if (pending != null)
            for (final id in pending.profiles) AnsiProfile.fromId(id),
        }.where((profile) {
          return pending == null ||
              pending.profiles.contains(profile.name) ||
              profile == ansiProfile;
        }).toList();

    final adapterOrTransport = connectionMode == GameConnectionMode.ansi
        ? _labeledControl(
            '区服适配',
            _compactDropdown<AnsiProfile>(
              dropdownKey: ValueKey(ansiProfile),
              value: ansiProfile,
              items: [
                for (final profile in profileOptions)
                  DropdownMenuItem(value: profile, child: Text(profile.label)),
              ],
              onChanged: enabled
                  ? (value) => _refresh(() {
                      if (value == null || value == ansiProfile) return;
                      if (pending == null) {
                        _selectProfile(value);
                      } else {
                        ansiProfile = value;
                      }
                    })
                  : null,
            ),
          )
        : _labeledControl(
            '传输方式',
            SegmentedButton<bool>(
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              segments: const [
                ButtonSegment(value: false, label: Text('Telnet')),
                ButtonSegment(value: true, label: Text('WebSocket')),
              ],
              selected: {webSocket},
              onSelectionChanged: enabled
                  ? (value) => _refresh(() {
                      _customIdentityChanged();
                      webSocket = value.first;
                      host.clear();
                    })
                  : null,
            ),
          );

    final nameField = _compactTextField(
      '区服名称（备注，选填）',
      realmName,
      fieldKey: '区服名称',
      hint: '例如 我的区服 / server.example.com',
      optional: true,
    );

    final accountField = _compactTextField(
      '角色账号',
      character,
      fieldKey: '角色账号',
      hint: '请填写角色账号',
      onChanged: (_) => _customIdentityChanged(),
    );

    final hostField = _compactTextField(
      webSocket ? 'WebSocket 地址' : '区服主机',
      host,
      fieldKey: webSocket ? 'WebSocket 地址' : '区服主机',
      readOnly: _structuredEntry,
      hint: webSocket ? 'ws:// 或 wss:// 地址' : '主机域名或 IP',
      keyboardType: TextInputType.url,
      onChanged: (_) => _customIdentityChanged(),
      validator: (value) {
        final input = value?.trim() ?? '';
        if (webSocket || _structuredEntry) {
          final uri = Uri.tryParse(input);
          if (uri == null ||
              !{'ws', 'wss'}.contains(uri.scheme) ||
              uri.host.isEmpty ||
              uri.userInfo.isNotEmpty) {
            return '请输入有效的 WebSocket 地址';
          }
        } else if (input.isEmpty || RegExp(r'[\s/\\]').hasMatch(input)) {
          return '请输入有效的主机名';
        }
        return null;
      },
    );

    final portField = _compactTextField(
      '端口',
      port,
      fieldKey: '端口',
      readOnly: _structuredEntry,
      hint: '8081',
      keyboardType: TextInputType.number,
      onChanged: (_) => _customIdentityChanged(),
      validator: (value) {
        final number = int.tryParse(value?.trim() ?? '');
        return number == null || number < 1 || number > 65535
            ? '端口须为 1–65535'
            : null;
      },
    );

    final secretField = _compactTextField(
      '口令',
      secret,
      fieldKey: '口令',
      hint: '请输入口令',
      obscure: !customReveal,
      suffix: IconButton(
        tooltip: customReveal ? '隐藏口令' : '显示口令',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        onPressed: enabled
            ? () => _refresh(() => customReveal = !customReveal)
            : null,
        icon: Icon(
          customReveal
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
          size: 16,
        ),
      ),
    );

    final trailingCol = _structuredEntry
        ? _labeledControl(
            '连接线路',
            Text('${Uri.parse(host.text.trim()).scheme.toUpperCase()} · UTF-8'),
          )
        : connectionMode == GameConnectionMode.zj
        ? _compactTextField(
            'ZJ 校验串',
            verification,
            fieldKey: 'ZJ 校验串',
            hint: '请填写校验串',
            obscure: true,
            onSubmitted: (_) => submit(),
          )
        : Row(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _labeledControl(
                  '文字编码',
                  _compactDropdown<AnsiEncoding>(
                    dropdownKey: ValueKey(ansiEncoding),
                    value: ansiEncoding,
                    items: const [
                      DropdownMenuItem(
                        value: AnsiEncoding.auto,
                        child: Text('自动（推荐）', overflow: TextOverflow.ellipsis),
                      ),
                      DropdownMenuItem(
                        value: AnsiEncoding.utf8,
                        child: Text('UTF-8'),
                      ),
                      DropdownMenuItem(
                        value: AnsiEncoding.gbk,
                        child: Text('GBK'),
                      ),
                      DropdownMenuItem(
                        value: AnsiEncoding.latin1,
                        child: Text('Latin-1'),
                      ),
                    ],
                    onChanged: enabled
                        ? (value) => _refresh(
                            () => ansiEncoding = value ?? AnsiEncoding.auto,
                          )
                        : null,
                  ),
                ),
              ),
              Expanded(
                child: _labeledControl(
                  '命令换行',
                  _compactDropdown<String>(
                    dropdownKey: ValueKey(ansiLineEnding),
                    value: ansiLineEnding,
                    items: const [
                      DropdownMenuItem(
                        value: '\r\n',
                        child: Text(
                          'CRLF（推荐）',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(value: '\n', child: Text('LF')),
                      DropdownMenuItem(value: '\r', child: Text('CR')),
                    ],
                    onChanged: enabled
                        ? (value) =>
                              _refresh(() => ansiLineEnding = value ?? '\r\n')
                        : null,
                  ),
                ),
              ),
            ],
          );

    return [
      if (pending != null) ...[
        _adapterDraft(pending),
        const SizedBox(height: 8),
      ],
      if (selectedServer case final realm?) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(realm.label),
          subtitle: Text(_serverSummary(realm)),
          trailing: TextButton(
            onPressed: enabled ? _chooseServer : null,
            child: const Text('换区服'),
          ),
        ),
        accountField,
        const SizedBox(height: 10),
        secretField,
        if (connectionMode == GameConnectionMode.zj) trailingCol,
      ] else if (twoCol) ...[
        Row(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: protocolField),
            Expanded(child: adapterOrTransport),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: nameField),
            Expanded(child: accountField),
          ],
        ),
        const SizedBox(height: 8),
        if (webSocket)
          hostField
        else
          Row(
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 7, child: hostField),
              Expanded(flex: 3, child: portField),
            ],
          ),
        const SizedBox(height: 8),
        Row(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: secretField),
            Expanded(child: trailingCol),
          ],
        ),
      ] else ...[
        protocolField,
        const SizedBox(height: 7),
        adapterOrTransport,
        const SizedBox(height: 7),
        nameField,
        const SizedBox(height: 7),
        if (webSocket)
          hostField
        else
          Row(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 7, child: hostField),
              Expanded(flex: 3, child: portField),
            ],
          ),
        const SizedBox(height: 7),
        Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: accountField),
            Expanded(child: secretField),
          ],
        ),
        const SizedBox(height: 7),
        trailingCol,
      ],
      if (selectedServer == null && editingCustomKey == null)
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            _adapterImportButton(),
            TextButton.icon(
              onPressed: enabled ? _saveServerOnly : null,
              icon: const Icon(Icons.dns_outlined, size: 16),
              label: const Text('只保存服务器'),
            ),
          ],
        ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: Jianghu.wellDecoration(context, radius: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                InkWell(
                  onTap: enabled
                      ? () => _refresh(() => rememberCustom = !rememberCustom)
                      : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: Checkbox(
                          value: rememberCustom,
                          onChanged: enabled
                              ? (v) =>
                                    _refresh(() => rememberCustom = v ?? false)
                              : null,
                        ),
                      ),
                      const Text('记住此区服账号密码', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
                if (connectionMode == GameConnectionMode.ansi &&
                    !_structuredEntry)
                  InkWell(
                    onTap: enabled
                        ? () => _refresh(() => ansiAutoLogin = !ansiAutoLogin)
                        : null,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        const Text(
                          '按登录提示提交已填账号',
                          style: TextStyle(fontSize: 12),
                        ),
                        SizedBox(
                          height: 24,
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: Switch(
                              value: ansiAutoLogin,
                              onChanged: enabled
                                  ? (v) => _refresh(() => ansiAutoLogin = v)
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (connectionMode == GameConnectionMode.ansi)
              Text(
                _structuredEntry
                    ? '通过结构化 WebSocket 线路登录，首次创角可在入境后按提示操作。'
                    : ansiAutoLogin
                    ? '匹配区服登录提示后自动提交账号和口令，其余问询在终端输入。'
                    : '连接后在终端按提示手动输入。',
                style: TextStyle(fontSize: 10.5, color: Jianghu.muted(context)),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
    ];
  }

  Widget _labeledControl(String label, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Jianghu.muted(context),
            letterSpacing: 0.6,
          ),
        ),
      ),
      child,
    ],
  );

  Widget _compactDropdown<T>({
    Key? dropdownKey,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
  }) => DropdownButtonFormField<T>(
    key: dropdownKey,
    initialValue: value,
    isExpanded: true,
    items: items,
    onChanged: onChanged,
    style: (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
        .copyWith(fontSize: 12.5, color: Jianghu.ink(context)),
    decoration: InputDecoration(
      isDense: true,
      filled: true,
      fillColor: Jianghu.well(context),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: Jianghu.cinnabar(context), width: 1.3),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
    ),
  );

  Widget _compactTextField(
    String label,
    TextEditingController controller, {
    required String fieldKey,
    required String hint,
    bool optional = false,
    bool obscure = false,
    bool readOnly = false,
    Widget? suffix,
    TextInputType? keyboardType,
    FormFieldValidator<String>? validator,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) => _labeledControl(
    label,
    TextFormField(
      key: ValueKey(fieldKey),
      controller: controller,
      enabled: enabled,
      readOnly: readOnly,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: keyboardType,
      textInputAction: onSubmitted == null
          ? TextInputAction.next
          : TextInputAction.done,
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 12, color: Jianghu.muted(context)),
        suffixIcon: suffix,
        isDense: true,
        filled: true,
        fillColor: Jianghu.well(context),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: Jianghu.cinnabar(context), width: 1.3),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
      ),
      validator:
          validator ??
          (optional
              ? null
              : (v) => !savingServerOnly && _invalid(v ?? '')
                    ? '请填写有效的$label'
                    : null),
    ),
  );
}

class _CustomCardWatermarkPainter extends CustomPainter {
  const _CustomCardWatermarkPainter({
    required this.variant,
    required this.color,
  });

  final int variant;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final path = Path();
    final w = size.width;
    final h = size.height;
    switch (variant) {
      case 0: // 剑影
        path
          ..moveTo(w - 14, h - 46)
          ..lineTo(w - 36, h - 14)
          ..moveTo(w - 38, h - 24)
          ..lineTo(w - 28, h - 16);
      case 1: // 翠竹
        path
          ..moveTo(w - 18, h - 8)
          ..quadraticBezierTo(w - 15, h - 28, w - 10, h - 46)
          ..moveTo(w - 15, h - 26)
          ..quadraticBezierTo(w - 6, h - 30, w - 3, h - 27)
          ..moveTo(w - 13, h - 36)
          ..quadraticBezierTo(w - 24, h - 40, w - 28, h - 37);
      default: // 祥云
        path
          ..moveTo(w - 44, h - 18)
          ..quadraticBezierTo(w - 32, h - 28, w - 20, h - 20)
          ..quadraticBezierTo(w - 10, h - 14, w - 4, h - 24);
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_CustomCardWatermarkPainter old) =>
      old.variant != variant || old.color != color;
}
