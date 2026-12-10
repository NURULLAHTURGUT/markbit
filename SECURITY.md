# Security policy

## Supported versions

The latest release in the 2.x series receives security fixes.

## Report a vulnerability

Use GitHub's private vulnerability reporting form. Include the affected Markbit version, operating system, impact, and steps to reproduce. Use sample notes, files, or backups with credentials and personal data removed. [Report a vulnerability](https://github.com/NURULLAHTURGUT/markbit/security/advisories/new)

Expect an initial response within a week. After a fix is released, you can choose to be credited or remain anonymous.

## Code execution

Running a local code block launches the installed compiler or interpreter under your user account without a sandbox. Code runs when you invoke it with **Run** or its keyboard shortcut. Only run code you trust. A configured Piston endpoint receives the source and input for remote runs.

## Stored data and network access

- Notes live in local JSON files. A password lock encrypts the body, inline images, and attachments. Titles, covers, and AI conversations remain readable.
- The operating system's secure credential store holds AI and remote runner keys, MCP credentials, and calendar account secrets. Library backups exclude these credentials and can contain readable note content, history, and chats.
- The AI provider receives the conversation and selected context. MCP servers receive tool arguments, and the AI provider can receive tool results. Review the connector's permissions and the assistant's edit mode when using both.
- Connected calendar accounts and feeds receive requests to retrieve events. Markbit sends dated tasks to Google Calendar when you choose a writable calendar as a task destination.
- Markdown previews can fetch web images. Opening an HTML export with math or Mermaid can load CDN assets. Checking for updates sends a request to GitHub. [Privacy and data](README.md#privacy-and-data)
