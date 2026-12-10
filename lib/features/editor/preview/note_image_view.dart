import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../data/note_images.dart';

typedef ImageLayout = ({double columnWidth, Size natural, Size displayed});

final _embeddedDimensions = Expando<Future<Size?>>();

Future<Size?> _measureEmbedded(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    codec = await descriptor.instantiateCodec(targetWidth: 1, targetHeight: 1);
    // Keep the existing stream for animated images, including while resizing
    // the preview pane. Reading frameCount does not decode an image frame.
    if (codec.frameCount != 1) return null;
    return Size(descriptor.width.toDouble(), descriptor.height.toDouble());
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

enum ImageResizeEdge { right, bottom, corner }

Size resizeImage(
  Size start,
  Offset delta,
  ImageResizeEdge edge,
  double columnWidth, {
  bool lockRatio = false,
}) {
  final minWidth = math.min(48.0, columnWidth);
  final width = start.width + delta.dx;
  final height = start.height + delta.dy;
  if (lockRatio || edge == ImageResizeEdge.corner) {
    final scale = switch (edge) {
      ImageResizeEdge.right => width / start.width,
      ImageResizeEdge.bottom => height / start.height,
      ImageResizeEdge.corner =>
        1 +
            (delta.dx * start.width + delta.dy * start.height) /
                (start.width * start.width + start.height * start.height),
    };
    final maxScale = math.min(columnWidth / start.width, 1600 / start.height);
    final minScale = math.min(
      maxScale,
      math.max(minWidth / start.width, 48 / start.height),
    );
    return start * scale.clamp(minScale, maxScale);
  }
  return switch (edge) {
    ImageResizeEdge.right => Size(
      width.clamp(minWidth, columnWidth),
      start.height.clamp(48.0, 1600.0),
    ),
    ImageResizeEdge.bottom => Size(
      start.width.clamp(minWidth, columnWidth),
      height.clamp(48, 1600),
    ),
    ImageResizeEdge.corner => start,
  };
}

class NoteImageView extends StatefulWidget {
  const NoteImageView({
    super.key,
    required this.provider,
    required this.alt,
    required this.options,
    this.selected = false,
    this.onSelect,
    this.onEdit,
    this.onResize,
    this.onResizeActivity,
    this.decodeColumnWidth,
  });

  final ImageProvider provider;
  final String? alt;
  final ImageOptions options;
  final bool selected;
  final VoidCallback? onSelect;
  final ValueChanged<ImageLayout?>? onEdit;
  final ValueChanged<ImageOptions>? onResize;
  final ValueChanged<bool>? onResizeActivity;

  /// Stable upper bound for preview layout, so resizing the pane doesn't
  /// change the image's cache key or decode a frame for each new width.
  final double? decodeColumnWidth;

  @override
  State<NoteImageView> createState() => _NoteImageViewState();
}

class _NoteImageViewState extends State<NoteImageView> {
  late final _listener = ImageStreamListener(_imageLoaded, onError: (_, _) {});
  ImageStream? _stream;
  Future<Size?>? _measurement;
  MemoryImage? _measuredProvider;
  bool _measuring = false;
  Size? _natural;
  Size? _draft;
  bool _hover = false;
  int? _pointer;
  Offset _origin = Offset.zero;
  Size _start = Size.zero;
  double _columnWidth = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(NoteImageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider ||
        oldWidget.decodeColumnWidth != widget.decodeColumnWidth ||
        oldWidget.options.naturalSize != widget.options.naturalSize ||
        (oldWidget.onResize == null) != (widget.onResize == null)) {
      _resolve();
    }
  }

  void _resolve() {
    final provider = widget.provider;
    if (widget.decodeColumnWidth != null &&
        !widget.options.naturalSize &&
        widget.onResize == null &&
        provider is MemoryImage) {
      if (_measuredProvider == provider) return;
      _stream?.removeListener(_listener);
      _stream = null;
      _measuredProvider = provider;
      _natural = null;
      _measuring = true;
      final pending = _embeddedDimensions[provider.bytes] ??= _measureEmbedded(
        provider.bytes,
      );
      _measurement = pending;
      pending.then((size) {
        _embeddedDimensions[provider.bytes] = SynchronousFuture(size);
        if (!mounted || !identical(_measurement, pending)) return;
        setState(() {
          _measuring = false;
          if (size == null) {
            _resolveFull();
          } else {
            _natural = size / provider.scale;
          }
        });
      });
      return;
    }
    _measurement = null;
    _measuredProvider = null;
    _measuring = false;
    _resolveFull();
  }

  void _resolveFull() {
    final next = widget.provider.resolve(
      createLocalImageConfiguration(context),
    );
    if (_stream?.key == next.key) return;
    _stream?.removeListener(_listener);
    _natural = null;
    _stream = next..addListener(_listener);
  }

  ImageProvider _displayProvider(
    Size? displayed,
    BoxFit fit,
    double column,
    double dpr,
  ) {
    final provider = _measuredProvider;
    final natural = _natural;
    if (provider == null ||
        natural == null ||
        displayed == null ||
        !displayed.isFinite ||
        displayed.isEmpty) {
      return widget.provider;
    }
    final sourceWidth = (natural.width * provider.scale).round();
    final sourceHeight = (natural.height * provider.scale).round();
    final maxSize = _imageSize(math.max(widget.decodeColumnWidth!, column));
    final fitted = applyBoxFit(
      fit,
      natural,
      Size(maxSize.$1, maxSize.$2 ?? displayed.height),
    );
    final scale =
        fitted.destination.width * dpr / (fitted.source.width * provider.scale);

    // Round up to an integer size with exactly the original aspect ratio.
    // This keeps contain/cover geometry identical, including cropped images.
    final steps = sourceWidth.gcd(sourceHeight);
    final target = (steps * scale).ceil().clamp(1, steps);
    if (target >= steps * .8) return provider;
    return ResizeImage(
      provider,
      width: sourceWidth ~/ steps * target,
      height: sourceHeight ~/ steps * target,
    );
  }

  (double, double?) _imageSize(double limit) {
    final options = widget.options;
    final natural = _natural;
    final relativeWidth = limit * options.width / 100;
    final preferredWidth =
        options.widthPixels?.toDouble() ??
        (options.naturalSize
            ? natural?.width ?? limit
            : options.height != null
            ? relativeWidth
            : math.min(relativeWidth, natural?.width ?? relativeWidth));
    final width = math.min(limit, preferredWidth);
    final height = switch (options.height) {
      final pixels? when options.widthPixels != null =>
        pixels * width / options.widthPixels!,
      final pixels? => pixels.toDouble(),
      null => natural == null ? null : width * natural.height / natural.width,
    };
    return (width, height);
  }

  void _imageLoaded(ImageInfo image, bool synchronous) {
    final size = Size(
      image.image.width / image.scale,
      image.image.height / image.scale,
    );
    image.dispose();
    if (_natural == size) return;
    if (synchronous) {
      _natural = size;
    } else {
      setState(() => _natural = size);
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    if (_pointer != null) widget.onResizeActivity?.call(false);
    super.dispose();
  }

  void _finish(PointerEvent event, {required bool commit}) {
    if (_pointer != event.pointer) return;
    final size = _draft;
    setState(() {
      _pointer = null;
      _draft = null;
    });
    widget.onResizeActivity?.call(false);
    if (commit && size != null && size != _start) {
      widget.onResize?.call(
        widget.options.resized(
          widthPixels: size.width.round(),
          height: size.height.round(),
        ),
      );
    }
  }

  Widget _handle(
    ImageResizeEdge edge,
    Size current,
    double width,
    double inset,
  ) {
    final p = context.palette;
    final (cursor, label) = switch (edge) {
      ImageResizeEdge.right => (
        SystemMouseCursors.resizeLeftRight,
        'Resize image width',
      ),
      ImageResizeEdge.bottom => (
        SystemMouseCursors.resizeUpDown,
        'Resize image height',
      ),
      ImageResizeEdge.corner => (
        SystemMouseCursors.resizeUpLeftDownRight,
        'Scale image proportionally',
      ),
    };
    return Positioned(
      left:
          inset +
          (edge == ImageResizeEdge.bottom
              ? current.width / 2
              : current.width - .5) -
          12,
      top:
          (edge == ImageResizeEdge.right
              ? current.height / 2
              : current.height) -
          12,
      child: MouseRegion(
        cursor: cursor,
        child: Semantics(
          label: context.tr(label),
          child: Listener(
            key: ValueKey('image-resize-${edge.name}'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (_pointer != null || event.buttons != kPrimaryButton) return;
              _pointer = event.pointer;
              _origin = event.position;
              _start = current;
              _columnWidth = width;
              widget.onResizeActivity?.call(true);
              widget.onSelect?.call();
              setState(() => _draft = current);
            },
            onPointerMove: (event) {
              if (_pointer != event.pointer) return;
              setState(
                () => _draft = resizeImage(
                  _start,
                  event.position - _origin,
                  edge,
                  _columnWidth,
                  lockRatio: HardwareKeyboard.instance.isShiftPressed,
                ),
              );
            },
            onPointerUp: (event) => _finish(event, commit: true),
            onPointerCancel: (event) => _finish(event, commit: false),
            child: SizedBox.square(
              dimension: 24,
              child: Center(
                child: Container(
                  width: edge == ImageResizeEdge.bottom ? 18 : 12,
                  height: edge == ImageResizeEdge.right ? 18 : 12,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.border),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 3),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final options = widget.options;
      final natural = _natural;
      final limit = constraints.maxWidth;
      final (width, height) = _imageSize(limit);
      final current = _draft ?? (height == null ? null : Size(width, height));
      final layout = natural == null || current == null
          ? null
          : (columnWidth: limit, natural: natural, displayed: current);
      final editable = widget.onResize != null;
      final handles =
          editable &&
          current != null &&
          natural != null &&
          (_hover || widget.selected || _pointer != null);
      final fit = options.height != null || _draft != null
          ? BoxFit.cover
          : BoxFit.contain;
      final radius = BorderRadius.circular(
        options.rounded || options.height != null || _draft != null
            ? Rad.md
            : 0,
      );
      Widget image = ClipRRect(
        borderRadius: radius,
        child: _measuring
            ? SizedBox(
                width: width.isFinite ? width : null,
                height: current?.height,
              )
            : Image(
                image: _displayProvider(
                  current,
                  fit,
                  limit,
                  MediaQuery.devicePixelRatioOf(context),
                ),
                width: current?.width ?? (width.isFinite ? width : null),
                height: current?.height,
                fit: fit,
                semanticLabel: widget.alt,
                errorBuilder: (_, _, _) =>
                    Text(widget.alt ?? context.tr('Image')),
              ),
      );
      if (widget.onSelect != null || widget.onEdit != null) {
        image = InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          borderRadius: radius,
          onTap: widget.onSelect ?? () => widget.onEdit?.call(layout),
          onDoubleTap: editable
              ? () => widget.onResize?.call(options.resized(naturalSize: true))
              : null,
          child: image,
        );
      }
      final hoverRoom = editable && current != null
          ? (limit - current.width).clamp(0.0, 12.0)
          : 0.0;
      final leftRoom = options.align == 'center' ? hoverRoom / 2 : 0.0;
      final rightRoom = options.align == 'right' ? 0.0 : hoverRoom - leftRoom;
      return Align(
        alignment: switch (options.align) {
          'center' => Alignment.topCenter,
          'right' => Alignment.topRight,
          _ => Alignment.topLeft,
        },
        child: MouseRegion(
          onEnter: editable ? (_) => setState(() => _hover = true) : null,
          onExit: editable ? (_) => setState(() => _hover = false) : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      left: leftRoom,
                      right: rightRoom,
                      bottom: editable ? Sp.sm : 0,
                    ),
                    child: image,
                  ),
                  if (editable && widget.selected && widget.onEdit != null)
                    Positioned(
                      top: Sp.xs,
                      right: Sp.xs + rightRoom,
                      child: AppIconButton(
                        icon: LucideIcons.scan,
                        tooltip: context.tr('Resize image'),
                        onPressed: () => widget.onEdit?.call(layout),
                      ),
                    ),
                  if (handles)
                    for (final edge in ImageResizeEdge.values)
                      _handle(edge, current, limit, leftRoom),
                  if (_draft case final draft?)
                    Positioned(
                      bottom: Sp.sm * 2,
                      left: Sp.sm + leftRoom,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .72),
                            borderRadius: BorderRadius.circular(Rad.pill),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Sp.sm,
                              vertical: Sp.xs,
                            ),
                            child: Text(
                              context.tr('{width} × {height}', {
                                'width': draft.width.round(),
                                'height': draft.height.round(),
                              }),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: Fs.caption,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (options.caption.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Sp.sm),
                  child: Text(
                    options.caption.replaceAll('&#124;', '|'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.palette.textMuted,
                      fontSize: Fs.small,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
