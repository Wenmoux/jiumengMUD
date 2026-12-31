// [INPUT]: 用户选择的 JSON 或 gzip 地图文件、剪贴板与当前会话地图。
// [OUTPUT]: showGpsTransfer 预检地图、导出紧凑 GPS 包及只读展示门派图示。
// [POS]: GPS 面板的文件入口，复用 Android JSON 导出通道。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/gps_atlas.dart';
import '../core/gps_controller.dart';
import 'gps_sect_maps.dart';
import 'jianghu_ui.dart';

const _types = [
  XTypeGroup(
    label: '旧梦地图包',
    extensions: ['json', 'gz'],
    mimeTypes: ['application/json', 'text/plain', 'application/octet-stream'],
  ),
];

Future<void> showGpsTransfer(BuildContext context, GpsController gps) =>
    showDialog<void>(context: context, builder: (_) => _Transfer(gps));

Future<({GpsAtlas? atlas, GpsSectMaps? sects})> decodeGpsMapPackage(
  String source,
) => Isolate.run(() => _decodeSource(source));

Future<({GpsAtlas? atlas, GpsSectMaps? sects})> decodeGpsMapPackageBytes(
  List<int> bytes,
) => Isolate.run(() {
  final sourceBytes = _isGzip(bytes) ? _inflateMap(bytes) : bytes;
  if (sourceBytes.length > GpsAtlas.maxBytes) {
    throw const FormatException('解压后的地图包超出 8 MiB。');
  }
  return _decodeSource(utf8.decode(sourceBytes));
});

Future<List<int>> encodeGpsMapPackageGzip(GpsAtlas atlas) =>
    Isolate.run(() => gzip.encode(utf8.encode(encodeGpsMapPackage(atlas))));

Future<String> encodeGpsMapPackageJson(GpsAtlas atlas) =>
    Isolate.run(() => encodeGpsMapPackage(atlas));

String encodeGpsMapPackage(GpsAtlas atlas) {
  final source = jsonDecode(atlas.encode()) as Map<String, dynamic>;
  return _encodeCompactGpsMap(source);
}

Object? _compactField(Object? value) {
  if (value == null) return null;
  if (value is String && value.isEmpty) return null;
  if (value is List && value.isEmpty) return null;
  if (value is Map && value.isEmpty) return null;
  return value;
}

List<dynamic> _compactRow(List<dynamic> values) {
  final row = [...values];
  while (row.isNotEmpty && row.last == null) {
    row.removeLast();
  }
  return row;
}

List<dynamic> _compactEntry(Object? value) {
  if (value is! Map) return const [];
  final source = Map<String, dynamic>.from(value);
  final shop = source.remove('shop');
  final goods = shop is Map && shop['items'] is List
      ? [for (final item in shop['items'] as List) _compactEntry(item)]
      : const <dynamic>[];
  final extra = <String, dynamic>{
    for (final entry in source.entries.where(
      (entry) => !{'name', 'id', 'detail'}.contains(entry.key),
    ))
      entry.key: entry.value,
  };
  return _compactRow([
    source['name'],
    _compactField(source['id']),
    _compactField(source['detail']),
    _compactField(extra),
    _compactField(goods),
  ]);
}

String _encodeCompactGpsMap(Map<String, dynamic> source) {
  final rawRooms = (source['rooms'] as List).cast<Map<String, dynamic>>();
  final roomIndexes = <String, int>{};
  for (final (index, room) in rawRooms.indexed) {
    final id = room['id'];
    if (id is! String || id.isEmpty || roomIndexes.containsKey(id)) {
      throw const FormatException('地图地点编号重复或为空');
    }
    roomIndexes[id] = index;
  }
  final positions = <String, List<int>>{};
  for (final placement in (source['placements'] as List? ?? const [])) {
    if (placement is! Map || placement['roomId'] is! String) continue;
    positions[placement['roomId'] as String] = [
      placement['x'] as int? ?? 0,
      placement['y'] as int? ?? 0,
      placement['floor'] as int? ?? 0,
    ];
  }
  int roomIndex(Object? id, String field) {
    final index = roomIndexes[id];
    if (index == null) throw FormatException('$field 引用了不存在的地点');
    return index;
  }

  List<dynamic> compactList(Object? value, {bool entries = false}) {
    if (value is! List || value.isEmpty) return const [];
    return entries
        ? [for (final item in value) _compactEntry(item)]
        : [...value];
  }

  final rooms = <List<dynamic>>[];
  for (final room in rawRooms) {
    final position = positions[room['id']] ?? const [0, 0, 0];
    final rides = room['rides'] is List
        ? [for (final id in room['rides'] as List) roomIndex(id, '乘车路线')]
        : const <int>[];
    final row = <dynamic>[
      room['id'],
      room['name'],
      _compactField(room['area']),
      position[0],
      position[1],
      position[2],
      _compactField(room['status']),
      room['status'] == 'map-only'
          ? null
          : _compactField(room['descriptionFingerprint']),
      _compactField(compactList(room['exits'])),
      _compactField(rides),
      _compactField(compactList(room['npc'], entries: true)),
      _compactField(compactList(room['items'], entries: true)),
      room['status'] == 'map-only' ? null : _compactField(room['note']),
      _compactField(room['sect']),
      _compactField(room['hazard']),
      _compactField(room['interactions']),
      _compactField(room['taskMarkers']),
      _compactField(room['dynamicExits']),
      _compactField(room['extensions']),
      room['legacyMap'] is Map && (room['legacyMap'] as Map)['roomIndex'] is int
          ? {'roomIndex': (room['legacyMap'] as Map)['roomIndex']}
          : null,
    ];
    rooms.add(_compactRow(row));
  }

  final edges = <List<dynamic>>[];
  for (final edge in (source['edges'] as List).cast<Map<String, dynamic>>()) {
    edges.add(
      _compactRow([
        edge['id'],
        roomIndex(edge['from'], '路线起点'),
        roomIndex(edge['to'], '路线终点'),
        edge['command'],
        _compactField(edge['status']),
        _compactField(edge['condition']),
        edge['status'] == 'map-only' ? null : _compactField(edge['note']),
        edge['cost'] == 1 ? null : edge['cost'],
      ]),
    );
  }

  final tasks = <List<dynamic>>[];
  for (final value in (source['tasks'] as List? ?? const [])) {
    if (value is! Map) continue;
    final task = Map<String, dynamic>.from(value);
    final candidates = task['gpsCandidates'] is List
        ? [
            for (final candidate in task['gpsCandidates'] as List)
              if (candidate is Map)
                _compactRow([
                  roomIndexes[candidate['id']] ?? candidate['id'],
                  _compactField(candidate['name']),
                  _compactField(candidate['area']),
                  _compactField(candidate['status']),
                ]),
          ]
        : const <dynamic>[];
    tasks.add(
      _compactRow([
        task['id'],
        task['name'],
        task['index'],
        _compactField(task['status']),
        _compactField(task['executionClass']),
        task['combatRequired'],
        _compactField(candidates),
        _compactField(task['targetNpcs']),
        _compactField(task['commands']),
      ]),
    );
  }
  final output = <String, dynamic>{
    'format': 'jiumeng-gps/3',
    'world': source['world'],
    'rooms': rooms,
    'edges': edges,
    if (source['sectGuide'] is Map && (source['sectGuide'] as Map).isNotEmpty)
      'sectGuide': source['sectGuide'],
    if (tasks.isNotEmpty) 'tasks': tasks,
  };
  return jsonEncode(output);
}

({GpsAtlas? atlas, GpsSectMaps? sects}) _decodeSource(String source) {
  final document = GpsMapDocument.decode(source);
  if (document.data['format'] == GpsSectMaps.format) {
    return (atlas: null, sects: GpsSectMaps.fromDocument(document));
  }
  return (atlas: document.toAtlas(), sects: null);
}

bool _isGzip(List<int> bytes) =>
    bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;

List<int> _inflateMap(List<int> bytes) {
  final sink = _LimitedMapSink(GpsAtlas.maxBytes);
  gzip.decoder.startChunkedConversion(sink)
    ..add(bytes)
    ..close();
  return sink.takeBytes();
}

class _LimitedMapSink implements Sink<List<int>> {
  _LimitedMapSink(this.limit);

  final int limit;
  final BytesBuilder _builder = BytesBuilder(copy: false);
  int _length = 0;

  @override
  void add(List<int> data) {
    _length += data.length;
    if (_length > limit) {
      throw const FormatException('解压后的地图包超出 8 MiB。');
    }
    _builder.add(data);
  }

  @override
  void close() {}

  List<int> takeBytes() => _builder.takeBytes();
}

class _Transfer extends StatefulWidget {
  const _Transfer(this.gps);
  final GpsController gps;

  @override
  State<_Transfer> createState() => _TransferState();
}

class _TransferState extends State<_Transfer> {
  bool busy = false;
  bool bindWorld = false;
  String message = '';
  GpsAtlas? preview;
  GpsAtlas? compared;
  int roomConflicts = 0;
  int edgeConflicts = 0;

  Future<void> _act(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      message = '';
      busy = true;
    });
    try {
      await action();
    } on FormatException catch (error) {
      message = error.message;
    } on PlatformException catch (error) {
      message = error.message ?? '系统文件操作失败。';
    } catch (_) {
      message = '未能读取或保存地图包，请检查文件与系统权限。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<List<int>?> _file() async {
    final file = await openFile(acceptedTypeGroups: _types);
    if (file == null) return null;
    if (await file.length() > GpsAtlas.maxBytes) {
      throw const FormatException('地图包超出 8 MiB。');
    }
    return file.readAsBytes();
  }

  Future<List<int>> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || text.trim().isEmpty) {
      throw const FormatException('剪贴板没有地图文本。');
    }
    return utf8.encode(text);
  }

  Future<void> _read(Future<List<int>?> Function() read) async {
    preview = null;
    bindWorld = false;
    final source = await read();
    if (source == null || !mounted) return;
    final package = await decodeGpsMapPackageBytes(source);
    if (!mounted) return;
    if (package.sects case final sects?) {
      unawaited(showGpsSectMaps(context, sects));
      return;
    }
    _compare(package.atlas!);
  }

  void _compare(GpsAtlas incoming) {
    final current = widget.gps.atlas;
    roomConflicts = incoming.rooms.keys.where(current.rooms.containsKey).length;
    edgeConflicts = incoming.edges.keys.where(current.edges.containsKey).length;
    compared = current;
    preview = incoming;
    bindWorld = false;
  }

  Future<bool> _confirm(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          constraints: const BoxConstraints(maxWidth: 360, maxHeight: 322),
          title: Text(title),
          content: Text(detail),
          scrollable: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _install(bool replace) async {
    final atlas = preview!;
    final current = compared!;
    if (widget.gps.atlas != current) {
      _compare(atlas);
      throw const FormatException('本地地图已更新，请核对新的预检结果。');
    }
    final confirmed = await _confirm(
      replace ? '确认替换整图？' : '确认合并地图？',
      replace
          ? '将覆盖本地 ${current.rooms.length} 个地点、${current.edges.length} 条连线及标注。替换后保留地图包的 ${atlas.rooms.length} 个地点。'
          : '将新增 ${atlas.rooms.length - roomConflicts} 个地点和 ${atlas.edges.length - edgeConflicts} 条连线。同一地点保留本地备注、坐标和已有价格，补充缺失的人物、商品与交通说明。',
      replace ? '确认替换' : '确认合并',
    );
    if (!confirmed || !mounted) return;
    if (widget.gps.atlas != current) {
      _compare(atlas);
      throw const FormatException('确认期间本地地图已更新，请核对新的预检结果。');
    }
    widget.gps.install(atlas, replace: replace, bindWorld: bindWorld);
    Navigator.pop(context);
  }

  Future<void> _export(bool copy, {bool compressed = false}) async {
    final current = widget.gps.atlas;
    final notes = current.rooms.values
        .where((room) => room.note.isNotEmpty)
        .length;
    final confirmed = await _confirm(
      copy ? '复制当前地图？' : '导出当前地图？',
      '地图包含 ${current.rooms.length} 个地点、${current.edges.length} 条连线、$notes 处标注及人物和物品记录。',
      copy ? '确认复制' : '确认导出',
    );
    if (!confirmed || !mounted) return;
    final name = compressed ? 'jiumeng-map.json.gz' : 'jiumeng-map.json';
    final text = compressed ? null : await encodeGpsMapPackageJson(current);
    final bytes = compressed
        ? await encodeGpsMapPackageGzip(current)
        : utf8.encode(text!);
    if (!mounted) return;
    if (copy) {
      await Clipboard.setData(ClipboardData(text: text!));
      message = '已复制当前地图。';
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      final saved = await const MethodChannel('jiumeng/automation')
          .invokeMethod<bool>('exportMapPackage', {
            'name': name,
            'bytes': Uint8List.fromList(bytes),
          });
      if (saved != true) return;
    } else {
      final destination = await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: _types,
      );
      if (destination == null) return;
      await XFile.fromData(
        Uint8List.fromList(bytes),
        name: name,
        mimeType: compressed ? 'application/gzip' : 'application/json',
      ).saveTo(destination.path);
    }
    message = compressed ? '压缩地图包已导出。' : '地图包已导出。';
  }

  Widget _button(
    String label,
    Future<void> Function() action, {
    bool enabled = true,
  }) => OutlinedButton(
    onPressed: busy || !enabled ? null : () => _act(action),
    child: Text(label),
  );

  @override
  Widget build(BuildContext context) {
    final atlas = preview;
    final local = widget.gps.atlas;
    final cross = atlas != null && atlas.worldKey != compared?.worldKey;
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 372, maxHeight: 360),
      title: const Text('地图包'),
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      content: SizedBox(
        width: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Text(
              '本服 · ${local.worldKey}\n${local.rooms.length} 个地点 · ${local.edges.length} 条连线',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _button('选择 JSON 文件', () => _read(_file)),
                _button('粘贴地图包', () => _read(_paste)),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (message.isNotEmpty)
              Text(message, style: TextStyle(color: Jianghu.cinnabar(context))),
            if (atlas != null)
              Container(
                width: double.infinity,
                decoration: Jianghu.wellDecoration(context),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text('预检 · ${atlas.version}\n来源 · ${atlas.worldKey}'),
                    Text(
                      '地点 ${atlas.rooms.length} 个，新增 ${atlas.rooms.length - roomConflicts} 个，编号冲突 $roomConflicts 个\n'
                      '连线 ${atlas.edges.length} 条，新增 ${atlas.edges.length - edgeConflicts} 条，编号冲突 $edgeConflicts 条',
                    ),
                    if (cross)
                      Material(
                        color: Colors.transparent,
                        child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('地图包来自其他区服，确认绑定到本服'),
                          value: bindWorld,
                          onChanged: busy
                              ? null
                              : (value) =>
                                    setState(() => bindWorld = value ?? false),
                        ),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        _button(
                          '合并保留本地',
                          () => _install(false),
                          enabled: !cross || bindWorld,
                        ),
                        _button(
                          '替换整图',
                          () => _install(true),
                          enabled: !cross || bindWorld,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            const Divider(),
            const Text('导出包含当前地图中的个人标注。'),
            Wrap(
              spacing: 8,
              children: [
                _button('导出文件', () => _export(false)),
                _button('导出压缩包', () => _export(false, compressed: true)),
                _button('复制当前图', () => _export(true)),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
