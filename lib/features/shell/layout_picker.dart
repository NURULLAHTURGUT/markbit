// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/shortcuts.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/kit/pressable.dart';

IconData layoutIcon(WorkspaceLayout? layout) => switch (layout) {
  WorkspaceLayout.sidebarNote || null => LucideIcons.panelLeft,
  WorkspaceLayout.listNote => LucideIcons.columns2,
  WorkspaceLayout.noteOnly => LucideIcons.square,
};

/// The single layout button in the note toolbar. It shows the current
/// arrangement and opens a popover with the three layouts as small window
/// sketches: sidebar + note (the main one), note list + note, note only.
class LayoutPickerButton extends ConsumerStatefulWidget {
  const LayoutPickerButton({super.key});

  @override
  ConsumerState<LayoutPickerButton> createState() => _LayoutPickerButtonState();
}

class _LayoutPickerButtonState extends ConsumerState<LayoutPickerButton> {
  final _link = LayerLink();
  final _portal = OverlayPortalController();

  void _toggle() => setState(_portal.toggle);

  void _close() {
    if (_portal.isShowing) setState(_portal.hide);
  }

  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(workspaceLayoutProvider);
    final key = ref.watch(shortcutsProvider)[AppShortcut.toggleSidebar]?.label;
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) => _LayoutPopover(
          link: _link,
          current: layout,
          shortcut: key,
          onClose: _close,
          onPick: (l) {
            _close();
            ref.read(layoutActionsProvider).apply(l);
          },
        ),
        child: TapRegion(
          groupId: _link,
          child: AppIconButton(
            key: const ValueKey('layout-picker'),
            icon: layoutIcon(layout),
            tooltip: [context.tr('Layout'), ?key].join('   '),
            active: _portal.isShowing,
            onPressed: _toggle,
          ),
        ),
      ),
    );
  }
}

class _LayoutPopover extends StatelessWidget {
  const _LayoutPopover({
    required this.link,
    required this.current,
    required this.shortcut,
    required this.onClose,
    required this.onPick,
  });

  final LayerLink link;
  final WorkspaceLayout? current;
  final String? shortcut;
  final VoidCallback onClose;
  final ValueChanged<WorkspaceLayout> onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Stack(
      children: [
        CompositedTransformFollower(
          link: link,
          targetAnchor: Alignment.bottomLeft,
          offset: const Offset(0, 6),
          child: TapRegion(
            groupId: link,
            onTapOutside: (_) => onClose(),
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): onClose,
              },
              child: Focus(
                autofocus: true,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    key: const ValueKey('layout-popover'),
                    decoration: BoxDecoration(
                      color: p.elevated,
                      borderRadius: BorderRadius.circular(Rad.lg),
                      border: Border.all(color: p.border),
                      boxShadow: p.shadowDropdown,
                    ),
                    padding: const EdgeInsets.all(Sp.sm),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              Sp.xs,
                              Sp.xs,
                              Sp.xs,
                              Sp.sm,
                            ),
                            child: Text(
                              context.tr('Layout'),
                              style: TextStyle(
                                color: p.textMuted,
                                fontSize: Fs.caption,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: Sp.xs,
                            children: [
                              for (final l in WorkspaceLayout.values)
                                _LayoutCard(
                                  layout: l,
                                  selected: l == current,
                                  onTap: () => onPick(l),
                                ),
                            ],
                          ),
                          if (shortcut != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                Sp.xs,
                                Sp.sm,
                                Sp.xs,
                                Sp.xs,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: Sp.sm,
                                children: [
                                  _Kbd(shortcut!),
                                  Text(
                                    context.tr('Next layout'),
                                    style: TextStyle(
                                      color: p.textMuted,
                                      fontSize: Fs.caption,
                                    ),
                                  ),
                                ],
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
        ),
      ],
    );
  }
}

class _LayoutCard extends StatelessWidget {
  const _LayoutCard({
    required this.layout,
    required this.selected,
    required this.onTap,
  });

  final WorkspaceLayout layout;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      key: ValueKey('layout-${layout.name}'),
      onTap: onTap,
      semanticLabel: context.tr(layout.label),
      builder: (context, st) => AnimatedContainer(
        duration: Motion.fast,
        width: 132,
        padding: const EdgeInsets.all(Sp.sm),
        decoration: BoxDecoration(
          color: st.hovered ? p.menuHover : p.menuHover.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(Rad.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Sp.sm,
          children: [
            AnimatedContainer(
              duration: Motion.fast,
              height: 72,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Rad.sm + 1),
                border: Border.all(
                  color: selected ? p.accent : p.border,
                  width: selected ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Rad.sm),
                child: _Sketch(layout: layout),
              ),
            ),
            Row(
              spacing: Sp.xs,
              children: [
                Expanded(
                  child: Text(
                    context.tr(layout.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.text,
                      fontSize: Fs.small,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (selected)
                  Icon(LucideIcons.check, size: 14, color: p.accent),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A tiny window drawn with boxes: panel columns on the left and a note with
/// a heading and text lines.
class _Sketch extends StatelessWidget {
  const _Sketch({required this.layout});

  final WorkspaceLayout layout;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ink = p.textFaint.withValues(alpha: p.isDark ? .45 : .35);
    Widget bar(double w, {double h = 4, Color? color}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: color ?? ink,
        borderRadius: BorderRadius.circular(2),
      ),
    );

    final note = Padding(
      padding: EdgeInsets.fromLTRB(
        layout == WorkspaceLayout.noteOnly ? 22 : 8,
        10,
        8,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 5,
        children: [
          bar(34, h: 6, color: p.textMuted.withValues(alpha: .55)),
          const SizedBox(height: 1),
          bar(56),
          bar(48),
          bar(52),
          bar(30),
        ],
      ),
    );

    final panel = switch (layout) {
      WorkspaceLayout.sidebarNote => Container(
        width: 30,
        padding: const EdgeInsets.fromLTRB(5, 8, 5, 0),
        decoration: BoxDecoration(
          color: p.sidebarBg,
          border: Border(right: BorderSide(color: p.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 5,
          children: [
            bar(14, color: p.textMuted.withValues(alpha: .5)),
            bar(18),
            bar(16),
            bar(18),
            bar(12),
          ],
        ),
      ),
      WorkspaceLayout.listNote => Container(
        width: 40,
        padding: const EdgeInsets.fromLTRB(5, 8, 5, 0),
        decoration: BoxDecoration(
          color: p.listBg,
          border: Border(right: BorderSide(color: p.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: i == 0 ? p.selection : null,
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [bar(20, h: 3), bar(14, h: 3)],
                ),
              ),
          ],
        ),
      ),
      WorkspaceLayout.noteOnly => null,
    };

    return ColoredBox(
      color: p.editorBg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?panel,
          Expanded(child: note),
        ],
      ),
    );
  }
}

class _Kbd extends StatelessWidget {
  const _Kbd(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(Rad.xs),
        border: Border.all(color: p.border),
      ),
      child: Text(
        label,
        style: TextStyle(color: p.textMuted, fontSize: Fs.caption - 1),
      ),
    );
  }
}
