import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/onboarding.dart';
import '../../application/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/markbit_icons.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/platform_info.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/theme_reveal.dart';
import '../../core/widgets/theme_preview.dart';
import '../../core/widgets/window_frame.dart';
import '../dialogs/import_dialog.dart';
import '../settings/settings_dialog.dart';

/// Folder holding the tour screenshots (see assets/onboarding/README.md).
const onboardingAssets = 'assets/onboarding';

/// The painting behind the welcome card.
const _backdropImage = '$onboardingAssets/backdrop.webp';

/// One feature of the tour: a screenshot with a title and a short text.
class TourSlide {
  const TourSlide(
    this.image,
    this.icon,
    this.label,
    this.title,
    this.text, {
    this.focus = -1,
  });
  final String image;
  final IconData icon;

  /// Short name above the title and in the step bar's tooltip.
  final String label;
  final String title;
  final String text;

  /// The part of the screenshot kept in view when it is wider than the
  /// window, from -1 (left edge) to 1 (right edge); the top edge always
  /// shows.
  final double focus;
}

const tourSlides = <TourSlide>[
  TourSlide(
    'tour-write.webp',
    LucideIcons.notebookPen,
    'Writing',
    'Write in Markdown',
    'A live editor that formats as you type: headings, tables, math, diagrams and checklists, with a source view whenever you want it.',
    focus: -1,
  ),
  TourSlide(
    'tour-run.webp',
    LucideIcons.circlePlay,
    'Run code',
    'Run code where you write it',
    'Press Run on any code block — Python, JavaScript, Go, Rust, SQL and more. The output appears right below your note.',
    focus: .4,
  ),
  TourSlide(
    'tour-organize.webp',
    LucideIcons.layoutDashboard,
    'Organise',
    'Keep everything organised',
    'Notebooks, tags, statuses, pinned and starred notes, covers and wiki links keep a growing library easy to browse.',
    focus: .4,
  ),
  TourSlide(
    'tour-tasks.webp',
    LucideIcons.calendarCheck,
    'Tasks',
    'Plan with tasks and reminders',
    'Checkboxes become tasks with due dates, priorities and repeats. Reminders arrive even when Markbit is closed.',
    focus: -.5,
  ),
  TourSlide(
    'tour-canvas.webp',
    LucideIcons.shapes,
    'Canvas',
    'Think on a canvas',
    'Sketch flows, architectures and mind maps with shapes, connectors and sticky notes, or let the AI draw a diagram for you.',
    focus: .7,
  ),
  TourSlide(
    'tour-ai.webp',
    MarkbitIcons.ai,
    'AI assistant',
    'Ask the AI assistant',
    'Ask about the note you are editing, find bugs or draft text. Suggested changes are only written after you approve them.',
    focus: 1,
  ),
  TourSlide(
    'tour-search.webp',
    LucideIcons.fileSearch,
    'Search',
    'Find anything in seconds',
    'Press Ctrl+K to search every note and run any command. Filters like tag:, lang: or has:tasks narrow things down.',
    focus: .1,
  ),
];

enum _Kind { language, appearance, tour, ready }

/// One step of the welcome.
class _Step {
  const _Step(this.kind, this.icon, this.label, this.title, this.text)
    : slide = null;
  _Step.tour(TourSlide s)
    : kind = _Kind.tour,
      icon = s.icon,
      label = s.label,
      title = s.title,
      text = s.text,
      slide = s;

  final _Kind kind;
  final IconData icon;
  final String label, title, text;
  final TourSlide? slide;
}

final _steps = <_Step>[
  const _Step(
    _Kind.language,
    LucideIcons.languages,
    'Language',
    'Choose your language',
    'Markbit will use it everywhere. You can change it any time in Settings.',
  ),
  const _Step(
    _Kind.appearance,
    LucideIcons.palette,
    'Appearance',
    'Pick a look',
    'Themes apply instantly. "System" follows your light or dark mode.',
  ),
  for (final s in tourSlides) _Step.tour(s),
  const _Step(
    _Kind.ready,
    LucideIcons.rocket,
    'Ready',
    'You\'re all set',
    'Your notes stay on this device. Add an AI provider any time in Settings → AI assistant.',
  ),
];

/// The first-launch welcome, laid out like a product page: the text and the
/// buttons on the left, and on the right a window cut into the page where
/// the screenshots (or the live choices) sit on a painting. Every choice applies at once and can be changed
/// later in Settings.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // Shown once: closing the app halfway does not bring it back.
    ref.read(onboardingPendingProvider.notifier).markSeen();
  }

  void _go(int index) {
    if (index < 0 || index >= _steps.length || index == _index) return;
    setState(() => _index = index);
    // Decode the following screenshot ahead, so it appears without a blink.
    final next = index + 1 < _steps.length ? _steps[index + 1].slide : null;
    if (next != null) {
      precacheImage(
        AssetImage('$onboardingAssets/${next.image}'),
        context,
        onError: (_, _) {},
      );
    }
  }

  void _next() => _index == _steps.length - 1 ? _finish() : _go(_index + 1);

  void _finish() => ref.read(onboardingPendingProvider.notifier).finish();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): _next,
        const SingleActivator(LogicalKeyboardKey.arrowDown): _next,
        const SingleActivator(LogicalKeyboardKey.enter): _next,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _go(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _go(_index - 1),
        const SingleActivator(LogicalKeyboardKey.escape): _finish,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: p.editorBg,
          body: Stack(
            children: [
              Positioned.fill(
                child: _Backdrop(progress: _index / (_steps.length - 1)),
              ),
              SafeArea(
                child: _Card(
                  index: _index,
                  onGo: _go,
                  onNext: _next,
                  onSkip: _finish,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The painting seen through the window. It drifts a little sideways as the tour
/// goes on, so the view through the card's window shifts with each step.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.progress});
  final double progress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: p.editorBg,
      child: LayoutBuilder(
        builder: (context, box) {
          final image = Image.asset(
            _backdropImage,
            fit: BoxFit.cover,
            width: box.maxWidth,
            height: box.maxHeight,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          );
          return ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: progress),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 1800),
                  curve: Curves.easeInOutCubic,
                  // 1.08× leaves 4% on each side to drift into.
                  builder: (context, t, child) => Transform.translate(
                    offset: Offset((.5 - t) * box.maxWidth * .06, 0),
                    child: Transform.scale(scale: 1.08, child: child),
                  ),
                  child: image,
                ),
                // A light veil so the card stays the brightest thing on
                // light themes and the painting is not glaring on dark ones.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: p.isDark ? .10 : 0),
                        Colors.black.withValues(alpha: p.isDark ? .30 : .08),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- the card

/// The page: text and buttons on the left, the window on the right (on
/// narrow windows the window sits between the header and the text). Empty
/// parts of the page drag the app window.
class _Card extends StatefulWidget {
  const _Card({
    required this.index,
    required this.onGo,
    required this.onNext,
    required this.onSkip,
  });
  final int index;
  final ValueChanged<int> onGo;
  final VoidCallback onNext, onSkip;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  final _cardKey = GlobalKey();
  final _windowKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final index = widget.index;
    final step = _steps[index];
    final last = index == _steps.length - 1;
    final onBack = index == 0 ? null : () => widget.onGo(index - 1);

    final window = Padding(
      padding: const EdgeInsets.all(_windowInset),
      child: _Window(key: _windowKey, index: index),
    );
    final skip = AppButton(
      key: const ValueKey('onboarding-skip'),
      variant: AppButtonVariant.ghost,
      size: AppButtonSize.small,
      label: context.tr('Skip'),
      onPressed: widget.onSkip,
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppButton.primary(
          key: const ValueKey('onboarding-next'),
          label: context.tr(last ? 'Start writing' : 'Continue'),
          trailingIcon: last ? null : LucideIcons.arrowRight,
          onPressed: widget.onNext,
        ),
        // Fades in after the first step instead of popping into place.
        AnimatedOpacity(
          opacity: onBack == null ? 0 : 1,
          duration: Motion.slow,
          child: Padding(
            padding: const EdgeInsets.only(left: Sp.sm),
            child: AppButton(
              key: const ValueKey('onboarding-back'),
              variant: AppButtonVariant.ghost,
              label: context.tr('Back'),
              onPressed: onBack,
            ),
          ),
        ),
      ],
    );

    return CustomPaint(
      key: _cardKey,
      painter: _CardPainter(
        cardKey: _cardKey,
        windowKey: _windowKey,
        color: p.editorBg,
        isDark: p.isDark,
      ),
      child: WindowDragArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 820;
            final dense = box.maxHeight < 560;
            if (!wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Sp.xlg, Sp.md, Sp.md, 0),
                    child: Row(
                      children: [
                        const _Brand(),
                        const Spacer(),
                        skip,
                        const CaptionSpace(),
                      ],
                    ),
                  ),
                  Expanded(child: window),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Sp.xlg, 0, Sp.xlg, 0),
                    child: _Copy(index: index, step: step, dense: true),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Sp.xlg,
                      Sp.md,
                      Sp.xlg,
                      Sp.lg,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _StepBar(index: index, onGo: widget.onGo),
                        const SizedBox(height: Sp.sm),
                        Row(
                          children: [
                            _Counter(index: index),
                            const Spacer(),
                            buttons,
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }
            final pad = dense ? Sp.xl : Sp.xxl + Sp.sm;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: (box.maxWidth * .4).clamp(340.0, 440.0),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      pad,
                      pad - 4,
                      pad - 8,
                      pad - 4,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [const _Brand(), const Spacer(), skip]),
                        const Spacer(),
                        _Copy(index: index, step: step, dense: dense),
                        SizedBox(height: dense ? Sp.lg : Sp.xxl - 4),
                        buttons,
                        SizedBox(height: dense ? Sp.lg : Sp.xxl),
                        _StepBar(index: index, onGo: widget.onGo),
                        const SizedBox(height: Sp.sm),
                        Row(
                          children: [
                            _Counter(index: index),
                            const Spacer(),
                            Flexible(
                              child: Text(
                                context.tr('Use ← → to move'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textFaint,
                                  fontSize: Fs.caption,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(child: window),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Space between the window and the card's edge.
const _windowInset = 10.0;
const _windowRadius = Rad.dialog;

/// Paints the page with the window cut out of it, so the painting behind
/// shows through, plus a soft inner shade along the window's edge. The
/// window's place is read from its render box at paint time, so it follows
/// any layout.
class _CardPainter extends CustomPainter {
  _CardPainter({
    required this.cardKey,
    required this.windowKey,
    required this.color,
    required this.isDark,
  });
  final GlobalKey cardKey, windowKey;
  final Color color;
  final bool isDark;

  RRect? _window() {
    final card = cardKey.currentContext?.findRenderObject();
    final win = windowKey.currentContext?.findRenderObject();
    if (card is! RenderBox || win is! RenderBox || !win.hasSize) return null;
    final rect = win.localToGlobal(Offset.zero, ancestor: card) & win.size;
    return RRect.fromRectAndRadius(rect, const Radius.circular(_windowRadius));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final window = _window();
    final body = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (window != null) body.addRRect(window);
    canvas.drawPath(body, Paint()..color = color);
    if (window == null) return;

    // The window looks set into the card: a soft shade along its rim.
    canvas.save();
    canvas.clipRRect(window);
    canvas.drawRRect(
      window,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..color = Colors.black.withValues(alpha: isDark ? .35 : .12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.restore();
    canvas.drawRRect(
      window,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white.withValues(alpha: isDark ? .08 : .35),
    );
  }

  @override
  bool shouldRepaint(_CardPainter old) => true;
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/icon/markbit.png', width: 22, height: 22),
        const SizedBox(width: Sp.sm),
        Text(
          'Markbit',
          style: TextStyle(
            color: p.text,
            fontSize: Fs.title,
            fontWeight: FontWeight.w700,
            letterSpacing: -.2,
          ),
        ),
      ],
    );
  }
}

/// The step's eyebrow, title and text. A new step fades out the old text
/// and brings the new one up line by line.
class _Copy extends StatelessWidget {
  const _Copy({required this.index, required this.step, required this.dense});
  final int index;
  final _Step step;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final copy = Column(
      key: ValueKey(index),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Rise(
          delay: 0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(step.icon, size: 14, color: p.accent),
              const SizedBox(width: Sp.sm - 2),
              Flexible(
                child: Text(
                  // The first step greets; the others name their topic.
                  context.tr(index == 0 ? 'Welcome to Markbit' : step.label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.accent,
                    fontSize: Fs.small,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: dense ? Sp.sm : Sp.md),
        _Rise(
          delay: .08,
          child: Text(
            context.tr(step.title),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: p.text,
              fontSize: dense ? Fs.headline : 32,
              fontWeight: FontWeight.w600,
              height: 1.15,
              letterSpacing: dense ? -.4 : -.8,
            ),
          ),
        ),
        SizedBox(height: dense ? Sp.sm : Sp.md),
        _Rise(
          delay: .16,
          child: Text(
            context
                .tr(step.text)
                .replaceAll('Ctrl+K', '${PlatformInfo.modKey}+K'),
            maxLines: dense ? 3 : 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: p.textMuted,
              fontSize: dense ? Fs.small : Fs.body,
              height: 1.55,
            ),
          ),
        ),
      ],
    );
    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      // Kept on the bottom edge: the buttons below never jump.
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.bottomLeft,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: copy,
    );
  }
}

/// Fades a line in while lifting it a few pixels, starting a little later
/// than the line above it.
class _Rise extends StatelessWidget {
  const _Rise({required this.delay, required this.child});
  final double delay;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 720),
      curve: Interval(delay, 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 14),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// One thin bar per step; done steps are filled. Any bar jumps to its step.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.index, required this.onGo});
  final int index;
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        for (var i = 0; i < _steps.length; i++) ...[
          if (i > 0) const SizedBox(width: Sp.xs),
          Expanded(
            child: Tooltip(
              message: context.tr(_steps[i].label),
              waitDuration: const Duration(milliseconds: 400),
              child: AppPressable(
                key: ValueKey('onboarding-step-$i'),
                onTap: () => onGo(i),
                semanticLabel: context.tr(_steps[i].label),
                selected: i == index,
                builder: (context, state) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: Sp.sm),
                  child: AnimatedContainer(
                    duration: Motion.slow,
                    curve: Motion.curve,
                    height: i == index ? 4 : 3,
                    decoration: BoxDecoration(
                      color: i <= index
                          ? p.accent.withValues(alpha: i == index ? 1 : .55)
                          : state.hover
                          ? p.textFaint
                          : p.border,
                      borderRadius: BorderRadius.circular(Rad.pill),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// "03 / 10".
class _Counter extends StatelessWidget {
  const _Counter({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    String two(int n) => n.toString().padLeft(2, '0');
    return Text(
      '${two(index + 1)} / ${two(_steps.length)}',
      style: TextStyle(
        color: p.textFaint,
        fontSize: Fs.caption,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

// -------------------------------------------------------------- the window

/// The opening in the card. Screenshots float in it and run off its far
/// edges; the setup steps show their choices on a pane of frosted glass.
class _Window extends StatelessWidget {
  const _Window({super.key, required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final step = _steps[index];
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final content = switch (step.kind) {
      _Kind.language => const _LanguagePreview(),
      _Kind.appearance => const _ThemePreview(),
      _Kind.tour => _Screenshot(slide: step.slide!),
      _Kind.ready => const _ReadyPreview(),
    };
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(_windowRadius),
      child: AnimatedSwitcher(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 760),
        reverseDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 320),
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        transitionBuilder: (child, animation) => AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            // The old view just fades; the new one glides in from the
            // lower right and settles.
            final leaving = animation.status == AnimationStatus.reverse;
            final t = leaving
                ? Curves.easeIn.transform(animation.value)
                : Curves.easeOutCubic.transform(animation.value);
            if (leaving) return Opacity(opacity: t, child: child);
            return Opacity(
              opacity: Curves.easeOut.transform(
                (animation.value * 1.6).clamp(0.0, 1.0),
              ),
              child: Transform.translate(
                offset: Offset((1 - t) * 36, (1 - t) * 18),
                child: Transform.scale(
                  scale: .97 + .03 * t,
                  alignment: Alignment.topLeft,
                  child: child,
                ),
              ),
            );
          },
        ),
        child: KeyedSubtree(key: ValueKey(index), child: content),
      ),
    );
  }
}

/// A screenshot larger than the window, kept on its focus point and running
/// off the far edges, as on a product page.
class _Screenshot extends StatelessWidget {
  const _Screenshot({required this.slide});
  final TourSlide slide;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, box) {
        const inset = 40.0, ratio = 1.6;
        final w = box.maxWidth, h = box.maxHeight;
        // Big enough to read, and always running off the bottom edge.
        final imageW = math.max(w * 1.3, (h - inset + 24) * ratio);
        final imageH = imageW / ratio;
        // The top edge always shows, like a window set on the painting;
        // sideways the focus point decides which part stays in view.
        final left = inset + (w - imageW - 2 * inset) * (slide.focus + 1) / 2;
        const top = inset;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: left,
              top: top,
              width: imageW,
              height: imageH,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Rad.lg),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .14),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .45),
                      blurRadius: 48,
                      offset: const Offset(0, 22),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Rad.lg - 1),
                  child: Image.asset(
                    '$onboardingAssets/${slide.image}',
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                    // Decode at the size shown; keeps memory low.
                    cacheWidth:
                        (imageW * MediaQuery.devicePixelRatioOf(context))
                            .round()
                            .clamp(1, 1600),
                    errorBuilder: (context, _, _) => ColoredBox(
                      color: p.surface,
                      child: Center(
                        child: Icon(
                          slide.icon,
                          size: 72,
                          color: p.accent.withValues(alpha: .6),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Centres the live choices on a frosted pane over the painting, scrolling
/// on short windows.
class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.maxWidth = 560});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Sp.xl),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(Rad.xl + 4),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: DecoratedBox(
                decoration: Squircle.decoration(
                  Rad.xl + 4,
                  color: p.editorBg.withValues(alpha: p.isDark ? .72 : .78),
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: p.isDark ? .10 : .5),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Sp.lg),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A selectable card used by the language and theme steps.
class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.width = 200,
  });
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      onTap: onTap,
      selected: selected,
      builder: (context, state) => AnimatedContainer(
        duration: Motion.fast,
        curve: Motion.curve,
        width: width,
        padding: const EdgeInsets.all(Sp.md),
        decoration: Squircle.decoration(
          Rad.xl,
          color: selected
              ? p.accent.withValues(alpha: p.isDark ? .14 : .08)
              : state.hover
              ? p.hover
              : p.surface.withValues(alpha: .6),
          side: BorderSide(
            color: selected ? p.accent : p.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: child,
      ),
    );
  }
}

class _LanguagePreview extends ConsumerWidget {
  const _LanguagePreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final current = ref.watch(settingsProvider.select((s) => s.language));
    final options = {
      'system': context.tr('System language'),
      ...AppStrings.languageNames,
    };
    return _Panel(
      maxWidth: 460,
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: Sp.sm,
        runSpacing: Sp.sm,
        children: [
          for (final MapEntry(key: code, value: name) in options.entries)
            _ChoiceCard(
              key: ValueKey('language-$code'),
              width: 196,
              selected: current == code,
              onTap: () => ref
                  .read(settingsProvider.notifier)
                  .update((s) => s.copyWith(language: code)),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.codeBg,
                      borderRadius: BorderRadius.circular(Rad.md),
                    ),
                    child: code == 'system'
                        ? Icon(
                            LucideIcons.monitor,
                            size: 16,
                            color: p.textMuted,
                          )
                        : Text(
                            code.toUpperCase(),
                            style: TextStyle(
                              color: p.textMuted,
                              fontWeight: FontWeight.w600,
                              fontSize: Fs.caption,
                            ),
                          ),
                  ),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.text,
                        fontWeight: FontWeight.w600,
                        fontSize: Fs.small,
                      ),
                    ),
                  ),
                  if (current == code)
                    Icon(LucideIcons.circleCheck, size: 16, color: p.accent),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemePreview extends ConsumerWidget {
  const _ThemePreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final current = ref.watch(settingsProvider.select((s) => s.themeId));
    Widget card(String id, String name, AppPalette? palette) => _ChoiceCard(
      key: ValueKey('theme-$id'),
      width: 148,
      selected: current == id,
      onTap: () => revealTheme(
        () => ref
            .read(settingsProvider.notifier)
            .update((s) => s.copyWith(themeId: id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(Rad.md + 2),
            child: SizedBox(
              height: 68,
              child: palette == null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        ThemePreview(Palettes.light),
                        ClipPath(
                          clipper: DiagonalClipper(),
                          child: ThemePreview(Palettes.dark),
                        ),
                      ],
                    )
                  : ThemePreview(palette),
            ),
          ),
          const SizedBox(height: Sp.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr(name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.text,
                    fontWeight: FontWeight.w600,
                    fontSize: Fs.caption,
                  ),
                ),
              ),
              if (current == id)
                Icon(LucideIcons.circleCheck, size: 14, color: p.accent),
            ],
          ),
        ],
      ),
    );
    return _Panel(
      maxWidth: 680,
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: Sp.sm,
        runSpacing: Sp.sm,
        children: [
          card('system', 'System', null),
          for (final pal in Palettes.all) card(pal.id, pal.name, pal),
        ],
      ),
    );
  }
}

class _ReadyPreview extends ConsumerWidget {
  const _ReadyPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    Widget toggle(
      IconData icon,
      String title,
      String subtitle,
      bool value,
      ValueChanged<bool> onChanged,
    ) => SwitchListTile(
      value: value,
      onChanged: onChanged,
      dense: true,
      secondary: Icon(icon, size: 18, color: p.accent),
      title: Text(
        context.tr(title),
        style: TextStyle(
          color: p.text,
          fontWeight: FontWeight.w600,
          fontSize: Fs.small,
        ),
      ),
      subtitle: Text(
        context.tr(subtitle),
        style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
      ),
    );
    Widget link(
      IconData icon,
      String title,
      String subtitle,
      Key key,
      VoidCallback onTap,
    ) => ListTile(
      key: key,
      onTap: onTap,
      dense: true,
      leading: Icon(icon, size: 18, color: p.accent),
      trailing: Icon(LucideIcons.chevronRight, size: 16, color: p.textMuted),
      title: Text(
        context.tr(title),
        style: TextStyle(
          color: p.text,
          fontWeight: FontWeight.w600,
          fontSize: Fs.small,
        ),
      ),
      subtitle: Text(
        context.tr(subtitle),
        style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
      ),
    );
    return _Panel(
      maxWidth: 580,
      // A Material (not a coloured box) so the switches' ink shows.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            toggle(
              LucideIcons.bellRing,
              'Task reminders as notifications',
              'Get reminded of due tasks, even when Markbit is closed.',
              s.systemNotifications,
              (v) => n.update((x) => x.copyWith(systemNotifications: v)),
            ),
            toggle(
              LucideIcons.lightbulb,
              'Markdown suggestions',
              'Offer completions for lists, tables and code blocks while you type.',
              s.markdownSuggestions,
              (v) => n.update((x) => x.copyWith(markdownSuggestions: v)),
            ),
            toggle(
              LucideIcons.listOrdered,
              'Line numbers',
              'Show line numbers next to the editor.',
              s.lineNumbers,
              (v) => n.update((x) => x.copyWith(lineNumbers: v)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.sm),
              child: Row(
                children: [
                  Icon(LucideIcons.zoomIn, size: 18, color: p.accent),
                  const SizedBox(width: Sp.lg + 2),
                  Expanded(
                    child: Text(
                      context.tr('Interface size'),
                      style: TextStyle(
                        color: p.text,
                        fontWeight: FontWeight.w600,
                        fontSize: Fs.small,
                      ),
                    ),
                  ),
                  SegmentedButton<double>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: .9,
                        label: Text(context.tr('Compact')),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: Text(context.tr('Default')),
                      ),
                      ButtonSegment(
                        value: 1.15,
                        label: Text(context.tr('Large')),
                      ),
                    ],
                    selected: {
                      const [.9, 1.0, 1.15].firstWhere(
                        (v) => (v - s.uiScale).abs() < .01,
                        orElse: () => 1.0,
                      ),
                    },
                    onSelectionChanged: (v) =>
                        n.update((x) => x.copyWith(uiScale: v.first)),
                  ),
                ],
              ),
            ),
            // Shortcuts for people bringing notes or an AI key along.
            link(
              LucideIcons.fileInput,
              'Import existing notes',
              'From Obsidian, Notion, Evernote, Joplin or plain files.',
              const ValueKey('onboarding-import'),
              () => showImportSourcePicker(context),
            ),
            link(
              MarkbitIcons.ai,
              'Connect an AI provider',
              'Add a key or a local model for the assistant.',
              const ValueKey('onboarding-ai'),
              () => showSettingsDialog(context, initialTab: 2),
            ),
          ],
        ),
      ),
    );
  }
}
