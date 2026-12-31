// [INPUT]: 会话指令历史、场景出口、快捷指令和脚本输入效果代次。
// [OUTPUT]: 本地任务和使命分流、脚本草稿同步、发令焦点、历史与补全。
// [POS]: 管理指令草稿交互；仅提交时调用会话发送。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceCommand on _WorkspaceState {
  void _watchJavaScriptInput() {
    if (!mounted) return;
    final runtime = widget.session.automation;
    if (!identical(_javascriptInputRuntime, runtime)) {
      _javascriptInputRuntime?.removeListener(_javascriptInputListener);
      _javascriptInputRuntime = runtime;
      _javascriptInputRevision = 0;
      runtime.addListener(_javascriptInputListener);
    }
    _applyJavaScriptInput();
  }

  void _applyJavaScriptInput() {
    if (!mounted) return;
    final runtime = _javascriptInputRuntime;
    if (runtime == null) return;
    final revision = runtime.scriptJavaScriptInputRevision;
    if (revision == _javascriptInputRevision) return;
    _javascriptInputRevision = revision;
    if (revision == 0 || widget.session.ansiLoginPending) return;
    final draft = command.text;
    final value = runtime.scriptJavaScriptInput;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(runtime, _javascriptInputRuntime) ||
          revision != runtime.scriptJavaScriptInputRevision ||
          command.text != draft ||
          widget.session.ansiLoginPending)
        return;
      historyIndex = null;
      _replaceCommand(value);
    });
  }

  Widget _commandComposer({bool inDialog = false}) => Focus(
    canRequestFocus: false,
    onKeyEvent: (_, event) =>
        _completeCommand(inDialog ? dialogCommandFocus : commandFocus, event),
    child: Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowUp): _HistoryIntent(-1),
        SingleActivator(LogicalKeyboardKey.arrowDown): _HistoryIntent(1),
      },
      child: Actions(
        actions: {
          _HistoryIntent: CallbackAction<_HistoryIntent>(
            onInvoke: (intent) {
              if (widget.session.ansiLoginPending) return null;
              if (historyIndex == null) historyDraft = command.text;
              final history = widget.session.commandHistory
                  .where((item) => item.startsWith(historyDraft))
                  .toList();
              if (history.isEmpty) return null;
              final index =
                  ((historyIndex ?? history.length) + intent.direction).clamp(
                    0,
                    history.length,
                  );
              historyIndex = index == history.length ? null : index;
              _replaceCommand(
                historyIndex == null ? historyDraft : history[index],
              );
              return null;
            },
          ),
        },
        child: TextField(
          controller: command,
          focusNode: inDialog ? dialogCommandFocus : commandFocus,
          autofocus: inDialog,
          onChanged: (_) => historyIndex = null,
          enabled: widget.session.canSend,
          readOnly: commandSubmitting,
          obscureText: widget.session.ansiLoginSensitive,
          autocorrect: !widget.session.ansiLoginPending,
          enableSuggestions: !widget.session.ansiLoginPending,
          textInputAction: TextInputAction.send,
          onSubmitted: (value) => _submitTyped(value, closeDialog: inDialog),
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            hintText: widget.session.ansiLoginSensitive
                ? '输入北侠口令'
                : widget.session.ansiLoginAwaitingEnter
                ? '按回车进入'
                : widget.session.canSend
                ? (inDialog ? '请输入行走或江湖指令' : '输入行走或江湖指令')
                : '入境后发送指令',
            hintStyle: TextStyle(
              fontSize: 12,
              color: Jianghu.muted(context).withValues(alpha: .8),
            ),
            filled: true,
            fillColor: Jianghu.well(context),
            contentPadding: inDialog
                ? const EdgeInsets.symmetric(horizontal: 14, vertical: 13)
                : const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(
                color: inDialog
                    ? Jianghu.gold(context).withValues(alpha: .72)
                    : Jianghu.line(context),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: Jianghu.gold(context), width: 1.4),
            ),
            prefixIconConstraints: inDialog
                ? null
                : const BoxConstraints(minWidth: 34, minHeight: 34),
            suffixIconConstraints: inDialog
                ? null
                : const BoxConstraints(minWidth: 34, minHeight: 34),
            prefixIcon: inDialog
                ? null
                : IconButton(
                    tooltip: '功能指令',
                    padding: EdgeInsets.zero,
                    onPressed: _openCommandDeck,
                    icon: Icon(
                      Icons.grid_view_outlined,
                      size: 17,
                      color: Jianghu.gold(context),
                    ),
                  ),
            suffixIcon: inDialog
                ? null
                : IconButton(
                    tooltip: commandSubmitting ? '停止本次指令' : '发送指令',
                    padding: EdgeInsets.zero,
                    onPressed: commandSubmitting
                        ? widget.session.cancelTypedCommands
                        : widget.session.canSend
                        ? () => _sendTyped(command.text)
                        : null,
                    icon: Icon(
                      commandSubmitting
                          ? Icons.stop_rounded
                          : Icons.send_rounded,
                      size: 16,
                      color: Jianghu.gold(context),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );

  KeyEventResult _completeCommand(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final prefix = command.text.trim();
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.tab ||
        keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        !widget.session.canSend ||
        widget.session.ansiLoginPending ||
        !node.hasPrimaryFocus ||
        !command.value.composing.isCollapsed ||
        prefix.isEmpty) {
      return KeyEventResult.ignored;
    }
    final session = widget.session;
    final matches = {
      'look',
      'hp',
      'help',
      for (final alias in session.automationAliases)
        if (alias.enabled && alias.match == AutomationMatch.exact)
          alias.pattern,
      if (session.automation.scriptJavaScriptState['aliases']
          case final List aliases)
        ...aliases.whereType<String>(),
      for (final row in _WorkspaceState.compassRows)
        for (final direction in row)
          if (direction.isNotEmpty) direction,
      for (final action in [...session.exits, ...session.shortcuts])
        if (action.command.isNotEmpty) action.command,
    }.where((candidate) => candidate.startsWith(prefix)).toList()..sort();
    if (matches.length == 1 && matches.single != command.text) {
      historyIndex = null;
      _replaceCommand(matches.single);
      return KeyEventResult.handled;
    }
    if (matches.length > 1) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            matches.take(6).join(' · ') + (matches.length > 6 ? ' …' : ''),
          ),
        ),
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _replaceCommand(String value) {
    command.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _sendTyped(String value) {
    _submitTyped(value);
  }

  void _restoreCommandFocus({required bool dialog}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.session.canSend) {
        (dialog ? dialogCommandFocus : commandFocus).requestFocus();
      }
    });
  }

  Future<void> _submitTyped(String value, {bool closeDialog = false}) async {
    if (commandSubmitting ||
        value.trim().isEmpty && !widget.session.ansiLoginAwaitingEnter)
      return;
    if (isRobotMenuCommand(value) || widget.session.isMissionCommand(value)) {
      if (!_sendCommand(value)) return;
      if (command.text == value) command.clear();
      historyIndex = null;
      return;
    }
    _refresh(() => commandSubmitting = true);
    try {
      final sent = await widget.session.sendTypedExpanded(value);
      if (!mounted) return;
      if (!_tryCommand(() => sent)) return;
      if (!widget.session.ansiLoginPending) {
        chronicle.recordCommand(value, manual: true);
      }
      if (command.text == value) command.clear();
      historyIndex = null;
      if (closeDialog) _closeLocal();
    } catch (error) {
      if (mounted) _commandRejected(_automationError(error));
    } finally {
      if (mounted) {
        _refresh(() => commandSubmitting = false);
        _restoreCommandFocus(dialog: closeDialog && localPanel != null);
      }
    }
  }

  void _openCommandInput() => _open(
    '指令',
    Padding(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.terminal, size: 17, color: Jianghu.gold(context)),
              const SizedBox(width: 7),
              Text(
                '请输入指令',
                style: TextStyle(
                  fontSize: 15,
                  color: Jianghu.gold(context),
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(child: _commandComposer(inDialog: true)),
              const SizedBox(width: 10),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: command,
                builder: (context, value, _) => FilledButton(
                  onPressed:
                      widget.session.canSend &&
                          (value.text.trim().isNotEmpty ||
                              widget.session.ansiLoginAwaitingEnter)
                      ? () => _submitTyped(command.text, closeDialog: true)
                      : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(76, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: const RoundedRectangleBorder(),
                  ),
                  child: const Text('确定'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            '回车确定 · ; 顺序执行 · ↑↓ 历史 · Tab 补全',
            style: TextStyle(fontSize: 11, color: Jianghu.muted(context)),
          ),
        ],
      ),
    ),
    form: true,
  );
}

class _HistoryIntent extends Intent {
  const _HistoryIntent(this.direction);
  final int direction;
}
