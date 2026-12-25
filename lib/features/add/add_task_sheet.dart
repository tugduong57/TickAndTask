import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../domain/quick_parse.dart';
import '../../domain/task_rules.dart';
import '../../services/link_title.dart';
import '../../state/providers.dart';
import '../common/undo.dart';
import '../common/widgets.dart';
import '../deadline/deadline_sheet.dart';
import '../projects/project_picker.dart';

typedef _Resolved = ({
  String title,
  String? date,
  String? time,
  String? project,
  String? group,
});

/// Opens Thêm Task.
///
/// Deadline: [day] when given (calendar), otherwise Không hạn (Task tab).
/// Project and Group: the ones being filtered, if any.
Future<void> showAddTask(
  BuildContext context,
  WidgetRef ref, {
  DateTime? day,
  String? projectId,
  String? groupId,
  String? title,
  String? link,
}) {
  final filter = switch (ref.read(tabProvider)) {
    AppTab.calendar => ref.read(calendarProjectFilterProvider),
    AppTab.tasks => ref.read(taskProjectFilterProvider),
    _ => const AllProjects(),
  };
  return showAdaptiveSheet<void>(
    context,
    (_) => AddTaskSheet(
      date: day == null ? null : dateKey(day),
      projectId: projectId ?? filter.projectId,
      groupId: projectId != null ? groupId : filter.groupId,
      title: title,
      link: link,
    ),
    maxWidthUnits: 130,
  );
}

class AddTaskSheet extends ConsumerStatefulWidget {
  const AddTaskSheet({
    super.key,
    this.date,
    this.projectId,
    this.groupId,
    this.title,
    this.link,
  });

  final String? date;
  final String? projectId;
  final String? groupId;

  /// Filled in, e.g. from text shared by another app.
  final String? title;
  final String? link;

  @override
  ConsumerState<AddTaskSheet> createState() => _AddTaskSheetState();
}

class _AddTaskSheetState extends ConsumerState<AddTaskSheet> {
  late final _title = TextEditingController(text: widget.title);
  late final _link = TextEditingController(text: widget.link);
  final _focus = FocusNode();

  // Chosen with the chips; they win over what Nhập nhanh recognises.
  late String? _date = widget.date;
  String? _time;
  late String? _projectId = widget.projectId;
  late String? _groupId = widget.projectId == null ? null : widget.groupId;
  bool _manualDeadline = false;
  bool _manualProject = false;

  /// Nhập nhanh on for this sheet; "Bỏ" turns it off.
  bool _parse = true;
  late bool _showLink = widget.link != null;
  int _added = 0;

  /// Lines pasted at once: each becomes a Task (Desktop bulk entry).
  List<String>? _bulk;
  final Set<int> _skip = {};

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final lines = splitPastedLines(text);
    if (lines.length >= 2) {
      setState(() {
        _bulk = lines;
        _skip.clear();
      });
      return;
    }
    // One line: an ordinary paste at the cursor.
    final v = _title.value;
    final sel = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    final insert = text.replaceAll(RegExp(r'\s*\n\s*'), ' ');
    _title.value = TextEditingValue(
      text: v.text.replaceRange(sel.start, sel.end, insert),
      selection: TextSelection.collapsed(offset: sel.start + insert.length),
    );
  }

  QuickParse _parseLine(String line) => parseQuick(
    line,
    ref.read(nowProvider),
    projects: {
      for (final p in ref.read(projectsProvider).value ?? const <Project>[])
        if (p.archivedAt == null) p.id: p.name,
    },
    groups: {
      for (final g in ref.read(groupsProvider).value ?? const <ProjectGroup>[])
        g.id: (projectId: g.projectId, name: g.name),
    },
  );

  _Resolved _resolveLine(String line) {
    final p = _parseLine(line);
    final title = p.title.isEmpty ? line : p.title;
    return (
      title: title,
      date: p.date ?? _date,
      time: p.date != null ? p.time : _time,
      project: p.projectId ?? _projectId,
      group: p.projectId != null ? p.groupId : _groupId,
    );
  }

  Future<void> _createBulk() async {
    final repo = ref.read(repositoryProvider);
    final lines = [
      for (var i = 0; i < _bulk!.length; i++)
        if (!_skip.contains(i)) _bulk![i],
    ];
    await withUndo(context, ref, 'Đã thêm ${lines.length} Task', () async {
      final ids = <String>[];
      for (final line in lines) {
        final r = _resolveLine(line);
        ids.add(
          await repo.createTask(
            title: r.title,
            deadlineDate: r.date,
            deadlineTime: r.time,
            projectId: r.project,
            groupId: r.group,
          ),
        );
      }
      return () async {
        await repo.deleteTasks(ids);
      };
    });
    if (mounted) Navigator.pop(context);
  }

  Widget _bulkView(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final projects = ref.watch(projectMapProvider);
    final groups = ref.watch(groupMapProvider);
    final count = _bulk!.length - _skip.length;
    return SafeArea(
      child: Padding(
        padding: sheetPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle('Thêm $count Task'),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: z.space(100)),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _bulk!.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final r = _resolveLine(_bulk![i]);
                  final on = !_skip.contains(i);
                  final project = projects[r.project];
                  final label = project == null
                      ? null
                      : projectGroupName(project.name, groups[r.group]?.name);
                  return CheckboxListTile(
                    value: on,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    onChanged: (v) =>
                        setState(() => v! ? _skip.remove(i) : _skip.add(i)),
                    title: Text(
                      r.title,
                      style: text.bodyMedium?.copyWith(
                        color: on ? colors.ink : colors.closed,
                        decoration: on ? null : TextDecoration.lineThrough,
                      ),
                    ),
                    secondary: Text(
                      [
                        formatDeadline(r.date, r.time, withYear: false),
                        ?label,
                      ].join(' · '),
                      style: text.labelMedium?.copyWith(
                        color: r.date == null
                            ? colors.inkMuted
                            : AppColors.of(context).primaryText,
                      ),
                    ),
                  );
                },
              ),
            ),
            SizedBox(height: z.space(3)),
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                TextButton(
                  onPressed: () => setState(() => _bulk = null),
                  child: const Text('Hủy'),
                ),
                FilledButton.icon(
                  onPressed: count == 0 ? null : _createBulk,
                  icon: const Icon(Icons.playlist_add),
                  label: Text('Tạo $count Task'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _title.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _link.dispose();
    _focus.dispose();
    super.dispose();
  }

  QuickParse? get _parsed {
    if (!_parse || _title.text.trim().isEmpty) return null;
    final r = _parseLine(_title.text);
    return r.found ? r : null;
  }

  _Resolved _resolve() {
    final p = _parsed;
    final useDate = !_manualDeadline && (p?.date != null);
    final useProject = !_manualProject && p?.projectId != null;
    return (
      title: p?.title ?? _title.text.trim(),
      date: useDate ? p!.date : _date,
      time: useDate ? p!.time : _time,
      project: useProject ? p!.projectId : _projectId,
      group: useProject ? p!.groupId : _groupId,
    );
  }

  /// Enter saves and keeps the sheet open for the next Task.
  Future<void> _save() async {
    final r = _resolve();
    if (r.title.isEmpty) {
      if (_added > 0) Navigator.pop(context);
      return;
    }
    final repo = ref.read(repositoryProvider);
    final id = await repo.createTask(
      title: r.title,
      deadlineDate: r.date,
      deadlineTime: r.time,
      projectId: r.project,
      groupId: r.group,
    );
    final url = _link.text.trim();
    if (url.isNotEmpty) {
      await addLinkWithTitle(
        repo,
        id,
        url,
        fetch: ref.read(linkTitleFetcherProvider),
      );
    }
    setState(() {
      _added++;
      _title.clear();
      _link.clear();
      _showLink = false;
      _parse = true;
    });
    _focus.requestFocus();
  }

  Future<void> _pickDeadline() async {
    final r = _resolve();
    final choice = await showAdaptiveSheet<DeadlineChoice>(
      context,
      (_) => DeadlineSheet(subtitle: 'Task mới', date: r.date, time: r.time),
    );
    if (choice != null) {
      setState(() {
        _date = choice.date;
        _time = choice.time;
        _manualDeadline = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final r = _resolve();
    final parsed = _parsed;
    final project = ref.watch(projectMapProvider)[r.project];
    final group = r.project == null
        ? null
        : ref.watch(groupMapProvider)[r.group];
    final accent = Theme.of(context).colorScheme.primary;
    if (_bulk != null) return _bulkView(context);
    return SafeArea(
      child: Padding(
        padding: sheetPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              'Thêm Task',
              trailing: _added > 0
                  ? Text(
                      'Đã thêm $_added',
                      style: text.labelMedium?.copyWith(color: colors.success),
                    )
                  : null,
            ),
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    Navigator.pop(context),
                // Several lines pasted at once become several Tasks.
                const SingleActivator(LogicalKeyboardKey.keyV, control: true):
                    _paste,
                const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
                    _paste,
              },
              child: TextField(
                controller: _title,
                focusNode: _focus,
                autofocus: true,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                style: text.bodyLarge,
                decoration: InputDecoration(
                  hintText: 'Tên Task, vd: Nộp báo cáo t6 17h #công ty',
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(z.radiusMd),
                    borderSide: BorderSide(
                      color: accent,
                      width: z.hairline * 1.6,
                    ),
                  ),
                ),
                onSubmitted: (_) => _save(),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 150),
              child: parsed == null
                  ? const SizedBox(width: double.infinity)
                  : _ParsedPreview(
                      parsed: parsed,
                      onOff: () => setState(() => _parse = false),
                    ),
            ),
            if (_showLink) ...[
              SizedBox(height: z.space(2)),
              TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  hintText: 'https://...',
                  prefixIcon: Icon(Icons.link),
                ),
                onSubmitted: (_) => _save(),
              ),
            ],
            SizedBox(height: z.space(3)),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: z.space(2),
                    runSpacing: z.space(2),
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      InfoChip(
                        leading: Icon(
                          Icons.event,
                          size: z.iconXs,
                          color: r.date == null ? colors.inkMuted : accent,
                        ),
                        label: r.date == null
                            ? 'Không hạn'
                            : formatDeadline(r.date, r.time, withYear: false),
                        foreground: r.date == null ? colors.inkMuted : accent,
                        background: r.date == null ? null : colors.primarySoft,
                        onTap: _pickDeadline,
                      ),
                      InfoChip(
                        leading: ProjectDot(
                          Color(
                            group?.color ??
                                project?.color ??
                                colors.closed.toARGB32(),
                          ),
                        ),
                        label: project == null
                            ? 'Không thuộc Project'
                            : projectGroupName(project.name, group?.name),
                        onTap: () async {
                          final picked = await pickProjectGroup(
                            context,
                            ref,
                            projectId: r.project,
                            groupId: r.group,
                          );
                          if (picked != null) {
                            setState(() {
                              _projectId = picked.projectId;
                              _groupId = picked.groupId;
                              _manualProject = true;
                            });
                          }
                        },
                      ),
                      // Links and longer content are added on Desktop;
                      // the phone sheet stays a one-line capture.
                      if (!context.isCompact)
                        IconButton.outlined(
                          tooltip: 'Thêm link',
                          visualDensity: VisualDensity.compact,
                          isSelected: _showLink,
                          iconSize: z.iconSm,
                          icon: const Icon(Icons.link),
                          onPressed: () =>
                              setState(() => _showLink = !_showLink),
                        ),
                    ],
                  ),
                ),
                IconButton.filled(
                  tooltip: 'Lưu (Enter)',
                  iconSize: z.iconMd,
                  icon: const Icon(Icons.arrow_upward),
                  onPressed: r.title.isEmpty ? null : _save,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Nhận diện: T6, 13/11 · 17:00 · Công ty  Bỏ" under the title field.
class _ParsedPreview extends ConsumerWidget {
  const _ParsedPreview({required this.parsed, required this.onOff});

  final QuickParse parsed;
  final VoidCallback onOff;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final project = ref.watch(projectMapProvider)[parsed.projectId];
    final group = ref.watch(groupMapProvider)[parsed.groupId];
    final parts = [
      if (parsed.date != null)
        formatDeadline(parsed.date, parsed.time, withYear: false),
      if (project != null) projectGroupName(project.name, group?.name),
    ];
    return Padding(
      padding: EdgeInsets.only(top: z.space(2)),
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome,
            size: z.iconXs,
            color: AppColors.of(context).accent,
          ),
          SizedBox(width: z.space(1.5)),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Nhận diện: '),
                  TextSpan(
                    text: parts.join(' · '),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: '  từ “${parsed.matched.join('”, “')}”',
                    style: TextStyle(color: colors.closed),
                  ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium?.copyWith(color: colors.inkMuted),
            ),
          ),
          TextButton(onPressed: onOff, child: const Text('Bỏ')),
        ],
      ),
    );
  }
}
