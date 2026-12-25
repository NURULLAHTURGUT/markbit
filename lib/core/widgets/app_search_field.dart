// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/tokens.dart';
import 'kit/text_menu.dart';

/// Search input with the app-wide field treatment and compact chrome; also
/// the look of other one-line inputs of a page, with their own [icon].
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.icon = LucideIcons.search,
    this.fieldKey,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.onSubmitted,
    this.trailing,
    this.primary = false,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final IconData icon;

  /// Key of the text field itself.
  final Key? fieldKey;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final Widget? trailing;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: primary ? Density.rowLg : Density.control,
      child: TextField(
        contextMenuBuilder: fieldMenu,
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        style: const TextStyle(fontSize: Fs.small),
        decoration: InputDecoration(
          prefixIcon: Icon(icon, size: Density.icon),
          prefixIconConstraints: primary
              ? const BoxConstraints(
                  minWidth: Density.rowLg,
                  minHeight: Density.rowLg,
                )
              : null,
          hintText: hint,
          suffixIcon: trailing,
        ),
      ),
    );
  }
}
