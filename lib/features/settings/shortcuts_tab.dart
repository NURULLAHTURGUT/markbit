import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../application/shortcuts.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/modal.dart';
import 'settings_section.dart';

Iterable<({String title, String keys})> get _fixedRows sync* {
  for (final entry in FixedShortcut.values) {
    if (entry == FixedShortcut.zoomOut) continue;
    yield entry == FixedShortcut.zoomIn
        ? (title: 'Zoom the interface in / out', keys: 'Ctrl++ / Ctrl+-')
        : (title: entry.label, keys: entry.keysLabel);
  }
}

Iterable<String> get fixedShortcutTitles => _fixedRows.map((row) => row.title);

typedef _CaptureResult = ({KeyCombo combo, List<AppShortcut> replaced});

/// Settings -> Keyboard shortcuts: every action with its key, rebindable.
class ShortcutsTab extends ConsumerWidget {
  const ShortcutsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final keys = ref.watch(shortcutsProvider);
    final custom = ref.watch(settingsProvider.select((s) => s.shortcuts));

    Future<void> edit(AppShortcut action, {bool reset = false}) async {
      final defaults = shortcutConflicts(action, action.defaultCombo, keys);
      final _CaptureResult? result;
      if (reset &&
          defaults.isEmpty &&
          FixedShortcut.conflict(action.defaultCombo) == null) {
        result = (combo: action.defaultCombo, replaced: const []);
      } else {
        result = await showAppDialog<_CaptureResult>(
          context: context,
          builder: (_) => _CaptureDialog(
            action: action,
            current: keys,
            initial: reset ? action.defaultCombo : null,
          ),
        );
      }
      if (result == null || !context.mounted) return;
      final combo = result.combo;
      final conflicts = shortcutConflicts(
        action,
        combo,
        ref.read(shortcutsProvider),
      );
      if (conflicts.any((other) => !result!.replaced.contains(other))) return;
      ref.read(settingsProvider.notifier).update((s) {
        final next = {
          ...s.shortcuts,
          for (final other in conflicts)
            other.name: KeyCombo.unbound.serialize(),
        };
        if (combo == action.defaultCombo) {
          next.remove(action.name);
        } else {
          next[action.name] = combo.serialize();
        }
        return s.copyWith(shortcuts: next);
      });
    }

    Widget row(AppShortcut action) {
      final changed = custom.containsKey(action.name);
      final combo = keys[action]!;
      return InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        onTap: () => edit(action),
        child: SettingsRow(
          context.tr(action.label),
          trailing: Wrap(
            spacing: Sp.xs,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (changed)
                IconButton(
                  tooltip: context.tr('Reset to default'),
                  visualDensity: VisualDensity.compact,
                  iconSize: Density.icon,
                  icon: Icon(LucideIcons.undo2, color: p.textMuted),
                  onPressed: () => edit(action, reset: true),
                ),
              if (combo.isBound)
                KeyCap(combo.label, highlighted: changed)
              else
                Text(
                  context.tr('Unassigned'),
                  style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: Sp.md),
          child: Text(
            context.tr('Click an action and press the new key combination.'),
            style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
          ),
        ),
        SettingsGroup(
          context.tr('General'),
          actions: [
            if (custom.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => ref
                    .read(settingsProvider.notifier)
                    .update((s) => s.copyWith(shortcuts: const {})),
                icon: const Icon(LucideIcons.rotateCcw, size: Density.icon),
                label: Text(context.tr('Reset all shortcuts')),
              ),
          ],
          children: [
            for (final action in AppShortcut.values)
              if (!action.editorOnly) row(action),
          ],
        ),
        const SizedBox(height: Sp.xxl),
        SettingsGroup(
          context.tr('Editor'),
          children: [
            for (final action in AppShortcut.values)
              if (action.editorOnly) row(action),
          ],
        ),
        const SizedBox(height: Sp.xxl),
        SettingsGroup(
          context.tr('Fixed'),
          children: [
            for (final row in _fixedRows)
              SettingsRow(context.tr(row.title), trailing: KeyCap(row.keys)),
          ],
        ),
      ],
    );
  }
}

/// A key combination drawn like keyboard keys.
class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key, this.highlighted = false});
  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Wrap(
      spacing: 3,
      children: [
        for (final part in label.split('+'))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: highlighted ? p.accent.withValues(alpha: .14) : p.codeBg,
              borderRadius: BorderRadius.circular(Rad.xs),
              border: Border(
                top: BorderSide(color: p.border),
                left: BorderSide(color: p.border),
                right: BorderSide(color: p.border),
                bottom: BorderSide(color: p.border, width: 2),
              ),
            ),
            child: Text(
              part,
              style: TextStyle(
                color: highlighted ? p.accent : p.text,
                fontSize: Fs.caption,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

/// Waits for a key combination and reports conflicts.
class _CaptureDialog extends StatefulWidget {
  const _CaptureDialog({
    required this.action,
    required this.current,
    this.initial,
  });
  final AppShortcut action;
  final Map<AppShortcut, KeyCombo> current;
  final KeyCombo? initial;

  @override
  State<_CaptureDialog> createState() => _CaptureDialogState();
}

class _CaptureDialogState extends State<_CaptureDialog> {
  final _focus = FocusNode();
  late KeyCombo? _combo = widget.initial;
  late FixedShortcut? _reserved = widget.initial == null
      ? null
      : FixedShortcut.conflict(widget.initial!);

  static final _modifiers = {
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.meta,
  };

  static final _functionKey = RegExp(r'^F(?:[1-9]|1[0-9]|2[0-4])$');

  void _record(KeyCombo? combo, {FixedShortcut? fixed}) {
    setState(() {
      _combo = combo;
      _reserved = fixed;
    });
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final key = event.logicalKey;
    if (_modifiers.contains(key)) return KeyEventResult.handled;
    final kb = HardwareKeyboard.instance;
    final combo = KeyCombo(
      key,
      control: kb.isControlPressed,
      shift: kb.isShiftPressed,
      alt: kb.isAltPressed,
      meta: kb.isMetaPressed,
    );
    if (key == LogicalKeyboardKey.escape &&
        !combo.hasModifier &&
        !combo.shift) {
      Navigator.pop(context);
      return KeyEventResult.handled;
    }
    _record(
      combo,
      fixed: FixedShortcut.conflict(combo, event: event, keyboard: kb),
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final combo = _combo;
    // Plain letters would stop typing; require a modifier or function key.
    final usable =
        combo != null &&
        _reserved == null &&
        (combo.hasModifier || _functionKey.hasMatch(combo.key.keyLabel));
    final conflicts = combo == null
        ? const <AppShortcut>[]
        : shortcutConflicts(widget.action, combo, widget.current).toList();
    final hasConflict = _reserved != null || conflicts.isNotEmpty;
    return AppDialog(
      icon: LucideIcons.keyboard,
      title: context.tr(widget.action.label),
      subtitle: context.tr('Press the new key combination. Esc cancels.'),
      width: 420,
      content: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.codeBg,
                borderRadius: BorderRadius.circular(Rad.md),
                border: Border.all(color: p.accent.withValues(alpha: .5)),
              ),
              child: combo == null
                  ? Text(
                      context.tr('Waiting for keys…'),
                      style: TextStyle(color: p.textFaint),
                    )
                  : KeyCap(combo.label, highlighted: true),
            ),
            const SizedBox(height: Sp.sm),
            if (_reserved case final reserved?)
              Text(
                context.tr(
                  'Reserved for “{action}”. Choose a different shortcut.',
                  {'action': context.tr(reserved.label)},
                ),
                style: TextStyle(color: p.warning, fontSize: Fs.small),
              )
            else if (combo != null && !usable)
              Text(
                context.tr(
                  'Add Ctrl, Alt or Cmd so the key can still be typed.',
                ),
                style: TextStyle(color: p.danger, fontSize: Fs.small),
              )
            else
              for (final conflict in conflicts)
                Text(
                  context.tr('Already used by “{action}”.', {
                    'action': context.tr(conflict.label),
                  }),
                  style: TextStyle(color: p.warning, fontSize: Fs.small),
                ),
          ],
        ),
      ),
      footerLeading: TextButton(
        onPressed: () {
          final combo = widget.action.defaultCombo;
          final conflicts = shortcutConflicts(
            widget.action,
            combo,
            widget.current,
          );
          final fixed = FixedShortcut.conflict(combo);
          if (conflicts.isEmpty && fixed == null) {
            Navigator.pop<_CaptureResult>(context, (
              combo: combo,
              replaced: const [],
            ));
          } else {
            _record(combo, fixed: fixed);
          }
        },
        child: Text(context.tr('Default')),
      ),
      actions: [
        if (hasConflict)
          AppButton.secondary(
            label: context.tr('Choose another'),
            onPressed: () => _record(null),
          )
        else
          const DialogCancelButton(),
        if (_reserved == null)
          AppButton.primary(
            label: context.tr(conflicts.isEmpty ? 'Save' : 'Replace'),
            onPressed: usable
                ? () => Navigator.pop<_CaptureResult>(context, (
                    combo: combo,
                    replaced: conflicts,
                  ))
                : null,
          ),
      ],
    );
  }
}
