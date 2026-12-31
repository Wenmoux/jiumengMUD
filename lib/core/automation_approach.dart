// [INPUT]: 启程路线、飞行指令及方向缩写。
// [OUTPUT]: 校验启程动作，按脚本语法保留显式等待和方向。
// [POS]: 阶段、派送、押镖共用的启程数据边界。空列表表示原地启动。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation_models.dart';

List<String> parseApproach(String source) => parseScriptRoute(source);

List<List<String>> _readApproaches(Object? raw) {
  if (raw == null) return const [];
  _check(raw is List && raw.length <= 12, '启程路线最多 12 条');
  final seen = <String>{};
  final paths = <List<String>>[];
  for (final row in raw as List) {
    _check(
      row is List &&
          row.isNotEmpty &&
          row.length <= 80 &&
          row.every((s) => s is String && s.isNotEmpty && !s.contains(';')),
      '每条路线须为 1 至 80 个独立动作',
    );
    final path = parseApproach((row as List).join(';'));
    if (seen.add(path.join(';'))) paths.add(path);
  }
  return List.unmodifiable(paths);
}

String approachLabel(List<String> path) => path
    .map(
      (s) => switch (approachWaitMs(s)) {
        final ms? => '等待 $ms 毫秒',
        null => ansiDirectionLabels[s] ?? s,
      },
    )
    .join(' → ');
