# 旧梦泥巴

旧梦泥巴是一款支持多账号的 MUD 客户端。应用从 `lib/main.dart` 启动，每个角色拥有独立的会话、地图和插件运行环境。

## 显示模式

- **旧梦泥巴工作台** 提供属性、聊天、人物、房间、背包、地图、弹窗、设置和多账号入口。
- **终端样式** 提供 LS/ZMUD 风格的 ANSI 原文、底部输入、命令历史、快捷命令、右侧状态、聊天和小地图。

两种显示模式共用会话、解析状态、地图、脚本、机器人、触发器和设置。切换显示模式不会断开连接，也不会清空已解析数据。

## 协议和编码

支持 ZJ、ANSI、Telnet、GMCP、UTF-8、GBK、Latin1 和自动编码。ZJ 的编号帧、服务器按钮、菜单、弹窗、输入和分页由协议层处理。ANSI 的属性、背包、装备、聊天、人物、房间、商店、技能和服务端命令由适配规则处理。

## 区服配置

打开「自定义区服 → 导入适配包」，选择 UTF-8 JSON 文件。检查主机、端口、编码和自动发送的指令，点「只保存服务器」。同一端点的账号共享适配包，个人编辑过的指令分类优先。

可从 [风云2026 配置](assets/ansi-adapters/fengyun-2026.json) 复制一份，修改以下字段。ZJ 的菜单、按钮和输入提示由服务器下发。

ANSI 优先使用端点导入包，其次匹配随包端点、档案预设，最后使用[通用 ANSI 规则](assets/ansi-adapters/generic.json)。区服包内精确命令优先于模板。未命中时按 `panels.unmatched` 选择正文或通用规则。人物动作按命令首词覆盖通用动作，给予操作使用当前包的背包查询。

| 字段 | 用法 |
| --- | --- |
| `connection` | 填写 `name`、`host`、`port`、`protocol`、`encoding`、`lineEnding` 和 `autoLogin`。文字包使用 `ansi`，编码可选 `auto`、`utf8`、`gbk`、`latin1`。 |
| `scope.profiles` | 通用文字服使用 `["generic"]`。随包规则优先按主机和端口匹配。可用 `scope.preferredProfile` 指定导入时的档案，值必须在列表中。 |
| `gmcpProjection` | 声明适配包使用的 GMCP 投影实现，例如北侠包使用 `pkuxkx`。没有该字段时不会启用区服专用 GMCP 投影。 |
| `login`、`connectCommands` | `accountPrompt` 和 `passwordPrompt` 匹配完整提示行。确认入境后依次执行单行指令，例如 `["hp"]`。账号口令在登录页填写。 |
| `menus` 或 `commandGroups` | 二者任选其一。每组配置 `id`、`name`、`commands`。子列表设 `listOnly: true`，父按钮用 `_ansi_group 子列表ID` 打开。 |
| `channels`、`chatChannels` | 频道标签映射到 `player`、`system`、`rumor`、`activity` 或 `log`。自定义行可用 `{"pattern":"^密语：.+$","category":"player"}`。 |
| `room` | `headingPattern` 和 `exitPattern` 的第一组分别捕获房名与出口正文。`refreshAfterMove` 控制移动后是否补发观察。 |
| `roomEntities` | 数组项指定 `kind` 为 `person` 或 `object`。`pattern` 前两组捕获名称和目标 ID，如 `^人：([^/]+)/([a-z ]+)$`。 |
| `person`、`object` | 动作数组，例如 `[{"name":"查看","commandTemplate":"look {target}"}]`。 |
| `equipmentActions` | 按装备类别声明 `equip` 和 `unequip` 模板。支持 `{id}` 与 `{slot}`，配置存在时覆盖通用装备命令。 |
| `serverCommands` | 每项用 `pattern` 捕获按钮名和目标 ID，再用 `commandTemplate` 生成点击命令。 |
| `statusFields` | 第一项是昵称旁的属性，其后六项填左侧属性名。对应 `family: status` 查询中的字段名。 |
| `parsers` | `fields` 提取属性，`rows` 提取背包、装备或商店列表。`regions` 支持 `startPattern`、`endPattern` 和 `contentGroup`。字段通过 `group` 取值，`transforms` 支持 `trim`、`collapseSpaces`、`lowerAscii` 和 `positiveInt`。 |
| `rules` | `match.exact` 或 `match.template` 匹配命令。`mode` 选 `send` 直接发送、`builtin` 使用客户端解析器或 `panel` 按 `parserRef`、`presentation` 与 `actions` 生成面板。二次操作参考 [北侠物品详情](assets/ansi-adapters/pkuxkx.json)。 |
| `panels.unmatched` | 设为 `text` 时未匹配的查询显示原文。设为 `builtin` 时启用通用查询识别。终端使用行内输入和操作栏。 |
| `gpsWorldKey`、`metadata` | 世界编号须与导入地图一致。元数据对象可存放作者和适用范围。 |

人物页的兵甲分栏读取 `family: equipment` 规则中的 `refreshCommand`。该指令须列在这条规则的 `match.exact` 中。手动保存的分栏优先，恢复默认分栏后重新读取规则。

### 结构化 WebSocket 查询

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

`encodingPrompt` 匹配可见字串，发出 `encodingCommand` 后切换到指定编码。其他提示匹配完整可见行，支持 `(?i)^...# 旧梦泥巴

旧梦泥巴是一款支持多账号的 MUD 客户端。应用从 `lib/main.dart` 启动，每个角色拥有独立的会话、地图和插件运行环境。

## 显示模式

- **旧梦泥巴工作台** 提供属性、聊天、人物、房间、背包、地图、弹窗、设置和多账号入口。
- **终端样式** 提供 LS/ZMUD 风格的 ANSI 原文、底部输入、命令历史、快捷命令、右侧状态、聊天和小地图。

两种显示模式共用会话、解析状态、地图、脚本、机器人、触发器和设置。切换显示模式不会断开连接，也不会清空已解析数据。

## 协议和编码

支持 ZJ、ANSI、Telnet、GMCP、UTF-8、GBK、Latin1 和自动编码。ZJ 的编号帧、服务器按钮、菜单、弹窗、输入和分页由协议层处理。ANSI 的属性、背包、装备、聊天、人物、房间、商店、技能和服务端命令由适配规则处理。

## 区服配置

打开「自定义区服 → 导入适配包」，选择 UTF-8 JSON 文件。检查主机、端口、编码和自动发送的指令，点「只保存服务器」。同一端点的账号共享适配包，个人编辑过的指令分类优先。

可从 [风云2026 配置](assets/ansi-adapters/fengyun-2026.json) 复制一份，修改以下字段。ZJ 的菜单、按钮和输入提示由服务器下发。

ANSI 优先使用端点导入包，其次匹配随包端点、档案预设，最后使用[通用 ANSI 规则](assets/ansi-adapters/generic.json)。区服包内精确命令优先于模板。未命中时按 `panels.unmatched` 选择正文或通用规则。人物动作按命令首词覆盖通用动作，给予操作使用当前包的背包查询。

| 字段 | 用法 |
| --- | --- |
| `connection` | 填写 `name`、`host`、`port`、`protocol`、`encoding`、`lineEnding` 和 `autoLogin`。文字包使用 `ansi`，编码可选 `auto`、`utf8`、`gbk`、`latin1`。 |
| `scope.profiles` | 通用文字服使用 `["generic"]`。随包规则优先按主机和端口匹配。可用 `scope.preferredProfile` 指定导入时的档案，值必须在列表中。 |
| `gmcpProjection` | 声明适配包使用的 GMCP 投影实现，例如北侠包使用 `pkuxkx`。没有该字段时不会启用区服专用 GMCP 投影。 |
| `login`、`connectCommands` | `accountPrompt` 和 `passwordPrompt` 匹配完整提示行。确认入境后依次执行单行指令，例如 `["hp"]`。账号口令在登录页填写。 |
| `menus` 或 `commandGroups` | 二者任选其一。每组配置 `id`、`name`、`commands`。子列表设 `listOnly: true`，父按钮用 `_ansi_group 子列表ID` 打开。 |
| `channels`、`chatChannels` | 频道标签映射到 `player`、`system`、`rumor`、`activity` 或 `log`。自定义行可用 `{"pattern":"^密语：.+$","category":"player"}`。 |
| `room` | `headingPattern` 和 `exitPattern` 的第一组分别捕获房名与出口正文。`refreshAfterMove` 控制移动后是否补发观察。 |
| `roomEntities` | 数组项指定 `kind` 为 `person` 或 `object`。`pattern` 前两组捕获名称和目标 ID，如 `^人：([^/]+)/([a-z ]+)$`。 |
| `person`、`object` | 动作数组，例如 `[{"name":"查看","commandTemplate":"look {target}"}]`。 |
| `equipmentActions` | 按装备类别声明 `equip` 和 `unequip` 模板。支持 `{id}` 与 `{slot}`，配置存在时覆盖通用装备命令。 |
| `serverCommands` | 每项用 `pattern` 捕获按钮名和目标 ID，再用 `commandTemplate` 生成点击命令。 |
| `statusFields` | 第一项是昵称旁的属性，其后六项填左侧属性名。对应 `family: status` 查询中的字段名。 |
| `parsers` | `fields` 提取属性，`rows` 提取背包、装备或商店列表。`regions` 支持 `startPattern`、`endPattern` 和 `contentGroup`。字段通过 `group` 取值，`transforms` 支持 `trim`、`collapseSpaces`、`lowerAscii` 和 `positiveInt`。 |
| `rules` | `match.exact` 或 `match.template` 匹配命令。`mode` 选 `send` 直接发送、`builtin` 使用客户端解析器或 `panel` 按 `parserRef`、`presentation` 与 `actions` 生成面板。二次操作参考 [北侠物品详情](assets/ansi-adapters/pkuxkx.json)。 |
| `panels.unmatched` | 设为 `text` 时未匹配的查询显示原文。设为 `builtin` 时启用通用查询识别。终端使用行内输入和操作栏。 |
| `gpsWorldKey`、`metadata` | 世界编号须与导入地图一致。元数据对象可存放作者和适用范围。 |

人物页的兵甲分栏读取 `family: equipment` 规则中的 `refreshCommand`。该指令须列在这条规则的 `match.exact` 中。手动保存的分栏优先，恢复默认分栏后重新读取规则。

 忽略大小写。缺失的提示依次读取随包预设和通用配置。`enterPrompt` 对应 `enter`，发送空行。`takeoverPrompt` 和 `takeoverCommand` 由当前包配对声明，在口令提交后按 `takeover` 转换响应。`waitForEntry` 为真时，客户端等待入境提示、房间或本人 GMCP 确认，再启动游戏交互。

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

## GPS

支持地图导入、世界编号、房间定位、移动更新、导航、地图持久化和多账号隔离。用户地图不会打包进产品资源。终端右侧小地图复用工作台的 GPS 状态。

在 GPS 面板导入地图后，用 `GPS.ready` 和 `GPS.worldKey` 核对地图。定位后 `GPS.Current()` 返回房间编号。`GPS.Go("地点编号或名称")` 开始导航，`GPS.IsNavigating()` 查询状态，`GPS.Stop()` 停止。房间标注使用 `GPS.GetRoomData(id, key)` 和 `GPS.SetRoomData(id, key, value)`。标准方向和房间出口来自会话，移动按钮可在导入地图前使用。

## 远程网页端

在「机枢 → 参数 → 网页访问」开启远程网页，复制含令牌的临时链接。服务使用随机端口，通过 WebSocket 同步当前选择的会话。Windows 安装 `cloudflared` 后可开启 Cloudflare 临时公网访问。关闭远程网页会撤销链接并断开网页连接。

## 构建

当前仓库使用 Flutter 3.50.1 和 Dart 3.14.0。

本机静态验证使用以下命令。

    Set-Location 'E:\打包\mud\.jiumeng-publish-20261229'
    $env:Path = 'E:\flutter-sdk\bin;E:\flutter-sdk\bin\cache\dart-sdk\bin;' + $env:Path
    flutter pub get
    flutter analyze --no-pub

Windows 本机发布构建需要把源码同步到英文路径，再注入 MSVC、ATL、Windows SDK、LLVM 和 CMake 环境。直接在当前中文路径执行 `flutter build windows` 不能复现昨天的成功构建。完整步骤见 [编译流程.md](编译流程.md)。

Android 本机发布构建还需要 JDK 17、Android SDK、Gradle 单 worker 和原签名配置。签名文件只从本机或 GitHub Actions Secrets 注入，不进入仓库。

GitHub Actions 是当前仓库的标准发布入口。推送 `main` 会构建预览包，推送 `v*` Tag 会生成正式发布清单。工作流文件是 [.github/workflows/build.yml](.github/workflows/build.yml)。

格式检查只检查本次提交修改的 Dart 文件。

    $files = git diff HEAD~1 --name-only --diff-filter=ACMR -- lib test |
      Where-Object { $_ -match '\.dart$' }
    dart format --output=none --set-exit-if-changed $files

`E:\打包\mud\jiumeng\编译流程.md` 属于历史兼容工程。它的源码入口、构建登记和 `build.ps1` 不属于当前发布仓库，不能作为当前发布流程。

## 仓库边界

仓库不包含账号数据、用户地图、测试目录、分析文档、构建目录、.dart_tool、构建日志和临时脚本。编译、调试、测试和本地产物统一放在仓库内的 .local/ 目录。
