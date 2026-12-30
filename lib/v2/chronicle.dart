/*
 * [INPUT]: 会话运行事件、命令记录与自然日时间范围。
 * [OUTPUT]: 可持久化的旧梦行迹统计、今日/本周/年度/生涯汇总。
 * [POS]: V2 运行统计边界，不保存账号口令和聊天正文。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
export 'chronicle_common.dart';
export 'chronicle_store_stub.dart'
    if (dart.library.io) 'chronicle_store_io.dart';
