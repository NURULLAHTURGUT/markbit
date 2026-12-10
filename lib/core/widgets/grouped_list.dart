// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// A contiguous group of rows whose header stays at the top while it scrolls.
class GroupedListSliver extends StatelessWidget {
  const GroupedListSliver({
    super.key,
    required this.label,
    required this.itemCount,
    required this.itemBuilder,
    this.background,
  });

  final String label;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final Color? background;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverPersistentHeader(
        pinned: true,
        delegate: _ListHeader(label, background ?? context.palette.editorBg),
      ),
      SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder),
    ],
  );
}

class _ListHeader extends SliverPersistentHeaderDelegate {
  const _ListHeader(this.label, this.background);

  final String label;
  final Color background;

  @override
  double get minExtent => Density.controlSm;

  @override
  double get maxExtent => Density.controlSm;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(
    color: background,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.md),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          label,
          style: TextStyle(
            color: context.palette.textFaint,
            fontSize: Fs.caption,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ),
  );

  @override
  bool shouldRebuild(_ListHeader oldDelegate) =>
      label != oldDelegate.label || background != oldDelegate.background;
}
