/*
 * [INPUT]: MudSnapshot、MudServerProfile、MudChromePalette 与关闭/发送指令回调。
 * [OUTPUT]: 复用旧梦原版「青竹经卷 · 烟雨行记」线装对开双页古籍人物志（桌面双页书卷 + 竖屏宋韵宣纸长卷）。
 * [POS]: 挂载于 MudV2Workspace 顶层 Stack，支持行气(hp)/名录(score)/玄机(score1)/兵甲(equip)分栏、添卷、改门派与切换原文。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
part of 'mud_v2_workspace.dart';

class _V2FolioPalette {
  const _V2FolioPalette({
    required this.dark,
    required this.cover,
    required this.coverBorder,
    required this.page,
    required this.pageTint,
    required this.card,
    required this.vermilion,
    required this.bamboo,
    required this.bambooSoft,
    required this.ink,
    required this.muted,
    required this.line,
    required this.tabInactive,
    required this.tabActive,
    required this.sealRed,
    required this.gold,
    required this.blueBar,
  });

  final bool dark;
  final Color cover;
  final Color coverBorder;
  final Color page;
  final Color pageTint;
  final Color card;
  final Color vermilion;
  final Color bamboo;
  final Color bambooSoft;
  final Color ink;
  final Color muted;
  final Color line;
  final Color tabInactive;
  final Color tabActive;
  final Color sealRed;
  final Color gold;
  final Color blueBar;

  factory _V2FolioPalette.from(MudChromePalette p) {
    if (p.isDark) {
      return const _V2FolioPalette(
        dark: true,
        cover: Color(0xff0d1618),
        coverBorder: Color(0xff273b3a),
        page: Color(0xff172023),
        pageTint: Color(0xff11191b),
        card: Color(0xff1d282c),
        vermilion: Color(0xffc79658),
        bamboo: Color(0xff5eb59d),
        bambooSoft: Color(0xff1b3430),
        ink: Color(0xffece5d6),
        muted: Color(0xff9ba6a2),
        line: Color(0xff2d3e41),
        tabInactive: Color(0xff141e21),
        tabActive: Color(0xff1f2c30),
        sealRed: Color(0xffc95346),
        gold: Color(0xffd7b46e),
        blueBar: Color(0xff4a88ad),
      );
    }
    return const _V2FolioPalette(
      dark: false,
      cover: Color(0xff2b403b),
      coverBorder: Color(0xff1e2f2b),
      page: Color(0xfff5efe2),
      pageTint: Color(0xffebe1ce),
      card: Color(0xfffaf6ec),
      vermilion: Color(0xffb55447),
      bamboo: Color(0xff3e7363),
      bambooSoft: Color(0xffe2eee9),
      ink: Color(0xff25221e),
      muted: Color(0xff6b6356),
      line: Color(0xffd5cab5),
      tabInactive: Color(0xffe3d9c5),
      tabActive: Color(0xfffaf6ec),
      sealRed: Color(0xffa93f34),
      gold: Color(0xff9c7432),
      blueBar: Color(0xff497d9d),
    );
  }
}

class _V2FolioTabDef {
  const _V2FolioTabDef({
    required this.id,
    required this.title,
    required this.command,
    required this.detailTitle,
  });

  final String id;
  final String title;
  final String command;
  final String detailTitle;
}

class _CharacterFolioOverlay extends StatefulWidget {
  const _CharacterFolioOverlay({
    required this.snapshot,
    required this.profile,
    required this.palette,
    required this.inCombat,
    required this.onClose,
    this.onCommand,
  });

  final MudSnapshot snapshot;
  final MudServerProfile? profile;
  final MudChromePalette palette;
  final bool inCombat;
  final VoidCallback onClose;
  final ValueChanged<String>? onCommand;

  @override
  State<_CharacterFolioOverlay> createState() => _CharacterFolioOverlayState();
}

class _CharacterFolioOverlayState extends State<_CharacterFolioOverlay> {
  final List<_V2FolioTabDef> _tabs = [
    const _V2FolioTabDef(
      id: 'hp',
      title: '行气',
      command: 'hp',
      detailTitle: '朱丝栏 · 行气详录',
    ),
    const _V2FolioTabDef(
      id: 'score',
      title: '名录',
      command: 'score',
      detailTitle: '朱丝栏 · 名录详录',
    ),
    const _V2FolioTabDef(
      id: 'score1',
      title: '玄机',
      command: 'score1',
      detailTitle: '朱丝栏 · 玄机详录',
    ),
    const _V2FolioTabDef(
      id: 'equip',
      title: '兵甲',
      command: 'equip',
      detailTitle: '朱丝栏 · 兵甲详录',
    ),
  ];

  String _activeTabId = 'hp';
  bool _rawMode = false;
  String? _customSect;

  _V2FolioTabDef get _activeTab =>
      _tabs.firstWhere((t) => t.id == _activeTabId, orElse: () => _tabs.first);

  Future<void> _addCustomTab() async {
    final created = await showMudCommandEditorDialog(
      context,
      palette: widget.palette,
      title: '添卷 · 新增人物志分栏',
      defaultGroup: '经卷',
    );
    if (created == null || !mounted) return;
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    setState(() {
      _tabs.add(
        _V2FolioTabDef(
          id: id,
          title: created.label,
          command: created.command,
          detailTitle: '朱丝栏 · ${created.label}详录',
        ),
      );
      _activeTabId = id;
    });
    widget.onCommand?.call(created.command);
  }

  Future<void> _editSect(String currentSect) async {
    final next = await showMudInputDialog(
      context,
      palette: widget.palette,
      title: '设置人物门派',
      fieldLabel: '门派名称（留空则自动匹配）',
      hintText: '如 逍遥派 / 帝王谷 / 武当派 / 散修',
      initialValue: currentSect,
      confirmLabel: '保存',
    );
    if (next == null || !mounted) return;
    setState(() => _customSect = next.trim().isEmpty ? null : next.trim());
  }

  @override
  Widget build(BuildContext context) {
    final fp = _V2FolioPalette.from(widget.palette);
    final attrs = widget.snapshot.attributes;
    final wb = widget.profile?.workbench ?? const MudWorkbenchDefinition();
    final name = attrs[wb.playerNameKey] ?? attrs['姓名'] ?? '行者';
    final level = attrs[wb.playerLevelKey] ?? attrs['等级'] ?? '8级 (38.8%)';
    final sect = _customSect ?? attrs['sect'] ?? attrs['门派'] ?? '逍遥派';
    final exp = attrs['exp'] ?? attrs['修为'] ?? '4909万';

    return Positioned.fill(
      key: const ValueKey('v2-character-folio-overlay'),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              child: ColoredBox(
                color: Colors.black.withValues(alpha: fp.dark ? 0.66 : 0.44),
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final desktopBook = box.maxWidth >= 720 && box.maxHeight >= 460;
                if (desktopBook) {
                  final bookW = (box.maxWidth * 0.68).clamp(
                    660.0,
                    (box.maxWidth - 36).clamp(660.0, 760.0),
                  );
                  final bookH = (box.maxHeight * 0.72).clamp(
                    410.0,
                    (box.maxHeight - 36).clamp(410.0, 494.0),
                  );
                  return Center(
                    child: _buildDesktopBook(
                      fp: fp,
                      width: bookW,
                      height: bookH,
                      name: name,
                      level: level,
                      sect: sect,
                      exp: exp,
                    ),
                  );
                }
                final mobW = (box.maxWidth - 16).clamp(260.0, 480.0);
                final mobH = (box.maxHeight - 24).clamp(320.0, 620.0);
                return Center(
                  child: _buildMobileScroll(
                    fp: fp,
                    width: mobW,
                    height: mobH,
                    name: name,
                    level: level,
                    sect: sect,
                    exp: exp,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopBook({
    required _V2FolioPalette fp,
    required double width,
    required double height,
    required String name,
    required String level,
    required String sect,
    required String exp,
  }) {
    return Material(
      color: Colors.transparent,
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部：左「青竹经卷 · 烟雨行记」题签 + 右侧古籍书耳分栏 + 朱红合卷按钮
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: fp.page,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: fp.gold.withValues(alpha: 0.75),
                      width: 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.menu_book_outlined,
                        size: 14,
                        color: fp.bamboo,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        '青竹经卷 · 烟雨行记',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                          color: fp.ink,
                          fontFamilyFallback: MudChromePalette.serifFallback,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final tab in _tabs)
                            _buildBookEarTab(
                              fp: fp,
                              title: tab.title,
                              sub: tab.command,
                              active: tab.id == _activeTab.id,
                              onTap: () {
                                setState(() => _activeTabId = tab.id);
                                widget.onCommand?.call(tab.command);
                              },
                            ),
                          _buildBookEarTab(
                            fp: fp,
                            title: '+ 添卷',
                            sub: '',
                            active: false,
                            compact: true,
                            onTap: _addCustomTab,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Tooltip(
                    message: '合卷关闭',
                    child: InkWell(
                      onTap: widget.onClose,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: fp.page,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: fp.vermilion.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Icon(Icons.close, size: 15, color: fp.vermilion),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            // 对开线装古籍主体
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: fp.cover,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: fp.coverBorder, width: 1.4),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: fp.dark ? 0.55 : 0.34,
                      ),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: fp.page,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: fp.line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _pageEdgeStrip(fp, left: true),
                      // 左页（38%）：立绘框 + 竖排朱印名题 + 改门派/换头像 + 气血内力精神 + 修为等级
                      Expanded(
                        flex: 38,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(9, 9, 4, 9),
                          child: _buildLeftPortraitPage(
                            fp: fp,
                            name: name,
                            level: level,
                            sect: sect,
                            exp: exp,
                          ),
                        ),
                      ),
                      // 中缝四道麻线书脊
                      SizedBox(
                        width: 24,
                        child: CustomPaint(painter: _V2FolioSpinePainter(fp)),
                      ),
                      // 右页（62%）：朱丝栏详录 + 底部四按钮
                      Expanded(
                        flex: 62,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 9, 9, 9),
                          child: _buildRightDetailPage(fp),
                        ),
                      ),
                      _pageEdgeStrip(fp, left: false),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileScroll({
    required _V2FolioPalette fp,
    required double width,
    required double height,
    required String name,
    required String level,
    required String sect,
    required String exp,
  }) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: width,
        height: height,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: fp.cover,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: fp.coverBorder, width: 1.3),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: fp.page,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: fp.pageTint,
                  border: Border(bottom: BorderSide(color: fp.line)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.menu_book_outlined, size: 14, color: fp.bamboo),
                    const SizedBox(width: 6),
                    Text(
                      '青竹经卷 · $name',
                      style: TextStyle(
                        color: fp.ink,
                        fontFamilyFallback: MudChromePalette.serifFallback,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _tagChip(sect, fp.bamboo, fp.bambooSoft),
                    const Spacer(),
                    InkWell(
                      onTap: widget.onClose,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(Icons.close, size: 16, color: fp.vermilion),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  children: [
                    for (final tab in _tabs)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: InkWell(
                          onTap: () {
                            setState(() => _activeTabId = tab.id);
                            widget.onCommand?.call(tab.command);
                          },
                          borderRadius: BorderRadius.circular(3),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: tab.id == _activeTab.id
                                  ? fp.tabActive
                                  : fp.tabInactive,
                              border: Border.all(
                                color: tab.id == _activeTab.id
                                    ? fp.bamboo
                                    : fp.line,
                              ),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              tab.title,
                              style: TextStyle(
                                color: tab.id == _activeTab.id
                                    ? fp.bamboo
                                    : fp.ink,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(7, 2, 7, 7),
                  child: _buildRightDetailPage(fp, compact: true),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: fp.pageTint,
                  border: Border(top: BorderSide(color: fp.line)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '修为 $exp',
                      style: TextStyle(color: fp.muted, fontSize: 10.5),
                    ),
                    Text(
                      '等级 $level',
                      style: TextStyle(color: fp.muted, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBookEarTab({
    required _V2FolioPalette fp,
    required String title,
    required String sub,
    required bool active,
    bool compact = false,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
        child: Container(
          height: active ? 40 : 35,
          padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? fp.tabActive : fp.tabInactive,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
            border: Border(
              top: BorderSide(
                color: active ? fp.bamboo : fp.line,
                width: active ? 1.5 : 1.0,
              ),
              left: BorderSide(color: active ? fp.bamboo : fp.line),
              right: BorderSide(color: active ? fp.bamboo : fp.line),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: active ? fp.bamboo : fp.ink,
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              if (sub.isNotEmpty)
                Text(
                  sub,
                  style: TextStyle(
                    color: fp.muted,
                    fontFamily: 'monospace',
                    fontSize: 9.5,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pageEdgeStrip(_V2FolioPalette fp, {required bool left}) {
    return Container(
      width: 5,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: left ? [fp.pageTint, fp.page] : [fp.page, fp.pageTint],
        ),
        border: Border(
          right: left
              ? BorderSide(color: fp.line, width: 0.7)
              : BorderSide.none,
          left: !left
              ? BorderSide(color: fp.line, width: 0.7)
              : BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildVermilionFrame({
    required _V2FolioPalette fp,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        border: Border.all(
          color: fp.vermilion.withValues(alpha: 0.65),
          width: 1.0,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: fp.vermilion.withValues(alpha: 0.34),
            width: 0.7,
          ),
        ),
        child: child,
      ),
    );
  }

  Widget _buildLeftPortraitPage({
    required _V2FolioPalette fp,
    required String name,
    required String level,
    required String sect,
    required String exp,
  }) {
    final attrs = widget.snapshot.attributes;
    final leftVitals = [
      ('气血', attrs['hp'] ?? '9200', attrs['hpMax'] ?? '10880', fp.bamboo),
      ('内力', attrs['mp'] ?? '1475', attrs['mpMax'] ?? '1475', fp.blueBar),
      (
        '精神',
        attrs['spirit'] ?? '10.86万',
        attrs['spiritMax'] ?? '10.86万',
        fp.gold,
      ),
    ];

    return _buildVermilionFrame(
      fp: fp,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 上部：水墨人物小像 + 右侧竖排印章与题字
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: fp.dark
                              ? [
                                  const Color(0xff233336),
                                  const Color(0xff162124),
                                ]
                              : [
                                  const Color(0xffe8e4d8),
                                  const Color(0xffd7d3c6),
                                ],
                        ),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: fp.line),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _FolioPortraitWashPainter(fp),
                            ),
                          ),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 66,
                                height: 66,
                                decoration: BoxDecoration(
                                  color: fp.page.withValues(alpha: 0.88),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: fp.bamboo.withValues(alpha: 0.65),
                                    width: 1.4,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  name.isEmpty ? '侠' : name.substring(0, 1),
                                  style: TextStyle(
                                    color: fp.ink,
                                    fontFamilyFallback:
                                        MudChromePalette.serifFallback,
                                    fontSize: 30,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: fp.page.withValues(alpha: 0.85),
                                  border: Border.all(color: fp.line),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: Text(
                                  widget.inCombat ? '交战 · 出鞘' : '平时 · 静候',
                                  style: TextStyle(
                                    color: widget.inCombat
                                        ? fp.sealRed
                                        : fp.muted,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  SizedBox(
                    width: 44,
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 左侧竖排双印（旧梦朱印 + 门派青印）
                            Column(
                              children: [
                                _verticalSeal('旧\n梦', fp.sealRed),
                                const SizedBox(height: 5),
                                _verticalSeal(
                                  sect.split('').take(3).join('\n'),
                                  fp.bamboo,
                                ),
                              ],
                            ),
                            // 右侧竖排题字「江湖人物志 · 行者」
                            Text(
                              '江\n湖\n人\n物\n志\n·\n${name.split('').take(3).join('\n')}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: fp.ink,
                                fontFamilyFallback:
                                    MudChromePalette.serifFallback,
                                fontSize: 10.5,
                                height: 1.15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // 改门派 / 换头像
            Row(
              children: [
                InkWell(
                  onTap: () => _editSect(sect),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.edit_outlined, size: 12, color: fp.bamboo),
                      const SizedBox(width: 3),
                      Text(
                        '改门派',
                        style: TextStyle(color: fp.bamboo, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () => widget.onCommand?.call('score'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.refresh, size: 12, color: fp.gold),
                      const SizedBox(width: 3),
                      Text(
                        '同步名录',
                        style: TextStyle(color: fp.gold, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // 气血 / 内力 / 精神进度条
            for (final v in leftVitals) ...[
              _buildFolioVitalRow(
                fp: fp,
                label: v.$1,
                current: v.$2,
                max: v.$3,
                barColor: v.$4,
                compact: true,
              ),
              const SizedBox(height: 5),
            ],
            const SizedBox(height: 2),
            // 底部修为 + 等级两枚方印
            Row(
              children: [
                Expanded(child: _bottomStampBox(fp, '修为', exp)),
                const SizedBox(width: 5),
                Expanded(child: _bottomStampBox(fp, '等级', level)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _verticalSeal(String text, Color bg) {
    return Container(
      width: 20,
      padding: const EdgeInsets.symmetric(vertical: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Color(0xfffaf6ec),
          fontSize: 9.5,
          height: 1.08,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _bottomStampBox(_V2FolioPalette fp, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: fp.card,
        border: Border.all(color: fp.line),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        children: [
          Text(label, style: TextStyle(color: fp.muted, fontSize: 10)),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fp.ink,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRightDetailPage(_V2FolioPalette fp, {bool compact = false}) {
    final tab = _activeTab;
    return _buildVermilionFrame(
      fp: fp,
      child: Padding(
        padding: EdgeInsets.all(compact ? 8 : 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 朱丝栏标题 + 淡竹叶角饰
            Container(
              padding: const EdgeInsets.only(bottom: 7),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: fp.vermilion.withValues(alpha: 0.3),
                  ),
                ),
              ),
              child: Text(
                tab.detailTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: fp.ink,
                  fontFamilyFallback: MudChromePalette.serifFallback,
                  fontSize: compact ? 13 : 14.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: fp.card,
                  border: Border.all(color: fp.line),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: _rawMode
                    ? _buildRawTextBody(fp)
                    : _buildStructuredTabBody(fp, tab.id),
              ),
            ),
            const SizedBox(height: 8),
            // 底部四操作键（还原图二）
            Wrap(
              spacing: 6,
              runSpacing: 5,
              alignment: WrapAlignment.spaceBetween,
              children: [
                _folioActionBtn(
                  fp,
                  Icons.refresh,
                  '刷新本页',
                  () => widget.onCommand?.call(tab.command),
                ),
                _folioActionBtn(fp, Icons.sync, '刷新全卷', () {
                  for (final t in _tabs) {
                    widget.onCommand?.call(t.command);
                  }
                }),
                _folioActionBtn(
                  fp,
                  Icons.swap_horiz,
                  _rawMode ? '切换详录' : '切换原文',
                  () => setState(() => _rawMode = !_rawMode),
                ),
                _folioActionBtn(fp, Icons.tune, '增改分栏', _addCustomTab),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _folioActionBtn(
    _V2FolioPalette fp,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: fp.card,
          border: Border.all(color: fp.line),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: fp.muted),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: fp.ink,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRawTextBody(_V2FolioPalette fp) {
    final lines = [
      for (final e in widget.snapshot.attributes.entries)
        '${e.key.padRight(12)} : ${e.value}',
    ].join('\n');
    return SingleChildScrollView(
      child: SelectableText(
        lines.isEmpty ? '暂无原文数据，点击下方「刷新本页」向服务端获取。' : lines,
        style: TextStyle(
          color: fp.ink,
          fontFamily: 'monospace',
          fontSize: 11.5,
          height: 1.45,
        ),
      ),
    );
  }

  Widget _buildStructuredTabBody(_V2FolioPalette fp, String tabId) {
    final attrs = widget.snapshot.attributes;
    if (tabId == 'hp') {
      final rows = [
        (
          '精力',
          attrs['energy'] ?? '10.89万',
          attrs['energyMax'] ?? '10.89万',
          fp.bamboo,
        ),
        ('气血', attrs['hp'] ?? '9200', attrs['hpMax'] ?? '10880', fp.bamboo),
        (
          '精神',
          attrs['spirit'] ?? '10.86万',
          attrs['spiritMax'] ?? '10.86万',
          fp.gold,
        ),
        ('内力', attrs['mp'] ?? '1475', attrs['mpMax'] ?? '1475', fp.blueBar),
        ('修为', attrs['exp'] ?? '4909万', '', fp.bamboo),
        ('潜能', attrs['pot'] ?? '396156', '', fp.blueBar),
      ];
      return ListView(
        children: [
          Text(
            '行气脉象',
            style: TextStyle(
              color: fp.ink,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final r in rows) ...[
            _buildFolioVitalRow(
              fp: fp,
              label: r.$1,
              current: r.$2,
              max: r.$3,
              barColor: r.$4,
            ),
            const SizedBox(height: 9),
          ],
        ],
      );
    }

    if (tabId == 'equip') {
      final equipped = widget.snapshot.inventory
          .where(
            (i) =>
                i.location.trim().toLowerCase() == 'equipment' ||
                i.category == '兵器' ||
                i.category == '防具',
          )
          .toList();
      if (equipped.isEmpty) {
        return Center(
          child: Text(
            '暂无兵甲铭文，点击「刷新本页」执行 equip',
            style: TextStyle(color: fp.muted, fontSize: 12),
          ),
        );
      }
      return ListView.separated(
        itemCount: equipped.length,
        separatorBuilder: (_, _) => const SizedBox(height: 7),
        itemBuilder: (_, i) {
          final item = equipped[i];
          return Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: fp.page,
              border: Border.all(color: fp.line),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      item.name,
                      style: TextStyle(
                        color: fp.bamboo,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    _tagChip(item.category, fp.gold, fp.pageTint),
                  ],
                ),
                if (item.fields.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      for (final f in item.fields.entries)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: fp.card,
                            border: Border.all(color: fp.line),
                            borderRadius: BorderRadius.circular(2),
                          ),
                          child: Text(
                            '${f.key} ${f.value}',
                            style: TextStyle(color: fp.ink, fontSize: 10.5),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    // score / score1 / 自定义分栏：复用紧凑多列属性网格
    return SingleChildScrollView(
      child: _AttributesView(
        snapshot: widget.snapshot,
        config: null,
        palette: widget.palette,
        shrinkWrap: true,
      ),
    );
  }

  Widget _buildFolioVitalRow({
    required _V2FolioPalette fp,
    required String label,
    required String current,
    required String max,
    required Color barColor,
    bool compact = false,
  }) {
    final curNum = _parseScaledNumber(current);
    final maxNum = max.isEmpty ? null : _parseScaledNumber(max);
    final ratio = (curNum != null && maxNum != null && maxNum > 0)
        ? (curNum / maxNum).clamp(0.0, 1.0)
        : 1.0;
    final pct = (ratio * 100).round();
    final valueText = max.isEmpty ? current : '$current / $max · $pct%';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: compact ? 30 : 34,
          child: Text(
            label,
            style: TextStyle(
              color: fp.ink,
              fontSize: compact ? 10.5 : 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                valueText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fp.muted,
                  fontFamilyFallback: MudChromePalette.monoFallback,
                  fontSize: compact ? 10 : 10.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(1.5),
                child: LinearProgressIndicator(
                  minHeight: compact ? 4.5 : 5.5,
                  value: ratio,
                  backgroundColor: fp.line.withValues(alpha: 0.55),
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 复用原版古籍中缝四道线装书脊
class _V2FolioSpinePainter extends CustomPainter {
  const _V2FolioSpinePainter(this.p);
  final _V2FolioPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final gutter = LinearGradient(
      colors: [
        p.page,
        p.pageTint,
        Colors.black.withValues(alpha: p.dark ? 0.45 : 0.20),
        p.pageTint,
        p.page,
      ],
      stops: const [0.0, 0.34, 0.5, 0.66, 1.0],
    );
    canvas.drawRect(rect, Paint()..shader = gutter.createShader(rect));
    final cx = size.width / 2;
    canvas.drawLine(
      Offset(cx, 0),
      Offset(cx, size.height),
      Paint()
        ..color = Colors.black.withValues(alpha: p.dark ? 0.52 : 0.24)
        ..strokeWidth = 1.1,
    );
    final cordPaint = Paint()
      ..color = p.dark ? const Color(0xff9d8356) : const Color(0xff72614b)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final holePaint = Paint()
      ..color = Colors.black.withValues(alpha: p.dark ? 0.6 : 0.38);
    for (final ratio in const [0.16, 0.38, 0.62, 0.84]) {
      final y = size.height * ratio;
      canvas.drawCircle(Offset(cx - 5.5, y), 1.4, holePaint);
      canvas.drawCircle(Offset(cx + 5.5, y), 1.4, holePaint);
      canvas.drawLine(Offset(cx - 5.5, y), Offset(cx + 5.5, y), cordPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _V2FolioSpinePainter oldDelegate) =>
      oldDelegate.p.dark != p.dark;
}

class _FolioPortraitWashPainter extends CustomPainter {
  const _FolioPortraitWashPainter(this.p);
  final _V2FolioPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    final mountain = Paint()
      ..color = p.bamboo.withValues(alpha: p.dark ? 0.14 : 0.12);
    final ridge = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.72)
      ..quadraticBezierTo(
        size.width * 0.28,
        size.height * 0.52,
        size.width * 0.58,
        size.height * 0.74,
      )
      ..quadraticBezierTo(
        size.width * 0.82,
        size.height * 0.58,
        size.width,
        size.height * 0.68,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(ridge, mountain);
  }

  @override
  bool shouldRepaint(covariant _FolioPortraitWashPainter oldDelegate) =>
      oldDelegate.p.dark != p.dark;
}
