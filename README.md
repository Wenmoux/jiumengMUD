# 旧梦泥巴

旧梦泥巴是一款支持多账号的 MUD 客户端。应用从 `lib/main.dart` 启动，每个角色拥有独立的会话、地图和插件运行环境。

## 显示模式

- **旧梦泥巴工作台** 提供属性、聊天、人物、房间、背包、地图、弹窗、设置和多账号入口。
- **终端样式** 提供 LS/ZMUD 风格的 ANSI 原文、底部输入、命令历史、快捷命令、右侧状态、聊天和小地图。

两种显示模式共用会话、解析状态、地图、脚本、机器人、触发器和设置。切换显示模式不会断开连接，也不会清空已解析数据。

## 协议和编码

支持 ZJ、ANSI、Telnet、GMCP、UTF-8、GBK、Latin1 和自动编码。ZJ 的编号帧、服务器按钮、菜单、弹窗、输入和分页由协议层处理。ANSI 的属性、背包、装备、聊天、人物、房间、商店、技能和服务端命令由适配规则处理。

### ZJ 频道与属性

服务器的 `100` 帧直接进入聊天区。`012` 帧提供属性、数值和点击指令。工作台和终端共用解析结果。打开「设置 → 聊天 → 设置频道分类」可调整已收到的频道，也可以输入频道名或星号通配。个人分类按协议、地址和端口保存，支持导入和导出频道 JSON。选择「江湖见闻」会把该频道后续消息送到正文。点击角色栏的「状态显示」可调整属性顺序。

## 区服配置

打开「自定义区服 → 导入适配包」，选择 UTF-8 JSON 文件。检查主机、端口、编码和自动发送的指令，点「只保存服务器」。同一端点的账号共享适配包，个人编辑过的指令分类优先。

可从 [风云2026 配置](assets/ansi-adapters/fengyun-2026.json) 复制一份，修改以下字段。ZJ 的菜单、按钮和输入提示由服务器下发。

ANSI 优先使用端点导入包，其次匹配随包端点、档案预设，最后使用[通用 ANSI 规则](assets/ansi-adapters/generic.json)。区服包内精确命令优先于模板。模板可填整数 `priority`（−10000 至 10000，默认 0）。数值越大越先匹配，同级优先选固定文字更长的模板。仍有歧义时，客户端提示冲突的规则编号。未命中时按 `panels.unmatched` 选择正文或通用规则。人物动作按命令首词覆盖通用动作，给予操作使用当前包的背包查询。

| 字段 | 用法 |
| --- | --- |
| `connection` | 填写 `name`、`host`、`port`、`protocol`、`encoding`、`lineEnding` 和 `autoLogin`。文字包使用 `ansi`，编码可选 `auto`、`utf8`、`gbk`、`latin1`。 |
| `scope.profiles` | 通用文字服使用 `["generic"]`。随包规则优先按主机和端口匹配。可用 `scope.preferredProfile` 指定导入时的档案，值必须在列表中。 |
| `gmcpProjection` | 声明 `id`、主题和字段映射。已保存的字符串标识读取同名随包声明。[北侠示例](assets/ansi-adapters/pkuxkx.json) |
| `login`、`connectCommands` | `accountPrompt` 和 `passwordPrompt` 匹配完整提示行。确认入境后依次执行单行指令，例如 `["hp"]`。账号口令在登录页填写。 |
| `menus` 或 `commandGroups` | 二者任选其一。每组配置 `id`、`name`、`commands`。子列表设 `listOnly: true`，父按钮用 `_ansi_group 子列表ID` 打开。 |
| `menuAssets` | 引用安装包内的按钮列表。每项填 `id`、`title`、`asset`，可填 `hint`。按钮用 `_ansi_group 列表ID` 打开。自建列表直接写入 `menus` 并设置 `listOnly: true`。参见[仙侣配置](assets/ansi-adapters/xianlv.json)。 |
| `channels`、`chatChannels` | 频道标签映射到 `player`、`system`、`rumor`、`activity` 或 `log`。自定义行可用 `{"pattern":"^密语：.+$","category":"player"}`。 |
| `room` | `headingPattern` 和 `exitPattern` 的第一组分别捕获房名与出口正文。`refreshAfterMove` 控制移动后是否补发观察。 |
| `roomEntities` | 数组项指定 `kind` 为 `person` 或 `object`。`pattern` 前两组捕获名称和目标 ID，如 `^人：([^/]+)/([a-z ]+)$`。 |
| `person`、`object` | 动作数组，例如 `[{"name":"查看","commandTemplate":"look {target}"}]`。 |
| `actorQueries` | `inquiry` 使用 `{target}` 和 `{topic}` 生成询问命令，`all` 指定查询全部话题的关键词。`merchant` 使用 `{target}` 查询商人的货单。`probeTopics`、`probeVendor` 分别控制查看人物后的自动补查。省略整个对象时继承通用模板。 |
| `skillCommands` | 武学列表用 `list`，当前激发和候选查询用 `current`、`choices`。查看、激发、放弃和练习的动词分别为 `inspect`、`activate`、`abandon`、`practice`。省略整个对象时读取[通用配置](assets/ansi-adapters/generic.json)。 |
| `autoMoves` | 手动探测和启动自动招式。由 `query` 查询本人状态，`field` 对应当前值/上限字段。当比例低于 `thresholdPercent` 时按顺序发送 `recovery` 中的单条命令，连续执行上限为 `maxRounds`。参考[仙侣配置](assets/ansi-adapters/xianlv.json)。 |
| `equipmentActions` | 按装备类别声明 `equip` 和 `unequip` 模板。支持 `{id}` 与 `{slot}`，配置存在时覆盖通用装备命令。 |
| `equipmentRules` | 配置行囊分类、装备槽位、字段名、属性词条、装备标记、消耗品判断和符文命令。未声明时沿用通用 ANSI 规则，区服包可覆盖。 |
| `serverCommands` | 每项用 `pattern` 捕获按钮名和目标 ID，再用 `commandTemplate` 生成点击命令。 |
| `statusFields` | 第一项是昵称旁的属性，其后六项填左侧属性名。对应 `family: status` 查询中的字段名。 |
| `statusRules` | 配置状态字段名、身份字段、文本字段、别名和左侧主属性顺序。ANSI 状态观察器按适配包规则读取。 |
| `parsers` | `fields` 提取属性，`rows` 提取背包、装备或商店列表。`regions` 支持 `startPattern`、`endPattern` 和 `contentGroup`。字段通过 `group` 取值，`transforms` 支持 `trim`、`collapseSpaces`、`lowerAscii` 和 `positiveInt`。 |
| `rules` | `match.exact` 或 `match.template` 匹配命令。`mode` 选 `send` 直接发送、`builtin` 使用客户端解析器或 `panel` 按 `parserRef`、`presentation` 与 `actions` 生成面板。二次操作参考 [北侠物品详情](assets/ansi-adapters/pkuxkx.json)。 |
| `panels.unmatched` | 设为 `text` 时未匹配的查询显示原文。设为 `builtin` 时启用通用查询识别。终端使用行内输入和操作栏。 |
| `gpsWorldKey`、`metadata` | 世界编号须与导入地图一致。元数据对象可存放作者和适用范围。 |

人物页的兵甲分栏读取 `family: equipment` 规则中的 `refreshCommand`。该指令须列在这条规则的 `match.exact` 中。手动保存的分栏优先，恢复默认分栏后重新读取规则。

自动招式使用 `prepare` 备招，从武器门类和 `extraTypes` 选择已激发的武学，按功能表中的 `action` 取招。每轮最多 `maxMoves` 招。`intervalMs`、`pollMs`、`recheckMs`、`cooldownMs` 分别控制出招、常规巡检、恢复后复查、连续恢复到限后的等待，单位为毫秒，范围为 1000 至 60000。自定义属性查询使用 `family: status` 和 `fields` 解析器，字段捕获示例为 `^MP=([0-9]+/[0-9]+)$`。查询超时或缺少该字段时等待下轮巡检。

### ANSI 只读条目

使用 `kind: facts` 解析任务进度或其他没有物品编号的记录。`entryType` 是目录类型，`formats` 按数组顺序尝试。下面的例子匹配第一行「本日委托」和之后的「护送：已完成」等记录。

```json
{
  "kind": "facts",
  "entryType": "委托",
  "formats": [
    {"pattern": "^今日暂无委托。$", "name": "本日委托", "status": "空闲"},
    {"headingPattern": "^本日委托$", "pattern": "^([^：]+)：(已完成|进行中)$", "name": 1, "status": 2}
  ]
}
```

省略 `headingPattern` 时整段匹配，填写时逐行匹配标题后的全部非空行。`name` 和 `status` 可以填写固定文本或从 1 开始的捕获组号。`defaultStatus` 为未命中的可选状态组提供默认值。查询使用 `mode: panel` 和 `presentation.kind: list`，配合 `onFailure: text` 可在格式不符时显示原文。前台和自动化查询读取同一份目录，条目仅供查看。

### ANSI 分页预览

从本地页签发起查询时，`presentation.localOverview` 设为 `true` 可提前显示完整行中的字段。直接使用 `fields` 解析器，或在 `sections` 规则中用 `kind: fields` 的页签指定栏目。每个栏目通过 `sectionParserRefs` 引用字段解析器，也可以引用带 `fieldParserRef` 的声明命令解析器。

`factType` 指定目录中的字段分类。等待期间只显示已换行的值，重复且互相冲突的值会被撤下。翻页时单独读取当前页。完整回包通过规则校验后才生成对应的操作。示例见[仙侣的分页规则](assets/ansi-adapters/xianlv.json)。

### GMCP 主题和属性

`topics` 将 `status`、`move`、`combat`、`buff`、`message` 映射到服务器主题。`aliases` 的键为服务端原字段，值为客户端字段。目标字段已存在时优先使用目标字段。状态帧用 `id` 区分本人和对手，移动帧读取 `result`、`short` 和 `dir`。以下示例使用自定义主题和气血字段。

```json
{
  "gmcpProjection": {
    "id": "example",
    "topics": {"status": "Hero.Update", "move": "Place.Enter"},
    "aliases": {"actor": "id", "room": "short", "ways": "dir"},
    "vitals": [{"name": "气血", "current": "life", "maximum": "cap"}],
    "numbers": ["xp"],
    "labels": {"xp": "修为"}
  }
}
```

`vitals` 的第一组同时用于对手血条，可设 `limit` 表示有效上限。`numbers` 声明额外数字字段，`labels` 设置显示名。含未转义 ANSI 颜色的载荷可启用 `stripLiteralAnsi`。

### 结构化 WebSocket 查询

`projection.id` 是投影标识。已保存的字符串标识从同名随包配置读取映射。自定义投影使用对象，`topics` 将 `room`、`exits`、`entities`、`status`、`vitals`、`combat`、`chat` 对应到服务端主题。脚本仍按服务端主题接收事件。

`aliases` 按消息或子对象将原始字段映射到解析器字段。例如 `{"room":{"place":"name","paths":"exits"},"inventory":{"things":"items"},"item":{"title":"name"}}`。原始消息同时包含两个字段时优先取目标字段。子对象还支持 `destination`、`entity`、`action`、`identity`、`equipment`、`opponent` 和 `skill`。

`resources` 把数值字段和对应的 `_max` 上限显示为进度条。`attributes`、`identity`、`conditions` 将人物、身份、状态字段映射为显示名。`primary` 指定侧栏的最多六个显示名。`categories` 设置背包分类，`currency` 与 `loadUnit` 配置货币换算和负重单位。

`allowedVerbs` 限制下发按钮的动词，`inspect` 指定查看动词，`skillInfo` 和 `activate` 指定技能详情和激发命令。`promptPattern` 匹配提示行，`exitPrefix` 标记出口段。`rosterHeader`、`rosterEnd` 和 `rosterRow` 匹配名册，行规则依次捕获在线时间、门派、账号、角色名和查看目标。`loginErrors` 声明登录失败关键词。

[幻想國度配置](assets/ansi-adapters/fantatopia.json) 使用 `connection.protocol` 的 `evennia` 选项。`url` 的主机和端口须与连接预设一致。`projection` 选择帧格式，`rules` 描述命令与快照。下面的规则将两个本地别名送到同一个查询入口。

```json
{
  "id": "bag",
  "family": "inventory",
  "mode": "builtin",
  "match": {"exact": ["bag", "pack"]},
  "wireCommand": "inventory",
  "snapshotTopic": "char_inventory",
  "refreshOnOpen": true
}
```

`family` 选 `inventory`、`status` 或 `skills`。`snapshotTopic` 绑定入站帧主题。已有快照时默认直接展示，开启 `refreshOnOpen` 后补发查询。在线列表使用 `players`，人物查看使用 `person` 和 `{target}` 模板，两者接收文字回包。

### 按登录提示切换状态

`login.transitions` 的键表示上一步已经提交的输入，数组列出接下来允许响应的提示。账号和口令按连接各自动提交一次。客户端只为本次连接已提交的同一账号填写口令。断开后清除进度和尾行定时器。关闭自动登录时可手动输入。

```json
{
  "login": {
    "encodingPrompt": "Select GB or BIG5",
    "encodingCommand": "gb",
    "encoding": "gbk",
    "accountPrompt": "^您的英文名字[：:]$",
    "passwordPrompt": "^请输入此[帐账]号的密码[：:]$",
    "enteredPatterns": ["^欢迎进入游戏$"],
    "transitions": {
      "start": ["encoding", "account"],
      "encoding": ["account"],
      "account": ["password"],
      "password": ["entered"]
    }
  }
}
```

`encodingPrompt` 匹配可见字串，发出 `encodingCommand` 后切换到指定编码。其他提示匹配完整可见行，支持 `(?i)^...$` 忽略大小写。缺失的提示依次读取随包预设和通用配置。`enterPrompt` 对应 `enter`，发送空行。`takeoverPrompt` 和 `takeoverCommand` 由当前包配对声明，在口令提交后按 `takeover` 转换响应。`waitForEntry` 为真时，客户端等待入境提示、房间或本人 GMCP 确认，再启动游戏交互。

### 收齐面板回包和查询失败

`mode: panel` 的规则使用 `"completion": "prompt"` 等待普通提示符或 Telnet 记录结束。区服提供独立结束行时，用以下字段替换该规则的收包策略。

```json
{
  "completion": {"endPattern": "^清单结束$", "matchTail": false},
  "timeoutMs": 6000,
  "onFailure": "text"
}
```

`endPattern` 匹配去色、去首尾空格的完整行，结束行从解析正文剔除。结束标记缺少换行时可开启 `matchTail`。`timeoutMs` 取 500 至 120000，前台默认 5000。后台查询取规则和调用者时限中较短者。解析失败或超时后，`onFailure` 设为 `text` 时收起面板并在正文显示原因，默认 `panel` 保留只读回包。

### 背包中的容器

在 `storage` 中用 `itemIds` 绑定容器的物品编号。`command` 是点击后发送的命令，`aliases` 还可列出手动输入的同类命令。`kind` 为 `bag` 的汇总页按各分栏的 `headingPattern` 切换类别。`category` 决定物品分类，`name` 用作按钮名称。取出使用服务端编号 `{index}`，存入使用物品代号 `{target}`。对于汇总页中省略编号的分栏，设置 `loose` 为 true 按出现顺序编号。

```json
{
  "storage": [
    {"id":"pocket", "name":"随身囊", "kind":"u", "command":"ulist", "headingPattern":"^随身区$", "takeCommand":"uget {index}", "putCommand":"uput {target}"},
    {"id":"pack", "name":"百宝囊", "kind":"bag", "command":"look bag", "itemIds":["bag","medium bag"], "endPattern":"^结束$"}
  ]
}
```

### 从一个按钮打开物品详情

在 `menus[].commands` 放入 `{"name":"玩家背包","command":"i"}`。在 `rules` 中用 `match.exact` 选中 `i`，使用 `mode: panel` 和 `completion: prompt`。指定 `parserRef` 引用 `parsers` 中的行解析器。解析器将名称和编号写入 `name`、`id`。配置 `presentation.kind` 为 `inventory`，`entryAction` 为 `look`。在这条规则的 `actions` 中加入以下动作。

```json
{
  "id": "look",
  "name": "查看",
  "kind": "query",
  "placement": "entry",
  "commandTemplate": "look {target}",
  "bindings": {"target": {"from": "entry.target"}}
}
```

点击背包条目时，客户端把目标编号填入模板。人物查看走内置解析器。物品详情可挂载 `attachment: {"provider":"inspection","slot":"item"}`，使用 `raw` 解析器保留回包。按钮可通过 `when` 检查来源和目标。终端样式在原文下方展示可用操作。

## 自动化和插件

- Lua 支持命令发送、日志、变量、触发器、别名、定时器、GPS、人物、属性、背包和会话状态。
- JavaScript 支持导入、启停、命令发送、命令拦截、触发器、别名、定时器、事件、变量、日志和多账号隔离。
- 在「机枢 → 触发器与机器人」导入脚本，编辑参数、查看日志、启停插件。[插件示例](examples/plugins/) 可按需下载。

### Lua

导入单个 `.lua` 文件，或把入口模块和依赖一起放进 ZIP。每个插件拥有自己的模块和文件。把可编辑参数放在 `local CFG` 表中，每行一个字符串、数字或布尔值。参数页保存时保留行尾注释。

导入后先点「离线预检」，再打开插件开关。角色入境后会自动恢复已启用的插件。切换工作台、终端或关闭机枢时，插件保持运行。用 `io.open` 写入的配套文件随当前角色的插件库保存。退出角色会停止插件和定时器。

```lua
local CFG = {
  DELAY_MS = 800, -- 提示延迟，毫秒
}

Alias("where", "^where$", function()
  Note(Room.name .. " · " .. tostring(GPS.Current() or "未定位"))
end)

Trigger("health", "气血：%s*(%d+)", function(line, captures)
  Set("last_hp", captures[1])
  DoAfter("report", CFG.DELAY_MS, function()
    Echo("气血 " .. Get("last_hp", "未知"))
  end)
end)
```

- `Trigger(name, pattern, callback, priority)` 和 `Alias(name, pattern, callback, priority)` 使用 Lua 模式。可选整数优先级默认 0，值越大越先执行，同级按注册顺序执行。回调中可用 `Stop(name)` 取消尚未执行的规则。同名替换从下一条消息起生效。回调接收可见行、捕获表和原文。第 0 项为匹配全文，分组从 1 开始。别名默认拦截，返回 1 放行。
- `OnReceive(visible, raw)` 接收行，`OnSend(command)` 返回 0 拦截。用 `Send("look")` 发令，`Note` 或 `Echo` 写日志。
- `Get`、`Set`、`Delete` 操作变量。也可使用 `GetVariable` 和 `SetVariable`。`Timer(name, ms, callback, count)` 按次数执行，0 表示持续。用 `Stop(name)` 撤销同名触发器、别名和定时器。
- `Room.people`、`Room.items`、`Room.exits` 是当前场景列表。`Person.name`、`Attributes["气血"]`、`Inventory[1]` 和 `Session.canSend` 分别读取姓名、属性、背包首项和发令状态。缺少数据时检查空值。

### JavaScript

将下面的内容保存为 UTF-8 编码的 `.js` 文件，导入并启动后输入 `inspect tree`。脚本通过当前会话发出 `look tree`。

```js
(function () {
  my.vars.count = 0;
  sys.alias("inspect", function (args) {
    if (args[0]) sys.send("look " + args[0]);
  });
  sys.action("arrival", /抵达 (.+)/, function (match) {
    my.vars.count += 1;
    sys.note(match[1] + " · " + my.vars.count);
  });
})
```

`sys.action` 第四个参数传 `true` 可匹配含颜色码的原文。`sys.onReceive(id, fn)`、`sys.onSend(id, fn)` 和 `sys.onGmcp(id, fn)` 监听事件。`sys.delay(seconds, fn)` 执行一次，`sys.tick(seconds, fn)` 周期执行。用返回的编号调用 `sys.undelay(id)` 或 `sys.untick(id)`。停用脚本会清理计时器。

### JavaScript 多文件脚本

在「机器人」中选择「导入脚本包」，打开 UTF-8 编码的 ZIP。把 `main.js` 放在压缩包根目录。入口按顶层脚本执行，依赖文件按相对路径读取。下例包含两个文件。

`main.js`

```js
const inspect = require("./lib/inspect");
sys.alias("inspect", args => inspect(args[0]));
```

`lib/inspect.js`

```js
module.exports = function (target) {
  if (target) sys.send("look " + target);
};
```

启动后输入 `inspect tree`，当前角色会发出 `look tree`。每个脚本实例单独缓存模块。可使用 `exports.name` 或 `module.exports`。依赖使用 `./` 或 `../` 开头的包内路径，扩展名 `.js` 可省略。循环依赖、越界路径或缺失的模块会报告错误。

ZIP 最多包含 64 个 JS 文件，单文件最多 262144 个字符，压缩文件及展开后的源码总量各限 512 KiB。在源码编辑器用「脚本文件」切换模块。分享 JSON 时 `source` 保存入口，`modules` 保存相对文件名到源码的映射。

### JavaScript 导航

脚本在每次事件、命令与计时回调前更新当前账号的地图状态。`sys.gps.ready()` 检查地图加载，`worldKey()` 返回世界编号，`current()` 返回当前房间编号或 `null`。`go(target)` 接受房间编号或唯一名称，导航过程通过 `isNavigating()` 查询。`stop()` 和脚本停用只终止该脚本发起的导航。

```js
sys.alias("goto", args => {
  if (sys.gps.ready() && args.length) sys.gps.go(args.join(" "));
});
sys.alias("stopgo", () => sys.gps.stop());
```

## GPS

支持地图导入、世界编号、房间定位、移动更新、导航、地图持久化和多账号隔离。用户地图不会打包进产品资源。终端右侧小地图复用工作台的 GPS 状态。

在 GPS 面板导入地图后，用 `GPS.ready` 和 `GPS.worldKey` 核对地图。定位后 `GPS.Current()` 返回房间编号。`GPS.Go("地点编号或名称")` 开始导航，`GPS.IsNavigating()` 查询状态，`GPS.Stop()` 停止。房间标注使用 `GPS.GetRoomData(id, key)` 和 `GPS.SetRoomData(id, key, value)`。标准方向和房间出口来自会话，移动按钮可在导入地图前使用。

## 远程网页端

在「机枢 → 参数 → 网页访问」开启远程网页，复制含令牌的临时链接。服务使用随机端口，通过 WebSocket 同步当前选择的会话。Windows 安装 `cloudflared` 后可开启 Cloudflare 临时公网访问。网页短暂断线后自动重连并恢复所选会话。若上次发送未收到确认，可查看游戏日志核对结果。关闭远程网页会撤销链接并断开网页连接。

## 构建

当前仓库使用 Flutter 3.50.1 和 Dart 3.14.0。

本机静态验证使用以下命令。

    Set-Location 'E:\打包\mud\.jiumeng-publish-20261229'
    $env:Path = 'E:\flutter-sdk\bin;E:\flutter-sdk\bin\cache\dart-sdk\bin;' + $env:Path
    flutter pub get
    flutter analyze --no-pub

Windows 预览包由 GitHub Actions 构建。工作流检查可执行文件版本、打包依赖和更新清单。

Android 本机发布构建还需要 JDK 17、Android SDK、Gradle 单 worker 和原签名配置。签名文件只从本机或 GitHub Actions Secrets 注入，不进入仓库。

GitHub Actions 是当前仓库的标准发布入口。推送 `main` 会构建预览包，推送 `v*` Tag 会生成正式发布清单。工作流文件是 [.github/workflows/build.yml](.github/workflows/build.yml)。

格式检查只检查本次提交修改的 Dart 文件。

    $files = git diff HEAD~1 --name-only --diff-filter=ACMR -- lib test |
      Where-Object { $_ -match '\.dart$' }
    dart format --output=none --set-exit-if-changed $files

## 仓库边界

仓库不包含账号数据、用户地图、测试目录、分析文档、构建目录、.dart_tool、构建日志和临时脚本。编译、调试、测试和本地产物统一放在仓库内的 .local/ 目录。
