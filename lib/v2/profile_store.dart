/*
 * [INPUT]: 用户维护的 MudServerProfile 列表。
 * [OUTPUT]: 平台相关的 V2 区服配置持久化入口。
 * [POS]: 区服目录与 UI 之间的本地存储边界，不保存会话运行数据。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
export 'profile_store_stub.dart'
    if (dart.library.io) 'profile_store_io.dart'
    if (dart.library.js_interop) 'profile_store_web.dart';
