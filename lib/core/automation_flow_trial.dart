// [INPUT]: 已发现的入口、启动表单、逐条文字或结构化样例。
// [OUTPUT]: 独立运行一轮脚本，记录当前监听、匹配结果与拟发送指令。
// [POS]: 编辑器与离线回放共用事件校验和会话运行器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation_replay.dart';

class AutomationFlowTrial {
  AutomationFlowTrial(
    AutomationFlow flow,
    Map<String, String> inputs,
    this._changed,
  ) {
    _runtime = _offlineRuntime(() => !_closed, _trace, _trace);
    try {
      _runtime.startFlow(
        flow.label,
        flow,
        taskKey: flow.entry.taskKey,
        inputs: inputs,
        limit: 1,
      );
      _runtime.addListener(_changed);
      _deadline = Timer(
        const Duration(milliseconds: AutomationReplay.maxDurationMs),
        () {
          if (running) {
            _trace('试跑达到 120 秒，已停止');
            stop();
          }
        },
      );
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  late final SessionAutomation _runtime;
  final void Function() _changed;
  final _lines = Queue<String>();
  Timer? _deadline;
  bool _closed = false, _notificationPending = false;
  int _received = 0;

  bool get running => !_closed && _runtime.activeScriptTitle != null;
  int get completed => _runtime.scriptCompleted;
  Map<String, Object?> get javascriptState => _runtime.scriptJavaScriptState;
  List<String> get lines => List.unmodifiable(_lines);
  List<ScriptListener> listeners(AutomationSource source) =>
      _runtime.scriptListeners(source);

  void _trace(String line) {
    if (_closed || line.startsWith('触发 · ') || line == '触发器已启用') return;
    if (_lines.length == 200) _lines.removeFirst();
    _lines.add(line);
    if (_notificationPending) return;
    _notificationPending = true;
    scheduleMicrotask(() {
      _notificationPending = false;
      if (!_closed) _changed();
    });
  }

  void reply(
    AutomationSource source,
    String text, {
    Map<String, Object?> fields = const {},
  }) {
    if (!running) throw const FormatException('请先开始试跑');
    if (_received >= AutomationReplay.maxEvents)
      throw const FormatException('本次样例已达上限，请重新试跑');
    final event = _readEvent({
      'source': source.wire,
      'afterMs': 0,
      if (source == AutomationSource.structured) ...{
        'topic': text.trim(),
        'fields': fields,
      } else ...{
        'text': visibleText(text),
        if (text != visibleText(text)) 'rawText': _replayColoredText(text),
      },
    });
    _received++;
    final hits = _runtime.scriptMessageHits;
    final receipt = _received;
    _trace('模拟回执 · $text');
    _deliver(_runtime, event);
    _runtime.settleScriptMatches().then((_) {
      if (!running || receipt != _received) return;
      if (javascriptState.isNotEmpty) {
        _changed();
        return;
      }
      if (_runtime.scriptMessageHits != hits) {
        _changed();
        return;
      }
      final active = listeners(source);
      if (active.isEmpty) {
        _trace('当前没有开启消息触发');
      } else if (active.first.source != source) {
        _trace('回执来源不符，请切换来源');
      } else if (active.first.step > 0) {
        _trace('等待后续条件 · ${active.first.pattern}');
      } else {
        _trace('本次未触发动作，请核对匹配内容和冷却时间');
      }
    });
  }

  void stop() {
    _deadline?.cancel();
    if (running) _runtime.stop();
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _deadline?.cancel();
    _runtime.removeListener(_changed);
    _runtime.dispose();
  }
}
