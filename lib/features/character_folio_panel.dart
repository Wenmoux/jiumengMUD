// [INPUT]: CharacterFolioController 状态快照、CultivationController 立绘与 Workspace 主题/视口。
// [OUTPUT]: 方案三「青竹经卷 · 烟雨行记」响应式人物志浮层（PC 线装对开双页 + 竖屏/移动端宋韵宣纸长卷）。
// [POS]: 挂载于 Workspace 顶层 Stack，支持 Esc/返回关闭、门派姿态预览、换像入口、多栏切换与增改分栏。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:io' show File;
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'character_folio_controller.dart';
import 'character_folio_editor.dart';
import 'character_folio_models.dart';
import 'character_folio_widgets.dart';
import 'cultivation_models.dart';
import 'game_text.dart';
import 'jianghu_ui.dart';

class CharacterFolioOverlay extends StatelessWidget {
  const CharacterFolioOverlay({
    super.key,
    required this.controller,
    required this.onOpenProfile,
    this.playerAvatar = 'default',
    this.reducedMotion = false,
  });

  final CharacterFolioController controller;
  final VoidCallback onOpenProfile;
  final String playerAvatar;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.isOpen) return const SizedBox.shrink();
      final p = FolioPalette.of(context);
      return Positioned.fill(
        key: const ValueKey('character-folio-overlay'),
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: controller.close,
              child: ColoredBox(
                color: Colors.black.withValues(alpha: p.dark ? .68 : .48),
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final desktopBook =
                    box.maxWidth >= 720 && box.maxHeight >= 460;
                final bookW = math.min(
                  box.maxWidth - 36,
                  math.min(780.0, math.max(660.0, box.maxWidth * 0.70)),
                );
                final bookH = math.min(
                  box.maxHeight - 36,
                  math.min(500.0, math.max(410.0, box.maxHeight * 0.74)),
                );
                return Center(
                  child: Padding(
                    padding: EdgeInsets.all(
                      desktopBook ? 16 : (box.maxWidth < 350 ? 6 : 10),
                    ),
                    child: desktopBook
                        ? _DesktopBambooBook(
                            controller: controller,
                            palette: p,
                            playerAvatar: playerAvatar,
                            maxWidth: bookW,
                            maxHeight: bookH,
                            onOpenProfile: onOpenProfile,
                          )
                        : _MobileBambooFolio(
                            controller: controller,
                            palette: p,
                            playerAvatar: playerAvatar,
                            maxWidth: math.min(520, box.maxWidth - 12),
                            maxHeight: box.maxHeight - 12,
                            compact320: box.maxWidth < 350,
                            reducedMotion: reducedMotion,
                            onOpenProfile: onOpenProfile,
                          ),
                  ),
                );
              },
            ),
          ],
        ),
      );
    },
  );
}

Future<void> _showFolioSectDialog(
  BuildContext context,
  CharacterFolioController controller,
  FolioPalette p,
) async {
  final result = await showDialog<String?>(
    context: context,
    builder: (_) => _FolioSectDialog(
      initialText: controller.customSect ?? controller.matchedSect ?? '',
      matchedSect: controller.matchedSect,
      palette: p,
    ),
  );
  if (result != null) {
    await controller.setCustomSect(result);
  }
}

class _FolioSectDialog extends StatefulWidget {
  const _FolioSectDialog({
    required this.initialText,
    required this.matchedSect,
    required this.palette,
  });

  final String initialText;
  final String? matchedSect;
  final FolioPalette palette;

  @override
  State<_FolioSectDialog> createState() => _FolioSectDialogState();
}

class _FolioSectDialogState extends State<_FolioSectDialog> {
  late final TextEditingController _textCtrl = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matched = widget.matchedSect;
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 360),
      title: const Text('设置人物门派'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          TextField(
            key: const ValueKey('folio-sect-input'),
            controller: _textCtrl,
            autofocus: true,
            maxLength: 16,
            decoration: const InputDecoration(
              labelText: '门派名称（留空则自动匹配）',
              hintText: '如 方寸山 / 天宫 / 武当派 / 散修',
              isDense: true,
            ),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
          Text(
            matched != null && matched.isNotEmpty
                ? '当前从名录/状态自动匹配：$matched'
                : '暂未从名录匹配到门派，刷新「名录」页后可自动识别，也可直接手动填写。',
            style: TextStyle(fontSize: 11.5, color: widget.palette.muted),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('folio-sect-auto'),
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('恢复自动匹配'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('folio-sect-save'),
          onPressed: () => Navigator.pop(context, _textCtrl.text.trim()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// PC 宽屏：青竹经卷 · 古籍线装对开双页。
class _DesktopBambooBook extends StatelessWidget {
  const _DesktopBambooBook({
    required this.controller,
    required this.palette,
    required this.playerAvatar,
    required this.maxWidth,
    required this.maxHeight,
    required this.onOpenProfile,
  });

  final CharacterFolioController controller;
  final FolioPalette palette;
  final String playerAvatar;
  final double maxWidth;
  final double maxHeight;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final activeTab = controller.activeTab;
    return Material(
      color: Colors.transparent,
      child: SizedBox(
        width: maxWidth,
        height: maxHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部：左侧「青竹经卷 · 烟雨行记」题签 + 右侧凸起古籍书耳分栏 + 关闭印章
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.page,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: p.gold.withValues(alpha: .72),
                      width: 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .22),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 7,
                    children: [
                      Icon(
                        Icons.menu_book_outlined,
                        size: 14,
                        color: p.bamboo,
                      ),
                      Text(
                        '青竹经卷 · 烟雨行记',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.4,
                          color: p.ink,
                          fontFamilyFallback: Jianghu.serif,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: FolioBookEarTabs(
                      tabs: controller.visibleTabs,
                      activeId: activeTab.id,
                      palette: p,
                      onSelect: controller.selectTab,
                      onOpenEditor: () => showCharacterFolioEditor(
                        context,
                        controller: controller,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: IconButton(
                    key: const ValueKey('folio-close'),
                    tooltip: '合卷关闭',
                    onPressed: controller.close,
                    style: IconButton.styleFrom(
                      backgroundColor: p.page,
                      side: BorderSide(color: p.vermilion.withValues(alpha: .65)),
                      minimumSize: const Size(32, 32),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(Icons.close, size: 16, color: p.vermilion),
                  ),
                ),
              ],
            ),
            // 对开线装古籍主体
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: p.cover,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.coverBorder, width: 1.4),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: p.dark ? .55 : .36),
                      blurRadius: 26,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: p.page,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: p.line.withValues(alpha: .85),
                      width: 0.9,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 左页叠纸微边
                      Container(
                        width: 5,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [p.pageTint, p.page],
                          ),
                          border: Border(
                            right: BorderSide(
                              color: p.line.withValues(alpha: .7),
                              width: 0.7,
                            ),
                          ),
                        ),
                      ),
                      // 左页（38%）：侠客小像 + 竖排朱印名题 + 设门派/换头像 + 气血内力精神 + 修为印
                      Expanded(
                        flex: 38,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 10, 5, 10),
                          child: _LeftPortraitPage(
                            controller: controller,
                            palette: p,
                            playerAvatar: playerAvatar,
                            onOpenProfile: onOpenProfile,
                          ),
                        ),
                      ),
                      // 中缝线装书脊
                      FolioSpineWidget(palette: p),
                      // 右页（62%）：朱丝栏当前分栏详情 + 底部三按钮
                      Expanded(
                        flex: 62,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(5, 10, 10, 10),
                          child: _RightDetailPage(
                            controller: controller,
                            palette: p,
                          ),
                        ),
                      ),
                      // 右页叠纸微边
                      Container(
                        width: 5,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [p.page, p.pageTint],
                          ),
                          border: Border(
                            left: BorderSide(
                              color: p.line.withValues(alpha: .7),
                              width: 0.7,
                            ),
                          ),
                        ),
                      ),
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
}

class _LeftPortraitPage extends StatelessWidget {
  const _LeftPortraitPage({
    required this.controller,
    required this.palette,
    required this.playerAvatar,
    required this.onOpenProfile,
  });

  final CharacterFolioController controller;
  final FolioPalette palette;
  final String playerAvatar;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final pose = controller.displayPose;
    final vitals = controller.sidebarVitals;
    final seals = controller.sidebarSeals;
    final name = controller.characterName;
    final sectName = controller.sectLabel;

    return FolioVermilionFrame(
      palette: p,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 上半区：竖幅小像 + 右侧竖排朱印与名题
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Expanded(
                  child: FolioStandingPortrait(
                    sect: SectProfile.common,
                    gender: 'male',
                    pose: pose,
                    palette: p,
                    playerAvatar: playerAvatar,
                    onTap: onOpenProfile,
                  ),
                ),
                SizedBox(
                  width: 50,
                  child: SingleChildScrollView(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 4,
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            FolioVerticalSeal(text: '旧梦', palette: p),
                            Tooltip(
                              message: '点击自定或自动匹配门派',
                              child: InkWell(
                                key: const ValueKey('folio-sect-seal'),
                                onTap: () =>
                                    _showFolioSectDialog(context, controller, p),
                                borderRadius: BorderRadius.circular(3),
                                child: Container(
                                  width: 24,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 5,
                                    horizontal: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.bamboo,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final ch in sectName.characters.take(6))
                                        Text(
                                          ch,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            height: 1.15,
                                            color: Color(0xfff6f2e8),
                                            fontWeight: FontWeight.w600,
                                            fontFamilyFallback: Jianghu.serif,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        FolioVerticalTitle(
                          text: '江湖人物志·$name',
                          palette: p,
                          fontSize: 13.5,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // 门派与头像快捷设置条
          Row(
            children: [
              InkWell(
                key: const ValueKey('folio-edit-sect'),
                onTap: () => _showFolioSectDialog(context, controller, p),
                borderRadius: BorderRadius.circular(3),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 3,
                    children: [
                      Icon(Icons.edit_outlined, size: 11.5, color: p.bamboo),
                      Text(
                        controller.customSect != null ? '改门派' : '设门派',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: p.bamboo,
                          fontFamilyFallback: Jianghu.serif,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              InkWell(
                key: const ValueKey('folio-change-portrait'),
                onTap: onOpenProfile,
                borderRadius: BorderRadius.circular(3),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 3,
                    children: [
                      Icon(Icons.photo_camera_outlined, size: 11.5, color: p.gold),
                      Text(
                        '换头像',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: p.gold,
                          fontFamilyFallback: Jianghu.serif,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Divider(height: 1, color: p.line.withValues(alpha: .78)),
          const SizedBox(height: 6),
          // 气血 / 内力 / 精神三脉条
          if (vitals.isNotEmpty)
            Column(
              spacing: 5,
              children: [
                for (final v in vitals)
                  FolioVitalBar(vital: v, palette: p),
              ],
            )
          else
            Text(
              '入世未读脉象，可点击右侧「刷新本页」读取。',
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
          if (seals.isNotEmpty) ...[
            const SizedBox(height: 7),
            Row(
              spacing: 6,
              children: [
                for (final seal in seals)
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: p.card,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: p.gold.withValues(alpha: .52),
                          width: 0.9,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 4,
                        children: [
                          Text(
                            seal.label,
                            style: TextStyle(
                              fontSize: 10,
                              color: p.muted,
                              fontFamilyFallback: Jianghu.serif,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              seal.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RightDetailPage extends StatelessWidget {
  const _RightDetailPage({
    required this.controller,
    required this.palette,
  });

  final CharacterFolioController controller;
  final FolioPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final tab = controller.activeTab;
    final snap = controller.activeSnapshot;

    return FolioVermilionFrame(
      palette: p,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 朱丝栏卷首题名
          Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  Text(
                    '朱丝栏 · ${tab.label}详录',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: p.ink,
                      fontFamilyFallback: Jianghu.serif,
                    ),
                  ),
                  if (snap.loading)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: p.bamboo,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Divider(
                height: 1,
                thickness: 0.9,
                color: p.vermilion.withValues(alpha: p.dark ? .45 : .42),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 卷面正文
          Expanded(
            child: _FolioTabBody(
              controller: controller,
              tab: tab,
              snapshot: snap,
              palette: p,
              compact: false,
            ),
          ),
          const SizedBox(height: 10),
          // 底部四键：刷新本页 / 刷新全卷 / 切换原文 / 增改分栏
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: Center(
                  child: FolioFooterButton(
                    key: const ValueKey('folio-refresh'),
                    icon: Icons.refresh,
                    label: '刷新本页',
                    palette: p,
                    compact: true,
                    onTap: controller.refreshActiveTab,
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: FolioFooterButton(
                    key: const ValueKey('folio-refresh-all'),
                    icon: Icons.sync,
                    label: controller.isRefreshingAll ? '同步中' : '刷新全卷',
                    palette: p,
                    active: controller.isRefreshingAll,
                    compact: true,
                    onTap: controller.refreshAllTabs,
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: FolioFooterButton(
                    key: const ValueKey('folio-toggle-raw'),
                    icon: Icons.swap_horiz,
                    label: controller.showRaw ? '返回排版' : '切换原文',
                    palette: p,
                    active: controller.showRaw,
                    compact: true,
                    onTap: controller.toggleRaw,
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: FolioFooterButton(
                    key: const ValueKey('folio-edit-tabs'),
                    icon: Icons.edit_note,
                    label: '增改分栏',
                    palette: p,
                    compact: true,
                    onTap: () => showCharacterFolioEditor(
                      context,
                      controller: controller,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 手机 / 竖屏形态：宋韵宣纸青竹经卷单页长卷。
class _MobileBambooFolio extends StatelessWidget {
  const _MobileBambooFolio({
    required this.controller,
    required this.palette,
    required this.playerAvatar,
    required this.maxWidth,
    required this.maxHeight,
    required this.compact320,
    required this.reducedMotion,
    required this.onOpenProfile,
  });

  final CharacterFolioController controller;
  final FolioPalette palette;
  final String playerAvatar;
  final double maxWidth;
  final double maxHeight;
  final bool compact320;
  final bool reducedMotion;
  final VoidCallback onOpenProfile;

  Widget _mobileAvatar(double size, FolioPalette p) {
    final fallback = Icon(
      Icons.person_outline,
      size: size * .56,
      color: p.gold,
    );
    Widget inner;
    if (playerAvatar.startsWith('file:')) {
      final path = playerAvatar.substring(5).trim();
      final f = File(path);
      inner = path.isNotEmpty && f.existsSync()
          ? Image.file(
              f,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            )
          : fallback;
    } else if (playerAvatar != 'default' && playerAvatar.isNotEmpty) {
      inner = Image.asset(
        'assets/portraits/player/$playerAvatar.webp',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    } else {
      inner = fallback;
    }
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.card,
        border: Border.all(color: p.gold.withValues(alpha: .78), width: 1.4),
      ),
      child: ClipOval(child: inner),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final tab = controller.activeTab;
    final snap = controller.activeSnapshot;
    final vitals = controller.sidebarVitals;
    final level = controller.realmLevelLabel;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: maxWidth,
        height: maxHeight,
        decoration: BoxDecoration(
          color: p.cover,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.coverBorder, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .42),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        padding: const EdgeInsets.all(5),
        child: FolioVermilionFrame(
          palette: p,
          showBambooCorners: false,
          padding: EdgeInsets.fromLTRB(
            compact320 ? 8 : 10,
            compact320 ? 8 : 10,
            compact320 ? 8 : 10,
            8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部侠客小像横幅
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: compact320 ? 8 : 10,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: onOpenProfile,
                        child: _mobileAvatar(compact320 ? 48 : 54, p),
                      ),
                      Positioned(
                        right: -3,
                        bottom: -2,
                        child: GestureDetector(
                          key: const ValueKey('folio-sect-seal'),
                          onTap: () =>
                              _showFolioSectDialog(context, controller, p),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: p.bamboo,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              controller.sectLabel.characters.take(2).join(),
                              style: const TextStyle(
                                fontSize: 8,
                                color: Color(0xfffaf3e6),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 3,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                [
                                  controller.characterName,
                                  if (level != null) 'Lv.$level',
                                  controller.titleLabel,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: compact320 ? 12.5 : 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                  fontFamilyFallback: Jianghu.serif,
                                ),
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('folio-close'),
                              tooltip: '关闭',
                              onPressed: controller.close,
                              constraints: const BoxConstraints.tightFor(
                                width: 26,
                                height: 26,
                              ),
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                Icons.close,
                                size: 16,
                                color: p.vermilion,
                              ),
                            ),
                          ],
                        ),
                        for (final v in vitals.take(3))
                          FolioVitalBar(
                            vital: v,
                            palette: p,
                            compact: true,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // 书耳分栏导航条
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: p.vermilion.withValues(alpha: .42),
                      width: 0.9,
                    ),
                  ),
                ),
                child: FolioBookEarTabs(
                  tabs: controller.visibleTabs,
                  activeId: tab.id,
                  palette: p,
                  compact: true,
                  onSelect: controller.selectTab,
                  onOpenEditor: () => showCharacterFolioEditor(
                    context,
                    controller: controller,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // 可滚动卷面内容
              Expanded(
                child: _FolioTabBody(
                  controller: controller,
                  tab: tab,
                  snapshot: snap,
                  palette: p,
                  compact: true,
                ),
              ),
              const SizedBox(height: 6),
              // 底部操作条
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: 4,
                children: [
                  Expanded(
                    child: Center(
                      child: FolioFooterButton(
                        key: const ValueKey('folio-refresh'),
                        icon: Icons.refresh,
                        label: compact320 ? '刷新' : '本页',
                        palette: p,
                        compact: true,
                        onTap: controller.refreshActiveTab,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: FolioFooterButton(
                        key: const ValueKey('folio-refresh-all'),
                        icon: Icons.sync,
                        label: controller.isRefreshingAll ? '同步' : '全卷',
                        palette: p,
                        active: controller.isRefreshingAll,
                        compact: true,
                        onTap: controller.refreshAllTabs,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: FolioFooterButton(
                        key: const ValueKey('folio-toggle-raw'),
                        icon: Icons.swap_horiz,
                        label: controller.showRaw ? '排版' : '原文',
                        palette: p,
                        active: controller.showRaw,
                        compact: true,
                        onTap: controller.toggleRaw,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: FolioFooterButton(
                        key: const ValueKey('folio-edit-tabs'),
                        icon: Icons.edit_note,
                        label: '分栏',
                        palette: p,
                        compact: true,
                        onTap: () => showCharacterFolioEditor(
                          context,
                          controller: controller,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 分栏内容路由（自动根据模板与 showRaw 切换排版）。
class _FolioTabBody extends StatelessWidget {
  const _FolioTabBody({
    required this.controller,
    required this.tab,
    required this.snapshot,
    required this.palette,
    required this.compact,
  });

  final CharacterFolioController controller;
  final CharacterFolioTab tab;
  final FolioTabSnapshot snapshot;
  final FolioPalette palette;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    if (snapshot.isEmpty) {
      final canRead = CharacterFolioTab.validCommand(tab.command);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Icon(
              Icons.menu_book_outlined,
              size: 32,
              color: p.muted.withValues(alpha: .55),
            ),
            Text(
              !canRead
                  ? (tab.command.isEmpty ? '等待服务端下发人物查询指令' : '请在增改分栏中检查绑定指令')
                  : snapshot.loading
                  ? '正在向区服请取「${tab.command}」卷宗…'
                  : '尚无「${tab.label}（${tab.command}）」卷宗记录',
              style: TextStyle(fontSize: 12.5, color: p.muted),
            ),
            if (canRead && !snapshot.loading)
              FolioFooterButton(
                icon: Icons.refresh,
                label: '立即读取 ${tab.command}',
                palette: p,
                onTap: controller.refreshActiveTab,
              ),
          ],
        ),
      );
    }

    if (controller.showRaw || tab.template == FolioTabTemplate.raw) {
      return _rawView(p);
    }

    final parsed = snapshot.parsed;
    if (!parsed.hasStructuredContent) {
      return _rawView(p);
    }

    return ListView(
      key: PageStorageKey('folio-body-${tab.id}'),
      padding: const EdgeInsets.only(right: 2),
      children: [
        if (tab.template == FolioTabTemplate.vitals) ...[
          if (parsed.vitals.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: p.line.withValues(alpha: .9)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Text(
                    '行气脉象',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                      fontFamilyFallback: Jianghu.serif,
                    ),
                  ),
                  for (final v in parsed.vitals)
                    FolioVitalBar(vital: v, palette: p, compact: compact),
                ],
              ),
            ),
          if (parsed.metrics.isNotEmpty) ...[
            const SizedBox(height: 9),
            FolioAttrGroupCard(
              group: FolioAttrGroup(title: '行气杂项', items: parsed.metrics),
              palette: p,
              compact: compact,
            ),
          ],
          for (final g in parsed.groups) ...[
            const SizedBox(height: 9),
            FolioAttrGroupCard(group: g, palette: p, compact: compact),
          ],
        ] else if (tab.template == FolioTabTemplate.equipment) ...[
          FolioEquipmentView(
            items: parsed.equipment,
            suitSummary: parsed.suitSummary,
            selectedSlotKey: controller.selectedEquipSlotKey,
            palette: p,
            compact: compact,
            onSelectSlot: controller.selectEquipSlot,
            onRunAction: controller.runActionCommand,
          ),
        ] else ...[
          // profile / attributes 模板：若有 3 维以上核心属性则展示水墨雷达图
          if (parsed.coreStats.length >= 3) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: p.line.withValues(alpha: .9)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 3,
                        height: 12,
                        decoration: BoxDecoration(
                          color: p.bamboo,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '先天根骨 · 后天造诣',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                          fontFamilyFallback: Jianghu.serif,
                        ),
                      ),
                      const Spacer(),
                      _legendDot(p.gold, '先天', p),
                      const SizedBox(width: 8),
                      _legendDot(p.bamboo, '后天', p),
                    ],
                  ),
                  FolioInkRadarChart(
                    stats: parsed.coreStats,
                    palette: p,
                    size: compact ? 176 : 186,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 9),
          ],
          for (final g in parsed.groups) ...[
            FolioAttrGroupCard(group: g, palette: p, compact: compact),
            const SizedBox(height: 9),
          ],
          if (parsed.unmatchedLines.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: p.line.withValues(alpha: .8)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    '卷末补记',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: p.muted,
                      fontFamilyFallback: Jianghu.serif,
                    ),
                  ),
                  GameRichText(
                    parsed.unmatchedLines.join('\n'),
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: p.ink,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _legendDot(Color color, String label, FolioPalette p) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      Text(label, style: TextStyle(fontSize: 10, color: p.muted)),
    ],
  );

  Widget _rawView(FolioPalette p) => Container(
    key: const ValueKey('folio-raw-view'),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: p.card,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: p.line.withValues(alpha: .9)),
    ),
    child: SingleChildScrollView(
      child: GameRichText(
        snapshot.rawText.trim().isEmpty ? '（暂无原文内容）' : snapshot.rawText,
        style: TextStyle(
          fontSize: compact ? 11.5 : 12,
          height: 1.45,
          color: p.ink,
          fontFamily: 'monospace',
        ),
      ),
    ),
  );
}
