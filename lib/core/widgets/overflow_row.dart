import 'dart:math' as math;

import 'package:flutter/rendering.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Shows as many [children] as fit on one line at their own width, then
/// "+n" for those left out. The first child always shows; it is the only one
/// that gets narrower than it wants to be.
class OverflowRow extends MultiChildRenderObjectWidget {
  const OverflowRow({
    super.key,
    required super.children,
    required this.style,
    this.spacing = Sp.xs,
  });

  /// Style of the "+n" text, on top of the surrounding text style.
  final TextStyle style;
  final double spacing;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderOverflowRow(
    spacing: spacing,
    style: DefaultTextStyle.of(context).style.merge(style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderOverflowRow renderObject,
  ) => renderObject
    ..spacing = spacing
    ..style = DefaultTextStyle.of(context).style.merge(style)
    ..textDirection = Directionality.of(context)
    ..textScaler = MediaQuery.textScalerOf(context);
}

class _Data extends ContainerBoxParentData<RenderBox> {}

class RenderOverflowRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _Data>,
        RenderBoxContainerDefaultsMixin<RenderBox, _Data> {
  RenderOverflowRow({
    required double spacing,
    required TextStyle style,
    required TextDirection textDirection,
    required TextScaler textScaler,
  }) : _spacing = spacing,
       _style = style,
       _textDirection = textDirection,
       _textScaler = textScaler;

  double _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  TextStyle _style;
  set style(TextStyle value) {
    if (value == _style) return;
    _style = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  TextScaler _textScaler;
  set textScaler(TextScaler value) {
    if (value == _textScaler) return;
    _textScaler = value;
    markNeedsLayout();
  }

  /// Children drawn, from the first on.
  int get shown => _shown;
  int _shown = 0;
  TextPainter? _counter;
  Offset _counterAt = Offset.zero;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Data) child.parentData = _Data();
  }

  @override
  void dispose() {
    _counter?.dispose();
    super.dispose();
  }

  TextPainter _count(int hidden) => TextPainter(
    text: TextSpan(text: '+$hidden', style: _style),
    textDirection: _textDirection,
    textScaler: _textScaler,
    maxLines: 1,
  )..layout();

  /// How many children fit in [maxWidth], and the width of "+n" after them.
  (int, double) _fit(double maxWidth) {
    final children = getChildrenAsList();
    var used = 0.0;
    var fit = 0;
    var reserved = 0.0;
    for (final (i, child) in children.indexed) {
      final next =
          used +
          (i == 0 ? 0 : _spacing) +
          child.getMaxIntrinsicWidth(double.infinity);
      final hidden = children.length - i - 1;
      var after = 0.0;
      if (hidden > 0) {
        final counter = _count(hidden);
        after = _spacing + counter.width;
        counter.dispose();
      }
      if (i == 0) reserved = after;
      // A child may still fit once all after it do, so keep looking.
      if (next + after <= maxWidth) {
        fit = i + 1;
        reserved = after;
      }
      if (next > maxWidth) break;
      used = next;
    }
    return (math.max(fit, math.min(1, children.length)), reserved);
  }

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final (shown, reserved) = _fit(constraints.maxWidth);
    final children = getChildrenAsList();
    final sizes = <Size>[];
    var height = 0.0;
    for (final (i, child) in children.indexed) {
      // Only a single child can be wider than the room it has.
      final limits = i < shown
          ? BoxConstraints(
              maxWidth: shown == 1
                  ? math.max(0, constraints.maxWidth - reserved)
                  : double.infinity,
              maxHeight: constraints.maxHeight,
            )
          : const BoxConstraints();
      final Size size;
      if (dry) {
        size = child.getDryLayout(limits);
      } else {
        child.layout(limits, parentUsesSize: true);
        size = child.size;
      }
      sizes.add(size);
      if (i < shown) height = math.max(height, size.height);
    }
    var width = 0.0;
    for (var i = 0; i < shown; i++) {
      width += sizes[i].width + (i == 0 ? 0 : _spacing);
    }
    final hidden = children.length - shown;
    if (!dry) {
      _shown = shown;
      _counter?.dispose();
      _counter = hidden > 0 ? _count(hidden) : null;
    }
    final size = constraints.constrain(Size(width + reserved, height));
    if (dry) return size;
    final rtl = _textDirection == TextDirection.rtl;
    var x = 0.0;
    for (var i = 0; i < shown; i++) {
      final left = rtl ? size.width - x - sizes[i].width : x;
      (children[i].parentData! as _Data).offset = Offset(
        left,
        (size.height - sizes[i].height) / 2,
      );
      x += sizes[i].width + _spacing;
    }
    if (_counter case final counter?) {
      _counterAt = Offset(
        rtl ? size.width - x - counter.width : x,
        (size.height - counter.height) / 2,
      );
    }
    return size;
  }

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, dry: true);

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) {
    var width = 0.0;
    for (final (i, child) in getChildrenAsList().indexed) {
      width += child.getMaxIntrinsicWidth(height) + (i == 0 ? 0 : _spacing);
    }
    return width;
  }

  @override
  double computeMinIntrinsicHeight(double width) => [
    0.0,
    for (final child in getChildrenAsList())
      child.getMinIntrinsicHeight(double.infinity),
  ].reduce(math.max);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in getChildrenAsList().take(_shown)) {
      context.paintChild(child, offset + (child.parentData! as _Data).offset);
    }
    _counter?.paint(context.canvas, offset + _counterAt);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in getChildrenAsList().take(_shown)) {
      final hit = result.addWithPaintOffset(
        offset: (child.parentData! as _Data).offset,
        position: position,
        hitTest: (result, position) =>
            child.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      getChildrenAsList().take(_shown).forEach(visitor);
}
