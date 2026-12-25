import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/bare_decoration.dart';
import '../../core/widgets/cover_image.dart';
import '../../data/models/note.dart';
import '../dialogs/dialogs.dart';
import '../../core/widgets/kit/spinner.dart';
import '../../core/util/file_dialogs.dart';
import '../../core/widgets/kit/text_menu.dart';

class NoteCoverHeader extends StatefulWidget {
  const NoteCoverHeader({
    super.key,
    required this.note,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onCoverChanged,
    this.collapsed = false,
    this.left = Sp.xl,
    this.right = Sp.lg,
  });
  final Note note;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final ValueChanged<String?> onCoverChanged;

  /// Shrinks a cover to a slim band (e.g. once the note is scrolled) so the
  /// content gets the vertical space.
  final bool collapsed;

  /// Where the title starts and ends, measured from the pane's edges.
  final double left, right;
  @override
  State<NoteCoverHeader> createState() => _NoteCoverHeaderState();
}

class _NoteCoverHeaderState extends State<NoteCoverHeader> {
  final _titleFieldKey = GlobalKey();
  bool _picking = false;
  bool _hovered = false;
  bool _actionsFocused = false;

  /// Touch platforms have no hover, so their cover actions stay visible.
  static final bool _touch = Platform.isAndroid || Platform.isIOS;

  RenderEditable? _titleEditable() {
    RenderEditable? editable;
    void find(RenderObject object) {
      if (editable != null) return;
      if (object is RenderEditable) {
        editable = object;
      } else {
        object.visitChildren(find);
      }
    }

    final root = _titleFieldKey.currentContext?.findRenderObject();
    if (root != null) find(root);
    return editable;
  }

  bool _isOnLastTitleLine() {
    final c = widget.controller;
    final sel = c.selection;
    if (!sel.isValid || !sel.isCollapsed) return false;
    final editable = _titleEditable();
    if (editable == null || !editable.hasSize) {
      return sel.extentOffset == c.text.length;
    }
    final here = editable.getLocalRectForCaret(sel.extent);
    final end = editable.getLocalRectForCaret(
      TextPosition(offset: c.text.length),
    );
    return (here.top - end.top).abs() < 1;
  }

  KeyEventResult _onTitleKey(FocusNode node, KeyEvent event) {
    if (widget.note.trashed ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final composing = widget.controller.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final kb = HardwareKeyboard.instance;
    final mod = kb.isControlPressed || kb.isMetaPressed || kb.isAltPressed;
    final key = event.logicalKey;
    if (!mod &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      widget.onSubmitted();
      return KeyEventResult.handled;
    }
    if (!mod &&
        !kb.isShiftPressed &&
        key == LogicalKeyboardKey.arrowDown &&
        _isOnLastTitleLine()) {
      widget.onSubmitted();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _pick() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
        dialogTitle: context.tr('Choose cover image'),
      );
      if (file == null || !mounted) return;
      if (await file.byteLength() > 10 * 1024 * 1024) {
        throw const FormatException('Choose an image smaller than 10 MB.');
      }
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 1600,
        allowUpscaling: false,
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final data = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (data == null || data.lengthInBytes > 10 * 1024 * 1024) {
            throw const FormatException('Choose an image smaller than 10 MB.');
          }
          if (mounted) {
            widget.onCoverChanged(
              base64Encode(
                data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
              ),
            );
          }
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          context.tr(
            e is FormatException ? e.message : 'Could not open this image.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final covered = widget.note.coverImage != null;
    final collapsed = covered && widget.collapsed && !_picking;
    final disabled = widget.note.trashed;
    final foreground = covered ? Colors.white : p.textMuted;
    final showActions =
        _touch ||
        _hovered ||
        _picking ||
        widget.focusNode.hasFocus ||
        _actionsFocused;
    Widget actions({bool compact = false}) => Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (_actionsFocused != focused) {
          setState(() => _actionsFocused = focused);
        }
      },
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 4,
        children: [
          if (compact)
            AppIconButton(
              icon: LucideIcons.image,
              tooltip: context.tr('Add cover'),
              onPressed: disabled || _picking ? null : _pick,
            )
          else
            TextButton.icon(
              onPressed: disabled || _picking ? null : _pick,
              style: TextButton.styleFrom(
                foregroundColor: foreground,
                backgroundColor: covered
                    ? Colors.black.withValues(alpha: .45)
                    : null,
              ),
              icon: _picking
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: AppSpinner(color: foreground),
                    )
                  : const Icon(LucideIcons.image, size: 17),
              label: Text(context.tr(covered ? 'Change cover' : 'Add cover')),
            ),
          if (covered)
            IconButton(
              onPressed: disabled || _picking
                  ? null
                  : () => widget.onCoverChanged(null),
              tooltip: context.tr('Remove cover'),
              icon: Icon(LucideIcons.x, size: 18, color: foreground),
            ),
        ],
      ),
    );
    final title = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onTitleKey,
      child: TextField(
        contextMenuBuilder: fieldMenu,
        key: _titleFieldKey,
        controller: widget.controller,
        focusNode: widget.focusNode,
        readOnly: disabled,
        minLines: 1,
        maxLines: collapsed ? 1 : 6,
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.next,
        inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
        onChanged: (_) => widget.onChanged(),
        onSubmitted: (_) => widget.onSubmitted(),
        style: TextStyle(
          color: covered ? Colors.white : p.text,
          fontSize: 28,
          fontWeight: FontWeight.w700,
          height: 36 / 28,
          letterSpacing: -.4,
        ),
        decoration: bareDecoration(
          hint: context.tr(
            widget.note.kind == NoteKind.code ? 'File name' : 'Title',
          ),
          hintStyle: TextStyle(
            color: covered ? Colors.white70 : p.textFaint,
            fontSize: 28,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
    // Actions fade in on hover/focus instead of permanently covering the image.
    // Hidden controls are excluded from focus, semantics and pointer hits.
    Widget hoverActions({bool compact = false}) => ExcludeFocus(
      excluding: !showActions,
      child: ExcludeSemantics(
        excluding: !showActions,
        child: IgnorePointer(
          ignoring: !showActions,
          child: AnimatedOpacity(
            duration: Motion.fast,
            opacity: showActions ? 1 : 0,
            child: actions(compact: compact),
          ),
        ),
      ),
    );
    Widget hoverable(Widget child) => MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: child,
    );
    if (!covered) {
      // Title and actions share one row so an uncovered note does not spend
      // a whole line on the "Add cover" button.
      return hoverable(
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.left,
            MediaQuery.sizeOf(context).width >= Breakpoints.medium
                ? Sp.xl + Sp.lg
                : Sp.lg,
            widget.right,
            0,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: title),
                const SizedBox(width: Sp.sm),
                // A narrow pane keeps its width for the title.
                hoverActions(compact: constraints.maxWidth < 420),
              ],
            ),
          ),
        ),
      );
    }
    // Hovering does not re-expand a collapsed cover: growing it would move
    // the whole document under the pointer and re-lay it out every frame.
    return hoverable(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.xs),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Rad.lg),
          child: AnimatedContainer(
            duration: Motion.slow,
            curve: Motion.curve,
            height: collapsed ? 64 : 158,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CoverImage(data: widget.note.coverImage!),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x77000000), Color(0xCC000000)],
                    ),
                  ),
                ),
                // Positioned children never overflow while the height animates.
                Positioned(
                  top: collapsed ? 0 : Sp.sm,
                  bottom: collapsed ? 0 : null,
                  right: Sp.sm,
                  child: Center(child: hoverActions()),
                ),
                Positioned(
                  left: math.max(Sp.sm, widget.left - Sp.lg),
                  // Leave room for the actions on the collapsed bar.
                  right: math.max(
                    collapsed ? 160 : Sp.sm,
                    widget.right - Sp.lg,
                  ),
                  bottom: collapsed ? Sp.xs : Sp.lg,
                  child: title,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
