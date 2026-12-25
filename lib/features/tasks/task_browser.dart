import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../data/db/database.dart';
import '../../domain/task_rules.dart';
import '../../state/providers.dart';
import '../common/refresh.dart';
import '../common/task_tile.dart';
import '../common/undo.dart';
import '../common/widgets.dart';
import '../projects/project_picker.dart';
import '../day/day_pane.dart';
import '../deadline/deadline_sheet.dart';

/// Tab Task: every Task, with search, filters and multi-select.
class TaskBrowser extends ConsumerStatefulWidget {
  const TaskBrowser({super.key});

  @override
  ConsumerState<TaskBrowser> createState() => _TaskBrowserState();
}

class _TaskBrowserState extends ConsumerState<TaskBrowser> {
  late final _search = TextEditingController(
    text: ref.read(taskSearchProvider),
  );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final now = ref.watch(nowProvider);
    final tasks = ref.watch(browsedTasksProvider);
    final filter = ref.watch(taskFilterProvider);
    final selection = ref.watch(selectionProvider);
    final selectedId = ref.watch(selectedTaskProvider);
    final query = ref.watch(taskSearchProvider);
    final project = ref.watch(taskProjectFilterProvider);
    final showClosed = ref.watch(
      settingsProvider.select((s) => s.showClosedInTaskTab),
    );
    final z = context.sizes;
    final filtered =
        filter != TaskFilter.all ||
        project is! AllProjects ||
        query.trim().isNotEmpty;

    void clearFilters() {
      _search.clear();
      ref.read(taskSearchProvider.notifier).set('');
      ref.read(taskFilterProvider.notifier).set(TaskFilter.all);
      ref.read(taskProjectFilterProvider.notifier).set(const AllProjects());
    }

    final groupMap = ref.watch(groupMapProvider);
    final projectGroups = ref.watch(groupsByProjectProvider);
    final groups = <TaskGroup, List<Task>>{};
    for (final t in tasks) {
      (groups[groupOf(t, now)] ??= []).add(t);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selection.isEmpty)
          _Header(search: _search)
        else
          _SelectionBar(ids: selection.toList()),
        // Phones pick the Project from the top bar; show it when active.
        if (context.isCompact && project is! AllProjects)
          Padding(
            padding: EdgeInsets.fromLTRB(z.space(4), 0, z.space(4), z.space(1)),
            child: Wrap(
              spacing: z.space(2),
              children: [
                InputChip(
                  avatar: const Icon(Icons.folder_outlined),
                  label: Text(_projectLabel(ref, project)),
                  onDeleted: () => ref
                      .read(taskProjectFilterProvider.notifier)
                      .set(const AllProjects()),
                  deleteButtonTooltipMessage: 'Bỏ lọc Project',
                ),
              ],
            ),
          ),
        Expanded(
          child: tasks.isEmpty
              ? EmptyState(
                  icon: filtered ? Icons.search_off : Icons.checklist,
                  text: filtered
                      ? 'Không có Task phù hợp.'
                      : 'Chưa có Task nào.',
                  actionLabel: filtered ? 'Xóa bộ lọc' : null,
                  onAction: clearFilters,
                )
              : PullToSync(
                  child: Builder(
                    builder: (context) {
                      // Built lazily: only rows on screen are created, so
                      // thousands of Tasks still scroll smoothly.
                      final items = <Widget Function()>[];
                      Widget tile(Task t) => TaskTile(
                        key: ValueKey('browse-${t.id}'),
                        task: t,
                        selectable: true,
                        highlight: query,
                        selected: !context.isCompact && t.id == selectedId,
                        onOpen: () => openTask(context, ref, t.id),
                      );
                      final hideClosed =
                          !showClosed && filter != TaskFilter.closed;
                      Widget closedLabel(int count) => SectionLabel(
                        TaskGroup.closed.label,
                        count: count,
                        // Đã đóng folds away unless asked for, so open
                        // work stays on top of the list.
                        trailing: filter != TaskFilter.closed
                            ? TextButton(
                                onPressed: () => ref
                                    .read(settingsProvider.notifier)
                                    .update(
                                      (s) => s.copyWith(
                                        showClosedInTaskTab: !showClosed,
                                      ),
                                    ),
                                child: Text(showClosed ? 'Thu gọn' : 'Hiện'),
                              )
                            : null,
                      );
                      // One Project: a section per Group, in the Project's
                      // order, then Chưa phân nhóm, then Đã đóng.
                      if (project is OneProject &&
                          (projectGroups[project.id]?.isNotEmpty ?? false)) {
                        final byGroup = <String?, List<Task>>{};
                        final closed = <Task>[];
                        for (final t in tasks) {
                          if (t.isClosed) {
                            closed.add(t);
                          } else {
                            (byGroup[effectiveGroupId(t, groupMap)] ??= []).add(
                              t,
                            );
                          }
                        }
                        for (final g in [...projectGroups[project.id]!, null]) {
                          final list = byGroup[g?.id];
                          if (list == null) continue;
                          items.add(
                            () => _GroupSection(
                              projectId: project.id,
                              group: g,
                              count: list.length,
                            ),
                          );
                          for (final t in list) {
                            items.add(() => tile(t));
                          }
                        }
                        if (closed.isNotEmpty) {
                          items.add(() => closedLabel(closed.length));
                          if (!hideClosed) {
                            for (final t in closed) {
                              items.add(() => tile(t));
                            }
                          }
                        }
                      } else {
                        for (final g in TaskGroup.values) {
                          final list = groups[g];
                          if (list == null) continue;
                          items.add(
                            () => g == TaskGroup.closed
                                ? closedLabel(list.length)
                                : SectionLabel(
                                    g.label,
                                    count: list.length,
                                    color: g == TaskGroup.overdue
                                        ? colors.overdue
                                        : null,
                                  ),
                          );
                          if (g == TaskGroup.closed && hideClosed) continue;
                          for (final t in list) {
                            items.add(() => tile(t));
                          }
                        }
                      }
                      return ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        // Room under the last Task for the + button.
                        padding: EdgeInsets.only(bottom: z.touch * 2),
                        itemCount: items.length,
                        itemBuilder: (_, i) => items[i](),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// Heading of a Group in the Task tab. Tasks dropped on it (Desktop) move
/// to that Group.
class _GroupSection extends ConsumerWidget {
  const _GroupSection({
    required this.projectId,
    required this.group,
    required this.count,
  });

  final String projectId;

  /// Null for Chưa phân nhóm.
  final ProjectGroup? group;
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return DragTarget<TaskDrag>(
      onWillAcceptWithDetails: (d) => d.data.all.any(
        (t) => t.projectId != projectId || t.groupId != group?.id,
      ),
      onAcceptWithDetails: (d) {
        final ids = [for (final t in d.data.all) t.id];
        withUndo(
          context,
          ref,
          group == null
              ? 'Đã chuyển ${ids.length} Task sang Chưa phân nhóm'
              : 'Đã chuyển ${ids.length} Task vào ${group!.name}',
          () => ref
              .read(repositoryProvider)
              .setProjectGroup(ids, projectId, group?.id),
        );
      },
      builder: (context, candidates, _) => Container(
        color: candidates.isEmpty ? null : colors.primarySoft,
        child: Row(
          children: [
            Padding(
              padding: EdgeInsets.only(left: z.space(4), top: z.space(2.5)),
              child: ProjectDot(
                group == null ? colors.closed : Color(group!.color),
                factor: 1.2,
              ),
            ),
            Expanded(
              child: SectionLabel(
                group?.name ?? 'Chưa phân nhóm',
                count: count,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _projectLabel(WidgetRef ref, ProjectFilter project) =>
    projectFilterLabel(
      project,
      ref.watch(projectMapProvider),
      ref.watch(groupMapProvider),
    );

/// Asks for the Project or Group to show in the Task tab.
Future<void> pickTaskProjectFilter(BuildContext context, WidgetRef ref) async {
  final picked = await pickProjectFilter(
    context,
    ref,
    ref.read(taskProjectFilterProvider),
  );
  if (picked == null) return;
  ref.read(taskProjectFilterProvider.notifier).set(picked);
}

/// Phone top bar: filter the Task tab by Project.
class TaskProjectFilterButton extends ConsumerWidget {
  const TaskProjectFilterButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(taskProjectFilterProvider);
    return IconButton(
      tooltip: 'Lọc Project: ${_projectLabel(ref, project)}',
      icon: Icon(project is AllProjects ? Icons.filter_list : Icons.filter_alt),
      onPressed: () => pickTaskProjectFilter(context, ref),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.search});

  final TextEditingController search;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final project = ref.watch(taskProjectFilterProvider);
    final label = _projectLabel(ref, project);
    final field = TextField(
      controller: search,
      onChanged: ref.read(taskSearchProvider.notifier).set,
      decoration: InputDecoration(
        hintText: 'Tìm Task, Note, Link',
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: colors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(context.sizes.radiusCard),
          borderSide: BorderSide(color: colors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(context.sizes.radiusCard),
          borderSide: BorderSide(color: colors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(context.sizes.radiusCard),
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
        suffixIcon: search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Xóa',
                icon: const Icon(Icons.close),
                onPressed: () {
                  search.clear();
                  ref.read(taskSearchProvider.notifier).set('');
                },
              ),
      ),
    );
    final filterBar = const _QuickFilterBar();
    // Phones: the name and the Project filter are on the top bar.
    if (context.isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.space(4),
              context.space(3),
              context.space(4),
              context.space(2),
            ),
            child: field,
          ),
          filterBar,
        ],
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.space(4),
        context.space(3),
        context.space(4),
        context.space(1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Task',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(width: context.space(2)),
              // Large system text: the chip shrinks with "…" instead of
              // pushing past the edge.
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: InfoChip(
                    leading: Icon(
                      Icons.filter_list,
                      size: context.sizes.iconSm,
                    ),
                    label: 'Project: $label',
                    onTap: () => pickTaskProjectFilter(context, ref),
                  ),
                ),
              ),
              if (project is! AllProjects)
                IconButton(
                  tooltip: 'Bỏ lọc Project',
                  iconSize: context.sizes.iconSm,
                  icon: const Icon(Icons.close),
                  onPressed: () => ref
                      .read(taskProjectFilterProvider.notifier)
                      .set(const AllProjects()),
                ),
            ],
          ),
          SizedBox(height: context.space(3)),
          field,
          SizedBox(height: context.space(2)),
          filterBar,
        ],
      ),
    );
  }
}

class _QuickFilterBar extends ConsumerWidget {
  const _QuickFilterBar();

  static const _items = [
    TaskFilter.all,
    TaskFilter.overdue,
    TaskFilter.today,
    TaskFilter.noDeadline,
    TaskFilter.closed,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(taskFilterProvider);
    final now = ref.watch(nowProvider);
    final tasks = ref.watch(tasksProvider).value ?? const <Task>[];
    final overdueCount = tasks.where((t) => t.isOverdue(now)).length;
    final colors = AppColors.of(context);
    final z = context.sizes;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(
        horizontal: context.isCompact ? z.space(4) : 0,
      ),
      child: Row(
        children: [
          for (var i = 0; i < _items.length; i++) ...[
            if (i > 0) SizedBox(width: z.space(1.5)),
            () {
              final f = _items[i];
              final selected = f == active;
              final isOverdue = f == TaskFilter.overdue && overdueCount > 0;
              final label = isOverdue ? '${f.label} $overdueCount' : f.label;
              return ChoiceChip(
                label: Text(
                  label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? (isOverdue ? colors.overdue : colors.primary)
                        : (isOverdue ? colors.overdue : colors.inkMuted),
                  ),
                ),
                selected: selected,
                showCheckmark: false,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                backgroundColor: colors.surface,
                selectedColor: isOverdue
                    ? colors.overdueSoft
                    : colors.primarySoft,
                side: BorderSide(
                  color: selected
                      ? (isOverdue ? colors.overdue : colors.primary)
                      : colors.line,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(z.radiusLg),
                ),
                onSelected: (_) => ref.read(taskFilterProvider.notifier).set(f),
              );
            }(),
          ],
        ],
      ),
    );
  }
}

/// Actions for several Tasks at once: Deadline, Trạng thái, Project.
class _SelectionBar extends ConsumerWidget {
  const _SelectionBar({required this.ids});

  final List<String> ids;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    void clear() => ref.read(selectionProvider.notifier).set(const {});
    List<Task> picked() => [
      for (final t in ref.read(tasksProvider).value ?? const <Task>[])
        if (ids.contains(t.id)) t,
    ];
    return Container(
      color: colors.primarySoft,
      padding: EdgeInsets.symmetric(
        horizontal: context.space(2),
        vertical: context.space(2),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Bỏ chọn',
            icon: const Icon(Icons.close),
            onPressed: clear,
          ),
          Text(
            'Đã chọn ${ids.length}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Đổi Deadline',
            icon: const Icon(Icons.event),
            onPressed: () async {
              await changeDeadline(context, ref, picked());
              clear();
            },
          ),
          PopupMenuButton<TaskStatus>(
            tooltip: 'Đổi Trạng thái',
            icon: const Icon(Icons.check_circle_outline),
            onSelected: (s) async {
              await setStatusWithUndo(context, ref, ids, s);
              clear();
            },
            itemBuilder: (_) => [
              for (final s in TaskStatus.values)
                PopupMenuItem(value: s, child: Text(statusLabel(s))),
            ],
          ),
          IconButton(
            tooltip: 'Đổi Project, Group',
            icon: const Icon(Icons.folder_outlined),
            onPressed: () async {
              final p = await pickProjectGroup(
                context,
                ref,
                title: 'Chuyển ${ids.length} Task tới',
              );
              if (p == null || !context.mounted) return;
              await withUndo(
                context,
                ref,
                'Đã đổi Project cho ${ids.length} Task',
                () => ref
                    .read(repositoryProvider)
                    .setProjectGroup(ids, p.projectId, p.groupId),
              );
              clear();
            },
          ),
          IconButton(
            tooltip: 'Xóa',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              await deleteWithUndo(context, ref, ids);
              clear();
            },
          ),
        ],
      ),
    );
  }
}
