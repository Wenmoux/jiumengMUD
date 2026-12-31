// [INPUT]: 当前会话运行器、窗口边界与工作台拖动手势。
// [OUTPUT]: 首页可拖动缩放的机器人日志窗，以及可恢复的单图标状态。
// [POS]: 工作台最上层监控浮窗；不拥有任务，只调用会话运行器启停。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceRobotMonitor on _WorkspaceState {
  Widget _robotMonitorOverlay({required bool narrow}) => LayoutBuilder(
    builder: (context, bounds) {
      final area = Rect.fromLTWH(0, 0, bounds.maxWidth, bounds.maxHeight);
      final minimized = _robotMonitorMinimized;
      final minimum = Size(narrow ? 164 : 230, minimized ? 44 : 140);
      final fallback = Rect.fromLTWH(
        (area.width - (narrow ? 210 : 340)).clamp(8, area.width - 8),
        (area.height - (narrow ? 170 : 250)).clamp(8, area.height - 8),
        narrow ? 202 : 332,
        narrow ? 162 : 242,
      );
      var frame = (_robotMonitorFrame ?? fallback).intersect(area);
      if (frame.width < minimum.width || frame.height < minimum.height) {
        frame = fallback.intersect(area);
      }
      final runtime = widget.session.automation;
      final robotId = runtime.activeRobotId;
      final report = robotId == null ? null : runtime.robotReport(robotId);
      final luaLogs = widget.session.luaPluginLogLines;
      final luaPlugin = widget.session.luaPlugins.plugins
          .where((plugin) => plugin.enabled)
          .firstOrNull;
      final title =
          runtime.activeRobotTitle ??
          runtime.activeScriptTitle ??
          robotId ??
          luaPlugin?.name ??
          '机器人任务';
      final completed = report?.completed ?? runtime.scriptCompleted;
      final limit = report?.limit ?? runtime.scriptLimit;
      final status =
          report?.status ??
          (runtime.scriptNote.isNotEmpty
              ? runtime.scriptNote
              : (luaPlugin == null ? '' : 'Lua 插件运行中'));
      final command = report?.lastCommand ?? runtime.activeScriptCommand;
      final receipt = report?.lastReceipt ?? runtime.scriptReceipt;
      final logs = [...(report?.logs ?? runtime.activeScriptLogs), ...luaLogs];
      final canStopAutomation =
          runtime.running || runtime.activeScriptTitle != null;

      Rect clampFrame(Rect next) {
        final minWidth = math.min(minimum.width, area.width);
        final minHeight = math.min(minimum.height, area.height);
        final width = next.width.clamp(minWidth, area.width);
        final height = next.height.clamp(minHeight, area.height);
        final left = next.left.clamp(area.left, area.right - width);
        final top = next.top.clamp(area.top, area.bottom - height);
        return Rect.fromLTWH(left, top, width, height);
      }

      final accent = Jianghu.cinnabar(context);
      final gold = Jianghu.gold(context);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: frame,
            child: Material(
              key: const ValueKey('robot-monitor-window'),
              color: Jianghu.raised(context).withValues(alpha: .97),
              elevation: 14,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: gold.withValues(alpha: .72)),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  GestureDetector(
                    key: const ValueKey('robot-monitor-drag'),
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (event) => _updateRobotMonitor(() {
                      _robotMonitorFrame = clampFrame(
                        (_robotMonitorFrame ?? frame).shift(event.delta),
                      );
                    }),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .09),
                        border: Border(
                          bottom: BorderSide(color: Jianghu.line(context)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.smart_toy_outlined, size: 17, color: gold),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Jianghu.ink(context),
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('robot-monitor-minimize'),
                            tooltip: '最小化',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 28,
                              height: 28,
                            ),
                            onPressed: () => _updateRobotMonitor(() {
                              _robotMonitorMinimized = true;
                              _robotMonitorFrame = Rect.fromLTWH(
                                frame.left,
                                frame.top,
                                math.max(frame.width, minimum.width),
                                44,
                              );
                            }),
                            icon: const Icon(Icons.remove, size: 16),
                          ),
                          IconButton(
                            key: const ValueKey('robot-monitor-stop'),
                            tooltip: '停止任务',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 28,
                              height: 28,
                            ),
                            onPressed: canStopAutomation
                                ? () {
                                    if (runtime.running) {
                                      runtime.stopRobot('已手动停止');
                                    } else {
                                      runtime.stopScriptTask();
                                    }
                                    _updateRobotMonitor(() {});
                                  }
                                : null,
                            icon: Icon(
                              Icons.stop_circle_outlined,
                              size: 18,
                              color: canStopAutomation
                                  ? accent
                                  : Jianghu.muted(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!minimized) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            status.isEmpty ? '运行中' : status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          if (report != null ||
                              runtime.activeScriptTitle != null)
                            Text(
                              '已完成 $completed / ${limit == 0 ? '∞' : limit} 次',
                              style: TextStyle(
                                fontSize: 11,
                                color: Jianghu.muted(context),
                              ),
                            ),
                          if (command.isNotEmpty)
                            Text(
                              '最近指令：$command',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                          if (receipt.isNotEmpty)
                            Text(
                              '最近回执：$receipt',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 8),
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ListView.builder(
                              key: const ValueKey('robot-monitor-log'),
                              reverse: true,
                              padding: const EdgeInsets.fromLTRB(10, 0, 10, 7),
                              itemCount: math.min(logs.length, 12),
                              itemBuilder: (context, index) {
                                final line = logs[index];
                                return Text(
                                  line,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    height: 1.25,
                                    color: line.startsWith('[')
                                        ? Jianghu.gold(context)
                                        : Jianghu.muted(context),
                                  ),
                                );
                              },
                            ),
                          ),
                          Positioned(
                            right: 1,
                            bottom: 1,
                            child: GestureDetector(
                              key: const ValueKey('robot-monitor-resize'),
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: (event) => _updateRobotMonitor(() {
                                _robotMonitorFrame = clampFrame(
                                  Rect.fromLTWH(
                                    frame.left,
                                    frame.top,
                                    frame.width + event.delta.dx,
                                    frame.height + event.delta.dy,
                                  ),
                                );
                              }),
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: Icon(
                                  Icons.south_east,
                                  size: 13,
                                  color: gold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else
                    Expanded(
                      child: InkWell(
                        key: const ValueKey('robot-monitor-restore'),
                        onTap: () => _updateRobotMonitor(() {
                          _robotMonitorMinimized = false;
                          _robotMonitorFrame = clampFrame(
                            Rect.fromLTWH(
                              frame.left,
                              frame.top,
                              math.max(frame.width, narrow ? 202 : 332),
                              math.max(frame.height, narrow ? 162 : 242),
                            ),
                          );
                        }),
                        child: Center(
                          child: Icon(
                            Icons.smart_toy_outlined,
                            size: 18,
                            color: gold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}
