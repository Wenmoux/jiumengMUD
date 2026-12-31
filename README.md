# 旧梦 V2 通用 MUD 客户端

`jiumengv2` 是旧梦客户端的新框架目录。它把连接、编码、协议解析、状态快照、自动化和界面拆开，区服差异放进 JSON 配置。旧版客户端不在本仓库中。

## 运行

```powershell
flutter pub get
flutter run
```

## 框架边界

- `lib/v2/protocol.dart` 定义区服配置、协议、编码、面板和自动化模型。
- `lib/v2/decoder.dart` 支持 UTF-8、GBK、Latin-1 和自动编码。
- `lib/v2/terminal.dart` 处理 ANSI 控制序列、分片输入和行尾。
- `lib/v2/parser.dart` 用正则把 ANSI 文本转成统一事件。
- `lib/v2/regex.dart` 统一编译区服正则，兼容 `(?m)`、`(?i)` 和 `(?s)` 前缀。
- `lib/v2/events.dart` 保存属性、背包、聊天、房间、弹窗和终端快照。
- `lib/v2/profile_validator.dart` 校验区服 JSON 的连接、正则、ZJ、面板、聊天、方向、自动化和插件字段。
- `lib/v2/wire.dart` 过滤 Telnet/IAC，解析 GMCP、ZJ 数字帧和 JSON 帧，再映射为统一事件。
- `lib/v2/session.dart` 负责单个连接。每个会话拥有独立快照、自动化队列和插件运行时。
- `lib/v2/ui/mud_v2_workspace.dart` 提供统一工作台、传统终端和快捷命令界面。
- `lib/v2/remote_platform_io.dart` 提供本机随机端口网页入口和 Cloudflare Tunnel 尝试。

## 外观

同一套数据可以切换以下外观。

- `jiumeng` 旧梦宣纸，保留现有客户端的宣纸、棕红、青绿色和紧凑面板语言。
- `jiumengDark` 旧梦黑金，保留现有客户端的暗色、金色强调和深色终端语言。
- `classic` 经典终端，适合 LS、ZMUD 和纯 ANSI 工作习惯。
- `clean` 简洁终端，使用系统 Material 配色。
- `compact` 紧凑终端，缩小行距和字号，适合高频输出。

外观只改变显示层。协议、解析规则、快照和命令发送链路保持统一。

### 工作区结构

工作区保留 LS、ZMUD 和旧梦客户端都熟悉的操作路径。

- 顶部是旧梦品牌、当前区服、连接状态和工作区操作。
- 中央是原文终端。终端保持等宽文字、可选择复制和高频输出习惯。
- 终端下方是区服配置提供的快捷命令。命令按 `group` 分组，按钮只负责发送命令。
- 宽屏工作台是左、中、右三栏。左侧显示人物状态、房间摘要和快捷命令，中间是原文终端，右侧是属性、背包、聊天和房间面板。
- 中等宽度保留中央终端和右侧面板。窄屏把右侧面板放到终端下方，纯终端模式隐藏两侧面板。
- 最底部是命令输入框。输入命令后按 Enter 或发送按钮执行。

`jiumeng` 和 `jiumengDark` 使用旧梦宣纸、棕红印章、青绿色辅助色、黑金层次和细边框面板。`classic` 只改变颜色与密度，保留同一套终端、快捷命令、右侧面板和底部输入结构。

属性与背包由统一快照渲染。ANSI 文本、ZJ JSON 和 GMCP 结构化数据只要映射到相同字段，就会使用相同的卡片尺寸和布局。

### 协议诊断

功能中心中的「协议诊断」页面用于编写和校准区服 JSON。页面按帧显示以下信息。

- 原始输入字节的十六进制预览
- 解码文本与 ANSI 清理文本预览
- 命中的文本规则和未命中的规则
- 生成的统一事件类型
- 写入快照的字段
- 生成该帧后的快照版本

诊断记录只在当前查看的会话中收集，最多保留 200 帧。切换账号后，后台会话不保存原文诊断，避免多账号运行时增加内存和刷新压力。

## 区服 JSON

最小 TCP 配置如下。

```json
{
  "id": "my-mud",
  "name": "我的区服",
  "protocol": "ansi",
  "transport": "tcp",
  "encoding": "gbk",
  "lineEnding": "crlf",
  "terminalTheme": "jiumeng",
  "endpoint": { "host": "127.0.0.1", "port": 4000, "tls": false },
  "commands": [
    {
      "id": "status",
      "label": "属性",
      "command": "score",
      "group": "查询",
      "action": "open_attributes"
    }
  ],
  "parsers": [],
  "panels": {}
}
```

### 顶层字段

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | string | 区服唯一编号。也用于会话编号前缀。 |
| `name` | string | 界面显示名称。 |
| `protocol` | string | `auto`、`ansi`、`zj`、`gmcp`、`evennia`、`telnet`。 |
| `transport` | string | `tcp`、`websocket`、`simulator`。 |
| `encoding` | string | `utf8`、`gbk`、`latin1`、`auto`。 |
| `lineEnding` | string | `lf`、`crlf`、`cr`。 |
| `terminalTheme` | string | `jiumeng`、`jiumengDark`、`classic`、`clean`、`compact`。 |
| `endpoint` | object | `host`、`port`、`tls`、WebSocket 的 `path` 和 `headers`。桌面端与 Android 会把 `headers` 写入握手请求，浏览器直连区服时不能使用自定义请求头。 |
| `connectCommands` | array | 连接成功后按顺序发送的命令。 |
| `commands` | array | 底部快捷命令。旧字段 `bottomCommands` 仍可读取。 |
| `commandGroups` | array 或 object | ANSI 底部命令分组。分组数量、名称、顺序和是否显示都由配置决定，框架不限制为固定九组。 |
| `defaultCommandGroup` | string | 未填写 `group` 的命令使用的分组名称。每个 ANSI 区服可以自行定义。 |
| `parsers` | array | 服务端文本到统一事件的规则。旧字段 `parserRules` 仍可读取。 |
| `panels` | object 或 array | 属性、背包、聊天、房间等面板定义。 |
| `automations` | array | 触发器、别名和定时器。旧字段 `triggers` 仍可读取。 |
| `plugins` | array | Lua 或 JavaScript 插件定义。旧字段 `scripts` 仍可读取。 |
| `layout` | object | `leftPanelWidth`、`rightPanelWidth`、`showLeftPanel`、`showRightPanel`、`showAttributes`、`showInventory`、`showChat`、`showRoom`、`showQuickCommands`。 |
| `workbench` | object | 旧梦工作台的状态字段、顶部入口、聊天频道、地图方向和界面文案。 |
| `zjMappings` | object | ZJ 数字编号到统一事件的映射。每个区服可以自行定义编号、解析器、字段和弹窗动作。 |

`endpoint` 也可以写在顶层，使用 `ip` 作为 `host` 的兼容字段。

### ANSI 全自定义命令分组

ANSI 区服可以只使用 `commands`，也可以使用 `commandGroups` 声明空分组、分组顺序和分组内命令。两种写法可以同时存在，命令使用自身的 `group` 字段归属分组。`commandGroups` 中的 `commands` 会自动补上所属分组。

```json
{
  "commandGroups": [
    {
      "id": "combat-tools",
      "label": "战斗工具",
      "order": 10,
      "collapsed": false,
      "commands": [
        { "id": "kill", "label": "攻击", "command": "kill $txt#" },
        { "id": "flee", "label": "逃跑", "command": "escape" }
      ]
    },
    {
      "id": "empty-example",
      "label": "自定义空分组",
      "order": 20,
      "visible": true
    }
  ],
  "commands": [
    { "id": "score", "label": "属性", "command": "score", "group": "角色信息", "action": "open_attributes" }
  ]
}
```

`label` 只是界面文案。用户可以在客户端的“管理”入口新增、重命名、删除、编辑、导入和导出分组。`$txt#` 会打开统一输入弹窗。`popup`、`task`、`interactive` 和 `localOnly` 继续使用同一条命令模型。

底部命令栏的“偏好”入口会把当前区服预设命令的发送文本保存到本地 `commandOverrides`。键名优先使用 `{profileId}:{commandId}`，旧的单独 `commandId` 键也可以读取。覆盖只作用于当前本地客户端，不会修改区服 JSON。

模板配置可以在 `metadata.endpointRequired` 写入 `true`。这类配置允许暂时不填写地址，连接前需要补全 `host` 和 `port`。

### 旧梦工作台配置

工作台只读取统一 `MudSnapshot`。区服 JSON 负责定义展示字段和发送模板，工作台不识别 ANSI、ZJ 或 GMCP。

```json
{
  "workbench": {
    "statusPanelId": "status",
    "playerNameKey": "name",
    "playerLevelKey": "level",
    "playerTitleKey": "title",
    "commands": {
      "look": "look",
      "chat": "say {text}"
    },
    "topActions": [
      { "id": "friends", "label": "道友", "command": "who", "group": "功能" }
    ],
    "chatChannels": [
      {
        "id": "all",
        "label": "综",
        "matches": ["all", "综合"],
        "includeAll": true
      },
      {
        "id": "guild",
        "label": "帮",
        "matches": ["guild", "帮派"],
        "sendCommand": "guild {text}"
      }
    ],
    "directions": [
      {
        "id": "north",
        "label": "北",
        "command": "north",
        "matches": ["north", "北"],
        "order": 10,
        "dx": 0,
        "dy": -1
      }
    ],
    "labels": {
      "chatTitle": "道友传音",
      "chatInputHint": "写下一句道友传音",
      "chatSendLabel": "传音"
    }
  }
}
```

`chatChannels.matches` 匹配解析器写入的聊天频道。`includeAll` 让当前频道显示所有消息。`sendCommand` 优先于全局 `commands.chat`。模板支持 `{text}` 和 `{channel}`。

`topActions` 控制旧梦工作台右侧功能入口。`directions` 控制地图按钮的显示文案、发送命令和出口匹配值。

### 面板字段

`panels.status.fields` 同时驱动通用工作台和旧梦人物卡。

```json
{
  "key": "hp",
  "label": "气血",
  "maxKey": "hpMax",
  "kind": "ratio",
  "color": "accent",
  "visible": true
}
```

`key` 和 `maxKey` 指向统一快照的属性字段。ANSI 适配器通过正则捕获写入这些字段，ZJ 和 GMCP 适配器直接映射到这些字段。

### 快捷命令

```json
{
  "id": "inventory",
  "label": "背包",
  "command": "i",
  "group": "查询",
  "action": "open_inventory",
  "visible": true
}
```

`action` 由客户端执行本地界面动作。支持 `open_attributes`、`open_inventory`、`open_chat`、`open_map` 和 `clear_terminal`。省略 `action` 时，命令只发送到区服。`directions.dx` 与 `directions.dy` 用于定义自定义地图方向的 GPS 坐标增量。

`workbench.topActions`、区服 `commands`、服务端 `shortcuts`、弹窗 `actions` 和用户自定义命令都使用同一套 `action` 字段。配置了 `workbench.directions` 后，非终端模式的地图只显示配置中的方向。自定义出口可以直接写入九宫格下方。

底部命令的分组由每条命令的 `group` 字段决定。框架不限制分组数量、名称和排序来源。ANSI 区服可以完全自行定义底部命令，不需要修改 Flutter 代码。

命令包含 `$txt#` 时，点击按钮会自动打开输入弹窗。多个 `$txt#` 会按顺序生成多个输入框。需要自定义字段、下拉选项或弹窗按钮时，可以直接写入 `popup`。

```json
{
  "id": "shop",
  "label": "商店",
  "group": "我的功能",
  "command": "shop {{category}}",
  "popup": {
    "title": "商店操作",
    "submitLabel": "打开商店",
    "fields": [
      {
        "id": "category",
        "label": "商品分类",
        "kind": "choice",
        "options": [
          { "id": "1", "label": "武器" },
          { "id": "2", "label": "护具" }
        ]
      }
    ],
    "actions": [
      { "id": "next", "label": "下一页", "command": "shop next" },
      { "id": "list", "label": "商品列表", "command": "list" }
    ]
  }
}
```

任务命令可以写入 `task.start`、`task.stop` 和 `task.status`。按钮点击后打开同一个弹窗，启动、查看状态和停止动作都经过统一命令发送链路。

```json
{
  "id": "auto-fishing",
  "label": "自动钓鱼",
  "group": "任务",
  "command": "autodiaoyu 10",
  "task": {
    "start": "autodiaoyu 10",
    "stop": "diaoyu stop",
    "status": "autodiaoyu status",
    "notice": "每日最多十次"
  }
}
```

`interactive` 可以让普通命令进入本地交互弹窗。弹窗内的 `actions` 仍然使用同一个命令模型，因此用户自定义的命令、服务端下发的命令和预设命令不会分成三套发送方式。

### 场景人物操作

ANSI 房间对象和传统 ZJ 对象共用人物操作模板。模板写在区服 JSON 的 `metadata.objectActions` 中，`{target}` 会替换为对象编号。`personOnly` 为 `true` 的动作只显示在人物对象上。

```json
{
  "metadata": {
    "objectActions": [
      { "id": "look_{target}", "label": "查看描述", "command": "look {target}" },
      {
        "id": "fight_{target}",
        "label": "切磋",
        "command": "fight {target}",
        "confirm": true,
        "personOnly": true
      },
      {
        "id": "give_{target}",
        "label": "给予",
        "command": "give $txt# to {target}",
        "interactive": true,
        "personOnly": true,
        "popup": {
          "title": "给予 · {target}",
          "fields": [
            { "id": "item", "label": "物品与数量", "required": true }
          ]
        }
      }
    ]
  }
}
```

没有填写 `metadata.objectActions` 时，框架使用查看、人物状态、综合属性、切磋、击杀、给予、技能、购物和拜师的通用动作。ANSI 与 ZJ 只提供对象编号和人物事实，动作菜单由同一个模板工厂生成。

需要只打开客户端功能中心的按钮可以设置 `localOnly: true`，再把 `action` 写成 `open_triggers`、`open_aliases`、`open_timers`、`open_robots`、`open_plugins` 或 `open_report`。这类按钮不会把内部命令发送给区服。

ANSI 的交互入口按旧梦命令适配边界执行。`score`、`hp`、`equip`、`inventory`、`i` 和 `inv` 等已配置命令可以通过 `action` 打开属性或背包舞台。ANSI 回包由 `parsers` 写入统一快照，原文仍保留在终端正文。普通 ANSI 文本不会因为命中属性或背包正则而自动打开服务端弹窗。只有 `kind: "popup"` 的 ANSI 规则才会创建服务端弹窗。

```json
{
  "commands": [
    { "id": "status", "label": "属性", "command": "score", "action": "open_attributes" },
    { "id": "inventory", "label": "背包", "command": "i", "action": "open_inventory" }
  ],
  "parsers": [
    {
      "id": "status",
      "kind": "status",
      "pattern": "(?m)气血[:：]\\s*(\\d+)\\s*/\\s*(\\d+)",
      "fields": {
        "hp": { "pattern": "气血[:：]\\s*(\\d+)", "group": 1 },
        "hpMax": { "pattern": "气血[:：]\\s*\\d+\\s*/\\s*(\\d+)", "group": 1 }
      }
    }
  ]
}
```

这里的 `action` 控制本地属性或背包舞台。它不改变发往区服的命令。`kind: "status"` 和 `kind: "inventory"` 只更新工作台数据。需要 ANSI 自定义选择交互时，单独写 `kind: "popup"`，并在 `metadata.actions` 中提供按钮命令。

```json
{
  "id": "secret_gate",
  "label": "秘门",
  "command": "enter secret_gate",
  "matches": ["秘门", "secret_gate"],
  "dx": 2,
  "dy": 0,
  "visible": true
}
```

### ZJ 编号映射

ZJ 编号写在顶层 `zjMappings`。键是服务端发送的三位编号，值定义统一事件类型和正文解析方式。客户端先查找区服配置，再把结果写入 `MudEvent` 与 `MudSnapshot`。

```json
{
  "zjMappings": {
    "002": {
      "kind": "room",
      "parser": "text",
      "fields": {
        "name": { "source": "text", "transform": "trim" }
      }
    },
    "003": {
      "kind": "room",
      "parser": "commands",
      "keyed": true,
      "separator": "\\$zj#",
      "replace": true
    },
    "012": {
      "kind": "status",
      "parser": "stats"
    },
    "100": {
      "kind": "chat",
      "parser": "text",
      "channel": "dao_you",
      "fields": {
        "text": { "source": "text", "pattern": "^传音[:：]\\s*(.+)$", "group": 1 },
        "sender": { "source": "text", "pattern": "^([^:：]+)[:：]", "group": 1, "transform": "trim" }
      }
    },
    "020": {
      "kind": "popup",
      "parser": "popup",
      "title": "服务端菜单",
      "type": "menu",
      "separator": "\\$z2#"
    }
  }
}
```

`kind` 使用统一事件类型。`parser` 支持 `text`、`stats`、`commands`、`popup`、`chat`、`room` 和 `inventory`。

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `kind` | string | 写入 `MudEvent.kind`，例如 `status`、`inventory`、`chat`、`popup`、`room`。 |
| `parser` | string | 选择正文解析器。`commands` 解析快捷命令，`popup` 解析弹窗按钮，`stats` 解析属性串。 |
| `fields` | object | 自定义字段来源。字段值可以直接写来源字符串，也可以写 `source`、`pattern`、`group`、`transform`、`fallback`。 |
| `source` | string | `text` 或 `clean` 读取去 ANSI 正文，`body` 或 `raw` 保留原正文，`code` 读取编号。 |
| `keyed` | boolean | `commands` 使用 `编号:标题:命令` 三段格式时设为 `true`。 |
| `separator` | string | 命令或弹窗按钮的正则分隔符。默认是 `\\$zj#`。 |
| `actionSeparator` | string | 弹窗按钮的标题与命令分隔符。默认是 `|`。 |
| `bodyPrefixPattern` | string | 移除正文前缀的正则。默认移除 `$数字#` 前缀。 |
| `replace` | boolean | 更新快捷命令或集合前清空旧数据。 |
| `channel` | string | 聊天事件的默认频道。 |
| `title`、`type` | string | 弹窗标题与类型。 |

字段 `transform` 支持 `trim`、`lower`、`upper`、`integer` 和 `collapseSpaces`。`inventory` 解析器按换行拆分正文，每行根据 `name`、`id` 和 `count` 字段生成一个统一背包项。

区服也可以把映射写在 `protocolMappings.zj` 或 `wire.zj`。未配置编号时，客户端继续使用内置兼容映射，已有 ZJ 区服配置可以逐步迁移到 `zjMappings`。

### 正则解析规则

```json
{
  "id": "status",
  "kind": "status",
  "pattern": "(?m)气血[:：]\\s*(\\d+)\\s*/\\s*(\\d+)",
  "fields": {
    "hp": { "pattern": "气血[:：]\\s*(\\d+)", "group": 1, "transform": "integer" },
    "hpMax": { "pattern": "气血[:：]\\s*\\d+\\s*/\\s*(\\d+)", "group": 1, "transform": "integer" }
  }
}
```

`kind` 可以是 `text`、`status`、`attribute`、`inventory`、`chat`、`popup`、`room`、`prompt`、`telnet` 或 `unknown`。

- `pattern` 匹配整段输入。
- `rowPattern` 对每一行生成一条事件，适合背包列表。
- `requirePattern` 先做快速筛选。
- `emptyPattern` 允许服务端返回空列表时生成清空事件。
- `replace` 让背包等集合先清空再写入。
- `caseSensitive` 控制大小写。
- `priority` 控制规则顺序。
- 正则支持常见的 `(?m)` 多行、`(?i)` 忽略大小写和 `(?s)` 点号匹配换行前缀。
- `transform` 支持 `trim`、`lower`、`upper`、`integer` 和 `collapseSpaces`。

ANSI、GBK、UTF-8 和 ZJ 配置都进入同一个 `MudEvent` 模型。UI 不按区服复制页面。

### 协议帧层

协议输入先经过 `MudWireParser`。它支持 TCP 分片、Telnet 协商、GMCP 子协商、ZJ `ESC + 三位编号` 帧和没有换行的 JSON 对象帧。

- Telnet `IAC WILL/WONT/DO/DONT` 不进入终端，GMCP 选项会自动完成必要协商。
- GMCP `Char.Vitals`、`Room.Info`、`Char.Items.List` 和频道消息映射为属性、房间、背包和聊天事件。
- ZJ 编号先按 `zjMappings` 解析，未配置编号时使用内置兼容映射。房间、出口、属性、快捷命令、聊天和弹窗都进入统一事件模型。
- ZJ JSON `beibao_system`、`myscore`、`room`、`chat`、`Char.Vitals` 等结构化消息进入同一快照。
- 结构化背包与 ANSI 正则背包都使用 `MudInventoryItem`，显示层不会根据协议改变卡片尺寸。

### 面板字段

```json
{
  "status": {
    "title": "人物属性",
    "kind": "fields",
    "region": "left",
    "columns": 1,
    "maxItems": 12,
    "fields": [
      { "key": "hp", "label": "气血" },
      { "key": "cultivation", "label": "修为" },
      { "key": "daoxing", "label": "道行" }
    ]
  }
}
```

属性名称由区服 JSON 决定。不同区服可以使用不同字段名，但统一显示在同一个属性面板。

面板 `region` 使用 `left` 或 `right`。`left` 面板用于人物状态、房间摘要和快捷命令，`right` 面板进入右侧标签页。`columns` 控制属性或背包网格列数，`maxItems` 限制面板最多渲染的条目数。未配置左侧面板时，工作台仍提供通用人物状态卡和房间摘要。

## 自动化

### 触发器

```json
{
  "id": "recover",
  "name": "自动补血",
  "kind": "trigger",
  "pattern": "气血不足",
  "commands": ["吃药", "score"],
  "cooldownMs": 3000,
  "stopPropagation": true
}
```

### 别名

```json
{
  "id": "goTown",
  "name": "回城",
  "kind": "alias",
  "pattern": "^town$",
  "commands": ["recall", "look"],
  "stopPropagation": true
}
```

命令模板支持 `$1`、`$2` 等捕获组，支持 `${name}` 命名捕获，支持 `${text}` 原始匹配文本。单次自动化最多发送 32 条命令，防止规则互相触发造成失控。

## Lua 与 JavaScript 插件

插件配置如下。

```json
{
  "id": "auto-score",
  "name": "自动查询属性",
  "language": "lua",
  "source": "function on_frame(text)\n  -- 在这里编写脚本\nend",
  "entry": "on_frame",
  "enabled": true,
  "cfg": {
    "study_teacher": "",
    "study_gap_ms": 900
  }
}
```

Lua 文件使用普通 Lua 语法。入口函数按需定义。

```lua
function on_frame(line)
  if string.find(line, "战斗结束", 1, true) then
    mud_send("score")
  end

  local hp = mud_get("hp")
  if hp ~= "" then
    mud_log("当前气血: " .. hp)
  end
end

function on_event(event)
  if event.kind == "chat" then
    mud_log("频道消息：" .. event.text)
  end
end

function on_command(command)
  if command == "回城" then
    mud_send("recall")
    return true
  end
  return false
end
```

JavaScript 插件使用普通 JavaScript 语法。运行时支持 `on_load`、`on_frame`、`on_event`、`on_command` 和 `on_unload` 生命周期函数。

```javascript
function on_load() {
  mud.log('插件已加载');
}

function on_frame(text) {
  if (/战斗结束/.test(text)) {
    mud.send('score');
  }
}

function on_event(event) {
  if (event.kind === 'chat') {
    mud.log('频道消息：' + event.text);
  }
}

function on_command(command) {
  if (command === '回城') {
    mud.send('recall');
    return true;
  }
  return false;
}
```

JavaScript 插件可以在运行时注册触发器和别名。`pattern` 使用正则表达式，命令模板支持 `$1`、`${name}` 和 `${text}`。

```javascript
function on_load() {
  mud.addTrigger({
    id: 'fight-over',
    pattern: '^战斗结束$',
    commands: ['score', 'inventory'],
    cooldownMs: 1000
  });

  mud.addAlias({
    id: 'back',
    pattern: '^回城$',
    commands: ['recall', 'look'],
    stopPropagation: true
  });
}
```

### Lua API

| API | 参数 | 作用 |
| --- | --- | --- |
| `on_load()` | 无 | 插件加载完成后调用一次。 |
| `on_frame(line)` | `line: string` | 每次收到统一文本帧时调用。兼容传统脚本。 |
| `on_event(event)` | `event: table` | 每个统一事件调用一次。字段包括 `kind`、`source`、`text`、`fields` 和 `data_json`。 |
| `on_command(command)` | `command: string` | 命令发送前调用。返回 `true` 会拦截命令。 |
| `on_unload()` | 无 | 插件卸载或账号关闭前调用一次。 |
| `mud_send(command)` | `command: string` | 通过当前会话异步发送一条命令。 |
| `mud_get(key)` | `key: string` | 读取当前会话快照字段，例如 `hp`、`room.name`。 |
| `mud_config()` | 无 | 读取当前插件的 `cfg` 配置表。 |
| `mud_log(message)` | `message: string` | 在当前会话显示客户端提示。 |
| `mud_popup(title, text, actionsJson)` | 标题、正文、JSON 动作数组 | 创建统一弹窗。动作项使用 `label`、`command`、`id` 字段。 |
| `mud_snapshot()` | 无 | 返回当前属性、房间、背包和聊天快照表。 |
| `mud_timer(ms, callback)` | `ms: integer`、`callback: function` | 创建一次性定时器并返回编号。 |
| `mud_timer_cancel(id)` | `id: integer` | 取消定时器。 |
| `mud_broadcast(channel, payload)` | `channel: string`、`payload: any` | 写入当前会话的脚本广播日志。Lua 载荷按字符串读取。 |
| `mud_notify(message)` | `message: string` | 写入当前会话插件提示。 |
| `mud_world_info()` | 无 | 返回区服、地址、协议、编码和连接状态表。 |
| `mud_add_trigger(id, pattern, command, cooldownMs, stopPropagation)` | 触发器编号、正则、命令、冷却毫秒、是否停止传播 | 在 Lua 插件内注册一个文本触发器，返回编号。命令支持 `$1`、`${name}` 和 `${text}`。 |
| `mud_remove_trigger(id)` | `id: string` | 删除 Lua 插件内的文本触发器。 |
| `mud_add_alias(id, pattern, command, cooldownMs, stopPropagation)` | 别名编号、正则、命令、冷却毫秒、是否停止传播 | 在 Lua 插件内注册一个命令别名，返回编号。匹配后命令会被拦截。 |
| `mud_remove_alias(id)` | `id: string` | 删除 Lua 插件内的命令别名。 |

Lua 插件可以在 `on_load()` 中注册动态规则。

插件 `cfg` 会在功能中心的插件卡片中外显。点击「编辑 cfg」可以修改 JSON，保存后客户端会把配置写回当前区服配置并重新加载插件。插件脚本通过 `mud_get('变量名')` 读取配置，也可以通过 `mud_config()` 读取完整配置表。

新版已经将技能学习、五禽戏挂机和寇岛工事脚本改写为 `on_frame`、`on_command`、`mud_send`、`mud_timer`、`mud_get` 和 `mud_log` API。三个脚本只保存在仓库的 `examples/plugins/` 示例目录，不会打包进客户端，不会自动安装，不会自动启用，也不会写入任何区服配置。

插件只能通过功能中心的「导入插件」手动加入当前区服。导入后源码会写入当前区服的用户配置，用户可以继续编辑、禁用、删除插件。区服 JSON 中使用 `source` 保存用户脚本源码，`asset` 只适用于应用资源目录中的受控资源，当前发布包不提供插件资源。

```lua
function on_load()
  mud_add_trigger('fight-over', '^战斗结束 (.+)$', 'score $1', 1000, true)
  mud_add_alias('back', '^回城$', 'recall', 0, true)
end
```

### JavaScript API

| API | 参数 | 作用 |
| --- | --- | --- |
| `mud.send(command)` | `command: string` | JavaScript 通过当前会话队列发送命令。 |
| `mud.sendImmediate(command)` | `command: string` | JavaScript 提交高优先级命令，当前版本进入统一队列。 |
| `mud.sendNoEcho(command)` | `command: string` | JavaScript 提交命令，当前版本进入统一队列并保留宿主回显策略。 |
| `mud.log(message)` | `message: string` | JavaScript 写入当前会话插件日志。 |
| `mud.get(key)` | `key: string` | JavaScript 读取当前会话快照字段。 |
| `mud.snapshot()` | 无 | JavaScript 读取属性、房间、背包和聊天快照。 |
| `mud.timer(ms, callback)` | `ms: integer`、`callback: function` | JavaScript 创建一次性定时器。 |
| `mud.timerCancel(id)` | `id: integer` | JavaScript 取消定时器。 |
| `mud.addTrigger(options)` | `pattern`、`command(s)`、`cooldownMs`、`stopPropagation` | JavaScript 动态注册正则触发器。 |
| `mud.removeTrigger(id)` | `id: string` | JavaScript 删除动态触发器。 |
| `mud.addAlias(options)` | `pattern`、`command(s)`、`cooldownMs`、`stopPropagation` | JavaScript 动态注册正则别名。 |
| `mud.removeAlias(id)` | `id: string` | JavaScript 删除动态别名。 |
| `mud.broadcast(channel, payload)` | `channel: string`、`payload: any` | 写入当前会话的脚本广播日志。 |
| `mud.notify(message)` | `message: string` | 写入当前会话插件提示。 |
| `mud.worldInfo()` | 无 | 读取区服、地址、协议、编码和连接状态。 |

每个会话拥有独立的 Lua 或 JavaScript 状态。每个插件运行时串行执行自己的回调，不阻塞其他账号。JavaScript 运行时使用内嵌 QuickJS，并通过 `mud` 宿主 API 访问当前会话。Lua 和 JavaScript 都可以读取统一快照与连接信息。

当前 JavaScript 基础运行时使用内嵌 QuickJS。它适合触发器、别名、定时器和区服脚本，启动路径短，账号隔离直接由客户端维护。Node.js 适合后续高级插件 Worker，例如使用 npm 生态、文件工具或长时间运行的复杂插件。Node.js Worker 通过 JSON-RPC 接入统一 `mud` API，并拥有独立进程、超时和崩溃恢复边界。区服脚本保持 QuickJS 与 Lua 的轻量运行路径，Node.js 作为可选高级运行时接入。

## 远程网页

桌面端点击“开启远程”后，客户端在本机绑定随机端口，并生成 token。网页端通过 WebSocket 读取会话列表、终端输出、属性、背包和聊天，也可以按会话发送命令。网页命令进入桌面端相同的命令分发链路，会执行别名、插件命令钩子、自动化记录和本地回显。

如果系统可以找到 `cloudflared`，客户端会自动尝试启动 Cloudflare Quick Tunnel。没有 `cloudflared` 时仍保留本机地址。

设置中心的「网络与远程」页面提供远程更新检查。客户端读取 GitHub Release 的 `latest.json`，比较当前版本与清单版本，显示 Windows 下载地址和 SHA-256。下载后由用户替换安装目录，客户端不会在连接区服或运行脚本时强制替换自身。

## 多账号和性能边界

- 每个账号拥有独立的 TCP/WebSocket 连接、解码器、解析器、快照、自动化队列和插件状态。
- 活动会话的帧只触发工作区局部重建，应用根、主题和工具栏不随每条文本重建。
- 高频帧使用一次事件循环的合并刷新，避免每个字节都重绘整页。
- 插件运行时按插件独立排队，连续纯文本帧会合并，结构化事件保持单帧边界，过载时淘汰过期纯文本帧。
- 触发器先做正则预筛选，没有潜在命中的文本不会进入自动化队列，待处理触发帧默认最多 64 帧。
- 快照对终端、聊天、事件和背包设置数量上限，避免长时间运行造成无限增长。
- 会话注册表默认最多 32 个会话，可在构造 `MudSessionRegistry` 时调整。

## 发布

本地分支使用 `jiumengv2`，远端只使用 `main`。

```powershell
git push origin HEAD:main
```

推送到 `main` 会执行格式检查、静态分析和 Windows Release 构建。推送 `v2.0.1` 形式的 Tag 会生成 GitHub Release 和 `latest.json`。Android 只使用仓库中已有的签名 Secret，不配置签名时跳过 Android Release，不生成替代签名。

每次 `main` 构建成功后，Actions 会更新名为 `preview` 的 GitHub Pre-release。预览包包含最新 Windows 构建和 `preview.json`，Android 包只在现有签名 Secret 可用并构建成功时附带。正式更新清单仍使用版本 Tag 生成的 `latest.json`。
