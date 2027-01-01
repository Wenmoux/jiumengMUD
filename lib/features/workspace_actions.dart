// [INPUT]: 会话发令结果、协议投影信笺与本地窗口。
// [OUTPUT]: 插件入口、快捷键分发、组合命令预检、拒发反馈和信笺开合。
// [POS]: Workspace 的界面动作分部；会话负责实际命令提交。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceActions on _WorkspaceState {
  bool _commandRejected(String message) {
    if (mounted) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
    return false;
  }

  bool _tryCommand(bool Function() attempt) {
    final session = widget.session;
    final before = session.notice;
    if (attempt()) return true;
    if (!session.canSend) return _commandRejected('连接不可用，指令未发送。');
    if (session.notice.isNotEmpty && session.notice != before) {
      return _commandRejected(session.notice);
    }
    final panel = session.panel;
    if (panel != null && session.canUseAnsiRawPanel(panel)) {
      return _commandRejected('上次查询尚未结束，指令未发送。可等待回包或选择「改看原文」。');
    }
    return _commandRejected('指令未发送，请检查输入和当前回包状态。');
  }

  bool _sendCommand(String value, {bool keepCommandGrid = false}) {
    final line = value.trim();
    if (line.isEmpty) return false;
    if (line == '_folio' || line == '_character') {
      characterFolio.open();
      return true;
    }
    if (isRobotMenuCommand(line)) {
      return _openRobotList(importFile: line == robotImportCommand);
    }
    if (widget.session.isAnsi && !{'_settings', '_mini'}.contains(line)) {
      final target = ansiListTarget(line);
      if (target != null) {
        final index = ansiCommandGroupIndex(ansiGroups, target);
        if (index < 0) return _commandRejected('此指令分类已失效，请重新选择。');
        return _openAnsiGroup(index);
      }
      if (line == '_ansi_environment') {
        if (!_tryCommand(() => widget.session.requestAnsiEnvironment())) {
          return false;
        }
        _closeLocal();
        ansiPanelPage = 0;
        return true;
      }
      if (line == '_inv') return _sendCommand('inventory');
      if (line == '_ansi_settings') {
        _refresh(
          () => localPanel = (
            title: 'ANSI 参数设置',
            content: _ansiFilterSettings(),
            width: 520,
            form: false,
          ),
        );
        return true;
      }
      if (line.contains(';') || hasAnsiCommandMacro(line)) {
        _sendAnsiCommandSequence(line);
        return true;
      }
      if (!_tryCommand(() => widget.session.send(value))) return false;
      chronicle.recordCommand(line, manual: false);
      if (widget.session.ansiPanelType(value) != null ||
          _isStructuredTransport && widget.session.panel != null ||
          line.startsWith('_ansi_panel ')) {
        _closeLocal();
        ansiPanelPage = 0;
      }
      return true;
    }
    final serverAction = widget.session.shortcuts.where((action) {
      final command = action.operation?.commandTemplate ?? action.command;
      return command.trim() == line;
    }).firstOrNull;
    if (serverAction != null) {
      return _openEntry(visibleText(serverAction.label), line);
    }
    final entry = switch (line) {
      'who -l' => ('道友', 'who -l'),
      'email' => ('信笺', 'email'),
      'maphere -m' => ('舆图', 'maphere -m'),
      'help anews' => ('邸报', 'help anews'),
      'wence' => ('听风', 'wence'),
      'inventory' => ('行囊', 'inventory'),
      'skills' => ('武学', 'skills'),
      'score' => ('人物', 'score'),
      'keju' => ('科举', 'keju'),
      'meridian' => ('经脉', 'meridian'),
      'equipment' => ('装备', 'equipment'),
      'querytitles' => ('称号', 'querytitles'),
      'jinjie ch' => ('头衔', 'jinjie ch'),
      '_settings' => ('机枢', '_settings'),
      '_mini' => ('状态', '_mini'),
      _ => null,
    };
    if (entry != null) {
      if (entry.$1 == '机枢') {
        _refresh(() {
          settingsOpen = true;
          localPanel = null;
          subPanel = null;
        });
        return true;
      }
      if (entry.$1 == '状态') {
        _refresh(() {
          miniMode = true;
          localPanel = null;
          subPanel = null;
        });
        return true;
      }
      return _openEntry(entry.$1, entry.$2);
    }
    if (!_submitAction([line], parent: widget.session.panel)) return false;
    chronicle.recordCommand(line, manual: false);
    if (!keepCommandGrid) _refresh(() => commandOpen = false);
    return true;
  }

  Future<void> _sendAnsiCommandSequence(String line) async {
    final session = widget.session;
    final sent = await session.sendTypedExpanded(line);
    if (!mounted) return;
    if (!sent) {
      _commandRejected(
        session.notice.isNotEmpty ? session.notice : '连接不可用或指令已取消。',
      );
      return;
    }
    chronicle.recordCommand(line, manual: false);
  }

  KeyEventResult _customShortcutKey(KeyEvent event) {
    if (widget.terminalMode && !settingsOpen && !miniMode) {
      if (_terminalKey(event)) return KeyEventResult.handled;
      if (_terminalPrompt != null) return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        characterFolio.isOpen) {
      characterFolio.close();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent ||
        !HardwareKeyboard.instance.isAltPressed ||
        widget.session.panel != null ||
        !widget.session.canSend) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey.keyLabel;
    final index = int.tryParse(key);
    if (index == null || index < 1 || index > customShortcuts.length) {
      return KeyEventResult.ignored;
    }
    final shortcut = customShortcuts[index - 1].$2;
    if (shortcut.isEmpty) return KeyEventResult.ignored;
    if (widget.terminalMode) {
      _terminalOrder(shortcut);
    } else {
      _sendCommand(shortcut);
    }
    return KeyEventResult.handled;
  }

  void _activateServerAction(String order) {
    if (order.isEmpty) return;
    if (widget.terminalMode) {
      _terminalOrder(order);
      return;
    }
    final panel = widget.session.panel;
    if (panel == null) {
      if (_tryCommand(() => widget.session.send(order))) {
        chronicle.recordCommand(order, manual: false);
      }
    } else {
      if (_submitAction([order], parent: panel)) {
        chronicle.recordCommand(order, manual: false);
      }
    }
  }

  bool _openEntry(String title, String commandText) {
    if (!widget.session.canSend) {
      _open(title, _Hint('入境后可使用此功能'));
      return false;
    }
    localPanel = null;
    subPanel = null;
    widget.session.closePanel();
    if (commandText == 'equipment') {
      commandText = widget.session.ansiCommand('equipment') ?? commandText;
    }
    return _tryCommand(() => widget.session.send(commandText));
  }

  void _closeLocal() {
    if (localPanel == null) return;
    _refresh(() => localPanel = null);
  }

  void _closeSub() {
    if (subPanel == null) return;
    _refresh(() => subPanel = null);
  }

  void _setPortraitPreview(bool value) {
    widget.setPortraitLayout(value);
    _refresh(() => portraitPreview = value);
    _setNativePortrait(value);
  }

  Future<void> _setNativePortrait(bool value) async {
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    try {
      await _WorkspaceState._windowChannel.invokeMethod<void>(
        'setPortrait',
        value,
      );
    } on PlatformException catch (error) {
      debugPrint('竖屏窗口切换失败：${error.message}');
    } on MissingPluginException {
      debugPrint('未注册竖屏窗口通道');
    }
  }

  Future<void> _open(String title, Widget content, {bool form = false}) async {
    final width = switch (title) {
      '行囊' || '背包' => 820.0,
      '人物' || '人物互动' || '道友' || 'NPC' => 760.0,
      _ => 640.0,
    };
    _refresh(() {
      subPanel = null;
      localPanel = (title: title, content: content, width: width, form: form);
    });
  }
}
