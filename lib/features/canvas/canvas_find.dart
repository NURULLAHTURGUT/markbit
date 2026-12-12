// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_search_field.dart';
import '../../domain/search_query.dart';
import 'canvas_controller.dart';
import 'canvas_geometry.dart';
import 'canvas_model.dart';

/// A place on the board that contains the searched text.
typedef CanvasFindHit = ({String id, bool edge, Rect bounds});

/// Every node and connector label containing [query], top to bottom and
/// left to right, so Next walks the board in reading order.
List<CanvasFindHit> findOnCanvas(CanvasDocument doc, String query) {
  final q = foldSearch(query.trim());
  if (q.isEmpty) return const [];
  bool has(String text) => foldSearch(text).contains(q);
  final hits = <CanvasFindHit>[
    for (final n in doc.nodes)
      if (has(n.title) ||
          has(n.description) ||
          has(n.footer) ||
          n.columns.any((c) => has(c.name) || has(c.type)))
        (id: n.id, edge: false, bounds: n.rect),
    for (final e in doc.edges)
      if (has(e.label))
        if (edgeGeometry(doc, e) case final g?)
          (id: e.id, edge: true, bounds: Rect.fromPoints(g.from, g.to)),
  ];
  hits.sort((a, b) {
    final dy = a.bounds.top.compareTo(b.bounds.top);
    return dy != 0 ? dy : a.bounds.left.compareTo(b.bounds.left);
  });
  return hits;
}

/// Find on the open board: type to jump to the first match, Enter for the
/// next one and Shift+Enter for the previous one, Esc to close.
class CanvasFindBar extends StatefulWidget {
  const CanvasFindBar({
    super.key,
    required this.controller,
    this.scene,
    required this.onReveal,
    required this.onClose,
  });

  final CanvasController controller;
  final CanvasDocument? scene;

  /// Brings [bounds] (world coordinates) into view.
  final ValueChanged<Rect> onReveal;
  final VoidCallback onClose;

  @override
  State<CanvasFindBar> createState() => CanvasFindBarState();
}

class CanvasFindBarState extends State<CanvasFindBar> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  List<CanvasFindHit> _hits = const [];
  int _index = 0;

  /// Puts the cursor back in the field (Ctrl+F while the bar is open).
  void focus() {
    _focus.requestFocus();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(CanvasFindBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scene?.nodes != widget.scene?.nodes ||
        oldWidget.scene?.edges != widget.scene?.edges) {
      final current = _hits.isEmpty ? null : _hits[_index].id;
      _hits = findOnCanvas(
        widget.scene ?? widget.controller.document,
        _text.text,
      );
      _index = _hits.indexWhere((hit) => hit.id == current);
      if (_index < 0) _index = 0;
    }
  }

  void _search(String query) {
    setState(() {
      _hits = findOnCanvas(widget.scene ?? widget.controller.document, query);
      _index = 0;
    });
    _show();
  }

  void _step(int delta) {
    if (_hits.isEmpty) return;
    setState(() => _index = (_index + delta) % _hits.length);
    _show();
  }

  void _show() {
    if (_hits.isEmpty) return;
    final hit = _hits[_index];
    final c = widget.controller;
    if (hit.edge) {
      c.select(edge: hit.id);
    } else if (c.document.byId.containsKey(hit.id)) {
      c.select(ids: {hit.id});
    }
    widget.onReveal(hit.bounds);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.enter, shift: true): () =>
            _step(-1),
        const SingleActivator(LogicalKeyboardKey.f3): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
            _step(-1),
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Padding(
        padding: const EdgeInsets.all(Sp.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SizedBox(
                width: 220,
                child: AppSearchField(
                  key: const ValueKey('canvas-find-field'),
                  hint: context.tr('Find on canvas'),
                  controller: _text,
                  focusNode: _focus,
                  onChanged: _search,
                ),
              ),
            ),
            const SizedBox(width: Sp.sm),
            SizedBox(
              width: 44,
              child: Text(
                _text.text.trim().isEmpty
                    ? ''
                    : '${_hits.isEmpty ? 0 : _index + 1}/${_hits.length}',
                key: const ValueKey('canvas-find-count'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Fs.small, color: p.textMuted),
              ),
            ),
            AppIconButton(
              icon: LucideIcons.chevronUp,
              tooltip: context.tr('Previous match'),
              onPressed: _hits.isEmpty ? null : () => _step(-1),
            ),
            AppIconButton(
              icon: LucideIcons.chevronDown,
              tooltip: context.tr('Next match'),
              onPressed: _hits.isEmpty ? null : () => _step(1),
            ),
            AppIconButton(
              icon: LucideIcons.x,
              tooltip: context.tr('Close'),
              onPressed: widget.onClose,
            ),
          ],
        ),
      ),
    );
  }
}
