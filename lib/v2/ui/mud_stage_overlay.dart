/*
 * [INPUT]: 当前阅读舞台内容、统一弹窗请求（属性/hp/score、背包、舆图GPS、对象交互、竖屏聊天、命令输入、服务端弹窗）与工作区色板。
 * [OUTPUT]: 参考原版旧梦 _roomPaperSlot + _paperCard 的统一区域约束弹窗宿主页。
 * [POS]: 挂载于桌面中卷、手机竖屏右中阅读区及终端正文区内；所有游戏弹窗均约束在同一阅读舞台区域，不侵占全屏与周边控制栏。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

enum _StagePanelKind { attributes, inventory, map, chat, entity, command }

class _StagePanelRequest {
  const _StagePanelRequest({
    required this.kind,
    required this.title,
    this.initialTab,
    this.entity,
    this.preferredWidth = 680,
    this.compactForm = false,
  });

  final _StagePanelKind kind;
  final String title;
  final String? initialTab;
  final MudRoomEntity? entity;
  final double preferredWidth;
  final bool compactForm;

  String get sealChar {
    switch (kind) {
      case _StagePanelKind.attributes:
        return '属';
      case _StagePanelKind.inventory:
        return '囊';
      case _StagePanelKind.map:
        return '舆';
      case _StagePanelKind.chat:
        return '传';
      case _StagePanelKind.entity:
        return entity?.hostile == true ? '敌' : '物';
      case _StagePanelKind.command:
        return '令';
    }
  }
}

/// 统一舞台约束宿主：覆盖在场景/见闻或终端正文之上，绝不覆盖外围导航栏、人物卡、指令格与底栏。
class _StagePaperHost extends StatelessWidget {
  const _StagePaperHost({
    required this.child,
    required this.palette,
    required this.snapshot,
    required this.profile,
    required this.phase,
    required this.settings,
    required this.runtime,
    required this.actions,
    this.panel,
    this.narrow = false,
    this.expanded = false,
    this.onToggleExpand,
    this.onClose,
    this.onOpenFolio,
    this.onCommand,
  });

  final Widget child;
  final MudChromePalette palette;
  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudSessionPhase phase;
  final MudUiSettings settings;
  final MudSessionRuntimeView runtime;
  final MudWorkspaceActions actions;
  final _StagePanelRequest? panel;
  final bool narrow;
  final bool expanded;
  final VoidCallback? onToggleExpand;
  final VoidCallback? onClose;
  final VoidCallback? onOpenFolio;
  final ValueChanged<String>? onCommand;

  @override
  Widget build(BuildContext context) {
    final active = panel;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(excluding: active != null, child: child),
        if (active != null) ...[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
            child: ColoredBox(
              color: Colors.black.withValues(
                alpha: palette.isDark ? 0.42 : 0.16,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, stage) {
              final pad = narrow ? 4.0 : 8.0;
              final availW = (stage.maxWidth - pad * 2).clamp(0.0, 2400.0);
              final availH = (stage.maxHeight - pad * 2).clamp(0.0, 2400.0);
              final targetW = narrow || expanded
                  ? availW
                  : active.preferredWidth.clamp(0.0, availW);
              final fillStage = !active.compactForm;
              final align = fillStage
                  ? Alignment.topCenter
                  : (active.kind == _StagePanelKind.command
                        ? Alignment.bottomCenter
                        : Alignment.center);

              return Padding(
                padding: EdgeInsets.all(pad),
                child: Align(
                  alignment: align,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: availW,
                      maxHeight: availH,
                    ),
                    child: SizedBox(
                      width: targetW,
                      height: fillStage ? availH : null,
                      child: CallbackShortcuts(
                        bindings: {
                          const SingleActivator(LogicalKeyboardKey.escape):
                              ?onClose,
                        },
                        child: DecoratedBox(
                          key: ValueKey('stage-panel-${active.kind.name}'),
                          decoration: BoxDecoration(
                            color: palette.panel,
                            border: Border.all(
                              color: active.entity?.hostile == true
                                  ? palette.danger
                                  : palette.gold.withValues(alpha: 0.78),
                              width: 1.2,
                            ),
                            borderRadius: BorderRadius.circular(5),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: palette.isDark ? 0.46 : 0.15,
                                ),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Material(
                              color: Colors.transparent,
                              child: Column(
                                mainAxisSize: fillStage
                                    ? MainAxisSize.max
                                    : MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildHeader(active),
                                  if (fillStage)
                                    Expanded(
                                      child: ColoredBox(
                                        color: palette.terminal,
                                        child: _buildBody(context, active),
                                      ),
                                    )
                                  else
                                    Flexible(
                                      child: ColoredBox(
                                        color: palette.terminal,
                                        child: _buildBody(context, active),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildHeader(_StagePanelRequest active) {
    final isDanger = active.entity?.hostile == true;
    final accent = isDanger ? palette.danger : palette.accent;
    return Container(
      height: narrow ? 32 : 36,
      padding: EdgeInsets.symmetric(horizontal: narrow ? 7 : 10),
      decoration: BoxDecoration(
        color: palette.panelHeader,
        border: Border(
          bottom: BorderSide(
            color: (isDanger ? palette.danger : palette.gold).withValues(
              alpha: 0.45,
            ),
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: narrow ? 20 : 22,
            height: narrow ? 20 : 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.accentSoft,
              border: Border.all(color: accent.withValues(alpha: 0.72)),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              active.sealChar,
              style: TextStyle(
                color: accent,
                fontFamilyFallback: MudChromePalette.serifFallback,
                fontSize: narrow ? 10.5 : 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              active.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isDanger ? palette.danger : palette.ink,
                fontFamilyFallback: MudChromePalette.serifFallback,
                fontSize: narrow ? 12.5 : 13.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
              ),
            ),
          ),
          if (active.kind == _StagePanelKind.attributes && onOpenFolio != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: _headerMiniBtn('书卷', onOpenFolio!),
            ),
          if (active.kind == _StagePanelKind.attributes)
            _headerMiniBtn('刷新', () => onCommand?.call('score')),
          if (!narrow && !active.compactForm && onToggleExpand != null)
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: _headerMiniBtn(
                expanded ? '收起窗口' : '展开窗口',
                onToggleExpand!,
              ),
            ),
          const SizedBox(width: 5),
          Tooltip(
            message: '关闭弹窗',
            child: InkWell(
              onTap: onClose,
              borderRadius: BorderRadius.circular(3),
              child: Container(
                width: narrow ? 22 : 24,
                height: narrow ? 22 : 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.terminal,
                  border: Border.all(color: palette.line),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Icon(
                  Icons.close,
                  size: narrow ? 13.5 : 14.5,
                  color: palette.gold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerMiniBtn(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: narrow ? 6 : 8,
          vertical: narrow ? 2 : 3,
        ),
        decoration: BoxDecoration(
          color: palette.terminal,
          border: Border.all(color: palette.line),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: palette.ink,
            fontSize: narrow ? 10 : 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, _StagePanelRequest active) {
    switch (active.kind) {
      case _StagePanelKind.attributes:
        return _StageAttributesBody(
          snapshot: snapshot,
          profile: profile,
          palette: palette,
          inCombat: runtime.inCombat,
          initialTab: active.initialTab,
          compact: narrow,
          onCommand: onCommand,
        );
      case _StagePanelKind.inventory:
        return _InventoryView(
          snapshot: snapshot,
          config: profile?.panelById('inventory'),
          palette: palette,
          onCommand: onCommand,
        );
      case _StagePanelKind.map:
        return _MudGpsMapView(
          gps: runtime.gps,
          room: snapshot.room,
          palette: palette,
          actions: actions,
          onCommand: onCommand,
        );
      case _StagePanelKind.chat:
        return _NativeChatPanel(
          snapshot: snapshot,
          profile: profile,
          phase: phase,
          palette: palette,
          settings: settings,
          onCommand: onCommand,
          onClearChat: actions.onClearChat,
        );
      case _StagePanelKind.entity:
        return _StageEntityBody(
          entity: active.entity!,
          palette: palette,
          onCommand: (cmd) {
            onCommand?.call(cmd);
            onClose?.call();
          },
        );
      case _StagePanelKind.command:
        return _StageCommandBody(
          palette: palette,
          settings: settings,
          history: runtime.commandHistory,
          sendError: runtime.lastSendError,
          onSubmit: (cmd) {
            onCommand?.call(cmd);
            onClose?.call();
          },
        );
    }
  }
}

/// 约束在统一舞台内的属性 / hp / score / 装备分栏面板
class _StageAttributesBody extends StatefulWidget {
  const _StageAttributesBody({
    required this.snapshot,
    required this.profile,
    required this.palette,
    required this.inCombat,
    this.initialTab,
    this.compact = false,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final bool inCombat;
  final String? initialTab;
  final bool compact;
  final ValueChanged<String>? onCommand;

  @override
  State<_StageAttributesBody> createState() => _StageAttributesBodyState();
}

class _StageAttributesBodyState extends State<_StageAttributesBody> {
  late String _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab ?? 'score';
  }

  @override
  void didUpdateWidget(covariant _StageAttributesBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != null &&
        widget.initialTab != oldWidget.initialTab) {
      _tab = widget.initialTab!;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final wb = widget.profile?.workbench ?? const MudWorkbenchDefinition();
    final statusPanel = widget.profile?.panelById(wb.statusPanelId);
    final cells = _buildStatCells(
      widget.snapshot.attributes,
      statusPanel,
      palette,
    );
    final tabs = const [
      ('hp', '行气 · hp', 'hp'),
      ('score', '名录 · score', 'score'),
      ('equip', '兵甲 · equip', 'equip'),
    ];
    final equipped = widget.snapshot.inventory
        .where(
          (i) =>
              i.location.trim().toLowerCase() == 'equipment' ||
              i.category == '兵器' ||
              i.category == '防具',
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 6 : 10,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: palette.panel,
            border: Border(bottom: BorderSide(color: palette.line)),
          ),
          child: Row(
            children: [
              for (final t in tabs)
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: InkWell(
                    onTap: () {
                      setState(() => _tab = t.$1);
                      widget.onCommand?.call(t.$3);
                    },
                    borderRadius: BorderRadius.circular(3),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.compact ? 7 : 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _tab == t.$1
                            ? palette.accentSoft
                            : palette.terminal,
                        border: Border.all(
                          color: _tab == t.$1 ? palette.accent : palette.line,
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        widget.compact ? t.$2.split(' · ').first : t.$2,
                        style: TextStyle(
                          color: _tab == t.$1 ? palette.accent : palette.ink,
                          fontSize: widget.compact ? 10.5 : 11.5,
                          fontWeight: _tab == t.$1
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              if (widget.inCombat)
                _tagChip('战斗中', palette.danger, palette.accentSoft),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.all(widget.compact ? 6 : 8),
            children: [
              if (_tab == 'equip') ...[
                Text(
                  '当前兵甲与佩戴',
                  style: TextStyle(
                    color: palette.accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                if (equipped.isEmpty)
                  Text(
                    '暂无已解析装备数据，点击上方「兵甲 · equip」向服务端查询。',
                    style: TextStyle(color: palette.muted, fontSize: 11),
                  )
                else
                  for (final item in equipped)
                    Container(
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: palette.panel,
                        border: Border.all(color: palette.line),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.name,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              _tagChip(
                                item.category,
                                palette.gold,
                                palette.sunken,
                              ),
                            ],
                          ),
                          if (item.fields.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Wrap(
                              spacing: 8,
                              runSpacing: 2,
                              children: [
                                for (final f in item.fields.entries)
                                  Text(
                                    '${f.key}：${f.value}',
                                    style: TextStyle(
                                      color: palette.muted,
                                      fontSize: 10.5,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
              ] else ...[
                if (cells.isNotEmpty) ...[
                  LayoutBuilder(
                    builder: (context, bounds) {
                      final cols = bounds.maxWidth >= 480 ? 3 : 2;
                      return GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: cells.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 4,
                          mainAxisExtent: 28,
                        ),
                        itemBuilder: (_, i) => _CompactStatCell(
                          data: cells[i],
                          palette: palette,
                          tiny: true,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 7),
                ],
                if (_tab == 'score') ...[
                  _AttributesView(
                    snapshot: widget.snapshot,
                    config: null,
                    palette: palette,
                    shrinkWrap: true,
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 约束在统一舞台内的房间对象交互卡片
class _StageEntityBody extends StatelessWidget {
  const _StageEntityBody({
    required this.entity,
    required this.palette,
    required this.onCommand,
  });

  final MudRoomEntity entity;
  final MudChromePalette palette;
  final ValueChanged<String> onCommand;

  List<MudCommand> _resolvedActions() {
    if (entity.actions.isNotEmpty) return entity.actions;
    return [
      MudCommand(
        id: 'look_${entity.id}',
        label: '观察',
        command: 'look ${entity.id}',
        group: '交互',
      ),
      if (entity.hostile) ...[
        MudCommand(
          id: 'check_${entity.id}',
          label: '查探',
          command: 'check ${entity.id}',
          group: '交互',
        ),
        MudCommand(
          id: 'fight_${entity.id}',
          label: '切磋',
          command: 'fight ${entity.id}',
          group: '交互',
        ),
        MudCommand(
          id: 'kill_${entity.id}',
          label: '击杀',
          command: 'kill ${entity.id}',
          group: '交互',
          confirm: true,
        ),
      ] else if (entity.kind == '物件') ...[
        MudCommand(
          id: 'get_${entity.id}',
          label: '拾取',
          command: 'get ${entity.id}',
          group: '交互',
        ),
        MudCommand(
          id: 'open_${entity.id}',
          label: '打开',
          command: 'open ${entity.id}',
          group: '交互',
        ),
      ] else ...[
        MudCommand(
          id: 'ask_${entity.id}',
          label: '打听',
          command: 'ask ${entity.id} about here',
          group: '交互',
        ),
        MudCommand(
          id: 'follow_${entity.id}',
          label: '跟随',
          command: 'follow ${entity.id}',
          group: '交互',
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final actions = _resolvedActions();
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _tagChip(
                entity.kind,
                entity.hostile ? palette.danger : palette.gold,
                entity.hostile ? palette.accentSoft : palette.sunken,
              ),
              if (entity.status.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  entity.status,
                  style: TextStyle(color: palette.muted, fontSize: 11.5),
                ),
              ],
              const Spacer(),
              Text(
                'ID: ${entity.id}',
                style: TextStyle(
                  color: palette.faint,
                  fontFamily: 'monospace',
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final action in actions)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: action.confirm
                        ? palette.danger
                        : palette.ink,
                    backgroundColor: palette.panel,
                    side: BorderSide(
                      color: action.confirm ? palette.danger : palette.line,
                    ),
                    minimumSize: const Size(68, 32),
                  ),
                  onPressed: () async {
                    if (action.confirm) {
                      final ok = await showMudConfirmDialog(
                        context,
                        palette: palette,
                        title: '确认${action.label}',
                        message: '将对「${entity.name}」执行：${action.command}',
                        confirmLabel: '确认${action.label}',
                        danger: true,
                      );
                      if (!ok) return;
                    }
                    onCommand(action.command);
                  },
                  child: Text(action.label),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 竖屏点击 [>_] 在阅读舞台内弹出的轻量命令输入卡（底栏本身保持固定不变）
class _StageCommandBody extends StatelessWidget {
  const _StageCommandBody({
    required this.palette,
    required this.settings,
    required this.history,
    required this.onSubmit,
    this.sendError,
  });

  final MudChromePalette palette;
  final MudUiSettings settings;
  final List<String> history;
  final ValueChanged<String> onSubmit;
  final String? sendError;

  @override
  Widget build(BuildContext context) {
    final recent = history.reversed.take(6).toList();
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (recent.isNotEmpty) ...[
            SizedBox(
              height: 26,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: recent.length,
                separatorBuilder: (_, _) => const SizedBox(width: 5),
                itemBuilder: (_, i) => InkWell(
                  onTap: () => onSubmit(recent[i]),
                  borderRadius: BorderRadius.circular(3),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.panel,
                      border: Border.all(color: palette.line),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      recent[i],
                      style: TextStyle(
                        color: palette.muted,
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          _CommandInput(
            palette: palette,
            settings: settings,
            history: history,
            sendError: sendError,
            placeholder: '输入行走或江湖指令',
            framed: true,
            onCommand: onSubmit,
          ),
        ],
      ),
    );
  }
}
