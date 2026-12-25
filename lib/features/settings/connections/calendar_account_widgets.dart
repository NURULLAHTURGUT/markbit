part of '../integrations_tab.dart';

class _AccountSignIn extends StatelessWidget {
  const _AccountSignIn({
    required this.brand,
    required this.label,
    required this.onPressed,
  });
  final Brand brand;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => AppButton.primary(
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: Sp.sm,
      children: [
        BrandLogo(brand, 20),
        Flexible(child: Text(context.tr(label), textAlign: TextAlign.center)),
      ],
    ),
  );
}

class _AddingAccount extends StatelessWidget {
  const _AddingAccount({this.onCancel});
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const SizedBox.square(
        dimension: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      const SizedBox(width: Sp.sm),
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(
            context.tr('Adding your account…'),
            style: TextStyle(color: context.palette.textMuted),
          ),
        ),
      ),
      if (onCancel != null)
        AppButton.secondary(label: context.tr('Cancel'), onPressed: onCancel),
    ],
  );
}

class _ConnectionNotice extends StatelessWidget {
  const _ConnectionNotice(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(Sp.md),
      decoration: BoxDecoration(
        color: p.bgSecondary,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(Rad.md),
      ),
      child: Row(
        spacing: Sp.sm,
        children: [
          Icon(LucideIcons.info, size: Density.icon, color: p.textMuted),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: p.text, fontSize: Fs.small),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountLabel extends StatelessWidget {
  const _AccountLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      spacing: Sp.sm,
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: p.selection,
          foregroundColor: p.text,
          child: Text(
            label.isEmpty ? '?' : label.characters.first.toUpperCase(),
            style: const TextStyle(
              fontSize: Fs.small,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
          ),
        ),
        Icon(LucideIcons.circleCheck, size: Density.icon, color: p.successFg),
      ],
    );
  }
}

class _ReadOnlyAccount extends StatefulWidget {
  const _ReadOnlyAccount(this.sync, this.kind, this.brand);
  final CalendarSync sync;
  final CalendarAccountKind kind;
  final Brand brand;

  @override
  State<_ReadOnlyAccount> createState() => _ReadOnlyAccountState();
}

class _ReadOnlyAccountState extends State<_ReadOnlyAccount> {
  final _form = GlobalKey<FormState>();
  final _server = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _adding = false;
  bool _helpFailed = false;

  bool get _outlook => widget.kind == CalendarAccountKind.outlook;
  bool get _iCloud => widget.kind == CalendarAccountKind.iCloud;

  Future<void> _connect() async {
    if (_form.currentState?.validate() == false) return;
    final sync = widget.sync;
    final successPage = context.tr(
      'Authorization received. You can return to Markbit.',
    );
    final failedPage = context.tr(
      'Authorization could not be completed. Return to Markbit.',
    );
    setState(() => _adding = true);
    try {
      if (_outlook) {
        await sync.connectMicrosoft(
          successPage: successPage,
          failedPage: failedPage,
        );
      } else {
        await sync.connectCalDav(
          widget.kind,
          _iCloud ? iCloudCalDavEndpoint : Uri.parse(_server.text.trim()),
          _username.text,
          _password.text,
        );
        if (mounted && sync.accountFor(widget.kind) != null) _password.clear();
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _appleAccount() async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.https('account.apple.com', '/account/manage'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // The setup link stays available to retry.
    }
    if (mounted) setState(() => _helpFailed = !opened);
  }

  @override
  void dispose() {
    if (_adding && _outlook) widget.sync.cancelConnect();
    _server.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sync = widget.sync;
    final kind = widget.kind;
    final account = sync.accountFor(kind);
    final unavailable = _outlook && sync.microsoftClientId.isEmpty;
    final error = sync.errors[kind.name];
    return ConnectionMethodPane(
      brand: widget.brand,
      description: _outlook
          ? 'Sign in to Outlook.com or Microsoft 365 in your browser.'
          : _iCloud
          ? 'Create an app-specific password in your Apple Account, then enter it below.'
          : 'Enter your server’s CalDAV address and credentials.',
      capabilities: const [
        'See calendar events alongside your dated tasks.',
        'Choose which calendars appear in Markbit.',
        'Keep a copy of synced events for offline viewing.',
      ],
      form: [
        if (account != null) ...[
          _AccountLabel(account.label),
          if (sync.lastSync(kind.name) case final stamp?)
            Text(
              context.tr('Last synced {time}', {'time': timeAgo(stamp)}),
              style: TextStyle(
                color: context.palette.textMuted,
                fontSize: Fs.caption,
              ),
            ),
          if (account.calendars.isEmpty)
            Text(context.tr('No calendars were found.')),
          if (account.calendars.isNotEmpty)
            SettingsSection(
              context.tr('Visible calendars'),
              Column(
                children: [
                  for (final cal in account.calendars)
                    Row(
                      spacing: Sp.sm,
                      children: [
                        AppCheckbox(
                          value: sync.isAccountCalendarVisible(kind, cal.id),
                          semanticLabel: cal.name,
                          onChanged: sync.busy
                              ? null
                              : (value) => sync.setAccountCalendarVisible(
                                  kind,
                                  cal.id,
                                  value ?? false,
                                ),
                        ),
                        _ColorDot(Color(cal.color)),
                        Expanded(child: Text(cal.name)),
                      ],
                    ),
                ],
              ),
              inline: true,
            ),
        ] else if (_outlook) ...[
          if (unavailable)
            _ConnectionNotice(
              context.tr(
                'Microsoft sign-in is coming soon. Until then, add a published ICS link.',
              ),
            ),
        ] else
          Form(
            key: _form,
            child: Column(
              spacing: Sp.sm,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_iCloud)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppButton.secondary(
                      label: context.tr('Open Apple Account'),
                      trailingIcon: LucideIcons.externalLink,
                      onPressed: _appleAccount,
                    ),
                  )
                else
                  TextFormField(
                    contextMenuBuilder: fieldMenu,
                    controller: _server,
                    enabled: !sync.busy,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: context.tr('CalDAV server URL'),
                    ),
                    validator: (value) {
                      final uri = Uri.tryParse(value?.trim() ?? '');
                      return uri != null && isCalDavEndpoint(uri)
                          ? null
                          : context.tr('Enter a valid HTTPS CalDAV URL.');
                    },
                  ),
                TextFormField(
                  contextMenuBuilder: fieldMenu,
                  controller: _username,
                  enabled: !sync.busy,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      _iCloud ? 'Apple Account email' : 'Username',
                    ),
                  ),
                  validator: (value) =>
                      (value?.trim().isEmpty ?? true) || value!.contains(':')
                      ? context.tr('Enter a valid account username.')
                      : null,
                ),
                TextFormField(
                  contextMenuBuilder: fieldMenu,
                  controller: _password,
                  enabled: !sync.busy,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      _iCloud ? 'App-specific password' : 'Password',
                    ),
                  ),
                  validator: (value) => (value?.isEmpty ?? true)
                      ? context.tr('Enter a password.')
                      : null,
                  onFieldSubmitted: (_) {
                    if (!sync.busy) _connect();
                  },
                ),
              ],
            ),
          ),
        if (_helpFailed)
          CalendarIntegrationError(
            message: 'Could not open the browser.',
            onRetry: _appleAccount,
          ),
        if (error != null)
          CalendarIntegrationError(
            message: error,
            onRetry: sync.busy || unavailable
                ? null
                : account == null
                ? _connect
                : () => sync.syncAccount(kind),
          ),
      ],
      action: _adding
          ? _AddingAccount(
              onCancel: _outlook && sync.waitingForBrowser
                  ? sync.cancelConnect
                  : null,
            )
          : account != null
          ? Wrap(
              spacing: Sp.sm,
              runSpacing: Sp.sm,
              children: [
                AppButton.secondary(
                  label: context.tr('Sync now'),
                  leadingIcon: LucideIcons.refreshCw,
                  onPressed: sync.busy ? null : () => sync.syncAccount(kind),
                ),
                AppButton(
                  label: context.tr('Disconnect'),
                  variant: AppButtonVariant.danger,
                  onPressed: sync.busy
                      ? null
                      : () => sync.disconnectAccount(kind),
                ),
              ],
            )
          : _outlook
          ? _AccountSignIn(
              brand: widget.brand,
              label: unavailable
                  ? 'Coming soon'
                  : 'Connect your Microsoft account',
              onPressed: sync.busy || unavailable ? null : _connect,
            )
          : AppButton.primary(
              label: context.tr('Connect account'),
              onPressed: sync.busy ? null : _connect,
            ),
    );
  }
}
