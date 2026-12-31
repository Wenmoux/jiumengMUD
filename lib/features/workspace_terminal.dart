// [INPUT]: 旧梦 GameSession 的原始见闻、属性、聊天、房间出口和底部输入。
// [OUTPUT]: LS/ZMUD 风格终端工作区，不自动打开业务弹窗。
// [POS]: 旧梦工作台的另一种显示样式，共用原会话和解析状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _WorkspaceTerminal on _WorkspaceState {
  Widget _terminalLayout() => LayoutBuilder(
    builder: (context, bounds) {
      final sideWidth = (bounds.maxWidth * .27).clamp(230.0, 320.0);
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                spacing: 6,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _terminalSurface(child: _eventLog())),
                  _terminalSurface(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 5),
                    child: _commandComposer(),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: sideWidth,
              child: Column(
                spacing: 6,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _terminalStatusPanel(),
                  if (_terminalMapVisible) _terminalGpsPanel(),
                  Expanded(
                    child: _terminalSurface(child: _chatPanel(mobile: false)),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _terminalSurface({
    required Widget child,
    EdgeInsets padding = EdgeInsets.zero,
  }) => DecoratedBox(
    decoration: Jianghu.panelDecoration(
      context,
      color: Jianghu.raised(context),
      borderColor: Jianghu.line(context),
    ),
    child: Padding(padding: padding, child: child),
  );

  Widget _terminalStatusPanel() => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final session = widget.session;
      final values = session.primaryPlayerStatus;
      final room = visibleText(session.room).trim();
      final exits = session.exits
          .where((item) => compassDirection(item.key) != null)
          .map((item) => visibleText(item.label))
          .where((item) => item.isNotEmpty)
          .join('  ');
      return _terminalSurface(
        padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
        child: DefaultTextStyle(
          style: TextStyle(
            fontSize: 12,
            height: 1.35,
            color: Jianghu.ink(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                room.isEmpty ? '终端状态' : room,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Jianghu.gold(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (exits.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  '出口  $exits',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              if (values.isNotEmpty) ...[
                const SizedBox(height: 4),
                for (final value in values.take(6))
                  Text(
                    '${visibleText(value.name)}  ${visibleText(value.value)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
              if (!_terminalMapVisible) ...[
                const SizedBox(height: 5),
                TextButton.icon(
                  onPressed: () => _refresh(() => _terminalMapVisible = true),
                  icon: const Icon(Icons.map_outlined, size: 15),
                  label: const Text('显示小地图'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _terminalGpsPanel() {
    final session = widget.session;
    final gps = session.gps;
    return SizedBox(
      height: 226,
      child: _terminalSurface(
        child: GpsPanel(
          key: ObjectKey(gps),
          gps: gps,
          expanded: false,
          onToggleSize: () {},
          onTransfer: (context) => showGpsTransfer(context, gps),
          onRefresh: () {
            if (session.activeGps == gps &&
                session.canSend &&
                !session.ansiLoginPending) {
              session.send('look');
            }
          },
          onClose: () => _refresh(() => _terminalMapVisible = false),
          onDrag: (_) {},
          onExit: (command) {
            if (session.activeGps == gps &&
                session.canSend &&
                !session.ansiLoginPending &&
                gps.liveExits.contains(command) &&
                session.exits.where((exit) => exit.command == command).length ==
                    1) {
              session.send(command);
            }
          },
        ),
      ),
    );
  }
}
