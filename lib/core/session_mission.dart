// [INPUT]: 当前 ANSI 档案与连接、使命查询和逻辑行。
// [OUTPUT]: 风云端点识别、task1 信笺、单次查询结果和断线取消。
// [POS]: GameSession 在共享发令出口串行提交使命查询。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

class _MissionRequest {
  _MissionRequest(MissionQuery query) : collector = MissionCollector(query);
  final MissionCollector collector;
  final result = Completer<MissionReply>();
  Timer? timeout;

  void finish(MissionReply reply) {
    timeout?.cancel();
    result.complete(reply);
  }
}

extension GameSessionMission on GameSession {
  bool get _officialFengyun =>
      isAnsi &&
      connectionAddress.trim().toLowerCase() == fengyunHost &&
      connectionPort == fengyunPort &&
      (ansiProfile == AnsiProfile.generic ||
          ansiProfile == AnsiProfile.fengyun);

  bool get allowsMissions =>
      isAnsi && (ansiProfile == AnsiProfile.fengyun || _officialFengyun);

  int get missionGeneration => _generation;

  bool isMissionCommand(String command) =>
      allowsMissions && command.trim() == 'task1';

  bool _openMission() {
    if (_ansiQueryBusy) {
      notice = '还有查询未结束，请稍后再查看使命。';
      _notify();
      return false;
    }
    showAnsiPanel(
      '使命',
      const [],
      presentation: const PanelPresentation(kind: 'fengyun-mission'),
    );
    return true;
  }

  Future<MissionReply> queryMission(MissionQuery query) async {
    if (!allowsMissions || !canSend || !_ansiRefresh.entered && room.isEmpty) {
      return const MissionReply(error: '请先进入风云世界，再查看使命。');
    }
    final state = _ansiRefresh;
    if (_ansiQueryBusy) return const MissionReply(error: '还有查询未结束，请稍后再试。');
    if (state.missionTimedOut && query.mode != MissionMode.catalog) {
      return const MissionReply(error: '上次查询超时，请先刷新清单。');
    }
    if (!_validLine(query.command) || !_writeAnsiCommand(query.command)) {
      return const MissionReply(error: '使命查询未发送，请检查连接和名单长度。');
    }
    final request = state.mission = _MissionRequest(query);
    request.timeout = Timer(const Duration(seconds: 6), () {
      if (!identical(state.mission, request)) return;
      state.mission = null;
      state.missionTimedOut = true;
      request.finish(const MissionReply(error: '未收到完整使命回包，请检查区服并刷新清单。'));
      _notify();
    });
    return request.result.future;
  }

  bool _missionLine(String plain, {bool preview = false}) {
    final state = _ansiRefresh;
    final request = state.mission;
    if (request == null && !state.missionTimedOut) return false;
    final line = plain.trim().replaceFirst(_ansiPromptPrefix, '');
    if (preview) {
      return line.isNotEmpty &&
          (line.startsWith(MissionCollector.prefix) ||
              MissionCollector.prefix.startsWith(line));
    }
    if (!line.startsWith(MissionCollector.prefix)) return false;
    if (state.missionTimedOut) {
      if (request != null &&
          (line.startsWith('##TL|A|') || line.startsWith('##TL|N|'))) {
        state.missionTimedOut = false;
      } else {
        if (line == MissionCollector.end) state.missionTimedOut = false;
        return true;
      }
    }
    final reply = request?.collector.read(line);
    if (reply != null) {
      state.mission = null;
      request!.finish(reply);
    }
    return true;
  }
}
