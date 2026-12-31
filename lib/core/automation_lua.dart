// [INPUT]: 原包Lua调用、源码、当前变量、运行租约和脚本步骤树。
// [OUTPUT]: Lua效果提交、表达式返回续行、共用指令队列与取消。
// [POS]: 自动化的Lua宿主接入；预演临时运行，正式运行按包持有VM。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
part of 'automation.dart';

extension AutomationLuaExecution on SessionAutomation {
  Future<void> _executeLua(
    AutomationTrigger rule,
    ScriptStep action,
    List<String?> groups,
    Map<String, String> context,
    AutomationData data,
    Map<String, String> variables,
    Map<String, String> luaValues, {
    _TriggerGeneration? generation,
    _Run? run,
    required List<String> out,
    required Map<String, ScriptLuaRuntime> previewLua,
  }) async {
    final call = action.value.startsWith('%%')
        ? ScriptLuaCall.parse(action.value, rule.scriptModule)
        : null;
    final target = action.name.split('::');
    final module = call?.module ?? target.first;
    final function = call?.function ?? target.last;
    final expr = ScriptExpression(
      variables,
      groups,
      context['line']!,
      module: rule.scriptModule,
      legacyValues: rule.legacyValues,
      rawLine: context['rawline'],
      luaValues: luaValues,
    );
    final arguments = call == null
        ? (jsonDecode(action.value) as List).cast<String>()
        : [for (final value in call.arguments) expr.text(value)];
    final sources = <String, String>{};
    for (final entry in [
      rule,
      ..._rules.where((r) => r.scriptScope == rule.scriptScope),
    ]) {
      for (final source in entry.luaSources.entries) {
        if (sources.containsKey(source.key) &&
            sources[source.key] != source.value) {
          throw const FormatException('同包扩展源码模块重复且内容不同');
        }
        sources[source.key] = source.value;
      }
    }
    if (!sources.containsKey(module))
      throw FormatException('扩展函数缺少模块源码：$module');
    final runtime = generation == null
        ? previewLua.putIfAbsent(
            rule.scriptScope,
            () => ScriptLuaRuntime(sources: sources),
          )
        : generation.lua.putIfAbsent(
            rule.scriptScope,
            () => ScriptLuaRuntime(sources: sources),
          );
    void cancel() => runtime.cancel();
    run?.cleanup.add(cancel);
    try {
      final effects = await runtime.execute(
        module: module,
        function: function,
        arguments: arguments,
        variables: variables,
        rawHistory: context['__rawHistory'] == null
            ? [context['rawline'] ?? context['line']!]
            : (jsonDecode(context['__rawHistory']!) as List).cast<String>(),
      );
      run?.check();
      for (final effect in effects) {
        if (effect.kind == LuaHostEffectKind.order) {
          final program = ScriptProgram.compile(module, effect.value);
          for (final step in program.operations) {
            if (const {
              ScriptOp.luaCall,
              ScriptOp.javascript,
              ScriptOp.input,
            }.contains(step.op)) {
              throw const FormatException('扩展发令不能递归执行扩展或打开输入');
            }
            if (step.op == ScriptOp.send) {
              ScriptProgram.staticOrders(
                step.value
                    .replaceAllMapped(
                      ScriptExpression.variablePattern,
                      (_) => 'value',
                    )
                    .replaceAll(RegExp(r'%\d+'), 'value'),
                blockedOrders: rule.blockedScriptOrders,
              );
            }
          }
        }
      }
      // 全批动作编译通过后再提交变量，函数结果仍是数据，不声明发令身份。
      void setVariable(LuaHostEffect effect) {
        final draft = generation == null
            ? data
            : (generation.packages[rule.scriptScope] ?? _triggerData).copy();
        if (effect.kind == LuaHostEffectKind.clear) {
          for (final key
              in variables.keys
                  .where(
                    (key) =>
                        key == effect.name || key.startsWith('${effect.name}.'),
                  )
                  .toList()) {
            draft.clearVariable(key);
            variables.remove(key);
            generation?.orders[rule.scriptScope]?.remove(key);
          }
        } else {
          draft.set(effect.name, effect.value);
          variables[effect.name] = effect.value;
        }
        generation?.orders[rule.scriptScope]?.remove(effect.name);
        final note = effect.kind == LuaHostEffectKind.clear
            ? '清空 ${effect.name}'
            : '变量 ${effect.name} = ${effect.value}';
        if (run == null) {
          out.add(note);
        } else {
          _trace?.call(note);
        }
        if (generation != null) {
          if (rule.scriptScope.isEmpty) {
            _triggerData = draft;
          } else {
            generation.packages[rule.scriptScope] = draft;
          }
        }
      }

      for (final effect in effects) {
        run?.check();
        if (effect.kind == LuaHostEffectKind.set ||
            effect.kind == LuaHostEffectKind.clear) {
          if (generation == null) {
            setVariable(effect);
          } else {
            await _withData(generation, run!, () => setVariable(effect));
          }
        } else if (effect.kind == LuaHostEffectKind.note) {
          if (run == null) {
            out.add(effect.value);
          } else {
            _record(effect.value);
          }
        } else if (effect.kind == LuaHostEffectKind.order) {
          if (run != null && !identical(generation, _triggers))
            throw const FormatException('扩展运行代次已结束');
          final nested = rule.edited(
            scriptModule: module,
            script: effect.value,
          );
          out.addAll(
            await _scriptBody(
              nested,
              groups,
              context,
              data,
              generation: generation,
              run: run,
              previewLua: previewLua,
            ),
          );
        }
      }
      if (action.no.isNotEmpty) {
        luaValues[action.no.single.value] = effects
            .singleWhere((e) => e.kind == LuaHostEffectKind.result)
            .value;
      }
    } catch (_) {
      runtime.close();
      rethrow;
    } finally {
      run?.cleanup.remove(cancel);
      if (generation != null && runtime.isClosed) {
        generation.lua.remove(rule.scriptScope);
      }
    }
  }
}
