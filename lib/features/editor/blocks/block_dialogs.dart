part of 'block_editor.dart';

class _LinkField extends StatefulWidget {
  const _LinkField({
    required this.editor,
    required this.field,
    required this.child,
  });

  final BlockEditorState editor;
  final _BlockField field;
  final Widget child;

  @override
  State<_LinkField> createState() => _LinkFieldState();
}

class _LinkFieldState extends State<_LinkField> {
  Mark? _hovered;
  final _linkAction = GlobalKey();
  Timer? _hideLink;

  void _scheduleHide() {
    if (_hovered == null || _hideLink?.isActive == true) return;
    _hideLink = Timer(const Duration(milliseconds: 500), () {
      setState(() => _hovered = null);
    });
  }

  @override
  void dispose() {
    _hideLink?.cancel();
    super.dispose();
  }

  Mark? _at(Offset point) {
    if (widget.field.controller.marks.every((m) => m.type != MarkType.link)) {
      return null;
    }
    final editable = widget.field.editable;
    final render =
        editable ?? widget.field.key.currentContext?.findRenderObject();
    if (render is! RenderBox) return null;
    final local = render.globalToLocal(point);
    final offset = switch (render) {
      RenderEditable() => render.getPositionForPoint(point).offset,
      RenderParagraph() => render.getPositionForOffset(local).offset,
      _ => -1,
    };
    final mark = widget.field.controller.linkAt(offset);
    if (mark == null) return null;
    final selection = TextSelection(
      baseOffset: mark.start,
      extentOffset: mark.end,
    );
    final boxes = switch (render) {
      RenderEditable() => render.getBoxesForSelection(selection),
      RenderParagraph() => render.getBoxesForSelection(selection),
      _ => const <TextBox>[],
    };
    return boxes.any((box) => box.toRect().contains(local)) ? mark : null;
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: _hovered == null
        ? SystemMouseCursors.text
        : SystemMouseCursors.click,
    onExit: (_) => _scheduleHide(),
    onHover: (event) {
      final action = _linkAction.currentContext?.findRenderObject();
      if (action is RenderBox &&
          action.hasSize &&
          (Offset.zero & action.size).contains(
            action.globalToLocal(event.position),
          )) {
        _hideLink?.cancel();
        return;
      }
      final hovered = _at(event.position);
      if (hovered == null) {
        _scheduleHide();
        return;
      }
      _hideLink?.cancel();
      if (!identical(hovered, _hovered)) setState(() => _hovered = hovered);
    },
    child: Listener(
      onPointerDown: (event) {
        final keys = HardwareKeyboard.instance;
        if (event.buttons != kPrimaryButton ||
            !(keys.isControlPressed ||
                keys.isMetaPressed ||
                widget.editor.widget.readOnly)) {
          return;
        }
        if (_at(event.position) case final mark?) {
          widget.editor._openLink(mark, '');
        }
      },
      child: Stack(
        children: [
          widget.child,
          if (_hovered case final link?)
            Positioned(
              top: 0,
              right: 0,
              child: Material(
                key: _linkAction,
                color: context.palette.editorBg,
                borderRadius: BorderRadius.circular(Rad.sm),
                child: AppPressable(
                  onTap: () => widget.editor._openLink(link, ''),
                  builder: (context, state) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Sp.xs),
                    child: Text(
                      context.tr('Open link'),
                      style: TextStyle(
                        color: context.palette.accent,
                        fontSize: Fs.caption,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _BlockPrompt extends StatefulWidget {
  const _BlockPrompt({
    required this.title,
    required this.initial,
    required this.multiline,
  });

  final String title, initial;
  final bool multiline;

  @override
  State<_BlockPrompt> createState() => _BlockPromptState();
}

class _BlockPromptState extends State<_BlockPrompt> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: context.tr(widget.title),
    content: TextField(
      contextMenuBuilder: fieldMenu,
      controller: _controller,
      autofocus: true,
      minLines: widget.multiline ? 4 : 1,
      maxLines: widget.multiline ? 12 : 1,
      style: widget.multiline ? AppTheme.mono() : null,
      onSubmitted: widget.multiline
          ? null
          : (value) => Navigator.pop(context, value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text),
        child: Text(context.tr('Save')),
      ),
    ],
  );
}
