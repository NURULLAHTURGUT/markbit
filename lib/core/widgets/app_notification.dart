import 'dart:async';
import 'dart:collection';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../l10n/app_strings.dart';
import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'kit/button.dart';
import 'kit/notification_center.dart';

enum NoticeKind { info, success, warning, error }

/// One compact, animated notification queue per root overlay.
abstract final class AppNotifications {
  static final _queues = Expando<_NoticeQueue>();
  static void show(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
    NoticeKind kind = NoticeKind.info,
    OverlayState? overlay,
  }) {
    final target = overlay ?? Overlay.maybeOf(context, rootOverlay: true);
    if (target == null || !target.mounted) return;
    NoticeHistory.add(message, kind);
    final queue = _queues[target] ??= _NoticeQueue(target);
    queue.add(_Notice(message, actionLabel, onAction, duration, kind));
  }
}

class _Notice {
  const _Notice(
    this.message,
    this.actionLabel,
    this.action,
    this.duration,
    this.kind,
  );
  final String message;
  final String? actionLabel;
  final VoidCallback? action;
  final Duration duration;
  final NoticeKind kind;
}

class _NoticeQueue {
  _NoticeQueue(this.overlay);
  final OverlayState overlay;
  final Queue<_Notice> pending = Queue();
  OverlayEntry? entry;
  String? currentMessage;
  void add(_Notice notice) {
    if (notice.message == currentMessage ||
        pending.any((n) => n.message == notice.message)) {
      return;
    }
    if (pending.length >= 10) pending.removeFirst();
    pending.add(notice);
    if (entry == null) _next();
  }

  void _next() {
    if (!overlay.mounted) {
      pending.clear();
      return;
    }
    if (pending.isEmpty) return;
    final notice = pending.removeFirst();
    currentMessage = notice.message;
    entry = OverlayEntry(
      builder: (_) => _NotificationCard(
        notice: notice,
        onDone: () {
          entry?.remove();
          entry?.dispose();
          entry = null;
          currentMessage = null;
          _next();
        },
      ),
    );
    overlay.insert(entry!);
  }
}

class _NotificationCard extends StatefulWidget {
  const _NotificationCard({required this.notice, required this.onDone});
  final _Notice notice;
  final VoidCallback onDone;
  @override
  State<_NotificationCard> createState() => _NotificationCardState();
}

class _NotificationCardState extends State<_NotificationCard>
    with TickerProviderStateMixin {
  late final AnimationController _animation;

  /// Closes the card after the notice's duration. Hovering holds it.
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 160),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        _animation.value = 1;
      } else {
        _animation.forward();
      }
      _resume();
    });
  }

  void _resume() {
    _timer?.cancel();
    if (!_closing) _timer = Timer(widget.notice.duration, _close);
  }

  Future<void> _close() async {
    if (_closing || !mounted) return;
    _closing = true;
    _timer?.cancel();
    if (!MediaQuery.disableAnimationsOf(context)) await _animation.reverse();
    if (mounted) widget.onDone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = widget.notice;
    final (color, icon) = noticeStyle(p, n.kind);
    // A slightly raised surface so the toast separates from dark editors.
    final surface = p.isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: .05), p.bgPrimary)
        : p.bgPrimary;
    final card = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 240, minHeight: 48),
      child: Container(
        key: const ValueKey('app-notification'),
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
        decoration: ShapeDecoration(
          color: surface,
          shadows: [
            ...p.shadowDropdown,
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? .35 : .08),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Rad.lg),
            side: BorderSide(
              color: p.isDark
                  ? Colors.white.withValues(alpha: .08)
                  : p.borderBtn,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: Sp.md),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  n.message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.text,
                    fontSize: Fs.small,
                    fontWeight: FontWeight.w500,
                    height: Fs.lineHeight(Fs.small),
                  ),
                ),
              ),
            ),
            if (n.actionLabel != null) ...[
              const SizedBox(width: 12),
              AppButton(
                size: AppButtonSize.small,
                variant: AppButtonVariant.secondary,
                label: n.actionLabel!,
                onPressed: () async {
                  await _close();
                  n.action?.call();
                },
              ),
            ],
            const SizedBox(width: Sp.lg),
            Container(
              width: 1,
              height: 20,
              color: p.isDark
                  ? Colors.white.withValues(alpha: .08)
                  : p.separator,
            ),
            const SizedBox(width: Sp.sm),
            AppCloseButton(
              size: 20,
              tooltip: context.tr('Dismiss notification'),
              onPressed: _close,
            ),
          ],
        ),
      ),
    );
    final curved = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    // Bottom right, clear of the status bar: out of the way of the toolbars,
    // the title and the text being written.
    return Positioned(
      left: 0,
      right: 0,
      bottom: MediaQuery.viewInsetsOf(context).bottom,
      child: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.bottomRight,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Sp.lg,
              0,
              Sp.lg,
              Density.controlSm + Sp.lg,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AnimatedBuilder(
                animation: curved,
                builder: (context, child) {
                  final t = curved.value;
                  final closing = _animation.status == AnimationStatus.reverse;
                  final dy = (1 - t) * (closing ? 10 : 18);
                  final scale = 1 - (1 - t) * (closing ? .03 : .05);
                  return Opacity(
                    opacity: t.clamp(0, 1),
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(scale: scale, child: child),
                    ),
                  );
                },
                child: MouseRegion(
                  onEnter: (_) => _timer?.cancel(),
                  onExit: (_) => _resume(),
                  child: GestureDetector(
                    onVerticalDragEnd: (_) => _close(),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Semantics(liveRegion: true, child: card),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
