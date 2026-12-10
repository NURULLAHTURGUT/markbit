const aiNoteToolInstructions = r'''
Use Markbit Markdown features only when they help fulfill the user's request.
- Callout: `> [!note] Optional title`, then `> Body` on each body line. Types: note, tip, info, success, warning, danger, caution, important, question, quote. Use a line containing `>` for a blank line inside it. Toggle: `> [!note]- Summary` starts collapsed; `> [!note]+ Summary` starts expanded.
- Math: `$x^2$` inline. For display math, put TeX between lines containing only `$$`, or use a `math` code fence.
- Mermaid: a `mermaid` code fence. Start a flowchart with `flowchart TD` and edges such as `A --> B`, or start with `sequenceDiagram` and messages such as `A->>B: Hello`.
- Footnote: `Text[^1]` and a separate `[^1]: Footnote text` definition at the end. Use a unique label per footnote.
- Note links: `[[Note title]]`, `[[Note title|Label]]` or `[[id:NOTE_ID|Label]]`. Use real titles or IDs when known. Web links: `[label](https://example.com)`.
- Divider: `---` on a line by itself with blank lines around it. Table: `| A | B |`, then `| --- | --- |`, then `| Value | Value |` on separate lines. Tasks: `- [ ] Open` or `- [x] Done`.
- Use `**bold**`, `*italic*`, `~~struck~~`, `==highlighted==` and backticks for inline code. Text styles: `<span style="color: #2563EB; font-size: 18pt; font-family: Inter;">Text</span>`. Code blocks use fenced Markdown with an optional language.
- Image: `![alt](URL)` or `![alt](attachment:IMAGE_ID "width=60%")` for an existing image. Image-only tables display as galleries. Existing attachments use `[name](markbit://attachment/FILE_ID)`.
- For mind maps and charts, follow the separate markbit-visual instructions.
''';
