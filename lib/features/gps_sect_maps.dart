// [INPUT]: 用户提供的 jiumeng-sect-maps/1 文档与共享水墨样式。
// [OUTPUT]: GpsSectMaps 校验门派图示，showGpsSectMaps 提供门派切换、师尊线索和缩放平移。
// [POS]: GPS 地图包入口的只读图示浏览器。独立于实测路网和定位器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/gps_atlas.dart';
import 'jianghu_ui.dart';

typedef _Sect = ({String teacher, String guide, int? number, String text});

class GpsSectMaps {
  static const format = 'jiumeng-sect-maps/1';
  final Map<String, _Sect> _entries;

  GpsSectMaps._(this._entries);

  factory GpsSectMaps.fromDocument(GpsMapDocument document) {
    final catalog = document.data;
    final sects = catalog['sects'];
    final maps = catalog['maps'];
    if (catalog['format'] != format || maps is! Map<String, dynamic>) {
      throw const FormatException('门派地图格式不符');
    }
    if (sects is! List || sects.isEmpty || sects.length > 128) {
      throw const FormatException('门派目录需包含 1 至 128 项');
    }
    final entries = <String, _Sect>{};
    for (final sect in sects) {
      if (sect is! Map<String, dynamic>) {
        throw const FormatException('门派条目需为对象');
      }
      final name = sect['name'];
      final teacher = sect['teacher'];
      final guide = sect['guide'] ?? '';
      final number = sect['mapNumber'];
      if (name is! String || name.trim().isEmpty || entries.containsKey(name)) {
        throw const FormatException('门派名为空或重复');
      }
      if (teacher is! String || guide is! String) {
        throw FormatException('$name 的师尊和指引需为文本');
      }
      var text = '';
      if (number != null) {
        final map = maps['$number'];
        if (number is! int || map is! Map || map['text'] is! String) {
          throw FormatException('$name 的图号或原图文本无效');
        }
        text = map['text'] as String;
      }
      entries[name] = (
        teacher: teacher,
        guide: guide,
        number: number,
        text: text,
      );
    }
    return GpsSectMaps._(Map.unmodifiable(entries));
  }
}

Future<void> showGpsSectMaps(BuildContext context, GpsSectMaps catalog) =>
    showDialog<void>(context: context, builder: (_) => _SectMaps(catalog));

class _SectMaps extends StatefulWidget {
  const _SectMaps(this.catalog);
  final GpsSectMaps catalog;

  @override
  State<_SectMaps> createState() => _SectMapsState();
}

class _SectMapsState extends State<_SectMaps> {
  String? selected;

  @override
  Widget build(BuildContext context) {
    final sects = widget.catalog._entries;
    final name = selected ?? sects.keys.first;
    final sect = sects[name]!;
    final text = sect.text;
    return AlertDialog(
      key: const ValueKey('gps-sect-maps'),
      constraints: const BoxConstraints(maxWidth: 372, maxHeight: 360),
      insetPadding: const EdgeInsets.all(16),
      title: const Text('门派地图'),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      content: SizedBox(
        width: 340,
        height: 248,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButton<String>(
              key: const ValueKey('gps-sect-select'),
              value: name,
              isExpanded: true,
              menuMaxHeight: 256,
              items: [
                for (final item in sects.keys)
                  DropdownMenuItem(
                    value: item,
                    child: Text(
                      item,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => selected = value),
            ),
            Text(
              '师尊 · ${sect.teacher}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (text.isNotEmpty)
              Text(
                'help maps · 第 ${sect.number} 图',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 5),
            Expanded(
              child: DecoratedBox(
                decoration: Jianghu.wellDecoration(context),
                child: text.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            '地图待采集\n${sect.guide}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : _SectTextMap(key: ValueKey(name), text: text),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '图示可缩放、拖动；自动导航使用实走路网。',
              style: Theme.of(context).textTheme.bodySmall,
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

class _SectTextMap extends StatefulWidget {
  const _SectTextMap({super.key, required this.text});
  final String text;

  @override
  State<_SectTextMap> createState() => _SectTextMapState();
}

class _SectTextMapState extends State<_SectTextMap> {
  final camera = TransformationController();
  Size? viewport;

  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final style = TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: Jianghu.reading,
        fontSize: 12,
        height: 1.4,
        color: Jianghu.ink(context),
      );
      final measure = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final size = measure.size + const Offset(16, 16);
      measure.dispose();
      if (viewport != bounds.biggest) {
        viewport = bounds.biggest;
        final scale = math
            .min(bounds.maxWidth / size.width, bounds.maxHeight / size.height)
            .clamp(.2, 1.0);
        camera.value = Matrix4.diagonal3Values(scale, scale, 1)
          ..setTranslationRaw(
            (bounds.maxWidth - size.width * scale) / 2,
            (bounds.maxHeight - size.height * scale) / 2,
            0,
          );
      }
      return ClipRect(
        child: InteractiveViewer(
          key: const ValueKey('gps-sect-map-text'),
          transformationController: camera,
          constrained: false,
          boundaryMargin: const EdgeInsets.all(80),
          minScale: .2,
          maxScale: 3,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              widget.text,
              softWrap: false,
              textWidthBasis: TextWidthBasis.longestLine,
              style: style,
            ),
          ),
        ),
      );
    },
  );
}
