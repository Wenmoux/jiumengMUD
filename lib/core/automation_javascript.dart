// [INPUT]: JavaScript步骤、原生宿主效果、共享发送队列与会话文字事件。
// [OUTPUT]: JS启动、raw/clean/GMCP接收、别名命令、输入效果和停止释放。
// [POS]: 自动化运行器的JavaScript分部，与Lua共用规则代次和取消。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
part of 'automation.dart';

extension AutomationJavaScriptExecution on SessionAutomation {
  Map<String, Object?> get _javaScriptStatus => {
    'name': player(),
    'room': room().name,
    'is_fighting': _fighting,
  };
  Future<void> _executeJavaScript(
    AutomationTrigger rule,
    _Run run,
    _TriggerGeneration generation,
  ) async {
    final program = rule.javascript;
    if (program == null) throw const FormatException('JavaScript入口缺少方案');
    if (generation.javascript.containsKey(rule.id)) {
      throw const FormatException('此JavaScript脚本已在运行');
    }
    final runtime = ScriptJavaScriptRuntime(
      program: program,
      onEffects: (effects) => _applyJavaScriptEffects(effects, run),
      onState: (state) {
        if (!identical(generation, _triggers) || run.cancelled) return;
        _notifyJavaScript();
      },
      onFault: (error) {
        if (!identical(generation, _triggers) || run.cancelled) return;
        run.cancel();
        if (error is FormatException &&
            error.message == 'JavaScript执行超时' &&
            _finishScriptTask != null) {
          _scriptNote = error.message;
          _finishScriptTask!('timeout');
        } else {
          _triggerFault(rule, error);
        }
      },
    );
    generation.javascript[rule.id] = runtime;
    run.cleanup.add(runtime.close);
    await runtime.start(status: _javaScriptStatus);
  }

  Future<void> _applyJavaScriptEffects(
    List<JavaScriptHostEffect> effects,
    _Run run,
  ) async {
    // 原脚本可产生任何普通游戏命令。整批先检查，再进入共用限速队列。
    for (final effect in effects.where((effect) => effect.kind == 'send')) {
      if (effect.fields['command'] is! String ||
          !validAutomationCommand(effect.fields['command'] as String) ||
          (effect.fields['command'] as String).startsWith('_')) {
        throw const FormatException('JavaScript发令须为有效单行游戏命令');
      }
    }
    for (final effect in effects) {
      run.check();
      final value = effect.fields;
      switch (effect.kind) {
        case 'send':
          final command = value['command'];
          if (command is! String) throw const FormatException('JavaScript发令无效');
          await _send(command, run);
        case 'local':
          _record('JavaScript · ${value['text'] ?? ''}', run: run);
        case 'diagnostic':
          _record('JavaScript诊断 · ${value['message'] ?? ''}', run: run);
        case 'input':
          final text = value['text'];
          if (text is! String ||
              text.length > 8192 ||
              value['operation'] != 'set' && value['operation'] != 'append') {
            throw const FormatException('JavaScript输入效果无效');
          }
          final next = value['operation'] == 'append'
              ? _javaScriptInput + text
              : text;
          if (next.length > 8192)
            throw const FormatException('JavaScript输入效果超过8192字');
          _javaScriptInput = next;
          _javaScriptInputRevision = ++SessionAutomation._javaScriptInputSerial;
          _notifyJavaScript();
        case 'displayTimer':
          _record(
            'JavaScript计时 · ${value['label'] ?? ''} · ${value['value'] ?? ''}',
            run: run,
          );
        case 'timerStart' || 'timerCancel':
          break;
      }
    }
  }

  Future<void> receiveJavaScript(String raw, String clean) async {
    final generation = _triggers;
    if (generation == null || generation.javascript.isEmpty) return;
    for (final runtime in generation.javascript.values.toList()) {
      if (!runtime.isClosed) {
        try {
          await runtime.receive(raw, clean, status: _javaScriptStatus);
        } catch (error) {
          _record('JavaScript接收 · ${SessionAutomation._error(error)}');
        }
      }
    }
  }

  Future<bool?> executeJavaScriptCommand(String command) async {
    if (command.trimLeft().startsWith('_')) return null;
    if (_scriptTask != null)
      return await _scriptTask!.executeJavaScriptCommand(command);
    final generation = _triggers;
    if (generation == null || generation.javascript.isEmpty) return null;
    final runtimes = generation.javascript.values
        .where((r) => !r.isClosed)
        .toList();
    if (runtimes.isEmpty) return null;
    if (runtimes.length != 1)
      throw const FormatException('多个JavaScript脚本无法同时接收同一输入');
    await runtimes.single.command(command);
    return true;
  }
}
