/*
 * [INPUT]: MudUiSettings JSON 文本。
 * [OUTPUT]: V2 独立本地设置读写入口（IO 与 Web 条件导入，不写入旧版目录）。
 * [POS]: 设置中心持久化边界。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
export 'mud_preferences_stub.dart'
    if (dart.library.io) 'mud_preferences_io.dart'
    if (dart.library.js_interop) 'mud_preferences_web.dart';
