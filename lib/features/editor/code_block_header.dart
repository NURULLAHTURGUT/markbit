// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/spinner.dart';
import '../../core/widgets/kit/tooltip.dart';
import '../../domain/languages.dart';
import 'editor_popover.dart';
import '../../core/widgets/kit/text_menu.dart';

class CodeBlockHeader extends StatelessWidget {
  const CodeBlockHeader({
    super.key,
    required this.language,
    required this.onCopy,
    required this.wrap,
    required this.onToggleWrap,
    this.onLanguage,
    this.onRun,
    this.busy = false,
  });

  final String language;
  final VoidCallback onCopy;
  final bool wrap;
  final VoidCallback onToggleWrap;
  final ValueChanged<String>? onLanguage;
  final VoidCallback? onRun;
  final bool busy;

  static const stripHeight = Density.rowLg;
  static const _buttonSize = 26.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lang = Languages.find(language);
    final plain = language.isEmpty || lang?.id == 'text';
    final label = context.tr(lang?.name ?? (plain ? 'Plain text' : language));

    Widget pill(VoidCallback? open) => _button(
      context,
      onTap: open,
      border: p.border,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Sp.xs,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: Fs.caption, color: p.textMuted),
            ),
          ),
          if (open != null)
            Icon(LucideIcons.chevronDown, size: Fs.caption, color: p.textMuted),
        ],
      ),
    );

    return SizedBox(
      height: Density.controlSm,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Sp.xs,
        children: [
          Flexible(
            child: onLanguage == null
                ? pill(null)
                : EditorPopover(
                    width: 240,
                    anchor: pill,
                    content: (close) => _LanguageList(
                      current: plain ? '' : lang?.id ?? language,
                      onSelect: (value) {
                        close();
                        onLanguage!(value);
                      },
                    ),
                  ),
          ),
          _icon(context, LucideIcons.copy, context.tr('Copy code'), onCopy),
          _icon(
            context,
            LucideIcons.wrapText,
            context.tr('Wrap lines'),
            onToggleWrap,
            active: wrap,
          ),
          if (lang?.runnable == true && onRun != null)
            _button(
              context,
              onTap: busy ? null : onRun,
              background: p.success.withValues(alpha: .12),
              hover: p.success.withValues(alpha: .20),
              semanticLabel: context.tr('Run code block'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: Sp.xs,
                children: [
                  if (busy)
                    SizedBox.square(
                      dimension: Density.iconSm,
                      child: AppSpinner(color: p.success),
                    )
                  else
                    Icon(
                      LucideIcons.play,
                      size: Density.iconSm,
                      color: p.successText,
                    ),
                  Text(
                    context.tr('Run'),
                    style: TextStyle(
                      color: p.successText,
                      fontSize: Fs.caption,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _icon(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool active = false,
  }) {
    final p = context.palette;
    return AppTooltip(
      message: label,
      child: _button(
        context,
        onTap: onTap,
        square: true,
        semanticLabel: label,
        selected: icon == LucideIcons.wrapText ? active : null,
        background: active ? p.accent.withValues(alpha: .14) : null,
        child: Icon(
          icon,
          size: Density.iconSm,
          color: active ? p.accent : p.iconSecondary,
        ),
      ),
    );
  }

  Widget _button(
    BuildContext context, {
    required Widget child,
    required VoidCallback? onTap,
    bool square = false,
    bool? selected,
    String? semanticLabel,
    Color? border,
    Color? background,
    Color? hover,
  }) {
    final p = context.palette;
    return AppPressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: semanticLabel,
      builder: (context, state) => AppFocusRing(
        visible: state.focused,
        radius: Rad.sm,
        color: p.focusRing,
        child: Container(
          height: _buttonSize,
          width: square ? _buttonSize : null,
          padding: square
              ? null
              : const EdgeInsets.symmetric(horizontal: Sp.sm),
          alignment: square ? Alignment.center : null,
          decoration: BoxDecoration(
            color: state.hover ? hover ?? p.menuHover : background,
            borderRadius: BorderRadius.circular(Rad.sm),
            border: border == null ? null : Border.all(color: border),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _LanguageList extends StatefulWidget {
  const _LanguageList({required this.current, required this.onSelect});

  final String current;
  final ValueChanged<String> onSelect;

  @override
  State<_LanguageList> createState() => _LanguageListState();
}

class _LanguageListState extends State<_LanguageList> {
  final _scroll = ScrollController();
  String _query = '';
  int _highlight = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(int delta, int count) {
    if (count == 0) return;
    setState(() => _highlight = (_highlight + delta) % count);
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final top = _highlight * Density.row;
    final revealBottom = (top - position.viewportDimension + Density.row).clamp(
      0.0,
      top,
    );
    final next = position.pixels.clamp(revealBottom, top);
    _scroll.jumpTo(next.clamp(0.0, position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final choices =
        [
              ('', context.tr('Plain text')),
              for (final language in Languages.all)
                if (language.id != 'text')
                  (language.id, context.tr(language.name)),
            ]
            .where(
              (item) =>
                  item.$1.contains(_query) ||
                  item.$2.toLowerCase().contains(_query),
            )
            .toList();
    void select() {
      if (choices.isNotEmpty) widget.onSelect(choices[_highlight].$1);
    }

    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Rad.md),
      borderSide: BorderSide(color: color),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _move(-1, choices.length),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _move(1, choices.length),
        const SingleActivator(LogicalKeyboardKey.enter): select,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): select,
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: Density.control,
            child: TextField(
              contextMenuBuilder: fieldMenu,
              autofocus: true,
              // Fill the 32px box so the outline is a full-height field.
              expands: true,
              maxLines: null,
              style: TextStyle(color: p.text, fontSize: Fs.small),
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                prefixIcon: Icon(
                  LucideIcons.search,
                  size: 14,
                  color: p.textMuted,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 30,
                  minHeight: 30,
                ),
                hintText: context.tr('Search for a language…'),
                hintStyle: TextStyle(color: p.textFaint, fontSize: Fs.small),
                enabledBorder: border(p.border),
                focusedBorder: border(p.accent),
              ),
              onChanged: (value) {
                setState(() {
                  _query = value.trim().toLowerCase();
                  _highlight = 0;
                });
                if (_scroll.hasClients) _scroll.jumpTo(0);
              },
              onSubmitted: (_) => select(),
            ),
          ),
          const SizedBox(height: Sp.xs),
          Flexible(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: Scrollbar(
                controller: _scroll,
                thickness: 3,
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  primary: false,
                  controller: _scroll,
                  itemExtent: Density.row,
                  shrinkWrap: true,
                  itemCount: choices.length,
                  itemBuilder: (context, index) {
                    final (id, label) = choices[index];
                    return AppPressable(
                      selected: id == widget.current,
                      onTap: () => widget.onSelect(id),
                      builder: (context, state) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                        decoration: BoxDecoration(
                          color:
                              state.hover ||
                                  state.focused ||
                                  index == _highlight
                              ? p.menuHover
                              : null,
                          borderRadius: BorderRadius.circular(Rad.sm),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                style: TextStyle(
                                  color: p.text,
                                  fontSize: Fs.small,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (id == widget.current)
                              Icon(
                                LucideIcons.check,
                                size: Density.iconSm,
                                color: p.accent,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
