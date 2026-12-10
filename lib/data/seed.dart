import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/l10n/app_strings.dart';
import '../core/theme/app_palette.dart';
import '../core/util/ids.dart';
import 'models/library_models.dart';
import 'models/note.dart';
import 'repository/library_repository.dart';

/// Loads the library and, on first launch, fills it with a starter set so the
/// app never opens onto an empty screen.
Future<LibrarySnapshot> loadOrSeed(LibraryRepository repo) async {
  final snap = await repo.load();
  final hasInbox = snap.notebooks.any((n) => n.isInbox);
  if (!snap.isFresh && hasInbox) return snap;

  final inbox = Notebook(id: newId(), name: 'General', isInbox: true);
  final work = Notebook(id: newId(), name: 'Work');
  final projects = Notebook(id: newId(), name: 'Projects', parentId: work.id);

  Tag tag(String name, int i) => Tag(
    id: newId(),
    name: name,
    colorValue: AppPalette.tagColors[i].toARGB32(),
  );
  final tWork = tag('work', 0);
  final tPersonal = tag('personal', 1);
  final tBug = tag('bug', 2);
  final tResearch = tag('research', 3);

  final notebooks = snap.isFresh
      ? [inbox, work, projects]
      : [inbox, ...snap.notebooks];
  final tags = snap.isFresh ? [tWork, tPersonal, tBug, tResearch] : snap.tags;
  final templates = snap.isFresh ? _templates() : snap.templates;

  var minutes = 0;
  Note note({
    required String title,
    required String body,
    String? notebookId,
    NoteStatus status = NoteStatus.none,
    List<String> tagIds = const [],
    bool pinned = false,
    bool starred = false,
    NoteKind kind = NoteKind.markdown,
    String? language,
    String? coverImage,
  }) {
    minutes += 47;
    final t = DateTime.now().subtract(Duration(minutes: minutes));
    return Note(
      id: newId(),
      title: title,
      body: body,
      notebookId: notebookId ?? inbox.id,
      status: status,
      tagIds: tagIds,
      pinned: pinned,
      starred: starred,
      kind: kind,
      language: language,
      coverImage: coverImage,
      createdAt: t,
      updatedAt: t,
    );
  }

  final welcome =
      _welcome[AppStrings.current.locale.languageCode] ?? _welcome['en']!;
  final notes = snap.isFresh
      ? <Note>[
          note(
            title: welcome.title,
            pinned: true,
            starred: true,
            body: welcome.body,
            coverImage: await _welcomeCover(),
          ),
          note(
            title: 'Note list scrolling stutters with 3k notes',
            notebookId: projects.id,
            status: NoteStatus.active,
            tagIds: [tWork.id, tBug.id],
            body: _bugNote,
          ),
          note(
            title: 'Fibonacci in three languages',
            notebookId: work.id,
            status: NoteStatus.onHold,
            tagIds: [tResearch.id],
            body: _fibNote,
          ),
          note(
            title: 'quick_sort.py',
            kind: NoteKind.code,
            language: 'python',
            tagIds: [tPersonal.id],
            body: _quickSort,
          ),
        ]
      : const <Note>[];

  for (final n in notes) {
    await repo.saveNote(n);
  }
  await repo.saveMeta(notebooks: notebooks, tags: tags, templates: templates);

  return LibrarySnapshot(
    notes: [...snap.notes, ...notes],
    notebooks: notebooks,
    tags: tags,
    templates: templates,
    isFresh: false,
  );
}

List<NoteTemplate> _templates() => [
  NoteTemplate(
    id: newId(),
    name: 'Bug report',
    title: 'Bug: ',
    body:
        '## Summary\n\n## Steps to reproduce\n\n1. \n2. \n\n## Expected\n\n## Actual\n\n## Checklist\n\n- [ ] Reproduce\n- [ ] Find root cause\n- [ ] Fix\n- [ ] Add regression test\n',
  ),
  NoteTemplate(
    id: newId(),
    name: 'Meeting notes',
    title: 'Meeting \u2014 ',
    body:
        '## Attendees\n\n## Agenda\n\n## Notes\n\n## Action items\n\n- [ ] \n',
  ),
  NoteTemplate(
    id: newId(),
    name: 'Code experiment',
    title: 'Experiment: ',
    body:
        '## Idea\n\n## Try it\n\n```python\nprint("hello")\n```\n\n## Result\n',
  ),
  NoteTemplate(
    id: newId(),
    name: 'Daily log',
    title: 'Daily log',
    body: '## Today\n\n- [ ] \n\n## Notes\n\n## Tomorrow\n\n- [ ] \n',
  ),
];

/// The starter note's cover (see tool/brand/build_cover.py), or null when
/// the asset can not be read (tests without a bundle).
Future<String?> _welcomeCover() async {
  try {
    final data = await rootBundle.load('assets/brand/welcome_cover.jpg');
    return base64Encode(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  } on Object {
    return null;
  }
}

/// The starter note that shows what Markbit can do, in the app language.
const _welcome = <String, ({String title, String body})>{
  'en': (
    title: 'Welcome to Markbit',
    body:
        '''Markbit keeps your notes, code and plans in one place. It works offline and everything stays on this device. This note is a small tour: edit anything, it is yours.

## Write

Type Markdown and it formats as you go: **bold**, *italic*, `inline code`, links to other notes like [[Fibonacci in three languages]], quotes and tables.

| Shortcut | What it does |
| --- | --- |
| `Ctrl+K` | Search every note and run any command |
| `Ctrl+N` | New note |
| `Ctrl+Enter` | Run the code block at the cursor |
| `Ctrl+J` | Open the AI assistant |

## Run code

Every code block with a language gets a **Run** button. Try this one:

```python
langs = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, lang in enumerate(langs, 1):
    print(f"{i}. {lang:<11} {'#' * (i * 3)}")
```

## Plan

Checkboxes are tasks. Give one a due date or a priority from its menu and it shows up under **Tasks** and in the **Calendar**.

- [x] Install Markbit
- [ ] Run the Python block above
- [ ] Open **Tasks** in the sidebar
- [ ] Sketch an idea on a **Canvas**

## Think

Math works inline, like \$e^{i\\pi} + 1 = 0\$, and diagrams are drawn from text:

```mermaid
flowchart LR
  Idea --> Note --> Code --> Result
```

## Ask

Add an AI provider in **Settings → AI assistant** to ask about this note, fix code or draft text. Changes are only written after you approve them.

> Tip: hover the cover above to change or remove it.
''',
  ),
  'tr': (
    title: 'Markbit\'e hoş geldin',
    body:
        '''Markbit notlarını, kodunu ve planlarını tek bir yerde tutar. Çevrimdışı çalışır ve her şey bu cihazda kalır. Bu not küçük bir tanıtım: istediğin her şeyi düzenleyebilirsin, artık senin.

## Yaz

Markdown yaz, yazdıkça biçimlensin: **kalın**, *italik*, `satır içi kod`, [[Fibonacci in three languages]] gibi başka notlara bağlantılar, alıntılar ve tablolar.

| Kısayol | Ne yapar |
| --- | --- |
| `Ctrl+K` | Tüm notlarda ara ve her komutu çalıştır |
| `Ctrl+N` | Yeni not |
| `Ctrl+Enter` | İmlecin olduğu kod bloğunu çalıştır |
| `Ctrl+J` | Yapay zekâ asistanını aç |

## Kod çalıştır

Dili belirtilmiş her kod bloğunda bir **Çalıştır** düğmesi olur. Şunu dene:

```python
diller = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, dil in enumerate(diller, 1):
    print(f"{i}. {dil:<11} {'#' * (i * 3)}")
```

## Planla

Onay kutuları birer görevdir. Menüsünden bir tarih ya da öncelik ver; **Görevler** ve **Takvim** içinde görünsün.

- [x] Markbit'i kur
- [ ] Yukarıdaki Python bloğunu çalıştır
- [ ] Kenar çubuğundan **Görevler**'i aç
- [ ] Bir fikri **Tuval** üzerinde çiz

## Düşün

Matematik satır içinde çalışır, örneğin \$e^{i\\pi} + 1 = 0\$; diyagramlar da metinden çizilir:

```mermaid
flowchart LR
  Fikir --> Not --> Kod --> Sonuc
```

## Sor

**Ayarlar → Yapay zekâ asistanı** bölümünden bir sağlayıcı ekle; bu not hakkında soru sor, kodu düzelt ya da metin taslağı hazırlat. Değişiklikler yalnızca sen onayladıktan sonra yazılır.

> İpucu: yukarıdaki kapağı değiştirmek ya da kaldırmak için üzerine gel.
''',
  ),
  'de': (
    title: 'Willkommen bei Markbit',
    body:
        '''Markbit hält deine Notizen, deinen Code und deine Pläne an einem Ort. Es funktioniert offline und alles bleibt auf diesem Gerät. Diese Notiz ist eine kleine Tour: Bearbeite, was du willst, sie gehört dir.

## Schreiben

Schreib Markdown und es wird sofort formatiert: **fett**, *kursiv*, `Inline-Code`, Links zu anderen Notizen wie [[Fibonacci in three languages]], Zitate und Tabellen.

| Tastenkürzel | Funktion |
| --- | --- |
| `Ctrl+K` | Alle Notizen durchsuchen und jeden Befehl ausführen |
| `Ctrl+N` | Neue Notiz |
| `Ctrl+Enter` | Den Codeblock am Cursor ausführen |
| `Ctrl+J` | Den KI-Assistenten öffnen |

## Code ausführen

Jeder Codeblock mit Sprache bekommt eine **Ausführen**-Schaltfläche. Probier diesen:

```python
sprachen = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, sprache in enumerate(sprachen, 1):
    print(f"{i}. {sprache:<11} {'#' * (i * 3)}")
```

## Planen

Checkboxen sind Aufgaben. Gib einer über ihr Menü ein Datum oder eine Priorität, dann erscheint sie unter **Aufgaben** und im **Kalender**.

- [x] Markbit installieren
- [ ] Den Python-Block oben ausführen
- [ ] **Aufgaben** in der Seitenleiste öffnen
- [ ] Eine Idee auf einer **Leinwand** skizzieren

## Denken

Mathematik funktioniert im Text, etwa \$e^{i\\pi} + 1 = 0\$, und Diagramme entstehen aus Text:

```mermaid
flowchart LR
  Idee --> Notiz --> Code --> Ergebnis
```

## Fragen

Füge unter **Einstellungen → KI-Assistent** einen Anbieter hinzu, um Fragen zu dieser Notiz zu stellen, Code zu korrigieren oder Text zu entwerfen. Änderungen werden erst nach deiner Zustimmung geschrieben.

> Tipp: Fahr über das Titelbild oben, um es zu ändern oder zu entfernen.
''',
  ),
  'es': (
    title: 'Te damos la bienvenida a Markbit',
    body:
        '''Markbit guarda tus notas, tu código y tus planes en un solo lugar. Funciona sin conexión y todo se queda en este dispositivo. Esta nota es un pequeño recorrido: edita lo que quieras, es tuya.

## Escribe

Escribe Markdown y se formatea al momento: **negrita**, *cursiva*, `código en línea`, enlaces a otras notas como [[Fibonacci in three languages]], citas y tablas.

| Atajo | Qué hace |
| --- | --- |
| `Ctrl+K` | Buscar en todas las notas y ejecutar cualquier comando |
| `Ctrl+N` | Nueva nota |
| `Ctrl+Enter` | Ejecutar el bloque de código del cursor |
| `Ctrl+J` | Abrir el asistente de IA |

## Ejecuta código

Cada bloque de código con lenguaje tiene un botón **Ejecutar**. Prueba este:

```python
lenguajes = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, lenguaje in enumerate(lenguajes, 1):
    print(f"{i}. {lenguaje:<11} {'#' * (i * 3)}")
```

## Planifica

Las casillas son tareas. Dale a una una fecha o una prioridad desde su menú y aparecerá en **Tareas** y en el **Calendario**.

- [x] Instalar Markbit
- [ ] Ejecutar el bloque de Python de arriba
- [ ] Abrir **Tareas** en la barra lateral
- [ ] Dibujar una idea en un **Lienzo**

## Piensa

Las matemáticas funcionan en línea, como \$e^{i\\pi} + 1 = 0\$, y los diagramas se dibujan desde texto:

```mermaid
flowchart LR
  Idea --> Nota --> Codigo --> Resultado
```

## Pregunta

Añade un proveedor en **Ajustes → Asistente de IA** para preguntar sobre esta nota, corregir código o redactar texto. Los cambios solo se escriben después de que los apruebes.

> Consejo: pasa el ratón sobre la portada de arriba para cambiarla o quitarla.
''',
  ),
};

const String _bugNote = '''## Symptoms

Scrolling the note list stutters badly once the library has ~3,000 notes.

## Ideas

- [x] Profile the build of each tile
- [x] Cache derived snippets per note
- [ ] Virtualise with a fixed item extent
- [ ] Move filtering off the UI thread
''';

const String _fibNote = '''## Fibonacci

Same algorithm, different languages. Run them and compare.

```python
def fib(n):
    a, b = 0, 1
    for _ in range(n):
        a, b = b, a + b
    return a

print([fib(i) for i in range(10)])
```

```dart
int fib(int n) => n < 2 ? n : fib(n - 1) + fib(n - 2);

void main() {
  print(List.generate(10, fib));
}
```

```go
package main

import "fmt"

func fib(n int) int {
	if n < 2 {
		return n
	}
	return fib(n-1) + fib(n-2)
}

func main() {
	for i := 0; i < 10; i++ {
		fmt.Print(fib(i), " ")
	}
	fmt.Println()
}
```
''';

const String _quickSort = '''def quick_sort(items):
    if len(items) <= 1:
        return items
    pivot, *rest = items
    left = [x for x in rest if x < pivot]
    right = [x for x in rest if x >= pivot]
    return quick_sort(left) + [pivot] + quick_sort(right)


data = [9, 3, 7, 1, 8, 2, 5]
print("input :", data)
print("sorted:", quick_sort(data))
''';
