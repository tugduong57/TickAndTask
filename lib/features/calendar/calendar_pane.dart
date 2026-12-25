import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/lunar.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../domain/task_rules.dart';
import '../../state/providers.dart';
import '../add/add_task_sheet.dart';
import '../common/task_tile.dart';
import '../common/undo.dart';
import '../common/widgets.dart';
import '../projects/project_picker.dart';

/// Header: month title, Project filter, Hôm nay, previous and next.
class CalendarHeader extends ConsumerWidget {
  const CalendarHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(visibleMonthProvider);
    final collapsed = context.isCompact && ref.watch(calendarCollapsedProvider);
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final filter = ref.watch(calendarProjectFilterProvider);
    final filterLabel = projectFilterLabel(
      filter,
      ref.watch(projectMapProvider),
      ref.watch(groupMapProvider),
    );

    void shift(int n) {
      if (collapsed) {
        final day = addDays(ref.read(selectedDateProvider), 7 * n);
        ref.read(selectedDateProvider.notifier).set(day);
      } else {
        ref.read(visibleMonthProvider.notifier).shift(n);
      }
    }

    Future<void> filterTap() async {
      final picked = await pickProjectFilter(context, ref, filter);
      if (picked != null) {
        ref.read(calendarProjectFilterProvider.notifier).set(picked);
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Below this width the filter chip becomes an icon.
        final narrow =
            context.isCompact || constraints.maxWidth < z.calendarHeaderWide;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            z.space(4),
            z.space(3),
            z.space(2),
            z.space(1),
          ),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(z.radiusMd),
                    onTap: () => _pickMonth(context, ref, month),
                    child: Tooltip(
                      message: 'Chọn tháng, năm',
                      // The title may shrink to fit; the tap area does not.
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: z.hit),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          widthFactor: 1,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${monthTitle(month)} ',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  TextSpan(
                                    text: '${month.year}',
                                    style: TextStyle(
                                      color: colors.inkMuted,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              style: text.headlineSmall,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (narrow)
                IconButton(
                  tooltip: 'Lọc Project: $filterLabel',
                  isSelected: filter is! AllProjects,
                  selectedIcon: Icon(
                    Icons.filter_alt,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  icon: const Icon(Icons.filter_list),
                  onPressed: filterTap,
                )
              else
                Padding(
                  padding: EdgeInsets.only(right: z.space(2)),
                  child: InfoChip(
                    leading: Icon(Icons.filter_list, size: z.iconSm),
                    label: 'Project: $filterLabel',
                    onTap: filterTap,
                  ),
                ),
              InfoChip(
                label: 'Hôm nay',
                tooltip: 'Về Hôm nay (T)',
                onTap: () {
                  final today = dateOnly(ref.read(nowProvider));
                  ref.read(selectedDateProvider.notifier).set(today);
                },
              ),
              IconButton(
                tooltip: collapsed ? 'Tuần trước' : 'Tháng trước',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => shift(-1),
              ),
              IconButton(
                tooltip: collapsed ? 'Tuần sau' : 'Tháng sau',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => shift(1),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickMonth(
    BuildContext context,
    WidgetRef ref,
    DateTime month,
  ) async {
    var year = month.year;
    final now = ref.read(nowProvider);
    final picked = await showAdaptiveSheet<DateTime>(
      context,
      (context) => StatefulBuilder(
        builder: (context, setState) {
          final z = context.sizes;
          final colors = AppColors.of(context);
          final accent = Theme.of(context).colorScheme.primary;
          return SafeArea(
            child: Padding(
              padding: sheetPadding(context),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Năm trước',
                        icon: const Icon(Icons.chevron_left),
                        onPressed: () => setState(() => year--),
                      ),
                      Expanded(
                        child: Text(
                          '$year',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Năm sau',
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () => setState(() => year++),
                      ),
                    ],
                  ),
                  SizedBox(height: z.space(2)),
                  GridView.count(
                    crossAxisCount: 4,
                    shrinkWrap: true,
                    mainAxisSpacing: z.space(2),
                    crossAxisSpacing: z.space(2),
                    childAspectRatio: 2,
                    children: [
                      for (var m = 1; m <= 12; m++)
                        Builder(
                          builder: (context) {
                            final current =
                                year == month.year && m == month.month;
                            final thisMonth =
                                year == now.year && m == now.month;
                            return Material(
                              color: current ? accent : colors.surfaceMuted,
                              borderRadius: BorderRadius.circular(z.radiusMd),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(z.radiusMd),
                                onTap: () =>
                                    Navigator.pop(context, DateTime(year, m)),
                                child: Center(
                                  child: Text(
                                    'Th $m',
                                    style: TextStyle(
                                      fontWeight: current || thisMonth
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: current
                                          ? colors.onPrimary
                                          : thisMonth
                                          ? accent
                                          : colors.ink,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (picked != null) ref.read(visibleMonthProvider.notifier).show(picked);
  }
}

/// T2 ... CN, starting on the configured day.
class WeekdayRow extends ConsumerWidget {
  const WeekdayRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final colors = AppColors.of(context);
    final z = context.sizes;
    final labels = settings.mondayFirst
        ? weekdayShort
        : [weekdayShort.last, ...weekdayShort.take(6)];
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: z.space(2)),
      child: Row(
        children: [
          if (settings.showWeekNumbers) SizedBox(width: z.weekNumberColumn),
          for (final l in labels)
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: z.space(1.5),
                  horizontal: context.isCompact ? 0 : z.space(1.5),
                ),
                child: Text(
                  l,
                  textAlign: context.isCompact
                      ? TextAlign.center
                      : TextAlign.start,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colors.inkMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Month grid. Cell height is a share of the space available, so the grid
/// always fills the pane; cells show status dots per Task.
/// Changing month slides the grid in the direction of travel.
class MonthGrid extends ConsumerStatefulWidget {
  const MonthGrid({super.key});

  @override
  ConsumerState<MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends ConsumerState<MonthGrid> {
  DateTime? _shown;
  int _direction = 1;

  @override
  Widget build(BuildContext context) {
    final month = ref.watch(visibleMonthProvider);
    if (_shown != null && _shown != month) {
      _direction = month.isAfter(_shown!) ? 1 : -1;
    }
    _shown = month;
    final z = context.sizes;
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < z.swipeVelocity) return;
        ref.read(visibleMonthProvider.notifier).shift(v < 0 ? 1 : -1);
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final incoming = child.key == ValueKey(month);
          final from = Offset((incoming ? 0.08 : -0.08) * _direction, 0);
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: from, end: Offset.zero).animate(animation),
              child: child,
            ),
          );
        },
        child: _MonthCells(key: ValueKey(month), month: month),
      ),
    );
  }
}

class _MonthCells extends ConsumerWidget {
  const _MonthCells({super.key, required this.month});

  final DateTime month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final days = monthGridDays(month, mondayFirst: settings.mondayFirst);
    final weeks = days.length ~/ 7;
    final colors = AppColors.of(context);
    final z = context.sizes;
    final detailed = !context.isCompact;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: z.space(2)),
      child: Column(
        children: [
          for (var w = 0; w < weeks; w++)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (settings.showWeekNumbers)
                    SizedBox(
                      width: z.weekNumberColumn,
                      child: Padding(
                        padding: EdgeInsets.only(top: z.space(2)),
                        child: Text(
                          '${isoWeekNumber(days[w * 7])}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: colors.closed),
                        ),
                      ),
                    ),
                  for (final d in days.sublist(w * 7, w * 7 + 7))
                    Expanded(
                      child: DayCell(
                        day: d,
                        inMonth: d.month == month.month,
                        detailed: detailed,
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

class DayCell extends ConsumerStatefulWidget {
  const DayCell({
    super.key,
    required this.day,
    required this.inMonth,
    required this.detailed,
  });

  final DateTime day;
  final bool inMonth;
  final bool detailed;

  @override
  ConsumerState<DayCell> createState() => _DayCellState();
}

class _DayCellState extends ConsumerState<DayCell> {
  bool _dragOver = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final colors = AppColors.of(context);
    final z = context.sizes;
    final accent = Theme.of(context).colorScheme.primary;
    final now = ref.watch(nowProvider);
    final tasks = ref.watch(tasksByDayProvider)[dateKey(day)] ?? const [];
    final selected = isSameDay(day, ref.watch(selectedDateProvider));
    final today = isSameDay(day, now);
    final lunar = ref.watch(settingsProvider.select((s) => s.lunar))
        ? toLunar(day)
        : null;
    final note = ref.watch(dayNoteMapProvider)[dateKey(day)];

    void select() {
      ref.read(selectedDateProvider.notifier).set(day);
      ref.read(showNoDeadlineProvider.notifier).set(false);
    }

    void add() {
      select();
      showAddTask(context, ref, day: day);
    }

    // A day with a Note is circled: a fixed square, else the badge would
    // stretch across the cell.
    final circle = z.dayBadge * 1.2;
    final number = Container(
      constraints: BoxConstraints(minWidth: z.dayBadge),
      width: note != null ? circle : null,
      height: note != null ? circle : z.dayBadge,
      padding: note != null
          ? EdgeInsets.zero
          : EdgeInsets.symmetric(horizontal: z.space(1)),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: today ? colors.accent : null,
        // A day with a Note is circled in the Note's color.
        borderRadius: BorderRadius.circular(
          note != null ? circle / 2 : z.radiusSm * 1.2,
        ),
        border: note != null
            ? Border.all(color: Color(note.color), width: z.hairline * 2.2)
            // The picked day, when it is not today, gets a ring on phones.
            : selected && !today && !widget.detailed
            ? Border.all(color: accent, width: z.hairline * 1.5)
            : null,
      ),
      child: Text(
        '${day.day}',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontWeight: today || selected ? FontWeight.w700 : FontWeight.w500,
          color: today
              ? colors.onAccent
              : !widget.inMonth
              ? colors.closed
              : colors.ink,
        ),
      ),
    );

    Widget? lunarLabel({Color? on}) => lunar == null
        ? null
        : ExcludeSemantics(
            child: Text(
              lunar.cellLabel,
              maxLines: 1,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: z.textXs,
                fontWeight: lunar.isNotable ? FontWeight.w700 : FontWeight.w400,
                color:
                    on ??
                    (lunar.isNotable && widget.inMonth
                        ? colors.accentText
                        : colors.closed),
              ),
            ),
          );

    final Widget content = widget.detailed
        ? _DetailedCell(number: number, tasks: tasks, now: now, note: note)
        : Column(
            children: [
              SizedBox(height: z.space(1.5)),
              number,
              // Phone: the lunar day right under the date it belongs to.
              ?lunarLabel(),
              SizedBox(height: z.space(0.75)),
              _StatusDots(tasks: tasks, now: now),
            ],
          );

    final cell = DragTarget<TaskDrag>(
      onWillAcceptWithDetails: (d) =>
          d.data.all.any((t) => t.deadlineDate != dateKey(day)),
      onMove: (_) {
        if (!_dragOver) setState(() => _dragOver = true);
      },
      onLeave: (_) => setState(() => _dragOver = false),
      onAcceptWithDetails: (d) {
        setState(() => _dragOver = false);
        // Each Task keeps its own time; one Undo for the whole drop.
        final tasks = d.data.all;
        final byTime = <String?, List<String>>{};
        for (final t in tasks) {
          (byTime[t.deadlineTime] ??= []).add(t.id);
        }
        final repo = ref.read(repositoryProvider);
        withUndo(
          context,
          ref,
          tasks.length == 1
              ? 'Đã dời sang ${formatDayMonth(day)}'
              : 'Đã dời ${tasks.length} Task sang ${formatDayMonth(day)}',
          () async {
            final undos = [
              for (final e in byTime.entries)
                await repo.changeDeadline(e.value, dateKey(day), e.key),
            ];
            return () async {
              for (final u in undos.reversed) {
                await u();
              }
            };
          },
        );
        ref.read(selectionProvider.notifier).set(const {});
      },
      builder: (context, candidates, _) {
        final dropping = _dragOver && candidates.isNotEmpty;
        return Material(
          color: dropping
              ? colors.primarySoft
              : !widget.detailed && selected && !today
              ? colors.primarySoft.withValues(alpha: 0.5)
              : !widget.inMonth && widget.detailed
              ? colors.surfaceMuted
              : Colors.transparent,
          shape: widget.detailed
              ? RoundedRectangleBorder(
                  side: BorderSide(
                    color: selected || dropping ? accent : colors.line,
                    width: selected || dropping
                        ? z.hairline * 1.6
                        : z.hairline * 0.5,
                  ),
                )
              : RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(z.radiusMd),
                ),
          child: MouseRegion(
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: InkWell(
              onTap: select,
              onLongPress: add,
              child: Stack(
                children: [
                  Positioned.fill(child: content),
                  // Desktop: lunar day in the top corner, beside the date.
                  if (widget.detailed && lunar != null && !_hover)
                    Positioned(
                      right: z.space(2),
                      top: z.space(1.5),
                      child: lunarLabel(on: today ? colors.onAccent : null)!,
                    ),
                  // Desktop: a small + appears on hover to add a Task here.
                  if (widget.detailed && _hover && !dropping)
                    Positioned(
                      top: z.space(0.5),
                      right: z.space(0.5),
                      child: IconButton(
                        tooltip: 'Thêm Task vào ${formatShortDay(day)}',
                        visualDensity: VisualDensity.compact,
                        iconSize: z.iconSm,
                        color: colors.inkMuted,
                        icon: const Icon(Icons.add),
                        onPressed: add,
                      ),
                    ),
                  if (dropping)
                    Positioned(
                      left: z.space(1),
                      right: z.space(1),
                      bottom: z.space(1),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: z.space(1.5),
                          vertical: z.space(0.75),
                        ),
                        decoration: BoxDecoration(
                          color: colors.ink,
                          borderRadius: BorderRadius.circular(z.radiusSm),
                        ),
                        child: Text(
                          'Thả để dời sang ${formatShortDay(day)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: colors.surface),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    return Semantics(
      label:
          '${formatLongDay(day)}, ${tasks.where((t) => !t.isClosed).length} việc'
          '${note == null ? '' : ', có Note ngày'}',
      selected: selected,
      child: cell,
    );
  }
}

/// Up to three dots, colored like the tick box: red overdue or Failed,
/// dark open, green Success, grey Pass; then +n.
class _StatusDots extends StatelessWidget {
  const _StatusDots({required this.tasks, required this.now});

  final List<Task> tasks;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final dots = [for (final k in dayDots(tasks, now)) dotColor(colors, k)];
    // Narrow cells: the dots shrink instead of spilling over.
    return SizedBox(
      height: z.dot * 2,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final c in dots.take(z.calendarMaxLines))
              Container(
                width: z.dot,
                height: z.dot,
                margin: EdgeInsets.symmetric(horizontal: z.dot / 4),
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
            if (dots.length > z.calendarMaxLines)
              Text(
                '+${dots.length - z.calendarMaxLines}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.inkMuted,
                  fontSize: z.textXs * 0.9,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Desktop cell: day number, crisp status dots per Task (red overdue or
/// Failed, dark open, green Success, grey Pass), and optional Note ngày badge.
class _DetailedCell extends StatelessWidget {
  const _DetailedCell({
    required this.number,
    required this.tasks,
    required this.now,
    this.note,
  });

  final Widget number;
  final List<Task> tasks;
  final DateTime now;
  final DayNote? note;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final dots = [for (final k in dayDots(tasks, now)) dotColor(colors, k)];
    final noteText = note?.body.trim() ?? '';
    final dotSize = z.desktopDot;
    final dotGap = z.space(1);
    final numberHeight = note != null ? z.dayBadge * 1.2 : z.dayBadge;
    final noteHeight = math.max(z.textSm * 1.65, scaler.scale(z.textSm) * 1.55);
    final topGap = z.space(1.5);
    final noteGap = z.space(1);
    final noteTotal = noteHeight + noteGap;

    return LayoutBuilder(
      builder: (context, c) {
        final innerW = math.max(0.0, c.maxWidth - z.space(2));
        final innerH = math.max(0.0, c.maxHeight - z.space(2) - numberHeight);
        final dotsW = math.max(dotSize, innerW - z.space(1.5));
        final cols = math.max(
          1,
          ((dotsW + dotGap) / (dotSize + dotGap)).floor(),
        );

        final showNote =
            noteText.isNotEmpty &&
            (dots.isEmpty
                ? innerH >= noteTotal
                : innerH >= topGap + dotSize + noteTotal);
        final dotsH = innerH - topGap - (showNote ? noteTotal : 0.0);
        final maxRows = dotsH < dotSize
            ? 0
            : math
                  .max(1, ((dotsH + dotGap) / (dotSize + dotGap)).floor())
                  .clamp(1, 3);
        final capacity = cols * maxRows;

        Widget? dotsWidget;
        if (dots.isNotEmpty && capacity > 0) {
          final textScale = scaler.scale(z.textXs) / z.textXs;
          final overflow = dots.length > capacity;
          final twoDigits = overflow && (dots.length - (capacity - 2)) >= 10;
          final needSlots = ((twoDigits ? 2.5 : 1.7) * textScale).ceil();
          final reserved = overflow
              ? math.min(needSlots, math.max(1, capacity - 1))
              : 0;
          final shown = overflow
              ? math.max(0, capacity - reserved)
              : dots.length;
          final rest = dots.length - shown;
          dotsWidget = Padding(
            padding: EdgeInsets.only(
              top: topGap,
              left: z.space(0.75),
              right: z.space(0.75),
            ),
            child: Tooltip(
              excludeFromSemantics: true,
              waitDuration: const Duration(milliseconds: 500),
              message: _dotsTooltip(tasks),
              child: Wrap(
                spacing: dotGap,
                runSpacing: dotGap,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final color in dots.take(shown))
                    Container(
                      width: dotSize,
                      height: dotSize,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  if (rest > 0)
                    Text(
                      '+$rest',
                      style: text.labelSmall?.copyWith(
                        color: colors.inkMuted,
                        fontSize: z.textXs,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
          );
        }

        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minHeight: 0,
            maxHeight: double.infinity,
            child: Padding(
              padding: EdgeInsets.all(z.space(1)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Align(alignment: Alignment.topLeft, child: number),
                  ?dotsWidget,
                  if (showNote)
                    Padding(
                      padding: EdgeInsets.only(top: noteGap),
                      child: Tooltip(
                        excludeFromSemantics: true,
                        message: noteText,
                        waitDuration: const Duration(milliseconds: 500),
                        child: Container(
                          height: noteHeight,
                          padding: EdgeInsets.symmetric(horizontal: z.space(1)),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            color: Color(note!.color).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(z.radiusSm),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.sticky_note_2_outlined,
                                size: z.iconXs,
                                color: Color(note!.color),
                              ),
                              SizedBox(width: z.space(1)),
                              Expanded(
                                child: Text(
                                  noteText.split('\n').first,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.labelSmall?.copyWith(
                                    color: colors.ink,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static String _dotsTooltip(List<Task> tasks) {
    final lines = [
      for (final t in tasks.take(5))
        t.deadlineTime == null
            ? '• ${t.title}'
            : '• ${t.title} · ${t.deadlineTime}',
      if (tasks.length > 5) '+${tasks.length - 5} việc khác',
    ];
    return lines.join('\n');
  }
}

/// Week strip shown above the day's Tasks once a day is picked (phone).
class WeekStrip extends ConsumerWidget {
  const WeekStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedDateProvider);
    final settings = ref.watch(settingsProvider);
    final start = startOfWeek(selected, mondayFirst: settings.mondayFirst);
    final colors = AppColors.of(context);
    final z = context.sizes;
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < z.swipeVelocity) return;
        ref
            .read(selectedDateProvider.notifier)
            .set(addDays(selected, v < 0 ? 7 : -7));
      },
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > z.swipeVelocity * 0.7) {
          ref.read(calendarCollapsedProvider.notifier).set(false);
        }
      },
      child: Column(
        children: [
          const WeekdayRow(),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: z.space(2)),
            child: Row(
              children: [
                if (settings.showWeekNumbers)
                  SizedBox(width: z.weekNumberColumn),
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: SizedBox(
                      height: z.weekStripRow,
                      child: DayCell(
                        day: addDays(start, i),
                        inMonth: true,
                        detailed: false,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Mở lại cả tháng',
            child: InkWell(
              onTap: () =>
                  ref.read(calendarCollapsedProvider.notifier).set(false),
              child: SizedBox(
                height: z.space(5),
                width: double.infinity,
                child: Icon(
                  Icons.keyboard_arrow_down,
                  size: z.iconSm,
                  color: colors.closed,
                ),
              ),
            ),
          ),
          const Divider(height: 1),
        ],
      ),
    );
  }
}

/// Live preview card for the selected day under the phone month calendar.
/// Tapping opens the full day view (collapsing the month to [WeekStrip]).
class TodaySummary extends ConsumerWidget {
  const TodaySummary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    final selected = dateOnly(ref.watch(selectedDateProvider));
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final isToday = isSameDay(selected, now);
    final key = dateKey(selected);
    final allTasks = ref.watch(tasksProvider).value ?? const <Task>[];
    final dayTasks = [
      for (final t in allTasks)
        if (t.deletedAt == null && t.deadlineDate == key) t,
    ]..sort((a, b) => compareForList(a, b, now));
    final openTasks = [
      for (final t in dayTasks)
        if (!t.isClosed) t,
    ];
    final overdue = isToday
        ? allTasks.where((t) => t.isOverdue(now)).length
        : dayTasks.where((t) => t.isOverdue(now)).length;
    final note = ref.watch(dayNoteMapProvider)[key];
    final noteText = note?.body.trim() ?? '';
    final previewTasks = dayTasks.take(2).toList();
    final extra = dayTasks.length - previewTasks.length;

    final title = isToday
        ? (openTasks.isEmpty && overdue == 0
              ? 'Hôm nay không còn việc nào'
              : 'Hôm nay: ${openTasks.length} việc chưa xong')
        : (openTasks.isEmpty
              ? (dayTasks.isEmpty
                    ? '${formatShortDay(selected)}: chưa có việc'
                    : '${formatShortDay(selected)}: xong ${dayTasks.length} việc')
              : '${formatShortDay(selected)}: ${openTasks.length} việc chưa xong');

    return Padding(
      padding: EdgeInsets.fromLTRB(
        z.space(4),
        z.space(2),
        z.space(4),
        z.space(1),
      ),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(z.radiusCard),
          side: BorderSide(color: colors.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(z.radiusCard),
          onTap: () {
            ref.read(calendarCollapsedProvider.notifier).set(true);
          },
          child: Padding(
            padding: EdgeInsets.all(z.space(3)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: z.space(2),
                        runSpacing: z.space(0.5),
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (overdue > 0)
                            Text(
                              '$overdue quá hạn',
                              style: text.bodySmall?.copyWith(
                                color: colors.overdue,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(width: z.space(1)),
                    Text(
                      'Chi tiết',
                      style: text.labelMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: z.iconSm,
                      color: colors.primary,
                    ),
                  ],
                ),
                if (note != null) ...[
                  SizedBox(height: z.space(1.5)),
                  Row(
                    children: [
                      Container(
                        width: z.hairline * 3,
                        height: z.textSm * 1.2,
                        margin: EdgeInsets.only(right: z.space(1.5)),
                        decoration: BoxDecoration(
                          color: Color(note.color),
                          borderRadius: BorderRadius.circular(z.radiusSm),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          noteText.isEmpty ? 'Ngày đã khoanh' : noteText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: noteText.isEmpty
                                ? colors.inkMuted
                                : colors.ink,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                for (final t in previewTasks) ...[
                  SizedBox(height: z.space(1)),
                  Row(
                    children: [
                      Container(
                        width: z.dot * 1.1,
                        height: z.dot * 1.1,
                        margin: EdgeInsets.only(right: z.space(2)),
                        decoration: BoxDecoration(
                          color: dotColor(colors, dotKindOf(t, now)),
                          shape: BoxShape.circle,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          t.title.isEmpty ? '(Chưa có tên)' : t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: t.isClosed ? colors.closed : colors.ink,
                          ),
                        ),
                      ),
                      if (t.deadlineTime != null) ...[
                        SizedBox(width: z.space(2)),
                        Text(
                          t.deadlineTime!,
                          style: text.labelSmall?.copyWith(
                            color: t.isOverdue(now)
                                ? colors.overdue
                                : colors.inkMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                if (extra > 0) ...[
                  SizedBox(height: z.space(0.75)),
                  Padding(
                    padding: EdgeInsets.only(left: z.dot * 1.1 + z.space(2)),
                    child: Text(
                      '+$extra việc khác',
                      style: text.labelSmall?.copyWith(color: colors.inkMuted),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
