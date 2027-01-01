// [INPUT]: 工作台窗口边界、当前任务快照与会话 Lua 日志。
// [OUTPUT]: 拖动、缩放、最小化、恢复、停止任务及最近 12 行日志。
// [POS]: 工作台控制浮窗位置与可见性，浮窗独立刷新进度和日志。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

typedef _RobotMonitorLayout = ({
  GameSession session,
  Rect? frame,
  bool narrow,
  bool minimized,
  String title,
  bool canStop,
});

// 工作台每次收到会话或任务通知都会判断浮窗可见性。复用窗口以保留内部选择器。
class _RobotMonitor extends StatefulWidget {
  const _RobotMonitor(this.layout, this.buildWindow);
  final _RobotMonitorLayout layout;
  final Widget Function(_RobotMonitorLayout) buildWindow;

  @override
  State<_RobotMonitor> createState() => _RobotMonitorState();
}

class _RobotMonitorState extends State<_RobotMonitor> {
  Widget? _window;

  @override
  void didUpdateWidget(_RobotMonitor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.layout != widget.layout) _window = null;
  }

  @override
  Widget build(BuildContext context) =>
      _window ??= widget.buildWindow(widget.layout);
}

extension _WorkspaceRobotMonitor on _WorkspaceState {
  Widget _robotMonitorOverlay({required bool narrow}) {
    final session = widget.session;
    final runtime = session.automation;
    final title =
        runtime.activeRobotTitle ??
        runtime.activeScriptTitle ??
        runtime.activeRobotId ??
        (session.hasEnabledLuaPlugin
            ? session.luaPlugins.pluginInfos
                  .firstWhere((plugin) => plugin.enabled)
                  .name
            : '机器人任务');
    return _RobotMonitor((
      session: session,
      frame: _robotMonitorFrame,
      narrow: narrow,
      minimized: _robotMonitorMinimized,
      title: title,
      canStop: runtime.running || runtime.activeScriptTitle != null,
    ), _robotMonitorWindow);
  }

  Widget _robotMonitorWindow(_RobotMonitorLayout layout) => LayoutBuilder(
    builder: (context, bounds) {
      final area = Rect.fromLTWH(0, 0, bounds.maxWidth, bounds.maxHeight);
      final narrow = layout.narrow;
      final minimized = layout.minimized;
      final minimum = Size(narrow ? 164 : 230, minimized ? 44 : 140);
      final fallback = Rect.fromLTWH(
        (area.width - (narrow ? 210 : 340)).clamp(8, area.width - 8),
        (area.height - (narrow ? 170 : 250)).clamp(8, area.height - 8),
        narrow ? 202 : 332,
        narrow ? 162 : 242,
      );
      var frame = (layout.frame ?? fallback).intersect(area);
      if (frame.width < minimum.width || frame.height < minimum.height) {
        frame = fallback.intersect(area);
      }
      final session = layout.session;
      final runtime = session.automation;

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
                              layout.title,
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
                            onPressed: layout.canStop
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
                              color: layout.canStop
                                  ? accent
                                  : Jianghu.muted(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!minimized) ...[
                    _monitorProgress(context, layout),
                    const Divider(height: 8),
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(child: _monitorLogs(session)),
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

  Widget _monitorProgress(BuildContext context, _RobotMonitorLayout layout) {
    final session = layout.session;
    final runtime = session.automation;
    final accent = Jianghu.cinnabar(context);
    final muted = Jianghu.muted(context);
    return _watchAutomation(
      layout.canStop ? runtime : session.logChanges,
      () {
        // 脚本结束后运行器保留最后回执，插件浮窗只展示当前插件状态。
        if (!layout.canStop) {
          return (
            status: session.hasEnabledLuaPlugin ? 'Lua 插件运行中' : 'Lua 插件日志',
            showCount: false,
            completed: 0,
            limit: 0,
            command: '',
            receipt: '',
          );
        }
        final robotId = runtime.activeRobotId;
        final report = robotId == null ? null : runtime.robotReport(robotId);
        return (
          status: report?.status ?? runtime.scriptNote,
          showCount: true,
          completed: report?.completed ?? runtime.scriptCompleted,
          limit: report?.limit ?? runtime.scriptLimit,
          command: report?.lastCommand ?? runtime.activeScriptCommand,
          receipt: report?.lastReceipt ?? runtime.scriptReceipt,
        );
      },
      (state) {
        final (:status, :showCount, :completed, :limit, :command, :receipt) =
            state;
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 7, 10, 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status.isEmpty ? '运行中' : status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: accent, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              if (showCount)
                Text(
                  '已完成 $completed / ${limit == 0 ? '∞' : limit} 次',
                  style: TextStyle(fontSize: 11, color: muted),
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
        );
      },
    );
  }

  Widget _monitorLogs(GameSession session) {
    const capacity = 12;
    final runtime = session.automation;
    return _watchAutomation<List<String>>(
      runtime,
      () {
        final robotId = runtime.activeRobotId;
        if (robotId != null) return runtime.robotReport(robotId).logs;
        return runtime.activeScriptTitle == null
            ? const []
            : runtime.activeScriptLogs;
      },
      (task) {
        final remaining = capacity - task.length;
        if (remaining <= 0) return _monitorLogView(task.sublist(0, capacity));
        return _watchAutomation<List<String>>(
          session.logChanges,
          () => session.hasLuaLog
              ? session.luaPluginLogLines.reversed
                    .take(remaining)
                    .toList(growable: false)
              : const [],
          (lua) => _monitorLogView([...task, ...lua]),
          equals: listEquals,
        );
      },
      equals: listEquals,
    );
  }

  Widget _monitorLogView(List<String> logs) => ListView.builder(
    key: const ValueKey('robot-monitor-log'),
    reverse: true,
    padding: const EdgeInsets.fromLTRB(10, 0, 10, 7),
    itemCount: logs.length,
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
  );
}
