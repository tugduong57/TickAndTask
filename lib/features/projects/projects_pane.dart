import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../data/db/database.dart';
import '../../domain/task_rules.dart';
import '../../state/providers.dart';
import '../common/undo.dart';
import '../common/widgets.dart';
import '../stats/week_card.dart';
import 'project_picker.dart';

/// Opens the Task tab filtered by [filter].
void showProjectTasks(WidgetRef ref, ProjectFilter filter) {
  ref.read(taskProjectFilterProvider.notifier).set(filter);
  ref.read(taskFilterProvider.notifier).set(TaskFilter.all);
  ref.read(tabProvider.notifier).set(AppTab.tasks);
}

class ProjectsPane extends ConsumerStatefulWidget {
  const ProjectsPane({super.key});

  @override
  ConsumerState<ProjectsPane> createState() => _ProjectsPaneState();
}

class _ProjectsPaneState extends ConsumerState<ProjectsPane> {
  /// Projects whose Group list is folded.
  final Set<String> _folded = {};

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final projects = ref.watch(projectsProvider).value ?? const <Project>[];
    final tasks = ref.watch(tasksProvider).value ?? const <Task>[];
    final groupMap = ref.watch(groupMapProvider);
    final byProject = ref.watch(groupsByProjectProvider);
    final now = ref.watch(nowProvider);
    final active = [
      for (final p in projects)
        if (p.archivedAt == null) p,
    ];
    final archived = [
      for (final p in projects)
        if (p.archivedAt != null) p,
    ];

    (int, int, int) stats(bool Function(Task) where) {
      var open = 0, closed = 0, overdue = 0;
      for (final t in tasks) {
        if (!where(t)) continue;
        if (t.isClosed) {
          closed++;
        } else {
          open++;
          if (t.isOverdue(now)) overdue++;
        }
      }
      return (open, closed, overdue);
    }

    Widget card(Project? p) {
      final (open, closed, overdue) = stats((t) => t.projectId == p?.id);
      final groups = p == null
          ? const <ProjectGroup>[]
          : byProject[p.id] ?? const <ProjectGroup>[];
      final folded = p != null && _folded.contains(p.id);
      Widget groupRow(Project p, ProjectGroup? g, int index) {
        final (gOpen, gClosed, gOverdue) = stats(
          (t) => t.projectId == p.id && effectiveGroupId(t, groupMap) == g?.id,
        );
        return _GroupRow(
          name: g?.name ?? 'Chưa phân nhóm',
          color: g == null ? colors.closed : Color(g.color),
          open: gOpen,
          closed: gClosed,
          overdue: gOverdue,
          onTap: () => showProjectTasks(
            ref,
            g == null ? NoGroup(p.id) : OneGroup(p.id, g.id),
          ),
          onMenu: g == null
              ? null
              : (at) => _groupMenu(context, p, groups, index, at),
        );
      }

      final hasUngrouped =
          groups.isNotEmpty &&
          tasks.any(
            (t) =>
                t.projectId == p!.id && effectiveGroupId(t, groupMap) == null,
          );
      return _ProjectCard(
        name: p?.name ?? 'Không thuộc Project',
        color: p == null ? colors.closed : Color(p.color),
        detail: [
          '$open việc đang mở · $closed đã đóng',
          if (groups.isNotEmpty) '${groups.length} Group',
        ].join(' · '),
        folded: groups.isEmpty ? null : folded,
        onFold: () => setState(() {
          final id = p!.id;
          folded ? _folded.remove(id) : _folded.add(id);
        }),
        groups: [
          if (!folded) ...[
            for (var i = 0; i < groups.length; i++) groupRow(p!, groups[i], i),
            if (hasUngrouped) groupRow(p!, null, -1),
          ],
        ],
        open: open,
        closed: closed,
        overdue: overdue,
        muted: p == null || p.archivedAt != null,
        onTap: () => showProjectTasks(
          ref,
          p == null ? const NoProject() : OneProject(p.id),
        ),
        onMenu: p == null ? null : (at) => _menu(context, ref, p, at),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        tooltip: 'Tạo Project',
        onPressed: () => editProject(context, ref),
        child: const Icon(Icons.add),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth:
                LayoutScope.of(context).spec.contentMaxWidth *
                context.sizes.scale,
          ),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              context.space(4),
              context.space(3),
              context.space(4),
              context.sizes.touch * 2,
            ),
            children: [
              // Phones: the name is on the top bar.
              if (!context.isCompact)
                Text(
                  'Project',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              SizedBox(height: context.space(3)),
              const WeekCard(),
              SizedBox(height: context.space(4)),
              if (active.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: context.space(4)),
                  child: EmptyState(
                    icon: Icons.folder_open_outlined,
                    text: 'Chưa có Project nào.',
                    actionLabel: 'Tạo Project',
                    onAction: () => editProject(context, ref),
                  ),
                ),
              for (final p in active) card(p),
              card(null),
              if (archived.isNotEmpty) ...[
                const SectionLabel('Lưu trữ'),
                for (final p in archived) card(p),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _menu(
    BuildContext context,
    WidgetRef ref,
    Project p,
    Offset at,
  ) async {
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, 0),
      items: [
        const PopupMenuItem(value: 'group', child: Text('Thêm Group')),
        const PopupMenuItem(value: 'edit', child: Text('Sửa')),
        PopupMenuItem(
          value: 'archive',
          child: Text(p.archivedAt == null ? 'Lưu trữ' : 'Bỏ lưu trữ'),
        ),
        const PopupMenuItem(value: 'del', child: Text('Xóa')),
      ],
    );
    if (!context.mounted) return;
    final repo = ref.read(repositoryProvider);
    switch (v) {
      case 'group':
        setState(() => _folded.remove(p.id));
        await editGroup(context, ref, project: p);
      case 'edit':
        await editProject(context, ref, project: p);
      case 'archive':
        await repo.setProjectArchived(p.id, p.archivedAt == null);
      case 'del':
        await withUndo(
          context,
          ref,
          'Đã xóa Project. Task chuyển sang Không thuộc Project',
          () => repo.deleteProject(p.id),
        );
    }
  }

  Future<void> _groupMenu(
    BuildContext context,
    Project p,
    List<ProjectGroup> groups,
    int index,
    Offset at,
  ) async {
    final g = groups[index];
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, 0),
      items: [
        const PopupMenuItem(value: 'edit', child: Text('Sửa')),
        if (index > 0)
          const PopupMenuItem(value: 'up', child: Text('Chuyển lên')),
        if (index < groups.length - 1)
          const PopupMenuItem(value: 'down', child: Text('Chuyển xuống')),
        const PopupMenuItem(value: 'del', child: Text('Xóa')),
      ],
    );
    if (!context.mounted) return;
    final repo = ref.read(repositoryProvider);
    Future<void> move(int to) {
      final ids = [for (final x in groups) x.id]
        ..removeAt(index)
        ..insert(to, g.id);
      return repo.reorderGroups(ids);
    }

    switch (v) {
      case 'edit':
        await editGroup(context, ref, project: p, group: g);
      case 'up':
        await move(index - 1);
      case 'down':
        await move(index + 1);
      case 'del':
        await withUndo(
          context,
          ref,
          'Đã xóa Group. Task chuyển sang Chưa phân nhóm',
          () => repo.deleteGroup(g.id),
        );
    }
  }
}

/// A Group inside a Project card: name, counts, progress.
class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.name,
    required this.color,
    required this.open,
    required this.closed,
    required this.overdue,
    required this.onTap,
    this.onMenu,
  });

  final String name;
  final Color color;
  final int open;
  final int closed;
  final int overdue;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final total = open + closed;
    return GestureDetector(
      onLongPressStart: onMenu == null
          ? null
          : (d) => onMenu!(d.globalPosition),
      onSecondaryTapDown: onMenu == null
          ? null
          : (d) => onMenu!(d.globalPosition),
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: z.touch),
          child: Padding(
            padding: EdgeInsets.fromLTRB(z.space(9), 0, z.space(1), 0),
            child: Row(
              children: [
                ProjectDot(color, factor: 1.2),
                SizedBox(width: z.space(2.5)),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (total > 0) ...[
                        SizedBox(height: z.space(1)),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(z.progressBar),
                          child: LinearProgressIndicator(
                            value: closed / total,
                            minHeight: z.progressBar * 0.7,
                            color: color,
                            backgroundColor: colors.line,
                            semanticsLabel: '$name: đã đóng $closed / $total',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: z.space(3)),
                Flexible(
                  child: Text(
                    overdue > 0 ? '$open mở · $overdue quá hạn' : '$open mở',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: text.bodySmall?.copyWith(
                      color: overdue > 0 ? colors.overdue : colors.inkMuted,
                      fontWeight: overdue > 0 ? FontWeight.w600 : null,
                    ),
                  ),
                ),
                if (onMenu != null)
                  Builder(
                    builder: (context) => IconButton(
                      tooltip: 'Sửa, Chuyển, Xóa Group $name',
                      iconSize: z.iconSm,
                      color: colors.inkMuted,
                      icon: const Icon(Icons.more_horiz),
                      onPressed: () {
                        final box = context.findRenderObject() as RenderBox;
                        onMenu!(box.localToGlobal(Offset.zero));
                      },
                    ),
                  )
                else
                  SizedBox(width: z.touch),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.name,
    required this.color,
    required this.detail,
    required this.open,
    required this.closed,
    required this.overdue,
    required this.muted,
    required this.onTap,
    this.onMenu,
    this.folded,
    this.onFold,
    this.groups = const [],
  });

  final String name;
  final Color color;
  final String detail;

  /// Null when the Project has no Groups.
  final bool? folded;
  final VoidCallback? onFold;
  final List<Widget> groups;
  final int open;
  final int closed;
  final int overdue;
  final bool muted;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final total = open + closed;
    return Padding(
      padding: EdgeInsets.only(bottom: z.space(2.5)),
      child: Material(
        color: muted ? colors.surfaceMuted : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(z.radiusLg),
          side: BorderSide(color: colors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              onLongPressStart: onMenu == null
                  ? null
                  : (d) => onMenu!(d.globalPosition),
              onSecondaryTapDown: onMenu == null
                  ? null
                  : (d) => onMenu!(d.globalPosition),
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    z.space(3.5),
                    z.space(3),
                    z.space(1),
                    z.space(3),
                  ),
                  child: Row(
                    children: [
                      ProjectDot(color, factor: 1.5),
                      SizedBox(width: z.space(3)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              detail,
                              style: text.bodySmall?.copyWith(
                                color: colors.inkMuted,
                              ),
                            ),
                            if (total > 0) ...[
                              SizedBox(height: z.space(1.5)),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  z.progressBar,
                                ),
                                child: LinearProgressIndicator(
                                  value: closed / total,
                                  minHeight: z.progressBar,
                                  color: color,
                                  backgroundColor: colors.line,
                                  semanticsLabel: 'Đã đóng $closed / $total',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      SizedBox(width: z.space(3)),
                      if (overdue > 0)
                        Flexible(
                          child: Text(
                            '$overdue quá hạn',
                            maxLines: 2,
                            textAlign: TextAlign.end,
                            style: text.bodySmall?.copyWith(
                              color: colors.overdue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (folded != null)
                        IconButton(
                          tooltip: folded! ? 'Hiện các Group' : 'Thu gọn Group',
                          iconSize: z.iconSm,
                          color: colors.inkMuted,
                          icon: Icon(
                            folded! ? Icons.expand_more : Icons.expand_less,
                          ),
                          onPressed: onFold,
                        ),
                      if (onMenu != null)
                        Builder(
                          builder: (context) => IconButton(
                            tooltip: 'Thêm Group, Sửa, Lưu trữ, Xóa',
                            iconSize: z.iconSm,
                            color: colors.inkMuted,
                            icon: const Icon(Icons.more_horiz),
                            onPressed: () {
                              final box =
                                  context.findRenderObject() as RenderBox;
                              onMenu!(box.localToGlobal(Offset.zero));
                            },
                          ),
                        )
                      else
                        Padding(
                          padding: EdgeInsets.all(z.space(3)),
                          child: Icon(
                            Icons.chevron_right,
                            size: z.iconMd,
                            color: colors.closed,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (groups.isNotEmpty) ...[
              Divider(height: 1, color: colors.line),
              ...groups,
              SizedBox(height: z.space(1)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Creates a Project, or edits [project]: name and color.
Future<void> editProject(
  BuildContext context,
  WidgetRef ref, {
  Project? project,
}) async {
  final name = TextEditingController(text: project?.name ?? '');
  var color = project == null ? projectPalette.first : Color(project.color);
  final taken = {
    for (final p in ref.read(projectsProvider).value ?? const <Project>[])
      if (p.id != project?.id) p.name.trim().toLowerCase(),
  };
  final saved = await showAdaptiveSheet<bool>(
    context,
    (context) => StatefulBuilder(
      builder: (context, setState) {
        final z = context.sizes;
        final duplicate = taken.contains(name.text.trim().toLowerCase());
        final canSave = name.text.trim().isNotEmpty && !duplicate;
        return SafeArea(
          child: Padding(
            padding: sheetPadding(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetTitle(project == null ? 'Tạo Project' : 'Sửa Project'),
                TextField(
                  controller: name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Tên',
                    prefixIcon: Padding(
                      padding: EdgeInsets.all(z.space(3.5)),
                      child: ProjectDot(color, factor: 1.5),
                    ),
                    errorText: duplicate ? 'Đã có Project tên này' : null,
                  ),
                  onSubmitted: (_) {
                    if (canSave) Navigator.pop(context, true);
                  },
                ),
                SizedBox(height: z.space(3.5)),
                Text('Màu', style: Theme.of(context).textTheme.labelLarge),
                SizedBox(height: z.space(2)),
                ColorSwatches(
                  selected: color,
                  onSelected: (c) => setState(() => color = c),
                ),
                SizedBox(height: z.space(4)),
                FilledButton(
                  onPressed: canSave
                      ? () => Navigator.pop(context, true)
                      : null,
                  child: const Text('Lưu'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (saved != true || name.text.trim().isEmpty) return;
  final repo = ref.read(repositoryProvider);
  if (project == null) {
    await repo.createProject(name.text, color.toARGB32());
  } else {
    await repo.updateProject(
      project.id,
      name: name.text,
      color: color.toARGB32(),
    );
  }
}
