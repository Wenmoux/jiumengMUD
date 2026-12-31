// [INPUT]: set 命令的 ANSI 完成行、尾行提示符和用户编辑文字。
// [OUTPUT]: 当前请求的变量快照；粘住消息的提示符也结束采集。
// [POS]: 仅在主动读取后采集服务器列表；频道与未知文字不生成变量。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import 'ansi_rendition.dart';

class AnsiEnvironment {
  Map<String, String> values = const {};
  final _pending = <String, String>{};
  bool waiting = false;
  bool collecting = false;
  String? error;
  int revision = 0;
  static final _heading = RegExp(r'^你目前设定的环境(?:变数|变量)有[：:]$');
  static final _field = RegExp(r'^([A-Za-z][A-Za-z0-9_/-]{0,49})\s+(.+)$');

  void request() {
    _pending.clear();
    waiting = true;
    collecting = false;
    error = null;
  }

  void line(String raw) {
    if (!waiting) return;
    final plain = AnsiRendition.text(raw).trim();
    if (collecting && plain.startsWith('>')) {
      finish();
      return;
    }
    final text = plain.replaceFirst(RegExp(r'^>\s*'), '');
    if (_heading.hasMatch(text)) {
      _pending.clear();
      collecting = true;
      return;
    }
    if (RegExp(r'^(?:你目前)?没有设定任何环境(?:变数|变量)[。.]?$').hasMatch(text)) {
      _pending.clear();
      collecting = true;
      return;
    }
    if (!collecting) return;
    if (text == '>') {
      finish();
      return;
    }
    final match = _field.firstMatch(text);
    if (match == null || _pending.length >= 200) return;
    final source = match.group(2)!;
    String? value;
    if (source.startsWith('"')) {
      try {
        final decoded = jsonDecode(source);
        if (decoded is String) value = decoded;
      } on FormatException {
        return;
      }
    } else if (RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(source)) {
      value = source;
    }
    if (value != null &&
        value.length <= 512 &&
        !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
      _pending[match.group(1)!] = value;
    }
  }

  void tail(String raw) {
    if (waiting &&
        collecting &&
        AnsiRendition.text(raw).trimLeft().startsWith('>')) {
      finish();
    }
  }

  void finish() {
    if (!waiting || !collecting) return;
    values = Map.unmodifiable(_pending);
    waiting = collecting = false;
    revision++;
  }

  void fail(String message) {
    waiting = collecting = false;
    error = message;
  }

  void clear() {
    values = const {};
    _pending.clear();
    waiting = collecting = false;
    error = null;
    revision++;
  }
}

bool validAnsiEnvironmentKey(String key) =>
    RegExp(r'^[A-Za-z][A-Za-z0-9_/-]{0,49}$').hasMatch(key);
bool validAnsiEnvironmentValue(String value) =>
    value.length <= 512 && !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value);
