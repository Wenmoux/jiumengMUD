// [INPUT]: 399r 原生 AMP jsoninv_chunk 流，允许帧头和 JSON 跨网络包。
// [OUTPUT]: 主副武器门类、共享装备行囊及剥离 AMP 帧后的原文。
// [POS]: ANSI 流式分帧；每次最多保存 1 Mi 个 JSON 码元及帧头。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import '../ansi_adapter_rules.dart';
import 'ansi_equipment.dart';

class AnsiAmpInventory {
  static const _head = '\x1b]102;AMP:jsoninv_chunk';
  static const _limit = 1024 * 1024;
  static const _frameLimit = _limit + 32; // 分块序号、总数与空白。
  static final _type = RegExp(r'^[a-z][a-z0-9_-]{0,49}$');
  String _prefix = '';
  bool _stalePrefix = false;
  bool _insideFrame = false;
  bool get inFrame => _insideFrame || _prefix.isNotEmpty;
  StringBuffer? _frame;
  final _chunks = <int, String>{};
  int _total = 0, _size = 0;
  bool waiting = false;
  List<String> weaponTypes = const [];
  AnsiEquipmentActions? equipmentActions;
  AnsiEquipmentRules? equipmentRules;
  AnsiEquipment? snapshot;

  void begin() {
    _frame = null;
    _stalePrefix = _prefix.isNotEmpty;
    _resetSnapshot();
    waiting = true;
  }

  String add(String text) {
    if (text.isEmpty ||
        !_insideFrame && _prefix.isEmpty && !text.contains('\x1b'))
      return text;
    final input = _prefix.isEmpty ? text : _prefix + text;
    final stalePrefix = _stalePrefix;
    _prefix = '';
    _stalePrefix = false;
    final output = StringBuffer();
    var at = 0;
    while (at < input.length) {
      if (_insideFrame) {
        final end = input.indexOf('\x07', at);
        final stop = end < 0 ? input.length : end;
        final frame = _frame;
        if (frame != null) {
          if (frame.length + stop - at > _frameLimit) {
            _resetSnapshot();
            _frame = null;
          } else {
            frame.write(input.substring(at, stop));
          }
        }
        if (end < 0) break;
        if (waiting && _frame != null) _readFrame(_frame.toString());
        _frame = null;
        _insideFrame = false;
        at = end + 1;
        continue;
      }
      final start = input.indexOf(_head, at);
      if (start < 0) {
        final esc = input.lastIndexOf('\x1b');
        final partial =
            esc >= at &&
            input.length - esc < _head.length &&
            _head.startsWith(input.substring(esc));
        output.write(input.substring(at, partial ? esc : input.length));
        if (partial) {
          _prefix = input.substring(esc);
          _stalePrefix = stalePrefix && esc == 0;
        }
        break;
      }
      output.write(input.substring(at, start));
      _insideFrame = true;
      _frame = waiting && !(stalePrefix && start == 0) ? StringBuffer() : null;
      at = start + _head.length;
    }
    return output.toString();
  }

  void _readFrame(String frame) {
    final match = RegExp(
      r'^\s*(\d+)/(\d+) (.*)$',
      dotAll: true,
    ).firstMatch(frame);
    if (match == null) return;
    final seq = int.tryParse(match[1]!);
    final total = int.tryParse(match[2]!);
    if (seq == null ||
        total == null ||
        total < 1 ||
        total > 256 ||
        seq < 1 ||
        seq > total) {
      return;
    }
    if (_total != total || (seq == 1 && _chunks.containsKey(1))) {
      _chunks.clear();
      _size = 0;
    }
    _total = total;
    final part = match[3]!;
    _size += part.length - (_chunks[seq]?.length ?? 0);
    _chunks[seq] = part;
    if (_size > _limit) {
      _resetSnapshot();
      return;
    }
    if (_chunks.length != total) return;
    try {
      final data = jsonDecode(
        [for (var i = 1; i <= total; i++) _chunks[i]!].join(),
      );
      if (data is! Map || data['equipped'] is! Map) {
        _resetSnapshot();
        return;
      }
      final equipment = data['equipped'] as Map;
      final types = <String>{};
      for (final slot in ['weapon', 'secondary_weapon']) {
        final item = equipment[slot];
        if (item is! Map || item['weapon_type'] is! String) continue;
        final type = (item['weapon_type'] as String).toLowerCase();
        if (_type.hasMatch(type)) types.add(type);
      }
      weaponTypes = List.unmodifiable(types);
      snapshot = AnsiEquipment.read(
        data,
        equipmentActions: equipmentActions,
        equipmentRules: equipmentRules,
      );
      _chunks.clear();
      waiting = false;
      return;
    } on FormatException {
      _resetSnapshot();
      return;
    }
  }

  void clear() {
    _prefix = '';
    _stalePrefix = false;
    _insideFrame = false;
    _frame = null;
    _resetSnapshot();
  }

  void _resetSnapshot() {
    _chunks.clear();
    _total = _size = 0;
    weaponTypes = const [];
    snapshot = null;
    waiting = false;
  }
}
