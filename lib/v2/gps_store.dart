/*
 * [INPUT]: 用户导入的 GPS V4 地图源与区服世界键。
 * [OUTPUT]: 平台相关的用户地图持久化入口。
 * [POS]: GPS 用户数据边界。地图源按 worldKey 保存，不进入应用资源。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
export 'gps_store_stub.dart'
    if (dart.library.io) 'gps_store_io.dart'
    if (dart.library.js_interop) 'gps_store_web.dart';
