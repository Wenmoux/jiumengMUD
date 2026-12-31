// [INPUT]: 存续连接数、用户保活偏好和 Android 权限回读。
// [OUTPUT]: 串行提交前台服务连接数，销毁后排队停止，公开系统状态与失败原因。
// [POS]: Flutter 与 Android 保活通道边界；连接由 ClientSessions 持有。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../preferences/preferences.dart';

class AndroidBackground extends ChangeNotifier {
  AndroidBackground(this.connections);
  static const channel = MethodChannel('jiumeng/background');
  final ValueListenable<int> connections;
  bool enabled = false, busy = false, ready = false;
  bool? exempt, notifications;
  String error = '';
  int? _applied;
  Future<void>? _syncing;
  bool _closed = false;
  bool get supported => defaultTargetPlatform == TargetPlatform.android;
  int get count => connections.value;

  Future<void> start() async {
    if (!supported) return;
    enabled = await ClientPreferences.instance.loadAndroidKeepAlive();
    if (_closed) return;
    connections.addListener(_sync);
    ready = true;
    await refresh();
  }

  Future<void> refresh() async {
    if (!supported || !ready || _closed) return;
    try {
      final status = await channel.invokeMapMethod<String, bool>('status');
      exempt = status?['exempt'];
      notifications = status?['notifications'];
    } catch (e) {
      error = '无法读取 Android 电源与通知状态：$e';
    }
    if (_closed) return;
    _applied = null;
    await _sync();
    if (!_closed) notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    if (busy || !ready || _closed) return;
    busy = true;
    error = '';
    notifyListeners();
    try {
      await ClientPreferences.instance.saveAndroidKeepAlive(value);
      if (_closed) return;
      enabled = value;
      await _sync();
      if (value && !_closed) {
        await channel.invokeMethod<bool>('requestNotifications');
      }
      await refresh();
    } catch (e) {
      error = '设置后台保活失败：$e';
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> batterySettings() async {
    try {
      await channel.invokeMethod<void>('batterySettings');
    } catch (e) {
      error = '无法打开电池优化设置：$e';
      if (!_closed) notifyListeners();
    }
  }

  int get _target => !_closed && enabled ? count : 0;

  Future<void> _sync() => _syncing ??= _applySessions().whenComplete(() {
    _syncing = null;
    if (!_closed) notifyListeners();
  });

  Future<void> _applySessions() async {
    while (_applied != _target) {
      final target = _target;
      try {
        await channel.invokeMethod<void>('sessions', target);
      } catch (e) {
        _applied = null;
        error = 'Android 未能${target == 0 ? '停止' : '启动'}保活服务：$e';
        if (target != _target) continue;
        break;
      }
      _applied = target;
      if (error.startsWith('Android 未能')) error = '';
    }
  }

  @override
  void dispose() {
    _closed = true;
    if (ready) connections.removeListener(_sync);
    if (supported && ready) _sync().ignore();
    super.dispose();
  }
}
