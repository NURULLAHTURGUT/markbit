// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// A point of the window in the coordinates menus are placed in. The two
/// differ at another interface zoom, which scales the overlay as well.
Offset overlayPoint(BuildContext context, Offset global) {
  final overlay = Overlay.maybeOf(
    context,
    rootOverlay: true,
  )?.context.findRenderObject();
  return overlay is RenderBox && overlay.hasSize
      ? overlay.globalToLocal(global)
      : global;
}

/// The right-click menu of text fields. The one Flutter shows by default
/// opens away from the pointer at another interface zoom.
Widget fieldMenu(BuildContext context, EditableTextState state) =>
    SystemContextMenu.isSupported(context)
    ? SystemContextMenu.editableText(editableTextState: state)
    : TextMenuLayer(
        child: AdaptiveTextSelectionToolbar.buttonItems(
          buttonItems: state.contextMenuButtonItems,
          anchors: _placed(context, state.contextMenuAnchors),
        ),
      );

/// [fieldMenu] for text that can only be selected.
Widget selectionMenu(BuildContext context, SelectableRegionState state) =>
    TextMenuLayer(
      child: AdaptiveTextSelectionToolbar.buttonItems(
        buttonItems: state.contextMenuButtonItems,
        anchors: _placed(context, state.contextMenuAnchors),
      ),
    );

/// Places the menu of a `contextMenuBuilder` by [overlayPoint].
///
/// Flutter shifts these menus by the position of their field in the window,
/// which only fits an overlay without a scale. At another interface zoom the
/// menu gets a layer of its own, where nothing moves it.
class TextMenuLayer extends StatefulWidget {
  const TextMenuLayer({super.key, required this.child});
  final Widget child;

  @override
  State<TextMenuLayer> createState() => _TextMenuLayerState();
}

class _TextMenuLayerState extends State<TextMenuLayer> {
  final _layer = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) {
    const probe = Offset(1000, 1000);
    if ((overlayPoint(context, probe) - probe).distance < .01) {
      return widget.child;
    }
    return OverlayPortal(
      controller: _layer,
      // Still part of the text, so a click on the menu keeps its selection.
      overlayChildBuilder: (_) => TapRegion(
        groupId: SelectableRegion,
        child: TextFieldTapRegion(child: widget.child),
      ),
    );
  }
}

TextSelectionToolbarAnchors _placed(
  BuildContext context,
  TextSelectionToolbarAnchors anchors,
) => TextSelectionToolbarAnchors(
  primaryAnchor: overlayPoint(context, anchors.primaryAnchor),
  secondaryAnchor: anchors.secondaryAnchor == null
      ? null
      : overlayPoint(context, anchors.secondaryAnchor!),
);
