// [INPUT]: 连接身份、MissionQuery 名单规则和 ClientPreferences 的 INI 分区。
// [OUTPUT]: MissionPreferences 的四组地区与三组物品，按角色读取与保存。
// [POS]: 风云使命面板的本机配置，复用 ANSI 分区散列和原子写入。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'preferences.dart';

class MissionPreset {
  const MissionPreset({required this.label, required this.names});

  final String label;
  final List<String> names;

  Map<String, Object> toJson() => {'label': label, 'names': names};
}

class MissionPreferences {
  const MissionPreferences({required this.areas, required this.items});

  final List<MissionPreset> areas;
  final List<MissionPreset> items;

  static const areaLimit = 8;
  static const itemLimit = MissionQuery.itemLimit;
  static const _areaSlots = 4;
  static const _itemSlots = 3;

  factory MissionPreferences.defaults() {
    List<MissionPreset> slots(String prefix, int count) => List.generate(
      count,
      (index) => MissionPreset(label: '$prefix${index + 1}', names: const []),
    );
    return MissionPreferences(
      areas: slots('区域', _areaSlots),
      items: slots('自选', _itemSlots),
    );
  }

  factory MissionPreferences.fromJson(Object? data) {
    if (data is! Map) throw const FormatException('使命配置格式错误');
    List<MissionPreset> slots(Object? raw, int count, int limit) {
      if (raw is! List || raw.length != count) {
        throw const FormatException('使命快捷组数量错误');
      }
      return raw.map((slot) {
        if (slot case {'label': String label, 'names': List names}) {
          if (label.trim().isNotEmpty &&
              label.runes.length <= 4 &&
              !ClientPreferences._hasControl(label) &&
              names.length <= limit &&
              names.every(MissionQuery.validName) &&
              names.toSet().length == names.length) {
            return MissionPreset(
              label: label.trim(),
              names: names.cast<String>().toList(),
            );
          }
        }
        throw const FormatException('使命组名称或名单无效');
      }).toList();
    }

    return MissionPreferences(
      areas: slots(data['areas'], _areaSlots, areaLimit),
      items: slots(data['items'], _itemSlots, itemLimit),
    );
  }

  Map<String, Object> toJson() => {
    'areas': [for (final slot in areas) slot.toJson()],
    'items': [for (final slot in items) slot.toJson()],
  };
}

extension MissionStorage on ClientPreferences {
  Future<MissionPreferences> loadMissions(String scope) async {
    if (scope.isEmpty) return MissionPreferences.defaults();
    try {
      final text = await _load('missions', '', section: ansiSection(scope));
      return text.isEmpty
          ? MissionPreferences.defaults()
          : MissionPreferences.fromJson(jsonDecode(text));
    } on FormatException {
      return MissionPreferences.defaults();
    }
  }

  Future<void> saveMissions(String scope, MissionPreferences value) async {
    if (scope.isEmpty) throw const FormatException('缺少使命配置的角色身份');
    final checked = MissionPreferences.fromJson(value.toJson());
    await _updateSection(ansiSection(scope), {
      'missions': jsonEncode(checked),
    }, reportFailure: true);
  }
}
