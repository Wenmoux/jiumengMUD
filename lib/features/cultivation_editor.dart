// [INPUT]: CultivationController、GameSession 自动化方案库与 file_selector 文件选取。
// [OUTPUT]: 宋韵墨玉单格「设」配置弹窗与「形象/盘面」门派自定弹窗。
// [POS]: 修行罗盘配置视图层；编辑完成提交给 CultivationController 持久化。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';

import '../core/automation_models.dart';
import '../core/session.dart';
import '../preferences/automation_storage.dart';
import 'cultivation_models.dart';
import 'cultivation_stage.dart';
import 'cultivation_wheel.dart';
import 'jianghu_ui.dart';

Future<void> showCultivationSectorEditor(
  BuildContext context, {
  required CultivationController controller,
  required int index,
  required bool reducedMotion,
}) async {
  final sectors = controller.config.activeSectors;
  if (index < 0 || index >= sectors.length) return;
  final current = sectors[index];
  final identity = controller.identity;
  final automationScope = controller.session.automationScope ?? 'demo';

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _CultivationSectorDialog(
      index: index,
      initial: current,
      sect: identity.sect,
      gender: identity.gender,
      customPoseFiles: controller.config.customPoseFiles,
      reducedMotion: reducedMotion,
      automationScope: automationScope,
      onSave: (updated) => controller.updateSector(index, updated),
    ),
  );
}

class _CultivationSectorDialog extends StatefulWidget {
  const _CultivationSectorDialog({
    required this.index,
    required this.initial,
    required this.sect,
    required this.gender,
    required this.customPoseFiles,
    required this.reducedMotion,
    required this.automationScope,
    required this.onSave,
  });

  final int index;
  final CultivationSector initial;
  final SectProfile sect;
  final String gender;
  final Map<String, String> customPoseFiles;
  final bool reducedMotion;
  final String automationScope;
  final ValueChanged<CultivationSector> onSave;

  @override
  State<_CultivationSectorDialog> createState() =>
      _CultivationSectorDialogState();
}

class _CultivationSectorDialogState extends State<_CultivationSectorDialog> {
  late final TextEditingController _label = TextEditingController(
    text: widget.initial.label,
  );
  late final TextEditingController _command = TextEditingController(
    text: widget.initial.command,
  );
  late final TextEditingController _stopCommand = TextEditingController(
    text: widget.initial.stopCommand,
  );

  late CultivationPose _pose = widget.initial.pose;
  late CultivationRunMode _mode = widget.initial.mode;
  late int _interval = widget.initial.intervalSeconds;
  late String? _automationId = widget.initial.automationId;
  late String? _accentHex = widget.initial.accentHex;
  List<AutomationRobot> _robots = const [];

  static const _swatches = <(String, String?)>[
    ('随皮肤', null),
    ('鎏金', '#D6B770'),
    ('朱砂', '#C94D41'),
    ('青玉', '#5FA392'),
    ('寒蓝', '#8CC7DE'),
  ];

  @override
  void initState() {
    super.initState();
    AutomationStorage(widget.automationScope)
        .read()
        .then((lib) {
          if (mounted) setState(() => _robots = lib.robots);
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _label.dispose();
    _command.dispose();
    _stopCommand.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gold = Jianghu.gold(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: DecoratedBox(
          decoration: Jianghu.panelDecoration(
            context,
            radius: 10,
            borderColor: gold.withValues(alpha: .65),
            borderWidth: 1.2,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Material(
              color: Colors.transparent,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Row(
                      spacing: 10,
                      children: [
                        InkSeal('设', size: 28),
                        Expanded(
                          child: Text(
                            '第 ${widget.index + 1} 格修行配置',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              fontFamilyFallback: Jianghu.serif,
                              color: gold,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(Icons.close, size: 18, color: gold),
                        ),
                      ],
                    ),
                    Row(
                      spacing: 12,
                      children: [
                        CultivationPortraitStage(
                          sect: widget.sect,
                          gender: widget.gender,
                          pose: _pose,
                          size: 74,
                          reducedMotion: widget.reducedMotion,
                          showVitalArcs: false,
                          customFilePath: widget.customPoseFiles[_pose.name],
                          accentColor: CultivationSector.parseHexColor(
                            _accentHex,
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _label,
                            maxLength: 2,
                            decoration: const InputDecoration(
                              labelText: '扇区字（1-2字）',
                              counterText: '',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          '绑定动作姿态',
                          style: TextStyle(
                            fontSize: 12,
                            color: Jianghu.muted(context),
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final pose in CultivationPose.values)
                              ChoiceChip(
                                label: Text(pose.label),
                                selected: _pose == pose,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => setState(() => _pose = pose),
                              ),
                          ],
                        ),
                      ],
                    ),
                    SegmentedButton<CultivationRunMode>(
                      segments: [
                        for (final mode in CultivationRunMode.values)
                          ButtonSegment(
                            value: mode,
                            label: Text(
                              mode.label,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (sel) =>
                          setState(() => _mode = sel.first),
                    ),
                    if (_mode == CultivationRunMode.automation) ...[
                      if (_robots.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: Jianghu.wellDecoration(context),
                          child: Text(
                            '当前账号暂无已保存的机器人方案，可先到「机枢 → 自动化」导入或创建。',
                            style: TextStyle(
                              fontSize: 12,
                              color: Jianghu.muted(context),
                            ),
                          ),
                        )
                      else
                        DropdownButtonFormField<String>(
                          initialValue:
                              _robots.any((r) => r.id == _automationId)
                              ? _automationId
                              : _robots.first.id,
                          decoration: const InputDecoration(
                            labelText: '选择绑定机器人',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final r in _robots)
                              DropdownMenuItem(
                                value: r.id,
                                child: Text(r.name),
                              ),
                          ],
                          onChanged: (v) => setState(() => _automationId = v),
                        ),
                    ] else ...[
                      TextField(
                        controller: _command,
                        decoration: const InputDecoration(
                          labelText: '区服指令（多条用 ; 分隔，留空只切动作）',
                          hintText: '如 dazuo 500 或 lian sword 50',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      if (_mode == CultivationRunMode.loop)
                        Row(
                          children: [
                            Text(
                              '循环间隔：$_interval 秒',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            Expanded(
                              child: Slider(
                                min: 2,
                                max: 120,
                                divisions: 59,
                                value: _interval.toDouble().clamp(2, 120),
                                onChanged: (v) =>
                                    setState(() => _interval = v.round()),
                              ),
                            ),
                          ],
                        ),
                    ],
                    TextField(
                      controller: _stopCommand,
                      decoration: const InputDecoration(
                        labelText: '收功停止指令（点「停」或切格时发送，可留空）',
                        hintText: '默认 halt',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '高亮色',
                          style: TextStyle(
                            fontSize: 12,
                            color: Jianghu.muted(context),
                          ),
                        ),
                        for (final (name, hex) in _swatches)
                          ChoiceChip(
                            label: Text(
                              name,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: _accentHex == hex,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _accentHex = hex),
                          ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () {
                            final lbl = _label.text.trim();
                            final robotId =
                                _mode == CultivationRunMode.automation
                                ? (_automationId ??
                                      (_robots.isNotEmpty
                                          ? _robots.first.id
                                          : null))
                                : widget.initial.automationId;
                            widget.onSave(
                              widget.initial.copyWith(
                                label: lbl.isEmpty ? widget.initial.label : lbl,
                                pose: _pose,
                                mode: _mode,
                                command: _command.text.trim(),
                                stopCommand: _stopCommand.text.trim(),
                                intervalSeconds: _interval,
                                automationId: robotId,
                                accentHex: _accentHex,
                              ),
                            );
                            Navigator.of(context).pop();
                          },
                          child: const Text('保存设置'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showCultivationProfileDialog(
  BuildContext context, {
  required CultivationController controller,
  required bool reducedMotion,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _CultivationProfileDialog(
      controller: controller,
      reducedMotion: reducedMotion,
    ),
  );
}

class _CultivationProfileDialog extends StatefulWidget {
  const _CultivationProfileDialog({
    required this.controller,
    required this.reducedMotion,
  });

  final CultivationController controller;
  final bool reducedMotion;

  @override
  State<_CultivationProfileDialog> createState() =>
      _CultivationProfileDialogState();
}

class _CultivationProfileDialogState extends State<_CultivationProfileDialog> {
  late CultivationConfig _draft = widget.controller.config;
  CultivationPose _previewPose = CultivationPose.meditate;

  Future<void> _pickCustomPose() async {
    const typeGroup = XTypeGroup(
      label: '立绘或动图',
      extensions: ['webp', 'gif', 'png', 'jpg', 'jpeg'],
    );
    final file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null || !mounted) return;
    final nextFiles = Map<String, String>.from(_draft.customPoseFiles)
      ..[_previewPose.name] = file.path;
    setState(() => _draft = _draft.copyWith(customPoseFiles: nextFiles));
  }

  @override
  Widget build(BuildContext context) {
    final gold = Jianghu.gold(context);
    final detected = SectProfile.detectFromStatus(
      widget.controller.session.statusValues,
    );
    final sect = _draft.overrideSect != null
        ? SectProfile.byId(_draft.overrideSect)
        : detected.sect;
    final gender = _draft.overrideGender ?? detected.gender;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: DecoratedBox(
          decoration: Jianghu.panelDecoration(
            context,
            radius: 10,
            borderColor: gold.withValues(alpha: .65),
            borderWidth: 1.2,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Material(
              color: Colors.transparent,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Row(
                      spacing: 10,
                      children: [
                        InkSeal('盘', size: 28),
                        Expanded(
                          child: Text(
                            '罗盘形象与规则设定',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              fontFamilyFallback: Jianghu.serif,
                              color: gold,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(Icons.close, size: 18, color: gold),
                        ),
                      ],
                    ),
                    Row(
                      spacing: 14,
                      children: [
                        CultivationPortraitStage(
                          sect: sect,
                          gender: gender,
                          pose: _previewPose,
                          size: 92,
                          reducedMotion: widget.reducedMotion,
                          showVitalArcs: _draft.showVitalArcs,
                          hpRatio: 0.85,
                          mpRatio: 0.70,
                          customFilePath:
                              _draft.customPoseFiles[_previewPose.name],
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              DropdownButtonFormField<String?>(
                                initialValue: _draft.overrideSect,
                                decoration: const InputDecoration(
                                  labelText: '门派立绘',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                items: [
                                  DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('自动识别（${detected.sect.name}）'),
                                  ),
                                  for (final item in SectProfile.all)
                                    DropdownMenuItem<String?>(
                                      value: item.id,
                                      child: Text(item.name),
                                    ),
                                ],
                                onChanged: (v) => setState(
                                  () =>
                                      _draft = _draft.copyWith(overrideSect: v),
                                ),
                              ),
                              DropdownButtonFormField<String?>(
                                initialValue: _draft.overrideGender,
                                decoration: const InputDecoration(
                                  labelText: '侠客性别',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                items: [
                                  DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text(
                                      '自动识别（${detected.gender == 'female' ? '女侠' : '男侠'}）',
                                    ),
                                  ),
                                  const DropdownMenuItem<String?>(
                                    value: 'male',
                                    child: Text('男侠'),
                                  ),
                                  const DropdownMenuItem<String?>(
                                    value: 'female',
                                    child: Text('女侠'),
                                  ),
                                ],
                                onChanged: (v) => setState(
                                  () => _draft = _draft.copyWith(
                                    overrideGender: v,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '预览/自定动作',
                          style: TextStyle(
                            fontSize: 12,
                            color: Jianghu.muted(context),
                          ),
                        ),
                        for (final pose in CultivationPose.values)
                          ChoiceChip(
                            label: Text(pose.label),
                            selected: _previewPose == pose,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                setState(() => _previewPose = pose),
                          ),
                      ],
                    ),
                    Row(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _pickCustomPose,
                          icon: const Icon(Icons.upload_file, size: 16),
                          label: Text('导入「${_previewPose.label}」动图/立绘'),
                        ),
                        if (_draft.customPoseFiles.containsKey(
                          _previewPose.name,
                        ))
                          TextButton(
                            onPressed: () {
                              final nextFiles = Map<String, String>.from(
                                _draft.customPoseFiles,
                              )..remove(_previewPose.name);
                              setState(
                                () => _draft = _draft.copyWith(
                                  customPoseFiles: nextFiles,
                                ),
                              );
                            },
                            child: const Text('恢复内置'),
                          ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          '盘面形态',
                          style: TextStyle(
                            fontSize: 12,
                            color: Jianghu.muted(context),
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final style in CultivationStyle.values)
                              ChoiceChip(
                                label: Text(style.label),
                                selected: _draft.style == style,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => setState(
                                  () => _draft = _draft.copyWith(style: style),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          '槽位数量',
                          style: TextStyle(
                            fontSize: 12,
                            color: Jianghu.muted(context),
                          ),
                        ),
                        SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 4, label: Text('四象 4格')),
                            ButtonSegment(value: 5, label: Text('五行 5格')),
                            ButtonSegment(value: 6, label: Text('六合 6格')),
                            ButtonSegment(value: 8, label: Text('八卦 8格')),
                          ],
                          selected: {_draft.sectorCount},
                          onSelectionChanged: (sel) => setState(
                            () => _draft = _draft.copyWith(
                              sectorCount: sel.first,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile.adaptive(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('遇敌自动切换战斗姿态'),
                      value: _draft.autoCombatPose,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(autoCombatPose: v),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('中心圆镜显示气血与内力弧'),
                      value: _draft.showVitalArcs,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(showVitalArcs: v),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('点击外环大字直接触发启/停'),
                      value: _draft.tapOuterToggles,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(tapOuterToggles: v),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () {
                            widget.controller.updateConfig(_draft);
                            Navigator.of(context).pop();
                          },
                          child: const Text('应用设定'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
