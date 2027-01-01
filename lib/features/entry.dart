// [INPUT]: GameSession、账号注册接口、自定义区服、JSON 适配包选择器及主题回调。
// [OUTPUT]: Windows 与 Android 共用的武侠古风登录、注册、自定义区服、初入江湖取名和离线入口。
// [POS]: 桌面定高分栏。窄屏注册以短卷首和单列字段保留首屏操作，键盘出现时表单可滚。认证由 GameSession 执行。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'package:file_selector/file_selector.dart' show openFile, XTypeGroup;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show AssetManifest, rootBundle;

import '../core/account_service.dart';
import '../core/ansi_adapter_rules.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/protocol/ansi_protocol.dart';
import '../core/protocol/ansi_profile.dart';
import '../preferences/preferences.dart';
import 'entry_realms.dart';
import 'jianghu_ui.dart';

part 'entry_character.dart';
part 'entry_cover.dart';
part 'entry_connection.dart';
part 'entry_custom_realms.dart';

enum _Page { login, register, custom }

class Entry extends StatefulWidget {
  const Entry({
    super.key,
    required this.session,
    required this.toggleTheme,
    this.openAccounts,
    this.initialConnection,
  });
  final GameSession session;
  final VoidCallback toggleTheme;
  final VoidCallback? openAccounts;
  final Map<String, dynamic>? initialConnection;

  @override
  State<Entry> createState() => _EntryState();
}

class _EntryState extends State<Entry> {
  final form = GlobalKey<FormState>();
  final account = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();
  final realmName = TextEditingController();
  final host = TextEditingController();
  final port = TextEditingController();
  final character = TextEditingController();
  final secret = TextEditingController();
  final verification = TextEditingController();
  _Page page = _Page.login;
  bool webSocket = false;
  GameConnectionMode connectionMode = GameConnectionMode.zj;
  // 传统 ANSI MUD 默认使用 GBK；仍可在自定义区服中切换 UTF-8。
  AnsiEncoding ansiEncoding = AnsiEncoding.auto;
  AnsiProfile ansiProfile = AnsiProfile.generic;
  bool ansiAutoLogin = true;
  String ansiLineEnding = '\r\n';
  bool remember = false;
  bool rememberCustom = true;
  bool reveal = false;
  bool customReveal = false;
  bool registering = false;
  bool savingConnection = false;
  bool savingServerOnly = false;
  String feedback = '';
  bool registered = false;
  bool restoredCustomSecret = false;
  List<SavedConnectionProfile> savedCustomProfiles = const [];
  List<CustomRealm> servers = const [];
  bool selectingServer = false;
  CustomRealm? selectedServer;
  bool get hasServers => servers.isNotEmpty || savedCustomProfiles.isNotEmpty;
  bool customFormOpen = true;
  String? editingCustomKey;
  ({AnsiAdapterPackage adapter, String source})? pendingRealmAdapter;
  bool readingCustomForm = false;
  bool customProfilesReady = false;
  Map<String, AnsiAdapterConnection> builtInAnsiConnections = const {};
  List<AnsiProfile> builtInAnsiProfiles = const [];

  GameSession get session => widget.session;
  bool get waiting =>
      session.phase == SessionPhase.connecting ||
      session.phase == SessionPhase.signingIn ||
      registering ||
      savingConnection;
  bool get showRealms => page == _Page.login && session.realms.isNotEmpty;
  bool get enabled =>
      !waiting && !readingCustomForm && session.credentialsLoaded;

  @override
  void initState() {
    super.initState();
    _loadBuiltInAnsiConnections();
    session.loadCredentials().then((_) {
      if (!mounted) return;
      setState(() {
        if (widget.initialConnection != null) return;
        account.text = session.account;
        password.text = session.password;
        remember = session.rememberPassword;
      });
    });
    Future.wait([
      ClientPreferences.instance.savedConnectionProfiles(),
      widget.initialConnection == null
          ? ClientPreferences.instance.loadCustomConnection()
          : Future.value(widget.initialConnection!),
    ]).then((results) async {
      if (!mounted) return;
      final profiles = results[0] as List<SavedConnectionProfile>;
      final realms = await ClientPreferences.instance.customRealms(profiles);
      if (!mounted) return;
      final saved = results[1] as Map<String, dynamic>;
      setState(() {
        savedCustomProfiles = profiles;
        servers = realms;
        customProfilesReady = true;
        if (saved.isNotEmpty) {
          _applyCustomConnectionData(
            saved,
            editingKey:
                widget.initialConnection != null &&
                    saved['host'] is String &&
                    saved['account'] is String
                ? connectionCredentialKey(saved)
                : null,
          );
        }
        if (widget.initialConnection != null) {
          page = _Page.custom;
          selectingServer = saved.isEmpty && servers.isNotEmpty;
          customFormOpen = !selectingServer;
          if (saved.isEmpty && !selectingServer) {
            connectionMode = GameConnectionMode.ansi;
          }
        } else {
          selectingServer = profiles.isEmpty && servers.isNotEmpty;
          customFormOpen = !hasServers && saved.isEmpty;
          if ((saved.isNotEmpty || selectingServer) &&
              page == _Page.login &&
              session.realms.isEmpty) {
            page = _Page.custom;
          }
        }
      });
    });
  }

  Future<void> _loadBuiltInAnsiConnections() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final connections = <String, AnsiAdapterConnection>{};
      final profiles = <AnsiProfile>{};
      for (final path in manifest.listAssets()) {
        if (!path.startsWith('assets/ansi-adapters/') ||
            !path.endsWith('.json')) {
          continue;
        }
        try {
          final adapter = AnsiAdapterPackage.decode(
            await rootBundle.loadString(path),
          );
          final connection = adapter.connection;
          final profile = adapter.preferredProfile;
          if (profile == AnsiProfile.generic.name) continue;
          profiles.add(
            AnsiProfile(profile, connection?.name ?? adapter.name, profile),
          );
          if (connection != null)
            connections.putIfAbsent(profile, () => connection);
        } on FormatException {
          // 单个内置包损坏时不阻塞其他区服入口。
        }
      }
      if (mounted) {
        setState(() {
          builtInAnsiConnections = connections;
          builtInAnsiProfiles = profiles.toList();
        });
      }
    } on Object {
      // 入口仍可使用用户自定义区服表单。
    }
  }

  void _applyCustomConnectionData(
    Map<String, dynamic> saved, {
    String? editingKey,
  }) {
    pendingRealmAdapter = null;
    realmName.text = (saved['name'] as String? ?? '').trim();
    host.text = saved['host'] as String? ?? '';
    final p = saved['port'];
    port.text = p is int && p > 0 ? '$p' : '';
    character.text = saved['account'] as String? ?? '';
    secret.text = saved['password'] as String? ?? '';
    verification.text = saved['verification'] as String? ?? '';
    restoredCustomSecret =
        secret.text.isNotEmpty || verification.text.isNotEmpty;
    connectionMode = saved['mode'] == 'ansi'
        ? GameConnectionMode.ansi
        : GameConnectionMode.zj;
    webSocket =
        connectionMode == GameConnectionMode.zj && saved['webSocket'] == true;
    ansiEncoding =
        AnsiEncoding.values
            .where((e) => e.name == saved['encoding'])
            .firstOrNull ??
        AnsiEncoding.auto;
    ansiLineEnding = {'\r\n', '\n', '\r'}.contains(saved['lineEnding'])
        ? saved['lineEnding'] as String
        : '\r\n';
    ansiProfile = AnsiProfile.fromId(saved['profile']);
    ansiAutoLogin = saved['autoLogin'] is bool
        ? saved['autoLogin'] as bool
        : true;
    rememberCustom = saved['remember'] == true;
    editingCustomKey = editingKey;
  }

  Future<void> _reloadSavedCustomProfiles() async {
    final profiles = await ClientPreferences.instance.savedConnectionProfiles();
    final realms = await ClientPreferences.instance.customRealms(profiles);
    if (!mounted) return;
    setState(() {
      savedCustomProfiles = profiles;
      servers = realms;
      if (profiles.isEmpty) selectingServer = servers.isNotEmpty;
      if (!hasServers) customFormOpen = true;
    });
  }

  @override
  void dispose() {
    for (final field in [
      account,
      password,
      confirmation,
      phone,
      email,
      realmName,
      host,
      port,
      character,
      secret,
      verification,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void open(_Page target) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      page = target;
      pendingRealmAdapter = null;
      reveal = registered = false;
      customReveal = false;
      feedback = '';
      if (target == _Page.custom) {
        customFormOpen = !hasServers;
        if (hasServers) editingCustomKey = null;
        selectingServer = savedCustomProfiles.isEmpty && servers.isNotEmpty;
        selectedServer = null;
      }
      if (target != _Page.register) {
        confirmation.clear();
        phone.clear();
        email.clear();
      }
    });
  }

  void _customIdentityChanged() {
    if (!restoredCustomSecret) return;
    secret.clear();
    verification.clear();
    restoredCustomSecret = false;
  }

  void _refresh(VoidCallback update) => setState(update);

  Future<void> submit() async {
    if (!enabled || !form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      feedback = '';
      registered = false;
    });
    switch (page) {
      case _Page.login:
        session.loginAccount(account.text, password.text, remember: remember);
      case _Page.register:
        _register();
      case _Page.custom:
        if (!await _persistCustomForm()) return;
        if (!mounted) return;
        session.connectWithMode(
          (
            address: host.text.trim(),
            port: webSocket ? 0 : int.parse(port.text.trim()),
          ),
          (
            account: character.text.trim(),
            password: secret.text,
            verification: verification.text,
          ),
          mode: connectionMode,
          encoding: ansiEncoding,
          lineEnding: ansiLineEnding,
          profile: ansiProfile,
          autoLogin: ansiAutoLogin,
        );
    }
  }

  Future<bool> _persistCustomForm() async {
    setState(() => savingConnection = true);
    final importing = pendingRealmAdapter != null;
    try {
      final realm = _currentServer();
      final key = connectionCredentialKey({
        ...realm.toJson(),
        'account': character.text.trim(),
      });
      if (!await _saveRealmDraft(realm, accountKey: key) || !mounted) {
        return false;
      }
      await ClientPreferences.instance.saveCustomConnection(
        host: realm.host,
        port: realm.port,
        mode: realm.mode,
        webSocket: realm.webSocket,
        encoding: realm.encoding,
        lineEnding: realm.lineEnding,
        account: character.text.trim(),
        password: secret.text,
        verification: verification.text,
        remember: rememberCustom,
        name: realm.name,
        profile: realm.profile,
        autoLogin: ansiAutoLogin,
      );
      editingCustomKey = key;
      await _reloadSavedCustomProfiles();
      return true;
    } on FormatException catch (error) {
      if (mounted) setState(() => feedback = error.message);
      return false;
    } on Object {
      if (mounted) {
        setState(() {
          feedback = importing && pendingRealmAdapter == null
              ? '区服及适配包已保存，角色档案保存失败，请重试。'
              : '连接配置或安全存储保存失败，请检查后重试';
        });
      }
      return false;
    } finally {
      if (mounted) setState(() => savingConnection = false);
    }
  }

  Future<void> _saveCustomOnly() async {
    if (character.text.trim().isEmpty &&
        secret.text.isEmpty &&
        selectedServer == null) {
      await _saveServerOnly();
      return;
    }
    if (!enabled || !form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => feedback = '');
    if (!await _persistCustomForm()) return;
    if (!mounted) return;
    setState(() {
      customFormOpen = false;
      selectingServer = false;
      selectedServer = null;
      editingCustomKey = null;
    });
  }

  Future<void> _register() async {
    setState(() => registering = true);
    try {
      await session.accountService.register(
        account: account.text.trim(),
        password: password.text,
        phone: phone.text.trim(),
        email: email.text.trim(),
      );
      if (!mounted) return;
      open(_Page.login);
      setState(() {
        registered = true;
        feedback = '注册成功，请使用新账号登录。';
      });
    } on AccountException catch (error) {
      if (mounted) setState(() => feedback = error.message);
    } catch (_) {
      if (mounted) setState(() => feedback = '注册服务连接失败，请检查网络。');
    } finally {
      if (mounted) setState(() => registering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (session.needsCharacterName) return _CharacterName(session: session);
    return Scaffold(
      body: SafeArea(
        child: showRealms
            ? EntryRealms(
                session: session,
                waiting: waiting,
                openCustom: () => open(_Page.custom),
              )
            : LayoutBuilder(builder: _entryLayout),
      ),
    );
  }

  Widget _entryLayout(BuildContext context, BoxConstraints space) {
    final wide = space.maxWidth >= 800;
    final compact = space.maxHeight < 580;
    final compactRegister = !wide && page == _Page.register;
    final padding = EdgeInsets.symmetric(
      horizontal: wide ? 28 : 18,
      vertical: compactRegister ? 8 : (compact ? 14 : 24),
    );
    if (!wide) {
      final cover = _InkCover(wide: false, page: page.name);
      return ColoredBox(
        color: Jianghu.paper(context),
        child: SingleChildScrollView(
          key: ValueKey(page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cover,
              Padding(
                padding: padding,
                child: _form(
                  context,
                  (space.maxWidth - padding.horizontal).clamp(0.0, 500.0),
                  compactRegister,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = Jianghu.paper(context);
    final maxFormWidth = switch (page) {
      _Page.login => 430.0,
      _Page.register => 620.0,
      _Page.custom => 600.0,
    };
    return InkLandscape(
      image: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, .48, 1],
            colors: [
              paper.withValues(alpha: dark ? .84 : .86),
              paper.withValues(alpha: dark ? .62 : .68),
              paper.withValues(alpha: dark ? .88 : .82),
            ],
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: page == _Page.custom ? 4 : 5,
              child: _InkCover(
                wide: !compact,
                page: page.name,
                transparent: true,
              ),
            ),
            Expanded(
              flex: page == _Page.custom ? 7 : 6,
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final outerPadding = (compact || page == _Page.custom)
                      ? const EdgeInsets.symmetric(horizontal: 16, vertical: 10)
                      : padding;
                  final cardPadding = compact
                      ? const EdgeInsets.fromLTRB(18, 12, 18, 8)
                      : (page == _Page.custom
                            ? const EdgeInsets.fromLTRB(26, 20, 26, 14)
                            : const EdgeInsets.fromLTRB(30, 26, 30, 20));
                  final formWidth =
                      (bounds.maxWidth -
                              outerPadding.horizontal -
                              cardPadding.horizontal -
                              10)
                          .clamp(0.0, maxFormWidth);
                  return SingleChildScrollView(
                    key: ValueKey(page),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: bounds.maxHeight),
                      child: Padding(
                        padding: outerPadding,
                        child: Center(
                          child: ScrollSurface(
                            padding: cardPadding,
                            child: SizedBox(
                              width: formWidth,
                              child: _form(
                                context,
                                formWidth,
                                false,
                                dense: compact && page == _Page.register,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _form(
    BuildContext context,
    double formWidth,
    bool compactRegister, {
    bool dense = false,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final showingCustomList =
        page == _Page.custom && !customFormOpen && hasServers;
    final title = switch (page) {
      _Page.login => '再续旧梦',
      _Page.register => '落名入籍',
      _Page.custom =>
        showingCustomList
            ? (selectingServer ? '选择区服' : '自定义区服')
            : (selectedServer != null
                  ? '添加账号'
                  : editingCustomKey != null
                  ? '编辑自定义区服'
                  : '添加自定义区服'),
    };
    final seal = switch (page) {
      _Page.login => '入境',
      _Page.register => '留名',
      _Page.custom => '直连',
    };
    final label = switch (page) {
      _Page.login => waiting ? '正在登录…' : '登录并选择区服',
      _Page.register => waiting ? '正在注册…' : '提交注册',
      _Page.custom when savingConnection => '正在保存…',
      _Page.custom => waiting ? '正在入境…' : '保存并进入江湖',
    };
    final message = feedback.isNotEmpty
        ? feedback
        : (page == _Page.register ? '' : session.notice);
    final compactCustom = page == _Page.custom;
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Row(
                  spacing: 8,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compactRegister || dense || compactCustom
                              ? 24
                              : 30,
                          height: 1.2,
                          letterSpacing: 2,
                          fontFamilyFallback: Jianghu.serif,
                        ),
                      ),
                    ),
                    InkSeal(
                      seal,
                      size: compactRegister || dense || compactCustom ? 28 : 34,
                    ),
                  ],
                ),
              ),
              if (showingCustomList)
                FilledButton.icon(
                  key: const ValueKey('custom-add-button'),
                  onPressed: enabled ? _openNewCustomForm : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: Jianghu.cinnabar(context),
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('添加区服'),
                )
              else if (page == _Page.custom && hasServers)
                OutlinedButton.icon(
                  key: const ValueKey('custom-back-list'),
                  onPressed: enabled
                      ? () => setState(() {
                          customFormOpen = false;
                          pendingRealmAdapter = null;
                          selectedServer = null;
                          editingCustomKey = null;
                          feedback = '';
                        })
                      : null,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  icon: const Icon(Icons.arrow_back, size: 15),
                  label: const Text('返回列表'),
                ),
            ],
          ),
          SizedBox(height: dense || compactCustom ? 8 : 8),
          Divider(height: 1, color: Jianghu.line(context)),
          SizedBox(height: compactRegister || dense || compactCustom ? 10 : 18),
          if (showingCustomList) ...[
            Align(
              alignment: Alignment.centerRight,
              child: _adapterImportButton(),
            ),
            _customDirectory(formWidth),
          ] else if (page == _Page.custom)
            ..._customFields(formWidth)
          else if (page == _Page.register && formWidth >= 460)
            _registerGrid(formWidth, compact: dense)
          else
            ..._accountFields(compact: compactRegister),
          if (message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: (waiting || registered)
                      ? colors.surfaceContainerHighest.withValues(alpha: 0.5)
                      : colors.errorContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: waiting || registered
                        ? colors.outlineVariant
                        : colors.error.withValues(alpha: 0.5),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: waiting || registered
                            ? colors.onSurfaceVariant
                            : colors.error,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (!showingCustomList)
            if (page == _Page.custom)
              Row(
                spacing: 10,
                children: [
                  OutlinedButton(
                    key: const ValueKey('custom-save-only'),
                    onPressed: enabled ? _saveCustomOnly : null,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                    ),
                    child: const Text('仅保存'),
                  ),
                  Expanded(
                    child: CinnabarButton(
                      label: label,
                      onPressed: enabled ? submit : null,
                      busy: waiting,
                    ),
                  ),
                ],
              )
            else
              CinnabarButton(
                label: label,
                onPressed: enabled ? submit : null,
                busy: waiting,
              ),
          SizedBox(height: compactRegister || dense || compactCustom ? 6 : 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 2,
            children: [
              if (widget.openAccounts != null && !waiting && !readingCustomForm)
                TextButton(
                  onPressed: widget.openAccounts,
                  style: _entryLinkStyle(colors),
                  child: const Text('角色会话'),
                ),
              if (page == _Page.login) ...[
                TextButton(
                  onPressed: enabled ? () => open(_Page.register) : null,
                  style: _entryLinkStyle(colors),
                  child: const Text('注册账号'),
                ),
                TextButton(
                  onPressed: enabled ? () => open(_Page.custom) : null,
                  style: _entryLinkStyle(colors),
                  child: const Text('自定义区服'),
                ),
                TextButton(
                  onPressed: enabled ? session.demo : null,
                  style: _entryLinkStyle(colors),
                  child: const Text('离线体验'),
                ),
                TextButton(
                  onPressed: widget.toggleTheme,
                  style: _entryLinkStyle(colors),
                  child: const Text('切换明暗主题'),
                ),
              ] else if (page == _Page.custom && waiting && !savingConnection)
                TextButton(
                  onPressed: session.disconnect,
                  style: _entryLinkStyle(colors),
                  child: const Text('取消连接'),
                )
              else
                TextButton(
                  onPressed: enabled ? () => open(_Page.login) : null,
                  style: _entryLinkStyle(colors),
                  child: Text(session.realms.isEmpty ? '返回登录' : '返回区服名册'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  ButtonStyle _entryLinkStyle(ColorScheme colors) => TextButton.styleFrom(
    foregroundColor: colors.onSurfaceVariant,
    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
    minimumSize: const Size(0, 36),
    shape: const RoundedRectangleBorder(),
    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 12),
  );

  Widget _registerGrid(double formWidth, {bool compact = false}) {
    final fields = _accountFields(compact: compact);
    const gap = 14.0;
    return Wrap(
      spacing: gap,
      children: [
        for (final field in fields)
          SizedBox(width: (formWidth - gap) / 2, child: field),
      ],
    );
  }

  List<Widget> _accountFields({bool compact = false}) => [
    _field(
      '账号',
      account,
      compact: compact,
      validator: (value) =>
          RegExp(r'^[A-Za-z][A-Za-z0-9]{3,11}$').hasMatch(value?.trim() ?? '')
          ? null
          : '账号须为字母开头的 4–12 位字母或数字',
    ),
    _field(
      '密码',
      password,
      compact: compact,
      obscure: !reveal,
      suffix: IconButton(
        tooltip: reveal ? '隐藏密码' : '显示密码',
        onPressed: enabled ? () => setState(() => reveal = !reveal) : null,
        icon: Icon(
          reveal ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
      validator: (value) {
        final text = value ?? '';
        if (_invalid(text) || text.length > 64) return '请填写有效的密码';
        if (page == _Page.register && (text.length < 6 || text.length > 15)) {
          return '密码须为 6–15 位';
        }
        return null;
      },
      onSubmitted: page == _Page.login ? (_) => submit() : null,
    ),
    if (page == _Page.register) ...[
      _field(
        '确认密码',
        confirmation,
        compact: compact,
        obscure: true,
        validator: (value) => value == password.text ? null : '两次输入的密码不一致',
      ),
      _field(
        '手机号',
        phone,
        compact: compact,
        keyboardType: TextInputType.phone,
        validator: (value) => RegExp(r'^\d{11}$').hasMatch(value?.trim() ?? '')
            ? null
            : '请输入 11 位手机号',
      ),
      _field(
        '邮箱',
        email,
        compact: compact,
        keyboardType: TextInputType.emailAddress,
        validator: (value) =>
            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value?.trim() ?? '')
            ? null
            : '请输入有效的邮箱',
        onSubmitted: (_) => submit(),
      ),
    ] else
      InkWell(
        onTap: enabled ? () => setState(() => remember = !remember) : null,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: Checkbox(
                  value: remember,
                  onChanged: enabled
                      ? (value) => setState(() => remember = value ?? false)
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              const Text('记住密码', style: TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ),
  ];

  bool _invalid(String value) =>
      value.trim().isEmpty || RegExp(r'[║\r\n\x00]').hasMatch(value);

  Widget _field(
    String label,
    TextEditingController controller, {
    bool compact = false,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboardType,
    FormFieldValidator<String>? validator,
    ValueChanged<String>? onSubmitted,
    ValueChanged<String>? onChanged,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 5 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compact)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: Jianghu.muted(context),
                  letterSpacing: 1.4,
                ),
              ),
            ),
          TextFormField(
            key: ValueKey(label),
            controller: controller,
            enabled: enabled,
            obscureText: obscure,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: keyboardType,
            textInputAction: onSubmitted == null
                ? TextInputAction.next
                : TextInputAction.done,
            onFieldSubmitted: onSubmitted,
            onChanged: onChanged,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              labelText: compact ? label : null,
              hintText: compact
                  ? null
                  : switch (label) {
                      '账号' => '请输入江湖账号',
                      '密码' || '口令' => '请输入$label',
                      _ => '请填写$label',
                    },
              suffixIcon: suffix,
              isDense: true,
              filled: true,
              fillColor: Jianghu.well(context),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(color: colors.outlineVariant),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(
                  color: Jianghu.cinnabar(context),
                  width: 1.4,
                ),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: compact ? 9 : 11,
              ),
            ),
            validator:
                validator ??
                (value) => _invalid(value ?? '') ? '请填写有效的$label' : null,
          ),
        ],
      ),
    );
  }
}
