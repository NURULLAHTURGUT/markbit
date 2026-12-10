import '../../../core/l10n/app_strings.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/runner_notifier.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../domain/languages.dart';
import '../../dialogs/dialogs.dart';
import '../highlight/highlighter.dart';
import '../code_block_header.dart';

/// A fenced code block in the preview: language label, copy and Run actions.
class CodeBlockView extends ConsumerStatefulWidget {
  const CodeBlockView({
    super.key,
    required this.info,
    required this.code,
    required this.onRun,
    this.noteId,
    this.onLanguage,
    this.fontSize = Fs.small,
  });

  final String? noteId;
  final String info;
  final String code;
  final double fontSize;
  final void Function(String? language, String code) onRun;

  final ValueChanged<String>? onLanguage;

  @override
  ConsumerState<CodeBlockView> createState() => _CodeBlockViewState();
}

class _CodeBlockViewState extends ConsumerState<CodeBlockView> {
  bool _wrap = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final CodeBlockView(:info, :code, :fontSize, :noteId, :onRun, :onLanguage) =
        widget;
    final lang = Languages.find(info);
    final busy = ref.watch(
      (noteId == null ? runnerProvider : noteRunnerProvider(noteId)).select(
        (s) => s.isBusy,
      ),
    );

    final base = AppTheme.mono(size: fontSize, color: p.text, height: 1.55);
    final span = code.length > 100000
        ? TextSpan(text: code, style: base)
        : buildHighlightedSpan(
            code,
            tokenizeCode(code, lang?.id ?? info),
            base,
            p,
          );

    return Container(
      margin: const EdgeInsets.symmetric(vertical: Sp.sm),
      decoration: BoxDecoration(
        color: p.codeBg,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(Rad.md),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: CodeBlockHeader.stripHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (info.toLowerCase() == 'mermaid')
                  Padding(
                    padding: const EdgeInsets.all(Sp.md),
                    child: Text(
                      context.tr(
                        'This diagram syntax is not supported. Its source is preserved.',
                      ),
                      style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                    ),
                  ),
                if (_wrap)
                  Padding(
                    padding: const EdgeInsets.all(Sp.lg),
                    child: Text.rich(span),
                  )
                else
                  _HorizontalCode(child: Text.rich(span)),
              ],
            ),
          ),
          Positioned(
            top: Sp.sm,
            right: Sp.sm,
            left: Sp.sm,
            child: Align(
              alignment: Alignment.centerRight,
              child: CodeBlockHeader(
                language: info,
                onLanguage: onLanguage,
                onCopy: () {
                  Clipboard.setData(ClipboardData(text: code));
                  showToast(context, context.tr('Code copied'));
                },
                wrap: _wrap,
                onToggleWrap: () => setState(() => _wrap = !_wrap),
                busy: busy,
                onRun: lang?.runnable == true
                    ? () => onRun(lang!.id, code)
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontally scrolling code with a visible scrollbar and a fade on the
/// clipped edge, so long lines read as "scroll for more" instead of cut off.
class _HorizontalCode extends StatefulWidget {
  const _HorizontalCode({required this.child});
  final Widget child;

  @override
  State<_HorizontalCode> createState() => _HorizontalCodeState();
}

class _HorizontalCodeState extends State<_HorizontalCode> {
  final _controller = ScrollController();
  bool _moreRight = false;
  bool _moreLeft = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  void _sync() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    final right = pos.pixels < pos.maxScrollExtent - 1;
    final left = pos.pixels > 1;
    if (right != _moreRight || left != _moreLeft) {
      setState(() {
        _moreRight = right;
        _moreLeft = left;
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
        return false;
      },
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.lg, Sp.lg, Sp.lg),
        child: widget.child,
      ),
    );
    if (!_moreRight && !_moreLeft) return view;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => LinearGradient(
        colors: [
          _moreLeft ? Colors.transparent : Colors.black,
          Colors.black,
          Colors.black,
          _moreRight ? Colors.transparent : Colors.black,
        ],
        stops: const [0, .04, .94, 1],
      ).createShader(rect),
      child: view,
    );
  }
}
