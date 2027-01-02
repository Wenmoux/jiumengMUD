// [INPUT]: 连接角色存储键、命令宏、脚本发令钩子、武学巡检和导航器。
// [OUTPUT]: 账号方案快照、Lua 入境恢复与文件持久化、发令、录制、宏预检与目录查询。
// [POS]: GameSession 自动化组合根；Lua、机器人和触发器共享发送队列，手动输入只撤销手动别名批次。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

// 每次明确离开角色都会释放这个库。网络重连和换页沿用同一宿主与文件对象。
class _SessionLuaLibrary {
  _SessionLuaLibrary(this.session, this.storage, this.host);
  final GameSession session;
  final LuaPluginStorage storage;
  final LuaPluginHost host;
  List<LuaPluginRecord> records = const [];
  Future<void>? loading;
  Future<void>? activation;
  Timer? _variableSaveTimer;
  bool _variableSavePending = false;
  bool _editing = false;

  bool get current =>
      identical(session._luaLibrary, this) &&
      identical(session._luaPluginHost, host) &&
      session.automationScope == storage.scope;

  Future<void> load() => loading ??= _load();

  Future<void> _load() async {
    try {
      final saved = await storage.read();
      if (!current) return;
      records = [for (final record in saved) _install(record)];
    } catch (_) {
      loading = null;
      rethrow;
    }
  }

  LuaPluginRecord _install(LuaPluginRecord record) {
    final installed = host.installed(record.bundle.id);
    if (installed == null) {
      host.install(record.bundle, variables: record.variables);
      return record;
    }
    return LuaPluginRecord(
      installed.bundle,
      enabled: installed.enabled,
      validated: record.validated,
      variables: record.variables,
    );
  }

  Future<void> restore() async {
    try {
      await load();
      for (final record in records) {
        if (!current) return;
        if (!session.canSend ||
            session.isAnsi && !session._ansiRefresh.entered) {
          activation = null;
          return;
        }
        final id = record.bundle.id;
        if (record.enabled && records.contains(record) && !host.isEnabled(id)) {
          await session.setLuaPluginEnabled(id, true);
        }
      }
    } catch (_) {
      if (current) {
        session.notice = '无法读取 Lua 插件，请在机枢检查插件库';
        session._notify();
      }
    }
  }

  void filesChanged(LuaPluginBundle bundle) {
    if (!current ||
        storage.scope == 'demo' ||
        !records.any((item) => identical(item.bundle, bundle))) {
      return;
    }
    unawaited(_flushFiles());
  }

  void variablesChanged(String id, Map<String, String> variables) {
    if (!current || storage.scope == 'demo') return;
    final index = records.indexWhere((item) => item.bundle.id == id);
    if (index < 0) return;
    final previous = records[index].variables;
    if (_sameVariables(previous, variables)) return;
    final next = List<LuaPluginRecord>.from(records);
    final record = records[index];
    next[index] = LuaPluginRecord(
      record.bundle,
      enabled: record.enabled,
      validated: record.validated,
      variables: Map.unmodifiable(variables),
    );
    records = List.unmodifiable(next);
    _variableSavePending = true;
    _variableSaveTimer ??= Timer(const Duration(milliseconds: 300), () {
      _variableSaveTimer = null;
      if (_variableSavePending) unawaited(_flushVariables());
    });
  }

  static bool _sameVariables(
    Map<String, String> left,
    Map<String, String> right,
  ) {
    if (left.length != right.length) return false;
    for (final entry in left.entries) {
      if (right[entry.key] != entry.value) return false;
    }
    return true;
  }

  Future<void> save(List<LuaPluginRecord> next) async {
    if (!current) throw const FormatException('连接身份已变化，请重新打开机枢');
    if (_editing) throw const FormatException('正在保存插件，请稍后重试');
    _editing = true;
    final previous = records;
    final currentVariables = {
      for (final record in records) record.bundle.id: record.variables,
    };
    final nextRecords = List<LuaPluginRecord>.unmodifiable([
      for (final record in next)
        LuaPluginRecord(
          record.bundle,
          enabled: record.enabled,
          validated: record.validated,
          variables: currentVariables[record.bundle.id] ?? record.variables,
        ),
    ]);
    try {
      records = nextRecords;
      try {
        await storage.save(records);
      } catch (_) {
        records = previous;
        rethrow;
      }
      if (!current) return;
      final ids = {for (final record in records) record.bundle.id};
      for (final item in previous) {
        if (!ids.contains(item.bundle.id)) host.remove(item.bundle.id);
      }
      for (final item in records) {
        final bundle = item.bundle;
        if (!identical(host.installed(bundle.id)?.bundle, bundle)) {
          host.install(bundle, variables: item.variables);
          if (item.enabled &&
              !await session.setLuaPluginEnabled(bundle.id, true)) {
            throw FormatException('「${bundle.name}」已保存，启动失败，请检查插件日志');
          }
          if (!current) return;
        } else {
          host.setVariables(bundle.id, item.variables);
        }
      }
    } finally {
      _editing = false;
    }
  }

  Future<void> _flushFiles() async {
    try {
      await storage.save(records, coalesce: true);
    } catch (_) {
      if (current) {
        session.notice = 'Lua 数据文件保存失败，请检查存储目录';
        session._notify();
      }
    }
  }

  Future<void> _flushVariables() async {
    if (!current || !_variableSavePending) return;
    _variableSavePending = false;
    try {
      await storage.save(records, coalesce: true);
    } catch (_) {
      _variableSavePending = true;
      if (current) {
        session.notice = 'Lua变量保存失败，请检查存储目录';
        session._notify();
      }
    }
  }
}

extension GameSessionAutomation on GameSession {
  _SessionLuaLibrary get _libraryForRole => _luaLibrary ??= _SessionLuaLibrary(
    this,
    LuaPluginStorage(automationScope!),
    luaPlugins,
  );

  void _restoreLuaOnEntry() {
    if (_disposed ||
        !canSend ||
        _connection == null ||
        _luaLibrary?.activation != null) {
      return;
    }
    final library = _libraryForRole;
    library.activation = library.restore();
  }

  Future<List<LuaPluginRecord>> loadLuaPlugins() async {
    if (_disposed || automationScope == null) return const [];
    final library = _libraryForRole;
    await library.load();
    await library.activation;
    if (!library.current) return const [];
    return [
      for (final record in library.records)
        LuaPluginRecord(
          record.bundle,
          enabled: library.host.isEnabled(record.bundle.id),
          validated: record.validated,
          variables: record.variables,
        ),
    ];
  }

  Future<void> saveLuaPlugins(
    LuaPluginHost owner,
    List<LuaPluginRecord> records,
  ) {
    final library = _luaLibrary;
    if (library == null || !identical(library.host, owner)) {
      throw const FormatException('连接身份已变化，请重新打开机枢');
    }
    return library.save(records);
  }

  /// 发送 Lua/触发器产生的普通游戏命令。
  ///
  /// 这里复用自动化队列的限速、断线检查和显式停止语义，但直接调用
  /// 会话原始发送出口，不经过手动 ANSI 目录面板。这样 Lua 里的
  /// `Send("ask ...")` 只发给服务器，不会把脚本带进交互弹窗。
  Future<bool> sendLuaPluginCommand(String command) async {
    if (_waitingForLuaEntry) return false;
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
      _aliasesScope == automationScope ? _aliases : const [];

  Future<AutomationSnapshot?> loadAutomationSnapshot() async {
    final scope = automationScope;
    if (scope == null) return null;
    final aliases = _aliasGeneration;
    final generation = _generation;
    final snapshot = await AutomationStorage(scope).readSnapshot();
    if (_disposed || scope != automationScope || generation != _generation) {
      return null;
    }
    if (aliases == _aliasGeneration) updateAutomationAliases(snapshot.aliases);
    return snapshot;
  }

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
    if (host != null && hasEnabledLuaPlugin && !_waitingForLuaEntry) {
      final generation = _generation;
      if (await host.onSend(input)) return true;
      if (generation != _generation || !identical(host, _luaPluginHost)) {
        return false;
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
          if (commandEcho) {
            _apply(GameEvent(EventKind.text, '› ${input.trim()}'));
          }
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
        _recordHistory(input.trim());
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

  String? get automationScope =>
      phase == SessionPhase.demo ? 'demo' : _connection?.automationScope;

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
        gps: (
          snapshot: _pluginGpsSnapshot,
          owner: () => activeGps?.navigationOwner,
          navigate: (target, owner) => _navigatePluginGps(target, owner),
          stop: (owner) {
            final current = activeGps;
            if (current != null && identical(current.navigationOwner, owner)) {
              current.stop();
            }
          },
        ),
        readJavaScriptState: (id) {
          if (scope == null || automationScope != scope) {
            return Future.value(const {});
          }
          return JavaScriptStateStorage(scope!).read(id);
        },
        writeJavaScriptState: (id, state) {
          if (scope != null && automationScope == scope) {
            return JavaScriptStateStorage(scope!).write(id, state);
          }
          return Future.value();
        },
        auxiliaryTransmit: isAnsi && !usesStructuredTransport
            ? _transmitAnsiSkill
            : null,
        transmitReady: () => !isAnsi || !_ansiQueryBusy,
        beginQuery: isAnsi && !usesStructuredTransport
            ? _beginAnsiAutomationQuery
            : null,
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
