import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/text.dart';
import '../../data/db/database.dart';
import '../../domain/task_rules.dart';
import '../../state/providers.dart';
import '../common/widgets.dart';

/// Where a Task goes: a Project and one of its Groups. Both null is
/// Không thuộc Project; a null [groupId] is Chưa phân nhóm.
typedef ProjectChoice = ({String? projectId, String? groupId});

/// Filter label: `Tất cả`, `Công ty`, `Công ty › Báo cáo`...
String projectFilterLabel(
  ProjectFilter f,
  Map<String, Project> projects,
  Map<String, ProjectGroup> groups,
) => switch (f) {
  AllProjects() => 'Tất cả',
  NoProject() => 'Không thuộc Project',
  OneProject(:final id) => projects[id]?.name ?? 'Tất cả',
  OneGroup(:final projectId, :final id) =>
    projects[projectId] == null
        ? 'Tất cả'
        : projectGroupName(projects[projectId]!.name, groups[id]?.name),
  NoGroup(:final projectId) =>
    projects[projectId] == null
        ? 'Tất cả'
        : projectGroupName(projects[projectId]!.name, 'Chưa phân nhóm'),
};

/// One row of the picker.
class _Row {
  const _Row({
    required this.label,
    required this.color,
    required this.value,
    this.indent = false,
    this.search = '',
    this.project,
  });

  final String label;
  final Color color;
  final Object value;
  final bool indent;

  /// Folded text the search box matches; includes the Project name for a
  /// Group so "cty" finds every Group of Công ty.
  final String search;

  /// Set on Project rows: offers "+ Group" there.
  final Project? project;
}

/// Picks a Project and Group for Tasks. Returns null when dismissed.
Future<ProjectChoice?> pickProjectGroup(
  BuildContext context,
  WidgetRef ref, {
  String? projectId,
  String? groupId,
  String title = 'Project',
}) async {
  final picked = await _showPicker(
    context,
    ref,
    title: title,
    filter: false,
    current: projectId == null
        ? const NoProject()
        : groupId == null
        ? OneProject(projectId)
        : OneGroup(projectId, groupId),
  );
  return switch (picked) {
    null => null,
    NoProject() || AllProjects() => (projectId: null, groupId: null),
    OneProject(:final id) => (projectId: id, groupId: null),
    NoGroup(:final projectId) => (projectId: projectId, groupId: null),
    OneGroup(:final projectId, :final id) => (
      projectId: projectId,
      groupId: id,
    ),
  };
}

/// Picks a filter: Tất cả, a Project, a Group, Chưa phân nhóm of a Project,
/// or Không thuộc Project.
Future<ProjectFilter?> pickProjectFilter(
  BuildContext context,
  WidgetRef ref,
  ProjectFilter current,
) => _showPicker(
  context,
  ref,
  title: 'Lọc theo Project, Group',
  filter: true,
  current: current,
);

Future<ProjectFilter?> _showPicker(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required bool filter,
  required ProjectFilter current,
}) {
  List<_Row> rows(BuildContext context) {
    final projects = [
      for (final p in ref.read(projectsProvider).value ?? const <Project>[])
        if (p.archivedAt == null ||
            p.id == current.projectId ||
            (current is OneProject && current.id == p.id))
          p,
    ];
    final byProject = ref.read(groupsByProjectProvider);
    return [
      if (filter)
        _Row(
          label: 'Tất cả',
          color: AppColors.of(context).primary,
          value: const AllProjects(),
        ),
      for (final p in projects) ...[
        _Row(
          label: p.name,
          color: Color(p.color),
          value: OneProject(p.id),
          search: fold(p.name),
          project: p,
        ),
        for (final g in byProject[p.id] ?? const <ProjectGroup>[])
          _Row(
            label: g.name,
            color: Color(g.color),
            value: OneGroup(p.id, g.id),
            indent: true,
            search: '${fold(p.name)} ${fold(g.name)}',
          ),
        if (filter && (byProject[p.id]?.isNotEmpty ?? false))
          _Row(
            label: 'Chưa phân nhóm',
            color: AppColors.of(context).closed,
            value: NoGroup(p.id),
            indent: true,
            search: '${fold(p.name)} chua phan nhom',
          ),
      ],
      _Row(
        label: 'Không thuộc Project',
        color: AppColors.of(context).closed,
        value: const NoProject(),
        search: 'khong thuoc project',
      ),
    ];
  }

  final query = TextEditingController();
  return showAdaptiveSheet<ProjectFilter>(
    context,
    (context) => StatefulBuilder(
      builder: (context, setState) {
        final z = context.sizes;
        final all = rows(context);
        final q = fold(query.text.trim());
        final shown = q.isEmpty
            ? all
            : [
                for (final r in all)
                  if (r.value is AllProjects || r.search.contains(q)) r,
              ];
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: sheetPadding(context).copyWith(bottom: 0),
                  child: SheetTitle(title),
                ),
                // Many Groups: a search box saves scrolling.
                if (all.length > 10)
                  Padding(
                    padding: sheetPadding(context),
                    child: TextField(
                      controller: query,
                      // Phones: no autofocus, so the keyboard does not cover the list.
                      autofocus: !context.isCompact,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'Tìm Project, Group',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                  ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final r in shown)
                        ListTile(
                          contentPadding: EdgeInsetsDirectional.only(
                            start: z.space(r.indent ? 10 : 4),
                            end: z.space(2),
                          ),
                          leading: ProjectDot(
                            r.color,
                            factor: r.indent ? 1.2 : 1.5,
                          ),
                          title: Text(
                            r.label,
                            style: r.indent
                                ? null
                                : const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (r.value == current) const Icon(Icons.check),
                              if (r.project != null && !filter)
                                IconButton(
                                  tooltip: 'Thêm Group vào ${r.label}',
                                  icon: const Icon(
                                    Icons.create_new_folder_outlined,
                                  ),
                                  onPressed: () async {
                                    final id = await editGroup(
                                      context,
                                      ref,
                                      project: r.project!,
                                    );
                                    if (id != null && context.mounted) {
                                      Navigator.pop(
                                        context,
                                        OneGroup(r.project!.id, id),
                                      );
                                    }
                                  },
                                ),
                            ],
                          ),
                          onTap: () =>
                              Navigator.pop(context, r.value as ProjectFilter),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Row of color swatches.
class ColorSwatches extends StatelessWidget {
  const ColorSwatches({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final Color selected;
  final ValueChanged<Color> onSelected;

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    return Wrap(
      spacing: z.space(2.5),
      runSpacing: z.space(2.5),
      children: [
        for (final c in projectPalette)
          Semantics(
            button: true,
            selected: c == selected,
            label: 'Màu',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => onSelected(c),
              child: Container(
                width: z.swatch,
                height: z.swatch,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: c == selected
                      ? Border.all(color: colors.ink, width: z.space(0.75))
                      : null,
                ),
                child: c == selected
                    ? Icon(Icons.check, size: z.iconSm, color: Colors.white)
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}

/// Creates a Group in [project], or edits [group]: name and color.
/// Returns the Group id when saved.
Future<String?> editGroup(
  BuildContext context,
  WidgetRef ref, {
  required Project project,
  ProjectGroup? group,
}) async {
  final siblings = [
    for (final g
        in ref.read(groupsByProjectProvider)[project.id] ??
            const <ProjectGroup>[])
      if (g.id != group?.id) g,
  ];
  final name = TextEditingController(text: group?.name ?? '');
  var color = Color(
    group?.color ??
        nextGroupColor(
          [for (final c in projectPalette) c.toARGB32()],
          project.color,
          [for (final g in siblings) g.color],
        ),
  );
  final taken = {for (final g in siblings) g.name.trim().toLowerCase()};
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
                SheetTitle(
                  group == null ? 'Tạo Group' : 'Sửa Group',
                  subtitle: 'Trong Project ${project.name}',
                ),
                TextField(
                  controller: name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Tên Group',
                    prefixIcon: Padding(
                      padding: EdgeInsets.all(z.space(3.5)),
                      child: ProjectDot(color, factor: 1.5),
                    ),
                    errorText: duplicate
                        ? 'Project này đã có Group tên này'
                        : null,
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
  if (saved != true || name.text.trim().isEmpty) return null;
  final repo = ref.read(repositoryProvider);
  if (group == null) {
    return repo.createGroup(project.id, name.text, color.toARGB32());
  }
  await repo.updateGroup(group.id, name: name.text, color: color.toARGB32());
  return group.id;
}
