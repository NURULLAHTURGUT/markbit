import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_notification.dart';
import '../../core/l10n/app_strings.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/text_menu.dart';

/// Shows a compact notification at the top of the window.
void showToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  AppNotifications.show(
    context,
    message,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// Single-line text prompt. Returns `null` when cancelled.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  String confirmLabel = 'Save',
  IconData icon = LucideIcons.pencil,
}) => showAppDialog<String>(
  context: context,
  builder: (_) => _PromptTextDialog(
    title: title,
    initial: initial,
    hint: hint,
    confirmLabel: confirmLabel,
    icon: icon,
  ),
);

/// Owns the prompt's text controller so it is disposed with the dialog.
class _PromptTextDialog extends StatefulWidget {
  const _PromptTextDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.confirmLabel,
    required this.icon,
  });

  final String title, initial, hint, confirmLabel;
  final IconData icon;

  @override
  State<_PromptTextDialog> createState() => _PromptTextDialogState();
}

class _PromptTextDialogState extends State<_PromptTextDialog> {
  late final _controller = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _controller.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    icon: widget.icon,
    title: widget.title,
    width: 420,
    content: TextField(
      contextMenuBuilder: fieldMenu,
      controller: _controller,
      autofocus: true,
      decoration: InputDecoration(hintText: widget.hint),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      const DialogCancelButton(),
      FilledButton(
        onPressed: _submit,
        child: Text(context.tr(widget.confirmLabel)),
      ),
    ],
  );
}

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  bool destructive = true,
}) async {
  final result = await showAppDialog<bool>(
    context: context,
    builder: (ctx) => AlertCard(
      title: title,
      message: message,
      confirmLabel: ctx.tr(confirmLabel),
      destructive: destructive,
    ),
  );
  return result ?? false;
}

/// Small centred iOS-style alert: title, message and two side-by-side
/// actions separated by hairlines. Pops `true` for the action.
class AlertCard extends StatelessWidget {
  const AlertCard({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.destructive = true,
  });
  final String title;
  final String message;
  final String confirmLabel;
  final bool destructive;

  /// AlertDialog: a 400px modal with a tinted warning disc, a
  /// Body/Medium title, the description, and Cancel (focused first) beside
  /// the confirm action.
  @override
  Widget build(BuildContext context) => AppDialog(
    width: 400,
    title: title,
    subtitle: message,
    icon: destructive ? LucideIcons.circleAlert : LucideIcons.info,
    iconColor: destructive ? context.palette.danger : null,
    showClose: false,
    actions: [
      AppButton.secondary(
        label: context.tr('Cancel'),
        autofocus: true,
        onPressed: () => Navigator.pop(context, false),
      ),
      AppButton(
        label: confirmLabel,
        variant: destructive
            ? AppButtonVariant.danger
            : AppButtonVariant.primary,
        onPressed: () => Navigator.pop(context, true),
      ),
    ],
  );
}

/// Section title used inside dialogs/panels.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Sp.lg, bottom: Sp.sm),
    child: Text(
      context.tr(text),
      style: TextStyle(
        color: context.palette.textMuted,
        fontSize: Fs.body,
        height: Fs.lineHeight(Fs.body),
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}
