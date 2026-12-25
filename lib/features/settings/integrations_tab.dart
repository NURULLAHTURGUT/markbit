import 'dart:convert';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../application/calendar_sync.dart';
import '../../application/auto_backup.dart';
import '../../application/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/select.dart';
import '../../core/widgets/kit/toggles.dart';
import '../../data/importers.dart';
import '../../data/integrations/calendar_source.dart';
import '../../data/integrations/caldav.dart';
import '../../data/integrations/ical.dart';
import '../../data/integrations/task_calendar.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/import_dialog.dart';
import 'settings_section.dart';
import '../../core/widgets/brand_logo.dart';
import 'connections/connection_catalog.dart';
import 'connections/connection_detail_dialog.dart';
import 'connections/backup_destination.dart';
import '../../core/util/file_dialogs.dart';
import '../../core/util/time_ago.dart';
import '../../core/widgets/kit/text_menu.dart';

part 'connections/calendar_account_widgets.dart';

class CalendarIntegrationError extends StatelessWidget {
  const CalendarIntegrationError({
    super.key,
    required this.message,
    required this.onRetry,
    this.source,
  });
  final String message;
  final String? source;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.xs),
      child: Row(
        children: [
          Icon(LucideIcons.circleAlert, color: p.danger, size: Density.icon),
          const SizedBox(width: Sp.sm),
          Expanded(
            child: Text(
              [?source, context.tr(message)].join(' · '),
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(context.tr('Retry'))),
        ],
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: const SizedBox.square(dimension: Sp.sm),
  );
}

Future<void> exportCalendarTasks(BuildContext context, WidgetRef ref) async {
  try {
    final bytes = Uint8List.fromList(
      utf8.encode(tasksAsIcal(ref.read(calendarTasksProvider)())),
    );
    final path = await saveBytesAs(
      dialogTitle: context.tr('Export tasks as .ics'),
      fileName: 'markbit-tasks.ics',
      bytes: bytes,
      extension: 'ics',
      mimeType: 'text/calendar',
    );
    if (path != null && context.mounted) {
      showToast(context, context.tr('Exported to {path}', {'path': path}));
    }
  } catch (_) {
    if (context.mounted) {
      showToast(context, context.tr('Could not export tasks.'));
    }
  }
}

Iterable<String> get integrationSearchNames sync* {
  for (final f in _feeds) {
    yield f.brand.name;
    if (f.cardTitle != null) yield f.cardTitle!;
  }
  for (final item in integrationImports) {
    yield item.$1.name;
  }
  for (final b in backupDestinationBrands) {
    yield b.name;
  }
  yield 'ICS';
  yield 'CalDAV';
  yield 'iCal';
  yield 'Microsoft 365';
}

/// Builds without a Google or Microsoft client can't offer account sign-in
/// yet. Google keeps "Use your own OAuth client", so a connected account
/// works as before.
bool _signInComingSoon(CalendarSync sync, _FeedConnection feed) =>
    (feed.brand == Brand.googleCalendar &&
        !sync.connected &&
        sync.googleCredentials.clientId.isEmpty) ||
    (feed.account == CalendarAccountKind.outlook &&
        sync.accountFor(CalendarAccountKind.outlook) == null &&
        sync.microsoftClientId.isEmpty);

bool _needsAttention(CalendarSync sync, _FeedConnection feed) =>
    (feed.brand == Brand.googleCalendar &&
        sync.errors.containsKey(CalendarSync.googleError)) ||
    sync.errors.containsKey(feed.account?.name) ||
    _subscriptions(
      sync,
      feed,
    ).any((s) => sync.errors.containsKey(s.id) || sync.lastSync(s.id) == null);

class IntegrationsTab extends ConsumerWidget {
  const IntegrationsTab({super.key, this.openConnectors, this.search = ''});
  final String search;

  final VoidCallback? openConnectors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(calendarSyncProvider);
    final backup = ref.read(autoBackupProvider);
    final prefs = ref.read(sharedPrefsProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([sync, backup]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Sp.xl,
        children: [
          ConnectionCatalog(
            key: ValueKey(search),
            initialQuery: search,
            showTypes: true,
            previewCount: 4,
            sections: {
              'Calendars & meetings': [
                for (final feed in _feeds)
                  ConnectionEntry(
                    brand: feed.brand,
                    title: feed.cardTitle,
                    description: feed.description,
                    status: _needsAttention(sync, feed)
                        ? 'Needs attention'
                        : _signInComingSoon(sync, feed)
                        ? 'Sign-in coming soon'
                        : null,
                    action: _needsAttention(sync, feed) ? 'Manage' : 'Connect',
                    connected:
                        !_needsAttention(sync, feed) &&
                        (_subscriptions(sync, feed).isNotEmpty ||
                            (feed.brand == Brand.googleCalendar &&
                                sync.connected) ||
                            (feed.account != null &&
                                sync.accountFor(feed.account!) != null)),
                    types: {
                      if (feed.brand == Brand.googleCalendar ||
                          feed.account != null)
                        ConnectionType.account,
                      if (feed.method != null) ConnectionType.feed,
                    },
                    open: () => _openFeed(context, sync, feed),
                  ),
                ConnectionEntry(
                  brand: Brand.calendarFile,
                  title: 'Calendar file (.ics)',
                  description: 'Save dated Markbit tasks as a calendar file.',
                  action: 'Export…',
                  types: const {ConnectionType.local},
                  open: () => exportCalendarTasks(context, ref),
                ),
              ],
              'Import': [
                for (final (brand, source, description) in integrationImports)
                  ConnectionEntry(
                    brand: brand,
                    description: description,
                    action: 'Import…',
                    types: const {ConnectionType.import},
                    open: () => showImportDialog(context, source: source),
                  ),
              ],
              'Backup & storage': [
                for (final brand in backupDestinationBrands)
                  ConnectionEntry(
                    brand: brand,
                    description: brand == Brand.folder
                        ? 'Save automatic backups to a folder on this computer.'
                        : 'Save automatic backups via the desktop app folder.',
                    status:
                        backupDestinationConfigured(prefs, backup, brand) &&
                            backup.error != null
                        ? 'Needs attention'
                        : null,
                    action: 'Choose folder',
                    connected: backupDestinationIsSelected(
                      prefs,
                      backup,
                      brand,
                    ),
                    types: const {ConnectionType.local},
                    open: () =>
                        showBackupDestination(context, backup, prefs, brand),
                  ),
              ],
              if (openConnectors != null)
                'Developer connections': [
                  ConnectionEntry(
                    brand: Brand.mcp,
                    description:
                        'Give the AI assistant access to tools from MCP servers.',
                    action: 'Open',
                    open: openConnectors!,
                  ),
                ],
            },
          ),
        ],
      ),
    );
  }

  void _openFeed(
    BuildContext context,
    CalendarSync sync,
    _FeedConnection feed,
  ) {
    final isGoogle = feed.brand == Brand.googleCalendar;
    final accountKind = feed.account;
    final hasAccount = isGoogle || accountKind != null;
    final accountConnected = isGoogle
        ? sync.connected
        : accountKind != null && sync.accountFor(accountKind) != null;
    // Start on the feed when it is in use, or is the only way to connect.
    final initialMethod =
        hasAccount &&
            !accountConnected &&
            (_subscriptions(sync, feed).isNotEmpty ||
                (_signInComingSoon(sync, feed) && !_needsAttention(sync, feed)))
        ? 1
        : 0;
    showAppDialog<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: sync,
        builder: (context, _) {
          final subscriptions = _subscriptions(sync, feed);
          final comingSoon = _signInComingSoon(sync, feed);
          return ConnectionDetailDialog(
            brand: feed.brand,
            title: feed.cardTitle,
            initialMethod: initialMethod,
            methods: [
              if (isGoogle)
                ConnectionMethod(
                  'Your account',
                  comingSoon ? 'Coming soon' : 'Sync with Google Calendar',
                  LucideIcons.userRound,
                  (_) => _GoogleAccount(sync),
                  connected:
                      sync.connected &&
                      !sync.errors.containsKey(CalendarSync.googleError),
                  heading: 'Bring Google Calendar into Markbit',
                ),
              if (accountKind != null)
                ConnectionMethod(
                  switch (accountKind) {
                    CalendarAccountKind.outlook => 'Your Microsoft account',
                    CalendarAccountKind.iCloud => 'Your iCloud account',
                    CalendarAccountKind.calDav => 'CalDAV account',
                  },
                  comingSoon ? 'Coming soon' : 'Choose calendars to show',
                  LucideIcons.userRound,
                  (_) => _ReadOnlyAccount(sync, accountKind, feed.brand),
                  connected:
                      sync.accountFor(accountKind) != null &&
                      !sync.errors.containsKey(accountKind.name),
                  heading: switch (accountKind) {
                    CalendarAccountKind.outlook =>
                      'Bring Outlook Calendar into Markbit',
                    CalendarAccountKind.iCloud =>
                      'Bring iCloud calendars into Markbit',
                    CalendarAccountKind.calDav => 'Sync calendars over CalDAV',
                  },
                ),
              if (feed.method case final method?)
                ConnectionMethod(
                  method,
                  'Subscribe to a read-only feed',
                  LucideIcons.rss,
                  (_) => _FeedMethod(
                    sync: sync,
                    feed: feed,
                    subscriptions: subscriptions,
                  ),
                  connected:
                      subscriptions.isNotEmpty &&
                      subscriptions.every(
                        (s) =>
                            sync.lastSync(s.id) != null &&
                            !sync.errors.containsKey(s.id),
                      ),
                ),
            ],
          );
        },
      ),
    );
  }
}

const integrationImports = [
  (
    Brand.notion,
    ImportSource.notion,
    'Import pages from a Notion Markdown & CSV export (.zip).',
  ),
  (
    Brand.evernote,
    ImportSource.evernote,
    'Import Evernote notes and attachments from .enex files.',
  ),
  (
    Brand.obsidian,
    ImportSource.obsidian,
    'Bring in a vault with its links, images and tags.',
  ),
  (
    Brand.joplin,
    ImportSource.joplin,
    'Import notebooks and tags from a Joplin .jex export.',
  ),
];

class _FeedConnection {
  const _FeedConnection(
    this.brand,
    this.description, {
    this.provider,
    this.method,
    this.instructions,
    this.cardTitle,
    this.account,
  });

  final Brand brand;
  final IcalProvider? provider;
  final CalendarAccountKind? account;
  final String? method, instructions, cardTitle;
  final String description;
}

const _feeds = [
  _FeedConnection(
    Brand.googleCalendar,
    'Show Google events and optionally send dated tasks to a calendar.',
    provider: IcalProvider.google,
    method: 'Secret iCal address',
    instructions:
        'In Google Calendar, open Settings, select the calendar, then copy the Secret address in iCal format under Integrate calendar.',
  ),
  _FeedConnection(
    Brand.outlook,
    'Show events from Outlook.com and Microsoft 365 calendars.',
    cardTitle: 'Outlook / Microsoft 365',
    account: CalendarAccountKind.outlook,
    provider: IcalProvider.outlook,
    method: 'Published ICS link',
    instructions:
        'In Outlook on the web, go to Settings → Calendar → Shared calendars. Publish your calendar and copy its ICS link.',
  ),
  _FeedConnection(
    Brand.iCloud,
    'Show calendars from your Apple Account or a public iCloud link.',
    account: CalendarAccountKind.iCloud,
    provider: IcalProvider.iCloud,
    method: 'Public calendar link',
    instructions:
        'In iCloud Calendar, open the sharing options for your calendar, enable Public Calendar, then copy the webcal link.',
  ),
  _FeedConnection(
    Brand.calDav,
    'Connect calendars from Fastmail, Nextcloud or another CalDAV server.',
    account: CalendarAccountKind.calDav,
  ),
  _FeedConnection(
    Brand.calendar,
    'Show events from a read-only calendar feed, including offline.',
    method: 'Calendar feed',
    instructions: 'Paste the calendar subscription URL from your calendar app.',
    cardTitle: 'Any calendar (iCal / ICS feed)',
  ),
];

List<IcalSubscription> _subscriptions(
  CalendarSync sync,
  _FeedConnection feed,
) => feed.method == null
    ? const []
    : sync.subscriptions
          .where(
            (s) => feed.provider == null || s.matchingProvider == feed.provider,
          )
          .toList();

class _GoogleAccount extends StatefulWidget {
  const _GoogleAccount(this.sync);

  final CalendarSync sync;

  @override
  State<_GoogleAccount> createState() => _GoogleAccountState();
}

class _GoogleAccountState extends State<_GoogleAccount> {
  final _id = TextEditingController();
  final _secret = TextEditingController();
  final _credentialFields = GlobalKey();
  bool get _bundled => widget.sync.googleCredentials.clientId.isNotEmpty;
  bool _own = false;

  bool _helpFailed = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _id.text = widget.sync.clientId;
    _loadCredentials();
  }

  Future<void> _loadCredentials() async {
    try {
      final credentials = await widget.sync.ownGoogleCredentials();
      if (mounted && _secret.text.isEmpty && _id.text == credentials.clientId) {
        _secret.text = credentials.clientSecret;
      }
    } catch (_) {
      // The user can still enter a client ID and secret manually.
    }
  }

  @override
  void dispose() {
    if (_started) widget.sync.cancelConnect();
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _help() async {
    final uri = Uri.parse(
      'https://developers.google.com/workspace/calendar/api/quickstart/go#authorize_credentials_for_a_desktop_application',
    );
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // The error row exposes a retry action.
    }
    if (mounted) setState(() => _helpFailed = !opened);
  }

  Future<void> _connect({bool own = false}) async {
    final sync = widget.sync;
    final success = context.tr(
      'Authorization received. You can return to Markbit.',
    );
    final failure = context.tr(
      'Authorization could not be completed. Return to Markbit.',
    );
    setState(() => _started = true);
    try {
      if (own) {
        await sync.connect(
          _id.text,
          _secret.text,
          successPage: success,
          failedPage: failure,
        );
      } else {
        await sync.connectBundled(successPage: success, failedPage: failure);
      }
    } finally {
      if (mounted) setState(() => _started = false);
    }
  }

  Future<void> _selectTarget(String? id) async {
    final sync = widget.sync;
    final successPage = context.tr(
      'Authorization received. You can return to Markbit.',
    );
    final failedPage = context.tr(
      'Authorization could not be completed. Return to Markbit.',
    );
    _started = true;
    try {
      await sync.setPushTarget(
        id,
        successPage: successPage,
        failedPage: failedPage,
      );
    } finally {
      _started = false;
    }
  }

  void _toggleOwnClient() {
    setState(() => _own = !_own);
    if (!_own) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_credentialFields.currentContext case final fields?) {
        Scrollable.ensureVisible(fields, duration: Motion.normal);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sync = widget.sync;
    final p = context.palette;
    final calendars = sync.calendars;
    final target = sync.pushTarget;
    final lastSync = sync.googleSyncedAt;
    final googleError = sync.errors[CalendarSync.googleError];
    return ConnectionMethodPane(
      brand: Brand.googleCalendar,
      description:
          'Connect your Google account to sync calendars with Markbit.',
      capabilities: const [
        'See Google Calendar events alongside your tasks.',
        'Send dated tasks to a writable Google calendar.',
      ],
      form: [
        if (!sync.connected && _own) ...[
          LayoutBuilder(
            key: _credentialFields,
            builder: (context, constraints) {
              final id = TextField(
                contextMenuBuilder: fieldMenu,
                controller: _id,
                enabled: !sync.busy,
                decoration: InputDecoration(
                  labelText: context.tr('OAuth client ID'),
                ),
              );
              final secret = TextField(
                contextMenuBuilder: fieldMenu,
                controller: _secret,
                enabled: !sync.busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: context.tr('OAuth client secret (optional)'),
                ),
              );
              return constraints.maxWidth < 460
                  ? Column(spacing: Sp.sm, children: [id, secret])
                  : Row(
                      spacing: Sp.sm,
                      children: [
                        Expanded(child: id),
                        Expanded(child: secret),
                      ],
                    );
            },
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppButton(
              variant: AppButtonVariant.link,
              size: AppButtonSize.small,
              label: context.tr('Set up Google desktop credentials'),
              trailingIcon: LucideIcons.externalLink,
              onPressed: _help,
            ),
          ),
          if (_helpFailed)
            CalendarIntegrationError(
              message: 'Could not open the browser.',
              onRetry: _help,
            ),
        ] else if (sync.connected && !sync.disconnectPending) ...[
          _AccountLabel(sync.account ?? context.tr('Google account')),
          if (sync.waitingForBrowser && _started)
            _AddingAccount(onCancel: sync.cancelConnect),
          Row(
            children: [
              AppButton.secondary(
                label: context.tr('Sync now'),
                size: AppButtonSize.small,
                leadingIcon: LucideIcons.refreshCw,
                onPressed: sync.busy ? null : sync.syncGoogle,
              ),
              if (lastSync != null) ...[
                const SizedBox(width: Sp.sm),
                Expanded(
                  child: Text(
                    context.tr('Last synced {time}', {
                      'time':
                          '${MaterialLocalizations.of(context).formatShortDate(lastSync)} '
                          '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(lastSync))}',
                    }),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: Fs.caption, color: p.textMuted),
                  ),
                ),
              ],
            ],
          ),
          if (calendars.isNotEmpty) ...[
            const SizedBox(height: Sp.lg),
            SettingsSection(
              context.tr('Visible calendars'),
              Column(
                children: [
                  for (final cal in calendars)
                    SizedBox(
                      height: Density.controlSm,
                      child: Row(
                        children: [
                          AppCheckbox(
                            value: sync.isVisible(cal.id),
                            semanticLabel: cal.name,
                            onChanged: sync.busy
                                ? null
                                : (on) => sync.setCalendarVisible(
                                    cal.id,
                                    on ?? false,
                                  ),
                          ),
                          const SizedBox(width: Sp.sm),
                          _ColorDot(Color(cal.color)),
                          const SizedBox(width: Sp.sm),
                          Expanded(
                            child: Text(
                              cal.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: Fs.small,
                                color: p.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              inline: true,
            ),
            const SizedBox(height: Sp.lg),
            SettingsSection(
              context.tr('Push tasks with due dates'),
              AppSelect<String>(
                label: context.tr('Destination calendar'),
                value: target ?? '',
                items: [
                  AppSelectItem('', context.tr('Off')),
                  if (target != null &&
                      !calendars.any((c) => c.id == target && c.writable))
                    AppSelectItem(target, context.tr('Calendar unavailable')),
                  for (final cal in calendars.where((c) => c.writable))
                    AppSelectItem(cal.id, cal.name),
                ],
                onChanged: sync.busy
                    ? null
                    : (value) => _selectTarget(value == '' ? null : value),
              ),
              help: context.tr(
                'Markbit sends dated tasks to the selected calendar. Locked notes stay local.',
              ),
              inline: true,
            ),
          ],
        ],
        if (googleError != null)
          CalendarIntegrationError(
            message: googleError,
            onRetry: sync.busy
                ? null
                : sync.disconnectPending
                ? sync.disconnect
                : sync.connected
                ? sync.syncGoogle
                : _own
                ? () => _connect(own: true)
                : _bundled
                ? _connect
                : null,
          ),
      ],
      action: sync.connected
          ? AppButton(
              label: context.tr('Disconnect'),
              variant: AppButtonVariant.danger,
              onPressed: sync.busy ? null : sync.disconnect,
            )
          : _started
          ? _AddingAccount(
              onCancel: sync.waitingForBrowser ? sync.cancelConnect : null,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Sp.sm,
              children: [
                if (!_bundled)
                  _ConnectionNotice(
                    context.tr(
                      'Google sign-in is coming soon. Until then, add your calendar with its secret iCal address.',
                    ),
                  ),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Sp.md,
                  runSpacing: Sp.xs,
                  children: [
                    AppButton(
                      variant: AppButtonVariant.ghost,
                      label: context.tr('Use your own OAuth client'),
                      leadingIcon: _own
                          ? LucideIcons.chevronDown
                          : LucideIcons.chevronRight,
                      onPressed: sync.busy ? null : _toggleOwnClient,
                    ),
                    if (_own)
                      AppButton.primary(
                        label: context.tr('Connect with your OAuth client'),
                        onPressed: sync.busy ? null : () => _connect(own: true),
                      )
                    else
                      _AccountSignIn(
                        brand: Brand.googleCalendar,
                        label: _bundled
                            ? 'Connect your Google Calendar account'
                            : 'Coming soon',
                        onPressed: sync.busy || !_bundled ? null : _connect,
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _FeedMethod extends StatefulWidget {
  const _FeedMethod({
    required this.sync,
    required this.feed,
    required this.subscriptions,
  });

  final CalendarSync sync;
  final _FeedConnection feed;
  final List<IcalSubscription> subscriptions;

  @override
  State<_FeedMethod> createState() => _FeedMethodState();
}

class _FeedMethodState extends State<_FeedMethod> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _formStart = GlobalKey();
  Color _color = AppPalette.tagColors.first;
  String? _editing;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (widget.sync.busy) return;
    if (!_form.currentState!.validate()) {
      await Scrollable.ensureVisible(
        _formStart.currentContext!,
        duration: Motion.normal,
      );
      return;
    }
    final ok = await widget.sync.addSubscription(
      _name.text,
      IcalSubscription.feedUri(_url.text)!,
      _color.toARGB32(),
      provider: widget.feed.provider,
      replaceId: _editing,
    );
    if (!mounted) return;
    setState(() => _failed = !ok);
    if (ok) {
      _editing = null;
      _name.clear();
      _url.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = widget.sync;
    return ConnectionMethodPane(
      brand: widget.feed.brand,
      description: widget.feed.instructions!,
      capabilities: const [
        'Show events from a read-only calendar feed, including offline.',
      ],
      action: AppButton.primary(
        label: context.tr(_editing == null ? 'Add feed' : 'Save'),
        leadingIcon: _editing == null ? LucideIcons.plus : LucideIcons.check,
        onPressed: sync.busy ? null : _add,
      ),
      form: [
        if (widget.subscriptions.isNotEmpty)
          SettingsGroup(
            context.tr('Subscriptions'),
            children: [
              for (final s in widget.subscriptions)
                SettingsRow(
                  s.name,
                  description: [
                    s.url.host,
                    if (sync.lastSync(s.id) case final stamp?)
                      context.tr('Last synced {time}', {
                        'time': timeAgo(stamp),
                      }),
                  ].join(' · '),
                  leading: _ColorDot(Color(s.color)),
                  trailing: PopupMenuButton<String>(
                    tooltip:
                        '${context.tr('Subscription options')} · ${s.name}',
                    enabled: !sync.busy,
                    icon: const Icon(LucideIcons.ellipsis, size: Density.icon),
                    onSelected: (value) {
                      if (value == 'sync') {
                        sync.retrySubscription(s.id);
                      }
                      if (value == 'remove') {
                        sync.removeSubscription(s.id);
                        if (_editing == s.id) setState(() => _editing = null);
                      }
                      if (value == 'edit') {
                        setState(() {
                          _editing = s.id;
                          _failed = false;
                          _name.text = s.name;
                          _url.clear();
                          _color = Color(s.color);
                        });
                        Scrollable.ensureVisible(
                          _formStart.currentContext!,
                          duration: Motion.normal,
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      AppMenuItem(
                        value: 'edit',
                        child: Text(context.tr('Edit')),
                      ),
                      AppMenuItem(
                        value: 'sync',
                        child: Text(context.tr('Sync now')),
                      ),
                      AppMenuItem(
                        value: 'remove',
                        child: Text(context.tr('Remove')),
                      ),
                    ],
                  ),
                  below: sync.errors[s.id] != null
                      ? CalendarIntegrationError(
                          message: sync.errors[s.id]!,
                          onRetry: sync.busy
                              ? null
                              : () => sync.retrySubscription(s.id),
                        )
                      : null,
                ),
            ],
          ),
        if (_editing != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppButton.secondary(
              label: context.tr('Cancel'),
              onPressed: sync.busy
                  ? null
                  : () => setState(() {
                      _editing = null;
                      _url.clear();
                      _name.clear();
                      _failed = false;
                    }),
            ),
          ),
        if (_failed)
          CalendarIntegrationError(
            message: 'Could not sync the calendar feed.',
            onRetry: sync.busy ? null : _add,
          ),
        KeyedSubtree(
          key: _formStart,
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Sp.sm,
              children: [
                TextFormField(
                  contextMenuBuilder: fieldMenu,
                  controller: _name,
                  enabled: !sync.busy,
                  decoration: InputDecoration(
                    labelText: context.tr('Calendar name'),
                  ),
                  validator: (value) => value?.trim().isEmpty != false
                      ? context.tr('Enter a calendar name.')
                      : null,
                ),
                TextFormField(
                  contextMenuBuilder: fieldMenu,
                  controller: _url,
                  obscureText: true,
                  keyboardType: TextInputType.url,
                  enabled: !sync.busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: context.tr('Calendar feed URL'),
                  ),
                  validator: (value) =>
                      IcalSubscription.feedUri(value ?? '') == null
                      ? context.tr('Enter a valid calendar feed URL.')
                      : null,
                  onFieldSubmitted: (_) => _add(),
                ),
                Text(
                  context.tr('Calendar color'),
                  style: const TextStyle(fontSize: Fs.caption),
                ),
                Wrap(
                  spacing: Sp.sm,
                  runSpacing: Sp.xs,
                  children: [
                    for (final color in AppPalette.tagColors)
                      Semantics(
                        selected: color == _color,
                        child: AppButton(
                          variant: AppButtonVariant.secondary,
                          size: AppButtonSize.small,
                          tooltip:
                              '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}',
                          onPressed: () => setState(() => _color = color),
                          child: Icon(
                            color == _color
                                ? LucideIcons.circleCheck
                                : LucideIcons.circle,
                            color: color,
                            size: Density.icon,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
