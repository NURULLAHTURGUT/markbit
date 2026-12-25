part of 'task_dashboard.dart';

class _TaskCapture extends ConsumerStatefulWidget {
  const _TaskCapture();
  @override
  ConsumerState<_TaskCapture> createState() => _TaskCaptureState();
}

class _TaskCaptureState extends ConsumerState<_TaskCapture> {
  final _text = TextEditingController();
  String? _target;
  DateTime? _date;
  TaskPriority _priority = TaskPriority.none;
  String? _error;

  bool _eligible(Note n) =>
      !n.trashed && !n.isLocked && n.kind == NoteKind.markdown;

  @override
  void initState() {
    super.initState();
    final current = ref
        .read(libraryProvider)
        .notes[ref.read(openNoteIdProvider)];
    if (current != null && _eligible(current)) _target = current.id;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final lib = ref.read(libraryProvider);
    final notes = lib.notes.values.where(_eligible).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final target = await showSearchablePicker<String>(
      context,
      title: context.tr('Add to note'),
      selected: _target ?? '',
      options: [
        PickerOption(
          '',
          context.tr('Daily note'),
          icon: LucideIcons.calendarDays,
        ),
        for (final n in notes)
          PickerOption(n.id, n.displayTitle, icon: LucideIcons.fileText),
      ],
    );
    if (mounted && target != null) {
      setState(() {
        _target = target.isEmpty ? null : target;
        _error = null;
      });
    }
  }

  Future<void> _schedule() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (mounted && date != null) setState(() => _date = date);
  }

  void _save() {
    if (checklistLabel(_text.text).isEmpty) return;
    ref.read(persistenceProvider).flushEditors();
    final library = ref.read(libraryProvider.notifier);
    final target = _target == null
        ? library.dailyNote()
        : ref.read(libraryProvider).notes[_target];
    final body = target == null
        ? null
        : addChecklistTask(
            target,
            _text.text,
            id: newId(),
            due: _date,
            priority: _priority,
          );
    if (body == null || target == null) {
      setState(
        () => _error = context.tr(
          'Choose an editable note and check the task text.',
        ),
      );
      return;
    }
    library.updateContent(target.id, body: body);
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final selected = ref.watch(libraryProvider).notes[_target];
    final now = DateTime.now();
    return AppDialog(
      title: context.tr('New task'),
      icon: LucideIcons.listChecks,
      width: 490,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            contextMenuBuilder: fieldMenu,
            controller: _text,
            autofocus: true,
            key: const ValueKey('capture-task-title'),
            onSubmitted: (_) => _save(),
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              hintText: context.tr('Task'),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            context.tr('Add to note'),
            style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
          ),
          const SizedBox(height: 6),
          OutlinedButton(
            onPressed: _pick,
            child: Row(
              spacing: 8,
              children: [
                Icon(
                  _target == null
                      ? LucideIcons.calendarDays
                      : LucideIcons.fileText,
                  size: 16,
                ),
                Expanded(
                  child: Text(
                    _target == null
                        ? context.tr('Daily note')
                        : selected?.displayTitle ??
                              context.tr('Note not found'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(LucideIcons.chevronsUpDown, size: 14),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (label, d) in [
                ('Today', dayOf(now)),
                ('Tomorrow', DateTime(now.year, now.month, now.day + 1)),
              ])
                ChoiceChip(
                  label: Text(context.tr(label)),
                  selected: _date == d,
                  onSelected: (v) => setState(() => _date = v ? d : null),
                ),
              ActionChip(
                avatar: const Icon(LucideIcons.calendar, size: 15),
                label: Text(
                  _date == null
                      ? context.tr('Date')
                      : MaterialLocalizations.of(
                          context,
                        ).formatShortDate(_date!),
                ),
                onPressed: _schedule,
              ),
              if (_date != null)
                AppIconButton(
                  icon: LucideIcons.x,
                  tooltip: context.tr('Remove date'),
                  onPressed: () => setState(() => _date = null),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final pr in TaskPriority.values)
                ChoiceChip(
                  label: Text(context.tr(pr.label)),
                  selected: _priority == pr,
                  avatar: Icon(
                    LucideIcons.flag,
                    size: 13,
                    color: priorityColor(pr, p),
                  ),
                  onSelected: (_) => setState(() => _priority = pr),
                ),
            ],
          ),
        ],
      ),
      actions: [
        const DialogCancelButton(),
        FilledButton(
          onPressed: checklistLabel(_text.text).isEmpty ? null : _save,
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}
