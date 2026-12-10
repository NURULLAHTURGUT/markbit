import 'package:flutter/services.dart';

import 'preview/note_image_view.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../data/note_images.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/toggles.dart';

Future<ImageOptions?> showImageSizeDialog(
  BuildContext context, {
  ImageOptions initial = const ImageOptions(),
  bool editing = false,
  ImageLayout? layout,
}) => showAppDialog<ImageOptions>(
  context: context,
  builder: (_) => _ImageSizeDialog(initial, editing, layout),
);

class _ImageSizeDialog extends StatefulWidget {
  const _ImageSizeDialog(this.initial, this.editing, this.layout);
  final ImageLayout? layout;
  final ImageOptions initial;
  final bool editing;
  @override
  State<_ImageSizeDialog> createState() => _ImageSizeDialogState();
}

class _ImageSizeDialogState extends State<_ImageSizeDialog> {
  late bool _pixels =
      widget.initial.widthPixels != null || widget.initial.naturalSize;
  late bool _naturalSize = widget.initial.naturalSize;
  late bool _locked = widget.initial.height == null && _ratio != null;
  bool _widthEdited = false;
  bool _heightEdited = false;
  late final _width = TextEditingController(text: _initialWidth);
  late final _height = TextEditingController(
    text: widget.initial.height?.toString(),
  );
  String get _initialWidth =>
      widget.initial.widthPixels?.toString() ??
      (widget.initial.naturalSize
          ? widget.layout?.displayed.width.round().toString() ?? ''
          : widget.initial.width.toString());

  int get _maxWidth =>
      (widget.layout?.columnWidth.floor() ?? 1600).clamp(1, 16000);
  int get _minWidth => _maxWidth < 48 ? _maxWidth : 48;
  double? get _ratio => widget.layout?.displayed.aspectRatio;

  void _setWidth(int value, {required bool pixels}) {
    _width.text = value.toString();
    _widthChanged(_width.text, pixels: pixels);
  }

  void _widthChanged(String value, {bool? pixels}) {
    setState(() {
      _naturalSize = false;
      _widthEdited = true;
      if (pixels != null) _pixels = pixels;
      final width = int.tryParse(value);
      final ratio = _ratio;
      if (!_locked || width == null || ratio == null || _height.text.isEmpty) {
        return;
      }
      final px = _pixels ? width : width * widget.layout!.columnWidth / 100;
      _height.text = (px / ratio).round().clamp(48, 1600).toString();
    });
  }

  void _heightChanged(String value) {
    _heightEdited = true;
    final parsed = int.tryParse(value);
    final ratio = _ratio;
    if (_locked && parsed != null && ratio != null) {
      setState(() {
        _naturalSize = false;
        _pixels = true;
        _widthEdited = true;
        _width.text = (parsed.clamp(48, 1600) * ratio)
            .round()
            .clamp(_minWidth, _maxWidth)
            .toString();
      });
    }
  }

  late String align = widget.initial.align;
  late bool rounded = widget.initial.rounded;
  late final caption = TextEditingController(text: widget.initial.caption);
  @override
  void dispose() {
    _width.dispose();
    _height.dispose();
    caption.dispose();
    super.dispose();
  }

  Widget _choices(
    List<({String label, IconData? icon, bool selected, VoidCallback choose})>
    choices,
  ) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.codeBg,
        borderRadius: BorderRadius.circular(Rad.lg),
      ),
      child: Row(
        children: [
          for (var i = 0; i < choices.length; i++) ...[
            if (i != 0) const SizedBox(width: 4),
            Expanded(
              child: Semantics(
                selected: choices[i].selected,
                child: TextButton(
                  style: TextButton.styleFrom(
                    enabledMouseCursor: SystemMouseCursors.click,
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    foregroundColor: choices[i].selected
                        ? p.accent
                        : p.textMuted,
                    backgroundColor: choices[i].selected
                        ? p.accent.withValues(alpha: p.isDark ? .18 : .09)
                        : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Rad.md),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: AppTheme.uiFont,
                      fontSize: Fs.small,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: choices[i].choose,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (choices[i].icon != null) ...[
                        Icon(choices[i].icon, size: 16),
                        const SizedBox(width: 6),
                      ],
                      Flexible(child: Text(choices[i].label, maxLines: 1)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _apply() {
    final typedWidth = int.tryParse(_width.text);
    final height = int.tryParse(_height.text)?.clamp(48, 1600);
    final widthPercent =
        (_pixels ? widget.initial.width : typedWidth ?? widget.initial.width)
            .clamp(10, 100);
    final naturalSize = _naturalSize && height == null;
    final column = widget.layout?.columnWidth;
    final dimensionsChanged = _widthEdited || _heightEdited;
    final widthPx = switch (column) {
      _ when !dimensionsChanged => widget.initial.widthPixels,
      _ when _pixels && !naturalSize =>
        typedWidth ?? widget.initial.widthPixels ?? _maxWidth,
      final _? when height != null && !_widthEdited =>
        widget.layout!.displayed.width.round(),
      final width? when height != null => (width * widthPercent / 100).round(),
      _ => null,
    };
    final lockedSize = switch ((widget.layout, widthPx, height)) {
      (final layout?, final width?, int()) when _locked && dimensionsChanged =>
        resizeImage(
          layout.displayed,
          Offset(width - layout.displayed.width, 0),
          ImageResizeEdge.right,
          layout.columnWidth,
          lockRatio: true,
        ),
      _ => null,
    };
    Navigator.pop(
      context,
      ImageOptions(
        width: widthPercent,
        widthPixels:
            lockedSize?.width.round() ??
            (dimensionsChanged
                ? widthPx?.clamp(_minWidth, _maxWidth)
                : widthPx),
        height: lockedSize?.height.round() ?? height,
        naturalSize: naturalSize,
        align: align,
        caption: caption.text.trim(),
        rounded: rounded,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final label = TextStyle(
      color: p.text,
      fontSize: Fs.small,
      fontWeight: FontWeight.w600,
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          style: TextButton.styleFrom(
            enabledMouseCursor: SystemMouseCursors.click,
            minimumSize: const Size(64, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            textStyle: const TextStyle(
              fontFamily: AppTheme.uiFont,
              fontSize: Fs.small,
              fontWeight: FontWeight.w600,
            ),
          ),
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        const SizedBox(width: Sp.sm),
        FilledButton(
          style: FilledButton.styleFrom(
            enabledMouseCursor: SystemMouseCursors.click,
            minimumSize: const Size(76, 36),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            textStyle: const TextStyle(
              fontFamily: AppTheme.uiFont,
              fontSize: Fs.small,
              fontWeight: FontWeight.w600,
            ),
          ),
          onPressed: _apply,
          child: Text(context.tr('Apply')),
        ),
      ],
    );
    final remove = TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: p.danger,
        enabledMouseCursor: SystemMouseCursors.click,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: const TextStyle(
          fontFamily: AppTheme.uiFont,
          fontSize: Fs.small,
        ),
      ),
      onPressed: () => Navigator.pop(context, const ImageOptions(remove: true)),
      icon: const Icon(LucideIcons.trash2, size: 16),
      label: Text(context.tr('Remove image')),
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: Sp.lg,
        vertical: Sp.xl,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight:
              (MediaQuery.sizeOf(context).height -
                      MediaQuery.viewInsetsOf(context).bottom -
                      48)
                  .clamp(120, 720),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 16, 16),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(Rad.md),
                    ),
                    child: Icon(
                      LucideIcons.settings,
                      size: 18,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Text(
                      context.tr('Image options'),
                      style: TextStyle(
                        color: p.text,
                        fontSize: Fs.dialogTitle,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AppIconButton(
                    icon: LucideIcons.x,
                    tooltip: context.tr('Close'),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _choices([
                      for (final value in [25, 50, 75, 100])
                        (
                          label: '$value%',
                          icon: null,
                          selected:
                              !_pixels && int.tryParse(_width.text) == value,
                          choose: () => _setWidth(value, pixels: false),
                        ),
                    ]),
                    const SizedBox(height: Sp.sm),
                    Wrap(
                      spacing: Sp.sm,
                      runSpacing: Sp.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 120,
                          child: TextField(
                            key: const ValueKey('image-width'),
                            controller: _width,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: _widthChanged,
                            decoration: InputDecoration(
                              labelText: context.tr('Width'),
                              suffixText: _pixels ? 'px' : '%',
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 120,
                          child: TextField(
                            key: const ValueKey('image-height'),
                            controller: _height,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: _heightChanged,
                            decoration: InputDecoration(
                              labelText: context.tr('Height (px)'),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('Lock aspect ratio'),
                          isSelected: _locked,
                          style: IconButton.styleFrom(
                            enabledMouseCursor: SystemMouseCursors.click,
                            foregroundColor: _locked ? p.accent : p.textMuted,
                          ),
                          onPressed: _ratio == null
                              ? null
                              : () => setState(() => _locked = !_locked),
                          icon: const Icon(LucideIcons.lockOpen),
                          selectedIcon: const Icon(LucideIcons.lock),
                        ),
                      ],
                    ),
                    const SizedBox(height: Sp.xl),
                    Text(context.tr('Image alignment'), style: label),
                    const SizedBox(height: Sp.sm),
                    _choices([
                      for (final entry in [
                        ('left', 'Left', LucideIcons.alignLeft),
                        ('center', 'Center', LucideIcons.alignCenter),
                        ('right', 'Right', LucideIcons.alignRight),
                      ])
                        (
                          label: context.tr(entry.$2),
                          icon: entry.$3,
                          selected: align == entry.$1,
                          choose: () => setState(() => align = entry.$1),
                        ),
                    ]),
                    const SizedBox(height: Sp.xl),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.tr('Image caption'),
                            style: label,
                          ),
                        ),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: caption,
                          builder: (_, value, _) => Text(
                            '${value.text.characters.length}/160',
                            style: TextStyle(
                              color: p.textFaint,
                              fontSize: Fs.caption,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Sp.sm),
                    TextField(
                      key: const ValueKey('image-caption'),
                      controller: caption,
                      maxLength: 160,
                      minLines: 2,
                      maxLines: 3,
                      style: TextStyle(color: p.text, fontSize: Fs.body),
                      decoration: InputDecoration(
                        hintText: context.tr('Optional caption'),
                        counterText: '',
                        contentPadding: const EdgeInsets.all(Sp.md),
                      ),
                    ),
                    const SizedBox(height: Sp.lg),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Sp.md,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.codeBg,
                        borderRadius: BorderRadius.circular(Rad.lg),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            LucideIcons.squareRoundCorner,
                            color: p.textMuted,
                            size: 18,
                          ),
                          const SizedBox(width: Sp.md),
                          Expanded(
                            child: Text(
                              context.tr('Rounded corners'),
                              style: TextStyle(
                                color: p.text,
                                fontSize: Fs.small,
                              ),
                            ),
                          ),
                          AppSwitch(
                            value: rounded,
                            onChanged: (v) => setState(() => rounded = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: LayoutBuilder(
                builder: (_, constraints) {
                  if (constraints.maxWidth < 345 && widget.editing) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(alignment: Alignment.centerLeft, child: remove),
                        const SizedBox(height: 4),
                        Align(alignment: Alignment.centerRight, child: actions),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      if (widget.editing) remove,
                      const Spacer(),
                      actions,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
