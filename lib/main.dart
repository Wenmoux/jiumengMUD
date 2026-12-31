// [INPUT]: 独立角色会话、入境页、工作台、全局外观与连接偏好。
// [OUTPUT]: 当前账号工作台和终端、远程网页地址、后台会话、保活与音乐生命周期。
// [POS]: Windows 和 Android 的应用组合根。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'core/session.dart';
import 'core/client_sessions.dart';
import 'core/android_background.dart';
import 'core/protocol/ansi_protocol.dart';
import 'core/protocol/ansi_profile.dart';
import 'core/remote_access.dart';
import 'features/account_picker.dart';
import 'core/models.dart';
import 'features/entry.dart';
import 'features/multi_account_controller.dart';
import 'features/multi_account_split.dart';
import 'features/workspace.dart';
import 'features/jianghu_ui.dart';
import 'preferences/preferences.dart';
import 'preferences/visual_preferences.dart';

void main() => runApp(const Jiumeng());

ThemeData jiumengTheme({
  required bool dark,
  String? fontFamily,
  double fontScale = 1,
  String skin = 'paper',
}) {
  final variant = dark && skin == 'paper' ? 'ink' : skin;
  final brightness = variant == 'ink' || variant == 'night'
      ? Brightness.dark
      : Brightness.light;
  final palette = switch (variant) {
    'jade' => (
      seed: const Color(0xff3b6e61),
      background: const Color(0xffe1eae4),
      well: const Color(0xffd7e3dc),
      surface: const Color(0xfff3f8f4),
      tile: const Color(0xffe8f1eb),
      high: const Color(0xfffafdfa),
      ink: const Color(0xff213630),
      muted: const Color(0xff526b63),
      primary: const Color(0xff2f6657),
      onPrimary: Colors.white,
      accent: const Color(0xff6b7a52),
      line: const Color(0xffbccdc3),
      outline: const Color(0xff8ea99c),
    ),
    'night' => (
      seed: const Color(0xff84a7c8),
      background: const Color(0xff0d141e),
      well: const Color(0xff101925),
      surface: const Color(0xff162231),
      tile: const Color(0xff1d2d40),
      high: const Color(0xff253950),
      ink: const Color(0xffdde7f0),
      muted: const Color(0xff8fa3b8),
      primary: const Color(0xffa4c3dc),
      onPrimary: const Color(0xff122030),
      accent: const Color(0xff8cb2ad),
      line: const Color(0xff283b50),
      outline: const Color(0xff4c6985),
    ),
    'ink' => (
      // 旧梦玄墨松烟：五层墨玉青黛层次，古铜鎏金只作题额与焦点强调。
      seed: const Color(0xffcfa962),
      background: const Color(0xff0d1214),
      well: const Color(0xff11181b),
      surface: const Color(0xff182125),
      tile: const Color(0xff1f2b30),
      high: const Color(0xff27363c),
      ink: const Color(0xffe7e3d6),
      muted: const Color(0xff92a19d),
      primary: const Color(0xffd4b56e),
      onPrimary: const Color(0xff1c160c),
      accent: const Color(0xff7d9b94),
      line: const Color(0xff2b3b40),
      outline: const Color(0xff556d6a),
    ),
    _ => (
      // 宣纸听雪：暖竹宣纸、绢帛面板、朱砂印泥与古铜细线。
      seed: const Color(0xffa8382b),
      background: const Color(0xffeae3d3),
      well: const Color(0xffe3dac7),
      surface: const Color(0xfff8f3e8),
      tile: const Color(0xffefe8d8),
      high: const Color(0xfffffdf7),
      ink: const Color(0xff26211d),
      muted: const Color(0xff6b6054),
      primary: const Color(0xffa4372a),
      onPrimary: const Color(0xfffff8ef),
      accent: const Color(0xff8c6b39),
      line: const Color(0xffd3c7b2),
      outline: const Color(0xffae9d81),
    ),
  };
  final colors =
      ColorScheme.fromSeed(
        seedColor: palette.seed,
        brightness: brightness,
      ).copyWith(
        primary: palette.primary,
        onPrimary: palette.onPrimary,
        secondary: palette.accent,
        secondaryContainer: Color.alphaBlend(
          palette.primary.withValues(
            alpha: brightness == Brightness.dark ? .18 : .14,
          ),
          palette.tile,
        ),
        onSecondaryContainer: palette.ink,
        surface: palette.surface,
        surfaceContainerLowest: palette.well,
        surfaceContainerLow: palette.tile,
        surfaceContainer: Color.alphaBlend(
          palette.accent.withValues(alpha: .04),
          palette.surface,
        ),
        surfaceContainerHigh: palette.high,
        outlineVariant: palette.line,
        outline: palette.outline,
        onSurface: palette.ink,
        onSurfaceVariant: palette.muted,
      );
  return ThemeData(
    colorScheme: colors,
    fontFamily: fontFamily,
    textTheme: ThemeData(brightness: brightness).textTheme.apply(
      fontFamily: fontFamily,
      fontFamilyFallback: Jianghu.reading,
      bodyColor: colors.onSurface,
      displayColor: colors.onSurface,
    ),
    scaffoldBackgroundColor: palette.background,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.well,
      border: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(6)),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(6)),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(6)),
        borderSide: BorderSide(color: colors.primary, width: 1.3),
      ),
      isDense: true,
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant),
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.onSurface,
        backgroundColor: colors.surfaceContainerLow,
        side: BorderSide(color: colors.outlineVariant),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(5)),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: colors.primary),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(5)),
        ),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? colors.primary
            : colors.surface,
      ),
      checkColor: WidgetStatePropertyAll(colors.onPrimary),
      side: BorderSide(color: colors.outline),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? colors.onPrimary
            : colors.onSurfaceVariant,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? colors.primary
            : colors.surfaceContainerHigh,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: colors.primary,
      inactiveTrackColor: colors.outlineVariant,
      thumbColor: colors.primary,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: colors.primary,
      linearTrackColor: colors.outlineVariant,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: colors.primary,
      unselectedLabelColor: colors.onSurfaceVariant,
      indicatorColor: colors.primary,
      dividerColor: colors.outlineVariant,
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: TextStyle(color: colors.onSurface),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: colors.outline.withValues(alpha: .6)),
      ),
      textStyle: TextStyle(color: colors.onSurface),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.surfaceContainerHigh,
      contentTextStyle: TextStyle(color: colors.onSurface),
      actionTextColor: colors.primary,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
  );
}

class Jiumeng extends StatefulWidget {
  const Jiumeng({super.key});

  @override
  State<Jiumeng> createState() => _JiumengState();
}

class _JiumengState extends State<Jiumeng> with WidgetsBindingObserver {
  final _navKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final sessions = ClientSessions();
  late final remoteAccess = RemoteAccessService(sessions);
  bool _tunnelStarting = false;
  late final background = AndroidBackground(sessions.liveCount);
  late final multiAccount = MultiAccountController(
    sessions: sessions,
    openAccountsPicker: _openAccountsFromShell,
    connectProfileKeys: _connectProfileKeys,
  );
  GameSession get session => sessions.selected;
  final _prefill = <GameSession, Map<String, dynamic>>{};
  bool _choosing = false;
  bool dark = false;
  bool portrait = false;
  bool terminalMode = false;
  bool autoReconnect = false;
  bool debugTrace = false;
  String playerAvatar = 'default';
  String readingFont = 'default';
  double fontScale = 1;
  String wallpaper = 'plain';
  double chatPreviewHeight = 68;
  ChatFilterPreferences chatFilters = (
    categories: <ChatCategory>{},
    words: <String>[],
  );
  bool ready = false;
  VisualPreferences visualPreferences = const VisualPreferences();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    background.start();
    remoteAccess.onTunnelChanged = () {
      if (mounted) setState(() {});
    };
    Future.wait([
      ClientPreferences.instance.loadDarkTheme().then<Object>((v) => v),
      ClientPreferences.instance.loadPortraitLayout().then<Object>((v) => v),
      ClientPreferences.instance.loadTerminalMode().then<Object>((v) => v),
      ClientPreferences.instance.loadAutoReconnect().then<Object>((v) => v),
      ClientPreferences.instance.loadPlayerAvatar(),
      ClientPreferences.instance.loadReadingFont(),
      ClientPreferences.instance.loadFontScale(),
      ClientPreferences.instance.loadWallpaper(),
      ClientPreferences.instance.loadChatPreviewHeight(),
      ClientPreferences.instance.loadChatFilters(),
      ClientPreferences.instance.loadCommandEcho(),
      ClientPreferences.instance.loadDebugTrace(),
    ]).then((values) {
      if (!mounted) return;
      setState(() {
        dark = values[0] as bool;
        portrait = values[1] as bool;
        terminalMode = values[2] as bool;
        autoReconnect = values[3] as bool;
        playerAvatar = values[4] as String;
        multiAccount.setPlayerAvatar(playerAvatar);
        readingFont = values[5] as String;
        fontScale = values[6] as double;
        wallpaper = values[7] as String;
        chatPreviewHeight = values[8] as double;
        chatFilters = values[9] as ChatFilterPreferences;
        session.setAutoReconnect(autoReconnect);
        session.commandEcho = values[10] as bool;
        debugTrace = values[11] as bool;
        session.setDebugTrace(debugTrace);
        ready = true;
      });
    });
    Future.wait([AppearanceMedia.instance.load(), VisualPreferences.load()])
        .then((values) {
          if (mounted) {
            setState(() {
              visualPreferences = values[1] as VisualPreferences;
              dark =
                  visualPreferences.skin == 'ink' ||
                  visualPreferences.skin == 'night';
            });
          }
        });
  }

  Future<void> _openAccountsFromShell() async {
    final ctx = _navKey.currentContext;
    if (ctx == null) return;
    await _openAccounts(ctx);
  }

  Future<void> _toggleTunnel() async {
    if (_tunnelStarting || remoteAccess.tunnelUrl != null) {
      await remoteAccess.stopTunnel();
      return;
    }
    setState(() => _tunnelStarting = true);
    try {
      await remoteAccess.startTunnel();
    } on Object {
      if (mounted && remoteAccess.running) {
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(
            content: Text('公网连接未建立，请检查 cloudflared 和网络。本机链接仍可使用。'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _tunnelStarting = false);
    }
  }

  Future<void> _toggleRemoteAccess() async {
    try {
      if (remoteAccess.running) {
        await remoteAccess.stop();
        if (mounted) setState(() {});
        return;
      }
      await remoteAccess.start();
      if (mounted) {
        setState(() {});
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('远程网页已开启，可在机枢设置的「参数」中复制访问链接')),
        );
      }
    } on Object catch (error) {
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text('远程网页启动失败：$error')),
      );
    }
  }

  Future<void> _openAccounts(BuildContext context) async {
    if (_choosing) return;
    _choosing = true;
    try {
      final keys = await chooseAccountSessions(context, sessions);
      if (!mounted || keys == null) return;
      await _connectProfileKeys(keys);
    } finally {
      _choosing = false;
      if (mounted) unawaited(multiAccount.refreshSavedProfiles());
    }
  }

  Future<void> _connectProfileKeys(List<String> keys) async {
    final messages = _messengerKey.currentState;
    try {
      final echo = session.commandEcho;
      // 首次输入口令的档案留在各自入境页。已记住的角色按选择顺序连接。
      final profiles = await Future.wait([
        for (final key in keys)
          ClientPreferences.instance.loadCustomConnection(key: key),
      ]);
      if (!mounted) return;
      if (profiles.any((p) => p.isEmpty))
        throw const FormatException('所选档案已变更，请重新选择');
      for (final p in profiles.isEmpty ? [<String, dynamic>{}] : profiles) {
        final s = sessions.add()
          ..setAutoReconnect(autoReconnect)
          ..commandEcho = echo;
        s.setDebugTrace(debugTrace);
        if (p.isEmpty || (p['password'] as String? ?? '').isEmpty) {
          _prefill[s] = p;
          continue;
        }
        await s.connectWithMode(
          (address: p['host'] as String, port: p['port'] as int),
          (
            account: p['account'] as String,
            password: p['password'] as String,
            verification: p['verification'] as String? ?? '',
          ),
          mode: p['mode'] == 'ansi'
              ? GameConnectionMode.ansi
              : GameConnectionMode.zj,
          encoding:
              AnsiEncoding.values
                  .where((e) => e.name == p['encoding'])
                  .firstOrNull ??
              AnsiEncoding.auto,
          lineEnding: p['lineEnding'] as String? ?? '\r\n',
          profile:
              AnsiProfile.values
                  .where((profile) => profile.name == p['profile'])
                  .firstOrNull ??
              AnsiProfile.xianlv,
          autoLogin: p['autoLogin'] is bool ? p['autoLogin'] as bool : true,
        );
        if (!mounted) return;
        if (s.phase == SessionPhase.closed)
          messages?.showSnackBar(SnackBar(content: Text(s.notice)));
      }
    } catch (e) {
      if (mounted)
        messages?.showSnackBar(SnackBar(content: Text('角色档案读取失败：$e')));
    } finally {
      _prefill.removeWhere((s, _) => !sessions.all.contains(s));
      unawaited(multiAccount.refreshSavedProfiles());
    }
  }

  void _toggleTheme() {
    setState(() => dark = !dark);
    ClientPreferences.instance.save(darkTheme: dark);
    _updateVisual(visualPreferences.copyWith(skin: dark ? 'ink' : 'paper'));
  }

  void _updateVisual(VisualPreferences next) {
    setState(() {
      visualPreferences = next;
      dark = next.skin == 'ink' || next.skin == 'night';
    });
    next.save();
  }

  void _setPortrait(bool value) {
    setState(() => portrait = value);
    ClientPreferences.instance.save(portraitLayout: value);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) background.refresh();
    if (state == AppLifecycleState.resumed &&
        AppearanceMedia.instance.enabled) {
      AppearanceMedia.instance.player.resume();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      AppearanceMedia.instance.player.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    background.dispose();
    unawaited(remoteAccess.dispose());
    multiAccount.dispose();
    sessions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '旧梦泥巴',
      navigatorKey: _navKey,
      scaffoldMessengerKey: _messengerKey,
      debugShowCheckedModeBanner: false,
      theme: jiumengTheme(
        dark: dark,
        fontFamily: readingFont == 'kai' ? 'MaShanZheng' : null,
        fontScale: fontScale,
        skin: visualPreferences.skin,
      ),
      builder: (context, child) =>
          _preferenceTheme(child ?? const SizedBox.shrink()),
      home: !ready
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : LayoutBuilder(
              builder: (context, box) {
                final desktopMode =
                    !portrait && box.maxWidth >= 900 && box.maxHeight >= 480;
                return ListenableBuilder(
                  listenable: multiAccount.structure,
                  builder: (context, _) {
                    final entered = multiAccount.enteredSessions;
                    final activeIdx = entered.indexOf(session);
                    Widget buildWorkspace(GameSession s) => Workspace(
                      key: ObjectKey(s),
                      openAccounts: () => _openAccounts(context),
                      androidBackground: background,
                      session: s,
                      toggleTheme: _toggleTheme,
                      portraitLayout: portrait,
                      terminalMode: terminalMode,
                      setTerminalMode: (value) {
                        setState(() => terminalMode = value);
                        ClientPreferences.instance.save(terminalMode: value);
                      },
                      remoteRunning: remoteAccess.running,
                      remoteUrl: remoteAccess.url,
                      tunnelUrl: remoteAccess.tunnelUrl,
                      tunnelStarting: _tunnelStarting,
                      toggleTunnel: () => unawaited(_toggleTunnel()),
                      toggleRemote: () => unawaited(_toggleRemoteAccess()),
                      autoReconnect: autoReconnect,
                      playerAvatar: playerAvatar,
                      readingFont: readingFont,
                      fontScale: fontScale,
                      wallpaper: wallpaper,
                      chatPreviewHeight: chatPreviewHeight,
                      chatFilters: chatFilters,
                      updateAppearance:
                          ({
                            String? avatar,
                            String? font,
                            double? scale,
                            String? background,
                            double? previewHeight,
                          }) {
                            setState(() {
                              if (avatar != null) {
                                playerAvatar = avatar;
                                multiAccount.setPlayerAvatar(avatar);
                              }
                              if (font != null) readingFont = font;
                              if (scale != null) fontScale = scale;
                              if (background != null) wallpaper = background;
                              if (previewHeight != null) {
                                chatPreviewHeight = previewHeight;
                              }
                            });
                            ClientPreferences.instance.save(
                              playerAvatar: avatar,
                              readingFont: font,
                              fontScale: scale,
                              wallpaper: background,
                              chatPreviewHeight: previewHeight,
                            );
                          },
                      updateChatFilters: (categories, words) {
                        final next = (categories: categories, words: words);
                        setState(() => chatFilters = next);
                        ClientPreferences.instance.save(
                          blockedChatCategories: categories,
                          blockedChatWords: words,
                        );
                      },
                      setAutoReconnect: (value) {
                        setState(() => autoReconnect = value);
                        for (final item in sessions.all) {
                          item.setAutoReconnect(value);
                        }
                        ClientPreferences.instance.save(autoReconnect: value);
                      },
                      debugTrace: debugTrace,
                      setDebugTrace: (value) {
                        setState(() => debugTrace = value);
                        for (final item in sessions.all) {
                          item.setDebugTrace(value);
                        }
                        ClientPreferences.instance.save(debugTrace: value);
                      },
                      setPortraitLayout: _setPortrait,
                      leave: () => multiAccount.leaveSession(s),
                      visualPreferences: visualPreferences,
                      updateVisualPreferences: _updateVisual,
                      multiAccount: multiAccount,
                      hideDesktopTopBar: desktopMode,
                    );

                    final workspacesStack = entered.isEmpty
                        ? const SizedBox.shrink()
                        : IndexedStack(
                            index: activeIdx < 0 ? 0 : activeIdx,
                            children: [
                              for (final s in entered)
                                ListenableBuilder(
                                  key: ObjectKey(s),
                                  listenable: identical(s, session)
                                      ? s
                                      : multiAccount.structure,
                                  builder: (context, _) => buildWorkspace(s),
                                ),
                            ],
                          );

                    final shell = MultiAccountDesktopShell(
                      controller: multiAccount,
                      desktopMode: desktopMode && sessions.entered,
                      dark: dark,
                      onToggleTheme: _toggleTheme,
                      onEnterPortrait: () => _setPortrait(true),
                      onOpenAccounts: _openAccountsFromShell,
                      mainWorkspace: workspacesStack,
                    );

                    if (sessions.entered) _prefill.remove(session);

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Offstage(
                          offstage: !sessions.entered,
                          child: ExcludeFocus(
                            excluding: !sessions.entered,
                            child: shell,
                          ),
                        ),
                        if (!sessions.entered)
                          ListenableBuilder(
                            key: ObjectKey(session),
                            listenable: session,
                            builder: (context, _) => Entry(
                              session: session,
                              toggleTheme: _toggleTheme,
                              initialConnection: _prefill[session],
                              openAccounts: () => _openAccounts(context),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
    );
  }

  Widget _preferenceTheme(Widget child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(fontScale)),
    child: child,
  );
}
