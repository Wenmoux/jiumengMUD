// [INPUT]: 话题模板、当前人物的询问回显、带色编号清单与目标代号。
// [OUTPUT]: 按人名、连续序号、声明条数或悄声结语确认话题，绑定原始询问词。
// [POS]: ANSI 问答事实适配器；会话负责话题目录的请求身份。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import '../ansi_adapter_rules.dart';
import 'ansi_actor.dart';
import 'ansi_rendition.dart';

class AnsiInquiry {
  AnsiInquiry(this.queries);
  final AnsiActorQueries queries;
  late final _echo = RegExp(
    r'^你向\s*(.{1,80}?)\s*打听有关\s*[『「“"]' +
        RegExp.escape(queries.all) +
        r'[』」”"]\s*的消息[。.]\s*',
  );
  static final _header = RegExp(
    r'^你可以向\s*([^：:]{1,80}?)\s*打听的小道消息共有\s*(\d{1,2})\s*条\s*[，,]\s*具体如下\s*[：:]\s*',
  );
  static final _whisper = RegExp(
    r'^([^：:\r\n]{1,80}?)\s*(?:在你(?:的)?耳边|对你)\s*(?:悄声|小声)(?:地)?说(?:道)?\s*[：:]\s*有关于\s*[：:]?\s*',
  );
  static final _closing = RegExp(r'这些事情\s*[，,]\s*你若想知道的话可以问我\s*[！!。.]?\s*$');
  static final _leadingPrompt = RegExp(r'^(?:>\s*)+');
  bool awaitingBody(String? command, String source) {
    if (command == null || queries.question(command)?[2] != queries.all) {
      return false;
    }
    final plain = AnsiRendition.text(source).trim();
    return plain.isEmpty || _echo.firstMatch(plain)?.end == plain.length;
  }

  static final _numbered = RegExp(r'第\s*([0-9一二三四五六七八九十]+)\s*条\s*[：:]\s*');

  static final _topic = RegExp(r'^[A-Za-z0-9_\-\u3400-\u9fff]{1,120}$');
  static const _labels = {
    'name': '姓名',
    'here': '此地',
    'rumor': '传闻',
    'rumors': '传闻',
    'gift': '礼物',
    'liwu': '礼物',
    'work': '工作',
    'join': '入门',
    'family': '门派',
    'master': '师父',
    'help': '求助',
    'skill': '武艺',
    'skills': '武艺',
    'quest': '任务',
  };

  static int? _ordinal(String value) {
    final number = int.tryParse(value);
    if (number != null) return number;
    const digits = '零一二三四五六七八九';
    if (value.length == 1 && digits.contains(value)) {
      return digits.indexOf(value);
    }
    final tens = RegExp(r'^([一二三四五六七八九]?)十([一二三四五六七八九]?)$').firstMatch(value);
    return tens == null
        ? null
        : (tens[1]!.isEmpty ? 1 : digits.indexOf(tens[1]!)) * 10 +
              (tens[2]!.isEmpty ? 0 : digits.indexOf(tens[2]!));
  }

  List<String> topics(String target, String source) {
    final plain = AnsiRendition.text(source);
    if (!AnsiActor.validTarget(target) ||
        RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(plain)) {
      return [];
    }
    final rows = <String>[];
    String? speaker;
    for (final line in plain.split('\n')) {
      var row = line.trim().replaceFirst(_leadingPrompt, '');
      final echo = _echo.firstMatch(row);
      if (echo != null) {
        if (speaker != null) return [];
        speaker = echo[1]!.trim();
        row = row.substring(echo.end);
      }
      if (row.isNotEmpty) rows.add(row);
    }
    final found = <String>{};
    final start = rows.indexWhere(
      (row) => _header.hasMatch(row) || _whisper.hasMatch(row),
    );
    if (start >= 0) {
      final counted = _header.firstMatch(rows[start]);
      final header = counted ?? _whisper.firstMatch(rows[start])!;
      if (speaker != null && speaker != header[1]!.trim()) return [];
      final count = counted == null ? null : int.parse(counted[2]!);
      if (count != null && (count < 1 || count > 80)) return [];
      var closed = false;
      var index = 0;
      for (var at = start; at < rows.length; at++) {
        var row = at == start ? rows[at].substring(header.end) : rows[at];
        if (_header.hasMatch(row) || _whisper.hasMatch(row)) return [];
        if (closed || index == count) {
          if (_numbered.hasMatch(row)) return [];
          continue;
        }
        final end = count == null ? _closing.firstMatch(row) : null;
        if (end != null) {
          row = row.substring(0, end.start).trim();
          closed = true;
        }
        if (row.isEmpty) continue;
        var marker = _numbered.matchAsPrefix(row);
        if (marker == null) return [];
        while (marker != null) {
          if (++index > (count ?? 80) || _ordinal(marker[1]!) != index) {
            return [];
          }
          final next = _numbered.allMatches(row, marker.end).firstOrNull;
          final topic = row.substring(marker.end, next?.start).trim();
          if (!_topic.hasMatch(topic)) return [];
          found.add(topic);
          marker = next;
        }
      }
      if (count == null ? !closed : index != count) return [];
    } else {
      for (final row in rows) {
        final list = RegExp(
          r'(?:你可以向我打听有关|可询问(?:的话题)?[：:]|可以打听的话题[：:])(.+?)(?:的内容[！!。]|$)',
        ).firstMatch(row);
        if (list != null) {
          found.addAll(list[1]!.split(RegExp(r'[、，,]')).map((s) => s.trim()));
        }
        if (RegExp(r'例如|比如|示例|不要|不能|禁止|不可').hasMatch(row)) continue;
        final explicit = RegExp(
          '(?:^|[（(「『“])(?:[^()]*?用\\s*)?'
          '${RegExp.escape(queries.ask(target, ''))}([A-Za-z0-9_\\-\\u3400-\\u9fff]{1,120})(?:[）)」』”]|\\s*\$)',
        ).allMatches(row);
        for (final match in explicit) {
          found.add(match[1]!);
        }
      }
    }
    return found
        .where(
          (s) =>
              _topic.hasMatch(s) &&
              s != queries.all &&
              !const {'目录', '问题', '全部话题'}.contains(s),
        )
        .take(80)
        .toList();
  }

  List<GameEvent>? events(String command, String source) {
    final query = queries.question(command);
    if (query == null || !AnsiActor.validTarget(query[1]!)) return null;
    final target = query[1]!;
    final all = query[2] == queries.all;
    final title = all ? '询问话题' : '询问 · ${query[2]}';
    final list = all ? topics(target, source) : const <String>[];
    GameAction action(String key, String label, String command) => GameAction(
      key: key,
      label: label,
      command: command,
      operation: CatalogOperation(
        label: label,
        commandTemplate: command,
        opensCatalog: true,
      ),
    );
    final primary = [
      for (final topic in list)
        action(topic, _labels[topic] ?? topic, queries.ask(target, topic)),
    ];
    final secondary = [
      action('all', all ? '刷新话题' : '返回话题', queries.ask(target, queries.all)),
      GameAction(
        key: 'manual',
        label: '手动询问',
        command: '',
        operation: CatalogOperation(
          label: '手动询问',
          commandTemplate: queries.ask(target, '{话题}'),
          opensCatalog: true,
          parameters: [CatalogParameter(name: '话题')],
        ),
      ),
      action('back', '返回人物', 'look $target'),
    ];
    final catalog = CatalogSnapshot(
      title: title,
      raw: source,
      entries: [
        for (final topic in list)
          CatalogEntry(name: _labels[topic] ?? topic, id: topic, type: '问答话题'),
      ],
      operations: [
        for (final a in [...primary, ...secondary]) a.operation!,
      ],
    );
    return [
      GameEvent(
        EventKind.panel,
        '$title\n$source',
        panelPart: PanelPart.body,
        catalog: catalog,
      ),
      GameEvent(
        EventKind.panel,
        '',
        columns: 3,
        panelPart: PanelPart.primaryActions,
        actions: primary,
      ),
      GameEvent(
        EventKind.panel,
        '',
        columns: 3,
        panelPart: PanelPart.secondaryActions,
        actions: secondary,
      ),
    ];
  }
}
