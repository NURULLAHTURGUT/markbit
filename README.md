<div align="center">

<img src="assets/icon/markbit.png" width="104" alt="Markbit logo">

# Markbit

**Notes, canvases, tasks, and runnable code in one offline-first desktop app.**

Write in Markdown, sketch on a canvas, plan with tasks and a calendar, run code next to the notes that explain it, and bring in AI only when you want it. Your library stays on your computer.

[![Validate](https://github.com/NURULLAHTURGUT/markbit/actions/workflows/validation.yml/badge.svg)](https://github.com/NURULLAHTURGUT/markbit/actions/workflows/validation.yml)
[![Latest release](https://img.shields.io/github/v/release/NURULLAHTURGUT/markbit?label=release&color=4F7BFF)](https://github.com/NURULLAHTURGUT/markbit/releases/latest)
![Platforms](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-555)
![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

<a href="https://github.com/NURULLAHTURGUT/markbit/releases/latest"><img src="https://img.shields.io/badge/Download_for_Windows-0078D6?style=for-the-badge&logo=windows11&logoColor=white" alt="Download for Windows"></a>
<a href="https://github.com/NURULLAHTURGUT/markbit/releases/latest"><img src="https://img.shields.io/badge/Download_for_macOS-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS"></a>
<a href="https://github.com/NURULLAHTURGUT/markbit/releases/latest"><img src="https://img.shields.io/badge/Download_for_Linux-FCC624?style=for-the-badge&logo=linux&logoColor=black" alt="Download for Linux"></a>

[Features](#features) · [Download](#download) · [Build from source](#build-from-source) · [Privacy](#privacy-and-data) · [Sponsor](#support-markbit) · [Contributing](#contributing)

<br>

<img src="assets/onboarding/tour-write.webp" alt="Markbit note editor with a launch plan note, tabs, and the sidebar" width="920">

</div>

## Why Markbit?

- **Local first.** Notes live as plain JSON files in a folder on your computer. No account, no sync server, and the core app works offline.
- **One place for the whole project.** Notes, diagrams, tasks, calendar events, and code snippets sit side by side and link to each other.
- **Code that runs.** Fenced code blocks run with the toolchains you already have installed, and SQL blocks run on a built-in SQLite database.
- **AI on your terms.** Pick your own provider or a local model. Edits from the assistant wait for your approval by default.

## Features

### Write

- Live block editor with a slash menu, or raw Markdown source, side by side or preview only
- Select text across blocks with the mouse or `Shift` and the arrow keys. Move blocks with `Alt+↑` and `Alt+↓`
- Paste from web pages and Google Docs as Markdown, paste a URL over selected text to make a link, or paste spreadsheet cells into a table. `Ctrl+Shift+V` (`Cmd+Shift+V` on macOS) pastes plain text
- Tables, math, Mermaid diagrams, callouts, covers, and inline images
- `[[Wiki links]]`, backlinks, unlinked mentions, and a link graph
- Tabs, split view, separate windows, and switchable workspace layouts
- Drop files from your file manager onto a note to add images and attachments
- Headings minimap, find and replace with regular expressions, and version history
- Password lock for sensitive notes

### Run code

<img src="assets/onboarding/tour-run.webp" alt="Python code block with its output" width="49%" align="right">

- Run code blocks in 20 languages, including Python, JavaScript, TypeScript, Go, Rust, C, C++, Java, and C#, with the toolchains installed on your computer
- Output appears under the block, with no copying to a terminal
- SQL blocks run on SQLite; blocks in the same note share one database during the session
- Optional Piston-compatible server for remote runs

<br clear="right">

### Organize

<img src="assets/onboarding/tour-organize.webp" alt="Notes overview with notebooks and tags" width="49%" align="right">

- Notebooks, colored tags with icons, emoji, or monograms, and saved filters
- Grid, list, and board views. Drag cards between status columns or use **Change status** in the card menu
- Use **New note** at the bottom of a board column to capture titles with `Enter`. Press `Esc` to finish
- Pinned and starred notes, saved headings, and a recently opened list
- Templates with variables and daily notes
- Search templates by name or content. Use the eye button to preview Markdown and expanded variables before creating a note
- Command palette and full-text search across the library

<br clear="right">

### Plan

<img src="assets/onboarding/tour-tasks.webp" alt="Task dashboard" width="49%" align="right">

- The **Today** page gathers due tasks, the daily note, calendar events, and recent notes. Pick your start page under **Settings > General**
- Checkbox tasks with due dates, priorities, recurring schedules, and reminders
- Capture a task in the current note, a different note, or today’s daily note from the task dashboard
- Filter by priority and jump from a task to its checkbox in the editor
- Events from iCloud, CalDAV, or any iCal feed, including the iCal links Google Calendar and Outlook give you
- Export dated tasks as `.ics`
- **Coming soon:** sign in with your Google or Microsoft account to sync calendars and send dated tasks to Google Calendar

<br clear="right">

### Draw

<img src="assets/onboarding/tour-canvas.webp" alt="Canvas with an architecture diagram" width="49%" align="right">

- Infinite canvas with shapes, connectors, sticky notes, images, and note cards. Drop pictures straight onto it
- Style several items at once: fill, line, corners, text color, bold, and opacity
- Start from a brainstorm or roadmap template. Use the outline or `Ctrl+F` to locate items
- Select notes and choose **Add to canvas** to link them. **Show section** follows a heading in the source note
- Select a linked note card and press `Alt+Enter` to read it, follow internal links, or open it side by side
- Convert a sticky into a note while keeping its connectors. Undo restores the sticky and keeps the new note
- Press `Shift+F` to focus, use `←` and `→` to present sections, and press `Esc` to return
- Export a canvas as PNG or SVG

<br clear="right">

### Ask AI

<img src="assets/onboarding/tour-ai.webp" alt="AI assistant beside a note" width="49%" align="right">

- Use OpenAI, Anthropic, Gemini, OpenRouter, Mistral, and other built-in providers, any OpenAI-compatible endpoint, or a local model through Ollama or LM Studio
- Choose a quick action to draft a prompt for a note, code file, or canvas. Edit the draft before sending
- Use `@` to mention a note or connector, the paperclip to attach a file, or `/` at the start of a message to pick a command
- Search the current chat and move between matching messages. The history search also checks message text
- Review proposed edits before they are written. Ask, Read only, Plan, and Full access modes control what the assistant may do
- Connect 47 services through the Model Context Protocol (MCP), such as Linear, Notion, Sentry, and Stripe, or add your own server. `@`-mention a connector to focus a message on its tools

<br clear="right">

### Search and navigate

<img src="assets/onboarding/tour-search.webp" alt="Command palette with note matches" width="49%" align="right">

- Search notes, commands, and bookmarked headings. Use `Shift+Enter` on another note to open it alongside the current one
- On wider windows, switch between notes, bookmarks, and commands without retyping your search
- Combine filters such as `title:"Release plan" has:open`, `heading:Design`, `body:contract`, and `task:review`
- Find notes in the link graph and toggle canvas connections. **New canvas** turns the visible graph into editable, linked note cards
- Rebindable keyboard shortcuts for every common action
- Themes, accent colors, and animated ASCII or dot backdrops
- Interface in English, Turkish, German, Spanish, French, Portuguese (Brazil), Italian, Russian, Simplified Chinese, Japanese, and Korean

<br clear="right">

### Import and export

- Import Obsidian vaults, Notion Markdown and CSV exports, Evernote `.enex`, Joplin `.jex`, and Markdown files or folders
- Export notes as Markdown, PDF, HTML, or Word
- Save and restore `.markbit` library backups, or schedule automatic backups to a folder

## Download

| Platform | Release asset | Installation |
| --- | --- | --- |
| **Windows** 10 or later, x64 | `Markbit-Setup-<version>-x64.exe`<br>`Markbit-<version>-x64-portable.zip` | Run the installer, or extract the portable ZIP and run `markbit.exe`. |
| **macOS** | `Markbit-<version>-macos.zip` | Unzip and move `Markbit.app` to Applications. |
| **Linux** x64 | `Markbit-<version>-linux-x64.tar.gz` | Extract and run `./Markbit-<version>/markbit`. Needs GTK 3 and libsecret. |

All packages are on the [latest release](https://github.com/NURULLAHTURGUT/markbit/releases/latest) page. iOS support is planned.

## Build from source

Markbit is built with Flutter 3.50.2 (Dart 3.14).

| Platform | Requirements |
| --- | --- |
| Windows | Visual Studio with the **Desktop development with C++** workload |
| macOS | Xcode |
| Linux | Clang, CMake, Ninja, pkg-config, and the GTK 3, libsecret, liblzma, and SQLite development packages |

```sh
git clone https://github.com/NURULLAHTURGUT/markbit.git
cd markbit
flutter pub get
flutter run -d windows   # or: macos, linux
```

Run the checks before you open a pull request:

```sh
flutter analyze
flutter test
```

Release builds use `flutter build windows --release`, `flutter build macos --release`, or `flutter build linux --release`. Google and Microsoft calendar sign-in is coming soon and is not included in the released apps. To try it in your own build, supply your own OAuth client with `--dart-define`. See [OAuth setup](docs/oauth-setup.md).

## Privacy and data

Markbit keeps your library on your computer as JSON, one file per note.

| Platform | Library folder |
| --- | --- |
| Windows | `%APPDATA%\io.github.turgut\Markbit\Markbit` |
| macOS | `~/Library/Application Support/io.github.turgut.markbit/Markbit` |
| Linux | `$XDG_DATA_HOME/io.github.turgut.markbit/Markbit` (usually `~/.local/share`) |

API keys, connector tokens, and calendar secrets are stored in the operating system's credential store and are never written to backups. A password lock encrypts the note body, inline images, and attachments; the title, cover, and AI conversations stay readable, and locking removes earlier versions of that note.

Markbit only sends data when you use a feature that needs it:

| Feature | What is sent |
| --- | --- |
| AI assistant | Your prompt, the conversation, the open note, and any notes or files you add, to the provider you configured |
| MCP connectors | Tool arguments, to the connected server. Tool results can become part of the AI conversation |
| Calendars | Requests to the accounts and feeds you connect, and dated tasks if you use your own Google client and choose a Google calendar as a destination |
| Remote code runs | The code and its input, to the Piston server you configured |

Markdown previews can load web images, exported HTML can load math and diagram scripts from a CDN, and the manual update check contacts GitHub. When a newer version is out, the Windows installer version downloads its setup file from GitHub, checks it against the release's SHA-256 digest, and installs it when you choose **Restart**. Report security issues as described in the [security policy](SECURITY.md).

## Keyboard shortcuts

<details>
<summary>Show the default shortcuts</summary>

<br>

`Mod` is Ctrl on Windows and Linux and Cmd on macOS. Change them under **Settings > Keyboard shortcuts**.

| Action | Shortcut |
| --- | --- |
| Commands / quick open notes | `Mod+K` / `Mod+P` |
| New note / new Python code note | `Mod+N` / `Mod+Shift+N` |
| Find / find and replace | `Mod+F` / `Mod+H` |
| Live / split / preview / source | `Mod+1` / `Mod+2` / `Mod+3` / `Mod+4` |
| Move block up / down | `Alt+↑` / `Alt+↓` |
| Duplicate block | `Mod+D` |
| Paste as plain text | `Mod+Shift+V` |
| Cycle workspace layout | `Mod+\` |
| Run code block | `Mod+Enter` |
| Toggle AI assistant | `Mod+J` |
| Next / previous tab | `Ctrl+Tab` / `Ctrl+Shift+Tab` |
| Close / reopen tab | `Mod+W` / `Mod+Shift+T` |
| Markdown suggestions | `Ctrl+Space` |
| Settings | `Mod+,` |

</details>

## Project structure

<details>
<summary>Show the source layout</summary>

<br>

| Path | Contents |
| --- | --- |
| `lib/main.dart`, `lib/app/` | Startup and app lifecycle |
| `lib/application/` | Riverpod state and coordination |
| `lib/core/` | Shared widgets, theme, and localization |
| `lib/data/` | Storage, import and export, calendar integrations, and MCP |
| `lib/domain/` | Markdown, search, tasks, encryption, and code execution |
| `lib/features/` | Editor, workspace, canvas, assistant, and other screens |
| `tool/` | Brand, icon font, and connector catalogue scripts |

</details>

## Support Markbit

Markbit is free and open source. If it saves you time, you can support its development through [GitHub Sponsors](https://github.com/sponsors/NURULLAHTURGUT). The coffee cup at the bottom of the sidebar opens the same page.

[![Sponsor](https://img.shields.io/badge/Sponsor-%E2%9D%A4-db61a2?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/NURULLAHTURGUT)

## Contributing

Bug reports, feature ideas, translations, and pull requests are welcome. Start with the [contributing guide](CONTRIBUTING.md) and the [code of conduct](CODE_OF_CONDUCT.md). For a security problem, follow the [security policy](SECURITY.md) instead of opening a public issue.

## License

Markbit is released under the [Apache License 2.0](LICENSE). Bundled fonts, icons, and service logos keep their own licences; see [NOTICE](NOTICE).
