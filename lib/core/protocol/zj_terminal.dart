// [INPUT]: ZJ 场景、菜单、确认、背包事件与会话已解析的属性。
// [OUTPUT]: 只含正文、换行和 ANSI 字色的终端记录，以及按列宽折行的表格。
// [POS]: 复用会话事件生成阅读文本，发令和交互由原始事件负责。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import 'ansi_protocol.dart' show AnsiTerminalBuffer;
import 'ansi_rendition.dart';
import 'ansi_room.dart' show ansiDirectionLabels;
import 'game_protocol.dart' show parseStatus;

const _reset = '\x1b[0m';
const _divider = '\x1b[90m │ $_reset';
const _rule = '\x1b[90m──────────────$_reset';
final _hex = RegExp(r'^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');
final _customColor = RegExp(r'\x1b#zdy\$#?([0-9a-fA-F]{6})m');
final _bareColor = RegExp(r'(?<!\x1b)\[(?:0|3[0-79]|9[0-7])m');
final _layout = RegExp(r'^\$\d+(?:,\d+)*#');
final _breaks = RegExp(r'[ \t]*\n[ \t]*');
final _fieldSeparator = RegExp(r'\$(?:br|zj|z2)#');

String _ink(String code, String text) => '\x1b[${code}m$text$_reset';

String _statusInk(String color) {
  final raw = _hex.firstMatch(color)?.group(1);
  if (raw != null) {
    final rgb = int.parse(
      raw.length == 3 ? raw.split('').map((c) => '$c$c').join() : raw,
      radix: 16,
    );
    return '38;2;${rgb >> 16 & 255};${rgb >> 8 & 255};${rgb & 255}';
  }
  return switch (color) {
    '红' || '红色' => '31',
    '绿' || '绿色' => '32',
    '黄' || '黄色' => '33',
    '蓝' || '蓝色' => '34',
    '紫' || '紫色' => '35',
    '青' || '青色' => '36',
    _ => '39',
  };
}

// 去掉链接目标、字号及定位标记。合并的 SGR 按顺序解释，保留服务端换行和地图缩进。
String zjTerminalLabel(String source) {
  if (!source.contains('\x1b') &&
      !source.contains('[') &&
      !source.contains('#')) {
    return source;
  }
  if (source.contains(r'#zdy$')) {
    source = source.replaceAllMapped(_customColor, (m) => '#${m[1]}m');
  }
  final text = normalizeGameColors(source)
      .replaceAllMapped(_bareColor, (m) => '\x1b${m[0]}')
      .replaceAll(_fieldSeparator, '\n');
  if (!text.contains('\x1b')) return text;
  final style = AnsiRendition();
  return text.replaceAllMapped(gameTextControl, (match) {
    final sgr = (match as RegExpMatch).namedGroup('sgr');
    if (sgr == null) return '';
    style.apply(sgr);
    final escape = style.escape;
    return escape.isEmpty ? '\x1b[0m' : escape;
  });
}

int _cellWidth(String text) =>
    AnsiRendition.text(text).runes
        .fold<int>(0, (sum, rune) => sum + AnsiTerminalBuffer.cellWidth(rune));

// 只折叠由终端生成的列，保留正文和服务端绘制的线框。
String wrapTerminalColumns(String text, int columns) {
  if (!text.contains(_divider)) return text;
  return text
      .split('\n')
      .map((line) {
        final result = StringBuffer();
        var used = 0;
        for (final cell in line.split(_divider)) {
          final width = _cellWidth(cell);
          if (used != 0 && used + 3 + width > columns) {
            result.writeln();
            used = 0;
          }
          if (used != 0) {
            result.write(_divider);
            used += 3;
          }
          result.write(cell);
          used += width;
        }
        return result.toString();
      })
      .join('\n');
}

String _labels(Iterable<String> labels, int columns) {
  final rows = <String>[];
  final row = <String>[];
  for (final label in labels) {
    row.add(label);
    if (row.length == columns) {
      rows.add(row.join(_divider));
      row.clear();
    }
  }
  if (row.isNotEmpty) rows.add(row.join(_divider));
  return rows.join('\n');
}

String _menuLabel(GameAction item, {int nameWidth = 0}) {
  final name = item.label.replaceAll(r'$br#', '\n').trim();
  final subtitle = item.subtitle;
  final label = _ink(
    '36',
    name.replaceFirstMapped(_breaks, (match) {
      final width = _cellWidth(visibleText(name.substring(0, match.start)));
      return ' ' * (2 + (nameWidth - width).clamp(0, 16));
    }),
  );
  return subtitle == null || subtitle.isEmpty
      ? label
      : '$label  $subtitle$_reset';
}

String _menu(GameEvent event) {
  final rows = <String>[];
  final compact = <String>[];
  final primary =
      event.panelPart == PanelPart.primaryActions ||
      event.panelPart == PanelPart.inventoryCategories;
  var nameWidth = 0;
  if (!primary) {
    for (final item in event.actions) {
      final end = item.label.indexOf('\n');
      if (end < 0) continue;
      final width = _cellWidth(
        visibleText(item.label.substring(0, end)).trim(),
      );
      if (width <= 16 && width > nameWidth) nameWidth = width;
    }
  }
  void flush() {
    if (compact.isEmpty) return;
    rows.add(_labels(compact, primary ? 4 : event.columns ?? 3));
    compact.clear();
  }

  for (final item in event.actions) {
    if (!primary && (item.label.contains('\n') || item.subtitle != null)) {
      flush();
      rows.add(_menuLabel(item, nameWidth: nameWidth));
    } else {
      compact.add(_menuLabel(item));
    }
  }
  flush();
  return rows.join('\n');
}

String _sceneActions(GameEvent event) {
  final exits = <String>[];
  final actions = <String>[];
  for (final item in event.actions) {
    final direction = ansiDirectionLabels[item.key];
    if (direction == null) {
      actions.add(_menuLabel(item));
    } else {
      exits.add('${_ink('33', direction)} · ${item.label}$_reset');
    }
  }
  return [
    if (exits.isNotEmpty) '出口  ${_labels(exits, 3)}',
    if (actions.isNotEmpty) '可用  ${_labels(actions, 4)}',
  ].join('\n');
}

String _panel(GameEvent event) {
  if (event.inventory case final items?) {
    return [
      _ink('33', '行囊  ·  ${items.length} 项'),
      _rule,
      for (final item in items)
        '${_ink('36', item.name)}${item.count == null ? '' : ' × ${item.count}'}  ${item.category}',
    ].join('\n');
  }
  if (event.confirmation case final question?) return question.prompt;
  if (event.panelPart == PanelPart.inputTemplate) {
    return event.text.split(r'$zj#').first;
  }
  if (event.actions.isNotEmpty) return _menu(event);
  final body = event.text.replaceFirst(_layout, '').replaceAll(r'$br#', '\n');
  if (body.isEmpty) return '';
  if (event.panelPart == PanelPart.body &&
      !body.contains('──') &&
      !body.contains('━━')) {
    final end = body.indexOf('\n');
    final title = end < 0 ? body : body.substring(0, end);
    final rest = end < 0 ? '' : body.substring(end);
    if (title.trim().isEmpty || title.length > 96) return body;
    return '${_ink('33', title)}\n$_rule$rest';
  }
  return body;
}

String zjTerminalText(GameEvent event, {List<CharacterValue>? fields}) {
  final text = switch (event.kind) {
    EventKind.room =>
      event.text.isEmpty ? '' : _ink('33', '── ${event.text}\x1b[33m ──'),
    EventKind.exits => _sceneActions(event),
    EventKind.objects =>
      event.actions.isEmpty
          ? ''
          : '此地  ${_labels(event.actions.map((a) => _ink('32', a.label)), 4)}',
    EventKind.shortcuts ||
    EventKind.titleActions => _labels(event.actions.map(_menuLabel), 5),
    EventKind.status => _labels([
      for (final field in fields ?? parseStatus(event.text))
        if (field.name != '·八区状态')
          '${field.name} ${_ink(_statusInk(field.color), field.value)}',
    ], 3),
    EventKind.panel ||
    EventKind.equipment ||
    EventKind.meridians => _panel(event),
    EventKind.notice => event.text.isEmpty ? '' : _ink('33', event.text),
    EventKind.text ||
    EventKind.combat ||
    EventKind.description ||
    EventKind.map => event.text,
    EventKind.chat ||
    EventKind.control ||
    EventKind.requestCommand ||
    EventKind.objectVitals ||
    EventKind.removeObject ||
    EventKind.clearExits ||
    EventKind.removeExit => '',
  };
  return zjTerminalLabel(text);
}
