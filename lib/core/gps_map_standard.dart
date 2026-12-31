// [INPUT]: jiumeng-gps/1~3 JSON 地图包，包含地点、路线、人物、商品、标注和插件扩展。
// [OUTPUT]: GpsMapValidationResult，提供标准错误、兼容警告和可读审计文本。
// [POS]: GPS 导入与地图编辑共用的独立格式门禁，不承载导航或插件流程。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';

import 'gps_atlas.dart';

part 'gps_map_standard_checks.dart';
part 'gps_map_standard_entries.dart';

/// 标准校验的严重级别。
enum GpsMapDiagnosticLevel { error, warning }

/// 一个稳定、可定位的地图标准诊断。
class GpsMapDiagnostic {
  const GpsMapDiagnostic({
    required this.level,
    required this.code,
    required this.path,
    required this.message,
  });

  final GpsMapDiagnosticLevel level;
  final String code;
  final String path;
  final String message;

  @override
  String toString() => '${level.name.toUpperCase()} $code $path：$message';
}

/// 地图标准校验结果。
class GpsMapValidationResult {
  const GpsMapValidationResult(this.diagnostics);

  final List<GpsMapDiagnostic> diagnostics;

  bool get isValid =>
      !diagnostics.any((item) => item.level == GpsMapDiagnosticLevel.error);

  List<GpsMapDiagnostic> get errors => diagnostics
      .where((item) => item.level == GpsMapDiagnosticLevel.error)
      .toList(growable: false);

  List<GpsMapDiagnostic> get warnings => diagnostics
      .where((item) => item.level == GpsMapDiagnosticLevel.warning)
      .toList(growable: false);

  String format() => diagnostics.isEmpty
      ? 'OK'
      : diagnostics.map((item) => item.toString()).join('\n');
}

/// jiumeng 地图包的字段、引用和唯一键规则。
/// strict=true 用于新建、编辑和发布前检查；strict=false 用于读取历史包。
class GpsMapStandard {
  static const supportedFormats = {
    'jiumeng-map/1',
    'jiumeng-gps/2',
    'jiumeng-gps/3',
  };

  /// 校验 JSON 文本。不会执行地图导入，也不会修改传入内容。
  static GpsMapValidationResult validateSource(
    String source, {
    bool strict = true,
  }) => _validateSource(source, strict: strict);
}
