import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/search_query.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/kit/modal.dart';

class PickerOption<T> {
  const PickerOption(this.value, this.label, {this.icon});
  final T value;
  final String label;
  final IconData? icon;
}

Future<T?> showSearchablePicker<T>(
  BuildContext context, {
  required String title,
  required List<PickerOption<T>> options,
  T? selected,
  PickerOption<T>? action,
}) => showAppDialog<T>(
  context: context,
  builder: (_) => _Picker<T>(
    title: title,
    options: options,
    selected: selected,
    action: action,
  ),
);

class _Picker<T> extends StatefulWidget {
  const _Picker({
    required this.title,
    required this.options,
    this.selected,
    this.action,
  });
  final String title;
  final List<PickerOption<T>> options;
  final T? selected;
  final PickerOption<T>? action;
  @override
  State<_Picker<T>> createState() => _PickerState<T>();
}

class _PickerState<T> extends State<_Picker<T>> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  String _query = '';
  int? _active;

  @override
  void dispose() {
    _scroll.dispose();
    _focus.dispose();
    _input.dispose();
    super.dispose();
  }

  void _filter(String value) {
    setState(() {
      _query = foldSearch(value.trim());
      _active = _query.isEmpty ? null : 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final matches = _query.isEmpty
        ? widget.options
        : widget.options
              .where((option) => foldSearch(option.label).contains(_query))
              .toList();
    final extent = MediaQuery.textScalerOf(context).scale(Fs.small) * 1.4 + 23;
    void move(int delta) {
      if (matches.isEmpty) return;
      setState(
        () => _active =
            ((_active ?? (delta > 0 ? -1 : 0)) + delta) % matches.length,
      );
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      final top = _active! * extent;
      final bottom = top + extent;
      if (top < pos.pixels) {
        _scroll.jumpTo(top);
      } else if (bottom > pos.pixels + pos.viewportDimension) {
        _scroll.jumpTo(
          (bottom - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent),
        );
      }
    }

    void accept() {
      if (matches.isNotEmpty) {
        Navigator.pop(context, matches[_active ?? 0].value);
      }
    }

    return AppDialog(
      icon: LucideIcons.fileSearch,
      title: widget.title,
      width: 440,
      height: (widget.options.length * 42.0 + 290).clamp(360.0, 600.0),
      scrollable: false,
      bodyPadding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  move(1),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
              const SingleActivator(LogicalKeyboardKey.enter): accept,
              const SingleActivator(LogicalKeyboardKey.numpadEnter): accept,
            },
            child: AppSearchField(
              autofocus: true,
              focusNode: _focus,
              controller: _input,
              hint: context.tr('Search'),
              trailing: _input.text.isEmpty
                  ? null
                  : AppIconButton(
                      icon: LucideIcons.x,
                      tooltip: context.tr('Clear search'),
                      onPressed: () {
                        _input.clear();
                        _filter('');
                        _focus.requestFocus();
                      },
                    ),
              onChanged: _filter,
              onSubmitted: (_) => accept(),
            ),
          ),
          const SizedBox(height: Sp.sm),
          Expanded(
            child: matches.isEmpty
                ? DialogEmptyState(
                    icon: LucideIcons.searchX,
                    message: context.tr('No results'),
                  )
                : ListView.builder(
                    itemCount: matches.length,
                    controller: _scroll,
                    itemExtent: extent,
                    itemBuilder: (context, index) {
                      final option = matches[index];
                      return DialogListItem(
                        selected:
                            (_active ?? (_query.isEmpty ? -1 : 0)) == index,
                        trailing: option.value == widget.selected
                            ? Icon(
                                LucideIcons.check,
                                size: 16,
                                color: p.accentText,
                              )
                            : null,
                        leading: option.icon == null ? null : Icon(option.icon),
                        title: Tooltip(
                          message: option.label,
                          child: Text(
                            option.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        onTap: () => Navigator.pop(context, option.value),
                      );
                    },
                  ),
          ),
        ],
      ),
      footerLeading: widget.action == null
          ? null
          : TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: p.accent),
              onPressed: () => Navigator.pop(context, widget.action!.value),
              icon: Icon(widget.action!.icon ?? LucideIcons.plus, size: 16),
              label: Text(widget.action!.label),
            ),
      actions: const [DialogCancelButton()],
    );
  }
}
