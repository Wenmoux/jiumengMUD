/*
 * [INPUT]: 区服编号与 MudRobotPlan 方案列表。
 * [OUTPUT]: 平台相关的机器人方案持久化入口。
 * [POS]: 机器人编辑数据的本地存储边界，不保存运行中的阶段状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
export 'robot_store_stub.dart'
    if (dart.library.io) 'robot_store_io.dart'
    if (dart.library.js_interop) 'robot_store_web.dart';
