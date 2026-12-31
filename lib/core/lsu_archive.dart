// [INPUT]: 带长度声明的 326、独立 380 或 V4 二进制方案。
// [OUTPUT]: 按原顺序解码记录，并将独立包字段归入同一包作用域。
// [POS]: 自动化导入的只读解码层，不执行文件内脚本。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:enough_convert/gbk.dart';

typedef LsuRecord = ({String package, String kind, Map<String, String> fields});

const _prefix = '\x10\x00\x00\x00LordStarFormat';
const _invalid = FormatException('方案格式错误、内容不完整或版本不支持');

bool isLsuArchive(List<int> bytes) =>
    bytes.length >= _prefix.length &&
    String.fromCharCodes(bytes, 0, _prefix.length) == _prefix;

List<LsuRecord> decodeLsuArchive(List<int> bytes) {
  if (bytes.length < 38 || bytes.length > 256 * 1024 || !isLsuArchive(bytes)) {
    throw _invalid;
  }
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final header = ByteData.sublistView(data);
  final version = String.fromCharCodes(data, 18, 20);
  final revision = header.getUint32(20, Endian.little);
  final payload = switch ((version, revision)) {
    ('32', 310) || ('V4', 410) => 32,
    ('32', 380) when header.getUint32(24) == 0 => 36,
    _ => throw _invalid,
  };
  if (data.length < payload + 6) {
    throw _invalid;
  }
  final length = header.getUint32(payload - 8, Endian.little);
  if (length == 0 ||
      length > 2 * 1024 * 1024 ||
      header.getUint32(payload - 4) != 0) {
    throw _invalid;
  }
  final output = _InflatedData(length);
  try {
    zlib.decoder
        .startChunkedConversion(output)
        .addSlice(data, payload, data.length, true);
  } on Exception {
    throw _invalid;
  }
  if (header.getUint32(data.length - 4) != output.checksum) throw _invalid;
  final reader = _Reader(output.data);
  switch (revision) {
    case 410:
      reader.readV4();
      break;
    case 380:
      reader.readStandalone();
      break;
    case 310:
      reader.read326();
      break;
  }
  if (reader.offset != length || reader.records.isEmpty) throw _invalid;
  return List.unmodifiable(reader.records);
}

class _InflatedData implements Sink<List<int>> {
  _InflatedData(int length) : data = Uint8List(length);

  final Uint8List data;
  int _length = 0, _low = 1, _high = 0;
  int get checksum => (_high << 16) | _low;

  @override
  void add(List<int> chunk) {
    final end = _length + chunk.length;
    if (end > data.length) throw _invalid;
    data.setRange(_length, end, chunk);
    _length = end;
    for (final byte in chunk) {
      _low = (_low + byte) % 65521;
      _high = (_high + _low) % 65521;
    }
  }

  @override
  void close() {
    if (_length != data.length) throw _invalid;
  }
}

class _Reader {
  _Reader(this.data) : view = ByteData.sublistView(data);

  final Uint8List data;
  final ByteData view;
  final records = <LsuRecord>[];
  int offset = 0;
  String package = '';

  int _take(int count) {
    final start = offset;
    if (count < 0 || count > data.length - start) throw _invalid;
    offset += count;
    return start;
  }

  int get _next => offset < data.length ? data[offset] : -1;

  void _expect(int tag) {
    if (data[_take(1)] != tag) throw _invalid;
  }

  int _int(int tag) {
    _expect(tag);
    return view.getInt32(_take(4), Endian.little);
  }

  String _flag() {
    _expect(6);
    final value = data[_take(1)];
    if (value > 1) throw _invalid;
    return '$value';
  }

  String _text([int tag = 1, int? size]) {
    _expect(tag);
    final length = size ?? view.getUint32(_take(4), Endian.little);
    if (length > 512 * 1024) throw _invalid;
    final start = _take(length);
    final bytes = Uint8List.sublistView(data, start, offset);
    try {
      return (tag == 1 ? gbk : utf8).decode(bytes);
    } on FormatException {
      throw _invalid;
    }
  }

  void _add(String kind, Map<String, String> fields) {
    if (records.length >= 8192 || kind.isEmpty || kind.length > 64) {
      throw _invalid;
    }
    if (kind == 'Package') {
      package = fields['Name'] ?? '';
      if (package.trim().isEmpty || package.length > 128) throw _invalid;
    }
    records.add((
      package: package,
      kind: kind,
      fields: Map.unmodifiable(fields),
    ));
  }

  void readV4() {
    var kind = '';
    var fields = <String, String>{};
    void finish() {
      if (kind.isNotEmpty && fields.isNotEmpty) _add(kind, fields);
      fields = {};
    }

    while (_next != 0) {
      if (_next == 0xfb || _next == 0xfc) {
        finish();
        if (data[_take(1)] == 0xfc) kind = '';
        continue;
      }
      if (_next == 3 && kind == 'Scripts' && fields.isEmpty) {
        fields['Type'] = _int(3).toString();
        fields['Script'] = _text(9);
        continue;
      }
      _expect(0x32);
      final key = _text(0x33);
      final value = _text(0x34);
      _expect(0x35);
      if (key == 'Module' || key == 'PackModule') {
        finish();
        if (key == 'Module') {
          package = '';
        } else if (package.isEmpty) {
          throw _invalid;
        }
        kind = value;
      } else {
        if (key.isEmpty ||
            key.length > 80 ||
            fields.length >= 128 ||
            fields.containsKey(key)) {
          throw _invalid;
        }
        fields[key] = value;
      }
    }
    if (fields.isNotEmpty || kind.isNotEmpty) throw _invalid;
    _expect(0);
  }

  void readStandalone() {
    _readPackage(false);
    _expect(0);
    _expect(0);
  }

  void read326() {
    for (final tag in [
      3,
      3,
      3,
      6,
      6,
      3,
      3,
      1,
      3,
      1,
      3,
      ...List.filled(24, 8),
      2,
      2,
      2,
      6,
      6,
      3,
      1,
      3,
    ]) {
      if (tag == 1) {
        _text();
      } else {
        _expect(tag);
        _take(tag == 2 || tag == 6 ? 1 : 4);
      }
    }
    final hasCooldown = _next == 3;
    if (hasCooldown) _int(3);
    _expect(0);
    while (_next == 1) {
      _readPackage(hasCooldown);
      _expect(0);
    }
    if (package.isEmpty) throw _invalid;
    package = '';
    _expect(0);
    _text();
    _rows(
      'Timers',
      () => {
        'Name': _text(),
        'Style': _text(),
        'Enabled': _flag(),
        'Interval': _int(3).toString(),
        'Count': _int(3).toString(),
        'CMD': _text(),
      },
    );
    _rows('Alarms', () {
      final name = _text(), enabled = _flag();
      _expect(7);
      return {
        'Name': name,
        'Enabled': enabled,
        'BuiltTime': view.getFloat64(_take(8), Endian.little).toString(),
        'Condition': _text(),
        'CMD': _text(),
      };
    });
    _rows(
      'MacroKeys',
      () => {
        'Key': _int(5).toString(),
        'Flag1': _flag(),
        'Flag2': _flag(),
        'Flag3': _flag(),
        'CMD': _text(),
      },
    );
    _rows(
      'Buttons',
      () => {
        'Caption': _text(),
        'Flag': _flag(),
        for (final key in ['Left', 'Top', 'Width', 'Height'])
          key: _int(3).toString(),
        'Color': _int(8).toString(),
        'FontColor': _int(8).toString(),
        'CMD': _text(),
      },
      nextTag: 1,
    );
    _int(3);
    _int(3);
    _rows(
      'MessageWindows',
      () => {
        'Title': _text(),
        for (final key in ['Left', 'Right', 'Top', 'Width', 'Height'])
          key: _int(3).toString(),
        'RightJustify': _flag(),
        'Visible': _flag(),
        'Code': _text(),
      },
    );
    _expect(0);
  }

  void _rows(String kind, Map<String, String> Function() row, {int? nextTag}) {
    _expect(0);
    while (nextTag == null ? _next != 0 : _next == nextTag) {
      _add(kind, row());
      _expect(0);
    }
  }

  void _readPackage(bool hasCooldown) {
    final name = _text(), enabled = _flag();
    package = name;
    final index = records.length;
    _add('Package', {'Name': name, 'Enabled': enabled});
    for (final kind in ['Aliases', 'Variables']) {
      _rows(
        kind,
        () => {
          'Key': _text(),
          'Value': _text(),
          'CD': hasCooldown ? _int(3).toString() : '0',
        },
      );
    }
    _rows('Triggers', () {
      final fields = {
        'Name': _text(),
        'Style': _text(),
        'Enabled': _flag(),
        'Flag2': _flag(),
        'ColorTrigger': _flag(),
        'Flag4': _flag(),
        'AsRegEx': _flag(),
        'Trigger': _text(),
      };
      final size = _int(3);
      return {
        ...fields,
        'TriggerColor.Len': size.toString(),
        for (final channel in ['Fore', 'Back', 'UB'])
          'TriggerColor.$channel': _text(1, size),
        'CMD': _text(),
        'CoolTime': _int(4).toString(),
      };
    });
    _expect(0);
    final type = _int(3), script = _text();
    if (script.isNotEmpty) _add('Scripts', {'Type': '$type', 'Script': script});
    _expect(0);
    _expect(100);
    while (_next == 3) {
      _add('Events', {'Style': _int(3).toString(), 'CMD': _text()});
      _expect(0);
    }
    _expect(0);
    _expect(0);
    final atInit = _text();
    records[index] = (
      package: name,
      kind: 'Package',
      fields: Map.unmodifiable({
        'Name': name,
        'Enabled': enabled,
        'AtInit': atInit,
      }),
    );
  }
}
