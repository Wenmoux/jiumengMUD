// [INPUT]: 编译后的倒计时动作、触发来源、捕获与会话代次。
// [OUTPUT]: 同包同编号刷新、零秒取消、到期执行和停止清理。
// [POS]: 触发执行器的单次延时分支，与周期计时器共用会话发送队列。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

extension _AutomationCountdown on SessionAutomation {
  void _scheduleCountdown(
    AutomationTrigger rule,
    ScriptStep action,
    _TriggerGeneration generation,
    List<String?> groups,
    Map<String, String> context,
  ) {
    final owner = generation.runs[rule.id];
    if (owner == null || owner.cancelled) return;
    final key = (rule.scriptScope, action.name);
    generation.countdowns.remove(key)?.cancel();
    final ms = int.parse(action.value);
    if (ms == 0 || generation.timersClosed || action.yes.isEmpty) return;
    if (generation.countdowns.length >= SessionAutomation._queueLimit) {
      throw const FormatException('同时倒计时超过上限');
    }
    final lease = _Run();
    generation.countdowns[key] = lease;
    owner.cleanup.add(lease.cancel);
    final timer = Timer(Duration(milliseconds: ms), () async {
      if (lease.cancelled || !identical(generation, _triggers)) return;
      // 到期动作可以再次设置同编号倒计时，新一轮归属原始触发器。
      generation.countdowns.remove(key);
      generation.expiring.add(lease);
      if (generation.pendingScripts >= SessionAutomation._queueLimit) {
        lease.cancel();
        _triggerFault(rule, const FormatException('倒计时结束时，待执行脚本队列已满'));
        return;
      }
      generation.pendingScripts++;
      try {
        await _script(
          rule,
          groups,
          context,
          _triggerData,
          generation: generation,
          run: lease,
          expiry: action,
        );
      } catch (error) {
        if (!lease.cancelled) _triggerFault(rule, error);
      } finally {
        generation.pendingScripts--;
        lease.cancel();
        if (identical(_triggers, generation)) _onScriptStep?.call();
      }
    });
    lease.cleanup.add(() {
      timer.cancel();
      generation.expiring.remove(lease);
      owner.cleanup.remove(lease.cancel);
      if (identical(generation.countdowns[key], lease)) {
        generation.countdowns.remove(key);
      }
    });
  }
}
