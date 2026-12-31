// [INPUT]: ClientPreferences 的 INI 配置持久化。
// [OUTPUT]: 四套界面皮肤、战斗演出选项及其加载和保存。
// [POS]: 外观与演出的唯一配置契约；界面不写 INI 字段。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'preferences.dart';

enum CombatAtmosphere { ink, thunder, blade, petals, shockwave }

enum CombatFlash { gentle, white, crimson, cyan }

class VisualPreferences {
  const VisualPreferences({
    this.skin = 'paper',
    this.combatEnabled = true,
    this.reducedMotion = false,
    this.combineHits = true,
    this.flashEnabled = true,
    this.shakeEnabled = true,
    this.atmospheres = const {...CombatAtmosphere.values},
    this.flash = CombatFlash.gentle,
  });

  final String skin;
  final bool combatEnabled;
  final bool reducedMotion;
  final bool combineHits;
  final bool flashEnabled;
  final bool shakeEnabled;
  final Set<CombatAtmosphere> atmospheres;
  final CombatFlash flash;

  VisualPreferences copyWith({
    String? skin,
    bool? combatEnabled,
    bool? reducedMotion,
    bool? combineHits,
    bool? flashEnabled,
    bool? shakeEnabled,
    Set<CombatAtmosphere>? atmospheres,
    CombatFlash? flash,
  }) => VisualPreferences(
    skin: skin ?? this.skin,
    combatEnabled: combatEnabled ?? this.combatEnabled,
    reducedMotion: reducedMotion ?? this.reducedMotion,
    combineHits: combineHits ?? this.combineHits,
    flashEnabled: flashEnabled ?? this.flashEnabled,
    shakeEnabled: shakeEnabled ?? this.shakeEnabled,
    atmospheres: atmospheres ?? this.atmospheres,
    flash: flash ?? this.flash,
  );

  static const skins = {
    'paper': ('宣纸听雪', '暖纸、松烟与朱砂'),
    'ink': ('玄墨藏锋', '深墨、旧金与青玉'),
    'jade': ('青岚入梦', '青灰、竹青与淡墨'),
    'night': ('月下寒江', '靛青、霜白与寒光'),
  };

  static const atmosphereNames = {
    CombatAtmosphere.ink: '水墨泼墨',
    CombatAtmosphere.thunder: '雷霆闪电',
    CombatAtmosphere.blade: '刀光剑影',
    CombatAtmosphere.petals: '武侠落花',
    CombatAtmosphere.shockwave: '气劲冲击',
  };

  static const flashNames = {
    CombatFlash.gentle: '柔金轻震',
    CombatFlash.white: '白光一闪',
    CombatFlash.crimson: '赤红双闪',
    CombatFlash.cyan: '青紫频闪',
  };

  static Future<VisualPreferences> load() async {
    final prefs = ClientPreferences.instance;
    final values = await Future.wait([
      prefs.loadVisualSetting('skin', 'paper'),
      prefs.loadVisualSetting('combatEnabled', 'true'),
      prefs.loadVisualSetting('reducedMotion', 'false'),
      prefs.loadVisualSetting('combineHits', 'true'),
      prefs.loadVisualSetting('flashEnabled', 'true'),
      prefs.loadVisualSetting('shakeEnabled', 'true'),
      prefs.loadVisualSetting('atmospheres', ''),
      prefs.loadVisualSetting('flash', CombatFlash.gentle.name),
    ]);
    final skin = skins.containsKey(values[0]) ? values[0] : 'paper';
    final effects = CombatAtmosphere.values
        .where((effect) => values[6].split(',').contains(effect.name))
        .toSet();
    return VisualPreferences(
      skin: skin,
      combatEnabled: values[1] == 'true',
      reducedMotion: values[2] == 'true',
      combineHits: values[3] == 'true',
      flashEnabled: values[4] == 'true',
      shakeEnabled: values[5] == 'true',
      atmospheres: values[6].isEmpty ? {...CombatAtmosphere.values} : effects,
      flash: CombatFlash.values.firstWhere(
        (item) => item.name == values[7],
        orElse: () => CombatFlash.gentle,
      ),
    );
  }

  Future<void> save() => ClientPreferences.instance.saveVisual({
    'skin': skin,
    'combatEnabled': combatEnabled.toString(),
    'reducedMotion': reducedMotion.toString(),
    'combineHits': combineHits.toString(),
    'flashEnabled': flashEnabled.toString(),
    'shakeEnabled': shakeEnabled.toString(),
    'atmospheres': atmospheres.map((effect) => effect.name).join(','),
    'flash': flash.name,
  });
}
