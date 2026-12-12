import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/brand_logo.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../domain/ai/ai_attachment.dart';
import '../settings/connections/mcp_brand.dart';

/// Pieces of the assistant composer, after the Token Input,
/// Composer Attachments and Composer Panel components.

// ─────────────────────────────────────────────────────────────── Token Input

/// An atomic token in the prompt: a mentioned note or connector (`@`), or a
/// command (`/`).
class AiToken {
  const AiToken.note(this.id, this.label)
    : command = false,
      connector = false,
      brand = null;
  const AiToken.command(this.id, this.label)
    : command = true,
      connector = false,
      brand = null;

  /// A connected MCP service the message should use; [id] is its server id.
  const AiToken.connector(this.id, this.label, {this.brand})
    : command = false,
      connector = true;

  /// Note id, the command's prompt, or the connector's server id.
  final String id;
  final String label;
  final bool command;
  final bool connector;

  /// The connector's brand key (see `mcpBrand`).
  final String? brand;

  bool get note => !command && !connector;

  String get text => command ? '/$label' : '@$label';
}

/// A text controller whose tokens are single placeholder characters in the
/// text, drawn as chips. Deleting a chip deletes the whole token, and the
/// caret steps over it as one character.
class TokenTextController extends TextEditingController {
  TokenTextController();

  static const mark = '￼';
  final List<AiToken> tokens = [];
  bool _internal = false;

  static int _marks(String s) => mark.allMatches(s).length;

  @override
  set value(TextEditingValue newValue) {
    if (_internal || newValue.text == text) {
      super.value = newValue;
      return;
    }
    final before = text, after = newValue.text;
    var start = 0;
    while (start < before.length &&
        start < after.length &&
        before.codeUnitAt(start) == after.codeUnitAt(start)) {
      start++;
    }
    var oldEnd = before.length, newEnd = after.length;
    while (oldEnd > start &&
        newEnd > start &&
        before.codeUnitAt(oldEnd - 1) == after.codeUnitAt(newEnd - 1)) {
      oldEnd--;
      newEnd--;
    }
    final first = _marks(before.substring(0, start));
    final removed = _marks(before.substring(start, oldEnd));
    if (removed > 0 && first + removed <= tokens.length) {
      tokens.removeRange(first, first + removed);
    }
    // Placeholders arriving from outside (paste) have no token behind them.
    final inserted = after.substring(start, newEnd);
    if (inserted.contains(mark)) {
      final clean = inserted.replaceAll(mark, '');
      final shift = inserted.length - clean.length;
      final text = after.replaceRange(start, newEnd, clean);
      int fix(int o) => o > start ? math.max(start, o - shift) : o;
      newValue = TextEditingValue(
        text: text,
        selection: TextSelection(
          baseOffset: fix(newValue.selection.baseOffset),
          extentOffset: fix(newValue.selection.extentOffset),
        ),
      );
    }
    super.value = newValue;
  }

  /// Replaces [start]..[end] (the typed trigger and query) with [token].
  void insertToken(AiToken token, int start, int end) {
    final index = _marks(text.substring(0, start));
    tokens.insert(index, token);
    final next = text.replaceRange(start, end, '$mark ');
    _internal = true;
    value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + 2),
    );
    _internal = false;
  }

  /// The prompt with every token spelled out.
  String get plainText {
    final out = StringBuffer();
    var i = 0;
    for (final unit in text.split('')) {
      if (unit == mark) {
        out.write(i < tokens.length ? tokens[i].text : '');
        i++;
      } else {
        out.write(unit);
      }
    }
    return out.toString();
  }

  @override
  void clear() {
    tokens.clear();
    super.clear();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!text.contains(mark)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final children = <InlineSpan>[];
    final buffer = StringBuffer();
    var i = 0;
    for (final unit in text.split('')) {
      if (unit == mark) {
        if (buffer.isNotEmpty) {
          children.add(TextSpan(text: buffer.toString()));
          buffer.clear();
        }
        final token = i < tokens.length ? tokens[i] : null;
        i++;
        children.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: token == null
                ? const SizedBox.shrink()
                : TokenChip(token: token),
          ),
        );
      } else {
        buffer.write(unit);
      }
    }
    if (buffer.isNotEmpty) children.add(TextSpan(text: buffer.toString()));
    return TextSpan(style: style, children: children);
  }
}

/// A token as drawn inside the prompt: grey for notes, accent for commands.
class TokenChip extends StatelessWidget {
  const TokenChip({super.key, required this.token});
  final AiToken token;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = token.command ? p.accentText : p.text;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 1),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: token.command
            ? p.accent.withValues(alpha: p.isDark ? .18 : .1)
            : p.menuHover,
        borderRadius: BorderRadius.circular(Rad.xs + 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (token.connector)
            BrandLogo(mcpBrand(token.brand), 12, tile: false)
          else
            Icon(
              token.command ? LucideIcons.squareSlash : LucideIcons.fileText,
              size: 12,
              color: fg,
            ),
          const SizedBox(width: 3),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              token.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: Fs.small,
                fontWeight: FontWeight.w500,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The trigger the caret sits in: `@query` anywhere after a space, or
/// `/query` at the start of the prompt.
({String char, String query, int start, int end})? activeTrigger(
  TextEditingValue value,
) {
  final caret = value.selection.baseOffset;
  if (!value.selection.isCollapsed || caret < 0 || caret > value.text.length) {
    return null;
  }
  final before = value.text.substring(0, caret);
  final match = RegExp(
    '(?:^|[\\s${TokenTextController.mark}])([@/])([^\\s@/${TokenTextController.mark}]{0,40})\$',
  ).firstMatch(before);
  if (match == null) return null;
  final start = match.end - match[2]!.length - 1;
  if (match[1] == '/' && before.substring(0, start).trim().isNotEmpty) {
    return null;
  }
  return (char: match[1]!, query: match[2]!, start: start, end: caret);
}

class TokenSuggestion {
  const TokenSuggestion({
    required this.token,
    required this.icon,
    this.detail = '',
    this.leading,
  });
  final AiToken token;
  final IconData icon;
  final String detail;

  /// Drawn instead of [icon] (e.g. a connector's logo).
  final Widget? leading;
}

/// The suggestion menu that opens above the composer for `@` and `/`.
class TokenSuggestionMenu extends StatelessWidget {
  const TokenSuggestionMenu({
    super.key,
    required this.title,
    required this.items,
    required this.highlighted,
    required this.onPick,
    required this.onHover,
  });

  final String title;
  final List<TokenSuggestion> items;
  final int highlighted;
  final ValueChanged<TokenSuggestion> onPick;
  final ValueChanged<int> onHover;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        constraints: const BoxConstraints(maxHeight: 280),
        decoration: BoxDecoration(
          color: p.bgPrimary,
          borderRadius: BorderRadius.circular(Rad.lg),
          border: Border.all(color: p.borderBtn),
          boxShadow: p.shadowDropdown,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Rad.lg),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(Sp.xs),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Sp.sm, 6, Sp.sm, 4),
                child: Text(
                  title,
                  style: TextStyle(
                    color: p.textFaint,
                    fontSize: Fs.caption,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Sp.sm, 4, Sp.sm, 8),
                  child: Text(
                    context.tr('No matches'),
                    style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                  ),
                ),
              for (final (i, item) in items.indexed)
                MouseRegion(
                  onEnter: (_) => onHover(i),
                  child: AppPressable(
                    onTap: () => onPick(item),
                    pressScale: 1,
                    builder: (context, st) => Container(
                      height: Density.control,
                      padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                      decoration: BoxDecoration(
                        color: i == highlighted
                            ? p.menuHover
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(Rad.md),
                      ),
                      child: Row(
                        children: [
                          item.leading ??
                              Icon(
                                item.icon,
                                size: Density.icon,
                                color: item.token.command
                                    ? p.accentText
                                    : p.textMuted,
                              ),
                          const SizedBox(width: Sp.sm),
                          Expanded(
                            child: Text(
                              item.token.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.text,
                                fontSize: Fs.small,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (item.detail.isNotEmpty) ...[
                            const SizedBox(width: Sp.sm),
                            Flexible(
                              child: Text(
                                item.detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textFaint,
                                  fontSize: Fs.caption,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ────────────────────────────────────────────────────── Composer Attachments

/// The strip of 56px attachment tiles above the prompt.
class ComposerAttachmentStrip extends StatelessWidget {
  const ComposerAttachmentStrip({
    super.key,
    required this.files,
    required this.onRemove,
  });

  final List<AiAttachment> files;
  final ValueChanged<AiAttachment>? onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 62,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(top: 6, right: 6),
      itemCount: files.length,
      separatorBuilder: (_, _) => const SizedBox(width: Sp.sm),
      itemBuilder: (context, i) => _AttachmentTile(
        key: ValueKey(files[i]),
        file: files[i],
        onRemove: onRemove == null ? null : () => onRemove!(files[i]),
      ),
    ),
  );
}

class _AttachmentTile extends StatefulWidget {
  const _AttachmentTile({super.key, required this.file, this.onRemove});
  final AiAttachment file;
  final VoidCallback? onRemove;

  @override
  State<_AttachmentTile> createState() => _AttachmentTileState();
}

class _AttachmentTileState extends State<_AttachmentTile>
    with SingleTickerProviderStateMixin {
  // Files are read before they land here, so the ring is a short landing
  // animation (accent ring drawing clockwise, a percentage counting up)
  // that hands the corner over to the dismiss button.
  late final AnimationController _land = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  // Decoded once per file, so rebuilds (hover, the landing ring) reuse the
  // image instead of decoding the base64 data again.
  String? _decodedFrom;
  Uint8List? _bytes;
  Uint8List? get _imageBytes {
    final data = widget.file.data;
    if (!identical(data, _decodedFrom)) {
      _decodedFrom = data;
      try {
        _bytes = base64Decode(data);
      } on FormatException {
        _bytes = null;
      }
    }
    return _bytes;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_land.value > 0 || _land.isAnimating) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _land.value = 1;
    } else {
      _land.forward();
    }
  }

  @override
  void dispose() {
    _land.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final file = widget.file;
    final ext = file.name.contains('.')
        ? file.name.split('.').last.toUpperCase()
        : '';
    Widget face;
    final bytes = file.isImage ? _imageBytes : null;
    if (bytes != null) {
      face = Image.memory(
        bytes,
        fit: BoxFit.cover,
        width: 56,
        height: 56,
        // A 56 px thumbnail; decoding the full photo would hold megabytes.
        // Twice the width leaves room for wide images cropped to a square.
        cacheWidth: (112 * MediaQuery.devicePixelRatioOf(context)).round(),
        gaplessPlayback: true,
        errorBuilder: (_, _, _) =>
            Icon(LucideIcons.image, size: 20, color: p.textMuted),
      );
    } else {
      face = Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
        child: Column(
          children: [
            Icon(
              file.isPdf ? LucideIcons.fileText : LucideIcons.file,
              size: 20,
              color: file.isPdf ? p.danger : p.textMuted,
            ),
            const Spacer(),
            Text(
              file.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textMuted, fontSize: 9, height: 1.1),
            ),
          ],
        ),
      );
    }
    return Tooltip(
      message: ext.isEmpty ? file.name : '${file.name} · $ext',
      child: SizedBox(
        width: 56,
        height: 56,
        child: AnimatedBuilder(
          animation: _land,
          builder: (context, _) {
            final t = Curves.easeOutCubic.transform(_land.value);
            final done = _land.value >= 1;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: p.fill,
                    borderRadius: BorderRadius.circular(Rad.btn),
                    border: Border.all(color: p.border),
                  ),
                  child: face,
                ),
                if (!done)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _TraceRing(t, p.accent, Rad.btn),
                    ),
                  ),
                Positioned(
                  top: -6,
                  right: -6,
                  child: AnimatedSwitcher(
                    duration: Motion.normal,
                    child: !done
                        ? Container(
                            key: const ValueKey('pct'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: p.bgPrimary,
                              borderRadius: BorderRadius.circular(Rad.xs),
                            ),
                            child: Text(
                              '${(t * 100).round()}',
                              style: TextStyle(
                                color: p.accentText,
                                fontSize: 9,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          )
                        : widget.onRemove == null
                        ? const SizedBox.shrink()
                        : Tooltip(
                            key: const ValueKey('x'),
                            message: context.tr('Remove'),
                            child: AppPressable(
                              onTap: widget.onRemove,
                              semanticLabel: context.tr('Remove'),
                              builder: (context, st) => Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: st.hovered ? p.text : p.textMuted,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: p.bgPrimary,
                                    width: 1.5,
                                  ),
                                ),
                                child: Icon(
                                  LucideIcons.x,
                                  size: 10,
                                  color: p.bgPrimary,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Draws [t] of a rounded-rect outline clockwise from the top centre.
class _TraceRing extends CustomPainter {
  _TraceRing(this.t, this.color, this.radius);
  final double t, radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(.75),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final metric = path.computeMetrics().first;
    final total = metric.length;
    // The outline starts where the top edge leaves the top-left corner;
    // shift it so the ring draws from the top centre.
    final start = math.max(0.0, size.width / 2 - radius);
    final len = total * t;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final end = start + len;
    canvas.drawPath(metric.extractPath(start, math.min(end, total)), paint);
    if (end > total) canvas.drawPath(metric.extractPath(0, end - total), paint);
  }

  @override
  bool shouldRepaint(_TraceRing old) => old.t != t || old.color != color;
}

// ─────────────────────────────────────────────────────────── Composer Panel

/// A small ring showing how full the model's context is.
class ContextMeter extends StatelessWidget {
  const ContextMeter({super.key, required this.used, required this.limit});
  final int used, limit;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ratio = limit <= 0 ? 0.0 : (used / limit).clamp(0.0, 1.0);
    final color = ratio > .9
        ? p.danger
        : ratio > .7
        ? p.warning
        : p.textMuted;
    String k(int n) => n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}k' : '$n';
    return Tooltip(
      message: context.tr('Context: about {used} of {limit} tokens', {
        'used': k(used),
        'limit': k(limit),
      }),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: const Size.square(12),
            painter: _MeterPainter(ratio, color, p.border),
          ),
          const SizedBox(width: 4),
          Text(
            '${(ratio * 100).round()}%',
            style: TextStyle(
              color: p.textFaint,
              fontSize: Fs.micro,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter(this.ratio, this.color, this.track);
  final double ratio;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * math.max(ratio, .02),
      false,
      paint
        ..color = color
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.ratio != ratio || old.color != color;
}

/// The status tab hanging off the composer card's top edge: what the
/// assistant is looking at and how full its context is.
class ComposerStatusTab extends StatelessWidget {
  const ComposerStatusTab({
    super.key,
    required this.noteTitle,
    required this.used,
    required this.limit,
    this.sources = 0,
  });

  final String noteTitle;
  final int used, limit, sources;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(Rad.md)),
        border: Border(
          top: BorderSide(color: p.border),
          left: BorderSide(color: p.border),
          right: BorderSide(color: p.border),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.notebookPen, size: 12, color: p.textMuted),
          const SizedBox(width: 4),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                noteTitle.isEmpty ? context.tr('This note') : noteTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.textMuted,
                  fontSize: Fs.micro,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          if (sources > 0) ...[
            const SizedBox(width: 4),
            Text(
              '+$sources',
              style: TextStyle(color: p.textFaint, fontSize: Fs.micro),
            ),
          ],
          Container(
            width: 1,
            height: 10,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: p.border,
          ),
          ContextMeter(used: used, limit: limit),
        ],
      ),
    );
  }
}

/// Who may change the note while the assistant works.
enum AiPermission {
  ask('Ask before edits', 'Proposes changes; you approve each one.'),
  readOnly('Read only', 'Answers only. Never proposes note changes.'),
  plan('Plan mode', 'Plans the work first and waits for your go-ahead.'),
  full(
    'Full access',
    'Writes to the note without asking. You can undo each change.',
  );

  const AiPermission(this.label, this.description);
  final String label, description;

  IconData get icon => switch (this) {
    AiPermission.ask => LucideIcons.shieldCheck,
    AiPermission.readOnly => LucideIcons.eye,
    AiPermission.plan => LucideIcons.listTodo,
    AiPermission.full => LucideIcons.zap,
  };

  /// Whether the assistant may propose note edits at all.
  bool get edits => this == AiPermission.ask || this == AiPermission.full;

  /// Edits are written as soon as the reply finishes.
  bool get autoApply => this == AiPermission.full;

  String? get instructions => switch (this) {
    AiPermission.ask => null,
    AiPermission.full =>
      'Full access mode: a note edit you propose is written to the note as soon as your reply finishes (the user can undo it). Only propose an edit when the user asked for a change, and describe it as done.',
    AiPermission.readOnly =>
      'Read-only mode: answer and explain, but never propose changes to the note.',
    AiPermission.plan =>
      'Plan mode: reply with a short, concrete step-by-step plan (use a markbit-steps block with every step pending, and a markbit-questions block if a decision is needed). Do not write the final content or propose note changes until the user says to proceed.',
  };
}
