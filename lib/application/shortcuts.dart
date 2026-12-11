import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// A key with modifiers, e.g. Ctrl+Shift+K. Stored as `ctrl+shift+k`.
@immutable
class KeyCombo {
  const KeyCombo(
    this.key, {
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  static const unbound = KeyCombo(LogicalKeyboardKey(0));

  /// Ctrl on Windows/Linux, Cmd on macOS.
  factory KeyCombo.mod(
    LogicalKeyboardKey key, {
    bool shift = false,
    bool alt = false,
  }) {
    final mac = !kIsWeb && Platform.isMacOS;
    return KeyCombo(key, control: !mac, meta: mac, shift: shift, alt: alt);
  }

  final LogicalKeyboardKey key;
  final bool control, shift, alt, meta;
  bool get isBound => key != unbound.key;

  SingleActivator get activator => SingleActivator(
    key,
    control: control,
    shift: shift,
    alt: alt,
    meta: meta,
  );

  bool get hasModifier => control || alt || meta;

  /// Whether [event] (a key down) is this combination.
  bool accepts(KeyEvent event, HardwareKeyboard keyboard) =>
      isBound &&
      event.logicalKey == key &&
      keyboard.isControlPressed == control &&
      keyboard.isShiftPressed == shift &&
      keyboard.isAltPressed == alt &&
      keyboard.isMetaPressed == meta;

  String serialize() => !isBound
      ? 'unbound'
      : [
          if (control) 'ctrl',
          if (meta) 'meta',
          if (alt) 'alt',
          if (shift) 'shift',
          '${key.keyId}',
        ].join('+');

  static KeyCombo? parse(String raw) {
    if (raw == 'unbound') return unbound;
    final parts = raw.split('+');
    final id = int.tryParse(parts.last);
    if (id == null) return null;
    final key = LogicalKeyboardKey.findKeyByKeyId(id);
    if (key == null) return null;
    return KeyCombo(
      key,
      control: parts.contains('ctrl'),
      meta: parts.contains('meta'),
      alt: parts.contains('alt'),
      shift: parts.contains('shift'),
    );
  }

  /// Human readable, e.g. "Ctrl+Shift+K".
  String get label {
    if (!isBound) return '';
    final mac = !kIsWeb && Platform.isMacOS;
    final name = switch (key) {
      LogicalKeyboardKey.space => 'Space',
      LogicalKeyboardKey.enter => 'Enter',
      LogicalKeyboardKey.tab => 'Tab',
      LogicalKeyboardKey.escape => 'Esc',
      LogicalKeyboardKey.backslash => r'\',
      LogicalKeyboardKey.comma => ',',
      LogicalKeyboardKey.period => '.',
      LogicalKeyboardKey.slash => '/',
      LogicalKeyboardKey.arrowLeft => '←',
      LogicalKeyboardKey.arrowRight => '→',
      LogicalKeyboardKey.arrowUp => '↑',
      LogicalKeyboardKey.arrowDown => '↓',
      _ => key.keyLabel.length == 1 ? key.keyLabel.toUpperCase() : key.keyLabel,
    };
    return [
      if (control) 'Ctrl',
      if (meta) mac ? 'Cmd' : 'Win',
      if (alt) mac ? 'Option' : 'Alt',
      if (shift) 'Shift',
      name,
    ].join('+');
  }

  @override
  bool operator ==(Object other) =>
      other is KeyCombo &&
      other.key == key &&
      other.control == control &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(key, control, shift, alt, meta);
}

/// Fixed keys listed in Settings and used by the workspace.
enum FixedShortcut {
  goToTab('Alt+1…9', 'Go to tab 1–9 (9 = last)', [
    SingleActivator(LogicalKeyboardKey.digit1, alt: true),
    SingleActivator(LogicalKeyboardKey.digit2, alt: true),
    SingleActivator(LogicalKeyboardKey.digit3, alt: true),
    SingleActivator(LogicalKeyboardKey.digit4, alt: true),
    SingleActivator(LogicalKeyboardKey.digit5, alt: true),
    SingleActivator(LogicalKeyboardKey.digit6, alt: true),
    SingleActivator(LogicalKeyboardKey.digit7, alt: true),
    SingleActivator(LogicalKeyboardKey.digit8, alt: true),
    SingleActivator(LogicalKeyboardKey.digit9, alt: true),
  ]),
  nextField('Tab', 'Next table cell, next template field', [
    SingleActivator(LogicalKeyboardKey.tab),
  ]),
  previousField('Shift+Tab', 'Previous table cell or field', [
    SingleActivator(LogicalKeyboardKey.tab, shift: true),
  ]),
  escape('Esc', 'Leave focus mode, hide suggestions', [
    SingleActivator(LogicalKeyboardKey.escape),
  ]),
  zoomIn('Ctrl+=', 'Zoom in', [
    CharacterActivator('+', control: true),
    CharacterActivator('=', control: true),
    SingleActivator(LogicalKeyboardKey.numpadAdd, control: true),
  ]),
  zoomOut('Ctrl+-', 'Zoom out', [
    CharacterActivator('-', control: true),
    SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true),
  ]),
  resetZoom('Ctrl+0', 'Reset interface zoom', [
    SingleActivator(LogicalKeyboardKey.digit0, control: true),
  ]);

  const FixedShortcut(this.keysLabel, this.label, this.activators);
  final String keysLabel, label;
  final List<ShortcutActivator> activators;

  static FixedShortcut? conflict(
    KeyCombo combo, {
    KeyEvent? event,
    HardwareKeyboard? keyboard,
  }) {
    for (final action in values) {
      for (final activator in action.activators) {
        if (activator is SingleActivator &&
                activator.trigger == combo.key &&
                activator.control == combo.control &&
                activator.alt == combo.alt &&
                activator.meta == combo.meta &&
                activator.shift == combo.shift ||
            event != null &&
                keyboard != null &&
                activator.accepts(event, keyboard)) {
          return action;
        }
      }
    }
    // Ctrl can suppress the produced character. Also reserve the logical
    // keys for common zoom chords when no character comes through.
    if (combo.control && !combo.alt && !combo.meta) {
      if (combo.key == LogicalKeyboardKey.equal ||
          combo.key == LogicalKeyboardKey.add) {
        return zoomIn;
      }
      if (combo.key == LogicalKeyboardKey.minus && !combo.shift) return zoomOut;
    }
    return null;
  }
}

/// Every rebindable action, with its English label and default keys.
enum AppShortcut {
  newNote('New note'),
  newCodeNote('New Python code note'),
  commandPalette('Command palette'),
  quickOpen('Quick open'),
  findNotes('Find (notes or in note)'),
  replace('Find and replace in note'),
  toggleSidebar('Next layout'),
  focusMode('Toggle focus mode'),
  aiAssistant('Toggle AI assistant'),
  settings('Settings'),
  viewEditor('View: Live'),
  viewSplit('View: Split'),
  viewPreview('View: Preview'),
  viewSource('View: Source'),
  previousNote('Previous note'),
  nextNote('Next note'),
  nextTab('Next tab'),
  previousTab('Previous tab'),
  closeTab('Close tab'),
  reopenTab('Reopen closed tab'),
  bold('Bold'),
  italic('Italic'),
  inlineCode('Inline code'),
  strike('Strikethrough'),
  highlight('Highlight'),
  insertLink('Insert or edit link'),
  toggleTask('Toggle task'),
  runCode('Run code block'),
  suggestions('Show Markdown suggestions'),
  moveBlockUp('Move block up'),
  moveBlockDown('Move block down'),
  duplicateBlock('Duplicate block');

  const AppShortcut(this.label);
  final String label;

  KeyCombo binding(Map<String, String> custom) {
    final value = custom[name];
    return (value == null ? null : KeyCombo.parse(value)) ?? defaultCombo;
  }

  /// Editor-only shortcuts act while the note text has focus.
  bool get editorOnly => const {
    AppShortcut.bold,
    AppShortcut.italic,
    AppShortcut.inlineCode,
    AppShortcut.strike,
    AppShortcut.highlight,
    AppShortcut.insertLink,
    AppShortcut.toggleTask,
    AppShortcut.runCode,
    AppShortcut.suggestions,
    AppShortcut.moveBlockUp,
    AppShortcut.moveBlockDown,
    AppShortcut.duplicateBlock,
  }.contains(this);

  KeyCombo get defaultCombo => switch (this) {
    newNote => KeyCombo.mod(LogicalKeyboardKey.keyN),
    newCodeNote => KeyCombo.mod(LogicalKeyboardKey.keyN, shift: true),
    commandPalette => KeyCombo.mod(LogicalKeyboardKey.keyK),
    quickOpen => KeyCombo.mod(LogicalKeyboardKey.keyP),
    findNotes => KeyCombo.mod(LogicalKeyboardKey.keyF),
    replace => KeyCombo.mod(LogicalKeyboardKey.keyH),
    toggleSidebar => KeyCombo.mod(LogicalKeyboardKey.backslash),
    focusMode => KeyCombo.mod(LogicalKeyboardKey.keyF, shift: true),
    aiAssistant => KeyCombo.mod(LogicalKeyboardKey.keyJ),
    settings => KeyCombo.mod(LogicalKeyboardKey.comma),
    viewEditor => KeyCombo.mod(LogicalKeyboardKey.digit1),
    viewSplit => KeyCombo.mod(LogicalKeyboardKey.digit2),
    viewPreview => KeyCombo.mod(LogicalKeyboardKey.digit3),
    viewSource => KeyCombo.mod(LogicalKeyboardKey.digit4),
    previousNote => const KeyCombo(LogicalKeyboardKey.arrowLeft, alt: true),
    nextNote => const KeyCombo(LogicalKeyboardKey.arrowRight, alt: true),
    nextTab => const KeyCombo(LogicalKeyboardKey.tab, control: true),
    previousTab => const KeyCombo(
      LogicalKeyboardKey.tab,
      control: true,
      shift: true,
    ),
    closeTab => KeyCombo.mod(LogicalKeyboardKey.keyW),
    reopenTab => KeyCombo.mod(LogicalKeyboardKey.keyT, shift: true),
    bold => KeyCombo.mod(LogicalKeyboardKey.keyB),
    italic => KeyCombo.mod(LogicalKeyboardKey.keyI),
    inlineCode => KeyCombo.mod(LogicalKeyboardKey.keyE),
    strike => KeyCombo.mod(LogicalKeyboardKey.keyX, shift: true),
    highlight => KeyCombo.mod(LogicalKeyboardKey.keyH, shift: true),
    // Ctrl+K stays the command palette, even while writing.
    insertLink => KeyCombo.mod(LogicalKeyboardKey.keyK, shift: true),
    // Same key as Obsidian's "Toggle checkbox status".
    toggleTask => KeyCombo.mod(LogicalKeyboardKey.keyL),
    runCode => KeyCombo.mod(LogicalKeyboardKey.enter),
    // Ctrl+Space everywhere: on macOS, Cmd+Space opens Spotlight.
    suggestions => const KeyCombo(LogicalKeyboardKey.space, control: true),
    moveBlockUp => const KeyCombo(LogicalKeyboardKey.arrowUp, alt: true),
    moveBlockDown => const KeyCombo(LogicalKeyboardKey.arrowDown, alt: true),
    duplicateBlock => KeyCombo.mod(LogicalKeyboardKey.keyD),
  };
}

Iterable<AppShortcut> shortcutConflicts(
  AppShortcut action,
  KeyCombo combo,
  Map<AppShortcut, KeyCombo> bindings,
) => AppShortcut.values.where(
  (other) => other != action && bindings[other] == combo,
);

/// Current key for every action: the user's choice or the default.
final shortcutsProvider = Provider<Map<AppShortcut, KeyCombo>>((ref) {
  final custom = ref.watch(settingsProvider.select((s) => s.shortcuts));
  return {
    for (final action in AppShortcut.values) action: action.binding(custom),
  };
});
