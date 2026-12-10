import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../application/shortcuts.dart';
import 'markdown_commands.dart';

const _wrapPairs = {
  '*': '*',
  '_': '_',
  '~': '~',
  '=': '=',
  '`': '`',
  '(': ')',
  '[': ']',
  '"': '"',
};

/// Shared formatting and wrap-on-type behavior for both Markdown editors.
bool handleMarkdownEditingKey(
  TextEditingController c,
  KeyEvent event,
  bool Function(AppShortcut) pressed,
) {
  final kb = HardwareKeyboard.instance;
  final mod = kb.isControlPressed || kb.isMetaPressed;
  if (pressed(AppShortcut.bold)) {
    MarkdownCommands.bold(c);
  } else if (pressed(AppShortcut.italic)) {
    MarkdownCommands.italic(c);
  } else if (pressed(AppShortcut.inlineCode)) {
    MarkdownCommands.inlineCode(c);
  } else if (pressed(AppShortcut.strike)) {
    MarkdownCommands.strike(c);
  } else if (pressed(AppShortcut.highlight)) {
    MarkdownCommands.highlight(c);
  } else if (pressed(AppShortcut.toggleTask)) {
    MarkdownCommands.toggleTask(c);
  } else if (!mod &&
      !kb.isAltPressed &&
      !c.selection.isCollapsed &&
      _wrapPairs.containsKey(event.character)) {
    // Typing a Markdown mark over a selection wraps it instead of
    // replacing it (Obsidian and Typora do the same).
    final open = event.character!;
    MarkdownCommands.wrap(c, open, _wrapPairs[open]!);
  } else {
    return false;
  }
  return true;
}
