/*
 * [INPUT]: 内置与用户区服配置、统一色板、连接与配置回调。
 * [OUTPUT]: 旧梦登录、注册、区服选择与自定义配置入口。
 * [POS]: V2 工作区前置门户，不保存账号口令，不参与协议解析。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class MudRealmPortal extends StatefulWidget {
  const MudRealmPortal({
    super.key,
    required this.profiles,
    required this.palette,
    required this.onEnter,
    required this.onDemo,
    required this.onImportProfile,
    required this.onAccountLogin,
    required this.onAccountPage,
    required this.onAccountRegister,
    required this.onLoadRememberedAccount,
    required this.onSaveRememberedAccount,
    required this.onSaveProfile,
    required this.onDeleteProfile,
    this.onToggleTheme,
  });

  final List<MudServerProfile> profiles;
  final MudChromePalette palette;
  final Future<void> Function(
    MudServerProfile profile,
    MudRealmCredentials credentials,
  )
  onEnter;
  final Future<void> Function() onDemo;
  final Future<String?> Function(String jsonText) onImportProfile;
  final Future<List<MudServerProfile>> Function(String account, String passcode)
  onAccountLogin;
  final Future<List<MudServerProfile>> Function(
    String account,
    String passcode,
    int page,
  )
  onAccountPage;
  final Future<void> Function({
    required String account,
    required String passcode,
    required String phone,
    required String email,
  })
  onAccountRegister;
  final Future<MudRememberedAccount> Function() onLoadRememberedAccount;
  final Future<void> Function({
    required String account,
    required String passcode,
    required bool remember,
  })
  onSaveRememberedAccount;
  final ValueChanged<MudServerProfile> onSaveProfile;
  final ValueChanged<String> onDeleteProfile;
  final VoidCallback? onToggleTheme;

  @override
  State<MudRealmPortal> createState() => _MudRealmPortalState();
}

class _MudRealmPortalState extends State<MudRealmPortal> {
  MudServerProfile? _selected;
  var _register = false;
  // 旧梦首页复用旧版 Entry 状态机。启动时显示账号登录卡，
  // 登录成功后切换为账号区服名册，直接连接与自定义配置从同一页切换。
  var _accountCenter = true;
  var _directDirectory = false;
  var _accountRosterVisible = false;
  var _accountRosterIsRemote = false;
  var _rememberAccount = false;
  var _revealPasscode = false;
  var _search = '';
  var _busy = false;
  String? _error;
  List<MudServerProfile> _accountProfiles = const [];
  var _accountPage = 1;
  var _accountLastPage = false;
  var _customFormOpen = false;
  MudServerProfile? _editingProfile;
  final _account = TextEditingController();
  final _passcode = TextEditingController();
  final _confirmation = TextEditingController();
  final _verify = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _realmName = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _path = TextEditingController();
  final _character = TextEditingController();
  final _secret = TextEditingController();
  final _lineEnding = TextEditingController(text: '\r\n');
  var _customProtocol = MudProtocol.ansi;
  var _customEncoding = MudEncoding.auto;
  var _customTransport = MudTransportKind.tcp;
  var _customTls = false;
  var _customAutoLogin = true;
  var _customRemember = true;

  @override
  void initState() {
    super.initState();
    _selected = widget.profiles.isEmpty ? null : widget.profiles.first;
    unawaited(_restoreRememberedAccount());
  }

  @override
  void didUpdateWidget(covariant MudRealmPortal oldWidget) {
    super.didUpdateWidget(oldWidget);
    final source = _accountRosterVisible ? _accountProfiles : widget.profiles;
    if (_selected == null ||
        !source.any((profile) => profile.id == _selected!.id)) {
      _selected = source.isEmpty ? null : source.first;
    }
  }

  @override
  void dispose() {
    _account.dispose();
    _passcode.dispose();
    _confirmation.dispose();
    _verify.dispose();
    _phone.dispose();
    _email.dispose();
    _realmName.dispose();
    _host.dispose();
    _port.dispose();
    _path.dispose();
    _character.dispose();
    _secret.dispose();
    _lineEnding.dispose();
    super.dispose();
  }

  List<MudServerProfile> get _visibleProfiles {
    final source = _accountRosterVisible
        ? _accountProfiles
        : _directDirectory
        ? [
            for (final profile in widget.profiles)
              if (profile.metadata['custom'] == true ||
                  profile.metadata['endpointRequired'] == true)
                profile,
          ]
        : widget.profiles;
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return source;
    return [
      for (final profile in source)
        if ('${profile.name} ${profile.id} ${profile.metadata['description'] ?? ''}'
            .toLowerCase()
            .contains(query))
          profile,
    ];
  }

  Future<void> _loginAccount() async {
    if (_busy) return;
    if (!_validateAccountForm(register: false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final profiles = await widget.onAccountLogin(
        _account.text.trim(),
        _passcode.text,
      );
      if (!mounted) return;
      await widget.onSaveRememberedAccount(
        account: _account.text.trim(),
        passcode: _passcode.text,
        remember: _rememberAccount,
      );
      setState(() {
        _accountProfiles = profiles;
        _accountRosterVisible = true;
        _accountRosterIsRemote = true;
        _accountPage = 1;
        _accountLastPage = profiles.isEmpty;
        _selected = profiles.isEmpty ? null : profiles.first;
        _register = false;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAccountPage(int page) async {
    if (_busy || page < 1 || !_accountRosterIsRemote) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final profiles = await widget.onAccountPage(
        _account.text.trim(),
        _passcode.text,
        page,
      );
      if (!mounted) return;
      setState(() {
        _accountProfiles = profiles;
        _accountRosterVisible = true;
        _accountRosterIsRemote = true;
        _accountPage = page;
        _accountLastPage = false;
        _selected = profiles.isEmpty ? null : profiles.first;
      });
    } catch (error) {
      if (!mounted) return;
      if ('$error'.contains('最后一页')) {
        setState(() => _accountLastPage = true);
      } else {
        setState(() => _error = '$error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _registerAccount() async {
    if (_busy) return;
    if (!_validateAccountForm(register: true)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onAccountRegister(
        account: _account.text.trim(),
        passcode: _passcode.text,
        phone: _phone.text.trim(),
        email: _email.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _register = false;
        _error = '注册成功，请使用新账号登录。';
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _validateAccountForm({required bool register}) {
    final account = _account.text.trim();
    final passcode = _passcode.text;
    String? error;
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9]{3,11}$').hasMatch(account)) {
      error = '账号须为字母开头的 4–12 位字母或数字。';
    } else if (passcode.isEmpty || passcode.contains(RegExp(r'[║\r\n\x00]'))) {
      error = '请填写有效的密码。';
    } else if (register && (passcode.length < 6 || passcode.length > 15)) {
      error = '注册密码须为 6–15 位。';
    } else if (register && _confirmation.text != passcode) {
      error = '两次输入的密码不一致。';
    } else if (register && !RegExp(r'^\d{11}$').hasMatch(_phone.text.trim())) {
      error = '请输入 11 位手机号。';
    } else if (register &&
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) {
      error = '请输入有效的邮箱。';
    }
    if (error == null) return true;
    setState(() => _error = error);
    return false;
  }

  Future<void> _enter() async {
    final profile = _selected;
    if (profile == null || _busy) return;
    final stored = await loadMudRememberedRealm(profile.id);
    final profileAccount = stored.account.isNotEmpty
        ? stored.account
        : '${profile.metadata['account'] ?? ''}'.trim();
    final profilePasscode = stored.passcode.isNotEmpty
        ? stored.passcode
        : '${profile.metadata['passcode'] ?? ''}';
    final account = _account.text.trim().isEmpty
        ? profileAccount
        : _account.text.trim();
    final passcode = _passcode.text.isEmpty ? profilePasscode : _passcode.text;
    final verify = _verify.text.trim().isEmpty
        ? stored.verify.isNotEmpty
              ? stored.verify
              : '${profile.metadata['verification'] ?? ''}'
        : _verify.text.trim();
    final auth = '${profile.metadata['auth'] ?? ''}'.toLowerCase();
    final needsZj = auth == 'zj' || profile.protocol == MudProtocol.zj;
    if (needsZj && verify.isEmpty && (account.isEmpty || passcode.isEmpty)) {
      setState(() => _error = 'ZJ 区服需要校验串，或同时填写角色账号和口令。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSaveRememberedAccount(
        account: account,
        passcode: passcode,
        remember: _rememberAccount,
      );
      await widget.onEnter(
        profile,
        MudRealmCredentials(
          account: account,
          passcode: passcode,
          verify: verify,
          register: _register,
          realmKey: '${profile.metadata['realmKey'] ?? ''}',
          accountEmail: '${profile.metadata['accountEmail'] ?? ''}',
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreRememberedAccount() async {
    final saved = await widget.onLoadRememberedAccount();
    if (!mounted || saved.account.isEmpty) return;
    setState(() {
      _account.text = saved.account;
      _passcode.text = saved.passcode;
      _rememberAccount = saved.remember;
    });
  }

  Future<void> _openCustomForm([MudServerProfile? profile]) async {
    _editingProfile = profile;
    _customFormOpen = true;
    if (profile == null) {
      _realmName.clear();
      _host.clear();
      _port.clear();
      _path.clear();
      _character.clear();
      _secret.clear();
      _verify.clear();
      _customProtocol = MudProtocol.ansi;
      _customEncoding = MudEncoding.auto;
      _customTransport = MudTransportKind.tcp;
      _customTls = false;
      _customAutoLogin = true;
      _customRemember = true;
    } else {
      final stored = await loadMudRememberedRealm(profile.id);
      if (!mounted) return;
      _realmName.text = profile.name;
      _host.text = profile.endpoint.host;
      _port.text = '${profile.endpoint.port}';
      _path.text = profile.endpoint.path;
      _customTls = profile.endpoint.tls;
      _character.text = stored.account.isNotEmpty
          ? stored.account
          : '${profile.metadata['account'] ?? ''}';
      _secret.text = stored.passcode.isNotEmpty
          ? stored.passcode
          : '${profile.metadata['passcode'] ?? ''}';
      _verify.text = stored.verify.isNotEmpty
          ? stored.verify
          : '${profile.metadata['verification'] ?? ''}';
      _customProtocol = profile.protocol;
      _customEncoding = profile.encoding;
      _customTransport = profile.transport;
      _customAutoLogin = profile.metadata['autoLogin'] != false;
      _customRemember = profile.metadata['remember'] != false;
    }
    setState(() {});
  }

  void _closeCustomForm() {
    setState(() {
      _customFormOpen = false;
      _editingProfile = null;
      _error = null;
    });
  }

  void _openCustomEntry() {
    setState(() {
      _accountCenter = false;
      _directDirectory = true;
      _accountRosterVisible = false;
      _accountRosterIsRemote = false;
      _register = false;
      _accountProfiles = const [];
      _selected = null;
      _error = null;
      _customFormOpen = true;
      _editingProfile = null;
      _realmName.clear();
      _host.clear();
      _port.clear();
      _path.clear();
      _character.clear();
      _secret.clear();
      _verify.clear();
      _customProtocol = MudProtocol.ansi;
      _customEncoding = MudEncoding.auto;
      _customTransport = MudTransportKind.tcp;
      _customTls = false;
      _customAutoLogin = true;
      _customRemember = true;
    });
  }

  void _openDirectDirectory() {
    setState(() {
      _accountCenter = false;
      _directDirectory = false;
      _accountRosterVisible = true;
      _accountRosterIsRemote = false;
      _customFormOpen = false;
      _register = false;
      _accountProfiles = List.unmodifiable(widget.profiles);
      _selected = _accountProfiles.isEmpty ? null : _accountProfiles.first;
      _error = null;
    });
  }

  Future<void> _saveCustomProfile({bool enterAfterSave = true}) async {
    final name = _realmName.text.trim();
    final endpoint = _customEndpoint();
    final host = endpoint.host;
    final port = endpoint.port;
    if (name.isEmpty || host.isEmpty || port < 1 || port > 65535) {
      setState(() => _error = '请填写区服名称、主机和 1–65535 端口。');
      return;
    }
    final existing = _editingProfile;
    final id =
        existing?.id ?? 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final metadata = <String, Object?>{...?(existing?.metadata)}
      ..remove('passcode')
      ..remove('endpointRequired')
      ..addAll({
        'custom': true,
        'account': _character.text.trim(),
        'verification': _verify.text.trim(),
        'remember': _customRemember,
        'autoLogin': _customAutoLogin,
      });
    final profile = MudServerProfile(
      id: id,
      name: name,
      protocol: _customProtocol,
      encoding: _customEncoding,
      endpoint: endpoint,
      transport: _customTransport,
      lineEnding: _lineEnding.text == '\r'
          ? MudLineEnding.cr
          : _lineEnding.text == '\n'
          ? MudLineEnding.lf
          : MudLineEnding.crlf,
      commands: existing?.commands ?? const [],
      commandGroups: existing?.commandGroups ?? const [],
      parsers: existing?.parsers ?? const [],
      panels: existing?.panels ?? const [],
      automations: existing?.automations ?? const [],
      plugins: existing?.plugins ?? const [],
      viewMode: existing?.viewMode ?? MudViewMode.jiumeng,
      terminalTheme: existing?.terminalTheme ?? MudTerminalTheme.jiumeng,
      layout: existing?.layout ?? const MudLayoutDefinition(),
      workbench: existing?.workbench ?? const MudWorkbenchDefinition(),
      connectCommands: existing?.connectCommands ?? const [],
      zjMappings: existing?.zjMappings ?? const {},
      metadata: metadata,
    );
    widget.onSaveProfile(profile);
    unawaited(
      saveMudRememberedRealm(
        profileId: profile.id,
        account: _character.text.trim(),
        passcode: _secret.text,
        verify: _verify.text.trim(),
        remember: _customRemember,
      ),
    );
    setState(() {
      _customFormOpen = false;
      _editingProfile = null;
      _selected = profile;
      _error = null;
    });
    if (!enterAfterSave) return;
    _account.text = _character.text.trim();
    _passcode.text = _secret.text;
    await _enter();
  }

  MudEndpoint _customEndpoint() {
    final rawHost = _host.text.trim();
    if (_customTransport != MudTransportKind.websocket) {
      return MudEndpoint(
        host: rawHost,
        port: int.tryParse(_port.text.trim()) ?? 0,
      );
    }
    final source = rawHost.contains('://') ? rawHost : 'ws://$rawHost';
    final parsed = Uri.tryParse(source);
    if (parsed == null || parsed.host.isEmpty) {
      return MudEndpoint(
        host: rawHost,
        port: int.tryParse(_port.text.trim()) ?? 0,
        tls: _customTls,
        path: _path.text.trim(),
      );
    }
    final tls = parsed.scheme.toLowerCase() == 'wss' || _customTls;
    final port = parsed.hasPort
        ? parsed.port
        : (int.tryParse(_port.text.trim()) ?? (tls ? 443 : 80));
    final path = parsed.path == '/' ? _path.text.trim() : parsed.path;
    return MudEndpoint(host: parsed.host, port: port, tls: tls, path: path);
  }

  Future<void> _importProfile() async {
    if (_busy) return;
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: '区服 JSON 配置', extensions: ['json']),
      ],
    );
    if (file == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final error = await widget.onImportProfile(await file.readAsString());
      if (error != null && mounted) {
        setState(() => _error = error);
      } else if (mounted) {
        setState(() {
          _directDirectory = true;
          _accountCenter = false;
          _accountRosterVisible = false;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final profile = _selected;
    final auth = '${profile?.metadata['auth'] ?? ''}'.toLowerCase();
    final needsZj = auth == 'zj' || profile?.protocol == MudProtocol.zj;
    if (_accountRosterVisible && !_customFormOpen) {
      return _buildRealmRoster(palette);
    }
    if (_accountCenter && !_customFormOpen) {
      return _buildAccountLoginPage(palette);
    }
    if (!_customFormOpen) {
      return _buildCustomBrowserPage(palette);
    }
    return ColoredBox(
      color: palette.shell,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 820;
            final detail = _customFormOpen
                ? _buildCustomDetail(palette)
                : _buildDetail(palette, profile, needsZj);
            final page = _customFormOpen
                ? 'custom'
                : (_register ? 'register' : 'login');
            final content = narrow
                ? SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: _register ? 62 : 104,
                          child: MudEntryCover(wide: false, page: page),
                        ),
                        const SizedBox(height: 12),
                        detail,
                      ],
                    ),
                  )
                : MudEntryLandscape(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 20,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight - 40,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              flex: 5,
                              child: MudEntryCover(wide: true, page: page),
                            ),
                            const SizedBox(width: 12),
                            Expanded(flex: 6, child: detail),
                          ],
                        ),
                      ),
                    ),
                  );
            return content;
          },
        ),
      ),
    );
  }

  /// 旧版 Entry 的首页入口。
  ///
  /// 首页只负责账号登录、注册和入口跳转。账号登录成功后，状态机会切换到
  /// [_buildRealmRoster]，这样首页不会在登录卡旁边提前显示区服名册。
  Widget _buildAccountLoginPage(MudChromePalette palette) {
    return MudEntryLandscape(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 820;
            final detail = _buildAccountCenterDetail(palette, null);
            if (narrow) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: _register ? 62 : 104,
                      child: MudEntryCover(
                        wide: false,
                        page: _register ? 'register' : 'login',
                      ),
                    ),
                    const SizedBox(height: 12),
                    detail,
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 40,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      flex: 5,
                      child: MudEntryCover(
                        wide: true,
                        page: _register ? 'register' : 'login',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(flex: 6, child: detail),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildCustomBrowserPage(MudChromePalette palette) {
    return MudEntryLandscape(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 820;
            final browser = _buildBrowser(palette);
            final profile = _selected;
            final auth = '${profile?.metadata['auth'] ?? ''}'.toLowerCase();
            final needsZj = auth == 'zj' || profile?.protocol == MudProtocol.zj;
            final detail = _buildDetail(palette, profile, needsZj);
            if (narrow) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(
                      height: 104,
                      child: MudEntryCover(wide: false, page: 'custom'),
                    ),
                    const SizedBox(height: 12),
                    browser,
                    const SizedBox(height: 12),
                    detail,
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 40,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(
                      flex: 4,
                      child: MudEntryCover(wide: true, page: 'custom'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(flex: 5, child: browser),
                    const SizedBox(width: 12),
                    Expanded(flex: 4, child: detail),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBrowser(MudChromePalette palette) {
    final profiles = _visibleProfiles;
    return _portalCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _accountCenter ? '账号区服名册' : '内置与自定义区服',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _importProfile,
                icon: const Icon(Icons.file_open_outlined, size: 17),
                label: const Text('导入 JSON'),
              ),
              if (!_accountCenter)
                TextButton.icon(
                  onPressed: _busy ? null : () => _openCustomForm(),
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('添加区服'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('账号中心')),
              ButtonSegment(value: false, label: Text('直接连接')),
            ],
            selected: {_accountCenter},
            onSelectionChanged: _busy
                ? null
                : (value) => setState(() {
                    _accountCenter = value.first;
                    _directDirectory = true;
                    _error = null;
                    if (_accountCenter && _accountProfiles.isNotEmpty) {
                      _selected = _accountProfiles.first;
                    } else if (!_accountCenter && widget.profiles.isNotEmpty) {
                      _selected = widget.profiles.first;
                      _register = false;
                    } else if (_accountCenter) {
                      _selected = null;
                    }
                  }),
          ),
          const SizedBox(height: 10),
          TextField(
            onChanged: (value) => setState(() => _search = value),
            style: TextStyle(color: palette.ink),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: '搜索区服名称或说明',
              filled: true,
              fillColor: palette.terminal,
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: palette.lineStrong),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: palette.accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (profiles.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                _accountCenter
                    ? '登录账号中心后显示区服名册。也可以切换到直接连接。'
                    : '没有匹配的区服。导入 JSON 配置后即可进入。',
                style: TextStyle(color: palette.muted),
              ),
            )
          else
            for (final profile in profiles) _profileTile(profile, palette),
          if (_accountCenter && _accountProfiles.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                IconButton(
                  tooltip: '上一页',
                  onPressed: _busy || _accountPage <= 1
                      ? null
                      : () => _loadAccountPage(_accountPage - 1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '区服名册 · 第 $_accountPage 页',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                ),
                IconButton(
                  tooltip: '下一页',
                  onPressed: _busy || _accountLastPage
                      ? null
                      : () => _loadAccountPage(_accountPage + 1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _profileTile(MudServerProfile profile, MudChromePalette palette) {
    final selected = profile.id == _selected?.id;
    final auth = '${profile.metadata['auth'] ?? ''}'.toLowerCase();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: _busy
            ? null
            : () => _accountCenter
                  ? setState(() => _selected = profile)
                  : setState(() => _selected = profile),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? palette.accentSoft : palette.terminal,
            border: Border.all(color: selected ? palette.accent : palette.line),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? palette.accent : palette.muted,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.name,
                      style: TextStyle(
                        color: palette.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${profile.endpoint.host}:${profile.endpoint.port} · ${profile.protocol.name.toUpperCase()} · ${profile.encoding.name.toUpperCase()}',
                      style: TextStyle(color: palette.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Text(
                auth == 'zj' ? 'ZJ' : '文字',
                style: TextStyle(
                  color: palette.secondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!_accountCenter &&
                  (profile.metadata['custom'] == true ||
                      profile.metadata['endpointRequired'] == true ||
                      profile.metadata['legacyAdapter'] == true))
                IconButton(
                  tooltip: '编辑区服',
                  onPressed: _busy ? null : () => _openCustomForm(profile),
                  icon: const Icon(Icons.edit_outlined),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetail(
    MudChromePalette palette,
    MudServerProfile? profile,
    bool needsZj,
  ) {
    if (_accountCenter) {
      return _buildAccountCenterDetail(palette, profile);
    }
    return _portalCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            profile == null ? '连接资料' : profile.name,
            style: TextStyle(
              color: palette.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            profile == null
                ? '请选择区服'
                : '${profile.endpoint.host}:${profile.endpoint.port}',
            style: TextStyle(color: palette.muted),
          ),
          if (profile != null) ...[
            const SizedBox(height: 12),
            Text(
              '${profile.metadata['description'] ?? profile.metadata['note'] ?? '按区服协议进入'}',
              style: TextStyle(color: palette.muted, height: 1.5),
            ),
          ],
          const SizedBox(height: 18),
          const SizedBox(height: 14),
          _field(
            '角色账号',
            _account,
            palette,
            hint: needsZj ? 'ZJ 账号' : '连接后按服务端提示填写',
          ),
          const SizedBox(height: 9),
          _field('角色口令', _passcode, palette, obscure: true, hint: '仅用于本次连接'),
          if (needsZj) ...[
            const SizedBox(height: 9),
            _field('ZJ 校验串', _verify, palette, hint: '配置中提供时可直接使用'),
          ],
          const SizedBox(height: 12),
          Text(
            '账号口令不会写入区服 JSON。ANSI 注册或新建角色请按服务端提示在终端继续。',
            style: TextStyle(color: palette.muted, fontSize: 11.5, height: 1.5),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: palette.danger, height: 1.4)),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: profile == null || _busy ? null : _enter,
            icon: const Icon(Icons.login_outlined),
            label: Text(_busy ? '正在连接…' : '登录并进入'),
          ),
        ],
      ),
    );
  }

  Widget _buildRealmRoster(MudChromePalette palette) {
    return MudEntryLandscape(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 760;
            final columns = constraints.maxWidth >= 1080
                ? 3
                : constraints.maxWidth >= 520
                ? 2
                : 1;
            final width = constraints.maxWidth.clamp(0.0, 1120.0).toDouble();
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 28 : 10,
                vertical: wide ? 20 : 8,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: MudEntryScrollSurface(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _rosterHeader(palette),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                          child: TextField(
                            onChanged: (value) =>
                                setState(() => _search = value),
                            style: TextStyle(color: palette.ink),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search, size: 18),
                              hintText: '搜索区服名帖',
                              filled: true,
                              fillColor: palette.terminal,
                              isDense: true,
                            ),
                          ),
                        ),
                        if (_visibleProfiles.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(28),
                            child: Center(
                              child: Text(
                                '本卷暂无区服',
                                style: TextStyle(color: palette.muted),
                              ),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                            child: GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    crossAxisSpacing: wide ? 14 : 8,
                                    mainAxisSpacing: wide ? 14 : 8,
                                    mainAxisExtent: wide ? 112 : 88,
                                  ),
                              itemCount: _visibleProfiles.length,
                              itemBuilder: (context, index) => _realmCard(
                                _visibleProfiles[index],
                                index,
                                palette,
                              ),
                            ),
                          ),
                        _rosterFooter(palette),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _rosterHeader(MudChromePalette palette) {
    return Row(
      children: [
        Text('◆', style: TextStyle(color: palette.accent, fontSize: 12)),
        const SizedBox(width: 8),
        Text(
          '择一方江湖',
          style: TextStyle(
            color: palette.ink,
            fontSize: 25,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Divider(color: palette.lineStrong)),
        const SizedBox(width: 10),
        if (_accountRosterIsRemote) ...[
          IconButton(
            tooltip: '刷新区服名册',
            onPressed: _busy ? null : () => _loadAccountPage(_accountPage),
            icon: const Icon(Icons.refresh),
          ),
          Text('第 $_accountPage 页', style: TextStyle(color: palette.muted)),
        ] else
          Text('内置区服', style: TextStyle(color: palette.muted)),
      ],
    );
  }

  Widget _realmCard(
    MudServerProfile profile,
    int index,
    MudChromePalette palette,
  ) {
    final selected = profile.id == _selected?.id;
    return InkWell(
      onTap: _busy ? null : () => _enterProfile(profile),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: selected ? palette.accentSoft : palette.terminal,
          border: Border.all(
            color: selected ? palette.accent : palette.lineStrong,
            width: selected ? 1.4 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .08),
              blurRadius: 7,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: palette.accentSoft,
                  child: Text(
                    const ['剑', '竹', '梅', '亭', '云', '松'][index % 6],
                    style: TextStyle(color: palette.accent, fontSize: 13),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    profile.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? palette.accent : palette.ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              '${profile.protocol.name.toUpperCase()} · ${profile.encoding.name.toUpperCase()}',
              style: TextStyle(color: palette.muted, fontSize: 11),
            ),
            Row(
              children: [
                Text(
                  selected ? '点帖再续前缘' : '点帖直入江湖',
                  style: TextStyle(color: palette.muted, fontSize: 11.5),
                ),
                const Spacer(),
                Icon(Icons.east, size: 15, color: palette.accent),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _enterProfile(MudServerProfile profile) async {
    setState(() => _selected = profile);
    await _enter();
  }

  Widget _rosterFooter(MudChromePalette palette) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: palette.terminal,
        border: Border(top: BorderSide(color: palette.lineStrong)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '点击区服名帖即可直接踏入江湖',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          ),
          TextButton.icon(
            onPressed: _busy ? null : _openCustomEntry,
            icon: const Icon(Icons.tune_outlined, size: 15),
            label: const Text('自定义区服'),
          ),
          TextButton.icon(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _accountProfiles = const [];
                    _accountRosterVisible = false;
                    _accountRosterIsRemote = false;
                    _directDirectory = false;
                    _accountCenter = true;
                    _selected = null;
                    _search = '';
                    _error = null;
                  }),
            icon: const Icon(Icons.swap_horiz, size: 15),
            label: const Text('切换账号'),
          ),
          TextButton.icon(
            onPressed: _busy ? null : () => unawaited(widget.onDemo()),
            icon: const Icon(Icons.explore_outlined, size: 15),
            label: const Text('离线体验'),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomDetail(MudChromePalette palette) {
    return _portalCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _editingProfile == null ? '添加自定义区服' : '编辑自定义区服',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: '返回区服列表',
                onPressed: _closeCustomForm,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _field('区服名称', _realmName, palette, hint: '例如 仙侣、风云、北侠'),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<MudProtocol>(
                  initialValue: _customProtocol,
                  decoration: const InputDecoration(labelText: '协议'),
                  items: const [
                    DropdownMenuItem(
                      value: MudProtocol.ansi,
                      child: Text('ANSI'),
                    ),
                    DropdownMenuItem(value: MudProtocol.zj, child: Text('ZJ')),
                    DropdownMenuItem(
                      value: MudProtocol.gmcp,
                      child: Text('GMCP'),
                    ),
                    DropdownMenuItem(
                      value: MudProtocol.auto,
                      child: Text('自动'),
                    ),
                  ],
                  onChanged: (value) => setState(
                    () => _customProtocol = value ?? MudProtocol.ansi,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<MudEncoding>(
                  initialValue: _customEncoding,
                  decoration: const InputDecoration(labelText: '文字编码'),
                  items: const [
                    DropdownMenuItem(
                      value: MudEncoding.auto,
                      child: Text('自动'),
                    ),
                    DropdownMenuItem(
                      value: MudEncoding.utf8,
                      child: Text('UTF-8'),
                    ),
                    DropdownMenuItem(
                      value: MudEncoding.gbk,
                      child: Text('GBK'),
                    ),
                    DropdownMenuItem(
                      value: MudEncoding.latin1,
                      child: Text('Latin-1'),
                    ),
                  ],
                  onChanged: (value) => setState(
                    () => _customEncoding = value ?? MudEncoding.auto,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<MudTransportKind>(
            initialValue: _customTransport,
            decoration: const InputDecoration(labelText: '传输方式'),
            items: const [
              DropdownMenuItem(
                value: MudTransportKind.tcp,
                child: Text('TCP / Telnet'),
              ),
              DropdownMenuItem(
                value: MudTransportKind.websocket,
                child: Text('WebSocket'),
              ),
              DropdownMenuItem(
                value: MudTransportKind.simulator,
                child: Text('本地模拟'),
              ),
            ],
            onChanged: (value) => setState(
              () => _customTransport = value ?? MudTransportKind.tcp,
            ),
          ),
          const SizedBox(height: 8),
          if (_customTransport == MudTransportKind.websocket) ...[
            _field(
              'WebSocket 地址',
              _host,
              palette,
              hint: 'wss://example.com/websocket 或域名',
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _field('路径（可选）', _path, palette, hint: '/websocket'),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 110,
                  child: _field('端口（可选）', _port, palette, hint: '443'),
                ),
              ],
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('使用 TLS（wss）'),
              value: _customTls,
              onChanged: (value) => setState(() => _customTls = value),
            ),
          ] else
            Row(
              children: [
                Expanded(child: _field('区服主机', _host, palette, hint: '域名或 IP')),
                const SizedBox(width: 8),
                SizedBox(
                  width: 110,
                  child: _field('端口', _port, palette, hint: '8081'),
                ),
              ],
            ),
          const SizedBox(height: 8),
          _field('角色账号', _character, palette),
          const SizedBox(height: 8),
          _field('角色口令', _secret, palette, obscure: true),
          if (_customProtocol == MudProtocol.zj) ...[
            const SizedBox(height: 8),
            _field('ZJ 校验串', _verify, palette, obscure: true),
          ],
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _lineEnding.text,
            decoration: const InputDecoration(labelText: '命令换行'),
            items: const [
              DropdownMenuItem(value: '\r\n', child: Text('CRLF')),
              DropdownMenuItem(value: '\n', child: Text('LF')),
              DropdownMenuItem(value: '\r', child: Text('CR')),
            ],
            onChanged: (value) => _lineEnding.text = value ?? '\r\n',
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('按登录提示自动提交账号'),
            value: _customAutoLogin,
            onChanged: (value) => setState(() => _customAutoLogin = value),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('记住此区服账号密码'),
            value: _customRemember,
            onChanged: (value) =>
                setState(() => _customRemember = value ?? false),
          ),
          if (_error != null)
            Text(_error!, style: TextStyle(color: palette.danger)),
          const SizedBox(height: 24),
          Row(
            children: [
              if (_editingProfile != null)
                TextButton(
                  onPressed: () {
                    widget.onDeleteProfile(_editingProfile!.id);
                    unawaited(removeMudRememberedRealm(_editingProfile!.id));
                    _closeCustomForm();
                  },
                  child: Text('删除', style: TextStyle(color: palette.danger)),
                ),
              const Spacer(),
              TextButton(
                onPressed: _busy
                    ? null
                    : () =>
                          unawaited(_saveCustomProfile(enterAfterSave: false)),
                child: const Text('仅保存'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _busy ? null : () => unawaited(_saveCustomProfile()),
                icon: const Icon(Icons.save_outlined),
                label: const Text('保存并进入江湖'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAccountCenterDetail(
    MudChromePalette palette,
    MudServerProfile? profile,
  ) {
    return _portalCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Text(
                      _register ? '落名入籍' : '再续旧梦',
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 29,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2,
                        fontFamilyFallback: MudChromePalette.serifFallback,
                      ),
                    ),
                    const SizedBox(width: 10),
                    MudEntrySeal(_register ? '留名' : '入境', size: 34),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.line),
          const SizedBox(height: 18),
          _entryField(
            '账号',
            _account,
            palette,
            hint: '请输入江湖账号',
            onSubmitted: _register ? null : (_) => _loginAccount(),
          ),
          const SizedBox(height: 12),
          _entryField(
            '密码',
            _passcode,
            palette,
            obscure: !_revealPasscode,
            hint: '请输入密码',
            suffix: IconButton(
              tooltip: _revealPasscode ? '隐藏密码' : '显示密码',
              onPressed: _busy
                  ? null
                  : () => setState(() => _revealPasscode = !_revealPasscode),
              icon: Icon(
                _revealPasscode
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
            onSubmitted: _register ? null : (_) => _loginAccount(),
          ),
          if (!_register)
            InkWell(
              onTap: _busy
                  ? null
                  : () => setState(() => _rememberAccount = !_rememberAccount),
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: Checkbox(
                        value: _rememberAccount,
                        onChanged: _busy
                            ? null
                            : (value) => setState(
                                () => _rememberAccount = value ?? false,
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('记住密码', style: TextStyle(color: palette.ink)),
                  ],
                ),
              ),
            ),
          if (_register) ...[
            const SizedBox(height: 2),
            _entryField('确认密码', _confirmation, palette, obscure: true),
            const SizedBox(height: 12),
            _entryField('手机号', _phone, palette, hint: '11 位手机号'),
            const SizedBox(height: 12),
            _entryField('邮箱', _email, palette, hint: '用于区服验证'),
          ],
          if (_error != null) ...[
            const SizedBox(height: 4),
            _entryNotice(_error!, palette),
          ],
          const SizedBox(height: 16),
          if (_register)
            FilledButton.icon(
              onPressed: _busy ? null : _registerAccount,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: Text(_busy ? '正在注册…' : '提交注册'),
            )
          else
            FilledButton.icon(
              onPressed: _busy ? null : _loginAccount,
              icon: const Icon(Icons.east_outlined),
              label: Text(_busy ? '正在登录…' : '登录并选择区服'),
            ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              TextButton(
                onPressed: _busy ? null : _openDirectDirectory,
                child: const Text('内置区服'),
              ),
              TextButton(
                onPressed: _busy ? null : _openCustomEntry,
                child: const Text('自定义区服'),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _register = !_register;
                        _error = null;
                      }),
                child: Text(_register ? '返回登录' : '注册账号'),
              ),
              TextButton(
                onPressed: _busy ? null : () => unawaited(widget.onDemo()),
                child: const Text('离线体验'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _toggleThemeRequested(),
                child: const Text('切换明暗主题'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _toggleThemeRequested() {
    if (widget.onToggleTheme != null) {
      widget.onToggleTheme!();
      return;
    }
    setState(() => _error = '主题设置暂不可用。');
  }

  Widget _entryNotice(String message, MudChromePalette palette) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: palette.danger.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.danger.withValues(alpha: .35)),
      ),
      child: Text(
        message,
        style: TextStyle(color: palette.danger, height: 1.4),
      ),
    );
  }

  Widget _entryField(
    String label,
    TextEditingController controller,
    MudChromePalette palette, {
    String? hint,
    bool obscure = false,
    Widget? suffix,
    ValueChanged<String>? onSubmitted,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Text(
            label,
            style: TextStyle(
              color: palette.muted,
              fontSize: 12,
              letterSpacing: 1.2,
            ),
          ),
        ),
        TextField(
          controller: controller,
          obscureText: obscure,
          onSubmitted: onSubmitted,
          style: TextStyle(color: palette.ink, fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            suffixIcon: suffix,
            filled: true,
            fillColor: palette.sunken,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
          ),
        ),
      ],
    );
  }

  Widget _field(
    String label,
    TextEditingController controller,
    MudChromePalette palette, {
    bool obscure = false,
    String? hint,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: TextStyle(color: palette.ink),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: palette.terminal,
        suffixIcon: suffix,
      ),
    );
  }

  Widget _portalCard(MudChromePalette palette, {required Widget child}) {
    return Container(
      constraints: const BoxConstraints(minHeight: 520),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.shell,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .12),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
