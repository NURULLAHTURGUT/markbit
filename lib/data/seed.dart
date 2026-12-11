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
  'fr': (
    title: 'Bienvenue dans Markbit',
    body:
        '''Markbit réunit vos notes, votre code et vos projets au même endroit. Il fonctionne hors ligne et tout reste sur cet appareil. Cette note est une petite visite guidée : modifiez ce que vous voulez, elle est à vous.

## Écrire

Tapez du Markdown, la mise en forme se fait au fil de la saisie : **gras**, *italique*, `code en ligne`, liens vers d'autres notes comme [[Fibonacci in three languages]], citations et tableaux.

| Raccourci | Action |
| --- | --- |
| `Ctrl+K` | Rechercher dans toutes les notes et lancer n'importe quelle commande |
| `Ctrl+N` | Nouvelle note |
| `Ctrl+Enter` | Exécuter le bloc de code sous le curseur |
| `Ctrl+J` | Ouvrir l'assistant IA |

## Exécuter du code

Chaque bloc de code avec un langage a un bouton **Exécuter**. Essayez celui-ci :

```python
langages = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, langage in enumerate(langages, 1):
    print(f"{i}. {langage:<11} {'#' * (i * 3)}")
```

## Planifier

Les cases à cocher sont des tâches. Donnez-leur une échéance ou une priorité depuis leur menu et elles apparaissent dans **Tâches** et dans le **Calendrier**.

- [x] Installer Markbit
- [ ] Exécuter le bloc Python ci-dessus
- [ ] Ouvrir **Tâches** dans la barre latérale
- [ ] Esquisser une idée sur un **Canevas**

## Réfléchir

Les maths fonctionnent en ligne, comme \$e^{i\\pi} + 1 = 0\$, et les diagrammes se dessinent à partir de texte :

```mermaid
flowchart LR
  Idée --> Note --> Code --> Résultat
```

## Demander

Ajoutez un fournisseur d'IA dans **Paramètres → Assistant IA** pour poser des questions sur cette note, corriger du code ou rédiger du texte. Les modifications ne sont écrites qu'après votre accord.

> Astuce : survolez la couverture ci-dessus pour la changer ou la retirer.
''',
  ),
  'pt': (
    title: 'Boas-vindas ao Markbit',
    body:
        '''O Markbit guarda suas notas, seu código e seus planos em um só lugar. Funciona offline e tudo fica neste dispositivo. Esta nota é um pequeno tour: edite o que quiser, ela é sua.

## Escreva

Digite Markdown e a formatação acontece enquanto você escreve: **negrito**, *itálico*, `código inline`, links para outras notas como [[Fibonacci in three languages]], citações e tabelas.

| Atalho | O que faz |
| --- | --- |
| `Ctrl+K` | Pesquisar em todas as notas e executar qualquer comando |
| `Ctrl+N` | Nova nota |
| `Ctrl+Enter` | Executar o bloco de código no cursor |
| `Ctrl+J` | Abrir o assistente de IA |

## Execute código

Todo bloco de código com uma linguagem ganha um botão **Executar**. Experimente este:

```python
linguagens = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, linguagem in enumerate(linguagens, 1):
    print(f"{i}. {linguagem:<11} {'#' * (i * 3)}")
```

## Planeje

Caixas de seleção são tarefas. Dê a uma delas um prazo ou uma prioridade pelo menu e ela aparece em **Tarefas** e no **Calendário**.

- [x] Instalar o Markbit
- [ ] Executar o bloco Python acima
- [ ] Abrir **Tarefas** na barra lateral
- [ ] Esboçar uma ideia em uma **Tela**

## Pense

Matemática funciona inline, como \$e^{i\\pi} + 1 = 0\$, e diagramas são desenhados a partir de texto:

```mermaid
flowchart LR
  Ideia --> Nota --> Código --> Resultado
```

## Pergunte

Adicione um provedor de IA em **Configurações → Assistente de IA** para perguntar sobre esta nota, corrigir código ou rascunhar textos. As alterações só são gravadas depois que você as aprova.

> Dica: passe o mouse sobre a capa acima para trocá-la ou removê-la.
''',
  ),
  'it': (
    title: 'Benvenuti in Markbit',
    body:
        '''Markbit tiene note, codice e progetti in un unico posto. Funziona offline e tutto resta su questo dispositivo. Questa nota è un piccolo tour: modifica quello che vuoi, è tua.

## Scrivi

Scrivi in Markdown e la formattazione avviene mentre digiti: **grassetto**, *corsivo*, `codice in linea`, link ad altre note come [[Fibonacci in three languages]], citazioni e tabelle.

| Scorciatoia | Cosa fa |
| --- | --- |
| `Ctrl+K` | Cerca in tutte le note ed esegui qualsiasi comando |
| `Ctrl+N` | Nuova nota |
| `Ctrl+Enter` | Esegui il blocco di codice sotto il cursore |
| `Ctrl+J` | Apri l'assistente IA |

## Esegui codice

Ogni blocco di codice con un linguaggio ha un pulsante **Esegui**. Prova questo:

```python
linguaggi = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, linguaggio in enumerate(linguaggi, 1):
    print(f"{i}. {linguaggio:<11} {'#' * (i * 3)}")
```

## Pianifica

Le caselle di controllo sono attività. Assegna a una di esse una scadenza o una priorità dal suo menu e comparirà in **Attività** e nel **Calendario**.

- [x] Installare Markbit
- [ ] Eseguire il blocco Python qui sopra
- [ ] Aprire **Attività** nella barra laterale
- [ ] Abbozzare un'idea su una **Lavagna**

## Rifletti

La matematica funziona in linea, come \$e^{i\\pi} + 1 = 0\$, e i diagrammi si disegnano dal testo:

```mermaid
flowchart LR
  Idea --> Nota --> Codice --> Risultato
```

## Chiedi

Aggiungi un provider di IA in **Impostazioni → Assistente IA** per fare domande su questa nota, correggere codice o scrivere bozze. Le modifiche vengono scritte solo dopo la tua approvazione.

> Suggerimento: passa il mouse sulla copertina qui sopra per cambiarla o rimuoverla.
''',
  ),
  'ru': (
    title: 'Добро пожаловать в Markbit',
    body:
        '''Markbit хранит заметки, код и планы в одном месте. Он работает без интернета, и всё остаётся на этом устройстве. Эта заметка — небольшая экскурсия: меняйте что угодно, она ваша.

## Пишите

Пишите в Markdown, и текст оформляется по ходу ввода: **жирный**, *курсив*, `встроенный код`, ссылки на другие заметки, например [[Fibonacci in three languages]], цитаты и таблицы.

| Сочетание | Что делает |
| --- | --- |
| `Ctrl+K` | Поиск по всем заметкам и запуск любой команды |
| `Ctrl+N` | Новая заметка |
| `Ctrl+Enter` | Запустить блок кода под курсором |
| `Ctrl+J` | Открыть ИИ-ассистента |

## Запускайте код

У каждого блока кода с указанным языком есть кнопка **Запустить**. Попробуйте этот:

```python
langs = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, lang in enumerate(langs, 1):
    print(f"{i}. {lang:<11} {'#' * (i * 3)}")
```

## Планируйте

Флажки — это задачи. Задайте срок или приоритет через меню задачи, и она появится в разделе **Задачи** и в **Календаре**.

- [x] Установить Markbit
- [ ] Запустить блок Python выше
- [ ] Открыть **Задачи** на боковой панели
- [ ] Набросать идею на **Холсте**

## Думайте

Формулы работают прямо в тексте, например \$e^{i\\pi} + 1 = 0\$, а диаграммы рисуются из текста:

```mermaid
flowchart LR
  Идея --> Заметка --> Код --> Результат
```

## Спрашивайте

Добавьте ИИ-провайдера в разделе **Настройки → ИИ-ассистент**, чтобы задавать вопросы об этой заметке, исправлять код или готовить черновики. Изменения записываются только после вашего одобрения.

> Совет: наведите указатель на обложку выше, чтобы сменить или удалить её.
''',
  ),
  'zh': (
    title: '欢迎使用 Markbit',
    body:
        '''Markbit 把你的笔记、代码和计划放在同一个地方。它可以离线使用，所有内容都保存在这台设备上。这篇笔记是一次简短的导览：随意编辑，它属于你。

## 写作

输入 Markdown，格式会随写随现：**粗体**、*斜体*、`行内代码`、指向其他笔记的链接（如 [[Fibonacci in three languages]]）、引用和表格。

| 快捷键 | 作用 |
| --- | --- |
| `Ctrl+K` | 搜索所有笔记并运行任意命令 |
| `Ctrl+N` | 新建笔记 |
| `Ctrl+Enter` | 运行光标所在的代码块 |
| `Ctrl+J` | 打开 AI 助手 |

## 运行代码

每个标明语言的代码块都有一个**运行**按钮。试试这个：

```python
langs = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, lang in enumerate(langs, 1):
    print(f"{i}. {lang:<11} {'#' * (i * 3)}")
```

## 计划

复选框就是任务。从它的菜单设置截止日期或优先级后，它会出现在**任务**和**日历**中。

- [x] 安装 Markbit
- [ ] 运行上面的 Python 代码块
- [ ] 在侧边栏中打开**任务**
- [ ] 在**画布**上勾勒一个想法

## 思考

数学公式可以行内书写，例如 \$e^{i\\pi} + 1 = 0\$，图表可以由文本绘制：

```mermaid
flowchart LR
  A[想法] --> B[笔记] --> C[代码] --> D[结果]
```

## 提问

在**设置 → AI 助手**中添加 AI 服务商，即可就这篇笔记提问、修复代码或起草文字。更改只有在你批准后才会写入。

> 提示：将鼠标悬停在上方的封面上即可更换或移除它。
''',
  ),
  'ja': (
    title: 'Markbit へようこそ',
    body:
        '''Markbit は、ノート、コード、計画を 1 か所にまとめます。オフラインで動作し、すべてこのデバイスに保存されます。このノートは簡単なツアーです。自由に編集してください。もうあなたのものです。

## 書く

Markdown を入力すると、書きながら書式が整います: **太字**、*斜体*、`インラインコード`、[[Fibonacci in three languages]] のような他のノートへのリンク、引用、表。

| ショートカット | 機能 |
| --- | --- |
| `Ctrl+K` | すべてのノートを検索し、任意のコマンドを実行 |
| `Ctrl+N` | 新規ノート |
| `Ctrl+Enter` | カーソル位置のコードブロックを実行 |
| `Ctrl+J` | AI アシスタントを開く |

## コードを実行

言語を指定したコードブロックには **実行** ボタンが付きます。これを試してみてください:

```python
langs = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, lang in enumerate(langs, 1):
    print(f"{i}. {lang:<11} {'#' * (i * 3)}")
```

## 計画する

チェックボックスはタスクです。メニューから期限や優先度を設定すると、**タスク** と **カレンダー** に表示されます。

- [x] Markbit をインストールする
- [ ] 上の Python ブロックを実行する
- [ ] サイドバーで **タスク** を開く
- [ ] **キャンバス** にアイデアをスケッチする

## 考える

数式は \$e^{i\\pi} + 1 = 0\$ のように文中に書けます。図はテキストから描画されます:

```mermaid
flowchart LR
  A[アイデア] --> B[ノート] --> C[コード] --> D[結果]
```

## 質問する

**設定 → AI アシスタント** で AI プロバイダーを追加すると、このノートについて質問したり、コードを直したり、文章の下書きを作ったりできます。変更はあなたが承認した後にのみ書き込まれます。

> ヒント: 上のカバーにマウスを重ねると、変更や削除ができます。
''',
  ),
  'ko': (
    title: 'Markbit에 오신 것을 환영합니다',
    body:
        '''Markbit는 노트, 코드, 계획을 한곳에 보관합니다. 오프라인에서 작동하며 모든 내용이 이 기기에 저장됩니다. 이 노트는 간단한 둘러보기입니다. 무엇이든 자유롭게 편집하며 마음껏 활용해 보세요.

## 쓰기

Markdown을 입력하면 쓰는 대로 서식이 적용됩니다: **굵게**, *기울임꼴*, `인라인 코드`, [[Fibonacci in three languages]] 같은 다른 노트로의 링크, 인용, 표.

| 단축키 | 기능 |
| --- | --- |
| `Ctrl+K` | 모든 노트를 검색하고 어떤 명령이든 실행 |
| `Ctrl+N` | 새 노트 |
| `Ctrl+Enter` | 커서가 있는 코드 블록 실행 |
| `Ctrl+J` | AI 어시스턴트 열기 |

## 코드 실행

언어가 지정된 모든 코드 블록에는 **실행** 버튼이 있습니다. 이것을 실행해 보세요:

```python
langs = ["Python", "JavaScript", "Go", "Rust", "SQL"]
for i, lang in enumerate(langs, 1):
    print(f"{i}. {lang:<11} {'#' * (i * 3)}")
```

## 계획

체크박스는 작업입니다. 메뉴에서 마감일이나 우선순위를 지정하면 **작업**과 **캘린더**에 표시됩니다.

- [x] Markbit 설치하기
- [ ] 위의 Python 블록 실행하기
- [ ] 사이드바에서 **작업** 열기
- [ ] **캔버스**에 아이디어 스케치하기

## 생각

수식은 \$e^{i\\pi} + 1 = 0\$처럼 문장 안에 쓸 수 있고, 다이어그램은 텍스트로 그려집니다:

```mermaid
flowchart LR
  A[아이디어] --> B[노트] --> C[코드] --> D[결과]
```

## 질문

**설정 → AI 어시스턴트**에서 AI 제공자를 추가하면 이 노트에 대해 묻고, 코드를 고치고, 글 초안을 작성할 수 있습니다. 변경 사항은 승인한 후에만 기록됩니다.

> 팁: 위의 커버에 마우스를 올리면 변경하거나 제거할 수 있습니다.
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
