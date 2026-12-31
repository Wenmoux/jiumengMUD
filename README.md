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

| 字段 | 用法 |
| --- | --- |
| `connection` | 填写 `name`、`host`、`port`、`protocol`、`encoding`、`lineEnding` 和 `autoLogin`。文字包使用 `ansi`，编码可选 `auto`、`utf8`、`gbk`、`latin1`。 |
| `scope.profiles` | 通用文字服使用 `["generic"]`。随包规则优先按完整端点匹配，再按专用档案匹配。 |
| `login`、`connectCommands` | `accountPrompt` 和 `passwordPrompt` 匹配完整提示行。确认入境后依次执行单行指令，例如 `["hp"]`。账号口令在登录页填写。 |
| `menus` | 每组配置 `id`、`name`、`commands`。子列表设 `listOnly: true`，父按钮用 `_ansi_group 子列表ID` 打开。 |
| `channels`、`chatChannels` | 频道标签映射到 `player`、`system`、`rumor`、`activity` 或 `log`。自定义行可用 `{"pattern":"^密语：.+$","category":"player"}`。 |
| `room` | `headingPattern` 和 `exitPattern` 的第一组分别捕获房名与出口正文。`refreshAfterMove` 控制移动后是否补发观察。 |
| `roomEntities` | 数组项指定 `kind` 为 `person` 或 `object`。`pattern` 前两组捕获名称和目标 ID，如 `^人：([^/]+)/([a-z ]+)$`。 |
| `person`、`object` | 动作数组，例如 `[{"name":"查看","commandTemplate":"look {target}"}]`。 |
| `serverCommands` | 每项用 `pattern` 捕获按钮名和目标 ID，再用 `commandTemplate` 生成点击命令。 |
| `statusFields` | 第一项是昵称旁的属性，其后六项填左侧属性名。对应 `family: status` 查询中的字段名。 |
| `parsers` | `fields` 提取属性，`rows` 提取背包、装备或商店列表。`regions` 支持 `startPattern`、`endPattern` 和 `contentGroup`。字段通过 `group` 取值，`transforms` 支持 `trim`、`collapseSpaces`、`lowerAscii` 和 `positiveInt`。 |
| `rules` | `match.exact` 或 `match.template` 匹配命令。`mode` 选 `send` 直接发送、`builtin` 使用客户端解析器或 `panel` 按 `parserRef`、`presentation` 与 `actions` 生成面板。二次操作参考 [北侠物品详情](assets/ansi-adapters/pkuxkx.json)。 |
| `panels.unmatched` | 设为 `text` 时未匹配的查询显示原文。设为 `builtin` 时启用通用查询识别。终端使用行内输入和操作栏。 |
| `gpsWorldKey`、`metadata` | 世界编号须与导入地图一致。元数据对象可存放作者和适用范围。 |

## 自动化和插件

- Lua 支持命令发送、日志、变量、触发器、别名、定时器、GPS、人物、属性、背包和会话状态。
- JavaScript 支持导入、启停、命令发送、命令拦截、触发器、别名、定时器、事件、变量、日志和多账号隔离。
- 在「机枢 → 触发器与机器人」导入脚本，编辑参数、查看日志、启停插件。[插件示例](examples/plugins/) 可按需下载。

## GPS

支持地图导入、世界编号、房间定位、移动更新、导航、地图持久化和多账号隔离。用户地图不会打包进产品资源。终端右侧小地图复用工作台的 GPS 状态。

## 远程网页端

在「机枢 → 参数 → 网页访问」开启远程网页，复制含令牌的临时链接。服务使用随机端口，通过 WebSocket 同步当前选择的会话。Windows 安装 `cloudflared` 后可开启 Cloudflare 临时公网访问。关闭远程网页会撤销链接并断开网页连接。

## 构建

    flutter pub get
    flutter analyze --no-pub
    flutter build windows --release

GitHub Actions 在 main 分支构建旧梦泥巴预览包，在版本 Tag 上生成旧梦泥巴发布清单。Android 构建使用仓库签名 Secrets，签名配置不保存于源码。

## 仓库边界

仓库不包含账号数据、用户地图、测试目录、分析文档、构建目录、.dart_tool、构建日志和临时脚本。编译、调试、测试和本地产物统一放在仓库内的 .local/ 目录。
