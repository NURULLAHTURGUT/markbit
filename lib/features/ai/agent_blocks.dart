import 'dart:convert';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/util/external_links.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/toggles.dart';
import '../../core/widgets/kit/text_menu.dart';

/// Cards the assistant panel draws for its structured fences
/// (`markbit-questions`, `markbit-steps`, `markbit-tasks`, `markbit-search`).
/// They follow the agent components: Questionnaire, Agent Progress,
/// Task List and Web Search.

Map<String, dynamic>? _json(String source) {
  try {
    final value = jsonDecode(source.trim());
    return value is Map ? Map<String, dynamic>.from(value) : null;
  } catch (_) {
    return null;
  }
}

List<Map<String, dynamic>> _list(Object? value) => [
  if (value is List)
    for (final v in value)
      if (v is Map) Map<String, dynamic>.from(v),
];

String _str(Object? value) => value is String ? value.trim() : '';

/// Shared card chrome: radius 12, hairline border, raised surface.
BoxDecoration _card(AppPalette p) => BoxDecoration(
  color: p.bgPrimary,
  borderRadius: BorderRadius.circular(Rad.lg),
  border: Border.all(color: p.border),
);

/// Fades and lifts [child] in after [delay], once.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.value > 0) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _c.value = 1;
    } else if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    builder: (context, child) => Opacity(
      opacity: _t.value,
      child: Transform.translate(
        offset: Offset(0, 4 * (1 - _t.value)),
        child: child,
      ),
    ),
    child: widget.child,
  );
}

/// A label with a highlight travelling across it while work is running.
class _Shimmer extends StatefulWidget {
  const _Shimmer({required this.child, required this.active});
  final Widget child;
  final bool active;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Shimmer old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.active && !reduce) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (rect) {
          final w = rect.width * 3;
          final left = rect.width * 2 - _c.value * w;
          return LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: .55),
              Colors.white.withValues(alpha: 0),
            ],
            stops: const [.35, .5, .65],
          ).createShader(Rect.fromLTWH(left, 0, w, rect.height));
        },
        child: child,
      ),
      child: widget.child,
    );
  }
}

// ───────────────────────────────────────────────────────────── Questionnaire

class AiQuestion {
  const AiQuestion({
    required this.id,
    required this.question,
    required this.multiple,
    required this.options,
    required this.other,
  });
  final String id, question;
  final bool multiple, other;
  final List<({String value, String label, String description})> options;

  static List<AiQuestion> parse(String source) {
    final json = _json(source);
    if (json == null) return const [];
    return [
      for (final (i, q) in _list(json['questions']).indexed)
        if (_str(q['question']).isNotEmpty && _list(q['options']).isNotEmpty)
          AiQuestion(
            id: _str(q['id']).isEmpty ? 'q${i + 1}' : _str(q['id']),
            question: _str(q['question']),
            multiple: _str(q['select']) == 'multiple',
            other: q['other'] == true,
            options: [
              for (final o in _list(q['options']).take(8))
                if (_str(o['label']).isNotEmpty)
                  (
                    value: _str(o['value']).isEmpty
                        ? _str(o['label'])
                        : _str(o['value']),
                    label: _str(o['label']),
                    description: _str(o['description']),
                  ),
            ],
          ),
    ];
  }
}

/// The questions an agent asks before it commits to a plan: one question per
/// step, answers as bordered rows (a number key for single choice, a
/// checkbox for multiple), an optional free-text Other row, and a footer
/// with a pill per step next to Previous and Next.
class AiQuestionnaire extends StatefulWidget {
  const AiQuestionnaire({
    super.key,
    required this.questions,
    required this.onComplete,
    this.answered = false,
    this.enabled = true,
  });

  final List<AiQuestion> questions;

  /// Receives the answers as a message for the assistant.
  final ValueChanged<String> onComplete;

  /// A later message already answered (or skipped) these questions.
  final bool answered;
  final bool enabled;

  @override
  State<AiQuestionnaire> createState() => _AiQuestionnaireState();
}

class _AiQuestionnaireState extends State<AiQuestionnaire> {
  int _step = 0;
  bool _forward = true;
  bool _dismissed = false;
  final _picked = <String, Set<String>>{};
  final _other = <String, TextEditingController>{};
  final _focus = FocusNode();

  AiQuestion get _q => widget.questions[_step];
  Set<String> _sel(AiQuestion q) => _picked.putIfAbsent(q.id, () => {});
  TextEditingController _otherFor(AiQuestion q) =>
      _other.putIfAbsent(q.id, TextEditingController.new);

  bool _hasAnswer(AiQuestion q) =>
      _sel(q).isNotEmpty || _otherFor(q).text.trim().isNotEmpty;

  @override
  void dispose() {
    for (final c in _other.values) {
      c.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  void _toggle(AiQuestion q, String value) {
    setState(() {
      final sel = _sel(q);
      if (q.multiple) {
        sel.contains(value) ? sel.remove(value) : sel.add(value);
      } else {
        sel
          ..clear()
          ..add(value);
        if (value != '\u0000other') _otherFor(q).clear();
      }
    });
  }

  void _go(int delta) {
    final next = _step + delta;
    if (next < 0) return;
    if (next >= widget.questions.length) {
      _submit();
      return;
    }
    setState(() {
      _forward = delta > 0;
      _step = next;
    });
  }

  void _submit() {
    final out = StringBuffer();
    for (final q in widget.questions) {
      final labels = [
        for (final o in q.options)
          if (_sel(q).contains(o.value)) o.label,
        if (_otherFor(q).text.trim().isNotEmpty) _otherFor(q).text.trim(),
      ];
      out
        ..writeln('**${q.question}**')
        ..writeln(labels.isEmpty ? '-' : labels.map((l) => '- $l').join('\n'))
        ..writeln();
    }
    widget.onComplete(out.toString().trim());
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || !widget.enabled) return KeyEventResult.ignored;
    final digit = int.tryParse(e.character ?? '');
    if (digit != null && digit >= 1 && digit <= _q.options.length) {
      _toggle(_q, _q.options[digit - 1].value);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter && _hasAnswer(_q)) {
      _go(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (widget.questions.isEmpty) return const SizedBox.shrink();
    if (widget.answered || _dismissed) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: Sp.xs),
        padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: 10),
        decoration: _card(p),
        child: Row(
          children: [
            Icon(
              _dismissed ? LucideIcons.circleSlash : LucideIcons.circleCheck,
              size: Density.icon,
              color: _dismissed ? p.textFaint : p.success,
            ),
            const SizedBox(width: Sp.sm),
            Expanded(
              child: Text(
                context.tr(
                  _dismissed ? 'Questions skipped' : 'Questions answered',
                ),
                style: TextStyle(color: p.textMuted, fontSize: Fs.small),
              ),
            ),
            Text(
              context.tr('{n} questions', {'n': widget.questions.length}),
              style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
            ),
          ],
        ),
      );
    }

    final q = _q;
    final last = _step == widget.questions.length - 1;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final body = Column(
      key: ValueKey(_step),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, o) in q.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _OptionRow(
              index: i,
              multiple: q.multiple,
              label: o.label,
              description: o.description,
              selected: _sel(q).contains(o.value),
              onTap: widget.enabled ? () => _toggle(q, o.value) : null,
            ),
          ),
        if (q.other)
          _OtherRow(
            controller: _otherFor(q),
            enabled: widget.enabled,
            onChanged: () => setState(() {
              if (!q.multiple && _otherFor(q).text.trim().isNotEmpty) {
                _sel(q).clear();
              }
            }),
          ),
      ],
    );

    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: Sp.xs),
        decoration: _card(p),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.lg, 14, Sp.sm, Sp.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: reduce ? Duration.zero : Motion.normal,
                      child: Text(
                        q.question,
                        key: ValueKey(_step),
                        style: TextStyle(
                          color: p.text,
                          fontSize: Fs.body,
                          fontWeight: FontWeight.w600,
                          height: Fs.lineHeight(Fs.body),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 1, left: Sp.sm),
                    child: Text(
                      q.multiple
                          ? context.tr('Select any')
                          : context.tr('Select one'),
                      style: TextStyle(
                        color: p.textFaint,
                        fontSize: Fs.caption,
                      ),
                    ),
                  ),
                  _IconAction(
                    icon: LucideIcons.x,
                    tooltip: context.tr('Skip questions'),
                    onTap: widget.enabled
                        ? () => setState(() => _dismissed = true)
                        : null,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.md),
              child: AnimatedSize(
                duration: reduce ? Duration.zero : Motion.slow,
                curve: Motion.sheet,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: reduce ? Duration.zero : Motion.slow,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, animation) {
                    final incoming = child.key == ValueKey(_step);
                    final dx = (_forward ? 1 : -1) * (incoming ? .08 : -.08);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(
                          begin: Offset(dx, 0),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: body,
                ),
              ),
            ),
            Container(
              margin: const EdgeInsets.only(top: Sp.sm),
              padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.sm, Sp.sm),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < widget.questions.length; i++)
                    AnimatedContainer(
                      duration: Motion.normal,
                      curve: Motion.curve,
                      margin: const EdgeInsets.only(right: 4),
                      width: i == _step ? 16 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _step
                            ? p.accent
                            : i < _step || _hasAnswer(widget.questions[i])
                            ? p.textFaint
                            : p.border,
                        borderRadius: BorderRadius.circular(Rad.pill),
                      ),
                    ),
                  const SizedBox(width: Sp.xs),
                  Text(
                    '${_step + 1}/${widget.questions.length}',
                    style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                  ),
                  const Spacer(),
                  if (_step > 0)
                    AppButton(
                      label: context.tr('Previous'),
                      variant: AppButtonVariant.ghost,
                      size: AppButtonSize.small,
                      onPressed: widget.enabled ? () => _go(-1) : null,
                    ),
                  const SizedBox(width: Sp.xs),
                  AppButton(
                    label: context.tr(last ? 'Submit' : 'Next'),
                    size: AppButtonSize.small,
                    onPressed: widget.enabled && _hasAnswer(q)
                        ? () => _go(1)
                        : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.index,
    required this.multiple,
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final bool multiple, selected;
  final String label, description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      onTap: onTap,
      pressScale: 1,
      selected: selected,
      builder: (context, st) => AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? p.accent.withValues(alpha: p.isDark ? .12 : .06)
              : st.hovered
              ? p.hover
              : Colors.transparent,
          borderRadius: BorderRadius.circular(Rad.btn),
          border: Border.all(
            color: selected
                ? p.accent.withValues(alpha: .7)
                : st.hovered
                ? p.borderBtnHover
                : p.border,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: multiple
                  ? IgnorePointer(
                      child: AppCheckbox(value: selected, onChanged: (_) {}),
                    )
                  : AnimatedContainer(
                      duration: Motion.fast,
                      width: 18,
                      height: 18,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? p.accent : p.fill,
                        borderRadius: BorderRadius.circular(Rad.xs + 1),
                        border: selected ? null : Border.all(color: p.border),
                      ),
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: selected ? p.onAccent : p.textMuted,
                          fontSize: Fs.micro,
                          fontWeight: FontWeight.w600,
                          height: 1,
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: p.text,
                      fontSize: Fs.small,
                      fontWeight: FontWeight.w500,
                      height: Fs.lineHeight(Fs.small),
                    ),
                  ),
                  if (description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        description,
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: Fs.caption,
                          height: Fs.lineHeight(Fs.caption),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OtherRow extends StatelessWidget {
  const _OtherRow({
    required this.controller,
    required this.enabled,
    required this.onChanged,
  });
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final filled = controller.text.trim().isNotEmpty;
          return Container(
            padding: const EdgeInsets.only(left: Sp.md),
            decoration: BoxDecoration(
              color: filled
                  ? p.accent.withValues(alpha: p.isDark ? .12 : .06)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(Rad.btn),
              border: Border.all(
                color: filled ? p.accent.withValues(alpha: .7) : p.border,
              ),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.pencilLine, size: 15, color: p.textFaint),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    contextMenuBuilder: fieldMenu,
                    controller: controller,
                    enabled: enabled,
                    onChanged: (_) => onChanged(),
                    style: TextStyle(color: p.text, fontSize: Fs.small),
                    decoration: InputDecoration(
                      hintText: context.tr('Other…'),
                      hintStyle: TextStyle(color: p.textFaint),
                      isDense: true,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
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

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.tooltip, this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: tooltip,
      child: AppPressable(
        onTap: onTap,
        semanticLabel: tooltip,
        builder: (context, st) => Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: st.hovered ? p.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.sm),
          ),
          child: Icon(icon, size: 14, color: p.textMuted),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────── Agent Progress

enum AiStepState { done, running, pending }

/// A collapsible progress block for multi-step work: a circular progress
/// ring with the running step in the header, steps introduced with a soft
/// stagger, and the active step spinning while the answer streams.
class AiAgentProgress extends StatefulWidget {
  const AiAgentProgress({
    super.key,
    required this.source,
    required this.streaming,
  });

  final String source;
  final bool streaming;

  static final _step = RegExp(r'^[-*+]\s+\[([ xX~])\]\s+(.+)$');

  static List<(AiStepState, String)> parse(String source) => [
    for (final line in source.split('\n'))
      if (_step.firstMatch(line.trim()) case final match?)
        (
          switch (match[1]) {
            'x' || 'X' => AiStepState.done,
            '~' => AiStepState.running,
            _ => AiStepState.pending,
          },
          match[2]!,
        ),
  ];

  @override
  State<AiAgentProgress> createState() => _AiAgentProgressState();
}

class _AiAgentProgressState extends State<AiAgentProgress> {
  bool _open = true;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final steps = AiAgentProgress.parse(widget.source);
    if (steps.isEmpty) return const SizedBox.shrink();
    final done = steps.where((s) => s.$1 == AiStepState.done).length;
    final running = steps.where((s) => s.$1 == AiStepState.running).firstOrNull;
    final complete = done == steps.length;
    final title = complete
        ? context.tr('Completed {n} steps', {'n': steps.length})
        : running?.$2 ??
              context.tr('{done}/{total} done', {
                'done': done,
                'total': steps.length,
              });
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: Sp.xs),
      decoration: _card(p),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPressable(
            onTap: () => setState(() => _open = !_open),
            pressScale: 1,
            semanticLabel: title,
            builder: (context, st) => Container(
              color: st.hovered ? p.hover : Colors.transparent,
              padding: const EdgeInsets.symmetric(
                horizontal: Sp.md,
                vertical: 10,
              ),
              child: Row(
                children: [
                  _Ring(
                    value: done / steps.length,
                    color: complete ? p.success : p.accent,
                    track: p.border,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Shimmer(
                      active: widget.streaming && !complete,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.text,
                          fontSize: Fs.small,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    '$done/${steps.length}',
                    style: TextStyle(
                      color: p.textFaint,
                      fontSize: Fs.caption,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: Sp.xs),
                  AnimatedRotation(
                    turns: _open ? .5 : 0,
                    duration: Motion.normal,
                    child: Icon(
                      LucideIcons.chevronDown,
                      size: 14,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : Motion.normal,
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Container(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: p.border)),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, (state, label)) in steps.indexed)
                          _Reveal(
                            delay: Duration(milliseconds: 50 * i),
                            child: _StepRow(
                              state: state,
                              label: label,
                              spinning:
                                  widget.streaming &&
                                  state == AiStepState.running,
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.state,
    required this.label,
    required this.spinning,
  });
  final AiStepState state;
  final String label;
  final bool spinning;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final icon = switch (state) {
      AiStepState.done => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(color: p.success, shape: BoxShape.circle),
        child: const Icon(LucideIcons.check, size: 11, color: Colors.white),
      ),
      AiStepState.running when spinning => SizedBox(
        width: 16,
        height: 16,
        child: Padding(
          padding: const EdgeInsets.all(1.5),
          child: CircularProgressIndicator(
            strokeWidth: 1.8,
            color: p.accent,
            backgroundColor: p.border,
          ),
        ),
      ),
      AiStepState.running => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: p.accent, width: 1.8),
        ),
      ),
      AiStepState.pending => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: p.border, width: 1.5),
        ),
      ),
    };
    return Tooltip(
      message: context.tr(switch (state) {
        AiStepState.done => 'Done',
        AiStepState.running => 'In progress',
        AiStepState.pending => 'Pending',
      }),
      waitDuration: const Duration(milliseconds: 600),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 1), child: icon),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: switch (state) {
                    AiStepState.done => p.textMuted,
                    AiStepState.running => p.text,
                    AiStepState.pending => p.textMuted,
                  },
                  fontSize: Fs.small,
                  height: Fs.lineHeight(Fs.small),
                  fontWeight: state == AiStepState.running
                      ? FontWeight.w500
                      : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small circular progress ring (18px).
class _Ring extends StatelessWidget {
  const _Ring({required this.value, required this.color, required this.track});
  final double value;
  final Color color, track;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value.clamp(0, 1)),
    duration: Motion.slow,
    curve: Motion.curve,
    builder: (context, v, _) => CustomPaint(
      size: const Size.square(18),
      painter: _RingPainter(v, color, track),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.track);
  final double value;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1.5);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, stroke..color = track);
    if (value > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        stroke..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

// ───────────────────────────────────────────────────────────────── Task List

IconData _taskIcon(String name) => switch (name) {
  'search' => LucideIcons.search,
  'read' => LucideIcons.bookOpen,
  'edit' => LucideIcons.pencil,
  'code' => LucideIcons.code,
  'check' => LucideIcons.circleCheck,
  'globe' || 'web' => LucideIcons.globe,
  _ => LucideIcons.sparkle,
};

/// A log of what the agent actually did: each task with its icon and
/// title, its steps under a guide line with file/heading chips. The last
/// task shimmers while the answer is still streaming.
class AiTaskList extends StatelessWidget {
  const AiTaskList({super.key, required this.source, required this.streaming});

  final String source;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final json = _json(source);
    final tasks = _list(json?['tasks']);
    if (tasks.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, task) in tasks.indexed)
            _Reveal(
              delay: Duration(milliseconds: 70 * i),
              child: _LogEntry(
                icon: _taskIcon(_str(task['icon'])),
                title: _str(task['title']),
                running: streaming && i == tasks.length - 1,
                children: [
                  for (final step in _list(task['steps']))
                    _LogStep(
                      label: _str(step['label']),
                      chips: [
                        if (step['chips'] is List)
                          for (final c in step['chips'] as List)
                            if (c is String && c.trim().isNotEmpty)
                              c.trim()
                            else if (c is Map && _str(c['label']).isNotEmpty)
                              _str(c['label']),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One expandable entry of a Task List / Web Search log.
class _LogEntry extends StatefulWidget {
  const _LogEntry({
    required this.icon,
    required this.title,
    required this.children,
    this.meta = '',
    this.running = false,
  });
  final IconData icon;
  final String title, meta;
  final List<Widget> children;
  final bool running;

  @override
  State<_LogEntry> createState() => _LogEntryState();
}

class _LogEntryState extends State<_LogEntry> {
  bool _open = true;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final expandable = widget.children.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPressable(
          onTap: expandable ? () => setState(() => _open = !_open) : null,
          pressScale: 1,
          cursor: expandable ? null : SystemMouseCursors.basic,
          builder: (context, st) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: BoxDecoration(
              color: st.hovered && expandable ? p.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(Rad.md),
            ),
            child: Row(
              children: [
                Icon(widget.icon, size: 15, color: p.textMuted),
                const SizedBox(width: Sp.sm),
                Flexible(
                  child: _Shimmer(
                    active: widget.running,
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: widget.running ? p.text : p.textMuted,
                        fontSize: Fs.small,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                if (widget.meta.isNotEmpty) ...[
                  const SizedBox(width: Sp.sm),
                  Text(
                    widget.meta,
                    style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                  ),
                ],
                if (expandable) ...[
                  const SizedBox(width: Sp.xs),
                  AnimatedRotation(
                    turns: _open ? .25 : 0,
                    duration: Motion.normal,
                    child: Icon(
                      LucideIcons.chevronRight,
                      size: 13,
                      color: p.textFaint,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: reduce ? Duration.zero : Motion.normal,
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: !_open || !expandable
              ? const SizedBox(width: double.infinity)
              : Container(
                  margin: const EdgeInsets.only(left: 13, top: 2, bottom: 4),
                  padding: const EdgeInsets.only(left: 14),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: p.border, width: 1.5),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, child) in widget.children.indexed)
                        _Reveal(
                          delay: Duration(milliseconds: 45 * i),
                          child: child,
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _LogStep extends StatelessWidget {
  const _LogStep({required this.label, this.chips = const []});
  final String label;
  final List<String> chips;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(color: p.textMuted, fontSize: Fs.caption + .5),
          ),
          for (final chip in chips.take(6))
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: p.fill,
                borderRadius: BorderRadius.circular(Rad.xs),
                border: Border.all(color: p.border),
              ),
              child: Text(
                chip,
                style: AppTheme.mono(size: 11, color: p.text, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────── Web Search

/// Where the agent went: each step a query it ran or a page it opened, and
/// a step that found something branches into its sources, shown as
/// overlapping site marks.
class AiWebSearch extends StatelessWidget {
  const AiWebSearch({super.key, required this.source, required this.streaming});

  final String source;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final steps = _list(_json(source)?['steps']);
    if (steps.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, step) in steps.indexed)
            _Reveal(
              delay: Duration(milliseconds: 70 * i),
              child: _searchStep(
                context,
                step,
                streaming && i == steps.length - 1,
              ),
            ),
        ],
      ),
    );
  }

  Widget _searchStep(
    BuildContext context,
    Map<String, dynamic> step,
    bool running,
  ) {
    final sources = [
      for (final s in _list(step['sources']))
        (
          title: _str(s['title']),
          domain: _str(s['domain']).isNotEmpty
              ? _str(s['domain'])
              : Uri.tryParse(_str(s['href']))?.host ?? '',
          href: _str(s['href']),
        ),
    ].where((s) => s.title.isNotEmpty || s.domain.isNotEmpty).toList();
    final query = _str(step['query']);
    final label = _str(step['label']);
    return _LogEntry(
      icon: query.isNotEmpty ? LucideIcons.search : LucideIcons.globe,
      title: query.isEmpty ? label : '$label “$query”',
      meta: _str(step['meta']).isNotEmpty
          ? _str(step['meta'])
          : sources.isEmpty
          ? ''
          : '',
      running: running,
      children: [
        if (sources.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SiteMarks(domains: [for (final s in sources) s.domain]),
          ),
        for (final s in sources.take(6))
          _SourceRow(title: s.title, domain: s.domain, href: s.href),
      ],
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.title,
    required this.domain,
    required this.href,
  });
  final String title, domain, href;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uri = Uri.tryParse(href);
    final openable =
        uri != null && (uri.scheme == 'https' || uri.scheme == 'http');
    return AppPressable(
      onTap: openable ? () => openExternalLink(href) : null,
      pressScale: 1,
      cursor: openable ? null : SystemMouseCursors.basic,
      builder: (context, st) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: st.hovered && openable ? p.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(Rad.sm),
        ),
        child: Row(
          children: [
            SiteMark(domain: domain, size: 16),
            const SizedBox(width: Sp.sm),
            Expanded(
              child: Text(
                title.isEmpty ? domain : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.text, fontSize: Fs.caption + .5),
              ),
            ),
            const SizedBox(width: Sp.sm),
            Text(
              domain.replaceFirst(RegExp(r'^www\.'), ''),
              style: TextStyle(color: p.textFaint, fontSize: Fs.micro),
            ),
          ],
        ),
      ),
    );
  }
}

/// A site's mark: its initial on a colour derived from the domain, so the
/// same site always reads the same (no network favicons: offline first).
class SiteMark extends StatelessWidget {
  const SiteMark({super.key, required this.domain, this.size = 18});
  final String domain;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final clean = domain
        .replaceFirst(RegExp(r'^www\.'), '')
        .split('.')
        .firstWhere((s) => s.isNotEmpty, orElse: () => '?');
    final color = AppPalette.notebookColor(clean);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: p.bgPrimary, width: 1.5),
      ),
      child: Text(
        clean.characters.first.toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontSize: size * .5,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

/// Up to five overlapping site marks plus a "+N".
class SiteMarks extends StatelessWidget {
  const SiteMarks({super.key, required this.domains, this.size = 18});
  final List<String> domains;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final unique = domains.toSet().toList();
    final shown = unique.take(5).toList();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size + (shown.length - 1) * size * .6,
          height: size,
          child: Stack(
            children: [
              for (final (i, d) in shown.indexed)
                Positioned(
                  left: i * size * .6,
                  child: SiteMark(domain: d, size: size),
                ),
            ],
          ),
        ),
        if (unique.length > shown.length) ...[
          const SizedBox(width: 4),
          Text(
            '+${unique.length - shown.length}',
            style: TextStyle(color: p.textFaint, fontSize: Fs.micro),
          ),
        ],
      ],
    );
  }
}

/// Links an answer cites, collected from its markdown, shown as a compact
/// "Sources" row under the message.
List<({String title, String href, String domain})> answerSources(String text) {
  final found = <String, ({String title, String href, String domain})>{};
  for (final m in RegExp(
    r'\[([^\]]+)\]\((https?://[^\s)]+)\)',
  ).allMatches(text)) {
    final uri = Uri.tryParse(m[2]!);
    if (uri == null || uri.host.isEmpty) continue;
    found.putIfAbsent(
      m[2]!,
      () => (title: m[1]!, href: m[2]!, domain: uri.host),
    );
  }
  return found.values.toList();
}

class AiSourcesRow extends StatelessWidget {
  const AiSourcesRow({super.key, required this.sources});
  final List<({String title, String href, String domain})> sources;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return PopupMenuButton<String>(
      tooltip: context.tr('Sources'),
      borderRadius: BorderRadius.circular(Rad.pill),
      position: PopupMenuPosition.under,
      onSelected: openExternalLink,
      itemBuilder: (_) => [
        for (final s in sources.take(12))
          PopupMenuItem(
            value: s.href,
            height: 36,
            child: Row(
              children: [
                SiteMark(domain: s.domain, size: 16),
                const SizedBox(width: Sp.sm),
                Flexible(
                  child: Text(
                    s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: Fs.small),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
          decoration: BoxDecoration(
            color: p.fill,
            borderRadius: BorderRadius.circular(Rad.pill),
            border: Border.all(color: p.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SiteMarks(domains: [for (final s in sources) s.domain], size: 16),
              const SizedBox(width: 6),
              Text(
                context.tr('{n} sources', {'n': sources.length}),
                style: TextStyle(
                  color: p.textMuted,
                  fontSize: Fs.caption,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
