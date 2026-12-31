// [INPUT]: 路径分支中的长短方向词和进入、离开动作。
// [OUTPUT]: 方向缩写与成对反向指令。
// [POS]: 自动化路线与地图共用的方向边界。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

const scriptDirections = {
  'n': 'north',
  's': 'south',
  'e': 'east',
  'w': 'west',
  'ne': 'northeast',
  'nw': 'northwest',
  'se': 'southeast',
  'sw': 'southwest',
  'u': 'up',
  'd': 'down',
  'nu': 'northup',
  'nd': 'northdown',
  'su': 'southup',
  'sd': 'southdown',
  'eu': 'eastup',
  'ed': 'eastdown',
  'wu': 'westup',
  'wd': 'westdown',
};

const _pairs = {
  'n': 's',
  'e': 'w',
  'u': 'd',
  'ne': 'sw',
  'nw': 'se',
  'nu': 'sd',
  'nd': 'su',
  'eu': 'wd',
  'ed': 'wu',
};
final scriptOpposites = Map<String, String>.unmodifiable({
  'enter': 'out',
  'out': 'enter',
  for (final pair in _pairs.entries) ...{
    pair.key: pair.value,
    pair.value: pair.key,
    scriptDirections[pair.key]!: scriptDirections[pair.value]!,
    scriptDirections[pair.value]!: scriptDirections[pair.key]!,
  },
});
