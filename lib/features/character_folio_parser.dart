// [INPUT]: 适配包文本回包、实时状态、装备动作与文本动作推断开关。
// [OUTPUT]: 统一解析的脉象条、先天后天六维/十维核心属性、五行灵抗分组卡片及兵甲披挂槽位。
// [POS]: 纯 Dart 解析层，不改服务端回执，无法归类的行保留到补记或原文视图中不丢失。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../core/models.dart';
import 'character_folio_models.dart';

class CharacterFolioParser {
  const CharacterFolioParser._();

  static final _boxBorder = RegExp(
    r'^\s*[┏┓┗┛┣┫┳┻╋━─═┌┐└┘├┤┬┴┼╔╗╚╝╠╣╦╩╬─━—\-=~_·•\s]+$',
  );
  static final _edgeTrim = RegExp(r'^[\s┃║│｜|丨]+|[\s┃║│｜|丨]+$');

  static final _vitalNames = <String>{
    '气血',
    '精气',
    '精神',
    '心神',
    '内力',
    '法力',
    '精力',
    '灵力',
    '体力',
    '真气',
    '神',
    '气',
    '精',
  };

  static final _vitalMetricNames = <String>{
    '食物',
    '饮水',
    '怒气',
    '愤怒',
    '潜能',
    '经验',
    '实战经验',
    '等级',
    '道行',
    '修为',
    '武学',
    '升级进度',
    '杀气',
    '体力',
  };

  static final _coreStatAliases = <String, String>{
    '臂力': '臂力',
    '膂力': '膂力',
    '力量': '力量',
    '悟性': '悟性',
    '才智': '才智',
    '根骨': '根骨',
    '体魄': '体魄',
    '体质': '体质',
    '身法': '身法',
    '速度': '速度',
    '敏捷': '敏捷',
    '福缘': '福缘',
    '运气': '运气',
    '容貌': '容貌',
    '魅力': '魅力',
    '灵性': '灵性',
    '耐力': '耐力',
    '勇气': '勇气',
    '定力': '定力',
    '筋骨': '筋骨',
    '神识': '神识',
  };

  static final _identityKeys = <String>{
    '姓名',
    '名字',
    '中文姓名',
    '中文名',
    '英文姓名',
    '英文名',
    '角色名',
    '门派',
    '师承',
    '你的师傅',
    '师傅',
    '称号',
    '称谓',
    '江湖头衔',
    '江湖称谓',
    '头衔',
    '境界',
    '修为境界',
    '种族',
    '性别',
    '人物性别',
    '年龄',
    '你的年龄',
    '生辰',
    '你的生辰',
    '人氏',
    '家族',
    '帮派',
    '阵营',
    '官职',
    '性格',
    '出生',
    '你的老婆',
    '道侣',
    '伴侣',
  };

  static final _combatKeys = <String>{
    '攻击',
    '人物攻击',
    '攻击力',
    '物理攻击',
    '物理伤害',
    '防御',
    '人物防御',
    '防御力',
    '护甲',
    '护甲值',
    '命中',
    '人物命中',
    '闪避',
    '人物闪避',
    '招架',
    '人物招架',
    '暴击',
    '暴击率',
    '暴击伤害',
    '破防',
    '破甲',
    '法术伤害',
    '法术威力',
    '伤害',
    '杀伤',
    '杀伤力',
    '攻速',
    '战力',
    '综合战力',
  };

  static final _elementKeyword = RegExp(
    r'^(?:金|木|水|火|土|冰|雷|电|风|毒|阴|阳|五行|火系|冰系|雷系|毒系|电系|土系|水系|木系|金系)(?:抗|防|攻|伤|系|灵|属性|杀伤|抗性|抵抗|吸收|精通)?',
  );

  static final _journeyKeys = <String>{
    '道行',
    '修为',
    '经验',
    '实战经验',
    '潜能',
    '武学',
    '等级',
    '江湖阅历',
    '阅历',
    '江湖威望',
    '威望',
    '魅力值',
    '道德',
    '正气',
    '门派贡献',
    '贡献',
    '宋朝军功',
    '军功',
    '你共杀生',
    '杀生',
    '杀戮',
    '你共杀了',
    '你共死亡',
    '死亡',
    '玩家杀死',
    '最后死亡',
    '钱庄存款',
    '存款',
    '游戏通宝',
    '通宝',
    '银两',
    '元宝',
    '闯荡江湖',
    '在线时长',
    '战斗祝福',
    '幸运值',
    '套装共鸣',
  };

  static final _vitalTriple = RegExp(
    r'([0-9,]+)\s*/\s*([0-9,]+)(?:\s*/\s*([0-9,]+))?(?:\s*[\[（(]\s*(\d+)%\s*[\]）)])?(?:\s*[(（]\s*([+-]\s*\d+)\s*[)）])?',
  );
  static final _statPair = RegExp(
    r'[\[【(]?\s*(\d+)\s*[\]】)]?\s*(?:[:：/／])\s*[\[【(]?\s*(\d+)\s*[\]】)]?',
  );
  static final _bracketKv = RegExp(
    r'^(?:【([^】]{1,18})】|〖([^〗]{1,18})〗|\[([^\]]{1,18})\])\s*[：:]?\s*(.*)',
  );
  static final _colonKv = RegExp(
    r'^([\u4e00-\u9fffA-Za-z][\u4e00-\u9fffA-Za-z0-9\s]{0,14}?)\s*[：:]\s*(.+)$',
  );
  static final _equipLine = RegExp(
    r'^(?:[\[【]([^\]】]{1,10})[\]】]|([头颈胸甲衣披腕手戒腰足鞋履肩饰兵主副盾扇宝相火环]{1,4}))\s*[：:]\s*(.+)$',
  );
  static final _wornPrefix = RegExp(
    r'^(?:[√□◆◇\*•\-]+\s*)?(?:已装备|已穿戴|已持握|身穿|佩戴|手持|装备于)?\s*(.+?)\s*(?:[(（]([A-Za-z][A-Za-z0-9 _-]{0,60})[)）])?$',
  );

  static String _compactName(String raw) =>
      raw.replaceAll(RegExp(r'[\s　]+'), '').trim();

  static num? _parseNumber(String? raw) {
    if (raw == null) return null;
    return num.tryParse(raw.replaceAll(',', '').trim());
  }

  /// 解析实时状态栏字段 + 可选 `hp` 原文回包。
  static FolioParsedData parseVitals({
    required List<CharacterValue> liveStatus,
    String rawText = '',
    Map<String, String> configuredFields = const {},
  }) {
    final vitalsMap = <String, FolioVital>{};
    final metricsMap = <String, FolioAttrPair>{};
    final extraPairs = <FolioAttrPair>[];
    String? name;
    String? level;
    final unmatched = <String>[];

    // 1. 先写入实时状态字段，保证打开瞬间即有活数据。
    for (final item in liveStatus) {
      final cleanName = _compactName(item.name.split(RegExp(r'[.：:]')).first);
      final cleanVal = visibleText(item.value).trim();
      if (cleanName.isEmpty || cleanVal.isEmpty) continue;
      if (const {'姓名', '名字', '角色名'}.contains(cleanName)) {
        name ??= cleanVal;
        continue;
      }
      if (_vitalNames.contains(cleanName)) {
        final pct =
            item.current != null && item.maximum != null && item.maximum! > 0
            ? ((item.current! / item.maximum!) * 100).round().clamp(0, 100)
            : null;
        vitalsMap[cleanName] = FolioVital(
          name: cleanName,
          raw: cleanVal,
          current: item.current,
          maximum: item.maximum,
          percent: pct,
          command: item.command,
        );
      } else {
        if (cleanName == '等级') level ??= cleanVal;
        metricsMap[cleanName] = FolioAttrPair(
          label: cleanName,
          value: cleanVal,
          raw: item.value,
          command: item.command,
        );
      }
    }

    // 2. 若有服务端 `hp` 原文回包，合并更详尽的伤势/上限/食物/饮水/怒气等字段。
    final configuredText = configuredFields.entries
        .map((entry) => '${entry.key}: ${entry.value}')
        .join('\n');
    final sourceText = [
      rawText,
      configuredText,
    ].where((value) => value.trim().isNotEmpty).join('\n');
    if (sourceText.trim().isNotEmpty) {
      for (final rawLine in sourceText.replaceAll(r'$br#', '\n').split('\n')) {
        final plain = visibleText(rawLine).trim();
        if (plain.isEmpty || _boxBorder.hasMatch(plain)) continue;
        final stripped = plain.replaceAll(_edgeTrim, '').trim();
        if (stripped.isEmpty) continue;
        var matchedAny = false;
        for (final pair in _extractPairsFromLine(stripped)) {
          matchedAny = true;
          final key = _compactName(pair.label);
          final val = pair.value.trim();
          if (key.isEmpty || val.isEmpty) continue;
          if (const {'中文名', '中文姓名', '姓名', '名字'}.contains(key)) {
            name = val.replaceAll(RegExp(r'^\[|\]$'), '').trim();
            continue;
          }
          if (key == '英文名' || key == '英文姓名') continue;
          if (key == '等级') level = val;
          if (_vitalNames.contains(key)) {
            vitalsMap[key] = _buildVital(key, val, vitalsMap[key]?.command);
          } else if (_vitalMetricNames.contains(key)) {
            metricsMap[key] = FolioAttrPair(label: key, value: val);
          } else {
            extraPairs.add(FolioAttrPair(label: key, value: val));
          }
        }
        if (!matchedAny && !stripped.startsWith('基本资料')) {
          unmatched.add(rawLine);
        }
      }
    }

    return FolioParsedData(
      characterName: name,
      realmLevel: level,
      vitals: vitalsMap.values.toList(),
      metrics: metricsMap.values.toList(),
      groups: [
        if (extraPairs.isNotEmpty)
          FolioAttrGroup(title: '脉象杂录', items: extraPairs),
      ],
      unmatchedLines: unmatched,
    );
  }

  /// 解析 `score` / `score1` / 自定义指令回包（自动识别身世、六维/十维雷达、攻守、五行灵抗）。
  static FolioParsedData parseAttributes({
    required String rawText,
    List<CharacterValue> liveStatus = const [],
    bool prioritizeProfile = true,
    Map<String, String> configuredFields = const {},
  }) {
    final identity = <FolioAttrPair>[];
    final combat = <FolioAttrPair>[];
    final elements = <FolioAttrPair>[];
    final journey = <FolioAttrPair>[];
    final others = <FolioAttrPair>[];
    final coreStats = <String, FolioCoreStat>{};
    final vitals = <String, FolioVital>{};
    final unmatched = <String>[];
    String? name;
    String? sect;
    String? fallbackSect;
    String? title;
    String? level;
    String suitSummary = '';
    final sectNarrative = RegExp(
      r'(?:你是|拜入|师从|属于|所属门派[：:]?)\s*[【\[]?([\u4e00-\u9fff]{2,8}(?:派|宗|门|山|宫|教|寺|观|府|洞|帮|阁|谷|庄|盟|院|殿))[】\]]?',
    );

    final configuredText = configuredFields.entries
        .map((entry) => '${entry.key}: ${entry.value}')
        .join('\n');
    final sourceText = [
      rawText,
      configuredText,
    ].where((value) => value.trim().isNotEmpty).join('\n');
    for (final rawLine in sourceText.replaceAll(r'$br#', '\n').split('\n')) {
      final plain = visibleText(rawLine).trim();
      if (plain.isEmpty || _boxBorder.hasMatch(plain)) continue;
      final stripped = plain.replaceAll(_edgeTrim, '').trim();
      if (stripped.isEmpty) continue;
      if (stripped.contains('套装加成') || stripped.contains('套装共鸣')) {
        suitSummary = stripped;
      }
      final pairs = _extractPairsFromLine(stripped);
      if (pairs.isEmpty) {
        final narrativeMatch = sectNarrative.firstMatch(stripped);
        if (narrativeMatch != null) {
          sect ??= narrativeMatch.group(1)?.trim();
        }
        if (!RegExp(r'^【?(?:个人档案|综合属性|人物属性|基本资料|属性总览)】?$').hasMatch(stripped)) {
          unmatched.add(rawLine);
        }
        continue;
      }
      for (final pair in pairs) {
        final key = _compactName(pair.label);
        final val = pair.value.trim();
        if (key.isEmpty || val.isEmpty) continue;

        // 姓名/门派/称号提取
        if (const {'姓名', '名字', '中文姓名', '中文名', '角色名'}.contains(key)) {
          name ??= val.replaceAll(RegExp(r'^\[|\]$'), '').trim();
          identity.add(FolioAttrPair(label: '姓名', value: name));
          continue;
        }
        if (const {
          '门派',
          '所属门派',
          '你的门派',
          '门派师承',
          '师承',
          '宗门',
          '所属宗门',
          '派别',
          '道统',
        }.contains(key)) {
          final cleaned = val
              .replaceAll(RegExp(r'^[\[\(【（]|[\]\)】）]$'), '')
              .trim();
          if (cleaned.isNotEmpty && cleaned != '-' && cleaned != '—') {
            sect ??= cleaned;
          }
        } else if (const {'帮派', '所属帮派', '家族'}.contains(key)) {
          final cleaned = val
              .replaceAll(RegExp(r'^[\[\(【（]|[\]\)】）]$'), '')
              .trim();
          if (cleaned.isNotEmpty &&
              cleaned != '-' &&
              cleaned != '—' &&
              cleaned != '无') {
            fallbackSect ??= cleaned;
          }
        }
        if (const {'称号', '江湖头衔', '头衔'}.contains(key)) title ??= val;
        if (key == '等级') level ??= val;

        // 核心维数（六维/四维/十维雷达图）
        final canonicalStat = _coreStatAliases[key];
        if (canonicalStat != null) {
          final parsedStat = _parseCoreStat(canonicalStat, val);
          if (parsedStat != null) {
            coreStats[canonicalStat] = parsedStat;
            continue;
          }
        }

        // 脉象条
        if (_vitalNames.contains(key) && _vitalTriple.hasMatch(val)) {
          vitals[key] = _buildVital(key, val, null);
          continue;
        }

        // 分组归类
        if (_elementKeyword.hasMatch(key) ||
            key.contains('抗性') ||
            key.contains('杀伤力')) {
          elements.add(FolioAttrPair(label: key, value: val));
        } else if (_combatKeys.contains(key) ||
            key.contains('攻击') ||
            key.contains('防御') ||
            key.contains('暴击') ||
            key.contains('伤害') ||
            key.contains('破防') ||
            key.contains('命中') ||
            key.contains('闪避') ||
            key.contains('招架')) {
          combat.add(FolioAttrPair(label: key, value: val));
        } else if (_identityKeys.contains(key)) {
          final cleanLabel = key.replaceFirst(RegExp(r'^你的'), '');
          identity.add(FolioAttrPair(label: cleanLabel, value: val));
        } else if (_journeyKeys.contains(key)) {
          final cleanLabel = key.replaceFirst(RegExp(r'^你共'), '');
          journey.add(FolioAttrPair(label: cleanLabel, value: val));
        } else {
          others.add(FolioAttrPair(label: key, value: val));
        }
      }
    }

    // 若文本中未带名字或门派，回退到实时状态栏匹配。
    for (final item in liveStatus) {
      final key = _compactName(item.name.split(RegExp(r'[.：:]')).first);
      final cleaned = visibleText(item.value).trim();
      if (cleaned.isEmpty || cleaned == '-' || cleaned == '—') continue;
      if (name == null && const {'姓名', '名字', '角色名'}.contains(key)) {
        name = cleaned;
      }
      if (sect == null && const {'门派', '所属门派', '师承', '宗门'}.contains(key)) {
        sect = cleaned;
      } else if (fallbackSect == null &&
          const {'帮派', '家族'}.contains(key) &&
          cleaned != '无') {
        fallbackSect = cleaned;
      }
    }
    sect ??= fallbackSect;

    final groups = <FolioAttrGroup>[
      if (prioritizeProfile && identity.isNotEmpty)
        FolioAttrGroup(title: '身世名录', items: _dedupePairs(identity)),
      if (combat.isNotEmpty)
        FolioAttrGroup(title: '攻守造诣', items: _dedupePairs(combat)),
      if (elements.isNotEmpty)
        FolioAttrGroup(
          title: '五行灵抗',
          items: _dedupePairs(elements),
          isElements: true,
        ),
      if (!prioritizeProfile && identity.isNotEmpty)
        FolioAttrGroup(title: '身世名录', items: _dedupePairs(identity)),
      if (journey.isNotEmpty)
        FolioAttrGroup(title: '江湖历练', items: _dedupePairs(journey)),
      if (others.isNotEmpty)
        FolioAttrGroup(title: '奇缘与杂录', items: _dedupePairs(others)),
    ];

    return FolioParsedData(
      characterName: name,
      sect: sect,
      title: title,
      realmLevel: level,
      vitals: vitals.values.toList(),
      coreStats: coreStats.values.toList(),
      groups: groups,
      suitSummary: suitSummary,
      unmatchedLines: unmatched,
    );
  }

  /// 解析装备（支持仙侣 AMP InventoryItem、北侠 i2、ZJ 装备动作、通用 equip/arm 原文）。
  static FolioParsedData parseEquipment({
    bool inferActions = true,
    List<InventoryItem> inventory = const [],
    List<GameAction> actions = const [],
    String rawText = '',
  }) {
    final items = <FolioEquipItem>[];
    final suitCounter = <String, int>{};
    final unmatched = <String>[];

    // 1. 优先从结构化 InventoryItem 读取（仙侣 AMP jsoninv + 北侠 i2）
    for (final entry in inventory) {
      final isEquipped =
          entry.category.startsWith('已装备') ||
          entry.category.contains('穿戴') ||
          entry.category.contains('持握') ||
          entry.description.contains('装备状态：已');
      if (!isEquipped) continue;

      final props = <FolioAttrPair>[];
      var slotLabel = '';
      var suitName = '';
      var suitCount = '';
      var gradeTag = '';
      int? forgeStars;
      final descLines = <String>[];

      for (final line in entry.description.split('\n')) {
        final plain = visibleText(line).trim();
        if (plain.isEmpty) continue;
        final m = _colonKv.firstMatch(plain);
        if (m == null) {
          descLines.add(plain);
          continue;
        }
        final k = _compactName(m[1]!);
        final v = m[2]!.trim();
        if (k == '装备位置' || k == '装备部位') {
          slotLabel = v;
        } else if (k == '装备状态') {
          continue;
        } else if (k == '锻造星级') {
          forgeStars = int.tryParse(v.replaceAll(RegExp(r'[^0-9]'), ''));
        } else if (k == '套装') {
          suitName = v;
        } else if (k == '套装件数') {
          suitCount = v;
        } else if (k == '品阶' || k == '异火品阶') {
          gradeTag = v;
        } else {
          props.add(FolioAttrPair(label: k, value: v));
        }
      }

      if (slotLabel.isEmpty) {
        slotLabel = _inferSlotFromCategory(entry.category, entry.name);
      }
      final cat = _equipCategory(slotLabel, entry.category);
      final isSpirit = cat == FolioEquipCategory.spirit;
      final rarity = _inferRarity(
        name: entry.name,
        gradeTag: gradeTag,
        desc: entry.description,
        forgeStars: forgeStars,
      );
      if (suitName.isNotEmpty) {
        suitCounter[suitName] = (suitCounter[suitName] ?? 0) + 1;
      }

      items.add(
        FolioEquipItem(
          slotKey: '${cat.name}_${items.length}',
          slotLabel: slotLabel,
          name: visibleText(entry.name).trim(),
          id: entry.id,
          category: cat,
          rarity: rarity,
          gradeTag: gradeTag.isNotEmpty ? gradeTag : rarity.label,
          forgeStars: forgeStars,
          suitName: suitName,
          suitCount: suitCount,
          properties: props,
          description: descLines.join('\n'),
          actions: entry.actions,
          isSpirit: isSpirit,
        ),
      );
    }

    // 2. ZJ 协议装备动作列表（形如 `[头部]: 朱雀冠`）
    if (items.isEmpty && actions.isNotEmpty) {
      for (final action in actions) {
        final plain = visibleText(action.label).trim();
        final m = _equipLine.firstMatch(plain);
        if (m != null) {
          final slot = (m[1] ?? m[2] ?? '装备').trim();
          final eqName = m[3]!.trim();
          if (eqName.isEmpty || eqName == '空' || eqName == '无') continue;
          final cat = _equipCategory(slot, '');
          items.add(
            FolioEquipItem(
              slotKey: '${cat.name}_${items.length}',
              slotLabel: slot,
              name: eqName,
              category: cat,
              rarity: _inferRarity(name: eqName, gradeTag: '', desc: ''),
              actions: [if (action.command.isNotEmpty) action],
              isSpirit: cat == FolioEquipCategory.spirit,
            ),
          );
        }
      }
    }

    // 3. 通用文本回包兜底（一代宗师 `arm`、风云 `equip`、通用 `wear`/`i`）
    if (items.isEmpty && rawText.trim().isNotEmpty) {
      var inWornSection = false;
      for (final rawLine in rawText.replaceAll(r'$br#', '\n').split('\n')) {
        final plain = visibleText(rawLine).trim();
        if (plain.isEmpty || _boxBorder.hasMatch(plain)) continue;
        final stripped = plain.replaceAll(_edgeTrim, '').trim();
        if (stripped.isEmpty) continue;
        if (RegExp(r'^你(?:身上穿着|双手握着|右手拿着|左手拿着|当前装备)').hasMatch(stripped)) {
          inWornSection = true;
          final afterColon = stripped
              .split(RegExp(r'[：:]'))
              .skip(1)
              .join('：')
              .trim();
          if (afterColon.isNotEmpty && !afterColon.contains('什么也没')) {
            final pm = _wornPrefix.firstMatch(afterColon);
            final eqName = (pm?[1] ?? afterColon).trim();
            final eqId = (pm?[2] ?? '').trim();
            if (eqName.isNotEmpty) {
              items.add(
                FolioEquipItem(
                  slotKey: 'weapon_${items.length}',
                  slotLabel: '主手',
                  name: eqName,
                  id: eqId,
                  category: FolioEquipCategory.weapon,
                  rarity: _inferRarity(
                    name: eqName,
                    gradeTag: '',
                    desc: rawLine,
                  ),
                  actions: !inferActions || eqId.isEmpty
                      ? const []
                      : [
                          GameAction(
                            key: 'look',
                            label: '查看',
                            command: 'look $eqId',
                          ),
                          GameAction(
                            key: 'unwield',
                            label: '卸下',
                            command: 'unwield $eqId',
                          ),
                        ],
                ),
              );
            }
          }
          continue;
        }
        final m = _equipLine.firstMatch(stripped);
        if (m != null) {
          final slot = (m[1] ?? m[2] ?? '披挂').trim();
          final rest = m[3]!.trim();
          if (rest.isEmpty ||
              const {'无', '空', '未装备', '——', '---'}.contains(rest)) {
            continue;
          }
          final pm = _wornPrefix.firstMatch(rest);
          final eqName = (pm?[1] ?? rest).trim();
          final eqId = (pm?[2] ?? '').trim();
          final cat = _equipCategory(slot, '');
          items.add(
            FolioEquipItem(
              slotKey: '${cat.name}_${items.length}',
              slotLabel: slot,
              name: eqName,
              id: eqId,
              category: cat,
              rarity: _inferRarity(name: eqName, gradeTag: '', desc: rawLine),
              isSpirit: cat == FolioEquipCategory.spirit,
              actions: !inferActions || eqId.isEmpty
                  ? const []
                  : [
                      GameAction(
                        key: 'look',
                        label: '查看',
                        command: 'look $eqId',
                      ),
                      GameAction(
                        key: 'remove',
                        label: '卸下',
                        command: cat == FolioEquipCategory.weapon
                            ? 'unwield $eqId'
                            : 'remove $eqId',
                      ),
                    ],
            ),
          );
          continue;
        }
        if (inWornSection && RegExp(r'[(（][A-Za-z]').hasMatch(stripped)) {
          final pm = _wornPrefix.firstMatch(stripped);
          final eqName = (pm?[1] ?? stripped).trim();
          final eqId = (pm?[2] ?? '').trim();
          final slot = _inferSlotFromCategory('', eqName);
          final cat = _equipCategory(slot, '');
          items.add(
            FolioEquipItem(
              slotKey: '${cat.name}_${items.length}',
              slotLabel: slot,
              name: eqName,
              id: eqId,
              category: cat,
              rarity: _inferRarity(name: eqName, gradeTag: '', desc: rawLine),
              isSpirit: cat == FolioEquipCategory.spirit,
              actions: !inferActions || eqId.isEmpty
                  ? const []
                  : [
                      GameAction(
                        key: 'look',
                        label: '查看',
                        command: 'look $eqId',
                      ),
                      GameAction(
                        key: 'remove',
                        label: '卸下',
                        command: cat == FolioEquipCategory.weapon
                            ? 'unwield $eqId'
                            : 'remove $eqId',
                      ),
                    ],
            ),
          );
          continue;
        }
        unmatched.add(rawLine);
      }
    }

    final suitSummary = suitCounter.entries
        .map((e) => '${e.key} ×${e.value}')
        .join(' · ');

    return FolioParsedData(
      equipment: items,
      suitSummary: suitSummary,
      unmatchedLines: unmatched,
    );
  }

  static List<FolioAttrPair> _extractPairsFromLine(String line) {
    final result = <FolioAttrPair>[];
    // 去掉行首如 `基本资料-->` 等装饰引导前缀，并收紧括号/冒号内外的多余空白，防止把键值拆断。
    final normalized = line
        .replaceFirst(RegExp(r'^[\u4e00-\u9fffA-Za-z0-9\s]{1,10}-->\s*'), '')
        .replaceAllMapped(RegExp(r'([\[【〖(（])\s+'), (m) => '${m[1]}')
        .replaceAllMapped(RegExp(r'\s+([\]】〗)）])'), (m) => '${m[1]}')
        .replaceAllMapped(RegExp(r'([】〗：:])\s+'), (m) => '${m[1]} ');
    // 先按表格竖线与 T 型交点拆栏；每个栏内再处理多个【键】值或宽空格分隔的字段。
    final columns = normalized
        .split(RegExp(r'\s*[┃║│｜|丨┣┫├┤╠╣]\s*'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && !_boxBorder.hasMatch(s));

    for (final column in columns) {
      // 处理一栏里包含多个【键】值 / 〖键〗值 的紧凑布局（如一代宗师 hp）
      final brackets = RegExp(r'(?:【([^】]{1,16})】|〖([^〗]{1,16})〗)\s*[：:]?\s*')
          .allMatches(column)
          .toList();
      if (brackets.length >= 2) {
        for (var i = 0; i < brackets.length; i++) {
          final m = brackets[i];
          final key = (m[1] ?? m[2] ?? '').trim();
          final end = i + 1 < brackets.length
              ? brackets[i + 1].start
              : column.length;
          final val = column
              .substring(m.end, end)
              .replaceAll(RegExp(r'\s{2,}'), ' ')
              .trim();
          if (key.isNotEmpty && val.isNotEmpty) {
            result.add(FolioAttrPair(label: key, value: val));
          }
        }
        continue;
      }

      // 若没有多组方括号，则再按宽空格拆分同栏多键值对（如 `你的年龄: 十四岁   人物性别: 男性`）
      final chunks = column
          .split(RegExp(r'\s{3,}'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty);
      for (final chunk in chunks) {
        final bm = _bracketKv.firstMatch(chunk);
        if (bm != null) {
          final key = (bm[1] ?? bm[2] ?? bm[3] ?? '').trim();
          final val = (bm[4] ?? '').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
          if (key.isNotEmpty && val.isNotEmpty) {
            result.add(FolioAttrPair(label: key, value: val));
            continue;
          }
        }

        final cm = _colonKv.firstMatch(chunk);
        if (cm != null) {
          final key = cm[1]!.trim();
          final val = cm[2]!.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
          if (key.isNotEmpty && val.isNotEmpty && !key.contains('-->')) {
            result.add(FolioAttrPair(label: key, value: val));
            continue;
          }
        }

        // 形如 `气血 4989/4989` 或 `潜能 223470030`
        final spaceKv = RegExp(
          r'^([\u4e00-\u9fff]{2,6})\s+([+-]?\d[\d,/.%()\[\]+-]*|[一二三四五六七八九十百千万亿两零〇年天时辰]+)$',
        ).firstMatch(chunk);
        if (spaceKv != null) {
          result.add(FolioAttrPair(label: spaceKv[1]!, value: spaceKv[2]!));
        }
      }
    }
    return result;
  }

  static FolioVital _buildVital(String name, String value, String? command) {
    final m = _vitalTriple.firstMatch(value);
    if (m == null) {
      return FolioVital(name: name, raw: value, command: command);
    }
    final first = _parseNumber(m[1]);
    final second = _parseNumber(m[2]);
    final third = _parseNumber(m[3]);
    final pct = int.tryParse(m[4] ?? '');
    final bonus = m[5]?.replaceAll(' ', '');
    final cur = first;
    final eff = third != null ? second : null;
    final max = third ?? second;
    final computedPct =
        pct ??
        (cur != null && max != null && max > 0
            ? ((cur / max) * 100).round().clamp(0, 100)
            : null);
    return FolioVital(
      name: name,
      raw: value,
      current: cur,
      effective: eff,
      maximum: max,
      bonus: bonus,
      percent: computedPct,
      command: command,
    );
  }

  static FolioCoreStat? _parseCoreStat(String name, String value) {
    final pair = _statPair.firstMatch(value);
    if (pair != null) {
      final a = num.tryParse(pair[1]!);
      final b = num.tryParse(pair[2]!);
      if (a != null && b != null) {
        return FolioCoreStat(
          name: name,
          innate: a <= b ? a : b,
          effective: a <= b ? b : a,
          raw: value,
        );
      }
    }
    final single = RegExp(r'\d+').firstMatch(value);
    if (single != null) {
      final v = num.tryParse(single[0]!);
      if (v != null) {
        return FolioCoreStat(name: name, innate: v, effective: v, raw: value);
      }
    }
    return null;
  }

  static List<FolioAttrPair> _dedupePairs(List<FolioAttrPair> source) {
    final map = <String, FolioAttrPair>{};
    for (final item in source) {
      map[item.label] = item;
    }
    return map.values.toList();
  }

  static String _inferSlotFromCategory(String category, String name) {
    if (category.contains('法相') || name.contains('法相')) return '法相';
    if (category.contains('异火') || name.contains('异火')) return '异火';
    if (category.contains('魂环') || name.contains('魂环')) return '魂环';
    if (category.contains('法宝') || name.contains('宝塔') || name.contains('铃')) {
      return '法宝';
    }
    if (category.contains('武器') ||
        category.contains('持握') ||
        RegExp(r'剑|刀|枪|棍|鞭|杖|斧|锤|匕|弓|扇|杵').hasMatch(name)) {
      return '主手';
    }
    if (RegExp(r'冠|帽|盔|巾|簪').hasMatch(name)) return '头部';
    if (RegExp(r'链|坠|佩|符|珠').hasMatch(name)) return '项链';
    if (RegExp(r'披|氅|袍').hasMatch(name)) return '披风';
    if (RegExp(r'腕|钏|镯').hasMatch(name)) return '护腕';
    if (RegExp(r'戒|指环').hasMatch(name)) return '戒指';
    if (RegExp(r'带|束').hasMatch(name)) return '腰部';
    if (RegExp(r'靴|鞋|履').hasMatch(name)) return '足部';
    if (RegExp(r'铠|甲|衣|衫|装').hasMatch(name)) return '护甲';
    return '披挂';
  }

  static FolioEquipCategory _equipCategory(String slot, String category) {
    if (RegExp(r'法相|异火|魂环|法宝|灵宝|印|鼎|塔|星标|勋章').hasMatch('$slot$category')) {
      return FolioEquipCategory.spirit;
    }
    if (RegExp(r'主手|副手|兵器|武器|扇|盾|持握').hasMatch('$slot$category')) {
      return FolioEquipCategory.weapon;
    }
    if (RegExp(r'项链|颈|戒|指环|手镯|坠饰|玉佩|饰').hasMatch('$slot$category')) {
      return FolioEquipCategory.accessory;
    }
    return FolioEquipCategory.armor;
  }

  static FolioEquipRarity _inferRarity({
    required String name,
    required String gradeTag,
    required String desc,
    int? forgeStars,
  }) {
    final all = '$name $gradeTag $desc';
    if (all.contains('暗金') ||
        all.contains('神圣装备：是') ||
        (forgeStars ?? 0) >= 10) {
      return FolioEquipRarity.darkGold;
    }
    if (RegExp(r'仙品|绝世|天阶|朱雀|青龙|白虎|玄武|圣火|神兵').hasMatch(all) ||
        (forgeStars ?? 0) >= 7) {
      return FolioEquipRarity.legendary;
    }
    if (RegExp(r'地阶|千年|玄品|紫|上品').hasMatch(all) || (forgeStars ?? 0) >= 4) {
      return FolioEquipRarity.epic;
    }
    if (RegExp(r'玄铁|宝|蓝|中品').hasMatch(all) || (forgeStars ?? 0) >= 2) {
      return FolioEquipRarity.rare;
    }
    if (RegExp(r'精良|青|绿|良').hasMatch(all)) {
      return FolioEquipRarity.fine;
    }
    return FolioEquipRarity.common;
  }
}
