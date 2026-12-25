import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;

import '../../application/ai_notifier.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/brand_logo.dart';
import '../../core/widgets/kit/agent_thinking.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/spinner.dart';
import '../../domain/ai/ai_activity.dart';
import '../../domain/ai/ai_tool_run.dart';
import '../settings/connections/mcp_brand.dart';
import 'ai_tool_card.dart';
import '../../core/widgets/kit/text_menu.dart';

/// "4s", "1m 12s".
String formatWorkTime(int ms) {
  final s = (ms / 1000).round().clamp(1, 1 << 30);
  return s < 60 ? '${s}s' : '${s ~/ 60}m ${s % 60}s';
}

/// The reply's process, like modern agent chats: while it works, a live
/// header ("Thinking · 6s", "Running search…") over the steps as they
/// happen; afterwards one quiet line ("Worked for 46s") that opens the
/// timeline of thoughts and tool calls.
class AiWorkLog extends StatefulWidget {
  const AiWorkLog({
    super.key,
    required this.item,
    required this.streaming,
    required this.onDecision,
  });

  final AiChatItem item;
  final bool streaming;
  final void Function(int runId, AiToolApproval decision) onDecision;

  @override
  State<AiWorkLog> createState() => _AiWorkLogState();
}

sealed class _Entry {
  const _Entry(this.startMs);
  final int startMs;
}

class _ThoughtEntry extends _Entry {
  _ThoughtEntry(this.thought) : super(thought.startMs);
  final AiThought thought;
}

class _ToolEntry extends _Entry {
  _ToolEntry(this.run) : super(run.startMs);
  final AiToolRun run;
}

class _AiWorkLogState extends State<AiWorkLog> {
  /// Null follows the default: open while working, folded when done.
  bool? _open;

  List<_Entry> get _entries => [
    for (final t in widget.item.thoughts)
      if (t.text.trim().isNotEmpty) _ThoughtEntry(t),
    for (final r in widget.item.toolRuns) _ToolEntry(r),
  ]..sort((a, b) => a.startMs.compareTo(b.startMs));

  @override
  void didUpdateWidget(AiWorkLog old) {
    super.didUpdateWidget(old);
    // Fold the log once the answer is done, as long as the user did not
    // open or close it by hand.
    if (old.streaming && !widget.streaming) _open = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final entries = _entries;
    final item = widget.item;
    if (!widget.streaming && entries.isEmpty) return const SizedBox.shrink();
    final open = _open ?? widget.streaming;
    final pending = item.toolRuns
        .where((r) => r.status == AiToolStatus.pending)
        .toList();
    final writing = item.text.trim().isNotEmpty;

    final Widget header;
    if (widget.streaming) {
      final running = item.toolRuns
          .where((r) => r.status == AiToolStatus.running)
          .firstOrNull;
      final thinking = item.thoughts.isNotEmpty && item.thoughts.last.open;
      final label = pending.isNotEmpty
          ? context.tr('Waiting for your approval')
          : running != null
          ? context.tr('Running {tool}', {'tool': running.tool})
          : thinking || !writing
          ? context.tr('Thinking')
          : context.tr('Writing');
      header = AppAgentThinking(label: label);
    } else {
      final worked = item.workedMs ?? 0;
      final onlyThoughts = item.toolRuns.isEmpty;
      final time = formatWorkTime(
        onlyThoughts && item.thoughts.isNotEmpty
            ? item.thoughts.fold(0, (sum, t) => sum + t.durationMs(worked))
            : worked,
      );
      header = Text(
        context.tr(onlyThoughts ? 'Thought for {time}' : 'Worked for {time}', {
          'time': time,
        }),
        style: TextStyle(
          color: p.textMuted,
          fontSize: Fs.small,
          fontWeight: FontWeight.w500,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPressable(
          key: const ValueKey('ai-work-log'),
          onTap: entries.isEmpty ? null : () => setState(() => _open = !open),
          pressScale: 1,
          builder: (context, st) => Padding(
            padding: const EdgeInsets.symmetric(vertical: Sp.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: Sp.xs,
              children: [
                Flexible(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: st.hovered ? p.text : null),
                    child: header,
                  ),
                ),
                if (entries.isNotEmpty)
                  AnimatedRotation(
                    turns: open ? .25 : 0,
                    duration: Motion.normal,
                    curve: Motion.curve,
                    child: Icon(
                      LucideIcons.chevronRight,
                      size: 14,
                      color: st.hovered ? p.text : p.textFaint,
                    ),
                  ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: Motion.normal,
          curve: Motion.curve,
          alignment: Alignment.topLeft,
          child: open && entries.isNotEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: Sp.sm),
                  // Pure reasoning reads as one quiet passage under the
                  // header; a rail of steps only pays off once tools run.
                  child: item.toolRuns.isEmpty
                      ? _ThoughtPassage(
                          text: [
                            for (final e in entries)
                              if (e is _ThoughtEntry) e.thought.text.trim(),
                          ].join('\n\n'),
                          live:
                              widget.streaming &&
                              item.thoughts.isNotEmpty &&
                              item.thoughts.last.open,
                        )
                      : _Timeline(
                          entries: entries,
                          streaming: widget.streaming,
                          nowMs: item.workedMs ?? _liveMs(item),
                        ),
                )
              : const SizedBox(width: double.infinity),
        ),
        for (final run in pending)
          Padding(
            padding: const EdgeInsets.only(bottom: Sp.sm),
            child: AiToolCard(
              run,
              key: ValueKey(run.id),
              onDecision: (d) => widget.onDecision(run.id, d),
            ),
          ),
      ],
    );
  }

  int _liveMs(AiChatItem item) => item.startedAt == null
      ? 0
      : DateTime.now().difference(item.startedAt!).inMilliseconds;
}

/// Steps joined by a thin rail, each with its icon on the rail.
class _Timeline extends StatelessWidget {
  const _Timeline({
    required this.entries,
    required this.streaming,
    required this.nowMs,
  });

  final List<_Entry> entries;
  final bool streaming;
  final int nowMs;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Stack(
      children: [
        Positioned(
          left: 9.5,
          top: 14,
          bottom: 14,
          child: Container(width: 1, color: p.border),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, e) in entries.indexed)
              switch (e) {
                _ThoughtEntry(:final thought) => _ThoughtRow(
                  thought: thought,
                  live: streaming && thought.open,
                  nowMs: nowMs,
                  last: i == entries.length - 1,
                ),
                _ToolEntry(:final run) => _ToolRow(run: run, nowMs: nowMs),
              },
          ],
        ),
      ],
    );
  }
}

class _RailIcon extends StatelessWidget {
  const _RailIcon({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: 20,
    height: 20,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: context.palette.editorBg,
      shape: BoxShape.circle,
    ),
    child: child,
  );
}

class _ThoughtRow extends StatefulWidget {
  const _ThoughtRow({
    required this.thought,
    required this.live,
    required this.nowMs,
    required this.last,
  });

  final AiThought thought;
  final bool live, last;
  final int nowMs;

  @override
  State<_ThoughtRow> createState() => _ThoughtRowState();
}

class _ThoughtRowState extends State<_ThoughtRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = widget.thought;
    // Live: the latest few lines scroll by; done: the full text on demand.
    final body = widget.live || _open ? t.text.trim() : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPressable(
            onTap: widget.live ? null : () => setState(() => _open = !_open),
            pressScale: 1,
            builder: (context, st) => Row(
              spacing: Sp.sm,
              children: [
                _RailIcon(
                  child: widget.live
                      ? const AppSpinner(size: 12)
                      : Icon(LucideIcons.brain, size: 13, color: p.textMuted),
                ),
                Expanded(
                  child: Text(
                    context.tr('Thought'),
                    style: TextStyle(
                      color: st.hovered ? p.text : p.textMuted,
                      fontSize: Fs.small,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (!widget.live) ...[
                  Text(
                    formatWorkTime(t.durationMs(widget.nowMs)),
                    style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                  ),
                  Icon(
                    _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 13,
                    color: st.hovered ? p.text : p.textFaint,
                  ),
                ],
              ],
            ),
          ),
          if (body != null && body.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(28, Sp.xs, Sp.sm, Sp.xs),
              child: _ThoughtText(text: body, live: widget.live),
            ),
        ],
      ),
    );
  }
}

/// Reasoning on its own: a muted passage set off by a thin left rule.
class _ThoughtPassage extends StatelessWidget {
  const _ThoughtPassage({required this.text, required this.live});
  final String text;
  final bool live;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 2),
    padding: const EdgeInsets.fromLTRB(Sp.md, 2, Sp.sm, 2),
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: context.palette.border, width: 2)),
    ),
    child: _ThoughtText(text: text, live: live),
  );
}

/// While live, the last few lines scroll by under a fade; once done, the
/// whole thought as selectable markdown.
class _ThoughtText extends StatelessWidget {
  const _ThoughtText({required this.text, required this.live});
  final String text;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: context.palette.textMuted,
      fontSize: Fs.small,
      height: 1.55,
    );
    if (live) {
      final all = text.trimRight().split('\n');
      final tail = all.length <= 5 ? all : all.sublist(all.length - 5);
      return ShaderMask(
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black],
          stops: [0, .35],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: Text(tail.join('\n'), style: style),
      );
    }
    return SelectionArea(
      contextMenuBuilder: selectionMenu,
      child: MarkdownBody(
        data: text,
        styleSheet: MarkdownStyleSheet.fromTheme(
          Theme.of(context),
        ).copyWith(p: style),
        extensionSet: md.ExtensionSet.gitHubFlavored,
      ),
    );
  }
}

class _ToolRow extends StatefulWidget {
  const _ToolRow({required this.run, required this.nowMs});
  final AiToolRun run;
  final int nowMs;

  @override
  State<_ToolRow> createState() => _ToolRowState();
}

class _ToolRowState extends State<_ToolRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final run = widget.run;
    final (status, color) = switch (run.status) {
      AiToolStatus.pending => ('Awaiting approval', p.textMuted),
      AiToolStatus.running => ('Running', p.accent),
      AiToolStatus.succeeded => ('Done', p.successFg),
      AiToolStatus.failed => ('Failed', p.errorFg),
      AiToolStatus.denied => ('Denied', p.textMuted),
      AiToolStatus.cancelled => ('Cancelled', p.textMuted),
    };
    final time = run.endMs == null
        ? null
        : formatWorkTime(run.endMs! - run.startMs);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPressable(
            onTap: () => setState(() => _open = !_open),
            pressScale: 1,
            builder: (context, st) => Row(
              spacing: Sp.sm,
              children: [
                _RailIcon(
                  child: run.status == AiToolStatus.running
                      ? const AppSpinner(size: 12)
                      : BrandLogo(mcpBrand(run.brand), 14, tile: false),
                ),
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: context.tr('Used {tool}', {'tool': run.tool}),
                          style: TextStyle(
                            color: st.hovered ? p.text : p.textMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        TextSpan(
                          text: '  ${run.server}',
                          style: TextStyle(color: p.textFaint),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: Fs.small),
                  ),
                ),
                if (run.status != AiToolStatus.succeeded)
                  Text(
                    context.tr(status),
                    style: TextStyle(color: color, fontSize: Fs.caption),
                  ),
                if (time != null)
                  Text(
                    time,
                    style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                  ),
                Icon(
                  _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 13,
                  color: st.hovered ? p.text : p.textFaint,
                ),
              ],
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(28, Sp.xs, 0, Sp.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Sp.xs,
                children: [
                  _Payload(
                    label: context.tr('Arguments'),
                    value: run.arguments,
                  ),
                  if (run.result case final result?)
                    _Payload(label: context.tr('Result'), value: result),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Payload extends StatelessWidget {
  const _Payload({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    String pretty;
    try {
      pretty = const JsonEncoder.withIndent('  ').convert(jsonDecode(value));
    } on FormatException {
      pretty = value;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        Text(
          label,
          style: TextStyle(
            color: p.textFaint,
            fontSize: Fs.caption,
            fontWeight: FontWeight.w500,
          ),
        ),
        Container(
          constraints: const BoxConstraints(maxHeight: 180),
          padding: const EdgeInsets.all(Sp.sm),
          decoration: BoxDecoration(
            color: p.codeBg,
            borderRadius: BorderRadius.circular(Rad.sm),
          ),
          child: SingleChildScrollView(
            primary: false,
            child: SelectableText(
              contextMenuBuilder: fieldMenu,
              pretty,
              style: AppTheme.mono(
                size: 11.5,
                color: p.textMuted,
                height: 1.45,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
