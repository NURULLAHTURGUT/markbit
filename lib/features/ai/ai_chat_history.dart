// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/ai_notifier.dart';
import '../../domain/search_query.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/markbit_icons.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/text_menu.dart';

/// The conversation title at the left of the assistant header, Notion style:
/// the AI mark, the active chat's title and a chevron. Clicking it opens the
/// chat history popover anchored under it.
class AiChatTitleButton extends StatefulWidget {
  const AiChatTitleButton({
    super.key,
    required this.title,
    required this.conversations,
    required this.activeId,
    required this.activeCount,
    required this.onSelect,
    required this.onNew,
    required this.onRename,
    required this.onDelete,
  });

  final String title;
  final List<AiConversation> conversations;
  final String? activeId;

  /// Message count of the active chat, which lives outside [conversations]
  /// while it is being written.
  final int activeCount;
  final ValueChanged<String> onSelect;
  final VoidCallback onNew;
  final ValueChanged<String> onRename;
  final ValueChanged<String> onDelete;

  @override
  State<AiChatTitleButton> createState() => _AiChatTitleButtonState();
}

class _AiChatTitleButtonState extends State<AiChatTitleButton> {
  final _link = LayerLink();
  final _portal = OverlayPortalController();

  void _toggle() => setState(_portal.toggle);

  void _close() {
    if (_portal.isShowing) setState(_portal.hide);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final open = _portal.isShowing;
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) => _HistoryPopover(
          link: _link,
          conversations: widget.conversations,
          activeId: widget.activeId,
          activeCount: widget.activeCount,
          onClose: _close,
          onSelect: (id) {
            _close();
            widget.onSelect(id);
          },
          onNew: () {
            _close();
            widget.onNew();
          },
          onRename: (id) {
            _close();
            widget.onRename(id);
          },
          onDelete: (id) {
            _close();
            widget.onDelete(id);
          },
        ),
        child: TapRegion(
          groupId: _link,
          child: AppPressable(
            key: const ValueKey('ai-chat-title'),
            onTap: _toggle,
            semanticLabel: context.tr('Chat history'),
            builder: (context, st) => AnimatedContainer(
              duration: Motion.fast,
              height: Density.controlSm,
              padding: const EdgeInsets.only(left: Sp.xs + 2, right: Sp.xs),
              decoration: BoxDecoration(
                color: open || st.hovered
                    ? p.menuHover
                    : p.menuHover.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(Rad.sm),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: Sp.xs + 2,
                children: [
                  Icon(MarkbitIcons.ai, size: 17, color: p.accentText),
                  Flexible(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.text,
                        fontSize: Fs.small,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: Motion.fast,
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
        ),
      ),
    );
  }
}

class _HistoryPopover extends StatefulWidget {
  const _HistoryPopover({
    required this.link,
    required this.conversations,
    required this.activeId,
    required this.activeCount,
    required this.onClose,
    required this.onSelect,
    required this.onNew,
    required this.onRename,
    required this.onDelete,
  });

  final LayerLink link;
  final List<AiConversation> conversations;
  final String? activeId;
  final int activeCount;
  final VoidCallback onClose;
  final ValueChanged<String> onSelect;
  final VoidCallback onNew;
  final ValueChanged<String> onRename;
  final ValueChanged<String> onDelete;

  @override
  State<_HistoryPopover> createState() => _HistoryPopoverState();
}

class _HistoryPopoverState extends State<_HistoryPopover> {
  final _query = TextEditingController();
  bool _searching = false;

  /// While a row's ⋯ menu is open the popover must not close on the tap
  /// that lands outside it (the menu is its own route).
  bool _menuOpen = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _rowMenu(BuildContext anchor, AiConversation chat) async {
    final box = anchor.findRenderObject() as RenderBox;
    final overlay =
        Overlay.of(anchor, rootOverlay: true).context.findRenderObject()
            as RenderBox;
    final origin = box.localToGlobal(
      Offset(0, box.size.height + 4),
      ancestor: overlay,
    );
    final p = context.palette;
    setState(() => _menuOpen = true);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        origin & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      constraints: const BoxConstraints(minWidth: 180),
      items: [
        AppMenuItem(
          value: 'rename',
          height: 34,
          child: Row(
            spacing: Sp.sm,
            children: [
              Icon(LucideIcons.pencil, size: 15, color: p.textMuted),
              Text(context.tr('Rename')),
            ],
          ),
        ),
        AppMenuItem(
          value: 'delete',
          height: 34,
          child: Row(
            spacing: Sp.sm,
            children: [
              Icon(LucideIcons.trash2, size: 15, color: p.danger),
              Text(
                context.tr('Delete conversation'),
                style: TextStyle(color: p.dangerText),
              ),
            ],
          ),
        ),
      ],
    );
    if (!mounted) return;
    setState(() => _menuOpen = false);
    switch (choice) {
      case 'rename':
        widget.onRename(chat.id);
      case 'delete':
        widget.onDelete(chat.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final query = foldSearch(_query.text.trim());
    final previews = <String, String>{};
    if (query.isNotEmpty) {
      for (final chat in widget.conversations) {
        for (final item in chat.items.reversed) {
          final start = foldSearch(item.text).indexOf(query);
          if (start < 0) continue;
          previews[chat.id] = item.text
              .substring(start)
              .replaceAll(RegExp(r'\s+'), ' ');
          break;
        }
      }
    }
    final chats = [
      for (final chat in widget.conversations.reversed)
        if (query.isEmpty ||
            foldSearch(chat.title).contains(query) ||
            previews.containsKey(chat.id))
          chat,
    ];
    return Stack(
      children: [
        CompositedTransformFollower(
          link: widget.link,
          targetAnchor: Alignment.bottomLeft,
          offset: const Offset(0, 6),
          child: TapRegion(
            groupId: widget.link,
            onTapOutside: (_) {
              if (!_menuOpen) widget.onClose();
            },
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape):
                    widget.onClose,
              },
              child: Focus(
                autofocus: true,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    key: const ValueKey('ai-chat-history'),
                    width: 300,
                    constraints: const BoxConstraints(maxHeight: 380),
                    decoration: BoxDecoration(
                      color: p.elevated,
                      borderRadius: BorderRadius.circular(Rad.lg),
                      border: Border.all(color: p.border),
                      boxShadow: p.shadowDropdown,
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              Sp.sm,
                              Sp.sm,
                              Sp.sm,
                              Sp.xs,
                            ),
                            child: SizedBox(
                              height: 30,
                              child: _searching
                                  ? _SearchField(
                                      controller: _query,
                                      onChanged: (_) => setState(() {}),
                                      onClose: () => setState(() {
                                        _searching = false;
                                        _query.clear();
                                      }),
                                    )
                                  : Row(
                                      children: [
                                        const SizedBox(width: Sp.xs),
                                        Expanded(
                                          child: Text(
                                            context.tr('Chats'),
                                            style: TextStyle(
                                              color: p.textFaint,
                                              fontSize: Fs.caption,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        _SmallIconButton(
                                          icon: LucideIcons.search,
                                          tooltip: context.tr('Search chats'),
                                          onTap: () =>
                                              setState(() => _searching = true),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                          Flexible(
                            child: chats.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: Sp.md,
                                      vertical: Sp.md,
                                    ),
                                    child: Text(
                                      context.tr('No matching chats'),
                                      style: TextStyle(
                                        color: p.textMuted,
                                        fontSize: Fs.small,
                                      ),
                                    ),
                                  )
                                : ListView(
                                    shrinkWrap: true,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: Sp.xs,
                                    ),
                                    children: [
                                      for (final chat in chats)
                                        _HistoryRow(
                                          key: ValueKey(
                                            'ai-chat-row-${chat.id}',
                                          ),
                                          title: chat.title,
                                          match: previews[chat.id],
                                          count: chat.id == widget.activeId
                                              ? widget.activeCount
                                              : chat.items.length,
                                          active: chat.id == widget.activeId,
                                          onTap: () => widget.onSelect(chat.id),
                                          onMenu: (anchor) =>
                                              _rowMenu(anchor, chat),
                                        ),
                                    ],
                                  ),
                          ),
                          Divider(height: Sp.md, color: p.separator),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              Sp.xs,
                              0,
                              Sp.xs,
                              Sp.xs,
                            ),
                            child: _HistoryAction(
                              icon: LucideIcons.squarePen,
                              label: context.tr('New chat'),
                              onTap: widget.onNew,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onClose},
      child: TextField(
        contextMenuBuilder: fieldMenu,
        key: const ValueKey('ai-chat-search'),
        controller: controller,
        autofocus: true,
        onChanged: onChanged,
        style: TextStyle(color: p.text, fontSize: Fs.small),
        decoration: InputDecoration(
          isDense: true,
          hintText: context.tr('Type to search'),
          prefixIcon: Icon(LucideIcons.search, size: 14, color: p.textMuted),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 30,
            minHeight: 30,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 7),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatefulWidget {
  const _HistoryRow({
    super.key,
    required this.title,
    required this.count,
    this.match,
    required this.active,
    required this.onTap,
    required this.onMenu,
  });

  final String title;
  final int count;
  final String? match;
  final bool active;
  final VoidCallback onTap;
  final ValueChanged<BuildContext> onMenu;

  @override
  State<_HistoryRow> createState() => _HistoryRowState();
}

class _HistoryRowState extends State<_HistoryRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final messages = (widget.count + 1) ~/ 2;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: widget.match == null ? 38 : 52,
          padding: const EdgeInsets.only(left: Sp.sm, right: Sp.xs),
          decoration: BoxDecoration(
            color: widget.active
                ? p.fill
                : _hover
                ? p.menuHover
                : null,
            borderRadius: BorderRadius.circular(Rad.sm),
          ),
          child: Row(
            spacing: Sp.sm,
            children: [
              Icon(
                LucideIcons.messageCircle,
                size: 15,
                color: widget.active ? p.text : p.textMuted,
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.text,
                        fontSize: Fs.small,
                        fontWeight: widget.active
                            ? FontWeight.w500
                            : FontWeight.w400,
                      ),
                    ),
                    if (widget.match != null)
                      Text(
                        widget.match!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: Fs.caption,
                          color: p.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (_hover)
                Builder(
                  builder: (anchor) => _SmallIconButton(
                    icon: LucideIcons.ellipsis,
                    tooltip: context.tr('Chat actions'),
                    onTap: () => widget.onMenu(anchor),
                  ),
                )
              else if (messages > 0)
                Padding(
                  padding: const EdgeInsets.only(right: Sp.xs + 2),
                  child: Text(
                    '$messages',
                    style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryAction extends StatelessWidget {
  const _HistoryAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      onTap: onTap,
      semanticLabel: label,
      builder: (context, st) => Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
        decoration: BoxDecoration(
          color: st.hovered ? p.menuHover : null,
          borderRadius: BorderRadius.circular(Rad.sm),
        ),
        child: Row(
          spacing: Sp.sm,
          children: [
            Icon(icon, size: 15, color: p.textMuted),
            Text(
              label,
              style: TextStyle(color: p.textMuted, fontSize: Fs.small),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallIconButton extends StatelessWidget {
  const _SmallIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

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
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: st.hovered ? p.menuHover : null,
            borderRadius: BorderRadius.circular(Rad.xs),
          ),
          child: Icon(icon, size: 14, color: p.textMuted),
        ),
      ),
    );
  }
}
