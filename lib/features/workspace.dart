// [INPUT]: ZJ/ANSI 会话、行迹采集器、终端列宽、结构化档案与端点分类。
// [OUTPUT]: 工作台、终端、远程访问、端点指令槽与动态指令手册、GPS、脚本编辑和任务监控。
// [POS]: 组合工作台与会话浮层。见闻与顶部传音独立保存阅读和跟随状态，指令区共用分类选择状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert' show latin1, utf8, jsonEncode, jsonDecode, JsonEncoder;
import 'dart:async' show StreamSubscription, unawaited;
import 'dart:io' show File;
import 'dart:isolate';
// ignore: deprecated_member_use
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:enough_convert/gbk.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, listEquals;
import 'package:flutter/gestures.dart' show kPrimaryButton;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import '../core/automation.dart';
import '../core/android_background.dart';
import '../core/ansi_commands.dart';
import '../core/ansi_menu_assets.dart';
import '../core/ansi_adapter_rules.dart';
import '../core/ansi_filters.dart';
import '../core/chinese_number.dart';
import '../core/protocol/ansi_chat.dart';
import '../core/protocol/game_protocol.dart' show zjChannelName, classifyChat;
import '../core/automation_models.dart';
import '../core/automation_aliases.dart';
import '../core/automation_replay.dart';
import '../core/legacy_triggers.dart';
import '../core/lua_plugins.dart';
import '../core/lua_plugin_import.dart';
import '../core/lsu_jobs.dart';
import '../core/lsu_approach.dart';
import '../core/script_program.dart';
import '../core/script_lua_call.dart';
import '../core/lsu_dali.dart';
import '../core/models.dart';
import '../core/protocol/zj_region_map.dart';
import '../core/protocol/zj_terminal.dart'
    show wrapTerminalColumns, zjTerminalLabel;
import '../core/protocol/ansi_panels.dart';
import '../core/protocol/ansi_actor.dart';
import '../core/session.dart';
import '../preferences/automation_storage.dart';
import '../preferences/multi_account_preferences.dart';
import '../preferences/preferences.dart';
import '../preferences/visual_preferences.dart';
import 'character_folio_controller.dart';
import 'character_folio_models.dart';
import 'character_folio_panel.dart';
import 'chronicle_tracker.dart';
import 'combat_effects.dart';
import 'game_text.dart';
import 'gps_panel.dart';
import 'gps_transfer.dart';
import 'jianghu_ui.dart';
import 'multi_account_controller.dart';
import 'multi_account_mobile.dart';
import 'workspace_chronicle.dart';
import 'workspace_transfer.dart';

part 'workspace_chat.dart';
part 'workspace_command_bar.dart';
part 'workspace_channel_editor.dart';
part 'workspace_status_grid.dart';
part 'workspace_ansi.dart';
part 'workspace_ansi_editor.dart';
part 'workspace_ansi_button_editor.dart';
part 'workspace_ansi_filters.dart';
part 'workspace_ansi_panels.dart';
part 'workspace_catalog.dart';
part 'workspace_automation.dart';
part 'workspace_automation_transfer.dart';
part 'workspace_script_tasks.dart';
part 'workspace_script_inputs.dart';
part 'workspace_script_pick.dart';
part 'workspace_robot_details.dart';
part 'workspace_robot_editor.dart';
part 'workspace_robot_settings.dart';
part 'workspace_stage_editor.dart';
part 'workspace_script_editor.dart';
part 'workspace_script_sources.dart';
part 'workspace_script_block_editor.dart';
part 'workspace_script_diagram.dart';
part 'workspace_script_trial.dart';
part 'workspace_script_links.dart';
part 'workspace_run_options.dart';
part 'workspace_script_step_editor.dart';
part 'workspace_script_step_model.dart';
part 'workspace_step_picker.dart';
part 'workspace_robot_grid.dart';
part 'workspace_robot_monitor.dart';
part 'workspace_actions.dart';
part 'workspace_character.dart';
part 'workspace_combat.dart';
part 'workspace_command.dart';
part 'workspace_controls.dart';
part 'workspace_deck.dart';
part 'workspace_inventory.dart';
part 'workspace_interaction.dart';
part 'workspace_map.dart';
part 'workspace_gps.dart';
part 'workspace_mini.dart';
part 'workspace_paper.dart';
part 'workspace_portrait.dart';
part 'workspace_scene.dart';
part 'workspace_settings.dart';
part 'workspace_stage.dart';
part 'workspace_titles.dart';
part 'workspace_trigger_editor.dart';
part 'workspace_aliases.dart';
part 'workspace_replay.dart';
part 'workspace_terminal.dart';

const _defaultChatUtilityButtons = <(String, String)>[
  ('道友', 'who -l'),
  ('信笺', 'email'),
  ('舆图', 'maphere -m'),
  ('邸报', 'help anews'),
  ('听风', 'wence'),
  ('机枢', '_settings'),
];
const _defaultStructuredChatUtilityButtons = <(String, String)>[
  ('在线', 'who'),
  ('环顾', 'look'),
  ('看板', 'bbs'),
  ('帮助', 'help'),
];

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    required this.session,
    required this.toggleTheme,
    required this.portraitLayout,
    this.terminalMode = false,
    this.setTerminalMode = ignoreWorkspaceBool,
    this.remoteRunning = false,
    this.remoteUrl,
    this.tunnelUrl,
    this.tunnelStarting = false,
    this.toggleTunnel = ignoreWorkspace,
    this.toggleRemote = ignoreWorkspace,
    this.autoReconnect = false,
    this.setAutoReconnect = ignoreWorkspaceBool,
    required this.setPortraitLayout,
    this.playerAvatar = 'default',
    this.readingFont = 'default',
    this.fontScale = 1,
    this.wallpaper = 'plain',
    this.chatPreviewHeight = 68,
    this.chatFilters = const (categories: <ChatCategory>{}, words: <String>[]),
    this.updateAppearance = ignoreWorkspaceAppearance,
    this.updateChatFilters = ignoreWorkspaceFilters,
    this.visualPreferences = const VisualPreferences(),
    this.updateVisualPreferences = ignoreWorkspaceVisual,
    required this.leave,
    this.openAccounts,
    this.androidBackground,
    this.multiAccount,
    this.chronicle,
    this.foregroundMessages,
    this.hideDesktopTopBar = false,
    this.debugTrace = false,
    this.setDebugTrace = ignoreWorkspaceBool,
  });
  final GameSession session;
  final VoidCallback toggleTheme;
  final bool portraitLayout;
  final bool terminalMode;
  final ValueChanged<bool> setTerminalMode;
  final bool remoteRunning;
  final Uri? remoteUrl;
  final Uri? tunnelUrl;
  final bool tunnelStarting;
  final VoidCallback toggleTunnel;
  final VoidCallback toggleRemote;
  final bool autoReconnect;
  final ValueChanged<bool> setAutoReconnect;
  final ValueChanged<bool> setPortraitLayout;
  final String playerAvatar;
  final String readingFont;
  final double fontScale;
  final String wallpaper;
  final double chatPreviewHeight;
  final ChatFilterPreferences chatFilters;
  final void Function({
    String? avatar,
    String? font,
    double? scale,
    String? background,
    double? previewHeight,
  })
  updateAppearance;
  final void Function(Set<ChatCategory>, List<String>) updateChatFilters;
  final VoidCallback leave;
  final VoidCallback? openAccounts;
  final AndroidBackground? androidBackground;
  final VisualPreferences visualPreferences;
  final ValueChanged<VisualPreferences> updateVisualPreferences;
  final MultiAccountController? multiAccount;
  final ChronicleTracker? chronicle;
  final Listenable? foregroundMessages;
  final bool hideDesktopTopBar;
  final bool debugTrace;
  final ValueChanged<bool> setDebugTrace;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

void ignoreWorkspaceBool(bool _) {}
void ignoreWorkspace() {}
void ignoreWorkspaceAppearance({
  String? avatar,
  String? font,
  double? scale,
  String? background,
  double? previewHeight,
}) {}
void ignoreWorkspaceFilters(Set<ChatCategory> categories, List<String> words) {}
void ignoreWorkspaceVisual(VisualPreferences _) {}

class _WorkspaceState extends State<Workspace> {
  bool _gpsOpen = false;
  bool _gpsExpanded = false;
  bool _terminalMapVisible = true;
  final _terminalAnswer = TextEditingController();
  GameEvent? _lastTerminalPrompt;
  bool _terminalGpsExpanded = false;
  bool _terminalSideVisible = false;
  bool _terminalCommandsVisible = true;
  List<GameAction>? _terminalMenu;
  GameEvent? _terminalMenuPanel;
  List<GameAction>? _terminalMenuSource;
  int _terminalMenuRoom = -1;
  int _terminalMenuGeneration = -1;
  int _settingsIndexOnOpen = 0;
  Rect? _robotMonitorFrame;
  bool _robotMonitorMinimized = false;
  final _gpsFrame = ValueNotifier<Rect?>(null);
  final _gpsExpandedFrame = ValueNotifier<Rect?>(null);
  VisualPreferences get visualPreferences => widget.visualPreferences;
  final command = TextEditingController();
  SessionAutomation? _javascriptInputRuntime;
  int _javascriptInputRevision = 0;
  late final VoidCallback _javascriptSessionListener = _watchJavaScriptInput;
  void _syncTerminalPrompt() {
    final next = widget.terminalMode ? _terminalPrompt : null;
    if (identical(_lastTerminalPrompt, next)) return;
    _lastTerminalPrompt = next;
    _terminalAnswer.clear();
    if (next != null) _terminalSideVisible = false;
  }

  late final VoidCallback _javascriptInputListener = _applyJavaScriptInput;
  final commandFocus = FocusNode();
  final dialogCommandFocus = FocusNode();
  final chatDraft = TextEditingController();
  List<(String, String)> customShortcuts = const [];
  List<(String, String)> chatUtilityButtons = _defaultChatUtilityButtons;
  bool chatUtilityButtonsCustomized = false;
  List<String> statusFields = const [];
  List<AnsiCommandGroup> ansiGroups = commonAnsiGroups;
  AnsiAdapterPackage? _menuAdapter;
  String? _menuScope;
  int _menuLoadRevision = 0;
  bool get _isStructuredTransport => widget.session.usesStructuredTransport;
  Set<(String?, String)> ansiDangerCommands = {};
  int? ansiEditableGroup;
  GameEvent? ansiEditablePanel;
  AnsiFilterOptions ansiFilters = const AnsiFilterOptions();
  int ansiGroupIndex = 0;
  int ansiPanelPage = 0;
  (CatalogRequest, int)? ansiSectionSelection;
  int ansiPanelRevision = -1;
  double _journalOffset = 0;
  late final scroll = ScrollController(
    keepScrollOffset: false,
    onAttach: (position) => position.correctPixels(_journalOffset),
    onDetach: (position) => _journalOffset = position.pixels,
  );
  GameEvent? _followedEvent;
  final _bulletinScroll = ScrollController();
  ChatMessage? _followedBulletin;
  bool _followBulletin = true;
  ChatCategory filter = ChatCategory.all;
  String sendChannel = '世';
  bool descriptionExpanded = false;
  bool descriptionHidden = false;
  int? historyIndex;
  bool commandSubmitting = false;
  String historyDraft = '';
  String chatHeadingTab = '综';
  String? portraitGroup;
  bool commandOpen = false;
  int? editingCustomShortcut;
  bool follow = true;
  bool compactMode = false;
  late bool portraitPreview = widget.portraitLayout;
  bool panelExpanded = false;
  bool miniMode = false;
  bool systemMini = false;
  bool settingsOpen = false;
  _AutomationSettings? _automationPage;
  List<AutomationAlias>? _pageAliases;
  late final CharacterFolioController characterFolio = CharacterFolioController(
    session: widget.session,
    onNotice: _commandRejected,
  );
  Listenable get _messages =>
      widget.foregroundMessages ?? widget.session.logChanges;
  late final ChronicleTracker chronicle =
      widget.chronicle ?? ChronicleTracker(session: widget.session);
  ({String title, Widget Function() content, double width, bool form})?
  localPanel;
  ({String title, Widget content, double width})? subPanel;
  static const _windowChannel = MethodChannel('jiumeng/window');
  static _WorkspaceState? _windowOwner;
  final chatFilterController = TextEditingController();

  Widget _avatar({double size = 32}) =>
      _PlayerPortrait(id: widget.playerAvatar, size: size);

  Widget _wallpaper(Widget child) {
    final file = AppearanceMedia.instance.imageFile;
    if (file == null) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
        ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor
              .withValues(alpha: .78),
        ),
        Positioned.fill(child: child),
      ],
    );
  }

  void _updateRobotMonitor(VoidCallback update) => setState(update);

  static const compassRows = [
    ['northwest', 'north', 'northeast'],
    ['west', '', 'east'],
    ['southwest', 'south', 'southeast'],
  ];

  static final _gridSlot = RegExp(r'^b(?:[1-9]|1[01])$');
  static final _navSlot = RegExp(r'^b1[2-7]$');

  _CommandSlots get _commandSlots {
    if (widget.session.isAnsi) return _localCommandSlots;
    final slots = {
      for (final action in _sortedSlots(_gridSlot)) action.key: action,
    };
    return _CommandSlots([
      for (var index = 1; index <= customShortcutLimit; index++)
        slots['b$index'],
    ], extra: _observation == null ? slots['b11'] : null);
  }

  List<GameAction> _sortedSlots(RegExp slots) =>
      widget.session.shortcuts
          .where((action) => slots.hasMatch(action.key))
          .toList()
        ..sort(
          (a, b) =>
              int.parse(a.key.substring(1))
                  .compareTo(int.parse(b.key.substring(1))),
        );

  VoidCallback? get _editCategories =>
      widget.session.isAnsi ? _editAnsiGroups : null;

  List<_DockCategory> get _navigationActions {
    if (widget.session.isAnsi) {
      return [
        for (final (index, group) in ansiGroups.indexed)
          if (!group.listOnly)
            _DockCategory(
              key: 'ansi-category-$index',
              label: group.name,
              select: () => _selectLocalGroup(index),
              edit: () => _editAnsiGroups(groupIndex: index),
              active: index == ansiGroupIndex,
            ),
      ];
    }
    final actions = _sortedSlots(_navSlot);
    return [
      for (final action in actions)
        if (!action.command.startsWith('liaotian') &&
            !visibleText(action.label).replaceAll('\n', '').contains('聊天'))
          _DockCategory(
            key: action.key,
            label: action.label,
            select: () => _selectGroup(action),
            active: portraitGroup == action.key,
          ),
    ];
  }

  bool _collapseGroup(String key) {
    final hasPanel =
        widget.session.panel != null || localPanel != null || subPanel != null;
    if (hasPanel || portraitGroup != key || !commandOpen) return false;
    setState(() {
      portraitGroup = null;
      commandOpen = false;
    });
    return true;
  }

  void _selectGroup(GameAction action) {
    if (action.menu.isNotEmpty) {
      if (widget.terminalMode) {
        _selectTerminalAction(action);
        return;
      }
      final session = widget.session;
      final parent = session.panel;
      final generation = session.ansiAdapterContext.generation;
      unawaited(
        _open(
          visibleText(action.label),
          _interactionBody(
            [GameEvent(EventKind.panel, '', actions: action.menu)],
            '',
            topics: false,
            submit: (orders) {
              if (session.ansiAdapterContext.generation != generation ||
                  !session.shortcuts.contains(action)) {
                _closeLocal();
                return _commandRejected('菜单已更新，请重新选择。');
              }
              final sent = _submitAction(orders, parent: parent);
              if (sent) _closeLocal();
              return sent;
            },
          ),
        ),
      );
      return;
    }
    if (_collapseGroup(action.key)) return;
    if (action.command.startsWith('mycmds ')) {
      if (!_tryCommand(() => widget.session.send(action.command))) return;
      // 成功收到指令后再统一切换，失败时保留原信笺供重试。
      setState(() {
        widget.session.closePanel();
        localPanel = null;
        subPanel = null;
        portraitGroup = action.key;
        commandOpen = true;
        editingCustomShortcut = null;
      });
    } else {
      _sendCommand(action.command);
    }
  }

  @override
  void initState() {
    super.initState();
    ClientPreferences.instance
        .loadCustomShortcuts(scope: widget.session.ansiShortcutScope())
        .then((value) {
          if (mounted) setState(() => customShortcuts = value);
        });
    ClientPreferences.instance
        .loadChatUtilityButtons(scope: widget.session.ansiShortcutScope())
        .then((value) {
          if (mounted && value.length == chatUtilityButtonLimit) {
            setState(() {
              chatUtilityButtons = value;
              chatUtilityButtonsCustomized = true;
            });
          }
        });
    widget.session.workspaceChanges.addListener(_syncAnsiMenu);
    _syncAnsiMenu();
    _loadStatusFields();
    widget.session.loadAutomationAliases().catchError((Object error) {
      if (mounted) _commandRejected(_automationError(error));
    });
    widget.session.addListener(_javascriptSessionListener);
    widget.session.addListener(_syncTerminalPrompt);
    _syncTerminalPrompt();
    _watchJavaScriptInput();
    if (portraitPreview) _setNativePortrait(true);
    characterFolio.load();
    if (widget.chronicle == null) unawaited(chronicle.load());
    widget.multiAccount?.registerSettingsOpener(
      widget.session,
      _openSettingsFromShell,
    );
  }

  void _claimWindow() {
    if (identical(_windowOwner, this)) return;
    final accounts = widget.multiAccount;
    if (accounts != null &&
        !identical(accounts.sessions.selected, widget.session)) {
      return;
    }
    _windowOwner = this;
    _windowChannel.setMethodCallHandler((call) async {
      if (call.method == 'pipChanged' && mounted) {
        final active = call.arguments == true;
        setState(() {
          systemMini = active;
          miniMode = active;
          if (active) settingsOpen = false;
        });
      }
    });
  }

  void _openSettingsFromShell() {
    if (!mounted || settingsOpen) return;
    _refresh(() => settingsOpen = true);
  }

  @override
  void didUpdateWidget(covariant Workspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.terminalMode != oldWidget.terminalMode ||
        widget.session != oldWidget.session) {
      _terminalSideVisible = false;
      _terminalMenu = null;
      _terminalMenuPanel = null;
      _followedEvent = null;
    }
    if (oldWidget.session != widget.session) {
      oldWidget.session.workspaceChanges.removeListener(_syncAnsiMenu);
      widget.session.workspaceChanges.addListener(_syncAnsiMenu);
      _resetAnsiMenu();
      _syncAnsiMenu();
      oldWidget.session.removeListener(_javascriptSessionListener);
      oldWidget.session.removeListener(_syncTerminalPrompt);
      widget.session.addListener(_syncTerminalPrompt);
      widget.session.addListener(_javascriptSessionListener);
      _watchJavaScriptInput();
    }
    _syncTerminalPrompt();
    if (oldWidget.multiAccount != widget.multiAccount ||
        oldWidget.session != widget.session) {
      oldWidget.multiAccount?.unregisterSettingsOpener(
        oldWidget.session,
        _openSettingsFromShell,
      );
      widget.multiAccount?.registerSettingsOpener(
        widget.session,
        _openSettingsFromShell,
      );
    }
  }

  @override
  void dispose() {
    widget.session.workspaceChanges.removeListener(_syncAnsiMenu);
    widget.session.removeListener(_javascriptSessionListener);
    widget.session.removeListener(_syncTerminalPrompt);
    _javascriptInputRuntime?.removeListener(_javascriptInputListener);
    _javascriptInputRuntime = null;
    if (identical(_windowOwner, this)) {
      _windowOwner = null;
      _windowChannel.setMethodCallHandler(null);
    }
    if (systemMini && defaultTargetPlatform == TargetPlatform.windows) {
      _windowChannel.invokeMethod<void>('setMini', false).ignore();
    }
    if (portraitPreview) _setNativePortrait(false);
    widget.multiAccount?.unregisterSettingsOpener(
      widget.session,
      _openSettingsFromShell,
    );
    _gpsFrame.dispose();
    _gpsExpandedFrame.dispose();
    command.dispose();
    _terminalAnswer.dispose();
    commandFocus.dispose();
    dialogCommandFocus.dispose();
    chatDraft.dispose();
    chatFilterController.dispose();
    scroll.dispose();
    _bulletinScroll.dispose();
    characterFolio.dispose();
    if (widget.chronicle == null) chronicle.dispose();
    super.dispose();
  }

  Future<void> _openAvatarPickerDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        constraints: const BoxConstraints(maxWidth: 420),
        title: const Text('选择或自定义头像'),
        content: SingleChildScrollView(
          child: _AvatarPicker(
            selected: widget.playerAvatar,
            select: (id) {
              widget.updateAppearance(avatar: id);
              Navigator.of(dialogContext).pop();
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _refresh(VoidCallback update) => setState(update);

  Widget? _activeRoomPanel({required bool narrow}) {
    final session = widget.session;
    if (subPanel case final panel?) {
      return _paperCard(
        title: panel.title,
        content: panel.content,
        close: _closeSub,
        narrow: narrow,
        width: panel.width,
        form: panel.title == '输入内容',
      );
    }
    if (localPanel case final panel?) {
      return _paperCard(
        title: panel.title,
        content: panel.content(),
        close: _closeLocal,
        narrow: narrow,
        width: panel.width,
        form: panel.form,
        expanded: !narrow && panelExpanded,
        onExpand: narrow
            ? null
            : () => _refresh(() => panelExpanded = !panelExpanded),
      );
    }
    if (session.panel != null) {
      return _serverCard(narrow: narrow);
    }
    return null;
  }

  void _openChat() {
    filter = switch (chatHeadingTab) {
      '系' => ChatCategory.system,
      '玩' => ChatCategory.player,
      '谣' => ChatCategory.rumor,
      '活' => ChatCategory.activity,
      _ => ChatCategory.all,
    };
    if (compactMode) {
      _open(
        '江湖传音',
        StatefulBuilder(
          builder: (_, refresh) => _chatPanel(mobile: true, refresh: refresh),
        ),
      );
    } else {
      setState(() {});
    }
  }

  Widget _panelHeader(
    String title,
    VoidCallback close, {
    bool compact = false,
    bool expanded = false,
    VoidCallback? onExpand,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.alphaBlend(
              gold.withValues(alpha: dark ? .18 : .14),
              Jianghu.raised(context),
            ),
            Color.alphaBlend(
              gold.withValues(alpha: dark ? .07 : .06),
              Jianghu.raised(context),
            ),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: gold.withValues(alpha: dark ? .52 : .42)),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: compact
              ? const EdgeInsets.fromLTRB(7, 2.5, 4, 2.5)
              : const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            children: [
              InkSeal(title.characters.first, size: compact ? 21 : 28),
              SizedBox(width: compact ? 7 : 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontSize: compact ? 12.5 : 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: compact ? 1.0 : 1.4,
                    color: dark ? gold : Jianghu.ink(context),
                    fontFamilyFallback: Jianghu.serif,
                  ),
                ),
              ),
              if (onExpand != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: OutlinedButton(
                    onPressed: onExpand,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Jianghu.ink(context),
                      backgroundColor: Jianghu.tile(context)
                          .withValues(alpha: .78),
                      side: BorderSide(
                        color: gold.withValues(alpha: dark ? .42 : .38),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      textStyle: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(fontSize: 12),
                    ),
                    child: Text(expanded ? '收起窗口' : '展开窗口'),
                  ),
                ),
              IconButton(
                onPressed: close,
                tooltip: '关闭',
                style: IconButton.styleFrom(
                  backgroundColor: Jianghu.tile(context).withValues(alpha: .72),
                  side: BorderSide(
                    color: Jianghu.line(context).withValues(alpha: .85),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  minimumSize: Size.square(compact ? 25 : 30),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(Icons.close, size: compact ? 14.5 : 16, color: gold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final autoCompact = box.maxWidth < 900 || box.maxHeight < 480;
      final narrow = autoCompact || portraitPreview;
      compactMode = narrow;
      final session = widget.session;
      final hasPanel =
          session.panel != null || localPanel != null || subPanel != null;
      if (!hasPanel) panelExpanded = false;
      return Scaffold(
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: characterFolio,
            builder: (context, child) {
              final visible = Visibility.of(context);
              if (visible) {
                _claimWindow();
                if (widget.multiAccount case final ma?
                    when identical(session, ma.sessions.selected)) {
                  final overlayActive = settingsOpen || miniMode;
                  if (ma.workspaceOverlayActive != overlayActive) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted &&
                          identical(widget.session, ma.sessions.selected)) {
                        ma.setWorkspaceOverlayActive(overlayActive);
                      }
                    });
                  }
                }
              }
              return PopScope(
                canPop:
                    !visible ||
                    !hasPanel && !settingsOpen && !characterFolio.isOpen,
                onPopInvokedWithResult: (didPop, _) {
                  if (didPop || !visible) return;
                  if (characterFolio.isOpen) {
                    characterFolio.close();
                  } else if (settingsOpen) {
                    _closeSettings();
                  } else if (subPanel != null) {
                    _closeSub();
                  } else if (localPanel != null) {
                    _closeLocal();
                  } else if (session.panel != null) {
                    session.dismissPanel();
                  }
                },
                child: child!,
              );
            },
            child: Focus(
              onKeyEvent: (_, event) => _customShortcutKey(event),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: _wallpaper(
                      Center(
                        child: Column(
                          children: [
                            if (!narrow &&
                                !miniMode &&
                                !settingsOpen &&
                                !widget.hideDesktopTopBar)
                              _topBar(),
                            Expanded(
                              child: settingsOpen
                                  ? _settingsScreen()
                                  : miniMode
                                  ? _miniWindow()
                                  : widget.terminalMode
                                  ? _terminalLayout()
                                  : narrow
                                  ? _portraitLayout(canSwitch: portraitPreview)
                                  : _desktopLayout(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_gpsOpen &&
                      !settingsOpen &&
                      !miniMode &&
                      !widget.terminalMode)
                    _gpsFloatingLayer(narrow: narrow),
                  if (!settingsOpen && !miniMode && !widget.terminalMode)
                    CharacterFolioOverlay(
                      controller: characterFolio,
                      playerAvatar: widget.playerAvatar,
                      onOpenProfile: _openAvatarPickerDialog,
                      reducedMotion: visualPreferences.reducedMotion,
                    ),
                  _CombatEffectOverlay(
                    session: session,
                    preferences: visualPreferences,
                  ),
                  if (!miniMode && !widget.terminalMode)
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        _messages,
                        session.automation,
                      ]),
                      builder: (context, _) =>
                          (session.automation.running ||
                              session.automation.activeScriptTitle != null ||
                              !settingsOpen &&
                                  (session.hasEnabledLuaPlugin ||
                                      session.hasLuaLog))
                          ? _robotMonitorOverlay(narrow: narrow)
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _topBar() {
    final session = widget.session;
    final width = MediaQuery.widthOf(context);
    final narrow = width < 1040;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final statusColor = switch (session.phase) {
      SessionPhase.playing || SessionPhase.demo => const Color(0xff5fb89b),
      SessionPhase.connecting ||
      SessionPhase.signingIn => const Color(0xffdda24f),
      _ => const Color(0xff82918d),
    };
    return DecoratedBox(
      key: const ValueKey('desktop-top-bar'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.alphaBlend(
              gold.withValues(alpha: dark ? .07 : .06),
              Jianghu.raised(context),
            ),
            Jianghu.raised(context),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: gold.withValues(alpha: dark ? .28 : .32)),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: SizedBox(
          height: 38,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                const InkSeal('旧梦', size: 25),
                const SizedBox(width: 9),
                if (!narrow) ...[
                  Text(
                    '旧梦泥巴',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 3.5,
                      color: dark ? gold : Jianghu.ink(context),
                      fontFamilyFallback: Jianghu.serif,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Jianghu.well(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Jianghu.line(context).withValues(alpha: .85),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: statusColor,
                            boxShadow: [
                              BoxShadow(
                                color: statusColor.withValues(alpha: .55),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _statusLabel(session),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Jianghu.muted(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Spacer(),
                ListenableBuilder(
                  listenable: characterFolio,
                  builder: (context, _) => IconButton(
                    key: const ValueKey('top-character-folio'),
                    tooltip: '人物志 · 青竹经卷',
                    onPressed: () => characterFolio.isOpen
                        ? characterFolio.close()
                        : characterFolio.open(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: Icon(
                      Icons.menu_book_outlined,
                      size: 16.5,
                      color: characterFolio.isOpen
                          ? gold
                          : Jianghu.muted(context),
                    ),
                  ),
                ),
                Container(
                  width: 1,
                  height: 16,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: Jianghu.line(context).withValues(alpha: .75),
                ),
                IconButton(
                  tooltip: widget.terminalMode ? '切回工作台' : '切换终端样式',
                  onPressed: () => widget.setTerminalMode(!widget.terminalMode),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(28, 28),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: Icon(
                    widget.terminalMode
                        ? Icons.dashboard_outlined
                        : Icons.terminal_outlined,
                    size: 16.5,
                    color: widget.terminalMode ? gold : Jianghu.muted(context),
                  ),
                ),
                IconButton(
                  tooltip: widget.remoteRunning ? '关闭远程网页' : '开启远程网页',
                  onPressed: widget.toggleRemote,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(28, 28),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: Icon(
                    Icons.public_outlined,
                    size: 16.5,
                    color: widget.remoteRunning ? gold : Jianghu.muted(context),
                  ),
                ),
                IconButton(
                  tooltip: dark ? '宣纸明色' : '玄墨深色',
                  onPressed: widget.toggleTheme,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(28, 28),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: Icon(
                    dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                    size: 16.5,
                    color: Jianghu.muted(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _statusLabel(GameSession session) => switch (session.phase) {
    SessionPhase.playing when session.usesStructuredTransport => '已连接 · WSS',
    SessionPhase.playing => session.isAnsi ? '已连接 · ANSI' : '已入江湖 · ZJ',
    SessionPhase.demo => '离线体验 · 不连接区服',
    SessionPhase.connecting => '正在连接',
    SessionPhase.signingIn => '正在入境',
    SessionPhase.idle => '尚未连接',
    SessionPhase.closed => session.notice.isEmpty ? '连接已关闭' : session.notice,
  };
}
