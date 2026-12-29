# 旧梦 V2 MUD 客户端

全新的通用 MUD 客户端框架第一版。当前版本先打通区服 JSON、ANSI、GBK、UTF-8 解码、统一事件模型、状态快照、配置驱动解析和工作台/终端双界面。

## 开发环境

- Flutter SDK，版本要求见 `pubspec.yaml`
- Dart SDK，版本要求见 `pubspec.yaml`
- Android 或 Windows 原生构建工具

## 运行

```powershell
flutter pub get
flutter run
```

## 当前框架

- `lib/v2/protocol.dart` 定义区服配置、协议、编码和解析规则
- `lib/v2/decoder.dart` 提供 UTF-8、GBK、Latin-1 和自动编码解码
- `lib/v2/parser.dart` 将文本匹配为统一语义事件
- `lib/v2/events.dart` 保存属性、背包、聊天和终端事件快照
- `lib/v2/session.dart` 串联字节流、解码器、解析器和状态快照
- `lib/v2/ui/mud_v2_workspace.dart` 提供统一工作台与终端界面
- `assets/ansi-adapters/jiumeng-v2-example.json` 是区服适配配置示例

本地重构分支名为 `jiumengv2`，远端交付使用 `main`。当前仓库内容是 V2 第一版框架，不包含旧版业务目录、分析文档、本地测试目录、地图运行数据、构建缓存或本机配置。

## GitHub Actions 发布

- 推送到 `main` 会执行 Dart 格式检查、Flutter 静态分析和 Windows Release 构建。
- 推送 `v2.0.1` 这类 Tag 会创建 GitHub Release，并上传 Windows 压缩包和 `latest.json` 更新清单。
- 更新清单的固定入口是 GitHub Release 的 `latest.json` 资产，客户端可按清单中的 URL 和 SHA-256 校验下载包。
- Android Release 只在仓库 Secrets 同时提供 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS` 和 `ANDROID_KEY_PASSWORD` 时构建。
- Android Secret 必须来自现有发布证书。未配置证书时，工作流会跳过 Android 构建，不会生成新的替代签名。
