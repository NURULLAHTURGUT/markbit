import '../../core/theme/markbit_icons.dart';
import '../../core/widgets/safe_markdown_image.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/window_frame.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../dialogs/note_picker.dart';
import '../../application/persistence_coordinator.dart';
import '../../core/l10n/app_strings.dart';
import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'ai_chat_history.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markdown/markdown.dart' as md;
import '../../core/util/external_links.dart';

import '../../application/ai_notifier.dart';
import '../../application/providers.dart';
import '../../application/runner_notifier.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/cover_image.dart';
import '../../domain/ai/ai_client.dart';
import '../../domain/ai/ai_attachment.dart';
import '../../domain/ai/ai_model.dart';
import '../../domain/ai/ai_visuals.dart';
import '../../data/repository/settings_store.dart';
import '../../domain/ai/ai_note_edit.dart';
import '../../data/models/note.dart';
import '../../domain/markdown_utils.dart';
import '../dialogs/dialogs.dart';
import '../editor/preview/code_block_view.dart';
import '../editor/preview/visual_block_view.dart';
import '../settings/settings_dialog.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/agent_thinking.dart';
import '../../core/widgets/kit/composer_loader.dart';
import '../../domain/mermaid.dart';
import '../canvas/canvas_ai.dart';
import '../editor/preview/mermaid_view.dart';
import 'agent_blocks.dart';
import 'canvas_diagram_card.dart';
import 'ai_edit_card.dart';
import 'ai_work_log.dart';
import 'composer_widgets.dart';
import 'model_picker.dart';
import '../../core/util/friendly_error.dart';
import '../../core/util/file_dialogs.dart';
import '../../core/widgets/brand_logo.dart';
import '../../data/mcp/mcp_connectors.dart';
import '../settings/connections/mcp_brand.dart';
import '../settings/connections/mcp_strings.dart';

/// Chat with any OpenAI-compatible model about the current note.
class AiPanel extends ConsumerStatefulWidget {
  const AiPanel({
    super.key,
    required this.noteContext,
    required this.noteId,
    required this.onInsert,
    required this.onClose,
    this.width = defaultWidth,
    this.noteBody,
    this.onApplyEdit,
    this.noteTitle = '',
    this.reserveCaption = false,
    this.contextInstructions,
    this.onCanvasDiagram,
  });

  static const defaultWidth = 380.0;

  /// Leave room for the window controls at the right end of the header.
  final bool reserveCaption;

  final String Function() noteContext;
  final String noteId;
  final void Function(String text) onInsert;
  final VoidCallback onClose;
  final double width;
  final String Function()? noteBody;
  final bool Function(String expected, String updated)? onApplyEdit;

  /// Shown on the composer's context chip (what the assistant can see).
  final String noteTitle;

  /// Extra system guidance for this surface (for example, a canvas).
  final String? contextInstructions;

  /// Draws a diagram from an answer on the canvas; false when the answer
  /// holds nothing drawable. Null outside canvases.
  final bool Function(String answer)? onCanvasDiagram;

  @override
  ConsumerState<AiPanel> createState() => _AiPanelState();
}

class _AiPanelState extends ConsumerState<AiPanel> {
  final _input = TokenTextController();

  /// The `@`/`/` trigger the caret is in, while the suggestion menu shows.
  ({String char, String query, int start, int end})? _trigger;
  int _highlight = 0;
  AiPermission _permission = AiPermission.ask;
  final _scroll = ScrollController();

  final _showLatest = ValueNotifier<bool>(false);
  bool _followTail = true, _tailScheduled = false, _scrollingToTail = false;
  final _bubbleCache =
      <
        AiChatItem,
        ({
          bool streaming,
          bool approve,
          bool retry,
          bool regenerate,
          bool answered,
          bool undo,
          bool drawn,
          Widget child,
        })
      >{};
  void _scrollChanged() {
    if (!mounted || !_scroll.hasClients) return;
    if (!_scrollingToTail) _followTail = _scroll.position.extentAfter <= 48;
    _updateLatestButton();
  }

  void _updateLatestButton() {
    if (mounted && _scroll.hasClients) {
      _showLatest.value = _scroll.position.extentAfter > 80;
    }
  }

  Future<void> _jumpToLatest() async {
    if (!_scroll.hasClients) return;
    _followTail = true;
    _scrollingToTail = true;
    try {
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      } else {
        await _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      _scrollingToTail = false;
      if (mounted) _updateLatestButton();
    }
  }

  List<Widget> _messages(AiState state) {
    final result = <Widget>[];
    final present = state.items.toSet();
    _bubbleCache.removeWhere((item, _) => !present.contains(item));
    final lastUser = state.items.lastIndexWhere(
      (item) => item.role == ChatRole.user,
    );
    for (var i = 0; i < state.items.length; i++) {
      final item = state.items[i];
      final streaming = state.busy && i == state.items.length - 1;
      final approve = !state.busy && widget.onApplyEdit != null;
      final last = i == state.items.length - 1;
      final retry = !state.busy && last && item.isError;
      final regenerate =
          !state.busy &&
          last &&
          item.role == ChatRole.assistant &&
          !item.isError &&
          item.edit == null;
      // Questions are answered once any later message exists.
      final answered = i < lastUser;
      final undo =
          !state.busy &&
          item.edit?.status == AiEditStatus.applied &&
          _beforeEdit.containsKey('${state.activeId}:$i');
      final drawKey = '${state.activeId}:$i';
      final drawn = _drawn.contains(drawKey);
      var cached = _bubbleCache[item];
      if (cached == null ||
          cached.drawn != drawn ||
          cached.streaming != streaming ||
          cached.approve != approve ||
          cached.retry != retry ||
          cached.regenerate != regenerate ||
          cached.answered != answered ||
          cached.undo != undo) {
        final index = i;
        cached = (
          streaming: streaming,
          approve: approve,
          retry: retry,
          regenerate: regenerate,
          answered: answered,
          undo: undo,
          drawn: drawn,
          child: _Bubble(
            drawn: drawn,
            onDraw: widget.onCanvasDiagram == null || streaming
                ? null
                : () => _draw(drawKey, item.text),
            onUndo: undo ? () => _undoEdit(index) : null,
            item: item,
            noteId: widget.noteId,
            streaming: streaming,
            answered: answered,
            onAnswer: last && !state.busy ? (text) => _send(text) : null,
            canApprove: approve,
            onRetry: retry ? _retryLast : null,
            onRegenerate: regenerate ? _retryLast : null,
            onInsert: widget.onInsert,
            onApprove: () => _approveEdit(index),
            onDecline: () => ref
                .read(aiProvider(widget.noteId).notifier)
                .declineNoteEdit(index),
          ),
        );
        _bubbleCache[item] = cached;
      }
      result.add(
        Padding(
          padding: EdgeInsets.only(
            bottom: i == state.items.length - 1 ? 0 : Sp.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Sp.sm,
            children: [
              if (item.role == ChatRole.assistant && !item.isError)
                AiWorkLog(
                  item: item,
                  streaming: streaming,
                  onDecision: (id, decision) => ref
                      .read(aiProvider(widget.noteId).notifier)
                      .decideTool(id, decision),
                ),
              RepaintBoundary(child: cached.child),
            ],
          ),
        ),
      );
    }
    return result;
  }

  final _focus = FocusNode();
  final Set<String> _sourceIds = {};
  String _contextWithSources() {
    ref.read(persistenceProvider).flushEditors();
    return widget.noteContext();
  }

  String? _references() {
    if (_sourceIds.isEmpty) return null;
    final lib = ref.read(libraryProvider);
    final out = StringBuffer();
    var remaining = 20000;
    for (final id in _sourceIds) {
      final n = lib.notes[id];
      if (n == null || n.trashed || remaining <= 200) continue;
      final heading = '\n[READ-ONLY SOURCE] ${n.displayTitle} (ID: ${n.id})\n';
      remaining -= heading.length;
      final content = n.readableBody;
      final body = content.length > remaining
          ? content.substring(0, remaining)
          : content;
      out.write('$heading$body');
      remaining -= body.length;
    }
    return out.toString();
  }

  Future<void> _pickSources() async {
    final ids = await pickNotes(
      context,
      selected: _sourceIds.toList(),
      exclude: widget.noteId,
    );
    if (ids != null && mounted) {
      setState(() {
        _sourceIds
          ..clear()
          ..addAll(ids);
      });
    }
  }

  bool _picking = false;
  final List<AiAttachment> _attachments = [];
  String? _draftChatId;
  bool _restoringDraft = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(_saveDraft);
    _input.addListener(_updateTrigger);
    _focus.addListener(_updateTrigger);
    _scroll.addListener(_scrollChanged);
  }

  void _saveDraft() {
    if (_restoringDraft || !mounted || _draftChatId == null) return;
    final state = ref.read(aiProvider(widget.noteId));
    if (state.activeId != _draftChatId) return;
    ref
        .read(aiProvider(widget.noteId).notifier)
        .saveDraft(_input.plainText, _attachments);
  }

  void _restoreDraft() {
    final state = ref.read(aiProvider(widget.noteId));
    if (_draftChatId == state.activeId) return;
    _restoringDraft = true;
    _sourceIds.clear();
    _draftChatId = state.activeId;
    _bubbleCache.clear();
    _followTail = true;
    _toBottom();
    final draft = state.active.draft;
    _input.text = draft?.text ?? '';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    _attachments
      ..clear()
      ..addAll(draft?.attachments ?? []);
    _restoringDraft = false;
  }

  AiModel _modelInfo() {
    final settings = ref.read(settingsProvider);
    final id = ref
        .read(aiProvider(widget.noteId))
        .active
        .effectiveModel(settings);
    final models = ref.read(aiModelsProvider).asData?.value ?? <AiModel>[];
    return models.firstWhere(
      (m) => m.id == id,
      orElse: () => AiModel.fallback(id, settings.aiBaseUrl),
    );
  }

  void _newChat() {
    ref.read(aiProvider(widget.noteId).notifier).newChat();
    _restoreDraft();
    setState(() {});
  }

  Future<void> _pickFiles() async {
    final support = _modelInfo();
    final chatId = ref.read(aiProvider(widget.noteId)).activeId;
    setState(() => _picking = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'txt',
          'md',
          'csv',
          'json',
          'xml',
          'yaml',
          'log',
          if (support.images) ...['png', 'jpg', 'jpeg', 'webp'],
          if (support.pdf) 'pdf',
        ],
      );
      if (files.isEmpty ||
          !mounted ||
          ref.read(aiProvider(widget.noteId)).activeId != chatId) {
        return;
      }
      final added = <AiAttachment>[];
      var total = _attachments.fold(0, (sum, a) => sum + a.size);
      for (final file in files) {
        total += await file.byteLength();
        if (_attachments.length + added.length >= 4 ||
            total > 8 * 1024 * 1024) {
          throw const FormatException('Attach up to 4 files, 8 MB in total.');
        }
        final bytes = await file.readAsBytes();
        added.add(AiAttachment.fromBytes(file.name, bytes));
      }
      if (mounted && ref.read(aiProvider(widget.noteId)).activeId == chatId) {
        setState(() => _attachments.addAll(added));
        _saveDraft();
      }
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          e is FormatException
              ? context.tr(e.message)
              : context.tr('Could not open the attachment.'),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  final _modelAnchor = GlobalKey();

  Future<void> _chooseModel() async {
    final anchor = _modelAnchor.currentContext;
    if (anchor == null) return;
    final info = _modelInfo();
    final state = ref.read(aiProvider(widget.noteId));
    final effort = info.efforts.contains(state.active.effort)
        ? state.active.effort
        : '';
    final choice = await showModelPopover(
      context: context,
      anchor: anchor,
      current: info.id,
      effort: effort,
      effortsOf: (id) => id == info.id ? info.efforts : const [],
    );
    if (choice == null ||
        !mounted ||
        ref.read(aiProvider(widget.noteId)).busy) {
      return;
    }
    final notifier = ref.read(aiProvider(widget.noteId).notifier);
    final endpoint = choice.endpoint;
    final model = choice.model;
    if (model != null &&
        endpoint != null &&
        SettingsStore.endpointKey(endpoint) !=
            SettingsStore.endpointKey(ref.read(settingsProvider).aiBaseUrl)) {
      // A model from another provider's tab switches the provider too.
      final store = ref.read(settingsStoreProvider);
      ref
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(aiBaseUrl: endpoint, aiModel: model));
      ref
          .read(persistenceProvider)
          .write(
            'ai-model:$endpoint',
            () => store.setAiModelFor(endpoint, model),
          );
      ref.invalidate(aiModelsProvider);
    }
    if (model != null) notifier.configure(model: model);
    if (choice.effort != null) notifier.configure(effort: choice.effort);
    setState(() {});
  }

  static const _quick = <(String, String, IconData)>[
    (
      'Explain',
      'Explain this note clearly and briefly.',
      LucideIcons.lightbulb,
    ),
    (
      'Find bugs',
      'Review the code in this note and point out bugs or risky parts.',
      LucideIcons.bug,
    ),
    (
      'Improve',
      'Suggest improvements to the code or writing in this note.',
      LucideIcons.wandSparkles,
    ),
    (
      'Write tests',
      'Write unit tests for the code in this note.',
      LucideIcons.flaskConical,
    ),
    (
      'Summarize',
      'Summarize this note in a few bullet points.',
      LucideIcons.text,
    ),
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.removeListener(_scrollChanged);
    _scroll.dispose();
    _showLatest.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Answers already drawn on the canvas, keyed by `chatId:messageIndex`.
  final Set<String> _drawn = {};

  void _draw(String key, String answer) {
    final draw = widget.onCanvasDiagram;
    if (draw == null) return;
    if (draw(answer)) {
      setState(() => _drawn.add(key));
    } else {
      showToast(context, context.tr('This answer has no diagram to draw.'));
    }
  }

  String? get _instructions {
    final parts = [?_permission.instructions, ?widget.contextInstructions];
    return parts.isEmpty ? null : parts.join('\n\n');
  }

  /// Note text from before each edit applied in this session, so the card
  /// can offer Undo. Keyed by `chatId:messageIndex`.
  final Map<String, String> _beforeEdit = {};

  /// Writes the edit straight from the chat card (no extra review dialog:
  /// the card already shows the changed lines).
  void _approveEdit(int index) {
    final state = ref.read(aiProvider(widget.noteId));
    final apply = widget.onApplyEdit;
    final body = widget.noteBody;
    if (apply == null || body == null || index >= state.items.length) return;
    ref.read(persistenceProvider).flushEditors();
    final before = body();
    if (ref
        .read(aiProvider(widget.noteId).notifier)
        .applyNoteEdit(index, before, apply)) {
      _beforeEdit['${state.activeId}:$index'] = before;
      if (mounted) setState(() {});
    }
  }

  void _undoEdit(int index) {
    final state = ref.read(aiProvider(widget.noteId));
    final key = '${state.activeId}:$index';
    final previous = _beforeEdit[key];
    final apply = widget.onApplyEdit;
    final body = widget.noteBody;
    if (previous == null || apply == null || body == null) return;
    ref.read(persistenceProvider).flushEditors();
    final undone = ref
        .read(aiProvider(widget.noteId).notifier)
        .revertNoteEdit(index, body(), previous, apply);
    _beforeEdit.remove(key);
    if (!undone && mounted) {
      showToast(
        context,
        context.tr('The note changed after this edit, so it was not undone.'),
      );
    }
    if (mounted) setState(() {});
  }

  void _retryLast() {
    try {
      ref
          .read(aiProvider(widget.noteId).notifier)
          .retryLast(
            noteContext: _contextWithSources(),
            referenceContext: _references(),
            noteBody: widget.onApplyEdit == null || !_permission.edits
                ? null
                : widget.noteBody?.call(),
            capabilities: _modelInfo(),
            modeInstructions: _instructions,
          );
    } catch (e) {
      showToast(context, friendlyError(context, e));
    }
  }

  void _updateTrigger() {
    final next = _focus.hasFocus ? activeTrigger(_input.value) : null;
    if (next?.char == _trigger?.char &&
        next?.query == _trigger?.query &&
        next?.start == _trigger?.start) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _trigger = next;
      _highlight = 0;
    });
  }

  List<TokenSuggestion> _suggestions() {
    final trigger = _trigger;
    if (trigger == null) return const [];
    final q = trigger.query.toLowerCase();
    if (trigger.char == '/') {
      return [
        for (final c in _quick)
          if (context.tr(c.$1).toLowerCase().contains(q))
            TokenSuggestion(
              token: AiToken.command(context.tr(c.$2), context.tr(c.$1)),
              icon: c.$3,
              detail: context.tr(c.$2),
            ),
      ];
    }
    final lib = ref.read(libraryProvider);
    final taken = {
      for (final t in _input.tokens)
        if (t.note) t.id,
    };
    final mentioned = {
      for (final t in _input.tokens)
        if (t.connector) t.id,
    };
    final notes =
        lib.notes.values
            .where(
              (n) =>
                  !n.trashed &&
                  n.id != widget.noteId &&
                  !taken.contains(n.id) &&
                  n.displayTitle.toLowerCase().contains(q),
            )
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return [
      for (final c in _connections())
        if (!mentioned.contains(c.server.id) &&
            c.server.name.toLowerCase().contains(q))
          _connectorSuggestion(c),
      for (final n in notes.take(7))
        TokenSuggestion(
          token: AiToken.note(n.id, n.displayTitle),
          icon: n.kind == NoteKind.code
              ? LucideIcons.code
              : LucideIcons.fileText,
          detail: lib.notebook(n.notebookId)?.name ?? '',
        ),
    ];
  }

  /// Connected services, by name.
  List<McpConnection> _connections() =>
      [...?ref.read(mcpProvider).value?.connections.values]
        ..sort((a, b) => a.server.name.compareTo(b.server.name));

  int _enabledTools(McpConnection c) =>
      c.tools.where((t) => !c.disabled.contains(t.name)).length;

  TokenSuggestion _connectorSuggestion(McpConnection c) => TokenSuggestion(
    token: AiToken.connector(c.server.id, c.server.name, brand: c.server.brand),
    icon: LucideIcons.plug,
    leading: BrandLogo(mcpBrand(c.server.brand), Density.icon + 2),
    detail: mcpText(context, '{n} tools', {'n': _enabledTools(c)}),
  );

  /// Adds the connector as an `@` token at the caret (or the end).
  void _mentionConnector(String id) {
    final c = _connections().where((c) => c.server.id == id).firstOrNull;
    if (c == null) return;
    if (_input.tokens.any((t) => t.connector && t.id == id)) {
      _focus.requestFocus();
      return;
    }
    var at = _input.selection.isValid
        ? _input.selection.baseOffset
        : _input.text.length;
    at = at.clamp(0, _input.text.length);
    if (at > 0 && _input.text[at - 1].trim().isNotEmpty) {
      _input.value = TextEditingValue(
        text: _input.text.replaceRange(at, at, ' '),
        selection: TextSelection.collapsed(offset: at + 1),
      );
      at++;
    }
    _input.insertToken(_connectorSuggestion(c).token, at, at);
    _focus.requestFocus();
    _saveDraft();
  }

  /// Connectors named in the message: chips, plus `@Name` typed by hand or
  /// restored from a draft (only in plain text, never inside a note chip).
  Set<String> _mentionedConnectors() {
    final typed = _input.text.toLowerCase();
    return {
      for (final t in _input.tokens)
        if (t.connector) t.id,
      for (final c in _connections())
        if (RegExp(
          '(^|\\s)@${RegExp.escape(c.server.name.toLowerCase())}(?![\\w.-])',
        ).hasMatch(typed))
          c.server.id,
    };
  }

  void _pickSuggestion(TokenSuggestion item) {
    final trigger = _trigger;
    if (trigger == null) return;
    _input.insertToken(item.token, trigger.start, trigger.end);
    setState(() => _trigger = null);
    _focus.requestFocus();
  }

  KeyEventResult _menuKeys(FocusNode _, KeyEvent e) {
    if (_trigger == null || e is KeyUpEvent) return KeyEventResult.ignored;
    final items = _suggestions();
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      setState(() => _trigger = null);
      return KeyEventResult.handled;
    }
    if (items.isEmpty) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final step = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(() => _highlight = (_highlight + step) % items.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.tab) {
      _pickSuggestion(items[_highlight.clamp(0, items.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Rough token count of what the next request carries (4 chars ≈ 1 token).
  int _contextUsed(AiState state) {
    var chars =
        (widget.noteBody?.call().length ?? 2000) + (_references()?.length ?? 0);
    for (final i in state.items) {
      chars += i.text.length;
    }
    chars += _input.text.length;
    return chars ~/ 4;
  }

  /// The prompt the model receives: command tokens become their
  /// instructions, note tokens stay as `@Title` and join the sources.
  String _expandedPrompt() {
    final commands = [
      for (final t in _input.tokens)
        if (t.command) t.id,
    ];
    final words = StringBuffer();
    var i = 0;
    for (final unit in _input.text.split('')) {
      if (unit == TokenTextController.mark) {
        final t = i < _input.tokens.length ? _input.tokens[i] : null;
        i++;
        if (t != null && !t.command) words.write(t.text);
      } else {
        words.write(unit);
      }
    }
    final rest = words.toString().trim();
    return [...commands, if (rest.isNotEmpty) rest].join('\n\n');
  }

  void _send([String? text]) {
    if (ref.read(aiProvider(widget.noteId)).busy) return;
    final value = (text ?? _expandedPrompt()).trim();
    if (_picking || value.isEmpty && _attachments.isEmpty) return;
    final mentioned = text != null
        ? const <String>[]
        : [
            for (final t in _input.tokens)
              if (t.note) t.id,
          ];
    final connectors = text != null ? const <String>{} : _mentionedConnectors();
    final added = mentioned.where((id) => !_sourceIds.contains(id)).toList();
    _sourceIds.addAll(added);
    try {
      ref
          .read(aiProvider(widget.noteId).notifier)
          .send(
            value,
            noteContext: _contextWithSources(),
            referenceContext: _references(),
            noteBody: widget.onApplyEdit == null || !_permission.edits
                ? null
                : widget.noteBody?.call(),
            attachments: List.of(_attachments),
            capabilities: _modelInfo(),
            modeInstructions: _instructions,
            connectors: connectors,
          );
    } catch (e) {
      _sourceIds.removeAll(added);
      showToast(context, friendlyError(context, e));
      return;
    }
    setState(() {
      _attachments.clear();
      _trigger = null;
    });
    _input.clear();
    _focus.requestFocus();
    _followTail = true;
    _toBottom();
  }

  void _toBottom() {
    if (_tailScheduled) return;
    _tailScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tailScheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      if (_followTail && !_scroll.position.isScrollingNotifier.value) {
        _scrollingToTail = true;
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
        _scrollingToTail = false;
      }
      _updateLatestButton();
    });
  }

  Future<void> _conversationAction(String action) async {
    if (action == 'close') {
      widget.onClose();
      return;
    }
    if (action == 'settings') {
      showSettingsDialog(context, initialTab: 2);
      return;
    }
    final ok = await confirmAction(
      context,
      title: context.tr(
        action == 'delete' ? 'Delete conversation?' : 'Clear conversation?',
      ),
      message: context.tr(
        'This removes the saved messages in this conversation.',
      ),
    );
    if (!ok || !mounted) return;
    final notifier = ref.read(aiProvider(widget.noteId).notifier);
    if (action == 'delete') {
      notifier.deleteChat();
      _restoreDraft();
    } else {
      notifier.clear();
      _attachments.clear();
      _input.clear();
      _saveDraft();
    }
    setState(() {});
  }

  void _selectChat(String id) {
    ref.read(aiProvider(widget.noteId).notifier).selectChat(id);
    _restoreDraft();
    setState(() {});
  }

  void _addAction(String action) {
    switch (action) {
      case 'files':
        _pickFiles();
      case 'sources':
        _pickSources();
      default:
        final quick = _quick.where((q) => q.$1 == action).firstOrNull;
        if (quick != null) _send(context.tr(quick.$2));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final state = ref.watch(aiProvider(widget.noteId));
    _restoreDraft();
    final settings = ref.watch(settingsProvider);
    ref.watch(aiModelsProvider);
    final info = _modelInfo();
    final started = state.items.isNotEmpty;
    ref.listen(aiProvider(widget.noteId), (previous, next) {
      _toBottom();
      // Full access: the proposal is written as soon as the reply ends.
      if (_permission.autoApply &&
          previous != null &&
          previous.busy &&
          !next.busy &&
          next.items.isNotEmpty &&
          next.items.last.edit?.status == AiEditStatus.pending) {
        final index = next.items.length - 1;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _approveEdit(index);
        });
      }
      // Full access on a canvas: a finished diagram is drawn right away.
      if (widget.onCanvasDiagram != null &&
          _permission.autoApply &&
          previous != null &&
          previous.busy &&
          !next.busy &&
          next.items.isNotEmpty &&
          next.items.last.role == ChatRole.assistant &&
          !next.items.last.isError &&
          next.items.last.text.contains('```$canvasAiFence')) {
        final key = '${next.activeId}:${next.items.length - 1}';
        final text = next.items.last.text;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_drawn.contains(key)) _draw(key, text);
        });
      }
    });
    final noteTitle = widget.noteTitle;

    final key = ref.read(settingsStoreProvider).aiApiKeyFor(settings.aiBaseUrl);
    final local =
        settings.aiBaseUrl.contains('localhost') ||
        settings.aiBaseUrl.contains('127.0.0.1');
    final needsSetup = key.isEmpty && !local;

    return Container(
      width: widget.width,
      decoration: BoxDecoration(
        color: p.editorBg,
        border: Border(left: BorderSide(color: p.separator)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, state, started),
          Divider(height: 1, thickness: 1, color: p.separator),
          if (needsSetup)
            _SetupBanner(
              onOpen: () => showSettingsDialog(context, initialTab: 2),
            ),
          Expanded(
            child: state.items.isEmpty
                ? _Empty(
                    quick: [_quick[4], _quick[0], _quick[2]],
                    onPick: _send,
                  )
                : _messageList(context, state),
          ),
          _composer(context, state, info, noteTitle),
        ],
      ),
    );
  }

  Future<void> _renameChat(String id) async {
    final chat = ref
        .read(aiProvider(widget.noteId))
        .conversations
        .where((c) => c.id == id)
        .firstOrNull;
    if (chat == null) return;
    final name = await promptText(
      context,
      title: context.tr('Rename chat'),
      initial: chat.title,
      hint: context.tr('Chat name'),
    );
    if (name == null || !mounted) return;
    ref.read(aiProvider(widget.noteId).notifier).renameChat(id, name);
  }

  Future<void> _deleteChat(String id) async {
    final ok = await confirmAction(
      context,
      title: context.tr('Delete conversation?'),
      message: context.tr(
        'This removes the saved messages in this conversation.',
      ),
    );
    if (!ok || !mounted) return;
    final notifier = ref.read(aiProvider(widget.noteId).notifier);
    final active = ref.read(aiProvider(widget.noteId)).activeId == id;
    notifier.deleteChat(id);
    if (active) _restoreDraft();
    setState(() {});
  }

  /// Notion-style header: the chat title opens the history on the left;
  /// new chat and the ⋯ menu sit on the right.
  Widget _header(BuildContext context, AiState state, bool started) {
    final p = context.palette;
    final title = started ? state.active.title : context.tr('New AI chat');
    return WindowDragArea(
      child: SizedBox(
        height: Density.toolbar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
          child: Row(
            spacing: Sp.xs,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AiChatTitleButton(
                    title: title,
                    conversations: state.conversations,
                    activeId: state.activeId,
                    activeCount: state.items.length,
                    onSelect: _selectChat,
                    onNew: _newChat,
                    onRename: _renameChat,
                    onDelete: _deleteChat,
                  ),
                ),
              ),
              AppIconButton(
                key: const ValueKey('ai-new-chat'),
                icon: LucideIcons.squarePen,
                tooltip: context.tr('New chat'),
                onPressed: _newChat,
              ),
              PopupMenuButton<String>(
                key: const ValueKey('ai-chat-options'),
                borderRadius: BorderRadius.circular(Rad.md),
                tooltip: context.tr('Conversation options'),
                position: PopupMenuPosition.under,
                style: _menuButtonStyle(),
                icon: Icon(
                  LucideIcons.ellipsis,
                  color: p.textMuted,
                  size: Density.icon,
                ),
                onSelected: _conversationAction,
                itemBuilder: (_) => [
                  _menuItem(
                    context,
                    'clear',
                    LucideIcons.eraser,
                    'Clear conversation',
                    enabled: started,
                  ),
                  _menuItem(
                    context,
                    'delete',
                    LucideIcons.trash2,
                    'Delete conversation',
                    danger: true,
                  ),
                  const PopupMenuDivider(),
                  _menuItem(
                    context,
                    'settings',
                    LucideIcons.settings,
                    'AI settings',
                  ),
                  _menuItem(context, 'close', LucideIcons.x, 'Close assistant'),
                ],
              ),
              if (widget.reserveCaption) const CaptionSpace(),
            ],
          ),
        ),
      ),
    );
  }

  ButtonStyle _menuButtonStyle() => IconButton.styleFrom(
    fixedSize: const Size.square(Density.controlSm),
    minimumSize: const Size.square(Density.controlSm),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: EdgeInsets.zero,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rad.sm)),
  );

  Widget _messageList(BuildContext context, AiState state) {
    final p = context.palette;
    return Stack(
      children: [
        Positioned.fill(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (notification) {
              if (notification.depth == 0) _toBottom();
              return false;
            },
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                key: const ValueKey('ai-message-scroll'),
                controller: _scroll,
                primary: false,
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.lg, Sp.lg, 48),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _messages(state),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 8,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<bool>(
            valueListenable: _showLatest,
            builder: (context, show, _) => AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : Motion.normal,
              child: !show
                  ? const SizedBox.shrink()
                  : Center(
                      child: Material(
                        color: p.surface.withValues(alpha: 1),
                        elevation: 3,
                        shadowColor: Colors.black.withValues(alpha: 0.12),
                        shape: CircleBorder(side: BorderSide(color: p.border)),
                        child: IconButton(
                          key: const ValueKey('ai-jump-to-latest'),
                          tooltip: context.tr('Jump to latest message'),
                          onPressed: _jumpToLatest,
                          icon: Icon(
                            LucideIcons.arrowDown,
                            color: p.textMuted,
                            size: 19,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _composer(
    BuildContext context,
    AiState state,
    AiModel info,
    String noteTitle,
  ) {
    final p = context.palette;
    final busy = state.busy;
    final effort = info.efforts.contains(state.active.effort)
        ? state.active.effort
        : '';
    const radius = 20.0;
    final suggestions = _trigger == null ? null : _suggestions();
    final connections = [...?ref.watch(mcpProvider).value?.connections.values]
      ..sort((a, b) => a.server.name.compareTo(b.server.name));

    final input = Focus(
      onKeyEvent: _menuKeys,
      skipTraversal: true,
      canRequestFocus: false,
      child: CallbackShortcuts(
        bindings: {
          // With the @ or / menu open, Enter picks the highlighted item
          // (this binding sees the key before the menu's handler does).
          const SingleActivator(LogicalKeyboardKey.enter): () {
            final items = _trigger == null
                ? const <TokenSuggestion>[]
                : _suggestions();
            if (items.isEmpty) {
              _send();
            } else {
              _pickSuggestion(items[_highlight.clamp(0, items.length - 1)]);
            }
          },
        },
        child: TextField(
          key: const ValueKey('ai-input'),
          controller: _input,
          focusNode: _focus,
          minLines: 1,
          maxLines: 8,
          textInputAction: TextInputAction.newline,
          style: TextStyle(color: p.text, fontSize: Fs.small, height: 1.55),
          decoration: InputDecoration(
            hintText: connections.isEmpty
                ? context.tr(
                    'Ask about this note. @ adds a note, / runs a command',
                  )
                : mcpText(
                    context,
                    'Ask about this note. @ adds a note or connector, / runs a command',
                  ),
            hintStyle: TextStyle(color: p.textFaint),
            hintMaxLines: 2,
            filled: false,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: Sp.xs,
              vertical: Sp.sm,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
    );

    // Narrow panels drop the pill labels and keep their icons.
    final controls = LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 300;
        return Row(
          spacing: Sp.xs,
          children: [
            PopupMenuButton<String>(
              key: const ValueKey('ai-add'),
              tooltip: context.tr('Add context'),
              enabled: !busy && !_picking,
              borderRadius: BorderRadius.circular(Rad.pill),
              position: PopupMenuPosition.over,
              padding: EdgeInsets.zero,
              onSelected: _addAction,
              itemBuilder: (_) => [
                _menuItem(
                  context,
                  'files',
                  LucideIcons.paperclip,
                  'Attach files',
                ),
                _menuItem(
                  context,
                  'sources',
                  LucideIcons.libraryBig,
                  'Choose source notes',
                ),
                const PopupMenuDivider(),
                for (final q in _quick) _menuItem(context, q.$1, q.$3, q.$1),
              ],
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Container(
                  width: Density.controlSm,
                  height: Density.controlSm,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: p.border),
                  ),
                  child: Icon(
                    LucideIcons.plus,
                    size: Density.icon,
                    color: busy || _picking ? p.textFaint : p.textMuted,
                  ),
                ),
              ),
            ),
            PopupMenuButton<AiPermission>(
              key: const ValueKey('ai-permission'),
              tooltip: context.tr('Permissions'),
              enabled: !busy,
              borderRadius: BorderRadius.circular(Rad.pill),
              position: PopupMenuPosition.over,
              constraints: const BoxConstraints(minWidth: 320, maxWidth: 380),
              onSelected: (value) => setState(() => _permission = value),
              itemBuilder: (_) => [
                for (final mode in AiPermission.values)
                  AppMenuItem(
                    key: ValueKey('ai-permission-${mode.name}'),
                    value: mode,
                    height: 56,
                    checked: mode == _permission,
                    child: Row(
                      spacing: Sp.md,
                      children: [
                        Icon(
                          mode.icon,
                          size: Density.icon,
                          color: mode == AiPermission.full
                              ? p.warning
                              : p.textMuted,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                context.tr(mode.label),
                                style: const TextStyle(
                                  fontSize: Fs.small,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                context.tr(mode.description),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: Fs.caption,
                                  color: p.textMuted,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: _ToolbarPill(
                  icon: _permission.icon,
                  label: context.tr(switch (_permission) {
                    AiPermission.ask => 'Ask',
                    AiPermission.readOnly => 'Read only',
                    AiPermission.plan => 'Plan',
                    AiPermission.full => 'Full access',
                  }),
                  enabled: !busy,
                  accent: _permission != AiPermission.ask,
                  compact: compact,
                ),
              ),
            ),
            if (connections.isNotEmpty)
              PopupMenuButton<String>(
                key: const ValueKey('ai-connectors'),
                tooltip: '',
                enabled: !busy,
                borderRadius: BorderRadius.circular(Rad.pill),
                position: PopupMenuPosition.over,
                constraints: const BoxConstraints(minWidth: 240, maxWidth: 320),
                onSelected: (id) => id == '_manage'
                    ? showSettingsDialog(
                        context,
                        initialTab: connectorsSettingsTab,
                      )
                    : _mentionConnector(id),
                itemBuilder: (_) => [
                  PopupMenuItem<String>(
                    enabled: false,
                    height: 28,
                    child: Text(
                      mcpText(context, 'Use in this message'),
                      style: TextStyle(
                        color: p.textFaint,
                        fontSize: Fs.caption,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  for (final c in connections)
                    AppMenuItem(
                      key: ValueKey('ai-connector-${c.server.id}'),
                      value: c.server.id,
                      height: 38,
                      child: Row(
                        spacing: Sp.md,
                        children: [
                          BrandLogo(mcpBrand(c.server.brand), 20),
                          Expanded(
                            child: Text(
                              c.server.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.text,
                                fontSize: Fs.small,
                              ),
                            ),
                          ),
                          Text(
                            mcpText(context, '{n} tools', {
                              'n': _enabledTools(c),
                            }),
                            style: TextStyle(
                              color: p.textFaint,
                              fontSize: Fs.caption,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const PopupMenuDivider(),
                  _menuItem(
                    context,
                    '_manage',
                    LucideIcons.settings2,
                    mcpText(context, 'Manage connectors'),
                  ),
                ],
                child: Tooltip(
                  message: mcpText(context, 'Connected: {names}', {
                    'names': connections.map((c) => c.server.name).join(', '),
                  }),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: _ConnectorsPill(
                      brands: [for (final c in connections) c.server.brand],
                      enabled: !busy,
                      compact: compact,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: Sp.xs,
                children: [
                  Flexible(
                    child: Tooltip(
                      message: context.tr('Choose model'),
                      child: Material(
                        key: _modelAnchor,
                        color: Colors.transparent,
                        child: InkWell(
                          mouseCursor: WidgetStateMouseCursor.clickable,
                          key: const ValueKey('ai-model'),
                          borderRadius: BorderRadius.circular(Rad.pill),
                          hoverColor: p.fill,
                          onTap: busy ? null : _chooseModel,
                          child: _ToolbarPill(
                            icon: compact
                                ? null
                                : info.efforts.isEmpty
                                ? MarkbitIcons.ai
                                : LucideIcons.brain,
                            label: info.efforts.isEmpty
                                ? info.name
                                : '${info.name} ${effortLabel(context, effort)}',
                            enabled: !busy,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (busy)
              _sendButton(
                context,
                icon: LucideIcons.square,
                tooltip: context.tr('Stop'),
                onTap: () =>
                    ref.read(aiProvider(widget.noteId).notifier).stop(),
              )
            else
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _input,
                builder: (context, value, _) {
                  final enabled =
                      !_picking &&
                      (value.text.trim().isNotEmpty || _attachments.isNotEmpty);
                  return _sendButton(
                    context,
                    icon: LucideIcons.arrowUp,
                    tooltip: context.tr('Send'),
                    onTap: enabled ? _send : null,
                  );
                },
              ),
          ],
        );
      },
    );

    final card = ListenableBuilder(
      listenable: _focus,
      builder: (context, child) => AnimatedContainer(
        key: const ValueKey('ai-composer'),
        duration: Motion.fast,
        decoration: BoxDecoration(
          color: p.bgPrimary,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: _focus.hasFocus && !busy ? p.borderBtnHover : p.border,
          ),
          boxShadow: p.isDark
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x0D000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
        ),
        padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.sm, Sp.sm),
        child: child,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_attachments.isNotEmpty)
            ComposerAttachmentStrip(
              files: _attachments,
              onRemove: busy
                  ? null
                  : (file) {
                      setState(() => _attachments.remove(file));
                      _saveDraft();
                    },
            ),
          if (_sourceIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Sp.sm),
              child: Wrap(
                spacing: Sp.xs,
                runSpacing: Sp.xs,
                children: [
                  for (final id in _sourceIds)
                    _ContextChip(
                      icon: LucideIcons.fileText,
                      label:
                          ref.watch(
                            libraryProvider.select(
                              (l) => l.notes[id]?.displayTitle,
                            ),
                          ) ??
                          context.tr('Deleted note'),
                      tooltip: context.tr('Source note (read only)'),
                      onRemove: busy
                          ? null
                          : () => setState(() => _sourceIds.remove(id)),
                    ),
                ],
              ),
            ),
          input,
          const SizedBox(height: Sp.xs),
          controls,
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.md, Sp.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (suggestions != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.sm),
              child: TokenSuggestionMenu(
                title: _trigger!.char == '/'
                    ? context.tr('Commands')
                    : suggestions.any((s) => s.token.connector)
                    ? mcpText(context, 'Connectors and notes')
                    : context.tr('Notes'),
                items: suggestions,
                highlighted: suggestions.isEmpty
                    ? 0
                    : _highlight.clamp(0, suggestions.length - 1),
                onPick: _pickSuggestion,
                onHover: (i) => setState(() => _highlight = i),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: Sp.lg),
              child: ComposerStatusTab(
                noteTitle: noteTitle,
                used: _contextUsed(state),
                limit: 128000,
                sources: _sourceIds.length,
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -1),
            child: AppComposerLoader(active: busy, radius: radius, child: card),
          ),
        ],
      ),
    );
  }

  Widget _sendButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    final p = context.palette;
    return Tooltip(
      message: tooltip,
      child: AppPressable(
        semanticLabel: tooltip,
        onTap: onTap,
        builder: (context, state) => AppFocusRing(
          visible: state.focused,
          radius: Rad.pill,
          color: p.focusRing,
          child: Container(
            width: Density.controlSm,
            height: Density.controlSm,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: state.disabled ? p.fill : p.accent,
            ),
            child: Icon(
              icon,
              size: Density.icon,
              color: state.disabled ? p.textFaint : p.onAccent,
            ),
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
    BuildContext context,
    String value,
    IconData icon,
    String label, {
    bool enabled = true,
    bool danger = false,
  }) {
    final p = context.palette;
    final color = danger ? p.danger : p.text;
    return AppMenuItem(
      value: value,
      enabled: enabled,
      height: 38,
      child: Row(
        children: [
          Icon(icon, size: 17, color: danger ? p.danger : p.textMuted),
          const SizedBox(width: Sp.md),
          Flexible(
            child: Text(
              context.tr(label),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: Fs.small),
            ),
          ),
        ],
      ),
    );
  }
}

/// The connected services, as up to three overlapping logos, in the
/// composer toolbar.
class _ConnectorsPill extends StatelessWidget {
  const _ConnectorsPill({
    required this.brands,
    required this.enabled,
    required this.compact,
  });

  final List<String?> brands;
  final bool enabled, compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = enabled ? p.textMuted : p.textFaint;
    const size = 18.0, step = 11.0;
    final shown = brands.take(3).toList();
    return Container(
      height: Density.controlSm,
      padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size + step * (shown.length - 1),
            height: size,
            child: Stack(
              children: [
                for (final (i, brand) in shown.indexed)
                  Positioned(
                    left: i * step,
                    child: Opacity(
                      opacity: enabled ? 1 : .5,
                      child: BrandLogo(mcpBrand(brand), size),
                    ),
                  ),
              ],
            ),
          ),
          if (!compact && brands.length > shown.length) ...[
            const SizedBox(width: 4),
            Text(
              '+${brands.length - shown.length}',
              style: TextStyle(
                color: color,
                fontSize: Fs.caption,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(width: 3),
          Icon(LucideIcons.chevronDown, size: 12, color: color),
        ],
      ),
    );
  }
}

class _ToolbarPill extends StatelessWidget {
  const _ToolbarPill({
    required this.label,
    required this.enabled,
    this.icon,
    this.accent = false,
    this.compact = false,
  });

  final String label;

  /// Shows only the icon (and chevron) when an icon is given.
  final bool compact;
  final bool enabled, accent;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = !enabled
        ? p.textFaint
        : accent
        ? p.accentText
        : p.textMuted;
    return Container(
      height: Density.controlSm,
      padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
      decoration: accent
          ? BoxDecoration(
              color: p.accent.withValues(alpha: p.isDark ? .16 : .08),
              borderRadius: BorderRadius.circular(Rad.pill),
            )
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: Density.iconSm, color: color),
            if (!compact) const SizedBox(width: 5),
          ],
          if (!compact || icon == null)
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: Fs.caption,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          const SizedBox(width: 3),
          Icon(LucideIcons.chevronDown, size: 12, color: color),
        ],
      ),
    );
  }
}

/// What the next message will include: the note, source notes, files.
class _ContextChip extends StatelessWidget {
  const _ContextChip({
    required this.icon,
    required this.label,
    required this.tooltip,
    this.onRemove,
  });
  final IconData icon;
  final String label, tooltip;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: tooltip,
      child: Container(
        height: 24,
        padding: EdgeInsets.only(left: 6, right: onRemove == null ? 8 : 2),
        decoration: BoxDecoration(
          color: p.fill,
          borderRadius: BorderRadius.circular(Rad.sm),
          border: Border.all(color: p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: p.textMuted),
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.text, fontSize: Fs.caption),
              ),
            ),
            if (onRemove != null)
              InkWell(
                mouseCursor: WidgetStateMouseCursor.clickable,
                borderRadius: BorderRadius.circular(Rad.sm),
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(LucideIcons.x, size: 13, color: p.textMuted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SetupBanner extends StatelessWidget {
  const _SetupBanner({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsets.all(Sp.md),
      padding: const EdgeInsets.all(Sp.md),
      decoration: BoxDecoration(
        color: p.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(Rad.md),
        border: Border.all(color: p.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.keyRound, size: 18, color: p.warning),
          const SizedBox(width: Sp.sm),
          Expanded(
            child: Text(
              context.tr('Add an API key to use the assistant.'),
              style: TextStyle(color: p.text, fontSize: Fs.small),
            ),
          ),
          TextButton(onPressed: onOpen, child: Text(context.tr('Settings'))),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.quick, required this.onPick});
  final List<(String, String, IconData)> quick;
  final void Function(String prompt) onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(Sp.lg),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 2 * Sp.lg).clamp(
              0,
              double.infinity,
            ),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: Density.toolbar,
                  height: Density.toolbar,
                  decoration: Squircle.decoration(Rad.lg, color: p.fill),
                  child: Icon(MarkbitIcons.ai, size: 20, color: p.textMuted),
                ),
                const SizedBox(height: Sp.md),
                Text(
                  context.tr('Ask about this note'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.text,
                    fontSize: Fs.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: Sp.md),
                Text(
                  context.tr('Quick actions'),
                  style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
                ),
                const SizedBox(height: Sp.xs),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: Sp.xs,
                  runSpacing: Sp.xs,
                  children: [
                    for (final q in quick)
                      Tooltip(
                        message: context.tr(q.$2),
                        child: ActionChip(
                          mouseCursor: WidgetStateMouseCursor.clickable,
                          avatar: Icon(
                            q.$3,
                            size: Density.iconSm,
                            color: p.textMuted,
                          ),
                          backgroundColor: p.editorBg,
                          side: BorderSide(color: p.border),
                          shape: Squircle.border(Rad.sm),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: Sp.xs,
                          ),
                          label: Text(
                            context.tr(q.$1),
                            style: TextStyle(
                              color: p.text,
                              fontSize: Fs.caption,
                            ),
                          ),
                          onPressed: () => onPick(context.tr(q.$2)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Bubble extends ConsumerWidget {
  const _Bubble({
    required this.item,
    required this.noteId,
    required this.streaming,
    required this.onInsert,
    required this.canApprove,
    required this.onApprove,
    required this.onDecline,
    this.onRetry,
    this.onRegenerate,
    this.answered = false,
    this.onAnswer,
    this.onUndo,
    this.onDraw,
    this.drawn = false,
  });
  final VoidCallback? onRetry, onRegenerate, onUndo;

  /// Draws this answer's diagram on the canvas; null outside canvases.
  final VoidCallback? onDraw;
  final bool drawn;
  final bool answered;
  final ValueChanged<String>? onAnswer;
  final bool canApprove;
  final VoidCallback onApprove, onDecline;
  final String noteId;
  final AiChatItem item;
  final bool streaming;
  final void Function(String text) onInsert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;

    if (item.role == ChatRole.user) {
      return LayoutBuilder(
        builder: (context, constraints) => Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * .8),
            padding: const EdgeInsets.symmetric(
              horizontal: Sp.md,
              vertical: Sp.sm,
            ),
            decoration: BoxDecoration(
              color: p.fill,
              borderRadius: BorderRadius.circular(Rad.lg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.attachments.isNotEmpty) ...[
                  for (final file in item.attachments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: file.isImage
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(Rad.md),
                              child: CoverImage(
                                data: file.data,
                                height: 110,
                                width: 240,
                              ),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(LucideIcons.fileText, size: 16),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    file.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                    ),
                ],
                SelectableText(
                  item.text,
                  style: TextStyle(
                    color: p.text,
                    fontSize: Fs.body,
                    height: Fs.lineHeight(Fs.body),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (item.isError) {
      return Container(
        padding: const EdgeInsets.all(Sp.md),
        decoration: BoxDecoration(
          color: p.errorBg.withValues(alpha: p.isDark ? .5 : .6),
          borderRadius: BorderRadius.circular(Rad.lg),
          border: Border.all(color: p.errorFg.withValues(alpha: .2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(LucideIcons.circleAlert, size: 18, color: p.errorFg),
                const SizedBox(width: Sp.sm),
                Expanded(
                  child: SelectableText(
                    item.text,
                    style: TextStyle(color: p.text, fontSize: Fs.small),
                  ),
                ),
              ],
            ),
            if (onRetry != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(LucideIcons.refreshCw, size: 16),
                  label: Text(context.tr('Retry this request')),
                ),
              ),
          ],
        ),
      );
    }

    // While nothing is written yet, the activity log above shows what the
    // assistant is doing.
    if (item.text.isEmpty) return const SizedBox.shrink();

    // Structured fences render as agent cards.
    Widget? agentCard(CodeSegment segment) => switch (segment.info) {
      aiThinkingFence => _ThinkingBlock(
        summary: segment.code,
        streaming: streaming,
      ),
      aiStepsFence => AiAgentProgress(
        source: segment.code,
        streaming: streaming,
      ),
      aiTasksFence => AiTaskList(source: segment.code, streaming: streaming),
      aiSearchFence => AiWebSearch(source: segment.code, streaming: streaming),
      aiQuestionsFence => switch (AiQuestion.parse(segment.code)) {
        final questions when questions.isNotEmpty => AiQuestionnaire(
          questions: questions,
          answered: answered,
          enabled: !streaming && onAnswer != null,
          onComplete: (text) => onAnswer?.call(text),
        ),
        _ when streaming => Padding(
          padding: const EdgeInsets.symmetric(vertical: Sp.sm),
          child: AppAgentThinking(
            label: context.tr('Preparing questions'),
            showTimer: false,
          ),
        ),
        _ => const SizedBox.shrink(),
      },
      _ => null,
    };

    final segments = splitSegments(item.text);
    final answer = _answerWithoutProgress(item.text, segments);
    if (item.edit case final edit?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final segment in segments)
            if (segment is CodeSegment && agentCard(segment) != null)
              agentCard(segment)!,
          AiEditCard(
            edit: edit,
            canApprove: canApprove,
            onApply: onApprove,
            onReject: onDecline,
            onUndo: onUndo,
          ),
        ],
      );
    }
    // Incomplete/stopped responses never expose a runnable or insertable action.
    if (item.text.contains('```markbit-edit')) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            streaming
                ? 'Preparing a note change…'
                : 'The note change was not completed. Ask the assistant to try again.',
          ),
          style: TextStyle(color: p.textMuted),
        ),
      );
    }

    final body = TextStyle(color: p.text, fontSize: Fs.body, height: 1.6);
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: body,
      code: AppTheme.mono(
        size: 12.5,
        color: p.synString,
        height: 1.4,
      ).copyWith(backgroundColor: p.codeBg),
      a: TextStyle(color: p.accent),
      h1: body.copyWith(fontSize: Fs.dialogTitle, fontWeight: FontWeight.w600),
      h2: body.copyWith(fontSize: Fs.title, fontWeight: FontWeight.w600),
      h3: body.copyWith(fontSize: Fs.body, fontWeight: FontWeight.w600),
      strong: body.copyWith(fontWeight: FontWeight.w600),
      listBulletPadding: const EdgeInsets.only(right: 6),
      listBullet: body,
      blockSpacing: 8,
    );

    // Answers rise in softly once, then stay put while streaming.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.slow,
      curve: Motion.out,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - t)),
          child: child,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectionArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final s in segments)
                  switch (s) {
                    TextSegment(:final text) when text.trim().isNotEmpty =>
                      MarkdownBody(
                        data: text,
                        styleSheet: sheet,
                        extensionSet: md.ExtensionSet.gitHubFlavored,
                        // Answers can be steered by text the model read;
                        // they never load an image from elsewhere.
                        imageBuilder: safeMarkdownImage,
                        onTapLink: (label, href, title) =>
                            _openChatLink(context, href),
                      ),
                    TextSegment() => const SizedBox.shrink(),
                    // Agent cards are controls, not prose: keep them out of
                    // the selection so their rows show the hand cursor.
                    final CodeSegment c when agentCard(c) != null =>
                      SelectionContainer.disabled(child: agentCard(c)!),
                    CodeSegment(:final info, :final code)
                        when info.toLowerCase() == canvasAiFence =>
                      SelectionContainer.disabled(
                        child: CanvasDiagramCard(
                          source: code,
                          streaming: streaming,
                          drawn: drawn,
                          onDraw: onDraw,
                        ),
                      ),
                    CodeSegment(:final info, :final code)
                        when aiVisual(info, code) != null =>
                      VisualBlockView(source: aiVisual(info, code)!.json),
                    CodeSegment(:final info, :final code)
                        when info.toLowerCase() == 'mermaid' &&
                            MermaidDiagram.parse(code) != null =>
                      MermaidView(
                        diagram: MermaidDiagram.parse(code)!,
                        source: code,
                      ),
                    CodeSegment(:final info, :final code) => CodeBlockView(
                      info: info,
                      code: code,
                      noteId: noteId,
                      onRun: (lang, c) => ref
                          .read(noteRunnerProvider(noteId).notifier)
                          .run(
                            languageName: lang,
                            code: c,
                            sourceLabel: context.tr('AI snippet'),
                          ),
                    ),
                  },
              ],
            ),
          ),
          if (!streaming && answerSources(answer).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Sp.sm),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AiSourcesRow(sources: answerSources(answer)),
              ),
            ),
          if (!streaming)
            Padding(
              padding: const EdgeInsets.only(top: Sp.xs),
              child: Wrap(
                spacing: 2,
                children: [
                  if (answer.isNotEmpty)
                    _MessageAction(
                      icon: LucideIcons.copy,
                      tooltip: context.tr('Copy'),
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: answer));
                        showToast(context, context.tr('Copied'));
                      },
                    ),
                  if (answer.isNotEmpty)
                    _MessageAction(
                      icon: LucideIcons.filePlus,
                      label: context.tr('Insert into note'),
                      tooltip: context.tr('Insert into note'),
                      onTap: () => onInsert(prepareAiNote(answer)),
                    ),
                  if (onRegenerate != null)
                    _MessageAction(
                      icon: LucideIcons.refreshCw,
                      tooltip: context.tr('Regenerate'),
                      onTap: onRegenerate!,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _answerWithoutProgress(String text, List<BodySegment> segments) {
  final progress = segments
      .whereType<CodeSegment>()
      .where((segment) => aiStructuredFences.contains(segment.info))
      .toList();
  if (progress.isEmpty) return text;

  final lines = text.split('\n');
  for (final segment in progress.reversed) {
    lines.removeRange(segment.startLine, segment.endLine + 1);
  }
  return lines.join('\n').trim();
}

Future<void> _openChatLink(BuildContext context, String? href) async {
  if (externalLink(href) == null) return;
  if (await openExternalLink(href)) return;
  if (context.mounted) showToast(context, context.tr('Could not open link'));
}

/// The assistant's user-facing approach summary: a quiet line with a guide
/// bar on the left. While the answer streams it shows the Agent Thinking
/// loader; afterwards the summary folds away behind a chevron.
class _ThinkingBlock extends StatefulWidget {
  const _ThinkingBlock({this.summary = '', this.streaming = false});

  final String summary;
  final bool streaming;

  @override
  State<_ThinkingBlock> createState() => _ThinkingBlockState();
}

class _ThinkingBlockState extends State<_ThinkingBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(
      context,
    ).textTheme.bodyMedium!.copyWith(color: p.textMuted, fontSize: Fs.small);
    final available = widget.summary.trim().isNotEmpty;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Container(
      margin: const EdgeInsets.only(bottom: Sp.sm),
      padding: const EdgeInsets.only(left: Sp.md),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: p.border, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppPressable(
            onTap: available
                ? () => setState(() => _expanded = !_expanded)
                : null,
            pressScale: 1,
            builder: (context, st) => Padding(
              padding: const EdgeInsets.symmetric(vertical: Sp.xs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.streaming)
                    AppAgentThinking(
                      label: context.tr('Thinking'),
                      showTimer: false,
                    )
                  else
                    Text(
                      context.tr('Reasoning summary'),
                      style: text.copyWith(
                        color: st.hovered ? p.text : p.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  if (available) ...[
                    const SizedBox(width: Sp.xs),
                    AnimatedRotation(
                      turns: _expanded ? .25 : 0,
                      duration: Motion.normal,
                      child: Icon(
                        LucideIcons.chevronRight,
                        size: Density.iconSm,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : Motion.normal,
            curve: Motion.curve,
            alignment: Alignment.topLeft,
            child: available && _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(0, Sp.xs, Sp.sm, Sp.sm),
                    child: MarkdownBody(
                      data: widget.summary,
                      styleSheet: MarkdownStyleSheet.fromTheme(
                        Theme.of(context),
                      ).copyWith(p: text.copyWith(height: 1.5)),
                      extensionSet: md.ExtensionSet.gitHubFlavored,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _MessageAction extends StatelessWidget {
  const _MessageAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.label,
  });
  final IconData icon;
  final String tooltip;
  final String? label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final child = InkWell(
      mouseCursor: WidgetStateMouseCursor.clickable,
      borderRadius: BorderRadius.circular(Rad.md),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: p.textMuted),
            if (label != null) ...[
              const SizedBox(width: 5),
              Text(
                label!,
                style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
              ),
            ],
          ],
        ),
      ),
    );
    return label == null ? Tooltip(message: tooltip, child: child) : child;
  }
}
