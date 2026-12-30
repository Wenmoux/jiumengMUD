/*
 * [INPUT]: MudServerProfile 及其协议、面板、自动化和插件配置。
 * [OUTPUT]: 区服配置的错误、警告与可读校验报告。
 * [POS]: 用户区服 JSON 的静态校验边界，独立于连接和界面层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'protocol.dart';
import 'regex.dart';

enum MudProfileIssueSeverity { error, warning }

class MudProfileIssue {
  const MudProfileIssue({
    required this.path,
    required this.message,
    this.severity = MudProfileIssueSeverity.error,
  });

  final String path;
  final String message;
  final MudProfileIssueSeverity severity;

  String get severityLabel => switch (severity) {
    MudProfileIssueSeverity.error => '错误',
    MudProfileIssueSeverity.warning => '提示',
  };
}

class MudProfileValidationResult {
  const MudProfileValidationResult(this.issues);

  final List<MudProfileIssue> issues;

  bool get isValid =>
      !issues.any((issue) => issue.severity == MudProfileIssueSeverity.error);

  int get errorCount => issues
      .where((issue) => issue.severity == MudProfileIssueSeverity.error)
      .length;

  int get warningCount => issues
      .where((issue) => issue.severity == MudProfileIssueSeverity.warning)
      .length;

  String format() {
    if (issues.isEmpty) return '配置校验通过，没有发现结构问题。';
    final lines = <String>[
      '配置校验${isValid ? '通过' : '未通过'} · 错误 $errorCount · 提示 $warningCount',
    ];
    for (final issue in issues) {
      lines.add('[${issue.severityLabel}] ${issue.path} · ${issue.message}');
    }
    return lines.join('\n');
  }
}

MudProfileValidationResult validateMudServerProfile(MudServerProfile profile) {
  final issues = <MudProfileIssue>[];
  final commandIds = <String>{};
  final commandTexts = <String>{};
  final parserIds = <String>{};
  final automationIds = <String>{};
  final pluginIds = <String>{};
  final commandGroupIds = <String>{};
  final commandGroupLabels = <String>{};

  void error(String path, String message) {
    issues.add(MudProfileIssue(path: path, message: message));
  }

  void warning(String path, String message) {
    issues.add(
      MudProfileIssue(
        path: path,
        message: message,
        severity: MudProfileIssueSeverity.warning,
      ),
    );
  }

  void checkPattern(String path, String? pattern) {
    if (pattern == null || pattern.isEmpty) return;
    try {
      compileMudRegExp(pattern, multiLine: true);
    } on FormatException catch (exception) {
      error(path, '正则无效：${exception.message}');
    }
  }

  void checkUnique(
    String path,
    String value,
    Set<String> seen,
    String duplicateMessage,
  ) {
    if (value.isEmpty) {
      error(path, '编号不能为空');
      return;
    }
    if (!seen.add(value)) error(path, duplicateMessage);
  }

  if (profile.schemaVersion < mudServerProfileSchemaVersion) {
    warning(
      'schemaVersion',
      '配置来自旧版本，将按兼容规则读取并在保存时升级',
    );
  }
  if (profile.schemaVersion > mudServerProfileSchemaVersion) {
    error(
      'schemaVersion',
      '配置版本 ${profile.schemaVersion} 高于客户端支持的版本 $mudServerProfileSchemaVersion',
    );
  }

  if (profile.id.trim().isEmpty) error('id', '区服编号不能为空');
  if (profile.name.trim().isEmpty) error('name', '区服名称不能为空');
  final endpointDeferred = profile.metadata['endpointRequired'] == true;
  if (profile.transport == MudTransportKind.tcp &&
      profile.endpoint.host.trim().isEmpty) {
    endpointDeferred
        ? warning('endpoint.host', '这是待填写模板，连接前需要填写服务器地址')
        : error('endpoint.host', 'TCP 配置必须填写服务器地址');
  }
  if (profile.transport == MudTransportKind.tcp && profile.endpoint.port <= 0) {
    endpointDeferred
        ? warning('endpoint.port', '这是待填写模板，连接前需要填写有效端口')
        : error('endpoint.port', 'TCP 配置必须填写有效端口');
  }
  if (profile.transport == MudTransportKind.websocket &&
      profile.endpoint.host.trim().isEmpty) {
    endpointDeferred
        ? warning('endpoint.host', '这是待填写模板，连接前需要填写服务器地址')
        : error('endpoint.host', 'WebSocket 配置必须填写服务器地址');
  }
  if (profile.transport == MudTransportKind.websocket &&
      profile.endpoint.port <= 0) {
    endpointDeferred
        ? warning('endpoint.port', '这是待填写模板，连接前需要填写有效端口')
        : error('endpoint.port', 'WebSocket 配置必须填写有效端口');
  }
  if (profile.protocol == MudProtocol.auto) {
    warning('protocol', '自动协议会依赖帧内容识别，建议明确填写 ansi、zj 或 gmcp');
  }

  for (var index = 0; index < profile.commandGroups.length; index++) {
    final group = profile.commandGroups[index];
    final path = 'commandGroups[$index]';
    checkUnique('$path.id', group.id.trim(), commandGroupIds, '命令分组编号重复');
    if (group.label.trim().isEmpty) error('$path.label', '命令分组名称不能为空');
    if (!commandGroupLabels.add(group.label.trim())) {
      warning('$path.label', '命令分组名称重复，界面会合并同名分组');
    }
  }

  for (var index = 0; index < profile.commands.length; index++) {
    final command = profile.commands[index];
    final path = 'commands[$index]';
    checkUnique('$path.id', command.id.trim(), commandIds, '快捷命令编号重复');
    if (command.command.trim().isEmpty) error('$path.command', '发送命令不能为空');
    if (command.command.trim().isNotEmpty &&
        !commandTexts.add(command.command.trim())) {
      warning('$path.command', '发送命令重复，界面会合并部分相同按钮');
    }
    if (command.label.trim().isEmpty) warning('$path.label', '按钮文案为空');
  }

  for (var index = 0; index < profile.parsers.length; index++) {
    final parser = profile.parsers[index];
    final path = 'parsers[$index]';
    checkUnique('$path.id', parser.id.trim(), parserIds, '文本规则编号重复');
    if (parser.pattern == null && parser.rowPattern == null) {
      warning(path, '规则没有 pattern 或 rowPattern，不会匹配文本');
    }
    checkPattern('$path.pattern', parser.pattern);
    checkPattern('$path.rowPattern', parser.rowPattern);
    checkPattern('$path.requirePattern', parser.requirePattern);
    checkPattern('$path.emptyPattern', parser.emptyPattern);
    if (!const {'native', 'panel', 'popup'}.contains(parser.presentation)) {
      error('$path.presentation', '必须是 native、panel 或 popup');
    }
    for (final entry in parser.fields.entries) {
      checkPattern('$path.fields.${entry.key}.pattern', entry.value.pattern);
      if (entry.value.group < 0) {
        error('$path.fields.${entry.key}.group', '捕获组编号不能小于 0');
      }
    }
  }

  for (final entry in profile.zjMappings.entries) {
    final path = 'zjMappings.${entry.key}';
    if (!RegExp(r'^\d{3}$').hasMatch(entry.key.trim())) {
      warning(path, 'ZJ 编号通常使用三位数字');
    }
    final mapping = entry.value;
    if (mapping.parser.trim().isEmpty) error('$path.parser', '解析器类型不能为空');
    if (mapping.separator.isEmpty) error('$path.separator', '分隔符不能为空');
    if (mapping.actionSeparator.isEmpty &&
        (mapping.parser == 'popup' || mapping.parser == 'dialog')) {
      error('$path.actionSeparator', '弹窗动作分隔符不能为空');
    }
    checkPattern('$path.separator', mapping.separator);
    checkPattern('$path.bodyPrefixPattern', mapping.bodyPrefixPattern);
    for (final field in mapping.fields.entries) {
      checkPattern('$path.fields.${field.key}.pattern', field.value.pattern);
      if (field.value.group < 0) {
        error('$path.fields.${field.key}.group', '捕获组编号不能小于 0');
      }
    }
  }

  final panelIds = <String>{};
  for (var index = 0; index < profile.panels.length; index++) {
    final panel = profile.panels[index];
    final path = 'panels[$index]';
    checkUnique('$path.id', panel.id.trim(), panelIds, '面板编号重复');
    final fieldKeys = <String>{};
    for (var fieldIndex = 0; fieldIndex < panel.fields.length; fieldIndex++) {
      final field = panel.fields[fieldIndex];
      final fieldPath = '$path.fields[$fieldIndex]';
      checkUnique('$fieldPath.key', field.key.trim(), fieldKeys, '面板字段编号重复');
      if (field.label.trim().isEmpty) warning('$fieldPath.label', '字段文案为空');
      if (field.maxKey != null && field.maxKey!.trim().isEmpty) {
        warning('$fieldPath.maxKey', '最大值字段为空');
      }
    }
  }

  final channelIds = <String>{};
  for (var index = 0; index < profile.workbench.chatChannels.length; index++) {
    final channel = profile.workbench.chatChannels[index];
    checkUnique(
      'workbench.chatChannels[$index].id',
      channel.id.trim(),
      channelIds,
      '聊天频道编号重复',
    );
    if (channel.label.trim().isEmpty) {
      warning('workbench.chatChannels[$index].label', '聊天频道文案为空');
    }
  }

  final directionIds = <String>{};
  final directionCommands = <String>{};
  for (var index = 0; index < profile.workbench.directions.length; index++) {
    final direction = profile.workbench.directions[index];
    final path = 'workbench.directions[$index]';
    checkUnique('$path.id', direction.id.trim(), directionIds, '方向编号重复');
    if (direction.command.trim().isEmpty) error('$path.command', '方向命令不能为空');
    if (direction.command.trim().isNotEmpty &&
        !directionCommands.add(direction.command.trim())) {
      error('$path.command', '方向命令重复');
    }
    if ((direction.dx == null) != (direction.dy == null)) {
      warning(path, '方向坐标需要同时填写 dx 和 dy');
    }
  }

  for (var index = 0; index < profile.automations.length; index++) {
    final rule = profile.automations[index];
    final path = 'automations[$index]';
    checkUnique('$path.id', rule.id.trim(), automationIds, '自动化编号重复');
    checkPattern('$path.pattern', rule.pattern);
    if (rule.kind == MudAutomationKind.trigger &&
        (rule.pattern == null || rule.pattern!.isEmpty)) {
      warning(path, '触发器没有 pattern，不会命中服务端文本');
    }
    if (rule.kind != MudAutomationKind.timer &&
        rule.command == null &&
        rule.commands.isEmpty) {
      warning(path, '自动化没有可执行命令');
    }
    if (rule.kind == MudAutomationKind.timer && rule.intervalMs <= 0) {
      error('$path.intervalMs', '定时器间隔必须大于 0');
    }
  }

  for (var index = 0; index < profile.plugins.length; index++) {
    final plugin = profile.plugins[index];
    final path = 'plugins[$index]';
    checkUnique('$path.id', plugin.id.trim(), pluginIds, '插件编号重复');
    if ((plugin.source == null || plugin.source!.trim().isEmpty) &&
        (plugin.asset == null || plugin.asset!.trim().isEmpty)) {
      warning(path, '插件没有 source 或 asset，加载时会失败');
    }
  }

  return MudProfileValidationResult(List.unmodifiable(issues));
}
