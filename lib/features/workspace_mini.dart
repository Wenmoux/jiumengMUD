// [INPUT]: 当前协议的角色状态和系统窗口通道。
// [OUTPUT]: 应用内小窗、Android 画中画及 Windows 置顶状态窗。
// [POS]: 工作台只读视图；切换窗口继续使用原角色会话。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceMini on _WorkspaceState {
  Future<void> _enterSystemMini() async {
    final windows = defaultTargetPlatform == TargetPlatform.windows;
    try {
      final active = windows
          ? await _WorkspaceState._windowChannel.invokeMethod<bool>(
              'setMini',
              true,
            )
          : await _WorkspaceState._windowChannel.invokeMethod<bool>('enterPip');
      if (!mounted) return;
      if (active != true) throw const FormatException('系统未允许画中画，请检查应用的画中画权限');
      _refresh(() {
        systemMini = true;
        miniMode = true;
        settingsOpen = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('无法开启画中画：$e')));
      }
    }
  }

  Future<void> _leaveMini() async {
    if (systemMini && defaultTargetPlatform == TargetPlatform.windows) {
      try {
        await _WorkspaceState._windowChannel.invokeMethod<bool>(
          'setMini',
          false,
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('无法恢复窗口：$e')));
        }
        return;
      }
    }
    if (mounted) {
      _refresh(() {
        systemMini = false;
        miniMode = false;
      });
    }
  }

  Widget _miniWindow() {
    final session = widget.session;
    final values = session.statusValues;
    CharacterValue? find(String key) => values
        .where(
          (value) => value.name.split(RegExp(r'[.：:]')).first.trim() == key,
        )
        .firstOrNull;
    final name =
        find('姓名')?.value ??
        (session.connectionAccount.isEmpty
            ? '尚未登录'
            : session.connectionAccount);
    final metrics = [
      find('气血') ?? find('体力'),
      find('内力') ?? find('法力'),
      find('经验'),
    ];
    final cultivating = find('修为') ?? find('修炼') ?? find('阅历');
    final potential = find('潜能');
    final connected = session.phase == SessionPhase.playing;
    final theme = Theme.of(context);
    final gold = Jianghu.gold(context);
    Widget vitalTag(String label, String? val) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Jianghu.well(context).withValues(alpha: .88),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Jianghu.line(context).withValues(alpha: .8)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10.5, color: Jianghu.muted(context)),
          ),
          if (val != null)
            Text(
              val,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Jianghu.ink(context),
              ),
            ),
        ],
      ),
    );
    final card = Container(
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.all(14),
      decoration: Jianghu.panelDecoration(context, radius: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          Row(
            spacing: 10,
            children: [
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Jianghu.well(context),
                  border: Border.all(
                    color: gold.withValues(alpha: .72),
                    width: 1.3,
                  ),
                ),
                child: _avatar(size: 40),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      visibleText(name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: gold,
                        fontFamilyFallback: Jianghu.serif,
                      ),
                    ),
                    Text(
                      session.canSend
                          ? connected
                                ? '已连接 · ${session.room.isEmpty ? '江湖中' : session.room}'
                                : '离线演示'
                          : _statusLabel(session),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Jianghu.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (!systemMini || defaultTargetPlatform == TargetPlatform.windows)
                IconButton(
                  tooltip: '恢复主窗',
                  onPressed: _leaveMini,
                  icon: Icon(Icons.open_in_full, size: 16, color: gold),
                ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            alignment: WrapAlignment.center,
            children: [
              for (final (index, value) in metrics.indexed)
                vitalTag(
                  value?.name ?? const ['气血', '内力', '经验'][index],
                  value?.value ?? '—',
                ),
              if (cultivating != null)
                vitalTag('修为', cultivating.value),
              vitalTag('潜能', potential?.value ?? '—'),
            ],
          ),
        ],
      ),
    );
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Center(child: SingleChildScrollView(child: card)),
      ),
    );
  }
}
