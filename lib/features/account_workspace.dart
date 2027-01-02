// [INPUT]: 当前角色、工作台构造器、可见状态和共享行迹录。
// [OUTPUT]: AccountWorkspace 按选中状态挂载工作台并保留草稿。
// [POS]: 角色入境时开始采集行迹，首次选中时创建视图，离开时销毁。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/session.dart';
import 'chronicle_tracker.dart';

class AccountWorkspace extends StatefulWidget {
  AccountWorkspace({
    required this.session,
    required this.visible,
    required this.ledger,
    required this.builder,
  }) : super(key: ObjectKey(session));

  final GameSession session;
  final bool visible;
  final ChronicleLedger ledger;
  final Widget Function(GameSession, ChronicleTracker, Listenable) builder;

  @override
  State<AccountWorkspace> createState() => _AccountWorkspaceState();
}

class _AccountWorkspaceState extends State<AccountWorkspace> {
  late final ChronicleTracker _tracker;
  final _messages = ValueNotifier<int>(0);
  Widget? _view;

  bool _framePending = true;
  bool _messagesPending = false;

  void _onMessages() {
    if (widget.visible) {
      _messages.value++;
    } else {
      _messagesPending = true;
    }
  }

  void _onScene() {
    if (_framePending) return;
    _framePending = true;
    if (widget.visible) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _tracker = ChronicleTracker(session: widget.session, ledger: widget.ledger);
    unawaited(_tracker.load());
    widget.session.workspaceChanges.addListener(_onScene);
    widget.session.logChanges.addListener(_onMessages);
  }

  @override
  void didUpdateWidget(AccountWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.builder != oldWidget.builder) _framePending = true;
    if (widget.visible && _messagesPending) {
      _messagesPending = false;
      _messages.value++;
    }
  }

  @override
  void dispose() {
    widget.session.workspaceChanges.removeListener(_onScene);
    widget.session.logChanges.removeListener(_onMessages);
    _messages.dispose();
    _tracker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.visible && _framePending) {
      _framePending = false;
      _view = widget.builder(widget.session, _tracker, _messages);
    }
    final view = _view;
    if (view == null) return const SizedBox.shrink();
    return Visibility(
      visible: widget.visible,
      maintainState: true,
      child: RepaintBoundary(child: view),
    );
  }
}
