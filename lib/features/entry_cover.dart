// [INPUT]: Flutter 布局约束、入境页类型与内置水墨山河图。
// [OUTPUT]: 桌面山河封面与窄屏短卷首。
// [POS]: 登录、注册和取名共用。窄屏缩短注册卷首，腾出提交和返回的首屏空间。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'entry.dart';

class _InkCover extends StatelessWidget {
  const _InkCover({
    required this.wide,
    required this.page,
    this.transparent = false,
  });
  final bool wide;
  final String page;
  final bool transparent;

  @override
  Widget build(BuildContext context) {
    final paper = Jianghu.paper(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = Jianghu.gold(context);
    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        InkSeal('旧梦', size: wide ? 46 : 30),
        Flexible(
          child: Text(
            '旧梦泥巴',
            style: TextStyle(
              color: dark ? gold : Jianghu.ink(context),
              fontSize: wide ? 48 : 26,
              height: 1.15,
              fontWeight: FontWeight.w600,
              letterSpacing: wide ? 7 : 3,
              fontFamilyFallback: Jianghu.serif,
            ),
          ),
        ),
      ],
    );
    final label = Padding(
      padding: EdgeInsets.symmetric(horizontal: wide ? 40 : 18),
      child: Align(
        alignment: wide ? const Alignment(-1, -.18) : Alignment.centerLeft,
        child: wide
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  heading,
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      Container(
                        width: 58,
                        height: 2,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Jianghu.cinnabar(context),
                              gold.withValues(alpha: .25),
                            ],
                          ),
                        ),
                      ),
                      Text('◆', style: TextStyle(fontSize: 8, color: gold)),
                    ],
                  ),
                  Text(
                    switch (page) {
                      'register' => '初次留名 · 落籍江湖',
                      'custom' => '自赴江湖 · 择路直连',
                      'character' => '初入江湖 · 赐字立号',
                      _ => '水墨山河 · 文字江湖',
                    },
                    style: TextStyle(
                      fontSize: 14,
                      letterSpacing: 4.5,
                      color: Jianghu.ink(context).withValues(alpha: .78),
                      fontFamilyFallback: Jianghu.serif,
                    ),
                  ),
                ],
              )
            : heading,
      ),
    );
    if (transparent) return label;
    return SizedBox(
      height: wide ? 560 : (page == 'register' ? 62 : 104),
      child: InkLandscape(
        image: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: wide ? Alignment.topCenter : Alignment.centerLeft,
              end: wide ? Alignment.bottomCenter : Alignment.centerRight,
              stops: const [0, .38, 1],
              colors: [
                paper.withValues(alpha: .96),
                paper.withValues(alpha: .84),
                paper.withValues(alpha: .16),
              ],
            ),
            border: wide
                ? null
                : Border(
                    bottom: BorderSide(color: gold.withValues(alpha: .42)),
                  ),
          ),
          child: label,
        ),
      ),
    );
  }
}
