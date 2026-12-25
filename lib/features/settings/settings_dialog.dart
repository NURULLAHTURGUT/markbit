import '../backdrop/ascii_backdrop.dart';
import '../backdrop/ascii_scenes.dart';
import '../../core/theme/markbit_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../application/collections.dart';
import '../../application/shortcuts.dart';
import '../../core/l10n/app_strings.dart';
import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../application/providers.dart';
import '../../application/auto_backup.dart';
import '../../application/data_reset.dart';
import '../../application/persistence_coordinator.dart';
import '../../application/ui_providers.dart';
import '../../application/ai_notifier.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/platform_info.dart';
import '../../data/export_service.dart';
import 'dart:convert';
import '../../data/backup_service.dart';
import '../../data/repository/chat_store.dart';
import '../../data/repository/library_repository.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/note.dart';
import '../../domain/languages.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/theme_preview.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/segmented_control.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/import_dialog.dart';
import 'shortcuts_tab.dart';
import 'settings_section.dart';
import 'integrations_tab.dart';
import '../../data/mcp/mcp_catalogue.dart';
import 'connections/ai_settings_tab.dart';
import 'connections/mcp_strings.dart';
import 'connections/mcp_tab.dart';
import '../../core/widgets/kit/select.dart';
import '../../domain/search_query.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/theme_reveal.dart';
import '../../core/widgets/kit/toggles.dart';
import '../../core/widgets/kit/spinner.dart';
import '../../core/util/friendly_error.dart';
import '../../core/util/file_dialogs.dart';
import '../../core/widgets/kit/text_menu.dart';

Future<void> showSettingsDialog(
  BuildContext context, {
  int initialTab = generalSettingsTab,
}) {
  return showAppDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .42),
    builder: (_) => AppDialogSurface(
      width: 1120,
      height: 760,
      child: SettingsView(initialTab: initialTab),
    ),
  );
}

/// Name, icon and what the page is for.
const _tabs = <(String, IconData, String)>[
  (
    'Appearance',
    LucideIcons.palette,
    'Colours, background and size of the app.',
  ),
  ('Editor', LucideIcons.pencil, 'How notes look while you write them.'),
  (
    'AI assistant',
    MarkbitIcons.ai,
    'Connect a provider to use AI in your notes.',
  ),
  (
    'Code execution',
    LucideIcons.squareTerminal,
    'Where the code in your notes runs.',
  ),
  (
    'Data',
    LucideIcons.folder,
    'Where your notes are kept, backed up and cleaned up.',
  ),
  (
    'Keyboard shortcuts',
    LucideIcons.keyboard,
    'Click an action and press the new key combination.',
  ),
  (
    'Integrations',
    LucideIcons.plug,
    'Connect calendars, bring in notes, and choose where backups are saved.',
  ),
  (
    'Connectors',
    LucideIcons.workflow,
    'Let the AI assistant use tools from your connected services.',
  ),
  (
    'General',
    LucideIcons.slidersHorizontal,
    'Language, start page, note order and reminders.',
  ),
];

const integrationsSettingsTab = 6;
const connectorsSettingsTab = 7;
const generalSettingsTab = 8;

class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({super.key, this.initialTab = generalSettingsTab});
  final int initialTab;

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

const _navGroups = <(String, List<int>)>[
  ('Markbit', [generalSettingsTab, 0, 1, 5]),
  ('AI & Code', [2, 3, connectorsSettingsTab]),
  ('Connections', [integrationsSettingsTab]),
  ('Maintenance', [4]),
];

const _settingTitles = <List<String>>[
  [
    'Color scheme',
    'Theme',
    'System',
    'Light',
    'Dark',
    'Accent colour',
    'More themes',
    'Interface size',
  ],
  [
    'Font size',
    'Line numbers',
    'Markdown suggestions',
    'Default view for notes',
  ],
  [
    'Providers',
    'Custom (OpenAI-compatible)',
    'API base URL',
    'API key',
    'Model',
    'Fetch current models',
    'System prompt',
    'Connection',
    'Test connection',
  ],
  [
    'Run code using',
    'Timeout',
    'Remote API endpoint',
    'Remote API key / token (optional)',
    'Local toolchains',
    'Detect installed toolchains',
  ],
  [
    'Library location',
    'Full backup',
    'Create backup',
    'Restore backup',
    'Automatic backup',
    'Daily backup',
    'Choose backup folder',
    'Backups to keep',
    'Data recovery',
    'Markdown export / import',
    'Versions kept per note',
    'Delete notes in the trash automatically',
    'Trash',
    'Delete all data',
  ],
  ['Reset all shortcuts'],
  [
    'Google Calendar',
    'OAuth client ID',
    'OAuth client secret (optional)',
    'Visible calendars',
    'Push tasks with due dates',
    'Destination calendar',
    'Secret iCal address',
    'Apple iCloud Calendar',
    'Outlook Calendar',
    'Any calendar (iCal / ICS feed)',
    'Subscriptions',
    'Add feed',
    'Export',
    'Export tasks as .ics',
  ],
  ['MCP server URL', 'Add custom connector', 'Auto-run read-only tools'],
  [
    'Language',
    'Show at start',
    'Today',
    'Last open note',
    'Sort notes by',
    'Notifications',
    'Task reminders as system notifications',
  ],
];

class _SettingsViewState extends ConsumerState<SettingsView> {
  late int _tab = widget.initialTab;
  bool _showNavigation = false;
  final _dialogFocus = FocusNode();
  final _searchFocus = FocusNode();
  final _searchController = TextEditingController();
  final _pageScroll = ScrollController();

  @override
  void dispose() {
    _dialogFocus.dispose();
    _searchFocus.dispose();
    _searchController.dispose();
    _pageScroll.dispose();
    super.dispose();
  }

  void _selectPage(int index, {bool fromSearch = false}) {
    if (fromSearch || _showNavigation) _dialogFocus.requestFocus();
    if (index != _tab && _pageScroll.hasClients) _pageScroll.jumpTo(0);
    setState(() {
      _tab = index;
      _showNavigation = false;
    });
  }

  String _serviceQuery(Iterable<String> names) {
    final query = _searchController.text.trim();
    if (query.isEmpty) return '';
    final needle = foldSearch(query);
    return names.any(
          (name) =>
              foldSearch(name).contains(needle) ||
              foldSearch(context.tr(name)).contains(needle),
        )
        ? query
        : '';
  }

  bool _matches(int index, String query) {
    if (query.isEmpty) return true;
    final needle = foldSearch(query);
    return [
      _tabs[index].$1,
      ..._settingTitles[index],
      if (index == connectorsSettingsTab)
        for (final s in mcpCatalogue) ...[s.name, s.category],
      if (index == integrationsSettingsTab) ...integrationSearchNames,
      if (index == 5) ...[
        ...fixedShortcutTitles,
        for (final action in AppShortcut.values) action.label,
      ],
    ].any(
      (title) =>
          foldSearch(_tabText(index, title)).contains(needle) ||
          foldSearch(title).contains(needle),
    );
  }

  String _tabText(int index, String title) => index == connectorsSettingsTab
      ? mcpText(context, title)
      : context.tr(title);

  KeyEventResult _handleSearchShortcut(KeyEvent event, bool searchVisible) {
    final keyboard = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.slash ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed ||
        _searchFocus.hasFocus ||
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null) {
      return KeyEventResult.ignored;
    }

    if (searchVisible) {
      _searchFocus.requestFocus();
    } else {
      setState(() => _showNavigation = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
    return KeyEventResult.handled;
  }

  Widget _navigation() {
    final p = context.palette;
    final query = _searchController.text.trim();
    final groups = [
      for (final (label, indexes) in _navGroups)
        (label, indexes.where((index) => _matches(index, query)).toList()),
    ];
    final matches = groups.expand((group) => group.$2);
    return ListView(
      padding: const EdgeInsets.all(Sp.md),
      children: [
        SizedBox(
          height: Density.control,
          child: TextField(
            contextMenuBuilder: fieldMenu,
            key: const ValueKey('settings-search'),
            controller: _searchController,
            focusNode: _searchFocus,
            style: TextStyle(color: p.text, fontSize: Fs.small),
            onChanged: (_) => setState(() {}),
            onEditingComplete: () {},
            onSubmitted: (_) {
              if (matches.firstOrNull case final index?) {
                _selectPage(index, fromSearch: true);
              }
            },
            decoration: InputDecoration(
              hintText: context.tr('Search'),
              hintStyle: TextStyle(color: p.textMuted, fontSize: Fs.small),
              isDense: true,
              filled: true,
              fillColor: p.fill,
              contentPadding: EdgeInsets.zero,
              prefixIcon: Icon(
                LucideIcons.search,
                size: Density.iconSm,
                color: p.textMuted,
              ),
              prefixIconConstraints: const BoxConstraints.tightFor(width: 32),
              suffixIcon: query.isNotEmpty
                  ? AppIconButton(
                      icon: LucideIcons.x,
                      tooltip: context.tr('Clear search'),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {});
                        _searchFocus.requestFocus();
                      },
                    )
                  : const Padding(
                      padding: EdgeInsets.only(right: Sp.sm, left: Sp.xs),
                      child: Center(widthFactor: 1, child: KeyCap('/')),
                    ),
              suffixIconConstraints: const BoxConstraints(),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Rad.md),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Rad.md),
                borderSide: BorderSide(color: p.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Rad.md),
                borderSide: BorderSide(color: p.focusRing),
              ),
            ),
          ),
        ),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Sp.sm),
            child: Text(
              context.tr('No results'),
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          ),
        for (final (label, indexes) in groups)
          if (indexes.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.sm, Sp.lg, Sp.sm, Sp.xs),
              child: Text(
                context.tr(label),
                style: TextStyle(
                  color: p.textFaint,
                  fontSize: Fs.caption,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            for (final index in indexes)
              _SettingsNavItem(
                label: _tabText(index, _tabs[index].$1),
                icon: _tabs[index].$2,
                selected: _tab == index,
                onTap: () => _selectPage(index),
              ),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final content = switch (_tab) {
      0 => const _AppearanceTab(),
      1 => const _EditorTab(),
      2 => const AiSettingsTab(),
      3 => const _ExecutionTab(),
      4 => const _DataTab(),
      integrationsSettingsTab => IntegrationsTab(
        search: _serviceQuery(integrationSearchNames),
        openConnectors: () => _selectPage(connectorsSettingsTab),
      ),
      connectorsSettingsTab => McpTab(
        search: _serviceQuery(mcpCatalogue.map((s) => s.name)),
      ),
      generalSettingsTab => const _GeneralTab(),
      _ => const ShortcutsTab(),
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 620;
        final showNavigation = !wide && _showNavigation;
        final settings = context.tr('Settings');

        return Focus(
          focusNode: _dialogFocus,
          autofocus: true,
          skipTraversal: true,
          onKeyEvent: (_, event) =>
              _handleSearchShortcut(event, wide || showNavigation),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Container(
                  width: constraints.maxWidth >= 900 ? 224 : 200,
                  decoration: BoxDecoration(
                    color: p.sidebarBg,
                    border: Border(right: BorderSide(color: p.border)),
                  ),
                  child: _navigation(),
                ),
              Expanded(
                child: ColoredBox(
                  color: p.surface,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 60,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Sp.lg,
                          ),
                          child: Row(
                            children: [
                              if (!wide && !showNavigation)
                                AppIconButton(
                                  icon: LucideIcons.chevronLeft,
                                  tooltip: MaterialLocalizations.of(
                                    context,
                                  ).backButtonTooltip,
                                  onPressed: () =>
                                      setState(() => _showNavigation = true),
                                ),
                              if (wide) const SizedBox(width: Sp.sm),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    text: settings,
                                    children: [
                                      // Beside the list the page's own title
                                      // is enough.
                                      if (!wide && !showNavigation) ...[
                                        TextSpan(
                                          text: '  /  ',
                                          style: TextStyle(color: p.textFaint),
                                        ),
                                        TextSpan(
                                          text: _tabText(_tab, _tabs[_tab].$1),
                                          style: TextStyle(
                                            color: p.text,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.textMuted,
                                    fontSize: Fs.small,
                                  ),
                                ),
                              ),
                              const DialogExpandButton(),
                              DialogCloseButton(
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Divider(height: 1, thickness: 1, color: p.border),
                      Expanded(
                        child: showNavigation
                            ? ColoredBox(
                                color: p.sidebarBg,
                                child: _navigation(),
                              )
                            : ScrollConfiguration(
                                behavior: ScrollConfiguration.of(
                                  context,
                                ).copyWith(scrollbars: false),
                                child: Scrollbar(
                                  controller: _pageScroll,
                                  thickness: 4,
                                  radius: const Radius.circular(Rad.sm),
                                  child: SingleChildScrollView(
                                    key: ValueKey(_tab),
                                    controller: _pageScroll,
                                    padding: const EdgeInsets.all(Sp.xl),
                                    child: Center(
                                      // One width and one kind of title, so
                                      // the pages do not jump.
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 760,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          spacing: Sp.xl,
                                          children: [
                                            SettingsPageHeader(
                                              _tabText(_tab, _tabs[_tab].$1),
                                              _tabText(_tab, _tabs[_tab].$3),
                                            ),
                                            content,
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SettingsNavItem extends StatelessWidget {
  const _SettingsNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      selected: selected,
      child: AppPressable(
        onTap: onTap,
        pressScale: 1,
        builder: (context, state) => AnimatedContainer(
          duration: Motion.fast,
          height: Density.control,
          margin: const EdgeInsets.symmetric(vertical: Sp.xs / 2),
          padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
          decoration: BoxDecoration(
            color: selected
                ? p.elevated
                : state.hover
                ? p.hover
                : Colors.transparent,
            border: Border.all(
              color: state.focused ? p.focusRing : Colors.transparent,
            ),
            borderRadius: BorderRadius.circular(Rad.sm),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                color: selected ? p.iconPrimary : p.iconSecondary,
                size: Density.icon,
              ),
              const SizedBox(width: Sp.sm),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.text,
                    fontSize: Fs.small,
                    fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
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

// --------------------------------------------------------------- appearance

class _AppearanceTab extends ConsumerWidget {
  const _AppearanceTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final p = context.palette;
    final notifier = ref.read(settingsProvider.notifier);
    final mode = Palettes.modeOf(settings.themeId);
    final accent = AccentColor.byName(settings.accent);

    Widget themeCard({
      required String label,
      required bool selected,
      required VoidCallback onTap,
      required Widget preview,
      double height = 84,
    }) => Semantics(
      label: context.tr('{name} theme', {'name': label}),
      child: AppPressable(
        onTap: onTap,
        selected: selected,
        builder: (context, state) => AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.curve,
          padding: const EdgeInsets.all(Sp.xs + 2),
          decoration: BoxDecoration(
            color: state.hover ? p.menuHover : p.fill,
            borderRadius: BorderRadius.circular(Rad.lg),
            border: Border.all(
              color: selected
                  ? p.accent
                  : state.focused
                  ? p.focusRing
                  : p.border,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(Rad.sm),
                child: SizedBox(
                  width: double.infinity,
                  height: height,
                  child: FittedBox(
                    fit: BoxFit.fill,
                    child: SizedBox(width: 144, height: 76, child: preview),
                  ),
                ),
              ),
              const SizedBox(height: Sp.xs),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? p.text : p.textMuted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  fontSize: Fs.small,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Widget preview(AppPalette palette) => ThemePreview(accent.apply(palette));

    final schemeCards = [
      for (final id in const ['system', 'light', 'dark'])
        themeCard(
          label: context.tr(switch (id) {
            'light' => 'Light',
            'dark' => 'Dark',
            _ => 'System',
          }),
          selected: mode == id,
          onTap: () => revealTheme(
            () => notifier.update((s) => s.copyWith(themeId: id)),
          ),
          preview: switch (id) {
            'light' => preview(Palettes.light),
            'dark' => preview(Palettes.dark),
            _ => Stack(
              fit: StackFit.expand,
              children: [
                preview(Palettes.light),
                ClipPath(
                  clipper: DiagonalClipper(),
                  child: preview(Palettes.dark),
                ),
              ],
            ),
          },
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sp.xxl,
      children: [
        SettingsGroup(
          context.tr('Color scheme'),
          children: [
            SettingsSection(
              context.tr('Theme'),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (index, card) in schemeCards.indexed) ...[
                    if (index > 0) const SizedBox(width: Sp.sm),
                    Expanded(child: card),
                  ],
                ],
              ),
              help: context.tr(
                'Choose Light or Dark, or match your system setting.',
              ),
            ),
          ],
        ),
        SettingsGroup(
          context.tr('Themes'),
          children: [
            SettingsSection(
              context.tr('Accent colour'),
              Opacity(
                opacity: mode == null ? .4 : 1,
                child: Wrap(
                  spacing: Sp.sm,
                  runSpacing: Sp.sm,
                  children: [
                    for (final a in AccentColor.values)
                      _AccentDot(
                        color: a.forBrightness(p.brightness),
                        label: context.tr(a.label),
                        selected: a == accent,
                        onTap: mode == null
                            ? null
                            : () => revealTheme(
                                () => notifier.update(
                                  (s) => s.copyWith(accent: a.name),
                                ),
                              ),
                      ),
                  ],
                ),
              ),
              help: mode == null
                  ? context.tr('This theme has its own accent colour.')
                  : context.tr(
                      'Used for selections, highlights, and controls.',
                    ),
            ),
            SettingsSection(
              context.tr('More themes'),
              Wrap(
                spacing: Sp.sm,
                runSpacing: Sp.sm,
                children: [
                  for (final pal in Palettes.more)
                    SizedBox(
                      width: 128,
                      child: themeCard(
                        height: 54,
                        label: pal.name,
                        selected: settings.themeId == pal.id,
                        onTap: () => revealTheme(
                          () => notifier.update(
                            (s) => s.copyWith(themeId: pal.id),
                          ),
                        ),
                        preview: ThemePreview(pal),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const _BackdropGroup(),
        SettingsGroup(
          context.tr('Interface'),
          children: [
            SettingsRow(
              context.tr('Interface size'),
              description: context.tr(
                'Scales the whole interface, including icons and spacing. Shortcuts: Ctrl+= and Ctrl+-. Your system text size is applied as well.',
              ),
              trailing: _SliderValue(
                label: '${(settings.uiScale * 100).round()}%',
                slider: Slider(
                  min: .8,
                  max: 1.5,
                  divisions: 14,
                  value: settings.uiScale.clamp(.8, 1.5),
                  onChanged: (v) =>
                      notifier.update((s) => s.copyWith(uiScale: v)),
                ),
              ),
              below: TextButton(
                onPressed: settings.uiScale == 1
                    ? null
                    : () => notifier.update((s) => s.copyWith(uiScale: 1)),
                child: Text(context.tr('Reset')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Background animation: a live preview card per scene, then strength,
/// speed, where it plays and its colour.
class _BackdropGroup extends ConsumerWidget {
  const _BackdropGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final current = AsciiSceneKind.byName(settings.backdrop);
    void pick(AsciiSceneKind? kind) =>
        notifier.update((s) => s.copyWith(backdrop: kind?.name ?? 'none'));
    return SettingsGroup(
      context.tr('Background animation'),
      children: [
        SettingsSection(
          context.tr('Animation'),
          Wrap(
            spacing: Sp.sm,
            runSpacing: Sp.sm,
            children: [
              _BackdropCard(
                kind: null,
                selected: current == null,
                accent: settings.backdropAccent,
                onTap: () => pick(null),
              ),
              for (final kind in AsciiSceneKind.values)
                _BackdropCard(
                  kind: kind,
                  selected: current == kind,
                  accent: settings.backdropAccent,
                  onTap: () => pick(kind),
                ),
            ],
          ),
          help: context.tr(
            'Plays quietly behind the note area. It pauses while Markbit is in the background.',
          ),
        ),
        if (current != null) ...[
          SettingsRow(
            context.tr('Visibility'),
            trailing: _SliderValue(
              label: '${(settings.backdropIntensity * 100).round()}%',
              slider: Slider(
                min: .1,
                max: 1,
                divisions: 18,
                value: settings.backdropIntensity.clamp(.1, 1),
                onChanged: (v) =>
                    notifier.update((s) => s.copyWith(backdropIntensity: v)),
              ),
            ),
          ),
          SettingsRow(
            context.tr('Speed'),
            trailing: _SliderValue(
              label: '${settings.backdropSpeed.toStringAsFixed(2)}×',
              slider: Slider(
                min: .25,
                max: 2,
                divisions: 7,
                value: settings.backdropSpeed.clamp(.25, 2),
                onChanged: (v) =>
                    notifier.update((s) => s.copyWith(backdropSpeed: v)),
              ),
            ),
          ),
          _SwitchRow(
            title: context.tr('Also behind notes'),
            subtitle: context.tr(
              'Shows a fainter version behind notes and note views such as All notes. Off: only on the empty screen.',
            ),
            value: settings.backdropBehindNotes,
            onChanged: (v) =>
                notifier.update((s) => s.copyWith(backdropBehindNotes: v)),
          ),
          _SwitchRow(
            title: context.tr('Use accent colour'),
            value: settings.backdropAccent,
            onChanged: (v) =>
                notifier.update((s) => s.copyWith(backdropAccent: v)),
          ),
        ],
      ],
    );
  }
}

/// One choice in the animation picker; it plays while hovered or chosen.
class _BackdropCard extends StatelessWidget {
  const _BackdropCard({
    required this.kind,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final AsciiSceneKind? kind;
  final bool selected;
  final bool accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final label = context.tr(kind?.label ?? 'None');
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: AppPressable(
        key: ValueKey('backdrop-${kind?.name ?? 'none'}'),
        onTap: onTap,
        selected: selected,
        pressScale: 1,
        builder: (context, st) => AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.curve,
          width: 124,
          padding: const EdgeInsets.all(Sp.xs + 2),
          decoration: BoxDecoration(
            color: st.hover ? p.menuHover : p.fill,
            borderRadius: BorderRadius.circular(Rad.lg),
            border: Border.all(
              color: selected
                  ? p.accent
                  : st.focused
                  ? p.focusRing
                  : p.border,
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(Rad.sm),
                child: Container(
                  height: 64,
                  color: p.editorBg,
                  child: kind == null
                      ? Icon(
                          LucideIcons.ban,
                          size: Density.icon,
                          color: p.textFaint,
                        )
                      : AsciiBackdrop(
                          kind: kind!,
                          color: accent ? p.accent : p.textMuted,
                          fontSize: 7,
                          animate: st.hover || selected,
                        ),
                ),
              ),
              const SizedBox(height: Sp.xs),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? p.text : p.textMuted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  fontSize: Fs.small,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round colour swatch for the accent picker.
class _AccentDot extends StatelessWidget {
  const _AccentDot({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// Reference look: a 16px swatch over its name in a 56×56 tile; the chosen
  /// tile gets a soft accent ring, hover a quiet fill.
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: AppPressable(
        onTap: onTap,
        selected: selected,
        pressScale: 1,
        builder: (context, st) => AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.curve,
          width: 82,
          height: Density.rowLg,
          decoration: BoxDecoration(
            color: st.hover ? p.menuHover : p.fill,
            borderRadius: BorderRadius.circular(Rad.btn),
            border: Border.all(
              color: selected ? color : (st.focused ? p.focusRing : p.border),
              width: 1.5,
            ),
            boxShadow: selected ? p.shadowXs : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: const SizedBox.square(dimension: Density.iconSm),
              ),
              const SizedBox(width: Sp.xs),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: TextStyle(
                    fontFamily: AppTheme.uiFont,
                    fontSize: Fs.caption,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? p.text : p.textMuted,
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

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.inline = false,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool inline;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    child: MouseRegion(
      cursor: onChanged == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: SettingsSection(
        title,
        AppSwitch(value: value, onChanged: onChanged, semanticLabel: title),
        help: subtitle,
        trailing: true,
        inline: inline,
      ),
    ),
  );
}

/// Compact filled dropdown shared by settings pages, so every selector has
/// the same size, fill and border as the text fields around it.
class _SettingsDropdown<T> extends StatelessWidget {
  const _SettingsDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.width = 156,
  });
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: AppSelect<T>(
        value: value,
        items: [for (final e in items.entries) AppSelectItem(e.key, e.value)],
        onChanged: onChanged,
      ),
    );
  }
}

class _SliderValue extends StatelessWidget {
  const _SliderValue({required this.label, required this.slider});

  final String label;
  final Slider slider;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 200,
    child: Row(
      children: [
        Expanded(
          child: MouseRegion(cursor: SystemMouseCursors.click, child: slider),
        ),
        KeyCap(label),
      ],
    ),
  );
}

// ------------------------------------------------------------------- editor

class _EditorTab extends ConsumerWidget {
  const _EditorTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sp.xxl,
      children: [
        SettingsGroup(
          context.tr('Writing'),
          children: [
            SettingsRow(
              context.tr('Font size'),
              trailing: _SliderValue(
                label: '${s.editorFontSize.round()} px',
                slider: Slider(
                  min: 11,
                  max: 22,
                  divisions: 11,
                  value: s.editorFontSize.clamp(11, 22),
                  onChanged: (v) =>
                      n.update((x) => x.copyWith(editorFontSize: v)),
                ),
              ),
            ),
            _SwitchRow(
              title: context.tr('Line numbers'),
              value: s.lineNumbers,
              onChanged: (v) => n.update((x) => x.copyWith(lineNumbers: v)),
            ),
            SettingsSection(
              context.tr('Default view for notes'),
              SegmentedControl<ViewMode>(
                segments: [
                  Segment(value: ViewMode.live, label: context.tr('Live')),
                  Segment(value: ViewMode.edit, label: context.tr('Source')),
                  Segment(value: ViewMode.split, label: context.tr('Split')),
                  Segment(
                    value: ViewMode.preview,
                    label: context.tr('Preview'),
                  ),
                ],
                selected: s.defaultViewMode,
                onChanged: (v) {
                  n.update((x) => x.copyWith(defaultViewMode: v));
                  ref.read(viewModeProvider.notifier).set(v);
                },
              ),
            ),
          ],
        ),
        SettingsGroup(
          context.tr('Formatting'),
          children: [
            _SwitchRow(
              title: context.tr('Markdown suggestions'),
              subtitle: context.tr(
                'Tab accepts, Esc dismisses. Ctrl+Space shows alternatives. Works offline.',
              ),
              value: s.markdownSuggestions,
              onChanged: (v) =>
                  n.update((x) => x.copyWith(markdownSuggestions: v)),
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ general

class _GeneralTab extends ConsumerWidget {
  const _GeneralTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sp.xxl,
      children: [
        SettingsGroup(
          context.tr('App'),
          children: [
            SettingsSection(
              context.tr('Language'),
              _SettingsDropdown<String>(
                value: s.language,
                width: 200,
                items: {
                  'system': context.tr('System'),
                  ...AppStrings.languageNames,
                },
                onChanged: (v) => n.update((x) => x.copyWith(language: v)),
              ),
              trailing: true,
            ),
            SettingsSection(
              context.tr('Show at start'),
              _SettingsDropdown<StartView>(
                key: const ValueKey('settings-start-view'),
                value: s.startView,
                width: 200,
                items: {
                  for (final view in StartView.values)
                    view: context.tr(view.label),
                },
                onChanged: (v) => n.update((x) => x.copyWith(startView: v)),
              ),
              help: context.tr('What you see when you open Markbit.'),
              trailing: true,
            ),
          ],
        ),
        SettingsGroup(
          context.tr('Notes'),
          children: [
            SettingsSection(
              context.tr('Sort notes by'),
              Wrap(
                spacing: Sp.md,
                runSpacing: Sp.sm,
                children: [
                  _SettingsDropdown<SortField>(
                    value: s.sortField,
                    items: {
                      SortField.updated: context.tr('Last updated'),
                      SortField.created: context.tr('Date created'),
                      SortField.title: context.tr('Title'),
                    },
                    onChanged: (v) => n.update((x) => x.copyWith(sortField: v)),
                  ),
                  SegmentedControl<bool>(
                    segments: [
                      Segment(
                        value: true,
                        icon: LucideIcons.arrowUp,
                        label: context.tr('Ascending'),
                      ),
                      Segment(
                        value: false,
                        icon: LucideIcons.arrowDown,
                        label: context.tr('Descending'),
                      ),
                    ],
                    selected: s.sortAscending,
                    onChanged: (v) =>
                        n.update((x) => x.copyWith(sortAscending: v)),
                  ),
                ],
              ),
            ),
          ],
        ),
        SettingsGroup(
          context.tr('Notifications'),
          children: [
            _SwitchRow(
              title: context.tr('Task reminders as system notifications'),
              subtitle: context.tr(
                'Reminders arrive even when Markbit is minimised or closed. When off, they appear inside the app while it is open.',
              ),
              value: s.systemNotifications,
              onChanged: (v) =>
                  n.update((x) => x.copyWith(systemNotifications: v)),
            ),
          ],
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------------- ai

// ---------------------------------------------------------------- execution

class _ExecutionTab extends ConsumerStatefulWidget {
  const _ExecutionTab();

  @override
  ConsumerState<_ExecutionTab> createState() => _ExecutionTabState();
}

class _ExecutionTabState extends ConsumerState<_ExecutionTab> {
  late final TextEditingController _endpoint;
  late final TextEditingController _key;
  Map<String, String?>? _detected;
  bool _detecting = false;

  @override
  void initState() {
    super.initState();
    _endpoint = TextEditingController(
      text: ref.read(settingsProvider).remoteEndpoint,
    );
    _key = TextEditingController(
      text: ref.read(settingsStoreProvider).remoteExecKey,
    );
  }

  @override
  void dispose() {
    _endpoint.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _detect() async {
    setState(() => _detecting = true);
    final local = ref.read(localExecutorProvider)..clearCache();
    final results = <String, String?>{};
    await Future.wait(
      Languages.runnable.where((l) => l.toolchains.isNotEmpty).map((l) async {
        results[l.id] = (await local.detect(l))?.label;
      }),
    );
    if (mounted) {
      setState(() {
        _detected = results;
        _detecting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final canLocal = PlatformInfo.canRunLocalProcesses;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sp.xxl,
      children: [
        SettingsGroup(
          context.tr('Runtime'),
          children: [
            SettingsSection(
              context.tr('Run code using'),
              SegmentedControl<ExecutionMode>(
                segments: [
                  for (final m in ExecutionMode.values)
                    Segment(value: m, label: context.tr(m.label)),
                ],
                selected: s.executionMode,
                onChanged: (v) => n.update((x) => x.copyWith(executionMode: v)),
              ),
              help: canLocal
                  ? context.tr(
                      'Automatic uses local tools when available and falls back to the remote API.',
                    )
                  : context.tr(
                      'This platform cannot start local compilers, so the remote API is used.',
                    ),
            ),
            SettingsRow(
              context.tr('Timeout'),
              trailing: _SliderValue(
                label: '${s.runTimeoutSeconds} s',
                slider: Slider(
                  min: 5,
                  max: 120,
                  divisions: 23,
                  value: s.runTimeoutSeconds.toDouble().clamp(5, 120),
                  onChanged: (v) =>
                      n.update((x) => x.copyWith(runTimeoutSeconds: v.round())),
                ),
              ),
            ),
            if (canLocal)
              SettingsSection(
                context.tr('Local toolchains'),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _detecting ? null : _detect,
                      icon: _detecting
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: AppSpinner(inheritColor: true),
                            )
                          : const Icon(LucideIcons.search, size: 18),
                      label: Text(
                        _detected == null
                            ? context.tr('Detect installed toolchains')
                            : context.tr('Detect again'),
                      ),
                    ),
                    if (_detected != null)
                      Padding(
                        padding: const EdgeInsets.only(top: Sp.md),
                        child: Wrap(
                          spacing: Sp.sm,
                          runSpacing: Sp.sm,
                          children: [
                            for (final l in Languages.runnable.where(
                              (l) => l.toolchains.isNotEmpty,
                            ))
                              Chip(
                                avatar: Icon(
                                  _detected![l.id] != null
                                      ? LucideIcons.circleCheck
                                      : LucideIcons.circleMinus,
                                  size: 16,
                                  color: _detected![l.id] != null
                                      ? p.success
                                      : p.textFaint,
                                ),
                                label: Text(
                                  _detected![l.id] == null
                                      ? context.tr('{name}: not found', {
                                          'name': l.name,
                                        })
                                      : '${l.name}: ${_detected![l.id]}',
                                ),
                                backgroundColor: p.codeBg,
                                side: BorderSide(color: p.border),
                                labelStyle: const TextStyle(
                                  fontSize: Fs.caption,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
        SettingsGroup(
          context.tr('Remote API'),
          children: [
            SettingsSection(
              context.tr('Remote API endpoint'),
              TextField(
                contextMenuBuilder: fieldMenu,
                controller: _endpoint,
                keyboardType: TextInputType.url,
                onChanged: (v) =>
                    n.update((x) => x.copyWith(remoteEndpoint: v.trim())),
              ),
              help: context.tr(
                'Piston API base, e.g. https://emkc.org/api/v2/piston or your own self-hosted instance. The public instance may require authorization — self-hosting is recommended.',
              ),
            ),
            SettingsSection(
              context.tr('Remote API key / token (optional)'),
              TextField(
                contextMenuBuilder: fieldMenu,
                controller: _key,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (v) {
                  final store = ref.read(settingsStoreProvider);
                  ref
                      .read(persistenceProvider)
                      .write(
                        'remote-key',
                        () => store.setRemoteExecKey(v.trim()),
                      );
                },
              ),
              help: context.tr('Sent as the Authorization header.'),
            ),
          ],
        ),
      ],
    );
  }
}

// --------------------------------------------------------------------- data

class _DataTab extends ConsumerStatefulWidget {
  const _DataTab();

  @override
  ConsumerState<_DataTab> createState() => _DataTabState();
}

class _DataTabState extends ConsumerState<_DataTab> {
  bool _busy = false;

  Future<void> _backup() async {
    setState(() => _busy = true);
    try {
      await ref.read(persistenceProvider).flush();
      final raw = await BackupService.encode(
        ref.read(libraryProvider),
        ref.read(settingsProvider),
        ref.read(chatStoreProvider),
        ref.read(sharedPrefsProvider),
        history: ref.read(libraryRepositoryProvider) is FileLibraryRepository
            ? (ref.read(libraryRepositoryProvider) as FileLibraryRepository)
                  .history
            : null,
      );
      final bytes = Uint8List.fromList(utf8.encode(raw));
      final path = await saveBytesAs(
        dialogTitle: trs('Full backup'),
        fileName:
            'Markbit-${DateTime.now().toIso8601String().substring(0, 10)}.markbit',
        bytes: bytes,
        extension: 'markbit',
      );
      if (path != null && mounted) {
        showToast(context, context.tr('Backup completed.'));
      }
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          context.tr('Export failed: {error}', {
            'error': friendlyError(context, e),
          }),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['markbit'],
    );
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      if (await file.byteLength() > 512 * 1024 * 1024) {
        throw const FormatException('Backup exceeds 512 MB');
      }
      final bytes = await file.readAsBytes();
      final current = ref.read(libraryProvider);
      final restored = BackupService.decode(
        utf8.decode(bytes),
        current.inbox.id,
      );
      if (!mounted) return;
      final confirmed = await confirmAction(
        context,
        title: context.tr('Restore backup?'),
        message: context.tr(
          'Notes and chats will be added. Existing notes and API keys are kept. Settings will be restored.',
        ),
        confirmLabel: context.tr('Restore'),
      );
      if (!confirmed || !mounted) return;
      await ref.read(persistenceProvider).flush();
      final repository = ref.read(libraryRepositoryProvider);
      final snapshot = restored.library;
      final notes = <Note>[];
      for (final note in snapshot.notes) {
        notes.add(
          repository is FileLibraryRepository
              ? note.copyWith(
                  coverImage: await repository.storeCover(note.coverImage),
                )
              : note,
        );
      }
      if (!mounted) return;
      ref
          .read(libraryProvider.notifier)
          .importSnapshot(
            LibrarySnapshot(
              notes: notes,
              notebooks: snapshot.notebooks,
              tags: snapshot.tags,
              templates: snapshot.templates,
              isFresh: false,
            ),
          );
      final store = ref.read(chatStoreProvider);
      if (repository is FileLibraryRepository) {
        for (final entry in restored.history.entries) {
          await repository.history.restore(entry.key, entry.value);
        }
      }
      final persistence = ref.read(persistenceProvider);
      for (final entry in restored.chats.entries) {
        await persistence.write(
          'chat:${entry.key}',
          () => store.write(entry.key, entry.value),
        );
      }
      // Where code and notes are sent stays as it is, with the AI's
      // instructions: the saved keys are kept, so a backup from someone
      // else must not point them at their own server.
      ref
          .read(settingsProvider.notifier)
          .update(
            (current) => restored.settings.copyWith(
              remoteEndpoint: current.remoteEndpoint,
              executionMode: current.executionMode,
              aiBaseUrl: current.aiBaseUrl,
              aiModel: current.aiModel,
              aiSystemPrompt: current.aiSystemPrompt,
            ),
          );
      final prefs = ref.read(sharedPrefsProvider);
      for (final entry in restored.preferences.entries) {
        await persistence.write('preference:${entry.key}', () async {
          final value = entry.value;
          final success = switch (value) {
            bool v => await prefs.setBool(entry.key, v),
            int v => await prefs.setInt(entry.key, v),
            double v => await prefs.setDouble(entry.key, v),
            String v => await prefs.setString(entry.key, v),
            _ => false,
          };
          if (!success) {
            throw const FormatException('Invalid backup preference');
          }
        });
      }
      ref.invalidate(aiPanelWidthProvider);
      await persistence.flush();
      ref.invalidate(collectionsProvider);
      if (mounted) showToast(context, context.tr('Backup restored.'));
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          context.tr('Import failed: {error}', {
            'error': friendlyError(context, e),
          }),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recover() async {
    setState(() => _busy = true);
    try {
      await ref.read(libraryProvider.notifier).reloadFromDisk();
      final chats = ref.read(chatStoreProvider);
      if (chats is FileChatStore) {
        await chats.migrate(ref.read(sharedPrefsProvider));
        final repository = ref.read(libraryRepositoryProvider);
        if (repository is FileLibraryRepository) {
          for (final warning in chats.migrationWarnings) {
            repository.reportRecoveryIssue(warning);
          }
        }
        final open = ref.read(openNoteIdProvider);
        if (open != null) ref.invalidate(aiProvider(open));
      }
    } catch (e) {
      if (mounted) showToast(context, friendlyError(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export({bool html = false}) async {
    final dir = await pickFolder(
      dialogTitle: context.tr('Export notes to folder'),
    );
    if (dir == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(persistenceProvider).flush();
      final count = await ExportService.exportAll(
        ref.read(libraryProvider),
        dir,
        html: html,
      );
      if (mounted) {
        showToast(context, context.tr('Exported {n} notes', {'n': count}));
      }
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          context.tr('Export failed: {error}', {
            'error': friendlyError(context, e),
          }),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _import() async {
    await showImportSourcePicker(context);
  }

  Future<void> _deleteAll() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (_) => _DeleteAllDialog(onBackup: _backup),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    final restart = ref.read(appRestartProvider);
    List<String> failed;
    try {
      failed = await deleteAllData(ref);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showToast(
          context,
          context.tr('Could not delete all data: {error}', {
            'error': friendlyError(context, e),
          }),
        );
      }
      return;
    }
    if (failed.isNotEmpty && mounted) {
      await showAppDialog<void>(
        context: context,
        builder: (context) => AppDialog(
          icon: LucideIcons.triangleAlert,
          iconColor: context.palette.warning,
          title: context.tr('Some files could not be deleted'),
          subtitle: context.tr(
            'Close other programs using them and delete them by hand. Markbit will restart now.',
          ),
          width: 520,
          content: SelectableText(
            contextMenuBuilder: fieldMenu,
            failed.join('\n'),
          ),
          actions: const [DialogCancelButton(label: 'OK')],
        ),
      );
    }
    // The in-memory library must never be saved again: start over.
    await restart();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final repo = ref.watch(libraryRepositoryProvider);
    final lib = ref.watch(libraryProvider);
    final trashed = lib.notes.values.where((n) => n.trashed).length;

    Widget storage(List<String> warnings) => SettingsGroup(
      context.tr('Storage'),
      children: [
        SettingsSection(
          context.tr('Library location'),
          Container(
            padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.xs, Sp.xs),
            decoration: BoxDecoration(
              color: p.codeBg,
              borderRadius: BorderRadius.circular(Rad.md),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    contextMenuBuilder: fieldMenu,
                    repo.location,
                    maxLines: 1,
                    style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                  ),
                ),
                AppIconButton(
                  icon: LucideIcons.copy,
                  tooltip: context.tr('Copy path'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: repo.location));
                    if (context.mounted) {
                      showToast(context, context.tr('Copied to clipboard'));
                    }
                  },
                ),
                if (PlatformInfo.canRunLocalProcesses)
                  AppIconButton(
                    icon: LucideIcons.folderOpen,
                    tooltip: context.tr('Open folder'),
                    onPressed: () => launchUrl(Uri.file(repo.location)),
                  ),
              ],
            ),
          ),
          help: context.tr(
            'Notes are stored as plain JSON files on this device.',
          ),
        ),
        SettingsSection(
          context.tr('Versions kept per note'),
          SizedBox(
            width: 156,
            child: _SettingsDropdown<int>(
              value: ref.watch(settingsProvider.select((s) => s.historyLimit)),
              items: {
                for (final n in const [25, 50, 100, 250, 500])
                  n: context.tr('{n} versions', {'n': n}),
              },
              onChanged: (n) => ref
                  .read(settingsProvider.notifier)
                  .update((s) => s.copyWith(historyLimit: n)),
            ),
          ),
          trailing: true,
          help: context.tr(
            'A version is saved at most once a minute while you edit. Older versions beyond the limit are removed.',
          ),
        ),
        if (warnings.isNotEmpty)
          SettingsSection(
            context.tr('Data recovery'),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final warning in warnings)
                  SelectableText(
                    contextMenuBuilder: fieldMenu,
                    warning,
                    style: TextStyle(color: p.dangerText),
                  ),
                OutlinedButton(
                  onPressed: _busy ? null : _recover,
                  child: Text(context.tr('Retry recovery')),
                ),
              ],
            ),
            help: context.tr(
              'Original damaged files are preserved. Valid backup files are recovered automatically.',
            ),
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sp.xxl,
      children: [
        if (repo is FileLibraryRepository)
          ValueListenableBuilder<List<String>>(
            valueListenable: repo.loadWarnings,
            builder: (context, warnings, _) => storage(warnings),
          )
        else
          storage(const []),
        SettingsGroup(
          context.tr('Backup'),
          children: [
            SettingsSection(
              context.tr('Full backup'),
              Wrap(
                spacing: Sp.md,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _backup,
                    icon: const Icon(LucideIcons.archive),
                    label: Text(context.tr('Create backup')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _restore,
                    icon: const Icon(LucideIcons.rotateCcw),
                    label: Text(context.tr('Restore backup')),
                  ),
                ],
              ),
              help: context.tr(
                'Includes notes, covers, notebooks, tags, templates, chats and settings. API keys are excluded.',
              ),
            ),
            ListenableBuilder(
              listenable: ref.watch(autoBackupProvider),
              builder: (context, _) {
                final backup = ref.read(autoBackupProvider);
                return SettingsSection(
                  context.tr('Automatic backup'),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SwitchRow(
                        title: context.tr('Daily backup'),
                        inline: true,
                        value: backup.enabled,
                        onChanged: backup.busy
                            ? null
                            : (value) async {
                                try {
                                  if (value && backup.folder == null) {
                                    final folder = await pickFolder(
                                      dialogTitle: context.tr('Backup folder'),
                                    );
                                    if (folder == null) return;
                                    await backup.configure(folder: folder);
                                  }
                                  await backup.configure(enabled: value);
                                } catch (e) {
                                  if (context.mounted) {
                                    showToast(
                                      context,
                                      friendlyError(context, e),
                                    );
                                  }
                                }
                              },
                      ),
                      const SizedBox(height: Sp.md),
                      Wrap(
                        spacing: Sp.sm,
                        runSpacing: Sp.sm,
                        children: [
                          OutlinedButton.icon(
                            onPressed: backup.busy
                                ? null
                                : () async {
                                    final folder = await pickFolder(
                                      dialogTitle: context.tr('Backup folder'),
                                    );
                                    if (folder != null) {
                                      try {
                                        await backup.configure(folder: folder);
                                      } catch (e) {
                                        if (context.mounted) {
                                          showToast(
                                            context,
                                            friendlyError(context, e),
                                          );
                                        }
                                      }
                                    }
                                  },
                            icon: const Icon(LucideIcons.folder),
                            label: Text(context.tr('Choose backup folder')),
                          ),
                          if (backup.enabled)
                            OutlinedButton(
                              onPressed: backup.busy
                                  ? null
                                  : () => backup.check(force: true),
                              child: Text(context.tr('Back up now')),
                            ),
                        ],
                      ),
                      if (backup.folder != null)
                        Padding(
                          padding: const EdgeInsets.only(top: Sp.sm),
                          child: SelectableText(
                            contextMenuBuilder: fieldMenu,
                            backup.folder!,
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: Fs.small,
                            ),
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(child: Text(context.tr('Backups to keep'))),
                          IconButton(
                            onPressed: backup.keep > 1 && !backup.busy
                                ? () => backup.configure(keep: backup.keep - 1)
                                : null,
                            icon: const Icon(LucideIcons.minus),
                          ),
                          Text('${backup.keep}'),
                          IconButton(
                            onPressed: backup.keep < 30 && !backup.busy
                                ? () => backup.configure(keep: backup.keep + 1)
                                : null,
                            icon: const Icon(LucideIcons.plus),
                          ),
                        ],
                      ),
                      if (backup.last != null)
                        Text(
                          context.tr('Last backup: {time}', {
                            'time':
                                '${MaterialLocalizations.of(context).formatFullDate(backup.last!)} ${TimeOfDay.fromDateTime(backup.last!).format(context)}',
                          }),
                        ),
                      if (backup.error != null)
                        Text(
                          backup.error!,
                          style: TextStyle(color: p.dangerText),
                        ),
                    ],
                  ),
                  help: context.tr(
                    'Runs while Markbit is open. Missed backups run at the next launch. Only automatic Markbit backups are removed.',
                  ),
                );
              },
            ),
          ],
        ),
        SettingsGroup(
          context.tr('Import & export'),
          children: [
            SettingsSection(
              context.tr('Markdown export / import'),
              Wrap(
                spacing: Sp.md,
                runSpacing: Sp.md,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _export,
                    icon: const Icon(LucideIcons.download, size: 18),
                    label: Text(context.tr('Export all notes\u2026')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _export(html: true),
                    icon: const Icon(LucideIcons.fileCode, size: 18),
                    label: Text(context.tr('Export all as web pages…')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _import,
                    icon: const Icon(LucideIcons.upload, size: 18),
                    label: Text(context.tr('Import\u2026')),
                  ),
                ],
              ),
              help: context.tr(
                'Export creates one .md (or source) file per note, organised by notebook. Import reads .md, .txt and source files, using sub-folders as notebooks.',
              ),
            ),
          ],
        ),
        SettingsGroup(
          context.tr('Danger zone'),
          children: [
            SettingsSection(
              context.tr('Delete notes in the trash automatically'),
              SizedBox(
                width: 156,
                child: _SettingsDropdown<int>(
                  value: ref.watch(
                    settingsProvider.select((s) => s.trashRetentionDays),
                  ),
                  items: {
                    7: context.tr('After {n} days', {'n': 7}),
                    14: context.tr('After {n} days', {'n': 14}),
                    30: context.tr('After {n} days', {'n': 30}),
                    60: context.tr('After {n} days', {'n': 60}),
                    90: context.tr('After {n} days', {'n': 90}),
                    0: context.tr('Never'),
                  },
                  onChanged: (days) {
                    ref
                        .read(settingsProvider.notifier)
                        .update((s) => s.copyWith(trashRetentionDays: days));
                    ref.read(libraryProvider.notifier).purgeExpiredTrash(days);
                  },
                ),
              ),
              trailing: true,
              help: context.tr(
                'Counted from the day a note is moved to the trash. Restored notes are kept.',
              ),
            ),
            SettingsSection(
              context.tr('Trash'),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: p.dangerText),
                onPressed: trashed == 0
                    ? null
                    : () async {
                        final ok = await confirmAction(
                          context,
                          title: context.tr('Empty trash?'),
                          message: context.tr(
                            '{n} note(s) will be deleted permanently.',
                            {'n': trashed},
                          ),
                          confirmLabel: context.tr('Empty trash'),
                        );
                        if (ok) ref.read(libraryProvider.notifier).emptyTrash();
                      },
                icon: const Icon(LucideIcons.trash2, size: 18),
                label: Text(context.tr('Empty trash ({n})', {'n': trashed})),
              ),
            ),
            if (ref.watch(noteWindowProvider) == null)
              SettingsSection(
                context.tr('Delete all data'),
                FilledButton.icon(
                  key: const ValueKey('delete-all-data'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.danger.withValues(alpha: .12),
                    foregroundColor: p.dangerText,
                  ),
                  onPressed: _busy ? null : _deleteAll,
                  icon: const Icon(LucideIcons.triangleAlert, size: 18),
                  label: Text(context.tr('Delete all data\u2026')),
                ),
                help: context.tr(
                  'Removes all notes, notebooks, tags, templates, versions, AI chats, settings and API keys from this device, then restarts Markbit. Backups saved in other folders are kept.',
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Explains what "Delete all data" removes and asks for an explicit
/// acknowledgement. Pops `true` to go ahead.
class _DeleteAllDialog extends StatefulWidget {
  const _DeleteAllDialog({required this.onBackup});
  final Future<void> Function() onBackup;

  @override
  State<_DeleteAllDialog> createState() => _DeleteAllDialogState();
}

class _DeleteAllDialogState extends State<_DeleteAllDialog> {
  bool _understood = false;
  bool _backingUp = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppDialog(
      icon: LucideIcons.triangleAlert,
      iconColor: p.danger,
      title: context.tr('Delete all data?'),
      subtitle: context.tr('This cannot be undone.'),
      width: 520,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('The following will be removed from this device:'),
            style: TextStyle(color: p.text, fontSize: Fs.body),
          ),
          const SizedBox(height: Sp.sm),
          for (final item in const [
            'All notes, including the trash',
            'Notebooks, tags and templates',
            'Note versions, covers and images',
            'AI conversations',
            'Settings, shortcuts and saved API keys',
            'Scheduled task reminders',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.minus, size: 16, color: p.danger),
                  const SizedBox(width: Sp.sm),
                  Expanded(
                    child: Text(
                      context.tr(item),
                      style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: Sp.md),
          OutlinedButton.icon(
            onPressed: _backingUp
                ? null
                : () async {
                    setState(() => _backingUp = true);
                    await widget.onBackup();
                    if (mounted) setState(() => _backingUp = false);
                  },
            icon: const Icon(LucideIcons.archive, size: 18),
            label: Text(context.tr('Create backup first')),
          ),
          const SizedBox(height: Sp.sm),
          CheckboxListTile(
            key: const ValueKey('delete-all-understood'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            value: _understood,
            onChanged: (v) => setState(() => _understood = v ?? false),
            title: Text(
              context.tr(
                'I understand that my data will be deleted permanently.',
              ),
              style: TextStyle(color: p.text, fontSize: Fs.small),
            ),
          ),
        ],
      ),
      actions: [
        const DialogCancelButton(result: false),
        FilledButton(
          key: const ValueKey('delete-all-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: p.danger,
            foregroundColor: Colors.white,
          ),
          onPressed: _understood && !_backingUp
              ? () => Navigator.pop(context, true)
              : null,
          child: Text(context.tr('Delete everything')),
        ),
      ],
    );
  }
}
