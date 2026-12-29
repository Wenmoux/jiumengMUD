/*
 * [INPUT]: MudTerminalTheme 与 Flutter ColorScheme。
 * [OUTPUT]: 旧梦宣纸、黑金、经典终端、简洁终端和紧凑终端的工作区色板。
 * [POS]: 工作区的显示层色彩边界。它不参与协议解析和会话状态变更。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _MudChromePalette {
  const _MudChromePalette({
    required this.shell,
    required this.toolbar,
    required this.terminal,
    required this.terminalHeader,
    required this.panel,
    required this.panelHeader,
    required this.line,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.secondary,
  });

  final Color shell;
  final Color toolbar;
  final Color terminal;
  final Color terminalHeader;
  final Color panel;
  final Color panelHeader;
  final Color line;
  final Color ink;
  final Color muted;
  final Color accent;
  final Color secondary;

  factory _MudChromePalette.from(
    BuildContext context,
    MudTerminalTheme theme,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return switch (theme) {
      MudTerminalTheme.jiumeng => const _MudChromePalette(
          shell: Color(0xffeee9dc),
          toolbar: Color(0xfff7f3e9),
          terminal: Color(0xfffaf7f0),
          terminalHeader: Color(0xfff1ecdf),
          panel: Color(0xfff7f3e9),
          panelHeader: Color(0xffeee7d8),
          line: Color(0xffd7cdbb),
          ink: Color(0xff30332e),
          muted: Color(0xff777267),
          accent: Color(0xffad4438),
          secondary: Color(0xff357259),
        ),
      MudTerminalTheme.jiumengDark => const _MudChromePalette(
          shell: Color(0xff111310),
          toolbar: Color(0xff1c1e1a),
          terminal: Color(0xff171816),
          terminalHeader: Color(0xff22251e),
          panel: Color(0xff1c1e1a),
          panelHeader: Color(0xff27291f),
          line: Color(0xff414137),
          ink: Color(0xffe8e3d7),
          muted: Color(0xffa9a596),
          accent: Color(0xffd0ae6b),
          secondary: Color(0xffa9bc95),
        ),
      MudTerminalTheme.classic => const _MudChromePalette(
          shell: Color(0xff0a0e0d),
          toolbar: Color(0xff101514),
          terminal: Color(0xff101514),
          terminalHeader: Color(0xff18211f),
          panel: Color(0xff13201d),
          panelHeader: Color(0xff1b2b27),
          line: Color(0xff38534b),
          ink: Color(0xffd7e5df),
          muted: Color(0xff8ba69c),
          accent: Color(0xff7bc6ae),
          secondary: Color(0xffb9d68d),
        ),
      MudTerminalTheme.compact => const _MudChromePalette(
          shell: Color(0xff0d0f10),
          toolbar: Color(0xff151719),
          terminal: Color(0xff151719),
          terminalHeader: Color(0xff202326),
          panel: Color(0xff181b1d),
          panelHeader: Color(0xff24282b),
          line: Color(0xff3e4549),
          ink: Color(0xffd7e0e3),
          muted: Color(0xff9da9ae),
          accent: Color(0xff8cc7b4),
          secondary: Color(0xffd8b77b),
        ),
      MudTerminalTheme.clean => _MudChromePalette(
          shell: scheme.surface,
          toolbar: scheme.surfaceContainerHighest,
          terminal: scheme.surface,
          terminalHeader: scheme.surfaceContainer,
          panel: scheme.surfaceContainerLowest,
          panelHeader: scheme.surfaceContainer,
          line: scheme.outlineVariant,
          ink: scheme.onSurface,
          muted: scheme.outline,
          accent: scheme.primary,
          secondary: scheme.secondary,
        ),
    };
  }
}
