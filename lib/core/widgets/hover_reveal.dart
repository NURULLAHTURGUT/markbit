import 'package:flutter/widgets.dart';

import '../theme/tokens.dart';

/// Fades [child] in while the surrounding header is hovered, like the «
/// buttons in Notion's panel headers. It keeps its space, so the header
/// does not shift, and stays clickable for keyboard and touch users.
class HoverReveal extends StatelessWidget {
  const HoverReveal({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: visible ? 1 : 0,
    duration: Motion.fast,
    child: child,
  );
}
