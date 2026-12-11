// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../core/l10n/app_strings.dart';

String mcpText(BuildContext context, String key, [Map<String, Object>? args]) {
  final entry = _strings[key];
  final language =
      (Localizations.of<AppStrings>(context, AppStrings) ?? AppStrings.current)
          .locale
          .languageCode;
  var text =
      switch (language) {
        'tr' => entry?.$1,
        'de' => entry?.$2,
        'es' => entry?.$3,
        // The other languages carry these strings in their main table, apart
        // from the few words that mean something else elsewhere in the app.
        _ => _overrides[language]?[key],
      } ??
      context.tr(key, args);
  if (args != null && entry != null) {
    for (final part in args.entries) {
      text = text.replaceAll('{${part.key}}', part.value.toString());
    }
  }
  return text;
}

/// The English keys of the connector strings, so tests can check that
/// every language translates them.
@visibleForTesting
Iterable<String> get mcpStringKeys => _strings.keys;

/// Connector wording for languages whose main table uses the same English
/// key differently: "Connectors" is also the canvas line family, and
/// "Completed" is also a note status with another grammatical gender.
const _overrides = <String, Map<String, String>>{
  'pt': {'Completed': 'Concluído'},
  'it': {'Completed': 'Completato'},
  'ru': {'Connectors': 'Коннекторы', 'Completed': 'Завершено'},
  'zh': {'Connectors': '连接器'},
  'ko': {'Connectors': '커넥터'},
};

const _strings = <String, (String, String, String)>{
  'Connectors': ('Bağlayıcılar', 'Konnektoren', 'Conectores'),
  'Let the AI assistant use tools from your connected services.': (
    'Yapay zekâ asistanının bağlı hizmetlerdeki araçları kullanmasını sağlayın.',
    'Der KI-Assistent kann Werkzeuge verbundener Dienste verwenden.',
    'Permite que el asistente de IA use herramientas de servicios conectados.',
  ),
  'Project management': (
    'Proje yönetimi',
    'Projektmanagement',
    'Gestión de proyectos',
  ),
  'Docs & knowledge': (
    'Belgeler ve bilgi',
    'Dokumentation und Wissen',
    'Documentación y conocimiento',
  ),
  'Developer tools': (
    'Geliştirici araçları',
    'Entwicklerwerkzeuge',
    'Herramientas para desarrolladores',
  ),
  'Design': ('Tasarım', 'Design', 'Diseño'),
  'Payments & finance': (
    'Ödemeler ve finans',
    'Zahlungen und Finanzen',
    'Pagos y finanzas',
  ),
  'Data': ('Veri', 'Daten', 'Datos'),
  'Other': ('Diğer', 'Weitere', 'Otros'),
  'No connectors yet': (
    'Henüz bağlı hizmet yok',
    'Noch keine Konnektoren',
    'Aún no hay conectores',
  ),
  'Add custom connector': (
    'Özel bağlayıcı ekle',
    'Eigenen Konnektor hinzufügen',
    'Añadir conector personalizado',
  ),
  'Use your own Streamable HTTP server': (
    'Kendi Streamable HTTP sunucunuzu kullanın',
    'Eigenen Streamable-HTTP-Server verwenden',
    'Usa tu propio servidor Streamable HTTP',
  ),
  'Auto-run read-only tools': (
    'Salt okunur araçları otomatik çalıştır',
    'Schreibgeschützte Werkzeuge automatisch ausführen',
    'Ejecutar automáticamente herramientas de solo lectura',
  ),
  'Applies to tools the connector marks as read-only.': (
    'Bağlayıcının salt okunur olarak işaretlediği araçlar için geçerlidir.',
    'Gilt für Werkzeuge, die der Konnektor als schreibgeschützt kennzeichnet.',
    'Se aplica a las herramientas que el conector marca como de solo lectura.',
  ),
  'MCP server URL': (
    'MCP sunucu adresi',
    'MCP-Server-URL',
    'URL del servidor MCP',
  ),
  'Bearer token or API key (optional)': (
    'Erişim belirteci veya API anahtarı (isteğe bağlı)',
    'Bearer-Token oder API-Schlüssel (optional)',
    'Token de acceso o clave de API (opcional)',
  ),
  'Use a personal access token': (
    'Kişisel erişim belirteci kullan',
    'Persönlichen Zugriffstoken verwenden',
    'Usar un token de acceso personal',
  ),
  'What it can do': (
    'Neler yapabilir',
    'Verfügbare Werkzeuge',
    'Qué puede hacer',
  ),
  'Connect to see available tools.': (
    'Kullanılabilir araçları görmek için bağlanın.',
    'Verbinden, um verfügbare Werkzeuge anzuzeigen.',
    'Conecta para ver las herramientas disponibles.',
  ),
  'This connector exposes no tools.': (
    'Bu bağlayıcı araç sunmuyor.',
    'Dieser Konnektor stellt keine Werkzeuge bereit.',
    'Este conector no ofrece herramientas.',
  ),
  'Sign in through your browser to connect.': (
    'Bağlanmak için tarayıcınızda oturum açın.',
    'Zur Verbindung im Browser anmelden.',
    'Inicia sesión en el navegador para conectar.',
  ),
  'This connector works without an account.': (
    'Bu bağlayıcı için hesap gerekmiyor.',
    'Dieser Konnektor funktioniert ohne Konto.',
    'Este conector funciona sin una cuenta.',
  ),
  'Waiting for connector…': (
    'Bağlayıcı bekleniyor…',
    'Warten auf Konnektor…',
    'Esperando al conector…',
  ),
  'Finish signing in in your browser.': (
    'Tarayıcınızda oturum açmayı tamamlayın.',
    'Anmeldung im Browser abschließen.',
    'Completa el inicio de sesión en el navegador.',
  ),
  'Could not load connector settings.': (
    'Bağlayıcı ayarları yüklenemedi.',
    'Konnektoreinstellungen konnten nicht geladen werden.',
    'No se pudo cargar la configuración de conectores.',
  ),
  'Could not save connector settings.': (
    'Bağlayıcı ayarları kaydedilemedi.',
    'Konnektoreinstellungen konnten nicht gespeichert werden.',
    'No se pudo guardar la configuración de conectores.',
  ),
  'Could not reach the connector.': (
    'Bağlayıcıya ulaşılamadı.',
    'Der Konnektor war nicht erreichbar.',
    'No se pudo contactar con el conector.',
  ),
  'Remove always-allow': (
    'Kalıcı izni kaldır',
    'Dauerhafte Erlaubnis entfernen',
    'Quitar el permiso permanente',
  ),
  'Always allowed': ('Her zaman izinli', 'Immer erlaubt', 'Siempre permitido'),
  'Read-only': ('Salt okunur', 'Schreibgeschützt', 'Solo lectura'),
  'Allow once': ('Bir kez izin ver', 'Einmal erlauben', 'Permitir una vez'),
  'Always allow for this tool': (
    'Bu araca her zaman izin ver',
    'Dieses Werkzeug immer erlauben',
    'Permitir siempre esta herramienta',
  ),
  'Deny': ('Reddet', 'Ablehnen', 'Denegar'),
  'Arguments': ('Argümanlar', 'Argumente', 'Argumentos'),
  'Result': ('Sonuç', 'Ergebnis', 'Resultado'),
  'This tool sends the shown arguments to {host}.': (
    'Bu araç, gösterilen argümanları {host} adresine gönderir.',
    'Dieses Werkzeug sendet die angezeigten Argumente an {host}.',
    'Esta herramienta envía los argumentos mostrados a {host}.',
  ),
  'Awaiting approval': (
    'Onay bekleniyor',
    'Bestätigung ausstehend',
    'Pendiente de aprobación',
  ),
  'Running': ('Çalışıyor', 'Wird ausgeführt', 'En ejecución'),
  'Completed': ('Tamamlandı', 'Abgeschlossen', 'Completado'),
  'Failed': ('Başarısız', 'Fehlgeschlagen', 'Error'),
  'Denied': ('Reddedildi', 'Abgelehnt', 'Denegado'),
  'Cancelled': ('İptal edildi', 'Abgebrochen', 'Cancelado'),
  'Use an HTTPS URL or a local loopback HTTP URL.': (
    'HTTPS adresi veya yerel bir HTTP loopback adresi kullanın.',
    'Eine HTTPS-URL oder eine lokale HTTP-Loopback-URL verwenden.',
    'Usa una URL HTTPS o una URL HTTP de bucle local.',
  ),
  'This server only allows approved apps. Try a personal access token if the server supports one.': (
    'Bu sunucu yalnızca onaylı uygulamalara izin veriyor. Destekleniyorsa kişisel erişim belirteci kullanın.',
    'Dieser Server akzeptiert nur zugelassene Apps. Verwende einen persönlichen Zugriffstoken, falls unterstützt.',
    'Este servidor solo permite aplicaciones aprobadas. Prueba un token de acceso personal si el servidor lo admite.',
  ),
  'OAuth discovery failed. Check the connector URL or try a personal access token.': (
    'OAuth keşfi başarısız oldu. Bağlayıcı adresini kontrol edin veya kişisel erişim belirteci kullanın.',
    'OAuth-Erkennung fehlgeschlagen. Prüfe die Konnektor-URL oder versuche einen persönlichen Zugriffstoken.',
    'Falló el descubrimiento de OAuth. Comprueba la URL del conector o prueba un token de acceso personal.',
  ),
  'The authorization server does not advertise PKCE S256.': (
    'Yetkilendirme sunucusu PKCE S256 desteği bildirmiyor.',
    'Der Autorisierungsserver weist PKCE S256 nicht aus.',
    'El servidor de autorización no anuncia compatibilidad con PKCE S256.',
  ),
  'The authorization server must use HTTPS.': (
    'Yetkilendirme sunucusu HTTPS kullanmalıdır.',
    'Der Autorisierungsserver muss HTTPS verwenden.',
    'El servidor de autorización debe usar HTTPS.',
  ),
  'The authorization server could not register Markbit. Try again later.': (
    'Yetkilendirme sunucusu Markbit’i kaydedemedi. Daha sonra tekrar deneyin.',
    'Der Autorisierungsserver konnte Markbit nicht registrieren. Versuche es später erneut.',
    'El servidor de autorización no pudo registrar Markbit. Inténtalo más tarde.',
  ),
  'Could not open the browser for connector sign-in.': (
    'Bağlayıcı oturumu için tarayıcı açılamadı.',
    'Der Browser für die Anmeldung konnte nicht geöffnet werden.',
    'No se pudo abrir el navegador para iniciar sesión.',
  ),
  'Connector sign-in timed out.': (
    'Bağlayıcı oturumu zaman aşımına uğradı.',
    'Zeitlimit für die Anmeldung erreicht.',
    'Se agotó el tiempo de inicio de sesión.',
  ),
  'Connector sign-in was cancelled.': (
    'Bağlayıcı oturumu iptal edildi.',
    'Die Anmeldung wurde abgebrochen.',
    'Se canceló el inicio de sesión.',
  ),
  'The authorization server rejected the token request. Sign in again.': (
    'Yetkilendirme sunucusu belirteç isteğini reddetti. Yeniden oturum açın.',
    'Der Autorisierungsserver hat die Token-Anfrage abgelehnt. Melde dich erneut an.',
    'El servidor de autorización rechazó la solicitud de token. Vuelve a iniciar sesión.',
  ),
  'Your connector session expired. Disconnect and sign in again.': (
    'Bağlayıcı oturumunuz sona erdi. Bağlantıyı kesip tekrar oturum açın.',
    'Deine Konnektorsitzung ist abgelaufen. Trenne die Verbindung und melde dich erneut an.',
    'La sesión del conector caducó. Desconecta y vuelve a iniciar sesión.',
  ),
  'This connector tool is no longer enabled.': (
    'Bu bağlayıcı aracı artık etkin değil.',
    'Dieses Konnektorwerkzeug ist nicht mehr aktiviert.',
    'Esta herramienta del conector ya no está habilitada.',
  ),
  'This connector requires authorization.': (
    'Bu bağlayıcı yetkilendirme gerektiriyor.',
    'Dieser Konnektor erfordert eine Autorisierung.',
    'Este conector requiere autorización.',
  ),
  'The connector denied access.': (
    'Bağlayıcı erişimi reddetti.',
    'Der Konnektor hat den Zugriff verweigert.',
    'El conector denegó el acceso.',
  ),
  'The tool arguments or response are invalid.': (
    'Araç argümanları veya yanıtı geçersiz.',
    'Die Werkzeugargumente oder die Antwort sind ungültig.',
    'Los argumentos o la respuesta de la herramienta no son válidos.',
  ),
  'The connector did not respond in time.': (
    'Bağlayıcı zamanında yanıt vermedi.',
    'Der Konnektor hat nicht rechtzeitig geantwortet.',
    'El conector no respondió a tiempo.',
  ),
  'Could not run the connector tool.': (
    'Bağlayıcı aracı çalıştırılamadı.',
    'Das Konnektorwerkzeug konnte nicht ausgeführt werden.',
    'No se pudo ejecutar la herramienta del conector.',
  ),
  'Issues and projects': (
    'Sorunlar ve projeler',
    'Tickets und Projekte',
    'Incidencias y proyectos',
  ),
  'Tasks and workspaces': (
    'Görevler ve çalışma alanları',
    'Aufgaben und Arbeitsbereiche',
    'Tareas y espacios de trabajo',
  ),
  'Boards and work items': (
    'Panolar ve iş kalemleri',
    'Boards und Arbeitselemente',
    'Tableros y elementos de trabajo',
  ),
  'Tasks and project lists': (
    'Görevler ve proje listeleri',
    'Aufgaben und Projektlisten',
    'Tareas y listas de proyectos',
  ),
  'Pages and databases': (
    'Sayfalar ve veritabanları',
    'Seiten und Datenbanken',
    'Páginas y bases de datos',
  ),
  'Files and folders': (
    'Dosyalar ve klasörler',
    'Dateien und Ordner',
    'Archivos y carpetas',
  ),
  'Documentation for public repositories': (
    'Herkese açık depo belgeleri',
    'Dokumentation öffentlicher Repositorys',
    'Documentación de repositorios públicos',
  ),
  'Library documentation and examples': (
    'Kütüphane belgeleri ve örnekler',
    'Bibliotheksdokumentation und Beispiele',
    'Documentación y ejemplos de bibliotecas',
  ),
  'Microsoft documentation and code samples': (
    'Microsoft belgeleri ve kod örnekleri',
    'Microsoft-Dokumentation und Codebeispiele',
    'Documentación y ejemplos de código de Microsoft',
  ),
  'AWS documentation and guidance': (
    'AWS belgeleri ve kılavuzları',
    'AWS-Dokumentation und Anleitungen',
    'Documentación y guías de AWS',
  ),
  'Cloudflare developer documentation': (
    'Cloudflare geliştirici belgeleri',
    'Cloudflare-Entwicklerdokumentation',
    'Documentación para desarrolladores de Cloudflare',
  ),
  'Content and datasets': (
    'İçerik ve veri kümeleri',
    'Inhalte und Datensätze',
    'Contenido y conjuntos de datos',
  ),
  'Errors and stack traces': (
    'Hatalar ve yığın izleri',
    'Fehler und Stacktraces',
    'Errores y trazas de pila',
  ),
  'Issues and merge requests': (
    'Sorunlar ve birleştirme istekleri',
    'Tickets und Merge Requests',
    'Incidencias y solicitudes de fusión',
  ),
  'Projects and deployments': (
    'Projeler ve dağıtımlar',
    'Projekte und Deployments',
    'Proyectos y despliegues',
  ),
  'Sites and deployments': (
    'Siteler ve dağıtımlar',
    'Websites und Deployments',
    'Sitios y despliegues',
  ),
  'Builds and pipelines': (
    'Derlemeler ve işlem hatları',
    'Builds und Pipelines',
    'Compilaciones y canalizaciones',
  ),
  'Browser and device testing': (
    'Tarayıcı ve cihaz testleri',
    'Browser- und Gerätetests',
    'Pruebas de navegadores y dispositivos',
  ),
  'Test runs and failures': (
    'Test çalıştırmaları ve hataları',
    'Testläufe und Fehler',
    'Ejecuciones y fallos de pruebas',
  ),
  'Bug reports and recordings': (
    'Hata raporları ve kayıtlar',
    'Fehlerberichte und Aufzeichnungen',
    'Informes de errores y grabaciones',
  ),
  'API collections and workspaces': (
    'API koleksiyonları ve çalışma alanları',
    'API-Sammlungen und Arbeitsbereiche',
    'Colecciones de API y espacios de trabajo',
  ),
  'Services and deployments': (
    'Hizmetler ve dağıtımlar',
    'Dienste und Deployments',
    'Servicios y despliegues',
  ),
  'Astro documentation': (
    'Astro belgeleri',
    'Astro-Dokumentation',
    'Documentación de Astro',
  ),
  'Svelte and SvelteKit documentation': (
    'Svelte ve SvelteKit belgeleri',
    'Svelte- und SvelteKit-Dokumentation',
    'Documentación de Svelte y SvelteKit',
  ),
  'Nuxt framework documentation': (
    'Nuxt çerçeve belgeleri',
    'Nuxt-Framework-Dokumentation',
    'Documentación del framework Nuxt',
  ),
  'Workers resources and bindings': (
    'Workers kaynakları ve bağlantıları',
    'Workers-Ressourcen und Bindings',
    'Recursos y enlaces de Workers',
  ),
  'Workers build information': (
    'Workers derleme bilgileri',
    'Workers-Buildinformationen',
    'Información de compilación de Workers',
  ),
  'Workers logs and observability': (
    'Workers günlükleri ve gözlemlenebilirlik',
    'Workers-Protokolle und Observability',
    'Registros y observabilidad de Workers',
  ),
  'Dashboards and observability': (
    'Panolar ve gözlemlenebilirlik',
    'Dashboards und Observability',
    'Paneles y observabilidad',
  ),
  'Designs and brand assets': (
    'Tasarımlar ve marka varlıkları',
    'Designs und Markenmaterialien',
    'Diseños y recursos de marca',
  ),
  'Boards and visual collaboration': (
    'Panolar ve görsel iş birliği',
    'Boards und visuelle Zusammenarbeit',
    'Tableros y colaboración visual',
  ),
  'Site content and collections': (
    'Site içerikleri ve koleksiyonlar',
    'Website-Inhalte und Sammlungen',
    'Contenido web y colecciones',
  ),
  'Site design and content': (
    'Site tasarımı ve içerikleri',
    'Webdesign und Inhalte',
    'Diseño web y contenido',
  ),
  'Sites and business content': (
    'Siteler ve işletme içerikleri',
    'Websites und Geschäftsinhalte',
    'Sitios y contenido empresarial',
  ),
  'UI components and examples': (
    'Arayüz bileşenleri ve örnekler',
    'UI-Komponenten und Beispiele',
    'Componentes de interfaz y ejemplos',
  ),
  'Payments, invoices and customers': (
    'Ödemeler, faturalar ve müşteriler',
    'Zahlungen, Rechnungen und Kunden',
    'Pagos, facturas y clientes',
  ),
  'Payments and invoices': (
    'Ödemeler ve faturalar',
    'Zahlungen und Rechnungen',
    'Pagos y facturas',
  ),
  'Orders and business data': (
    'Siparişler ve işletme verileri',
    'Bestellungen und Geschäftsdaten',
    'Pedidos y datos empresariales',
  ),
  'Projects and PostgreSQL databases': (
    'Projeler ve PostgreSQL veritabanları',
    'Projekte und PostgreSQL-Datenbanken',
    'Proyectos y bases de datos PostgreSQL',
  ),
  'PostgreSQL projects and branches': (
    'PostgreSQL projeleri ve dalları',
    'PostgreSQL-Projekte und Branches',
    'Proyectos y ramas de PostgreSQL',
  ),
  'Prisma Postgres projects': (
    'Prisma Postgres projeleri',
    'Prisma-Postgres-Projekte',
    'Proyectos de Prisma Postgres',
  ),
  'Public models, datasets and Spaces': (
    'Herkese açık modeller, veri kümeleri ve Spaces',
    'Öffentliche Modelle, Datensätze und Spaces',
    'Modelos, conjuntos de datos y Spaces públicos',
  ),
  'Web search and code context': (
    'Web araması ve kod bağlamı',
    'Websuche und Codekontext',
    'Búsqueda web y contexto de código',
  ),
  'Search and extract public web content': (
    'Herkese açık web içeriğini arayın ve çıkarın',
    'Öffentliche Webinhalte suchen und extrahieren',
    'Busca y extrae contenido web público',
  ),
  'Internet traffic and network trends': (
    'İnternet trafiği ve ağ eğilimleri',
    'Internetverkehr und Netzwerktrends',
    'Tráfico de Internet y tendencias de red',
  ),
  'Support conversations and articles': (
    'Destek görüşmeleri ve makaleler',
    'Supportgespräche und Artikel',
    'Conversaciones de soporte y artículos',
  ),
  'Workflow scenarios and automation': (
    'İş akışı senaryoları ve otomasyon',
    'Workflow-Szenarien und Automatisierung',
    'Escenarios de flujo de trabajo y automatización',
  ),
  '{n} tools': ('{n} araç', '{n} Werkzeuge', '{n} herramientas'),
  'Manage connectors': (
    'Bağlayıcıları yönet',
    'Konnektoren verwalten',
    'Gestionar conectores',
  ),
  'Use in this message': (
    'Bu mesajda kullan',
    'In dieser Nachricht verwenden',
    'Usar en este mensaje',
  ),
  'Connected: {names}': (
    'Bağlı: {names}',
    'Verbunden: {names}',
    'Conectado: {names}',
  ),
  'Connectors and notes': (
    'Bağlayıcılar ve notlar',
    'Konnektoren und Notizen',
    'Conectores y notas',
  ),
  'Ask about this note. @ adds a note or connector, / runs a command': (
    'Bu not hakkında sor. @ not ya da bağlayıcı ekler, / komut çalıştırır',
    'Frage zu dieser Notiz. @ fügt eine Notiz oder einen Konnektor hinzu, / führt einen Befehl aus',
    'Pregunta sobre esta nota. @ añade una nota o un conector, / ejecuta un comando',
  ),
};
