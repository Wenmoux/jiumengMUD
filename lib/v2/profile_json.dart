import 'protocol.dart';

Map<String, Object?> encodeMudServerProfile(MudServerProfile profile) => {
  'schemaVersion': profile.schemaVersion,
  'id': profile.id,
  'name': profile.name,
  'protocol': profile.protocol.name,
  'encoding': profile.encoding.name,
  'transport': profile.transport.name,
  'lineEnding': profile.lineEnding.name,
  'endpoint': profile.endpoint.toJson(),
  'commands': [for (final command in profile.commands) command.toJson()],
  if (profile.defaultCommandGroup != '常用指令')
    'defaultCommandGroup': profile.defaultCommandGroup,
  if (profile.commandGroups.isNotEmpty)
    'commandGroups': [
      for (final group in profile.commandGroups) group.toJson(),
    ],
  'parsers': [for (final parser in profile.parsers) _encodeParser(parser)],
  'panels': [for (final panel in profile.panels) _encodePanel(panel)],
  'automations': [
    for (final rule in profile.automations) _encodeAutomation(rule),
  ],
  'plugins': [for (final plugin in profile.plugins) _encodePlugin(plugin)],
  'viewMode': profile.viewMode.name,
  'terminalTheme': profile.terminalTheme.name,
  'layout': _encodeLayout(profile.layout),
  'workbench': _encodeWorkbench(profile.workbench),
  'connectCommands': profile.connectCommands,
  'zjMappings': {
    for (final entry in profile.zjMappings.entries)
      entry.key: entry.value.toJson(),
  },
  'metadata': profile.metadata,
};

Map<String, Object?> _encodeParser(MudParserRule rule) => {
  'id': rule.id,
  'kind': rule.kind.name,
  if (rule.pattern != null) 'pattern': rule.pattern,
  if (rule.rowPattern != null) 'rowPattern': rule.rowPattern,
  'fields': {
    for (final entry in rule.fields.entries)
      entry.key: _encodeFieldRule(entry.value),
  },
  'caseSensitive': rule.caseSensitive,
  'metadata': rule.metadata,
  if (rule.requirePattern != null) 'requirePattern': rule.requirePattern,
  if (rule.emptyPattern != null) 'emptyPattern': rule.emptyPattern,
  'replace': rule.replace,
  'priority': rule.priority,
  if (rule.presentation != 'native') 'presentation': rule.presentation,
  if (rule.popup.isNotEmpty) 'popup': rule.popup,
};

Map<String, Object?> _encodeFieldRule(MudFieldRule rule) => {
  'pattern': rule.pattern,
  'group': rule.group,
  if (rule.transform != null) 'transform': rule.transform,
  if (rule.label != null) 'label': rule.label,
};

Map<String, Object?> _encodePanel(MudPanelDefinition panel) => {
  'id': panel.id,
  'title': panel.title,
  'kind': panel.kind,
  'region': panel.region,
  if (panel.fields.isNotEmpty)
    'fields': [
      for (final field in panel.fields)
        {
          'key': field.key,
          'label': field.label,
          if (field.format != null) 'format': field.format,
          if (field.maxKey != null) 'maxKey': field.maxKey,
          'kind': field.kind,
          if (field.color != null) 'color': field.color,
          'visible': field.visible,
        },
    ],
  'columns': panel.columns,
  'maxItems': panel.maxItems,
  'visible': panel.visible,
  'order': panel.order,
};

Map<String, Object?> _encodeAutomation(MudAutomationRule rule) => {
  'id': rule.id,
  'name': rule.name,
  'kind': rule.kind.name,
  if (rule.pattern != null) 'pattern': rule.pattern,
  if (rule.command != null) 'command': rule.command,
  'commands': rule.commands,
  'enabled': rule.enabled,
  'cooldownMs': rule.cooldownMs,
  'stopPropagation': rule.stopPropagation,
  'intervalMs': rule.intervalMs,
  'runOnStart': rule.runOnStart,
};

Map<String, Object?> _encodePlugin(MudPluginDefinition plugin) => {
  'id': plugin.id,
  'name': plugin.name,
  'language': plugin.language.name,
  if (plugin.source != null) 'source': plugin.source,
  if (plugin.asset != null) 'asset': plugin.asset,
  'enabled': plugin.enabled,
  'entry': plugin.entry,
  if (plugin.cfg.isNotEmpty) 'cfg': plugin.cfg,
};

Map<String, Object?> _encodeLayout(MudLayoutDefinition layout) => {
  'leftPanelWidth': layout.leftPanelWidth,
  'rightPanelWidth': layout.rightPanelWidth,
  'showLeftPanel': layout.showLeftPanel,
  'showRightPanel': layout.showRightPanel,
  'showAttributes': layout.showAttributes,
  'showInventory': layout.showInventory,
  'showChat': layout.showChat,
  'showRoom': layout.showRoom,
  'showQuickCommands': layout.showQuickCommands,
};

Map<String, Object?> _encodeWorkbench(MudWorkbenchDefinition workbench) => {
  'labels': workbench.labels,
  'commands': workbench.commands,
  'topActions': [for (final action in workbench.topActions) action.toJson()],
  'chatChannels': [
    for (final channel in workbench.chatChannels)
      {
        'id': channel.id,
        'label': channel.label,
        'matches': channel.matches,
        if (channel.sendCommand != null) 'sendCommand': channel.sendCommand,
        'includeAll': channel.includeAll,
        'visible': channel.visible,
      },
  ],
  if (workbench.directions.isNotEmpty)
    'directions': [
      for (final direction in workbench.directions)
        {
          'id': direction.id,
          'label': direction.label,
          'command': direction.command,
          'matches': direction.matches,
          'order': direction.order,
          if (direction.dx != null) 'dx': direction.dx,
          if (direction.dy != null) 'dy': direction.dy,
          'visible': direction.visible,
        },
    ],
  'statusPanelId': workbench.statusPanelId,
  'playerNameKey': workbench.playerNameKey,
  'playerLevelKey': workbench.playerLevelKey,
  'playerTitleKey': workbench.playerTitleKey,
};
