// [INPUT]: 协议、账号、Lua 发令钩子、命令宏和本地使命入口。
// [OUTPUT]: 账号运行器、Lua 无弹窗发令、脱敏录制、宏预检与 Telnet 目录查询。
// [POS]: GameSession 自动化组合根；Lua、机器人和触发器共享发送队列，手动输入只撤销手动别名批次。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

extension GameSessionAutomation on GameSession {
  /// 发送 Lua/触发器产生的普通游戏命令。
  ///
  /// 这里复用自动化队列的限速、断线检查和显式停止语义，但直接调用
  /// 会话原始发送出口，不经过手动 ANSI 目录面板。这样 Lua 里的
  /// `Send("ask ...")` 只发给服务器，不会把脚本带进交互弹窗。
  Future<bool> sendLuaPluginCommand(String command) async {
    final line = command.trim();
    if (line.isEmpty) return true;
    try {
      return await automation.executeCommands([line]);
    } on FormatException catch (error) {
      notice = error.message;
      _notify();
      return false;
    }
  }

  AutomationReplay get automationReplay => automationReplayRecorder.snapshot();

  String redactAutomationText(String text) {
    var result = text;
    final connection = _connection;
    if (connection == null) return result;
    for (final secret in [
      connection.login.password,
      connection.login.verification,
    ]) {
      if (secret.isNotEmpty) result = result.replaceAll(secret, '[口令]');
    }
    if (connection.login.account.isNotEmpty) {
      result = result.replaceAll(
        RegExp(RegExp.escape(connection.login.account), caseSensitive: false),
        '[角色]',
      );
    }
    return result;
  }

  List<AutomationAlias> get automationAliases =>
      _aliasesScope == automationScope ? List.unmodifiable(_aliases) : const [];

  Future<void> loadAutomationAliases() async {
    final scope = automationScope;
    final aliasGeneration = _aliasGeneration;
    final generation = _generation;
    if (scope == null) return;
    final aliases = await AutomationStorage(scope).readAliases();
    if (scope != automationScope ||
        generation != _generation ||
        aliasGeneration != _aliasGeneration) {
      return;
    }
    updateAutomationAliases(aliases);
  }

  void updateAutomationAliases(List<AutomationAlias> aliases) {
    _aliases = List.unmodifiable(aliases);
    _aliasesScope = automationScope;
    _aliasGeneration++;
    _notify();
  }

  void cancelTypedCommands() {
    _typedGeneration++;
    automation.cancelManualCommands();
  }

  Future<bool> sendTypedExpanded(String input) async {
    if (ansiLoginPending) return sendAnsiInput(input, sensitive: true);
    final host = _luaPluginHost;
    if (!_luaDispatching &&
        host?.plugins.any((plugin) => plugin.enabled) == true) {
      if (await host!.onSend(input)) return true;
      _luaDispatching = true;
      try {
        return await sendTypedExpanded(input);
      } finally {
        _luaDispatching = false;
      }
    }
    final scope = automationScope;
    final generation = _generation;
    final ticket = ++_typedGeneration;
    final runtime = automation;
    final commandRevision = runtime.commandRevision;
    bool current() =>
        scope == automationScope &&
        generation == _generation &&
        ticket == _typedGeneration &&
        commandRevision == runtime.commandRevision &&
        canSend;
    if (!canSend) return false;
    try {
      final javascript = await runtime.executeJavaScriptCommand(input);
      if (javascript != null) {
        if (javascript && current()) {
          _rememberCommand(input.trim());
          if (commandEcho)
            _apply(GameEvent(EventKind.text, '› ${input.trim()}'));
          _notify();
        }
        return javascript && current();
      }
      try {
        if (_aliasesScope != scope) await loadAutomationAliases();
      } on Object {
        if (current()) {
          notice = '别名库暂时不可读取，继续使用当前有效别名或普通指令';
          _notify();
        }
      }
      if (!current()) return false;
      final aliases = automationAliases
          .where(
            (alias) =>
                alias.enabled && automation.isTriggerGroupEnabled(alias.group),
          )
          .toList();
      final macro = isAnsi && hasAnsiCommandMacro(input);
      final parts = macro ? expandAnsiCommandMacro(input) : input.split(';');
      if (aliases.isEmpty && !macro) return sendTyped(input);
      final aliasGeneration = _aliasGeneration;
      final commands = <String>[];
      final matchedGroups = <String, int>{};
      var expanded = macro;
      for (final part in parts) {
        final command = part.trim();
        if (command.isEmpty) continue;
        List<String>? replacement;
        for (final alias in aliases) {
          final groupRevision = automation.triggerGroupRevision(alias.group);
          replacement = await expandAutomationAliases(
            [alias],
            command,
            variables: automation.aliasVariables,
          );
          if (!current() || aliasGeneration != _aliasGeneration) return false;
          if (replacement != null) {
            if (!automation.isTriggerGroupEnabled(alias.group) ||
                groupRevision != automation.triggerGroupRevision(alias.group)) {
              return false;
            }
            matchedGroups.putIfAbsent(alias.group, () => groupRevision);
            break;
          }
        }
        expanded = expanded || replacement != null;
        commands.addAll(replacement ?? [command]);
      }
      if (!current() ||
          aliasGeneration != _aliasGeneration ||
          matchedGroups.entries.any(
            (group) =>
                !automation.isTriggerGroupEnabled(group.key) ||
                group.value != automation.triggerGroupRevision(group.key),
          )) {
        return false;
      }
      if (!expanded) return sendTyped(input);
      if (commands.any(isMissionCommand)) {
        if (commands.length == 1) return sendTyped(commands.single);
        throw const FormatException('请单独使用 task1 查看使命。');
      }
      if (commands.isEmpty ||
          commands.length > 80 ||
          commands.join('\n').length > 8192 ||
          commands.any(
            (command) =>
                !validAutomationCommand(command) ||
                command.startsWith('_') ||
                command.contains(';'),
          )) {
        throw const FormatException('别名展开须为 1 至 80 条单行游戏命令，总长最多 8192 字');
      }
      if (isAnsi) _encodeAnsiCommand(commands.join(ansiLineEnding));
      if (!current()) return false;
      final sent = await automation.executeCommands(
        commands,
        groups: matchedGroups.keys,
        cancelOnManualInput: true,
      );
      if (sent && current()) {
        _rememberCommand(input.trim());
        commandHistory.remove(input.trim());
        _append(commandHistory, input.trim(), 30);
        if (commandEcho) _apply(GameEvent(EventKind.text, '› ${input.trim()}'));
        _notify();
      }
      return sent && current();
    } on FormatException catch (error) {
      if (current()) {
        notice = error.message;
        _notify();
      }
      return false;
    }
  }

  String? get automationScope {
    if (phase == SessionPhase.demo) return 'demo';
    final connection = _connection;
    if (connection == null) return null;
    return jsonEncode([
      connectionScope,
      connection.endpoint.address,
      connection.endpoint.port,
      connection.login.account,
    ]);
  }

  SessionAutomation get automation {
    final scope = automationScope;
    return _automation = _automationScopes.putIfAbsent(
      scope,
      () => SessionAutomation(
        onEvent: (source, text, {fields, rawText}) {
          if (automationScope == scope &&
              !ansiLoginPending &&
              (!isAnsi || _ansiRefresh.entered || room.isNotEmpty)) {
            automationReplayRecorder.add(
              source,
              text,
              fields: fields,
              rawText: rawText,
            );
          }
        },
        ready: () => automationScope == scope && canSend && !ansiLoginPending,
        readyReason: () => automationReadyReason,
        transmitReady: () => !isAnsi || !_ansiQueryBusy,
        beginQuery: isAnsi && !usesEvennia ? _beginAnsiAutomationQuery : null,
        supportsPrompt: isAnsi,
        auxiliaryReady: () =>
            automationScope == scope &&
            canSend &&
            (!isAnsi || _ansiRefresh.entered) &&
            !needsCharacterName &&
            // A completed room is enough to start a robot. Read-only panels
            // may remain visible; only a live input template/confirmation
            // blocks the shared send queue.
            panel?.panelPart != PanelPart.inputTemplate &&
            panel?.confirmation == null,
        room: () => (
          name: visibleText(room).trim(),
          description: visibleText(description).trim(),
          revision: roomRevision,
        ),
        exits: () => List.unmodifiable(exits),
        objects: () => List.unmodifiable(objects),
        player: () =>
            statusValues
                .where(
                  (value) => const {'姓名', '名字', '角色名'}.contains(value.name),
                )
                .firstOrNull
                ?.value ??
            '',
        transmit: (command) => phase == SessionPhase.demo || _write(command),
      ),
    );
  }
}
