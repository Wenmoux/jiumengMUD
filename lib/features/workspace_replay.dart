// [INPUT]: 会话脱敏录制、账号方案库和回放 JSON。
// [OUTPUT]: 回放文件交换、规则与机器人预演、进度和取消。
// [POS]: 自动化机枢的离线调试视图，拟发令只进入预演结果。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _AutomationReplayView extends StatefulWidget {
  const _AutomationReplayView({required this.session});
  final GameSession session;

  @override
  State<_AutomationReplayView> createState() => _AutomationReplayViewState();
}

class _AutomationReplayViewState extends State<_AutomationReplayView> {
  late final input = TextEditingController(
    text: widget.session.automationReplay.encode(),
  );
  var library = AutomationStorage.empty;
  String? robotId;
  bool loading = true, running = false, includeDisabled = true;
  String output = '';
  int processed = 0, total = 0;
  AutomationReplayCancellation? cancellation;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final scope = widget.session.automationScope;
      if (scope != null) {
        final loaded = await AutomationStorage(scope).read();
        if (mounted) setState(() => library = loaded);
      }
    } catch (error) {
      if (mounted) setState(() => output = _automationError(error));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _preview() async {
    setState(() {
      running = true;
      output = '';
      processed = total = 0;
    });
    final pending = cancellation = AutomationReplayCancellation();
    try {
      final replay = AutomationReplay.decode(input.text);
      final rules = library.rules.map(
        (rule) => includeDisabled ? rule.edited(enabled: true) : rule,
      );
      final result = await replay.preview(
        rules,
        robot: library.robots.where((robot) => robot.id == robotId).firstOrNull,
        cancellation: pending,
        onProgress: (done, count) {
          if (mounted) {
            setState(() {
              processed = done;
              total = count;
            });
          }
        },
      );
      if (mounted) {
        setState(
          () => output = result.isEmpty ? '没有匹配到执行步骤' : result.join('\n'),
        );
      }
    } catch (error) {
      if (mounted) setState(() => output = _automationError(error));
    } finally {
      if (mounted) setState(() => running = false);
    }
  }

  Future<void> _readFile() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: '回放 JSON',
            extensions: ['json'],
            mimeTypes: ['application/json'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > AutomationReplay.maxBytes) {
        throw const FormatException('回放文件超过 1 MiB');
      }
      final text = await file.readAsString();
      AutomationReplay.decode(text);
      if (mounted) {
        setState(() {
          input.text = text;
          output = '';
        });
      }
    } catch (error) {
      if (mounted) setState(() => output = _automationError(error));
    }
  }

  Future<void> _export() async {
    try {
      final text = AutomationReplay.decode(input.text).encode();
      const filename = 'jiumeng-replay.json';
      if (defaultTargetPlatform == TargetPlatform.android) {
        if (await const MethodChannel('jiumeng/automation').invokeMethod<bool>(
              'exportJson',
              {'name': filename, 'text': text},
            ) !=
            true) {
          return;
        }
      } else {
        final destination = await getSaveLocation(
          suggestedName: filename,
          acceptedTypeGroups: const [
            XTypeGroup(label: 'JSON', extensions: ['json']),
          ],
        );
        if (destination == null) return;
        await XFile.fromData(
          utf8.encode(text),
          mimeType: 'application/json',
          name: filename,
        ).saveTo(destination.path);
      }
      if (mounted) setState(() => output = '已导出 $filename');
    } catch (error) {
      if (mounted) setState(() => output = _automationError(error));
    }
  }

  @override
  void dispose() {
    cancellation?.cancel();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          OutlinedButton(
            onPressed: running
                ? null
                : () => setState(() {
                    input.text = widget.session.automationReplay.encode();
                    output = '';
                  }),
            child: const Text('读取当前录制'),
          ),
          OutlinedButton(
            onPressed: running ? null : _readFile,
            child: const Text('读取文件'),
          ),
          TextButton(
            onPressed: running ? null : _export,
            child: const Text('导出回放'),
          ),
          TextButton(
            onPressed: running
                ? null
                : () {
                    widget.session.automationReplayRecorder.clear();
                    setState(
                      () =>
                          input.text = widget.session.automationReplay.encode(),
                    );
                  },
            child: const Text('清空录制'),
          ),
        ],
      ),
      const _Hint('记录最近两分钟的完整逻辑行与结构化事件。预演只输出拟执行动作。'),
      TextField(
        controller: input,
        enabled: !running,
        minLines: 6,
        maxLines: 12,
        decoration: const InputDecoration(labelText: '回放 JSON'),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('预演包含停用规则'),
        value: includeDisabled,
        onChanged: running
            ? null
            : (value) => setState(() => includeDisabled = value),
      ),
      DropdownButtonFormField<String>(
        initialValue: robotId ?? '',
        decoration: const InputDecoration(labelText: '机器人预演'),
        items: [
          const DropdownMenuItem(value: '', child: Text('仅预演触发规则')),
          for (final robot in library.robots)
            DropdownMenuItem(value: robot.id, child: Text(robot.name)),
        ],
        onChanged: running ? null : (value) => setState(() => robotId = value),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: [
          FilledButton(
            onPressed: loading || running ? null : _preview,
            child: const Text('开始预演'),
          ),
          if (running)
            TextButton(
              onPressed: () => cancellation?.cancel(),
              child: const Text('停止预演'),
            ),
        ],
      ),
      if (loading || running) const LinearProgressIndicator(),
      if (running) Text('已回放 $processed / $total 项'),
      if (output.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SelectableText(output),
        ),
    ],
  );
}
