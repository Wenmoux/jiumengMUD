// [INPUT]: 主动任务查询的完整 ANSI 正文与命令。
// [OUTPUT]: 本人任务事实或公共使命榜编号，保留原文。
// [POS]: 任务文本接入共享目录，状态只属于本次查询。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_rendition.dart';

class AnsiTasks {
  static const _idleNames = {
    'automieyao status': '自动灭妖',
    'autoshoucheng status': '自动守城',
    'autodajiu status': '自动搭救',
    'autonewtask status': '自动newtask任务',
    'autolijing status': '自动李靖任务',
    'autotask status': '自动寻宝',
  };
  static String? titleOf(String order) => switch (order) {
    'ctask' || 'kquest' || 'qkills' || 'quest' => '当前任务',
    'task' => '使命榜',
    _ => _idleNames[order],
  };

  static final _quest = RegExp(
    r'^你(?:现在|当前)的(?:灭妖)?任务(?:是[：:]?|[：:])(.{1,200}?)[。.]?$',
  );
  static const _number = r'[零〇一二三四五六七八九十百千万两\d]{1,12}';
  static final _listRow = RegExp(
    '^([^：:]{1,30})[：:]第($_number)个妖「([^「」]{1,80})」(没有完成|已经完成)[。.]?\$',
  );
  static final _progress = RegExp(
    '^第(?:个(\\d{1,12})|($_number)个)妖\\s+(没有完成|已经完成)[。.]?\$',
  );
  static final _boardRow = RegExp(
    r'^([^（）]{1,101})（([A-Za-z][A-Za-z0-9_-]*(?: [A-Za-z0-9_-]+){0,3})）(?:\s*【\s*(已完成)\s*】)?$',
  );

  static List<CatalogEntry> read(String order, String source) {
    final lines = source
        .split('\n')
        .map((line) => AnsiRendition.text(line).trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isEmpty || lines.length > 100) return const [];
    if (order == 'task') {
      if (lines.last == '[输入时暂存讯息]') lines.removeLast();
      if (lines.length < 4 ||
          !RegExp(r'^[※＊*][^※＊*]{1,40}(?:使命榜|任务榜)[※＊*]$')
              .hasMatch(lines.first) ||
          !RegExp(r'^[━─═]{8,}$').hasMatch(lines[1]) ||
          lines.last != lines[1]) {
        return const [];
      }
      final entries = <CatalogEntry>[];
      final ids = <String>{};
      for (final raw in lines.skip(2).take(lines.length - 3)) {
        final row = _boardRow.firstMatch(raw);
        if (row == null || !ids.add(row[2]!.toLowerCase())) return const [];
        entries.add(
          CatalogEntry(
            name: row[1]!,
            id: row[2],
            type: '公共使命榜',
            status: row[3] ?? '尚待寻回',
            detail: raw,
          ),
        );
      }
      return entries;
    }
    final idle = _idleNames[order];
    if (idle != null) {
      if (lines.length != 1 || !lines.single.startsWith(idle)) return const [];
      final state = lines.single.substring(idle.length);
      if (!RegExp(r'^(?:未运行中|未启动|未在运行)[。.]?$').hasMatch(state)) return const [];
      return [
        CatalogEntry(
          name: idle,
          type: '本人任务',
          status: state,
          detail: lines.single,
        ),
      ];
    }
    if (lines.length == 1 &&
        RegExp(r'^你(?:现在|目前)?没有(?:灭妖)?任务(?:在身)?[。.]?$')
            .hasMatch(lines.single)) {
      return [
        CatalogEntry(
          name: '当前任务',
          type: '本人任务',
          status: '无任务',
          detail: lines.single,
        ),
      ];
    }
    if (RegExp(r'^你当前的灭妖任务[：:]$').hasMatch(lines.first)) {
      final entries = <CatalogEntry>[];
      for (final raw in lines.skip(1)) {
        final row = _listRow.firstMatch(raw);
        if (row == null) return const [];
        entries.add(
          CatalogEntry(
            name: row[3]!,
            type: '本人任务',
            status: row[4]!,
            detail: raw,
          ),
        );
      }
      return entries;
    }
    final quest = _quest.firstMatch(lines.first);
    if (quest == null) return const [];
    var state = '进行中';
    for (final line in lines.skip(1)) {
      if (RegExp(r'^(?:难度|要点)[：:]\s*\S').hasMatch(line)) continue;
      final progress = _progress.firstMatch(line);
      if (progress == null) return const [];
      state = progress[3]!;
    }
    return [
      CatalogEntry(
        name: quest[1]!,
        type: '本人任务',
        status: state,
        detail: source,
      ),
    ];
  }
}
