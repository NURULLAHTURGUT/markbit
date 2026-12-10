import 'tooltip.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_strings.dart';
import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../app_notification.dart';
import 'pressable.dart';

/// One past notification, kept for the notification center.
@immutable
class NoticeRecord {
  const NoticeRecord(this.message, this.kind, this.time);
  final String message;
  final NoticeKind kind;
  final DateTime time;
}

/// The session's notification history (newest first, at most 50) and how
/// many arrived since the center was last opened.
abstract final class NoticeHistory {
  static final items = ValueNotifier<List<NoticeRecord>>(const []);
  static final unread = ValueNotifier<int>(0);

  static void add(String message, NoticeKind kind) {
    items.value = [
      NoticeRecord(message, kind, DateTime.now()),
      ...items.value,
    ].take(50).toList();
    unread.value++;
  }

  static void clear() {
    items.value = const [];
    unread.value = 0;
  }
}

/// Status disc colours shared by the toast and the center.
(Color, Color, IconData) noticeStyle(AppPalette p, NoticeKind kind) =>
    switch (kind) {
      NoticeKind.info => (p.infoBg, p.infoFg, LucideIcons.info),
      NoticeKind.success => (p.successBg, p.successFg, LucideIcons.circleCheck),
      NoticeKind.warning =>
        p.isDark
            ? (
                const Color(0x80973C00),
                const Color(0xFFFFD230),
                LucideIcons.triangleAlert,
              )
            : (
                const Color(0xFFFEF3C6),
                const Color(0xFFE17100),
                LucideIcons.triangleAlert,
              ),
      NoticeKind.error => (p.errorBg, p.errorFg, LucideIcons.circleAlert),
    };

/// Notification Center: a bell with an unread badge that pops in,
/// opening a 340px card anchored under it (radius 16, dropdown shadow,
/// 150 ms scale-and-fade from the bell) listing this session's notices.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, this.size = 36});
  final double size;

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell>
    with SingleTickerProviderStateMixin {
  final _link = LayerLink();
  final _portal = OverlayPortalController();
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: Motion.fast,
    reverseDuration: const Duration(milliseconds: 110),
  );

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_portal.isShowing) {
      _close();
    } else {
      NoticeHistory.unread.value = 0;
      _portal.show();
      _anim.forward(from: 0);
      setState(() {});
    }
  }

  Future<void> _close() async {
    await _anim.reverse();
    if (mounted && _portal.isShowing) {
      _portal.hide();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final label = context.tr('Notifications');
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => _panel(context),
      child: CompositedTransformTarget(
        link: _link,
        child: AppTooltip(
          message: label,
          child: AppPressable(
            onTap: _toggle,
            pressScale: 1,
            semanticLabel: label,
            builder: (context, st) => AnimatedContainer(
              duration: Motion.fast,
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Rad.btn),
                color: _portal.isShowing || st.hover
                    ? p.bgSecondaryHover
                    : Colors.transparent,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    LucideIcons.bell,
                    size: 18,
                    color: st.hover || _portal.isShowing
                        ? p.iconPrimary
                        : p.iconSecondary,
                  ),
                  Positioned(
                    top: widget.size / 2 - 10,
                    right: widget.size / 2 - 10,
                    child: ValueListenableBuilder<int>(
                      valueListenable: NoticeHistory.unread,
                      builder: (context, n, _) => AnimatedScale(
                        scale: n > 0 ? 1 : 0,
                        duration: Motion.normal,
                        curve: Curves.easeOutBack,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: p.accentShade(500),
                            shape: BoxShape.circle,
                            border: Border.all(color: p.sidebarBg, width: 1.5),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final p = context.palette;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _close,
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          offset: const Offset(-8, 8),
          showWhenUnlinked: false,
          child: Align(
            alignment: Alignment.topLeft,
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, child) {
                final t = Motion.out.transform(_anim.value);
                return Opacity(
                  opacity: _anim.value,
                  child: Transform.scale(
                    scale: .96 + .04 * t,
                    alignment: Alignment.topLeft,
                    child: child,
                  ),
                );
              },
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  width: 340,
                  constraints: const BoxConstraints(maxHeight: 440),
                  decoration: BoxDecoration(
                    color: p.bgPrimary,
                    borderRadius: BorderRadius.circular(Rad.xl),
                    border: Border.all(color: p.borderBtn),
                    boxShadow: [...p.shadowDropdown, ...p.shadowLg],
                  ),
                  child: ValueListenableBuilder<List<NoticeRecord>>(
                    valueListenable: NoticeHistory.items,
                    builder: (context, items, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
                          child: Row(
                            children: [
                              Text(
                                context.tr('Notifications'),
                                style: AppTheme.ts(
                                  Fs.body,
                                  weight: FontWeight.w500,
                                  color: p.text,
                                ),
                              ),
                              const Spacer(),
                              if (items.isNotEmpty)
                                TextButton(
                                  onPressed: NoticeHistory.clear,
                                  child: Text(context.tr('Clear all')),
                                ),
                            ],
                          ),
                        ),
                        Container(height: 1, color: p.separator),
                        if (items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 36),
                            child: Column(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: p.bgTertiary,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    LucideIcons.bellOff,
                                    size: 18,
                                    color: p.iconTertiary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  context.tr('No notifications yet'),
                                  style: AppTheme.ts(
                                    Fs.body,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Flexible(
                            child: ListView.builder(
                              shrinkWrap: true,
                              padding: const EdgeInsets.all(6),
                              itemCount: items.length,
                              itemBuilder: (context, i) =>
                                  _Row(record: items[i], index: i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.record, required this.index});
  final NoticeRecord record;
  final int index;

  String _ago(BuildContext context) {
    final d = DateTime.now().difference(record.time);
    if (d.inSeconds < 60) return context.tr('Just now');
    if (d.inMinutes < 60) {
      return context.tr('{n} min ago', {'n': d.inMinutes});
    }
    return context.tr('{n} h ago', {'n': d.inHours});
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (bg, fg, icon) = noticeStyle(p, record.kind);
    // Rows cascade in, 30 ms apart.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 220 + 30 * index.clamp(0, 8)),
      curve: Motion.out,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - t)),
          child: child,
        ),
      ),
      child: AppPressable(
        pressScale: 1,
        builder: (context, st) => AnimatedContainer(
          duration: Motion.fast,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: st.hover ? p.menuHover : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.btn),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                child: Icon(icon, size: 16, color: fg),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record.message,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.ts(
                        Fs.small,
                        weight: FontWeight.w500,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _ago(context),
                      style: AppTheme.ts(Fs.caption, color: p.textFaint),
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
}
