import 'ui/mud_ui_models.dart';

List<MudRobotPlan> decodeMudRobotPlans(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) _decodePlan(Map<String, dynamic>.from(item)),
  ];
}

Map<String, Object?> encodeMudRobotPlans(List<MudRobotPlan> plans) => {
  'plans': [for (final plan in plans) _encodePlan(plan)],
};

MudRobotPlan _decodePlan(Map<String, dynamic> json) => MudRobotPlan(
  id: '${json['id'] ?? ''}',
  name: '${json['name'] ?? '机器人方案'}',
  description: '${json['description'] ?? ''}',
  stages: [
    for (final item
        in json['stages'] is List ? json['stages'] as List : const [])
      if (item is Map)
        MudRobotStage(
          name: '${item['name'] ?? '执行步骤'}',
          command: '${item['command'] ?? ''}',
          waitPattern: '${item['waitPattern'] ?? ''}',
          delayMs: _int(item['delayMs'], 600),
        ),
  ],
  maxRuns: _int(json['maxRuns'], 0),
);

Map<String, Object?> _encodePlan(MudRobotPlan plan) => {
  'id': plan.id,
  'name': plan.name,
  'description': plan.description,
  'stages': [
    for (final stage in plan.stages)
      {
        'name': stage.name,
        'command': stage.command,
        'waitPattern': stage.waitPattern,
        'delayMs': stage.delayMs,
      },
  ],
  'maxRuns': plan.maxRuns,
};

int _int(Object? value, int fallback) {
  if (value is num) return value.round();
  return int.tryParse('$value') ?? fallback;
}
