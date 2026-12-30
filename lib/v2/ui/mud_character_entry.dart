/*
 * [INPUT]: ZJ 登录阶段的角色创建状态与提交、取消回调。
 * [OUTPUT]: 旧梦初入江湖角色名与性别页面。
 * [POS]: 连接门户与工作台之间的登录阶段界面，沿用门户色板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class MudCharacterEntry extends StatefulWidget {
  const MudCharacterEntry({
    super.key,
    required this.palette,
    required this.onSubmit,
    required this.onCancel,
  });

  final MudChromePalette palette;
  final Future<bool> Function(String name, {required bool female}) onSubmit;
  final VoidCallback onCancel;

  @override
  State<MudCharacterEntry> createState() => _MudCharacterEntryState();
}

class _MudCharacterEntryState extends State<MudCharacterEntry> {
  final _name = TextEditingController();
  var _female = false;
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty || RegExp(r'[║\r\n\x00]').hasMatch(name)) {
      setState(() => _error = '请填写有效的角色名');
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sent = await widget.onSubmit(name, female: _female);
      if (!sent && mounted) setState(() => _error = '发送失败，请重试');
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return ColoredBox(
      color: p.shell,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 820;
            final card = _card(p);
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(32, narrow ? 20 : 36, 32, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 60).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: narrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [_brand(p), card],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 5, child: _brand(p)),
                          Expanded(flex: 6, child: card),
                        ],
                      ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _brand(MudChromePalette p) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 28, 28, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '旧梦',
          style: TextStyle(
            color: p.accent,
            fontSize: 42,
            fontWeight: FontWeight.w800,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '初入江湖 · 赐字立号',
          style: TextStyle(
            color: p.ink,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '服务端已经完成账号验证。填写角色名并选择性别后，继续进入当前区服。',
          style: TextStyle(color: p.muted, height: 1.7),
        ),
      ],
    ),
  );

  Widget _card(MudChromePalette p) => Container(
    constraints: const BoxConstraints(maxWidth: 520),
    padding: const EdgeInsets.all(26),
    decoration: BoxDecoration(
      color: p.panel,
      border: Border.all(color: p.line),
      borderRadius: BorderRadius.circular(6),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: p.isDark ? .18 : .06),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '初入江湖',
                style: TextStyle(
                  color: p.ink,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
            ),
            Icon(Icons.edit_note_outlined, color: p.accent),
          ],
        ),
        const SizedBox(height: 6),
        Text('角色名称会发送给当前区服。', style: TextStyle(color: p.muted)),
        const SizedBox(height: 22),
        TextField(
          controller: _name,
          autofocus: true,
          enabled: !_busy,
          onSubmitted: (_) => _submit(),
          style: TextStyle(color: p.ink),
          decoration: InputDecoration(
            labelText: '角色名',
            errorText: _error,
            filled: true,
            fillColor: p.terminal,
          ),
        ),
        const SizedBox(height: 16),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('男性')),
            ButtonSegment(value: true, label: Text('女性')),
          ],
          selected: {_female},
          onSelectionChanged: _busy
              ? null
              : (values) => setState(() => _female = values.first),
        ),
        const SizedBox(height: 22),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: const Icon(Icons.login_outlined),
          label: Text(_busy ? '正在提交…' : '确认角色名'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: _busy ? null : widget.onCancel,
          child: const Text('取消连接'),
        ),
      ],
    ),
  );
}
