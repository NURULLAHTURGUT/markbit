const esIntegrations = <String, String>{
  'Integrations': 'Integraciones',
  'Google Calendar': 'Google Calendar',
  'Show Google events and optionally send dated tasks to a calendar.':
      'Muestra eventos de Google y, si quieres, envía tareas con fecha a un calendario.',
  'Connected': 'Conectado',
  'Connect': 'Conectar',
  'Disconnect': 'Desconectar',
  'OAuth client ID': 'ID de cliente de OAuth',
  'OAuth client secret (optional)': 'Secreto de cliente de OAuth (opcional)',
  'Set up Google desktop credentials':
      'Configurar credenciales de escritorio de Google',
  'Could not open the browser.': 'No se pudo abrir el navegador.',
  'Sync now': 'Sincronizar ahora',
  'Last synced {time}': 'Última sincronización {time}',
  'Visible calendars': 'Calendarios visibles',
  'Push tasks with due dates': 'Enviar tareas con fecha de vencimiento',
  'Markbit sends dated tasks to the selected calendar. Locked notes stay local.':
      'Markbit envía las tareas con fecha al calendario seleccionado. Las notas bloqueadas se quedan en el dispositivo.',
  'Destination calendar': 'Calendario de destino',
  'Off': 'Desactivado',
  'Calendar unavailable': 'Calendario no disponible',
  'Waiting for browser…': 'Esperando al navegador…',
  'Show events from a read-only calendar feed, including offline.':
      'Muestra eventos de un calendario de solo lectura, incluso sin conexión.',
  'Subscription options': 'Opciones de suscripción',
  'Save dated Markbit tasks as a calendar file.':
      'Guarda las tareas de Markbit con fecha en un archivo de calendario.',
  'Export tasks as .ics': 'Exportar tareas como .ics',
  'Calendar name': 'Nombre del calendario',
  'Enter a calendar name.': 'Introduce un nombre para el calendario.',
  'Calendar feed URL': 'URL del calendario',
  'Enter a valid calendar feed URL.': 'Introduce una URL de calendario válida.',
  'Calendar color': 'Color del calendario',
  'Could not export tasks.': 'No se pudieron exportar las tareas.',
  'Authorization received. You can return to Markbit.':
      'Se recibió la autorización. Puedes volver a Markbit.',
  'Authorization could not be completed. Return to Markbit.':
      'No se pudo completar la autorización. Vuelve a Markbit.',
  'Enter a Google OAuth client ID.':
      'Introduce un ID de cliente de OAuth de Google.',
  'Google authorization expired. Disconnect and connect again.':
      'La autorización de Google caducó. Desconecta y vuelve a conectar.',
  'Google authorization failed.': 'Falló la autorización de Google.',
  'Google did not provide offline access.':
      'Google no concedió acceso sin conexión.',
  'Connect Google Calendar first.': 'Conecta Google Calendar primero.',
  'Could not revoke Google access.': 'No se pudo revocar el acceso a Google.',
  'Google Calendar could not sync.': 'No se pudo sincronizar Google Calendar.',
  'Some Google calendars or tasks could not sync.':
      'No se pudieron sincronizar algunos calendarios de Google o algunas tareas.',
  'Could not read saved calendar data.':
      'No se pudieron leer los datos guardados del calendario.',
  'Could not sync the calendar feed.': 'No se pudo sincronizar el calendario.',
  'Month': 'Mes',
  'Week': 'Semana',
  'Agenda': 'Agenda',
  'Previous week': 'Semana anterior',
  'Next week': 'Semana siguiente',
  'Connect calendar': 'Conectar calendario',
  'Calendar options': 'Opciones del calendario',
  'Untitled event': 'Evento sin título',
  '+{n} more': '+{n} más',
  'All day': 'Todo el día',
  'Nothing scheduled this month.': 'No hay nada programado para este mes.',
  'Events': 'Eventos',
  'No events this day.': 'No hay eventos este día.',
  'Choose Light or Dark, or match your system setting.':
      'Elige Claro u Oscuro, o usa el ajuste del sistema.',
  'Used for selections, highlights, and controls.':
      'Se usa en selecciones, resaltados y controles.',
  'Connection': 'Conexión',
  "Connect calendars and services to Markbit.":
      "Conecta calendarios y servicios a Markbit.",
  "Search connections": "Buscar conexiones",
  "All categories": "Todas las categorías",
  "No matching connections.": "No hay conexiones que coincidan.",
  "Manage": "Gestionar",
  "Built in": "Integrado",
  "Built into Markbit": "Integrado en Markbit",
  "{connected} of {total} methods connected":
      "{connected} de {total} métodos conectados",
  "What you can do": "Qué puedes hacer",
  "Calendar file (.ics)": "Archivo de calendario (.ics)",
  "Download a calendar file": "Descarga un archivo de calendario",
  "Import dated tasks into another calendar.":
      "Importa tareas con fecha en otro calendario.",
  "Your account": "Tu cuenta",
  "Sync with Google Calendar": "Sincroniza con Google Calendar",
  "Secret iCal address": "Dirección secreta de iCal",
  "Subscribe to a read-only feed": "Suscríbete a un canal de solo lectura",
  "In Google Calendar, open Settings, select the calendar, then copy the Secret address in iCal format under Integrate calendar.":
      "En Google Calendar, abre Configuración, selecciona el calendario y copia la dirección secreta en formato iCal en Integrar el calendario.",
  "Apple iCloud Calendar": "Calendario de Apple iCloud",
  "Outlook Calendar": "Calendario de Outlook",
  "Public calendar link": "Enlace público del calendario",
  "Subscribe to a public iCloud calendar.":
      "Suscríbete a un calendario público de iCloud.",
  "In iCloud Calendar, open the sharing options for your calendar, enable Public Calendar, then copy the webcal link.":
      "En Calendario de iCloud, abre las opciones para compartir, activa Calendario público y copia el enlace webcal.",
  "Published ICS link": "Enlace ICS publicado",
  "Subscribe to a published Outlook calendar.":
      "Suscríbete a un calendario de Outlook publicado.",
  "In Outlook on the web, go to Settings → Calendar → Shared calendars. Publish your calendar and copy its ICS link.":
      "En Outlook en la web, ve a Configuración → Calendario → Calendarios compartidos. Publica tu calendario y copia su enlace ICS.",
  "Calendar feed": "Canal de calendario",
  "Any calendar (iCal / ICS feed)": "Cualquier calendario (canal iCal o ICS)",
  "Paste the calendar subscription URL from your calendar app.":
      "Pega la URL de suscripción de tu aplicación de calendario.",
  "Connect your Google account to sync calendars with Markbit.":
      "Conecta tu cuenta de Google para sincronizar calendarios con Markbit.",
  "See Google Calendar events alongside your tasks.":
      "Consulta los eventos de Google Calendar junto con tus tareas.",
  "Send dated tasks to a writable Google calendar.":
      "Envía tareas con fecha a un calendario de Google que puedas editar.",
  "Google sign-in requires your own OAuth client in this build.":
      "En esta versión, el acceso con Google requiere tu propio cliente OAuth.",
  "Use your own OAuth client": "Usa tu propio cliente OAuth",
  "Sign in with Google": "Iniciar sesión con Google",
  "Google account": "Cuenta de Google",
  "Add feed": "Añadir canal",
  "Subscriptions": "Suscripciones",
  "Connect a provider to use AI in your notes.":
      "Conecta un proveedor para usar IA en tus notas.",
  "No providers connected yet.": "Aún no hay proveedores conectados.",
  "Providers": "Proveedores",
  "Assistant settings": "Ajustes del asistente",
  "Custom (OpenAI-compatible)": "Personalizado (compatible con OpenAI)",
  "Use GPT models from OpenAI.": "Usa modelos GPT de OpenAI.",
  "Use Claude models from Anthropic.": "Usa modelos Claude de Anthropic.",
  "Access models from multiple providers with one account.":
      "Accede a modelos de varios proveedores con una sola cuenta.",
  "Use models hosted on GroqCloud.": "Usa modelos alojados en GroqCloud.",
  "Use Google Gemini models.": "Usa modelos Gemini de Google.",
  "Use DeepSeek chat and reasoning models.":
      "Usa modelos de chat y razonamiento de DeepSeek.",
  "Use models from Mistral AI.": "Usa modelos de Mistral AI.",
  "Use Grok models from xAI.": "Usa modelos Grok de xAI.",
  "Use open models hosted by Together AI.":
      "Usa modelos abiertos alojados por Together AI.",
  "Use models hosted by Fireworks AI.":
      "Usa modelos alojados por Fireworks AI.",
  "Use models served by NVIDIA NIM.": "Usa modelos servidos por NVIDIA NIM.",
  "Run Ollama models on your computer.":
      "Ejecuta modelos de Ollama en tu equipo.",
  "Use models hosted by Ollama Cloud.": "Usa modelos alojados en Ollama Cloud.",
  "Use models served by LM Studio on your computer.":
      "Usa modelos servidos por LM Studio en tu equipo.",
  "Connect to your own OpenAI-compatible server.":
      "Conecta tu propio servidor compatible con OpenAI.",
  "Sign in with OpenRouter": "Iniciar sesión con OpenRouter",
  "Authorize in your browser": "Autoriza en tu navegador",
  "Open OpenRouter in your browser to authorize Markbit.":
      "Abre OpenRouter en tu navegador para autorizar a Markbit.",
  "On this computer": "En este equipo",
  "Use a local server": "Usa un servidor local",
  "Custom endpoint": "Punto de conexión personalizado",
  "Enter your server URL and API key":
      "Introduce la URL de tu servidor y la clave API",
  "Connect with a provider key": "Conecta con una clave del proveedor",
  "Use this provider in the Markbit assistant.":
      "Usa este proveedor en el asistente de Markbit.",
  "Checking local server…": "Comprobando el servidor local…",
  "Not running": "Sin ejecutar",
  "Running · {count} models": "En ejecución · {count} modelos",
  "Check again": "Volver a comprobar",
  "Download {provider}": "Descargar {provider}",
  "1. Get your key": "1. Obtén tu clave",
  "2. Paste your API key": "2. Pega tu clave API",
  "API key (optional)": "Clave API (opcional)",
  "Model ID (optional)": "ID del modelo (opcional)",
  "Enter an API key.": "Introduce una clave API.",
  "Enter a valid HTTP or HTTPS base URL.":
      "Introduce una URL base HTTP o HTTPS válida.",
  "Provider connected.": "Proveedor conectado.",
  "Could not connect to the provider.": "No se pudo conectar con el proveedor.",
  "OpenRouter could not exchange the authorization code.":
      "OpenRouter no pudo canjear el código de autorización.",
  "OpenRouter did not return an API key.":
      "OpenRouter no devolvió una clave API.",
  "OpenRouter sign-in timed out.":
      "El inicio de sesión con OpenRouter agotó el tiempo de espera.",
  "OpenRouter could not verify the API key.":
      "OpenRouter no pudo verificar la clave API.",
  "Use": "Usar",
  "Provider disconnected.": "Proveedor desconectado.",
  'Connect calendars, bring in notes, and choose where backups are saved.':
      'Conecta calendarios, importa notas y elige dónde guardar las copias de seguridad.',
  'Calendars & meetings': 'Calendarios y reuniones',
  'All types': 'Todos los tipos',
  'Account sign-in': 'Inicio de sesión',
  'Feed': 'Suscripción',
  'and {n} more': 'y {n} más',
  'Show less': 'Mostrar menos',
  'Backup & storage': 'Copias y almacenamiento',
  'Developer connections': 'Conexiones para desarrolladores',
  'Connectors (MCP)': 'Conectores (MCP)',
  'Give the AI assistant access to tools from MCP servers.':
      'Da al asistente de IA acceso a las herramientas de servidores MCP.',
  'Outlook / Microsoft 365': 'Outlook / Microsoft 365',
  'Show events from Outlook.com and Microsoft 365 calendars.':
      'Muestra eventos de calendarios de Outlook.com y Microsoft 365.',
  'Show calendars from your Apple Account or a public iCloud link.':
      'Muestra calendarios de tu cuenta de Apple o de un enlace público de iCloud.',
  'Connect calendars from Fastmail, Nextcloud or another CalDAV server.':
      'Conecta calendarios de Fastmail, Nextcloud u otro servidor CalDAV.',
  'Choose folder': 'Elegir carpeta',
  'Local folder': 'Carpeta local',
  'Save automatic backups to a folder on this computer.':
      'Guarda copias automáticas en una carpeta de este equipo.',
  'Save automatic backups via the desktop app folder.':
      'Guarda copias automáticas a través de la carpeta de la aplicación de escritorio.',
  'Select a folder managed by the desktop sync app. The desktop app uploads Markbit’s backup files.':
      'Elige una carpeta administrada por la aplicación de sincronización. Esa aplicación sube las copias de Markbit.',
  'Automatic Markbit backups': 'Copias automáticas de Markbit',
  'Keep daily copies of your Markbit workspace.':
      'Conserva copias diarias de tu espacio de trabajo de Markbit.',
  'Use one destination for automatic backups.':
      'Usa un único destino para las copias automáticas.',
  'Current backup folder: {path}': 'Carpeta de copias actual: {path}',
  'Could not set the backup folder.':
      'No se pudo configurar la carpeta de copias.',
  'Import pages from a Notion Markdown & CSV export (.zip).':
      'Importa páginas desde una exportación Markdown y CSV de Notion (.zip).',
  'Import Evernote notes and attachments from .enex files.':
      'Importa notas y archivos adjuntos de Evernote desde archivos .enex.',
  'Bring in a vault with its links, images and tags.':
      'Importa una bóveda con sus enlaces, imágenes y etiquetas.',
  'Import notebooks and tags from a Joplin .jex export.':
      'Importa cuadernos y etiquetas desde una exportación .jex de Joplin.',
  'Bring Google Calendar into Markbit': 'Conecta Google Calendar con Markbit',
  'Google sign-in is coming soon. Until then, add your calendar with its secret iCal address.':
      'El inicio de sesión con Google llegará próximamente. Mientras tanto, añade tu calendario con su dirección secreta de iCal.',
  'Connect your Google Calendar account':
      'Conecta tu cuenta de Google Calendar',
  'Connect with your OAuth client': 'Conecta con tu cliente de OAuth',
  'Could not read your Google account email.':
      'No se pudo leer el correo de tu cuenta de Google.',
  'Select the Google account already connected to Markbit.':
      'Selecciona la cuenta de Google que ya está conectada a Markbit.',
  'Allow Google Calendar event access to push tasks.':
      'Permite el acceso a los eventos de Google Calendar para enviar tareas.',
  'Your Microsoft account': 'Tu cuenta de Microsoft',
  'Your iCloud account': 'Tu cuenta de iCloud',
  'CalDAV account': 'Cuenta CalDAV',
  'Choose calendars to show': 'Elige qué calendarios mostrar',
  'Bring Outlook Calendar into Markbit':
      'Conecta el calendario de Outlook con Markbit',
  'Bring iCloud calendars into Markbit':
      'Conecta los calendarios de iCloud con Markbit',
  'Sync calendars over CalDAV': 'Sincroniza calendarios mediante CalDAV',
  'Sign in to Outlook.com or Microsoft 365 in your browser.':
      'Inicia sesión en Outlook.com o Microsoft 365 desde tu navegador.',
  'Create an app-specific password in your Apple Account, then enter it below.':
      'Crea una contraseña específica para apps en tu cuenta de Apple e introdúcela aquí.',
  'Enter your server’s CalDAV address and credentials.':
      'Introduce la dirección CalDAV de tu servidor y tus credenciales.',
  'See calendar events alongside your dated tasks.':
      'Consulta eventos del calendario junto a tus tareas con fecha.',
  'Choose which calendars appear in Markbit.':
      'Elige los calendarios que aparecen en Markbit.',
  'Keep a copy of synced events for offline viewing.':
      'Conserva una copia de los eventos sincronizados para consultarlos sin conexión.',
  'No calendars were found.': 'No se encontraron calendarios.',
  'Microsoft sign-in is coming soon. Until then, add a published ICS link.':
      'El inicio de sesión con Microsoft llegará próximamente. Mientras tanto, añade un enlace ICS publicado.',
  'Open Apple Account': 'Abrir cuenta de Apple',
  'CalDAV server URL': 'URL del servidor CalDAV',
  'Enter a valid HTTPS CalDAV URL.':
      'Introduce una URL HTTPS válida de CalDAV.',
  'Apple Account email': 'Correo de la cuenta de Apple',
  'Username': 'Nombre de usuario',
  'Enter a valid account username.': 'Introduce un nombre de usuario válido.',
  'App-specific password': 'Contraseña específica para apps',
  'Enter a password.': 'Introduce una contraseña.',
  'Coming soon': 'Próximamente',
  'Sign-in coming soon': 'Inicio de sesión próximamente',
  'Connect your Microsoft account': 'Conecta tu cuenta de Microsoft',
  'Connect account': 'Conectar cuenta',
  'Adding your account…': 'Añadiendo tu cuenta…',
  'Sign-in timed out.': 'Se agotó el tiempo de espera del inicio de sesión.',
  'Sign-in was declined.': 'Se rechazó el inicio de sesión.',
  'Microsoft authorization failed. Connect your account again.':
      'Falló la autorización de Microsoft. Vuelve a conectar tu cuenta.',
  'Microsoft did not provide offline access.':
      'Microsoft no concedió acceso sin conexión.',
  'Connect your Microsoft account again.':
      'Vuelve a conectar tu cuenta de Microsoft.',
  'Outlook Calendar could not sync.':
      'No se pudo sincronizar el calendario de Outlook.',
  'Enter a valid CalDAV server, username and password.':
      'Introduce un servidor CalDAV, un usuario y una contraseña válidos.',
  'CalDAV discovery pointed to another server. Enter its HTTPS address directly.':
      'CalDAV apunta a otro servidor. Introduce directamente su dirección HTTPS.',
  'The CalDAV server rejected your credentials.':
      'El servidor CalDAV rechazó tus credenciales.',
  'The CalDAV server could not sync.':
      'No se pudo sincronizar con el servidor CalDAV.',
  'The CalDAV server redirected too many times.':
      'El servidor CalDAV realizó demasiadas redirecciones.',
  'Could not discover calendars on this CalDAV server.':
      'No se pudieron encontrar calendarios en este servidor CalDAV.',
  'Connect your CalDAV account again.': 'Vuelve a conectar tu cuenta CalDAV.',
  'Some account calendars could not sync.':
      'No se pudieron sincronizar algunos calendarios de la cuenta.',
  'Popular': 'Populares',
  'More providers': 'Más proveedores',
  'Run locally': 'Ejecutar en local',
  'Get API key': 'Obtener clave de API',
  'Deployment name': 'Nombre de implementación',
  'Enter the Azure deployment name.':
      'Introduce el nombre de la implementación de Azure.',
  'Enter an HTTPS Azure OpenAI URL ending in /openai/v1.':
      'Introduce una URL HTTPS de Azure OpenAI que termine en /openai/v1.',
  'Use Sonar models with web search.': 'Usa modelos Sonar con búsqueda web.',
  'Use Cohere Command models.': 'Usa los modelos Command de Cohere.',
  'Use open models hosted by Cerebras.':
      'Usa modelos abiertos alojados en Cerebras.',
  'Use open models hosted by SambaNova.':
      'Usa modelos abiertos alojados en SambaNova.',
  'Use models served by DeepInfra.': 'Usa los modelos de DeepInfra.',
  'Use models served by Novita AI.': 'Usa los modelos de Novita AI.',
  'Use open models hosted by Hyperbolic.':
      'Usa modelos abiertos alojados en Hyperbolic.',
  'Use models from Hugging Face Inference Providers.':
      'Usa modelos de Hugging Face Inference Providers.',
  'Use Kimi models from Moonshot AI.': 'Usa los modelos Kimi de Moonshot AI.',
  'Use Qwen through Alibaba Cloud Model Studio.':
      'Usa Qwen a través de Alibaba Cloud Model Studio.',
  'Use GLM models from Z.ai.': 'Usa los modelos GLM de Z.ai.',
  'Use MiniMax chat models.': 'Usa modelos de chat de MiniMax.',
  'Use a model deployed to your Azure OpenAI resource.':
      'Usa un modelo implementado en tu recurso de Azure OpenAI.',
  'Run Jan’s local API server.': 'Ejecuta el servidor de API local de Jan.',
  'Run the vLLM OpenAI-compatible server.':
      'Ejecuta el servidor vLLM compatible con OpenAI.',
  'Connect to llama.cpp’s llama-server.':
      'Conéctate al llama-server de llama.cpp.',
  'Run open models through LocalAI.':
      'Ejecuta modelos abiertos mediante LocalAI.',
  'Allow Google Calendar read access to connect.':
      'Permite el acceso de lectura a Google Calendar para conectar tu cuenta.',
};
