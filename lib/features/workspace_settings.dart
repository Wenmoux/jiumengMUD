// [INPUT]: Workspace 的偏好设置回调、当前连接与媒体设置。
// [OUTPUT]: 机枢设置页、共享标题和可按可见区域按需构建的分组列表。
// [POS]: 桌面侧栏与窄屏页签共用页面状态。设置组按内容栏宽排布。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceSettingsScreen on _WorkspaceState {
  Widget _settingsContent({required bool wide}) {
    final gold = Jianghu.gold(context);
    return Column(
      children: [
        if (!wide)
          DecoratedBox(
            decoration: BoxDecoration(
              color: Jianghu.well(context),
              border: Border(
                bottom: BorderSide(color: gold.withValues(alpha: .28)),
              ),
            ),
            child: TabBar(
              labelColor: gold,
              unselectedLabelColor: Jianghu.muted(context),
              indicatorColor: gold,
              indicatorWeight: 2.5,
              indicatorSize: TabBarIndicatorSize.label,
              dividerColor: Colors.transparent,
              labelPadding: EdgeInsets.zero,
              labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFamilyFallback: Jianghu.serif,
              ),
              unselectedLabelStyle: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontSize: 13),
              tabs: const [
                Tab(height: 40, text: '外观'),
                Tab(height: 40, text: '媒体'),
                Tab(height: 40, text: '聊天'),
                Tab(height: 40, text: '参数'),
                Tab(height: 40, text: '自动化'),
                Tab(height: 40, text: '行迹'),
              ],
            ),
          ),
        Expanded(
          key: const ValueKey('settings-pages'),
          child: InkWashBackdrop(
            child: TabBarView(
              children: [
                _appearanceSettings(),
                _mediaSettingsPage(),
                _chatSettingsPage(),
                _connectionSettingsPage(),
                _automationSettingsPage(),
                _chronicleSettingsPage(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _chronicleSettingsPage() => ChronicleStatsView(
    tracker: chronicle,
    playerAvatar: widget.playerAvatar,
    currentCharacterName: chronicle.resolvedCharacterName,
    currentSectName: characterFolio.sectLabel,
  );

  Widget _settingsPage({
    required String title,
    String? subtitle,
    List<Widget> groups = const [],
    Widget? lead,
    Widget? sliver,
  }) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 700;
      final preferredInset = wide ? 24.0 : 12.0;
      final inset = math.max(preferredInset, (box.maxWidth - 1120) / 2);
      final width = box.maxWidth - 2 * inset;
      final columns = width >= 660 ? 2 : 1;
      final gold = Jianghu.gold(context);
      final padding = EdgeInsets.fromLTRB(inset, wide ? 20 : 14, inset, 28);
      final children = [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Row(
              spacing: 10,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 3,
                  height: columns == 2 ? 22 : 18,
                  decoration: BoxDecoration(
                    color: gold,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: columns == 2 ? 24 : 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.8,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? gold
                        : Jianghu.ink(context),
                    fontFamilyFallback: Jianghu.serif,
                  ),
                ),
                Expanded(child: Divider(color: gold.withValues(alpha: .28))),
              ],
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(left: 13),
                child: Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Jianghu.muted(context),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        ?lead,
        if (lead != null && groups.isNotEmpty) const SizedBox(height: 14),
        if (groups.isNotEmpty) _settingsGroups(groups),
      ];
      if (sliver == null) {
        return ListView(
          key: PageStorageKey(title),
          padding: padding,
          children: children,
        );
      }
      return CustomScrollView(
        key: PageStorageKey(title),
        slivers: [
          SliverPadding(
            padding: padding,
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverList.list(children: children),
                sliver,
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _appearanceSettings() => _settingsPage(
    title: '纸墨与衣冠',
    subtitle: '择一方纸墨色调，调校阅读字幅与侠客形象',
    lead: _SettingsGroup('山河画卷', [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: LayoutBuilder(
          builder: (context, box) {
            final count = box.maxWidth >= 520 ? 4 : 2;
            const gap = 10.0;
            final width = (box.maxWidth - (count - 1) * gap) / count;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final skin in VisualPreferences.skins.entries)
                  SizedBox(
                    width: width,
                    child: _skinCard(skin.key, skin.value.$1, skin.value.$2),
                  ),
              ],
            );
          },
        ),
      ),
    ]),
    groups: [
      _SettingsGroup('人物头像', [
        _AvatarPicker(
          selected: widget.playerAvatar,
          select: (id) => widget.updateAppearance(avatar: id),
        ),
      ]),
      _SettingsGroup('文字与消息', [
        _settingRow(
          title: '阅读字体',
          leading: const Icon(Icons.font_download_outlined),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: Jianghu.wellDecoration(context, radius: 6),
            child: DropdownButton<String>(
              isExpanded: true,
              underline: const SizedBox.shrink(),
              dropdownColor: Jianghu.elevated(context),
              borderRadius: BorderRadius.circular(6),
              value: widget.readingFont,
              items: const [
                DropdownMenuItem(value: 'default', child: Text('系统')),
                DropdownMenuItem(value: 'serif', child: Text('衬线')),
                DropdownMenuItem(value: 'kai', child: Text('马善政毛笔')),
                DropdownMenuItem(value: 'mono', child: Text('等宽')),
              ],
              onChanged: (value) =>
                  value == null ? null : widget.updateAppearance(font: value),
            ),
          ),
        ),
        _settingRow(
          title: '正文字号',
          subtitle: '${(widget.fontScale * 100).round()}%',
          leading: const Icon(Icons.format_size),
          child: Slider(
            min: .86,
            max: 1.3,
            divisions: 11,
            value: widget.fontScale,
            onChanged: (value) => widget.updateAppearance(scale: value),
          ),
        ),
        _settingRow(
          title: '顶部消息高度',
          subtitle: '${widget.chatPreviewHeight.round()} 像素',
          leading: const Icon(Icons.vertical_align_top),
          child: Slider(
            min: 52,
            max: 140,
            divisions: 22,
            value: widget.chatPreviewHeight,
            onChanged: (value) => widget.updateAppearance(previewHeight: value),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('appearance-portrait-switch'),
          title: const Text('竖屏布局'),
          subtitle: const Text('切换手机竖屏 / 桌面宽屏排版'),
          value: widget.portraitLayout,
          onChanged: _setPortraitPreview,
        ),
      ]),
    ],
  );

  Widget _skinCard(String id, String title, String subtitle) {
    final selected = visualPreferences.skin == id;
    final dark = id == 'ink' || id == 'night';
    final base = switch (id) {
      'jade' => const Color(0xffe1eae4),
      'ink' => const Color(0xff131c20),
      'night' => const Color(0xff121d2b),
      _ => const Color(0xffefe8d8),
    };
    final surface = switch (id) {
      'jade' => const Color(0xfff3f8f4),
      'ink' => const Color(0xff1d282d),
      'night' => const Color(0xff1b2b3d),
      _ => const Color(0xfffaf6ec),
    };
    final ink = dark ? const Color(0xffe7e3d6) : const Color(0xff26211d);
    final accent = switch (id) {
      'ink' => const Color(0xffd4b56e),
      'night' => const Color(0xffa4c3dc),
      'jade' => const Color(0xff2f6657),
      _ => const Color(0xffa4372a),
    };
    return Semantics(
      selected: selected,
      button: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          boxShadow: [
            BoxShadow(
              color: (selected ? accent : Colors.black).withValues(
                alpha: selected ? .24 : .12,
              ),
              blurRadius: selected ? 10 : 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: BorderSide(
              color: selected ? accent : Jianghu.line(context),
              width: selected ? 1.8 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [surface, base],
              ),
            ),
            child: InkWell(
              onTap: () => _updateVisual(visualPreferences.copyWith(skin: id)),
              child: CustomPaint(
                painter: _SkinScrollPainter(
                  accent: accent,
                  ink: ink,
                  selected: selected,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        spacing: 5,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                color: ink,
                                fontWeight: FontWeight.w700,
                                fontFamilyFallback: Jianghu.serif,
                              ),
                            ),
                          ),
                          if (selected)
                            Icon(Icons.check_circle, color: accent, size: 16),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: dark
                              ? const Color(0xff9eb0ab)
                              : const Color(0xff6b6054),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        spacing: 4,
                        children: [
                          for (final color in [
                            ink,
                            accent,
                            Color.lerp(base, ink, .32)!,
                          ])
                            Expanded(
                              child: Container(
                                height: 4,
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(2),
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
        ),
      ),
    );
  }

  Widget _mediaSettingsPage() => _settingsPage(
    title: '声色与侠影',
    subtitle: '自定山河背景、古风乐曲与战斗水墨演出',
    lead: _MediaSettings(
      effects: _SettingsGroup('刀光剑影', [_combatSettings()]),
      changed: () {
        if (mounted) _refresh(() {});
      },
    ),
  );

  Widget _chatSettingsPage() => _settingsPage(
    title: '传音与尺素',
    subtitle: '过滤江湖杂音，清静览阅传音频道',
    groups: [
      _SettingsGroup('聊天快捷按钮', [
        ListTile(
          title: const Text('编辑聊天工具栏'),
          subtitle: const Text('修改道友、信笺、舆图等六个默认按钮的名称和命令。'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _editChatUtilityButtons,
        ),
      ]),
      if (widget.session.isAnsi)
        _SettingsGroup('频道归属', [
          ListTile(
            title: const Text('设置频道分类'),
            subtitle: const Text('支持 * 批量归类，单独频道优先。仅用于当前区服的新消息。'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _automationSheet<void>(
              context,
              '频道归属',
              (_) => _ChannelEditor(widget.session),
            ),
          ),
        ]),
      _SettingsGroup('聊天屏蔽', [_chatFilterSettings()]),
      _SettingsGroup('频道说明', [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
          child: Column(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (tag, desc, cat) in const [
                ('综', '全部江湖消息总览', ChatCategory.all),
                ('系', '系统公告与状态提示', ChatCategory.system),
                ('玩', '世界、门派等玩家发言', ChatCategory.player),
                ('谣', '江湖轶闻与市井谣言', ChatCategory.rumor),
                ('活', '挖宝、科举、钓鱼等活动播报', ChatCategory.activity),
              ])
                Row(
                  spacing: 10,
                  children: [
                    Container(
                      width: 24,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _categoryColor(cat).withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: _categoryColor(cat).withValues(alpha: .52),
                        ),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _categoryColor(cat),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(desc, style: const TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
              const SizedBox(height: 2),
              Text(
                '发送频道可在传音输入框左侧随时切换。',
                style: TextStyle(fontSize: 11.5, color: Jianghu.muted(context)),
              ),
            ],
          ),
        ),
      ]),
    ],
  );

  Future<void> _exportDebugTrace() async {
    final text = widget.session.exportDebugTrace();
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('暂无诊断记录')));
      return;
    }
    try {
      final location = await getSaveLocation(
        suggestedName: '旧梦泥巴-调试-${DateTime.now().millisecondsSinceEpoch}.log',
        acceptedTypeGroups: const [
          XTypeGroup(label: '日志文件', extensions: ['log', 'txt']),
        ],
      );
      if (location == null) return;
      await File(location.path).writeAsString('$text\n', flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('原始日志已导出：${location.path}')));
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('日志导出失败：$error')));
      }
    }
  }

  void _clearDebugTrace() {
    final count = widget.session.debugTrace.length;
    if (count == 0) return;
    widget.session.clearDebugTrace();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已清除 $count 条原始日志')));
    }
  }

  Widget _connectionSettingsPage() => _settingsPage(
    title: '行走与连接',
    subtitle: '管理协议连接、自动重连与横竖屏切换',
    groups: [
      _SettingsGroup('区服连接', [
        _settingRow(
          title: '连接超时',
          subtitle: '${widget.session.connectTimeout.inSeconds} 秒',
          leading: const Icon(Icons.timer_outlined),
          child: Slider(
            min: 5,
            max: 60,
            divisions: 11,
            value: widget.session.connectTimeout.inSeconds.toDouble(),
            onChanged: (value) => _refresh(
              () => widget.session.setConnectTimeout(
                Duration(seconds: value.round()),
              ),
            ),
          ),
        ),
        if (widget.openAccounts != null)
          ListTile(
            title: const Text('角色会话'),
            leading: const Icon(Icons.switch_account_outlined),
            onTap: widget.openAccounts,
          ),
        if (widget.androidBackground case final background?
            when background.supported)
          ListenableBuilder(
            listenable: background,
            builder: (context, _) => Column(
              children: [
                SwitchListTile(
                  title: const Text('安卓后台保活'),
                  subtitle: Text(
                    background.error.isNotEmpty
                        ? background.error
                        : !background.enabled
                        ? '连接期间可使用常驻通知和 CPU 唤醒锁'
                        : '保持 ${background.count} 个会话${background.notifications == false ? ' · 系统通知未授权' : ''}',
                  ),
                  value: background.enabled,
                  onChanged: background.ready && !background.busy
                      ? background.setEnabled
                      : null,
                ),
                ListTile(
                  title: const Text('忽略电池优化'),
                  subtitle: Text(switch (background.exempt) {
                    true => '系统已豁免',
                    false => '尚未豁免，点击打开系统授权',
                    null => '等待读取系统状态',
                  }),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: background.batterySettings,
                ),
              ],
            ),
          ),
        ListTile(
          title: Text('协议：${widget.session.protocolId.toUpperCase()}'),
          subtitle: Text(_statusLabel(widget.session)),
        ),
        SwitchListTile(
          title: const Text('断线后自动重连'),
          subtitle: const Text('恢复角色后观察场景，不重放行事命令'),
          value: widget.autoReconnect,
          onChanged: widget.setAutoReconnect,
        ),
        SwitchListTile(
          title: const Text('命令回显'),
          subtitle: const Text('默认关闭，敏感输入始终不回显'),
          value: widget.session.commandEcho,
          onChanged: (value) {
            widget.session.setCommandEcho(value);
            ClientPreferences.instance.save(commandEcho: value);
          },
        ),
        SwitchListTile(
          key: const ValueKey('debug-trace-switch'),
          title: const Text('Debug 原始日志'),
          subtitle: const Text('记录发送命令、原始回执和解析事件，默认关闭且自动脱敏'),
          value: widget.debugTrace,
          onChanged: widget.setDebugTrace,
        ),
        ListTile(
          enabled: widget.debugTrace && widget.session.debugTrace.length > 0,
          leading: const Icon(Icons.file_download_outlined),
          title: const Text('导出原始日志'),
          subtitle: Text(
            widget.session.debugTrace.length == 0
                ? '暂无记录'
                : '当前 ${widget.session.debugTrace.length} 条，可直接分享给开发者',
          ),
          onTap: widget.debugTrace ? _exportDebugTrace : null,
        ),
        ListTile(
          key: const ValueKey('debug-trace-clear'),
          enabled: widget.session.debugTrace.length > 0,
          leading: const Icon(Icons.delete_sweep_outlined),
          title: const Text('清除原始日志'),
          subtitle: const Text('只清除当前会话的 Debug 缓冲，不影响聊天和自动任务记录'),
          onTap: _clearDebugTrace,
        ),
      ]),
      _SettingsGroup('窗口与出境', [
        SwitchListTile(
          title: const Text('竖屏布局'),
          subtitle: const Text('Windows 与手机共用同一房间排版'),
          value: widget.portraitLayout,
          onChanged: _setPortraitPreview,
        ),
        if (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.windows)
          ListTile(
            title: const Text('系统画中画'),
            leading: const Icon(Icons.picture_in_picture_alt),
            onTap: _enterSystemMini,
          ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('返回选区'),
          onTap: widget.leave,
        ),
      ]),
      if (widget.multiAccount case final ma?)
        _SettingsGroup('多账号视图与群令', [
          ListenableBuilder(
            listenable: ma,
            builder: (context, _) {
              final cfg = ma.config;
              return Column(
                children: [
                  _settingRow(
                    title: 'PC 端默认视图',
                    subtitle: '玉签顶栏全宽单号 / 主副 7:3 非对称分屏',
                    leading: const Icon(Icons.view_quilt_outlined),
                    child: SegmentedButton<PcMultiAccountStyle>(
                      segments: const [
                        ButtonSegment(
                          value: PcMultiAccountStyle.tabs,
                          label: Text('玉签单卷'),
                        ),
                        ButtonSegment(
                          value: PcMultiAccountStyle.split73,
                          label: Text('主副分屏'),
                        ),
                      ],
                      selected: {cfg.pcStyle},
                      onSelectionChanged: (values) {
                        if (values.isNotEmpty) ma.setPcStyle(values.first);
                      },
                    ),
                  ),
                  _settingRow(
                    title: '群令错峰间隔',
                    subtitle: '${cfg.staggerMs} ms',
                    leading: const Icon(Icons.bolt_outlined),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final ms in const [0, 200, 300, 500])
                          ChoiceChip(
                            label: Text('${ms}ms'),
                            selected: cfg.staggerMs == ms,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => ma.setStaggerMs(ms),
                          ),
                      ],
                    ),
                  ),
                  _settingRow(
                    title: '低血告警阈值',
                    subtitle: '${(cfg.lowHpThreshold * 100).round()}%',
                    leading: const Icon(Icons.favorite_border),
                    child: Slider(
                      min: 0.15,
                      max: 0.50,
                      divisions: 7,
                      value: cfg.lowHpThreshold.clamp(0.15, 0.50),
                      onChanged: ma.setLowHpThreshold,
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.healing_outlined),
                    title: const Text('一键急救指令'),
                    subtitle: Text(cfg.healCommand),
                    trailing: const Icon(Icons.edit_outlined, size: 18),
                    onTap: () async {
                      final ctrl = TextEditingController(text: cfg.healCommand);
                      final saved = await showDialog<String>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          title: const Text('设置一键急救指令'),
                          content: TextField(
                            controller: ctrl,
                            autofocus: true,
                            decoration: const InputDecoration(
                              hintText: '例如：exert recover',
                            ),
                            onSubmitted: (v) => Navigator.pop(dialogContext, v),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () =>
                                  Navigator.pop(dialogContext, ctrl.text),
                              child: const Text('保存'),
                            ),
                          ],
                        ),
                      );
                      ctrl.dispose();
                      if (saved != null && saved.trim().isNotEmpty) {
                        await ma.setHealCommand(saved);
                      }
                    },
                  ),
                ],
              );
            },
          ),
        ]),
      _SettingsGroup('网页访问', [
        SwitchListTile(
          title: const Text('远程网页'),
          subtitle: Text(
            widget.remoteRunning
                ? '本机端口 ${widget.remoteUrl?.port ?? ""}'
                : '开启后生成临时访问链接',
          ),
          value: widget.remoteRunning,
          onChanged: (_) => widget.toggleRemote(),
        ),
        if (widget.remoteRunning &&
            defaultTargetPlatform == TargetPlatform.windows)
          SwitchListTile(
            title: const Text('Cloudflare 临时公网访问'),
            subtitle: Text(
              widget.tunnelStarting
                  ? '正在连接 Cloudflare…'
                  : '通过本机 cloudflared 转发，关闭后公网链接失效',
            ),
            value: widget.tunnelUrl != null || widget.tunnelStarting,
            onChanged: (_) => widget.toggleTunnel(),
          ),
        if ((widget.tunnelUrl ?? widget.remoteUrl) case final url?)
          ListTile(
            title: Text(widget.tunnelUrl == null ? '复制本机访问链接' : '复制公网访问链接'),
            subtitle: const Text('链接包含访问令牌，关闭后失效'),
            trailing: const Icon(Icons.copy_outlined),
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: url.toString()));
              if (!mounted) return;
              ScaffoldMessenger.of(context)
                ..removeCurrentSnackBar()
                ..showSnackBar(const SnackBar(content: Text('已复制访问链接')));
            },
          ),
      ]),
      const _SettingsGroup('备份与更新', [WorkspaceTransfer()]),
    ],
  );

  Widget _settingsScreen() => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 900;
      return DefaultTabController(
        initialIndex: _settingsIndexOnOpen,
        length: 6,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _closeSettings,
          },
          child: FocusScope(
            autofocus: true,
            child: ColoredBox(
              color: Jianghu.paper(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _settingsMasthead(wide),
                  Divider(height: 1, color: Jianghu.line(context)),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (wide) ...[
                          SizedBox(width: 176, child: _settingsIndex()),
                          VerticalDivider(
                            width: 1,
                            color: Jianghu.line(context),
                          ),
                        ],
                        Expanded(
                          key: const ValueKey('settings-content'),
                          child: _settingsContent(wide: wide),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  void _closeSettings() => _refresh(() {
    _automationPage = null;
    _pageAliases = null;
    _settingsIndexOnOpen = 0;
    settingsOpen = false;
  });

  Widget _settingsMasthead(bool wide) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Jianghu.bronzeTint(context).withValues(alpha: .72),
          Jianghu.raised(context),
        ],
      ),
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(wide ? 22 : 12, 7, 10, 7),
      child: Row(
        spacing: 10,
        children: [
          const InkSeal('机枢', size: 30),
          Expanded(
            child: Text(
              '机枢设置',
              style: TextStyle(
                fontSize: wide ? 22 : 19,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Jianghu.gold(context)
                    : Jianghu.ink(context),
                fontFamilyFallback: Jianghu.serif,
                letterSpacing: 2.2,
              ),
            ),
          ),
          TextButton.icon(
            key: const ValueKey('switch-workspace-style'),
            onPressed: () {
              widget.setTerminalMode(!widget.terminalMode);
              _closeSettings();
            },
            icon: Icon(
              widget.terminalMode ? Icons.dashboard_outlined : Icons.terminal,
            ),
            label: Text(widget.terminalMode ? '工作台' : '终端样式'),
          ),
          IconButton(
            onPressed: _closeSettings,
            tooltip: '返回江湖',
            style: IconButton.styleFrom(
              backgroundColor: Jianghu.tile(context),
              side: BorderSide(color: Jianghu.line(context)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
              minimumSize: const Size(34, 34),
              padding: EdgeInsets.zero,
            ),
            icon: Icon(Icons.close, size: 18, color: Jianghu.gold(context)),
          ),
        ],
      ),
    ),
  );

  Widget _settingsIndex() => ColoredBox(
    color: Jianghu.well(context),
    child: Builder(
      builder: (context) {
        final controller = DefaultTabController.of(context);
        return AnimatedBuilder(
          animation: controller,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            children: [
              for (final (index, title, subtitle, icon) in const [
                (0, '外观', '文字、立绘与画面', Icons.brush_outlined),
                (1, '媒体', '背景与音乐', Icons.library_music_outlined),
                (2, '聊天', '频道与关键词', Icons.forum_outlined),
                (3, '参数', '连接与操作', Icons.tune_outlined),
                (4, '自动化', '触发器与机器人', Icons.auto_mode_outlined),
                (5, '行迹', '岁华统计与战报', Icons.auto_stories_outlined),
              ]) ...[
                _settingsIndexItem(
                  controller: controller,
                  index: index,
                  title: title,
                  subtitle: subtitle,
                  icon: icon,
                ),
                const SizedBox(height: 6),
              ],
            ],
          ),
        );
      },
    ),
  );

  Widget _settingsIndexItem({
    required TabController controller,
    required int index,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final selected = controller.index == index;
    final gold = Jianghu.gold(context);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: selected ? gold.withValues(alpha: .58) : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => controller.animateTo(index),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected ? gold : Jianghu.muted(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: selected ? gold : Jianghu.ink(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: Jianghu.muted(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _settingsGroups(List<Widget> groups) => LayoutBuilder(
  builder: (_, box) {
    const gap = 14.0;
    final width = box.maxWidth >= 660 ? (box.maxWidth - gap) / 2 : box.maxWidth;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final group in groups) SizedBox(width: width, child: group),
      ],
    );
  },
);

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup(this.title, this.children);

  final String title;
  final List<Widget> children;

  static Widget _heading(BuildContext context, String title) => DecoratedBox(
    decoration: BoxDecoration(
      color: Jianghu.bronzeTint(context).withValues(alpha: .42),
      border: Border(
        bottom: BorderSide(color: Jianghu.line(context).withValues(alpha: .65)),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      child: _PanelCaption(title),
    ),
  );

  static Widget sliver(
    BuildContext context,
    String title,
    int count,
    IndexedWidgetBuilder builder,
  ) {
    // 一屏内的短列表随标题一起构建，保存后即可定位到新条目。
    if (count <= 6) {
      return SliverToBoxAdapter(
        child: _SettingsGroup(title, [
          for (var i = 0; i < count; i++) builder(context, i),
        ]),
      );
    }
    return DecoratedSliver(
      decoration: Jianghu.panelDecoration(context, radius: 7),
      sliver: SliverList.builder(
        itemCount: count + 1,
        itemBuilder: (context, index) => index == 0
            ? Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _heading(context, title),
              )
            : Material(
                type: MaterialType.transparency,
                child: builder(context, index - 1),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: Jianghu.panelDecoration(context, radius: 7),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(context, title),
            const SizedBox(height: 4),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class _SkinScrollPainter extends CustomPainter {
  const _SkinScrollPainter({
    required this.accent,
    required this.ink,
    required this.selected,
  });

  final Color accent;
  final Color ink;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final ridge = Path()
      ..moveTo(size.width * .34, size.height)
      ..quadraticBezierTo(
        size.width * .68,
        size.height * .46,
        size.width,
        size.height * .72,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      ridge,
      Paint()..color = (selected ? accent : ink).withValues(alpha: .09),
    );
    final corner = Paint()
      ..color = (selected ? accent : ink).withValues(
        alpha: selected ? .45 : .18,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const m = 4.0;
    const l = 5.5;
    final p = Path()
      ..moveTo(m, m + l)
      ..lineTo(m, m)
      ..lineTo(m + l, m)
      ..moveTo(size.width - m - l, size.height - m)
      ..lineTo(size.width - m, size.height - m)
      ..lineTo(size.width - m, size.height - m - l);
    canvas.drawPath(p, corner);
  }

  @override
  bool shouldRepaint(_SkinScrollPainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.ink != ink ||
      oldDelegate.selected != selected;
}

class _AvatarPicker extends StatefulWidget {
  const _AvatarPicker({required this.selected, required this.select});

  final String selected;
  final ValueChanged<String> select;

  @override
  State<_AvatarPicker> createState() => _AvatarPickerState();
}

class _AvatarPickerState extends State<_AvatarPicker> {
  bool _expanded = false;

  bool get _isCustomFile => widget.selected.startsWith('file:');

  String _portraitName(String id) {
    if (id.startsWith('file:')) return '自定义本地头像';
    return id == 'default' ? '默认头像' : '侠客 ${playerAvatarIds.indexOf(id)}';
  }

  Future<void> _pickCustomImage() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: '头像图片',
          extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
        ),
      ],
    );
    if (file == null || file.path.trim().isEmpty) return;
    widget.select('file:${file.path.trim()}');
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
    child: LayoutBuilder(
      builder: (context, box) {
        const gap = 4.0;
        final columns = ((box.maxWidth + gap) ~/ 48).clamp(1, 6);
        final width = (box.maxWidth - (columns - 1) * gap) / columns;
        final choices = _expanded
            ? List<String>.from(playerAvatarIds)
            : playerAvatarIds.take(columns).toList();
        if (!_expanded &&
            !_isCustomFile &&
            !choices.contains(widget.selected)) {
          choices[columns - 1] = widget.selected;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isCustomFile) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: Jianghu.wellDecoration(context, radius: 6),
                child: Row(
                  spacing: 8,
                  children: [
                    _PlayerPortrait(id: widget.selected, size: 36),
                    Expanded(
                      child: Text(
                        widget.selected.substring(5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Jianghu.ink(context),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => widget.select('default'),
                      child: const Text('恢复默认'),
                    ),
                  ],
                ),
              ),
            ],
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final id in choices)
                  SizedBox(width: width, height: 45, child: _choice(id)),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _portraitName(widget.selected),
                    style: TextStyle(color: Jianghu.muted(context)),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('avatar-pick-custom'),
                  onPressed: _pickCustomImage,
                  icon: const Icon(Icons.photo_library_outlined, size: 15),
                  label: const Text('自选图片'),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 17,
                  ),
                  label: Text(_expanded ? '收起头像' : '所有头像'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Widget _choice(String id) {
    final active = id == widget.selected;
    final accent = Jianghu.cinnabar(context);
    return Semantics(
      selected: active,
      button: true,
      child: Tooltip(
        message: _portraitName(id),
        child: Material(
          color: active ? accent.withValues(alpha: .13) : Jianghu.well(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(
              color: active ? accent : Jianghu.line(context),
              width: active ? 1.4 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => widget.select(id),
            child: Stack(
              alignment: Alignment.center,
              children: [
                _PlayerPortrait(id: id, size: 33),
                if (active)
                  Positioned(
                    right: 2,
                    bottom: 2,
                    child: Icon(Icons.check_circle, size: 12, color: accent),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerPortrait extends StatelessWidget {
  const _PlayerPortrait({required this.id, required this.size});

  final String id;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      Icons.person_outline,
      size: size * .72,
      color: Jianghu.gold(context),
    );
    if (id.startsWith('file:')) {
      final path = id.substring(5).trim();
      final file = File(path);
      if (path.isNotEmpty && file.existsSync()) {
        return ClipOval(
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      }
      return fallback;
    }
    return id == 'default'
        ? fallback
        : ClipOval(
            child: Image.asset(
              'assets/portraits/player/$id.webp',
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
          );
  }
}
