// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/color_picker_panel.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/tag_glyph.dart';
import '../../data/models/library_models.dart';
import '../../core/widgets/kit/text_menu.dart';

/// What the tag dialog returns: the name, colour and mark (see
/// [TagIconSpec]; null = the colour dot).
typedef TagDraft = ({String name, int color, String? icon});

enum _Mark { dot, icon, emoji, monogram }

/// Colours offered as swatches; anything else comes from the custom picker.
const List<Color> tagSwatches = [
  ...AppPalette.tagColors,
  Color(0xFF8B8D98),
  Color(0xFFF76B15),
  Color(0xFF99D52A),
  Color(0xFF00A2C7),
  Color(0xFF6E56CF),
  Color(0xFFE93D82),
];

const _emojis = [
  '📌', '⭐', '🔥', '💡', '✅', '🎯', '🚀', '⚡', '❤️', '📚', '📝', '📎', //
  '💼', '🏠', '💰', '🛒', '🎁', '✈️', '🌍', '🌱', '🍀', '☀️', '🌙', '❄️', //
  '🎨', '🎵', '🎮', '📷', '🎬', '🏆', '🧠', '💻', '🐛', '🔒', '🔑', '🧪', //
  '🍕', '☕', '🍎', '💪', '🏃', '🩺', '💊', '🐶', '🐱', '👶', '😊', '🎉', //
];

class TagEditDialog extends StatefulWidget {
  const TagEditDialog({super.key, this.tag, this.prefix = ''});
  final Tag? tag;

  /// Pre-filled start of a new tag's name (e.g. "work/" for a sub-tag).
  final String prefix;

  @override
  State<TagEditDialog> createState() => _TagEditDialogState();
}

class _TagEditDialogState extends State<TagEditDialog> {
  late final _name = TextEditingController(
    text: widget.tag?.name ?? widget.prefix,
  );
  late Color _color = Color(
    widget.tag?.colorValue ?? AppPalette.tagColors.first.toARGB32(),
  );
  bool _validColor = true;

  /// The colour is not one of the swatches.
  bool get _customColor =>
      !tagSwatches.any((c) => c.toARGB32() == _color.toARGB32());

  /// The spectrum is shown (from the start for a tag with a custom colour).
  late bool _pickerOpen = _customColor;

  late _Mark _mark;
  String _iconName = 'tag';
  String? _emoji;
  final _monogram = TextEditingController();
  final _emojiField = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    final spec = widget.tag?.icon;
    if (TagIconSpec.iconName(spec) case final name?) {
      _mark = _Mark.icon;
      _iconName = name;
    } else if (TagIconSpec.emojiOf(spec) case final emoji?) {
      _mark = _Mark.emoji;
      _emoji = emoji;
    } else if (TagIconSpec.monogramOf(spec) case final text?) {
      _mark = _Mark.monogram;
      _monogram.text = text;
    } else {
      _mark = _Mark.dot;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _monogram.dispose();
    _emojiField.dispose();
    super.dispose();
  }

  String? get _spec => switch (_mark) {
    _Mark.dot => null,
    _Mark.icon => TagIconSpec.icon(_iconName),
    _Mark.emoji => _emoji == null ? null : TagIconSpec.emoji(_emoji!),
    _Mark.monogram =>
      _monogram.text.trim().isEmpty
          ? null
          : TagIconSpec.monogram(_monogram.text.trim().toUpperCase()),
  };

  /// The last part of the name ("work/client" → "C") as a starting monogram.
  String get _initial {
    final last = _name.text.trim().split('/').last.trim();
    return last.isEmpty ? '' : last.characters.first.toUpperCase();
  }

  void _pickMark(_Mark mark) => setState(() {
    _mark = mark;
    // The open spectrum would push the new tab's choices out of view.
    _pickerOpen = false;
    if (mark == _Mark.monogram && _monogram.text.isEmpty) {
      _monogram.text = _initial;
    }
  });

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty || !_validColor) return;
    if (_customColor) {
      RecentColors.remember(_color).catchError((Object _) {});
    }
    Navigator.pop<TagDraft>(context, (
      name: name,
      color: _color.toARGB32(),
      icon: _spec,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final label = TextStyle(
      color: p.textMuted,
      fontSize: Fs.caption,
      fontWeight: FontWeight.w500,
    );
    return AppDialog(
      icon: LucideIcons.tag,
      iconColor: _validColor ? _color : null,
      title: context.tr(widget.tag == null ? 'New tag' : 'Edit tag'),
      width: 440,
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _Preview(spec: _spec, color: _color),
                const SizedBox(width: Sp.md),
                Expanded(
                  child: TextField(
                    contextMenuBuilder: fieldMenu,
                    controller: _name,
                    autofocus: true,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                    decoration: InputDecoration(
                      labelText: context.tr('Tag name'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Sp.lg),
            SegmentedControl<_Mark>(
              expand: true,
              selected: _mark,
              onChanged: _pickMark,
              segments: [
                Segment(value: _Mark.dot, label: context.tr('Dot')),
                Segment(value: _Mark.icon, label: context.tr('Icon')),
                Segment(value: _Mark.emoji, label: context.tr('Emoji')),
                Segment(value: _Mark.monogram, label: context.tr('Monogram')),
              ],
            ),
            const SizedBox(height: Sp.lg),
            Text(context.tr('Colour'), style: label),
            const SizedBox(height: Sp.sm),
            _Swatches(
              color: _color,
              custom: _customColor || _pickerOpen,
              onPick: (c) => setState(() {
                _color = c;
                _pickerOpen = false;
                _validColor = true;
              }),
              onCustom: () => setState(() => _pickerOpen = !_pickerOpen),
            ),
            if (_pickerOpen) ...[
              const SizedBox(height: Sp.md),
              ColorPickerPanel(
                color: _color,
                onChanged: (color) => setState(() => _color = color),
                onValidityChanged: (valid) =>
                    setState(() => _validColor = valid),
              ),
            ],
            ...switch (_mark) {
              _Mark.dot => const <Widget>[],
              _Mark.icon => [
                const SizedBox(height: Sp.lg),
                AppSearchField(
                  hint: context.tr('Search icons'),
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: Sp.sm),
                _IconGrid(
                  query: _query,
                  selected: _iconName,
                  color: _color,
                  onPick: (name) => setState(() => _iconName = name),
                ),
              ],
              _Mark.emoji => [
                const SizedBox(height: Sp.lg),
                _EmojiGrid(
                  selected: _emoji,
                  onPick: (e) => setState(() => _emoji = e),
                ),
                const SizedBox(height: Sp.sm),
                TextField(
                  contextMenuBuilder: fieldMenu,
                  controller: _emojiField,
                  decoration: InputDecoration(
                    hintText: context.tr('Or paste any emoji'),
                  ),
                  onChanged: (v) => setState(() {
                    final t = v.trim();
                    if (t.isNotEmpty) _emoji = t.characters.first;
                  }),
                ),
              ],
              _Mark.monogram => [
                const SizedBox(height: Sp.lg),
                TextField(
                  contextMenuBuilder: fieldMenu,
                  controller: _monogram,
                  maxLength: 2,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: context.tr('1–2 letters'),
                    counterText: '',
                  ),
                ),
              ],
            },
          ],
        ),
      ),
      actions: [
        const DialogCancelButton(),
        FilledButton(
          onPressed: !_validColor || _name.text.trim().isEmpty ? null : _save,
          child: Text(context.tr(widget.tag == null ? 'Create' : 'Save')),
        ),
      ],
    );
  }
}

/// The tag as it will look: its mark on a tint of its colour.
class _Preview extends StatelessWidget {
  const _Preview({required this.spec, required this.color});
  final String? spec;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('tag-preview'),
    width: 44,
    height: 44,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(Rad.md),
      border: Border.all(color: color.withValues(alpha: .35)),
    ),
    child: TagGlyph(spec: spec, color: color, size: 22),
  );
}

class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.color,
    required this.custom,
    required this.onPick,
    required this.onCustom,
  });
  final Color color;
  final bool custom;
  final ValueChanged<Color> onPick;
  final VoidCallback onCustom;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget ring({required bool on, required Widget child}) => Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: on ? p.text : Colors.transparent, width: 1.5),
      ),
      child: child,
    );
    return Wrap(
      spacing: Sp.xs,
      runSpacing: Sp.xs,
      children: [
        for (final c in tagSwatches)
          AppPressable(
            onTap: () => onPick(c),
            semanticLabel: '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16)}',
            builder: (context, s) => ring(
              on: !custom && c.toARGB32() == color.toARGB32(),
              child: DecoratedBox(
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                child: const SizedBox.square(dimension: 18),
              ),
            ),
          ),
        Tooltip(
          message: context.tr('Custom colour'),
          child: AppPressable(
            key: const ValueKey('tag-custom-colour'),
            onTap: onCustom,
            semanticLabel: context.tr('Custom colour'),
            builder: (context, s) => ring(
              on: custom,
              child: Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const SweepGradient(
                    colors: [
                      Color(0xFFE5534B),
                      Color(0xFFE3963E),
                      Color(0xFFC9A227),
                      Color(0xFF4CAF7A),
                      Color(0xFF4C8DF6),
                      Color(0xFF8E7CE6),
                      Color(0xFFE5534B),
                    ],
                  ),
                ),
                child: const Icon(
                  LucideIcons.plus,
                  size: 11,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _IconGrid extends StatelessWidget {
  const _IconGrid({
    required this.query,
    required this.selected,
    required this.color,
    required this.onPick,
  });
  final String query;
  final String selected;
  final Color color;
  final ValueChanged<String> onPick;

  /// "heartPulse" → "heart pulse", so "pulse" finds it.
  static String _words(String name) =>
      name.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]}').toLowerCase();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final q = query.trim().toLowerCase();
    final names = [
      for (final name in tagIcons.keys)
        if (q.isEmpty || _words(name).contains(q)) name,
    ];
    if (names.isEmpty) {
      return SizedBox(
        height: 72,
        child: Center(
          child: Text(
            context.tr('No icons found'),
            style: TextStyle(color: p.textMuted, fontSize: Fs.small),
          ),
        ),
      );
    }
    return SizedBox(
      height: 176,
      child: GridView.builder(
        padding: EdgeInsets.zero,
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 38,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        itemCount: names.length,
        itemBuilder: (context, i) {
          final name = names[i];
          final on = name == selected;
          return Tooltip(
            message: _words(name),
            waitDuration: const Duration(milliseconds: 600),
            child: AppPressable(
              key: ValueKey('tag-icon-$name'),
              onTap: () => onPick(name),
              semanticLabel: _words(name),
              builder: (context, s) => Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on
                      ? color.withValues(alpha: .16)
                      : s.hover
                      ? p.hover
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(Rad.sm),
                  border: Border.all(
                    color: on
                        ? color.withValues(alpha: .6)
                        : Colors.transparent,
                  ),
                ),
                child: Icon(tagIcons[name], size: 18, color: color),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EmojiGrid extends StatelessWidget {
  const _EmojiGrid({required this.selected, required this.onPick});
  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      children: [
        for (final e in _emojis)
          AppPressable(
            key: ValueKey('tag-emoji-$e'),
            onTap: () => onPick(e),
            semanticLabel: e,
            builder: (context, s) => Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: e == selected
                    ? p.selection
                    : s.hover
                    ? p.hover
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(Rad.sm),
              ),
              child: Text(e, style: const TextStyle(fontSize: 18, height: 1)),
            ),
          ),
      ],
    );
  }
}
