import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/dates.dart';
import '../data/db/database.dart';
import '../domain/task_rules.dart';
import '../features/add/add_task_sheet.dart';
import '../features/calendar/calendar_pane.dart';
import '../features/common/task_tile.dart';
import '../features/common/typing.dart';
import '../features/common/undo.dart';
import '../features/common/widgets.dart';
import '../features/day/day_note.dart';
import '../features/day/day_pane.dart';
import '../features/detail/task_detail.dart';
import '../features/help/command_palette.dart';
import '../features/help/shortcuts_help.dart';
import '../features/help/welcome.dart';
import '../features/projects/projects_pane.dart';
import '../features/settings/settings_page.dart';
import '../features/tasks/task_browser.dart';
import '../features/today/today_page.dart';
import '../state/providers.dart';
import 'layout.dart';
import 'resizable_panes.dart';
import 'sizes.dart';
import 'theme.dart';

class _TabInfo {
  const _TabInfo(this.tab, this.label, this.icon, this.selectedIcon);

  final AppTab tab;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Top-level tabs on both phones and Desktop.
const _tabs = [
  _TabInfo(AppTab.today, 'Hôm nay', Icons.today_outlined, Icons.today),
  _TabInfo(
    AppTab.calendar,
    'Lịch',
    Icons.calendar_month_outlined,
    Icons.calendar_month,
  ),
  _TabInfo(AppTab.tasks, 'Task', Icons.checklist_outlined, Icons.checklist),
  _TabInfo(AppTab.projects, 'Project', Icons.folder_outlined, Icons.folder),
  _TabInfo(AppTab.settings, 'Cài đặt', Icons.settings_outlined, Icons.settings),
];

/// Top-level layout switching between phone and Desktop shells.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Text shared from another app: open Thêm Task with it.
    ref.listen(pendingShareProvider, (_, draft) {
      if (draft == null) return;
      ref.read(pendingShareProvider.notifier).set(null);
      showAddTask(context, ref, title: draft.title, link: draft.link);
    });
    // A day tapped on the "Lịch" widget.
    ref.listen(pendingDayRequestProvider, (_, request) {
      if (request == null) return;
      ref.read(pendingDayRequestProvider.notifier).set(null);
      switch (request.action) {
        case 'add':
          showAddTask(context, ref, day: request.day);
        case 'note':
          showDayNoteEditor(context, ref, request.day);
      }
    });
    return _Shortcuts(
      child: WelcomeGate(
        child: context.isCompact ? const _CompactShell() : const _WideShell(),
      ),
    );
  }
}

/// Open Tasks past their Deadline, for the badge on the Task tab.
final _overdueCountProvider = Provider<int>((ref) {
  final now = ref.watch(nowProvider);
  return (ref.watch(tasksProvider).value ?? const [])
      .where((t) => t.isOverdue(now))
      .length;
});

Widget _tabIcon(WidgetRef ref, _TabInfo t, {required bool selected}) {
  final icon = Icon(selected ? t.selectedIcon : t.icon);
  if (t.tab != AppTab.tasks) return icon;
  final n = ref.watch(_overdueCountProvider);
  return Badge(isLabelVisible: n > 0, label: Text('$n'), child: icon);
}

void _selectTab(WidgetRef ref, AppTab tab) {
  ref.read(selectionProvider.notifier).set(const {});
  ref.read(tabProvider.notifier).set(tab);
}

// ------------------------------------------------------------ phone

class _CompactShell extends ConsumerWidget {
  const _CompactShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(tabProvider);
    final collapsed = ref.watch(calendarCollapsedProvider);
    const tabs = _tabs;
    final page = switch (tab) {
      AppTab.today => const TodayPage(),
      AppTab.calendar => const _CompactCalendar(),
      AppTab.tasks => const TaskBrowser(),
      AppTab.projects => const ProjectsPane(),
      AppTab.settings => const SettingsPage(),
    };
    // Entry is mostly done on Desktop: a small button for quick capture.
    final fab = switch (tab) {
      AppTab.today ||
      AppTab.calendar ||
      AppTab.tasks => FloatingActionButton.small(
        tooltip: 'Thêm Task',
        onPressed: () => showAddTask(
          context,
          ref,
          day: switch (tab) {
            AppTab.calendar => ref.read(selectedDateProvider),
            AppTab.today => dateOnly(ref.read(nowProvider)),
            _ => null,
          },
        ),
        child: const Icon(Icons.add),
      ),
      _ => null,
    };
    return PopScope(
      // Back first folds the week strip open again, then leaves.
      canPop: !(tab == AppTab.calendar && collapsed),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(calendarCollapsedProvider.notifier).set(false);
      },
      child: Scaffold(
        // Solid blue bar with the tab name, as in the rest of the phone UI.
        appBar: AppBar(
          title: Text(tabs.firstWhere((t) => t.tab == tab).label),
          actions: [
            if (tab == AppTab.tasks) const TaskProjectFilterButton(),
            if (tab == AppTab.today || tab == AppTab.settings)
              const SyncBadge(onBar: true),
            SizedBox(width: context.space(2)),
          ],
        ),
        body: SafeArea(top: false, child: page),
        floatingActionButton: fab,
        bottomNavigationBar: NavigationBar(
          selectedIndex: tabs.indexWhere((t) => t.tab == tab),
          onDestinationSelected: (i) => _selectTab(ref, tabs[i].tab),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            for (final t in tabs)
              NavigationDestination(
                icon: _tabIcon(ref, t, selected: false),
                selectedIcon: _tabIcon(ref, t, selected: true),
                label: t.label,
              ),
          ],
        ),
      ),
    );
  }
}

class _CompactCalendar extends ConsumerWidget {
  const _CompactCalendar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collapsed = ref.watch(calendarCollapsedProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const CalendarHeader(),
        if (collapsed) ...[
          const WeekStrip(),
          const Expanded(child: DayPane()),
        ] else ...[
          // The month in one white card, like the rest of the phone UI.
          Expanded(
            child: AppCard(
              margin: EdgeInsets.fromLTRB(
                context.space(4),
                0,
                context.space(4),
                context.space(1),
              ),
              child: Column(
                children: [
                  SizedBox(height: context.space(2)),
                  const WeekdayRow(),
                  const Expanded(child: MonthGrid()),
                ],
              ),
            ),
          ),
          const TodaySummary(),
          // Room for the floating + button.
          SizedBox(height: context.sizes.touch * 1.4),
        ],
      ],
    );
  }
}

// ------------------------------------------------------------ desktop

class _WideShell extends ConsumerWidget {
  const _WideShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(tabProvider);
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Scaffold(
      body: Column(
        children: [
          Container(
            height: z.topBar,
            padding: EdgeInsets.symmetric(horizontal: z.space(3)),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(bottom: BorderSide(color: colors.line)),
            ),
            child: Row(
              children: [
                AppLogo(size: z.iconMd),
                SizedBox(width: z.space(2)),
                Expanded(
                  child: Text(
                    'Tick and Task',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const _OverdueBadge(),
                _SearchButton(onTap: () => showCommandPalette(context)),
                IconButton(
                  tooltip: 'Phím tắt (?)',
                  iconSize: z.iconSm,
                  icon: const Icon(Icons.keyboard_outlined),
                  onPressed: () => showShortcutsHelp(context),
                ),
                const SyncBadge(),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                NavigationRail(
                  selectedIndex: _tabs.indexWhere((t) => t.tab == tab),
                  onDestinationSelected: (i) =>
                      _selectTab(ref, _tabs[i].tab),
                  labelType: NavigationRailLabelType.all,
                  leading: Padding(
                    padding: EdgeInsets.symmetric(vertical: z.space(2)),
                    child: FloatingActionButton.small(
                      tooltip: 'Thêm Task (N)',
                      elevation: 0,
                      onPressed: () => showAddTask(
                        context,
                        ref,
                        day: switch (tab) {
                          AppTab.calendar => ref.read(selectedDateProvider),
                          AppTab.today => dateOnly(ref.read(nowProvider)),
                          _ => null,
                        },
                      ),
                      child: const Icon(Icons.add),
                    ),
                  ),
                  destinations: [
                    for (final t in _tabs)
                      NavigationRailDestination(
                        icon: _tabIcon(ref, t, selected: false),
                        selectedIcon: _tabIcon(ref, t, selected: true),
                        label: Text(t.label),
                      ),
                  ],
                ),
                VerticalDivider(width: z.hairline, color: colors.line),
                Expanded(
                  child: ColoredBox(
                    color: colors.surface,
                    child: _WideContent(tab: tab),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Tìm  Ctrl+K" in the Desktop title bar.
class _SearchButton extends StatelessWidget {
  const _SearchButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    // Two panes: not enough room for the wide field.
    if (!context.isExpanded) {
      return IconButton(
        tooltip: 'Tìm Task, lệnh (Ctrl+K)',
        iconSize: z.iconSm,
        icon: const Icon(Icons.search),
        onPressed: onTap,
      );
    }
    return Padding(
      padding: EdgeInsets.only(right: z.space(2)),
      child: Material(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(z.radiusMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(z.radiusMd),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: z.space(3),
              vertical: z.space(1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.search, size: z.iconSm, color: colors.inkMuted),
                SizedBox(width: z.space(2)),
                Text(
                  'Tìm Task, lệnh',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.inkMuted),
                ),
                SizedBox(width: z.space(4)),
                const KeyCap('Ctrl+K'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Windows has no reminders; the overdue count shows in the app instead.
class _OverdueBadge extends ConsumerWidget {
  const _OverdueBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(_overdueCountProvider);
    if (n == 0) return const SizedBox.shrink();
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.only(right: context.space(2)),
      child: InfoChip(
        label: '$n quá hạn',
        foreground: colors.overdue,
        background: colors.overdueSoft,
        dense: true,
        onTap: () {
          ref.read(taskFilterProvider.notifier).set(TaskFilter.overdue);
          ref.read(taskProjectFilterProvider.notifier).set(const AllProjects());
          _selectTab(ref, AppTab.tasks);
        },
      ),
    );
  }
}

class _WideContent extends ConsumerWidget {
  const _WideContent({required this.tab});

  final AppTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = context.layoutMode;
    final expanded = mode == LayoutMode.expanded;
    final selectedId = ref.watch(selectedTaskProvider);
    ref.watch(settingsProvider); // ratios
    final settings = ref.read(settingsProvider.notifier);
    final spec = LayoutScope.of(context).spec;

    Widget panes(String id, List<Widget> children) => ResizablePanes(
      ratios: settings.ratiosFor(id),
      defaultRatios: spec.defaultRatios[id]!,
      onChanged: (r) => settings.setRatios(id, r),
      children: children,
    );

    final detail = selectedId == null
        ? const DetailPlaceholder()
        : TaskDetailView(key: ValueKey(selectedId), taskId: selectedId);

    // In two panes the detail covers the list, with a back button.
    Widget listOrDetail(Widget list) => selectedId == null
        ? list
        : TaskDetailView(
            key: ValueKey(selectedId),
            taskId: selectedId,
            onBack: () => ref.read(selectedTaskProvider.notifier).set(null),
          );

    final calendar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const CalendarHeader(),
        const WeekdayRow(),
        const Expanded(child: MonthGrid()),
        SizedBox(height: context.space(3)),
      ],
    );

    return switch (tab) {
      AppTab.today when expanded => panes('today.expanded', [
        const TodayPage(),
        detail,
      ]),
      AppTab.today => listOrDetail(const TodayPage()),
      AppTab.calendar when expanded => panes('calendar.expanded', [
        calendar,
        const DayPane(),
        detail,
      ]),
      AppTab.calendar => panes('calendar.medium', [
        calendar,
        listOrDetail(const DayPane()),
      ]),
      AppTab.tasks when expanded => panes('tasks.expanded', [
        const TaskBrowser(),
        detail,
      ]),
      AppTab.tasks => listOrDetail(const TaskBrowser()),
      AppTab.projects => const ProjectsPane(),
      AppTab.settings => const SettingsPage(),
    };
  }
}

// ------------------------------------------------------------ keyboard

/// N: Thêm Task · T: Hôm nay · arrows: change day · Space: Success ·
/// Del: Xóa · Ctrl+Z: Hoàn tác. Ignored while typing.
class _Shortcuts extends ConsumerWidget {
  const _Shortcuts({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void moveDay(int days) {
      final d = addDays(ref.read(selectedDateProvider), days);
      ref.read(selectedDateProvider.notifier).set(d);
      ref.read(selectedTaskProvider.notifier).set(null);
    }

    Future<void> onSelected(Future<void> Function(String id) action) async {
      final id = ref.read(selectedTaskProvider);
      if (id != null) await action(id);
    }

    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (isTyping() || ModalRoute.of(context)?.isCurrent == false) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        final ctrl =
            HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed;
        final tab = ref.read(tabProvider);
        final onCalendar = tab == AppTab.calendar;
        if (!ctrl &&
            (key == LogicalKeyboardKey.question ||
                key == LogicalKeyboardKey.f1 ||
                (key == LogicalKeyboardKey.slash &&
                    HardwareKeyboard.instance.isShiftPressed))) {
          showShortcutsHelp(context);
        } else if (ctrl && key == LogicalKeyboardKey.keyK) {
          showCommandPalette(context);
        } else if (!ctrl && key == LogicalKeyboardKey.f2) {
          final id = ref.read(selectedTaskProvider);
          if (id != null) ref.read(renamingProvider.notifier).set(id);
        } else if (!ctrl &&
            key == LogicalKeyboardKey.escape &&
            ref.read(selectionProvider).isNotEmpty) {
          ref.read(selectionProvider.notifier).set(const {});
        } else if (ctrl && key == LogicalKeyboardKey.keyZ) {
          ref.read(undoProvider).undo();
        } else if (ctrl) {
          return KeyEventResult.ignored;
        } else if (key == LogicalKeyboardKey.keyN) {
          showAddTask(
            context,
            ref,
            day: switch (tab) {
              AppTab.calendar => ref.read(selectedDateProvider),
              AppTab.today => dateOnly(ref.read(nowProvider)),
              _ => null,
            },
          );
        } else if (key == LogicalKeyboardKey.keyT) {
          ref.read(selectedDateProvider.notifier).set(ref.read(nowProvider));
        } else if (onCalendar && key == LogicalKeyboardKey.arrowLeft) {
          moveDay(-1);
        } else if (onCalendar && key == LogicalKeyboardKey.arrowRight) {
          moveDay(1);
        } else if (onCalendar && key == LogicalKeyboardKey.arrowUp) {
          moveDay(-7);
        } else if (onCalendar && key == LogicalKeyboardKey.arrowDown) {
          moveDay(7);
        } else if (key == LogicalKeyboardKey.space) {
          onSelected((id) async {
            final task = ref.read(taskProvider(id)).value;
            if (task == null || !context.mounted) return;
            await setStatusWithUndo(context, ref, [
              id,
            ], task.isClosed ? TaskStatus.open : TaskStatus.success);
          });
        } else if (key == LogicalKeyboardKey.delete) {
          onSelected((id) => deleteWithUndo(context, ref, [id]));
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: child,
    );
  }
}
