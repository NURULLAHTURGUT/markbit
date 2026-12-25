import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import 'pressable.dart';
import 'text_menu.dart';

/// One option of an [AppSelect].
@immutable
class AppSelectItem<T> {
  const AppSelectItem(this.value, this.label, {this.icon});
  final T value;
  final String label;
  final IconData? icon;
}

/// A filled, bordered trigger with a keyboard-accessible list of options.
class AppSelect<T> extends StatefulWidget {
  const AppSelect({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.label,
    this.hint,
    this.height = Density.control,
    this.menuMaxHeight = 280,
  });

  final T? value;
  final List<AppSelectItem<T>> items;
  final ValueChanged<T>? onChanged;

  /// Section label drawn above the trigger.
  final String? label;
  final String? hint;
  final double height;
  final double menuMaxHeight;

  @override
  State<AppSelect<T>> createState() => _AppSelectState<T>();
}

class _AppSelectState<T> extends State<AppSelect<T>>
    with SingleTickerProviderStateMixin {
  static const _gap = Sp.xs;
  static const _rowHeight = Density.control + 2;
  final _triggerKey = GlobalKey();
  final _link = LayerLink();
  final _portal = OverlayPortalController();
  final _focus = FocusNode(debugLabel: 'AppSelect', skipTraversal: true);
  final _scroll = ScrollController();
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: Motion.fast,
    reverseDuration: const Duration(milliseconds: 100),
  );
  int _active = -1;
  double _width = 0;
  double _menuHeight = 0;
  bool _opensAbove = false;
  bool _closing = false;

  int get _selectedIndex =>
      widget.items.indexWhere((i) => i.value == widget.value);

  @override
  void dispose() {
    _anim.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _open() {
    if (widget.onChanged == null || widget.items.isEmpty) return;
    final box = _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final media = MediaQuery.of(context);
    final top = overlayPoint(context, box.localToGlobal(Offset.zero)).dy;
    final bottom = top + box.size.height;
    final above = top - media.padding.top - _gap;
    final below =
        media.size.height -
        media.padding.bottom -
        media.viewInsets.bottom -
        bottom -
        _gap;
    final desired = math.min(
      widget.menuMaxHeight,
      widget.items.length * _rowHeight + Sp.sm,
    );
    _opensAbove = below < desired && above > below;
    _menuHeight = math.min(desired, math.max(0, _opensAbove ? above : below));
    if (_menuHeight == 0) return;
    _width = box.size.width;
    _activate(_selectedIndex < 0 ? 0 : _selectedIndex);
    _portal.show();
    _anim.forward(from: 0);
    if (!_focus.hasFocus) _focus.requestFocus();
  }

  Future<void> _close() async {
    if (!_portal.isShowing || _closing) return;
    _closing = true;
    try {
      await _anim.reverse().orCancel;
    } on TickerCanceled {
      return;
    } finally {
      _closing = false;
    }
    if (!mounted) return;
    _portal.hide();
    setState(() {});
  }

  void _activate(int index) {
    setState(() => _active = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final top = _active * _rowHeight + Sp.xs;
      final bottom = top + _rowHeight;
      final offset = position.pixels;
      if (top < offset || bottom > offset + position.viewportDimension) {
        final target = top < offset ? top : bottom - position.viewportDimension;
        _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
      }
    });
  }

  void _choose(int index) {
    if (_closing || index < 0 || index >= widget.items.length) return;
    final item = widget.items[index];
    _close();
    if (item.value != widget.value) widget.onChanged?.call(item.value);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    final open = _portal.isShowing;
    if (!open) {
      if (k == LogicalKeyboardKey.arrowDown ||
          k == LogicalKeyboardKey.arrowUp ||
          k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.space) {
        _open();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final n = widget.items.length;
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.tab) {
      _close();
      return k == LogicalKeyboardKey.tab
          ? KeyEventResult.ignored
          : KeyEventResult.handled;
    }
    if (n == 0 || _closing) return KeyEventResult.handled;
    if (k == LogicalKeyboardKey.arrowDown) {
      _activate((_active + 1) % n);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _activate((_active - 1 + n) % n);
    } else if (k == LogicalKeyboardKey.home) {
      _activate(0);
    } else if (k == LogicalKeyboardKey.end) {
      _activate(n - 1);
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.space) {
      if (_active >= 0) _choose(_active);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sel = _selectedIndex;
    final current = sel < 0 ? null : widget.items[sel];
    final enabled = widget.onChanged != null;

    final trigger = CompositedTransformTarget(
      key: _triggerKey,
      link: _link,
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        onFocusChange: (f) {
          if (!f) _close();
          setState(() {});
        },
        child: AppPressable(
          onTap: enabled ? (_portal.isShowing ? _close : _open) : null,
          semanticLabel: widget.label == null
              ? null
              : [widget.label!, ?current?.label].join(', '),
          pressScale: 1,
          builder: (context, st) {
            final focused = _portal.isShowing || _focus.hasFocus;
            return AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              height: widget.height,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: p.fill,
                border: Border.all(
                  color: focused
                      ? p.accent
                      : (st.hover ? p.borderBtnHover : p.border),
                ),
                borderRadius: BorderRadius.circular(Rad.btn),
                boxShadow: [
                  if (focused)
                    BoxShadow(
                      color: p.focusRing.withValues(alpha: .18),
                      spreadRadius: 3,
                    ),
                ],
              ),
              child: Row(
                children: [
                  if (current?.icon != null) ...[
                    Icon(current!.icon, size: Density.icon, color: p.textMuted),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      current?.label ?? widget.hint ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.ts(
                        Fs.small,
                        weight: FontWeight.w500,
                        color: current == null
                            ? p.textDisabled
                            : enabled
                            ? p.text
                            : p.textMuted,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _portal.isShowing ? .5 : 0,
                    duration: Motion.normal,
                    curve: Motion.curve,
                    child: Icon(
                      LucideIcons.chevronDown,
                      size: Density.iconSm,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    final field = OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => _menu(context, p),
      child: trigger,
    );

    if (widget.label == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.label!,
          style: AppTheme.ts(Fs.small, weight: FontWeight.w600, color: p.text),
        ),
        const SizedBox(height: 6),
        field,
      ],
    );
  }

  Widget _menu(BuildContext context, AppPalette p) {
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
          targetAnchor: _opensAbove ? Alignment.topLeft : Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          offset: Offset(0, _opensAbove ? -_menuHeight - _gap : _gap),
          showWhenUnlinked: false,
          child: Align(
            alignment: Alignment.topLeft,
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, child) {
                final t = Motion.out.transform(_anim.value);
                return Opacity(
                  opacity: _anim.value,
                  child: Transform.translate(
                    offset: Offset(0, -4 * (1 - t)),
                    child: Transform.scale(
                      scale: .96 + .04 * t,
                      alignment: Alignment.topCenter,
                      child: child,
                    ),
                  ),
                );
              },
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  width: _width,
                  constraints: BoxConstraints(maxHeight: _menuHeight),
                  decoration: BoxDecoration(
                    color: p.bgPrimary,
                    borderRadius: BorderRadius.circular(Rad.lg),
                    border: Border.all(color: p.borderBtn),
                    boxShadow: p.shadowDropdown,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Rad.lg),
                    child: ListView.builder(
                      padding: const EdgeInsets.all(Sp.xs),
                      controller: _scroll,
                      itemExtent: _rowHeight,
                      shrinkWrap: true,
                      itemCount: widget.items.length,
                      itemBuilder: (context, i) => _row(p, i),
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

  Widget _row(AppPalette p, int i) {
    final item = widget.items[i];
    final chosen = i == _selectedIndex;
    return MouseRegion(
      onEnter: (_) => setState(() => _active = i),
      child: AppPressable(
        onTap: () => _choose(i),
        pressScale: 1,
        selected: chosen,
        builder: (context, st) => AnimatedContainer(
          duration: Motion.fast,
          height: 32,
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: i == _active ? p.menuHover : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.btn),
          ),
          child: Row(
            children: [
              if (item.icon != null) ...[
                Icon(item.icon, size: 18, color: p.iconSecondary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.ts(
                    Fs.small,
                    weight: FontWeight.w500,
                    color: p.text,
                  ),
                ),
              ),
              AnimatedScale(
                scale: chosen ? 1 : 0,
                duration: Motion.fast,
                curve: Motion.out,
                child: Icon(LucideIcons.check, size: 16, color: p.accentText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
