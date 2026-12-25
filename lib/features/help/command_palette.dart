import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../core/text.dart';
import '../../data/db/database.dart';
import '../../domain/task_rules.dart';
import '../../state/providers.dart';
import '../../sync/sync_controller.dart';
import '../add/add_task_sheet.dart';
import 'shortcuts_help.dart';

/// One line in the palette: a command, or a Task to open.
class _Entry {
  const _Entry(this.icon, this.label, this.run, {this.detail, this.keys});

  final IconData icon;
  final String label;
  final String? detail;
  final List<String>? keys;
  final void Function(BuildContext context, WidgetRef ref) run;
}

/// Ctrl+K: type to find a Task or run a command, without the mouse.
Future<void> showCommandPalette(BuildContext context) => showDialog<void>(
  context: context,
  barrierColor: Colors.black26,
  builder: (_) => const _Palette(),
);

class _Palette extends ConsumerStatefulWidget {
  const _Palette();

  @override
  ConsumerState<_Palette> createState() => _PaletteState();
}

class _PaletteState extends ConsumerState<_Palette> {
  final _query = TextEditingController();
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() => _index = 0));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<_Entry> _commands() => [
    _Entry(
      Icons.add,
      'Thêm Task',
      (c, r) => showAddTask(
        c,
        r,
        day: switch (r.read(tabProvider)) {
          AppTab.calendar => r.read(selectedDateProvider),
          AppTab.today => dateOnly(r.read(nowProvider)),
          _ => null,
        },
      ),
      keys: ['N'],
    ),
    _Entry(Icons.today, 'Về Hôm nay', (c, r) {
      r.read(tabProvider.notifier).set(AppTab.calendar);
      r.read(selectedDateProvider.notifier).set(r.read(nowProvider));
    }, keys: ['T']),
    _Entry(
      Icons.today_outlined,
      'Mở tab Hôm nay',
      (c, r) => r.read(tabProvider.notifier).set(AppTab.today),
    ),
    _Entry(
      Icons.calendar_month_outlined,
      'Mở tab Lịch',
      (c, r) => r.read(tabProvider.notifier).set(AppTab.calendar),
    ),
    _Entry(Icons.warning_amber_rounded, 'Xem Task quá hạn', (c, r) {
      r.read(taskFilterProvider.notifier).set(TaskFilter.overdue);
      r.read(tabProvider.notifier).set(AppTab.tasks);
    }),
    _Entry(Icons.inbox_outlined, 'Xem Task không hạn', (c, r) {
      r.read(taskFilterProvider.notifier).set(TaskFilter.noDeadline);
      r.read(tabProvider.notifier).set(AppTab.tasks);
    }),
    _Entry(
      Icons.folder_outlined,
      'Mở tab Project',
      (c, r) => r.read(tabProvider.notifier).set(AppTab.projects),
    ),
    _Entry(
      Icons.sync,
      'Đồng bộ ngay',
      (c, r) => r.read(syncProvider.notifier).syncNow(),
    ),
    _Entry(
      Icons.settings_outlined,
      'Cài đặt',
      (c, r) => r.read(tabProvider.notifier).set(AppTab.settings),
    ),
    _Entry(
      Icons.keyboard_outlined,
      'Phím tắt',
      (c, r) => showShortcutsHelp(c),
      keys: ['?'],
    ),
  ];

  List<_Entry> _entries() {
    final q = fold(_query.text.trim());
    final commands = [
      for (final c in _commands())
        if (q.isEmpty || fold(c.label).contains(q)) c,
    ];
    if (q.isEmpty) return commands;
    final now = ref.read(nowProvider);
    final projects = ref.read(projectMapProvider);
    final groups = ref.read(groupMapProvider);
    final tasks = [
      for (final t in ref.read(tasksProvider).value ?? const <Task>[])
        if (fold(t.title).contains(q)) t,
    ]..sort((a, b) => compareForList(a, b, now));
    return [
      ...commands,
      // "Mở Group": jump to the Task tab filtered by a Group.
      for (final g in groups.values)
        if (projects[g.projectId] case final p?
            when fold('${p.name} ${g.name}').contains(q))
          _Entry(
            Icons.folder_outlined,
            'Mở Group ${projectGroupName(p.name, g.name)}',
            (c, r) {
              r
                  .read(taskProjectFilterProvider.notifier)
                  .set(OneGroup(p.id, g.id));
              r.read(taskFilterProvider.notifier).set(TaskFilter.all);
              r.read(tabProvider.notifier).set(AppTab.tasks);
            },
          ),
      for (final t in tasks.take(8))
        _Entry(
          t.isClosed ? Icons.check_box_outlined : Icons.check_box_outline_blank,
          t.title,
          (c, r) {
            if (t.deadlineDay != null) {
              r.read(tabProvider.notifier).set(AppTab.calendar);
              r.read(selectedDateProvider.notifier).set(t.deadlineDay!);
            } else {
              r.read(tabProvider.notifier).set(AppTab.tasks);
            }
            r.read(selectedTaskProvider.notifier).set(t.id);
          },
          detail: [
            formatDeadline(t.deadlineDate, t.deadlineTime, withYear: false),
            ?projectLabelOf(t, projects, groups),
          ].join(' · '),
        ),
    ];
  }

  void _run(_Entry e) {
    Navigator.pop(context);
    e.run(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final entries = _entries();
    final index = entries.isEmpty ? 0 : _index.clamp(0, entries.length - 1);
    return Align(
      alignment: const Alignment(0, -0.6),
      child: Material(
        color: colors.surface,
        elevation: 12,
        borderRadius: BorderRadius.circular(z.radiusXl),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: z.params.unit * z.scale * 140,
            maxHeight: z.params.unit * z.scale * 120,
          ),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  setState(() => _index = (index + 1) % entries.length),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () => setState(
                () => _index = (index - 1 + entries.length) % entries.length,
              ),
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _query,
                  autofocus: true,
                  style: text.titleMedium,
                  decoration: InputDecoration(
                    hintText: 'Tìm Task hoặc lệnh… (không cần dấu)',
                    prefixIcon: const Icon(Icons.search),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.all(z.space(4)),
                  ),
                  onSubmitted: (_) {
                    if (entries.isNotEmpty) _run(entries[index]);
                  },
                ),
                const Divider(height: 1),
                Flexible(
                  child: entries.isEmpty
                      ? Padding(
                          padding: EdgeInsets.all(z.space(6)),
                          child: Text(
                            'Không tìm thấy',
                            style: text.bodyMedium?.copyWith(
                              color: colors.inkMuted,
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: EdgeInsets.symmetric(vertical: z.space(2)),
                          itemCount: entries.length,
                          itemBuilder: (context, i) {
                            final e = entries[i];
                            return Material(
                              color: i == index
                                  ? colors.primarySoft
                                  : Colors.transparent,
                              child: ListTile(
                                leading: Icon(e.icon, size: z.iconMd),
                                title: Text(
                                  e.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: e.detail == null
                                    ? null
                                    : Text(e.detail!),
                                trailing: e.keys == null
                                    ? null
                                    : Wrap(
                                        spacing: z.space(1),
                                        children: [
                                          for (final k in e.keys!) KeyCap(k),
                                        ],
                                      ),
                                onTap: () => _run(e),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
