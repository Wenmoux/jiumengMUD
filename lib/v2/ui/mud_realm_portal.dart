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
    required this.onImportProfile,
  });

  final List<MudServerProfile> profiles;
  final MudChromePalette palette;
  final Future<void> Function(
    MudServerProfile profile,
    MudRealmCredentials credentials,
  )
  onEnter;
  final Future<String?> Function(String jsonText) onImportProfile;

  @override
  State<MudRealmPortal> createState() => _MudRealmPortalState();
}

class _MudRealmPortalState extends State<MudRealmPortal> {
  MudServerProfile? _selected;
  var _register = false;
  var _search = '';
  var _busy = false;
  String? _error;
  final _account = TextEditingController();
  final _passcode = TextEditingController();
  final _verify = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selected = widget.profiles.isEmpty ? null : widget.profiles.first;
  }

  @override
  void didUpdateWidget(covariant MudRealmPortal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selected == null ||
        !widget.profiles.any((profile) => profile.id == _selected!.id)) {
      _selected = widget.profiles.isEmpty ? null : widget.profiles.first;
    }
  }

  @override
  void dispose() {
    _account.dispose();
    _passcode.dispose();
    _verify.dispose();
    super.dispose();
  }

  List<MudServerProfile> get _visibleProfiles {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return widget.profiles;
    return [
      for (final profile in widget.profiles)
        if ('${profile.name} ${profile.id} ${profile.metadata['description'] ?? ''}'
            .toLowerCase()
            .contains(query))
          profile,
    ];
  }

  Future<void> _enter() async {
    final profile = _selected;
    if (profile == null || _busy) return;
    final auth = '${profile.metadata['auth'] ?? ''}'.toLowerCase();
    final needsZj = auth == 'zj' || profile.protocol == MudProtocol.zj;
    if (needsZj &&
        _verify.text.trim().isEmpty &&
        (_account.text.trim().isEmpty || _passcode.text.isEmpty)) {
      setState(() => _error = 'ZJ 区服需要校验串，或同时填写角色账号和口令。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onEnter(
        profile,
        MudRealmCredentials(
          account: _account.text.trim(),
          passcode: _passcode.text,
          verify: _verify.text.trim(),
          register: _register,
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
      if (error != null && mounted) setState(() => _error = error);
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
    return ColoredBox(
      color: palette.shell,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 860;
            final detail = _buildDetail(palette, profile, needsZj);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 44,
                ),
                child: narrow
                    ? Column(
                        children: [
                          _buildBrand(palette),
                          _buildBrowser(palette),
                          detail,
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 4, child: _buildBrand(palette)),
                          const SizedBox(width: 18),
                          Expanded(flex: 5, child: _buildBrowser(palette)),
                          const SizedBox(width: 18),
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

  Widget _buildBrand(MudChromePalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 24, 8, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '旧梦',
            style: TextStyle(
              color: palette.accent,
              fontSize: 42,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '一纸入境 · 万般因果',
            style: TextStyle(
              color: palette.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '选择区服后进入统一工作台。ANSI、GBK、UTF-8、ZJ 与文字服共用同一套会话、属性、背包、聊天、地图和自动化模型。',
            style: TextStyle(color: palette.muted, height: 1.7),
          ),
          const Spacer(),
          Text(
            '支持自定义区服 JSON 与外部 Lua / JavaScript 插件',
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
        ],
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
                  '择一处山河入境',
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
            ],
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
            ),
          ),
          const SizedBox(height: 12),
          if (profiles.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '没有匹配的区服。导入 JSON 配置后即可进入。',
                style: TextStyle(color: palette.muted),
              ),
            )
          else
            for (final profile in profiles) _profileTile(profile, palette),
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
        onTap: _busy ? null : () => setState(() => _selected = profile),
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
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('登录')),
              ButtonSegment(value: true, label: Text('注册')),
            ],
            selected: {_register},
            onSelectionChanged: _busy
                ? null
                : (value) => setState(() => _register = value.first),
          ),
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
            _register ? '注册入口由区服协议决定。连接后按服务端弹窗继续。' : '账号口令不会写入区服 JSON。',
            style: TextStyle(color: palette.muted, fontSize: 11.5, height: 1.5),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: palette.danger, height: 1.4)),
          ],
          const Spacer(),
          FilledButton.icon(
            onPressed: profile == null || _busy ? null : _enter,
            icon: Icon(
              _register
                  ? Icons.person_add_alt_1_outlined
                  : Icons.login_outlined,
            ),
            label: Text(_busy ? '正在连接…' : (_register ? '注册并进入' : '登录并进入')),
          ),
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller,
    MudChromePalette palette, {
    bool obscure = false,
    String? hint,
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
      child: child,
    );
  }
}
