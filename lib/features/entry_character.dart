// [INPUT]: GameSession 的新角色命名与性别提交。
// [OUTPUT]: 与登录共用山河卷首的初入江湖页面。
// [POS]: 桌面定高分栏，窄屏用短卷首。验证与发送仍由 GameSession 负责。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'entry.dart';

class _CharacterName extends StatefulWidget {
  const _CharacterName({required this.session});
  final GameSession session;

  @override
  State<_CharacterName> createState() => _CharacterNameState();
}

class _CharacterNameState extends State<_CharacterName> {
  final name = TextEditingController();
  bool female = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void submit() {
    if (name.text.trim().isEmpty ||
        RegExp(r'[║\r\n\x00]').hasMatch(name.text)) {
      setState(() => error = '请填写有效的角色名');
    } else if (!widget.session.submitCharacterName(name.text, female: female)) {
      setState(() => error = '发送失败，请重试');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 800;
          final cover = _InkCover(
            wide: wide && box.maxHeight >= 580,
            page: 'character',
          );
          if (!wide) {
            return ColoredBox(
              color: Jianghu.paper(context),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [cover, _nameCard(framed: false)],
                ),
              ),
            );
          }
          final dark = Theme.of(context).brightness == Brightness.dark;
          final paper = Jianghu.paper(context);
          return InkLandscape(
            image: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  stops: const [0, .48, 1],
                  colors: [
                    paper.withValues(alpha: dark ? .84 : .86),
                    paper.withValues(alpha: dark ? .62 : .68),
                    paper.withValues(alpha: dark ? .88 : .82),
                  ],
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: _InkCover(
                      wide: box.maxHeight >= 580,
                      page: 'character',
                      transparent: true,
                    ),
                  ),
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 460),
                              child: _nameCard(framed: true),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _nameCard({required bool framed}) {
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '初入江湖',
                style: TextStyle(
                  fontSize: 32,
                  letterSpacing: 3.5,
                  fontFamilyFallback: Jianghu.serif,
                ),
              ),
            ),
            const InkSeal('名帖', size: 36),
          ],
        ),
        const SizedBox(height: 6),
        Text('赐字立号，自此踏入江湖风云', style: TextStyle(color: Jianghu.muted(context))),
        const SizedBox(height: 22),
        TextField(
          controller: name,
          autofocus: true,
          decoration: InputDecoration(labelText: '角色名', errorText: error),
          onSubmitted: (_) => submit(),
        ),
        const SizedBox(height: 18),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('男性')),
            ButtonSegment(value: true, label: Text('女性')),
          ],
          selected: {female},
          onSelectionChanged: (values) => setState(() => female = values.first),
        ),
        const SizedBox(height: 22),
        CinnabarButton(label: '确认角色名', onPressed: submit),
        const SizedBox(height: 6),
        TextButton(
          onPressed: widget.session.disconnect,
          child: const Text('取消连接'),
        ),
      ],
    );
    if (framed)
      return ScrollSurface(padding: const EdgeInsets.all(28), child: body);
    return Padding(padding: const EdgeInsets.all(24), child: body);
  }
}
