const deIntegrations = <String, String>{
  'Integrations': 'Integrationen',
  'Google Calendar': 'Google Kalender',
  'Show Google events and optionally send dated tasks to a calendar.':
      'Google-Termine anzeigen und Aufgaben mit Fälligkeitsdatum bei Bedarf an einen Kalender senden.',
  'Connected': 'Verbunden',
  'Connect': 'Verbinden',
  'Disconnect': 'Verbindung trennen',
  'OAuth client ID': 'OAuth-Client-ID',
  'OAuth client secret (optional)': 'OAuth-Clientschlüssel (optional)',
  'Set up Google desktop credentials':
      'Google-Zugangsdaten für Desktop-Apps einrichten',
  'Could not open the browser.': 'Der Browser konnte nicht geöffnet werden.',
  'Sync now': 'Jetzt synchronisieren',
  'Last synced {time}': 'Zuletzt synchronisiert um {time}',
  'Visible calendars': 'Sichtbare Kalender',
  'Push tasks with due dates': 'Aufgaben mit Fälligkeitsdatum senden',
  'Markbit sends dated tasks to the selected calendar. Locked notes stay local.':
      'Markbit sendet Aufgaben mit Datum an den ausgewählten Kalender. Gesperrte Notizen bleiben lokal.',
  'Destination calendar': 'Zielkalender',
  'Off': 'Aus',
  'Calendar unavailable': 'Kalender nicht verfügbar',
  'Waiting for browser…': 'Warte auf den Browser…',
  'Show events from a read-only calendar feed, including offline.':
      'Termine aus einem schreibgeschützten Kalender-Feed auch offline anzeigen.',
  'Subscription options': 'Abonnementoptionen',
  'Save dated Markbit tasks as a calendar file.':
      'Markbit-Aufgaben mit Datum als Kalenderdatei speichern.',
  'Export tasks as .ics': 'Aufgaben als .ics exportieren',
  'Calendar name': 'Kalendername',
  'Enter a calendar name.': 'Gib einen Kalendernamen ein.',
  'Calendar feed URL': 'URL des Kalender-Feeds',
  'Enter a valid calendar feed URL.':
      'Gib eine gültige URL für den Kalender-Feed ein.',
  'Calendar color': 'Kalenderfarbe',
  'Could not export tasks.': 'Aufgaben konnten nicht exportiert werden.',
  'Authorization received. You can return to Markbit.':
      'Autorisierung erhalten. Du kannst zu Markbit zurückkehren.',
  'Authorization could not be completed. Return to Markbit.':
      'Die Autorisierung konnte nicht abgeschlossen werden. Kehre zu Markbit zurück.',
  'Enter a Google OAuth client ID.': 'Gib eine Google-OAuth-Client-ID ein.',
  'Google authorization expired. Disconnect and connect again.':
      'Die Google-Autorisierung ist abgelaufen. Trenne die Verbindung und stelle sie erneut her.',
  'Google authorization failed.':
      'Die Google-Autorisierung ist fehlgeschlagen.',
  'Google did not provide offline access.':
      'Google hat keinen Offline-Zugriff gewährt.',
  'Connect Google Calendar first.': 'Verbinde zuerst Google Kalender.',
  'Could not revoke Google access.':
      'Der Google-Zugriff konnte nicht widerrufen werden.',
  'Google Calendar could not sync.':
      'Google Kalender konnte nicht synchronisiert werden.',
  'Some Google calendars or tasks could not sync.':
      'Einige Google-Kalender oder Aufgaben konnten nicht synchronisiert werden.',
  'Could not read saved calendar data.':
      'Die gespeicherten Kalenderdaten konnten nicht gelesen werden.',
  'Could not sync the calendar feed.':
      'Der Kalender-Feed konnte nicht synchronisiert werden.',
  'Month': 'Monat',
  'Week': 'Woche',
  'Agenda': 'Terminliste',
  'Previous week': 'Vorherige Woche',
  'Next week': 'Nächste Woche',
  'Connect calendar': 'Kalender verbinden',
  'Calendar options': 'Kalenderoptionen',
  'Untitled event': 'Unbenannter Termin',
  '+{n} more': '+{n} weitere',
  'All day': 'Ganztägig',
  'Nothing scheduled this month.': 'Für diesen Monat ist nichts geplant.',
  'Events': 'Termine',
  'No events this day.': 'An diesem Tag gibt es keine Termine.',
  'Choose Light or Dark, or match your system setting.':
      'Wähle Hell oder Dunkel oder verwende die Systemeinstellung.',
  'Used for selections, highlights, and controls.':
      'Wird für Auswahl, Hervorhebungen und Bedienelemente verwendet.',
  'Connection': 'Verbindung',
  "Connect calendars and services to Markbit.":
      "Verbinde Kalender und Dienste mit Markbit.",
  "Search connections": "Verbindungen suchen",
  "All categories": "Alle Kategorien",
  "No matching connections.": "Keine passenden Verbindungen.",
  "Manage": "Verwalten",
  "Built in": "Integriert",
  "Built into Markbit": "In Markbit integriert",
  "{connected} of {total} methods connected":
      "{connected} von {total} Methoden verbunden",
  "What you can do": "Das kannst du tun",
  "Calendar file (.ics)": "Kalenderdatei (.ics)",
  "Download a calendar file": "Kalenderdatei herunterladen",
  "Import dated tasks into another calendar.":
      "Importiere Aufgaben mit Datum in einen anderen Kalender.",
  "Your account": "Dein Konto",
  "Sync with Google Calendar": "Mit Google Kalender synchronisieren",
  "Secret iCal address": "Geheime iCal-Adresse",
  "Subscribe to a read-only feed": "Schreibgeschützten Feed abonnieren",
  "In Google Calendar, open Settings, select the calendar, then copy the Secret address in iCal format under Integrate calendar.":
      "Öffne in Google Kalender die Einstellungen, wähle den Kalender aus und kopiere unter Kalender integrieren die geheime Adresse im iCal-Format.",
  "Apple iCloud Calendar": "Apple iCloud-Kalender",
  "Outlook Calendar": "Outlook-Kalender",
  "Public calendar link": "Öffentlicher Kalenderlink",
  "Subscribe to a public iCloud calendar.":
      "Abonniere einen öffentlichen iCloud-Kalender.",
  "In iCloud Calendar, open the sharing options for your calendar, enable Public Calendar, then copy the webcal link.":
      "Öffne in iCloud Kalender die Freigabeoptionen, aktiviere Öffentlicher Kalender und kopiere den webcal-Link.",
  "Published ICS link": "Veröffentlichter ICS-Link",
  "Subscribe to a published Outlook calendar.":
      "Abonniere einen veröffentlichten Outlook-Kalender.",
  "In Outlook on the web, go to Settings → Calendar → Shared calendars. Publish your calendar and copy its ICS link.":
      "Öffne in Outlook im Web Einstellungen → Kalender → Freigegebene Kalender. Veröffentliche deinen Kalender und kopiere den ICS-Link.",
  "Calendar feed": "Kalenderfeed",
  "Any calendar (iCal / ICS feed)": "Beliebiger Kalender (iCal-/ICS-Feed)",
  "Paste the calendar subscription URL from your calendar app.":
      "Füge die Abonnement-URL aus deiner Kalender-App ein.",
  "Connect your Google account to sync calendars with Markbit.":
      "Verbinde dein Google-Konto, um Kalender mit Markbit zu synchronisieren.",
  "See Google Calendar events alongside your tasks.":
      "Sieh Google-Termine neben deinen Aufgaben.",
  "Send dated tasks to a writable Google calendar.":
      "Sende Aufgaben mit Datum an einen beschreibbaren Google-Kalender.",
  "Google sign-in requires your own OAuth client in this build.":
      "In dieser Version erfordert die Google-Anmeldung einen eigenen OAuth-Client.",
  "Use your own OAuth client": "Eigenen OAuth-Client verwenden",
  "Sign in with Google": "Mit Google anmelden",
  "Google account": "Google-Konto",
  "Add feed": "Feed hinzufügen",
  "Subscriptions": "Abonnements",
  "Connect a provider to use AI in your notes.":
      "Verbinde einen Anbieter, um KI in deinen Notizen zu nutzen.",
  "No providers connected yet.": "Es sind noch keine Anbieter verbunden.",
  "Providers": "Anbieter",
  "Assistant settings": "Assistenteneinstellungen",
  "Custom (OpenAI-compatible)": "Benutzerdefiniert (OpenAI-kompatibel)",
  "Use GPT models from OpenAI.": "Nutze GPT-Modelle von OpenAI.",
  "Use Claude models from Anthropic.": "Nutze Claude-Modelle von Anthropic.",
  "Access models from multiple providers with one account.":
      "Greife mit einem Konto auf Modelle mehrerer Anbieter zu.",
  "Use models hosted on GroqCloud.": "Nutze auf GroqCloud gehostete Modelle.",
  "Use Google Gemini models.": "Nutze Gemini-Modelle von Google.",
  "Use DeepSeek chat and reasoning models.":
      "Nutze Chat- und Reasoning-Modelle von DeepSeek.",
  "Use models from Mistral AI.": "Nutze Modelle von Mistral AI.",
  "Use Grok models from xAI.": "Nutze Grok-Modelle von xAI.",
  "Use open models hosted by Together AI.":
      "Nutze offene Modelle, die Together AI hostet.",
  "Use models hosted by Fireworks AI.":
      "Nutze Modelle, die Fireworks AI hostet.",
  "Use models served by NVIDIA NIM.":
      "Nutze von NVIDIA NIM bereitgestellte Modelle.",
  "Run Ollama models on your computer.":
      "Führe Ollama-Modelle auf deinem Computer aus.",
  "Use models hosted by Ollama Cloud.":
      "Nutze auf Ollama Cloud gehostete Modelle.",
  "Use models served by LM Studio on your computer.":
      "Nutze Modelle, die LM Studio auf deinem Computer bereitstellt.",
  "Connect to your own OpenAI-compatible server.":
      "Verbinde deinen eigenen OpenAI-kompatiblen Server.",
  "Sign in with OpenRouter": "Mit OpenRouter anmelden",
  "Authorize in your browser": "Im Browser autorisieren",
  "Open OpenRouter in your browser to authorize Markbit.":
      "Öffne OpenRouter im Browser, um Markbit zu autorisieren.",
  "On this computer": "Auf diesem Computer",
  "Use a local server": "Lokalen Server verwenden",
  "Custom endpoint": "Benutzerdefinierter Endpunkt",
  "Enter your server URL and API key": "Server-URL und API-Schlüssel eingeben",
  "Connect with a provider key": "Mit einem Anbieterschlüssel verbinden",
  "Use this provider in the Markbit assistant.":
      "Nutze diesen Anbieter im Markbit-Assistenten.",
  "Checking local server…": "Lokaler Server wird geprüft …",
  "Not running": "Läuft nicht",
  "Running · {count} models": "Läuft · {count} Modelle",
  "Check again": "Erneut prüfen",
  "Download {provider}": "{provider} herunterladen",
  "1. Get your key": "1. Schlüssel abrufen",
  "2. Paste your API key": "2. API-Schlüssel einfügen",
  "API key (optional)": "API-Schlüssel (optional)",
  "Model ID (optional)": "Modell-ID (optional)",
  "Enter an API key.": "Gib einen API-Schlüssel ein.",
  "Enter a valid HTTP or HTTPS base URL.":
      "Gib eine gültige HTTP- oder HTTPS-Basis-URL ein.",
  "Provider connected.": "Anbieter verbunden.",
  "Could not connect to the provider.":
      "Verbindung zum Anbieter fehlgeschlagen.",
  "OpenRouter could not exchange the authorization code.":
      "OpenRouter konnte den Autorisierungscode nicht eintauschen.",
  "OpenRouter did not return an API key.":
      "OpenRouter hat keinen API-Schlüssel zurückgegeben.",
  "OpenRouter sign-in timed out.":
      "Zeitüberschreitung bei der OpenRouter-Anmeldung.",
  "OpenRouter could not verify the API key.":
      "OpenRouter konnte den API-Schlüssel nicht überprüfen.",
  "Use": "Verwenden",
  "Provider disconnected.": "Anbieter getrennt.",
  'Connect calendars, bring in notes, and choose where backups are saved.':
      'Verbinde Kalender, importiere Notizen und wähle den Speicherort deiner Sicherungen.',
  'Calendars & meetings': 'Kalender & Besprechungen',
  'All types': 'Alle Typen',
  'Account sign-in': 'Kontoanmeldung',
  'Feed': 'Feed',
  'and {n} more': 'und {n} weitere',
  'Show less': 'Weniger anzeigen',
  'Backup & storage': 'Sicherung & Speicher',
  'Developer connections': 'Entwicklerverbindungen',
  'Connectors (MCP)': 'Konnektoren (MCP)',
  'Give the AI assistant access to tools from MCP servers.':
      'Erlaube dem KI-Assistenten den Zugriff auf Werkzeuge von MCP-Servern.',
  'Outlook / Microsoft 365': 'Outlook / Microsoft 365',
  'Show events from Outlook.com and Microsoft 365 calendars.':
      'Zeige Termine aus Outlook.com- und Microsoft-365-Kalendern an.',
  'Show calendars from your Apple Account or a public iCloud link.':
      'Zeige Kalender aus deinem Apple Account oder einem öffentlichen iCloud-Link an.',
  'Connect calendars from Fastmail, Nextcloud or another CalDAV server.':
      'Verbinde Kalender aus Fastmail, Nextcloud oder von einem anderen CalDAV-Server.',
  'Choose folder': 'Ordner auswählen',
  'Local folder': 'Lokaler Ordner',
  'Save automatic backups to a folder on this computer.':
      'Speichere automatische Sicherungen in einem Ordner auf diesem Computer.',
  'Save automatic backups via the desktop app folder.':
      'Speichere automatische Sicherungen über den Ordner der Desktop-App.',
  'Select a folder managed by the desktop sync app. The desktop app uploads Markbit’s backup files.':
      'Wähle einen Ordner, den die Desktop-App synchronisiert. Diese lädt die Markbit-Sicherungen hoch.',
  'Automatic Markbit backups': 'Automatische Markbit-Sicherungen',
  'Keep daily copies of your Markbit workspace.':
      'Bewahre tägliche Kopien deines Markbit-Arbeitsbereichs auf.',
  'Use one destination for automatic backups.':
      'Verwende einen Speicherort für automatische Sicherungen.',
  'Current backup folder: {path}': 'Aktueller Sicherungsordner: {path}',
  'Could not set the backup folder.':
      'Der Sicherungsordner konnte nicht festgelegt werden.',
  'Import pages from a Notion Markdown & CSV export (.zip).':
      'Importiere Seiten aus einem Notion-Export als Markdown & CSV (.zip).',
  'Import Evernote notes and attachments from .enex files.':
      'Importiere Evernote-Notizen und Anhänge aus .enex-Dateien.',
  'Bring in a vault with its links, images and tags.':
      'Importiere einen Vault mit seinen Links, Bildern und Tags.',
  'Import notebooks and tags from a Joplin .jex export.':
      'Importiere Notizbücher und Tags aus einem Joplin-Export (.jex).',
  'Bring Google Calendar into Markbit': 'Google Kalender in Markbit einbinden',
  'Google sign-in is coming soon. Until then, add your calendar with its secret iCal address.':
      'Die Google-Anmeldung kommt demnächst. Füge deinen Kalender bis dahin über seine geheime iCal-Adresse hinzu.',
  'Connect your Google Calendar account': 'Google-Kalender-Konto verbinden',
  'Connect with your OAuth client': 'Mit eigenem OAuth-Client verbinden',
  'Could not read your Google account email.':
      'Die E-Mail-Adresse deines Google-Kontos konnte nicht gelesen werden.',
  'Select the Google account already connected to Markbit.':
      'Wähle das Google-Konto aus, das bereits mit Markbit verbunden ist.',
  'Allow Google Calendar event access to push tasks.':
      'Erlaube den Zugriff auf Google-Kalendertermine, um Aufgaben zu übertragen.',
  'Your Microsoft account': 'Dein Microsoft-Konto',
  'Your iCloud account': 'Dein iCloud-Konto',
  'CalDAV account': 'CalDAV-Konto',
  'Choose calendars to show': 'Anzuzeigende Kalender auswählen',
  'Bring Outlook Calendar into Markbit':
      'Outlook-Kalender in Markbit einbinden',
  'Bring iCloud calendars into Markbit': 'iCloud-Kalender in Markbit einbinden',
  'Sync calendars over CalDAV': 'Kalender über CalDAV synchronisieren',
  'Sign in to Outlook.com or Microsoft 365 in your browser.':
      'Melde dich im Browser bei Outlook.com oder Microsoft 365 an.',
  'Create an app-specific password in your Apple Account, then enter it below.':
      'Erstelle in deinem Apple Account ein app-spezifisches Passwort und gib es unten ein.',
  'Enter your server’s CalDAV address and credentials.':
      'Gib die CalDAV-Adresse und die Zugangsdaten deines Servers ein.',
  'See calendar events alongside your dated tasks.':
      'Sieh Kalendertermine zusammen mit deinen datierten Aufgaben.',
  'Choose which calendars appear in Markbit.':
      'Wähle die Kalender aus, die in Markbit angezeigt werden.',
  'Keep a copy of synced events for offline viewing.':
      'Speichere synchronisierte Termine für die Offline-Anzeige.',
  'No calendars were found.': 'Es wurden keine Kalender gefunden.',
  'Microsoft sign-in is coming soon. Until then, add a published ICS link.':
      'Die Microsoft-Anmeldung kommt demnächst. Füge bis dahin einen veröffentlichten ICS-Link hinzu.',
  'Open Apple Account': 'Apple Account öffnen',
  'CalDAV server URL': 'CalDAV-Server-URL',
  'Enter a valid HTTPS CalDAV URL.':
      'Gib eine gültige HTTPS-Adresse für CalDAV ein.',
  'Apple Account email': 'E-Mail des Apple Accounts',
  'Username': 'Benutzername',
  'Enter a valid account username.': 'Gib einen gültigen Benutzernamen ein.',
  'App-specific password': 'App-spezifisches Passwort',
  'Enter a password.': 'Gib ein Passwort ein.',
  'Coming soon': 'Demnächst',
  'Sign-in coming soon': 'Anmeldung demnächst',
  'Connect your Microsoft account': 'Microsoft-Konto verbinden',
  'Connect account': 'Konto verbinden',
  'Adding your account…': 'Dein Konto wird hinzugefügt…',
  'Sign-in timed out.': 'Zeitüberschreitung bei der Anmeldung.',
  'Sign-in was declined.': 'Die Anmeldung wurde abgelehnt.',
  'Microsoft authorization failed. Connect your account again.':
      'Die Microsoft-Autorisierung ist fehlgeschlagen. Verbinde dein Konto erneut.',
  'Microsoft did not provide offline access.':
      'Microsoft hat keinen Offlinezugriff gewährt.',
  'Connect your Microsoft account again.':
      'Verbinde dein Microsoft-Konto erneut.',
  'Outlook Calendar could not sync.':
      'Der Outlook-Kalender konnte nicht synchronisiert werden.',
  'Enter a valid CalDAV server, username and password.':
      'Gib einen gültigen CalDAV-Server, Benutzernamen und ein Passwort ein.',
  'CalDAV discovery pointed to another server. Enter its HTTPS address directly.':
      'Die CalDAV-Erkennung verweist auf einen anderen Server. Gib dessen HTTPS-Adresse direkt ein.',
  'The CalDAV server rejected your credentials.':
      'Der CalDAV-Server hat deine Zugangsdaten abgelehnt.',
  'The CalDAV server could not sync.':
      'Der CalDAV-Server konnte nicht synchronisiert werden.',
  'The CalDAV server redirected too many times.':
      'Der CalDAV-Server hat zu oft weitergeleitet.',
  'Could not discover calendars on this CalDAV server.':
      'Auf diesem CalDAV-Server wurden keine Kalender gefunden.',
  'Connect your CalDAV account again.': 'Verbinde dein CalDAV-Konto erneut.',
  'Some account calendars could not sync.':
      'Einige Kalender des Kontos konnten nicht synchronisiert werden.',
  'Popular': 'Beliebt',
  'More providers': 'Weitere Anbieter',
  'Run locally': 'Lokal ausführen',
  'Get API key': 'API-Schlüssel abrufen',
  'Deployment name': 'Bereitstellungsname',
  'Enter the Azure deployment name.':
      'Gib den Namen der Azure-Bereitstellung ein.',
  'Enter an HTTPS Azure OpenAI URL ending in /openai/v1.':
      'Gib eine Azure-OpenAI-HTTPS-URL mit der Endung /openai/v1 ein.',
  'Use Sonar models with web search.': 'Verwende Sonar-Modelle mit Websuche.',
  'Use Cohere Command models.': 'Verwende Cohere-Command-Modelle.',
  'Use open models hosted by Cerebras.':
      'Verwende offene Modelle von Cerebras.',
  'Use open models hosted by SambaNova.':
      'Verwende offene Modelle von SambaNova.',
  'Use models served by DeepInfra.': 'Verwende Modelle von DeepInfra.',
  'Use models served by Novita AI.': 'Verwende Modelle von Novita AI.',
  'Use open models hosted by Hyperbolic.':
      'Verwende offene Modelle von Hyperbolic.',
  'Use models from Hugging Face Inference Providers.':
      'Verwende Modelle von Hugging Face Inference Providers.',
  'Use Kimi models from Moonshot AI.': 'Verwende Kimi-Modelle von Moonshot AI.',
  'Use Qwen through Alibaba Cloud Model Studio.':
      'Verwende Qwen über Alibaba Cloud Model Studio.',
  'Use GLM models from Z.ai.': 'Verwende GLM-Modelle von Z.ai.',
  'Use MiniMax chat models.': 'Verwende MiniMax-Chatmodelle.',
  'Use a model deployed to your Azure OpenAI resource.':
      'Verwende ein Modell aus deiner Azure-OpenAI-Ressource.',
  'Run Jan’s local API server.': 'Starte den lokalen API-Server von Jan.',
  'Run the vLLM OpenAI-compatible server.':
      'Starte den OpenAI-kompatiblen vLLM-Server.',
  'Connect to llama.cpp’s llama-server.':
      'Verbinde dich mit dem llama-server von llama.cpp.',
  'Run open models through LocalAI.': 'Führe offene Modelle mit LocalAI aus.',
  'Allow Google Calendar read access to connect.':
      'Erlaube den Lesezugriff auf Google Kalender, um dein Konto zu verbinden.',
};
