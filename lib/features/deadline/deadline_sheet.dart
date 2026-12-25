import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../common/undo.dart';
import '../common/widgets.dart';

/// New Deadline chosen in the sheet. [date] null means Không hạn.
class DeadlineChoice {
  const DeadlineChoice(this.date, this.time);

  final String? date;
  final String? time;
}

/// Opens Đổi Deadline for [tasks] and applies the choice with Undo.
/// Shared by List Task, Chi tiết Task and multi-select.
Future<void> changeDeadline(
  BuildContext context,
  WidgetRef ref,
  List<Task> tasks,
) async {
  if (tasks.isEmpty) return;
  final first = tasks.first;
  final choice = await showAdaptiveSheet<DeadlineChoice>(
    context,
    (_) => DeadlineSheet(
      subtitle: tasks.length == 1
          ? '${first.title} · đang là '
                '${formatDeadline(first.deadlineDate, first.deadlineTime, withYear: false)}'
          : '${tasks.length} Task',
      date: tasks.length == 1 ? first.deadlineDate : null,
      time: tasks.length == 1 ? first.deadlineTime : null,
    ),
  );
  if (choice == null || !context.mounted) return;
  await applyDeadline(context, ref, [for (final t in tasks) t.id], choice);
}

Future<void> applyDeadline(
  BuildContext context,
  WidgetRef ref,
  List<String> ids,
  DeadlineChoice choice,
) => withUndo(
  context,
  ref,
  choice.date == null
      ? 'Đã chuyển sang Không hạn'
      : 'Đã dời sang ${formatDayMonth(parseDateKey(choice.date!))}',
  () => ref
      .read(repositoryProvider)
      .changeDeadline(ids, choice.date, choice.time),
);

class DeadlineSheet extends ConsumerStatefulWidget {
  const DeadlineSheet({
    super.key,
    required this.subtitle,
    this.date,
    this.time,
  });

  final String subtitle;
  final String? date;
  final String? time;

  @override
  ConsumerState<DeadlineSheet> createState() => _DeadlineSheetState();
}

class _DeadlineSheetState extends ConsumerState<DeadlineSheet> {
  late DateTime _month;
  late String? _time = widget.time;

  @override
  void initState() {
    super.initState();
    final base = widget.date == null
        ? ref.read(clockProvider)()
        : parseDateKey(widget.date!);
    _month = DateTime(base.year, base.month);
  }

  void _pick(DateTime? day) => Navigator.pop(
    context,
    DeadlineChoice(
      day == null ? null : dateKey(day),
      day == null ? null : _time,
    ),
  );

  Future<void> _pickTime() async {
    final (h, m) = _time == null ? (17, 0) : parseTimeKey(_time!);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: h, minute: m),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() => _time = timeKey(picked.hour, picked.minute));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final today = dateOnly(ref.watch(nowProvider));
    final current = widget.date == null ? null : parseDateKey(widget.date!);
    final quick = [
      ('Hôm nay', today),
      ('Ngày mai', addDays(today, 1)),
      ('Thứ 2 tới', nextMonday(today)),
      // More room on Desktop: two more common targets.
      if (!context.isCompact) ...[
        ('Chủ nhật này', addDays(today, 7 - today.weekday)),
        ('Cuối tháng', DateTime(today.year, today.month + 1, 0)),
      ],
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: sheetPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetTitle('Đổi Deadline', subtitle: widget.subtitle),
            LayoutBuilder(
              builder: (context, c) {
                // Phone: one row of 4. Desktop: two rows of 3.
                final cols = context.isCompact ? 4 : 3;
                final gap = z.space(2);
                final w = (c.maxWidth - gap * (cols - 1)) / cols;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final (label, day) in quick)
                      SizedBox(
                        width: w,
                        child: _QuickButton(
                          label: label,
                          detail: formatDayMonth(day),
                          current: current != null && isSameDay(day, current),
                          onTap: () => _pick(day),
                        ),
                      ),
                    SizedBox(
                      width: w,
                      child: _QuickButton(
                        label: 'Không hạn',
                        detail: 'Bỏ ngày',
                        current: widget.date == null,
                        onTap: () => _pick(null),
                      ),
                    ),
                  ],
                );
              },
            ),
            SizedBox(height: z.space(3)),
            MiniMonth(
              month: _month,
              selected: current,
              today: today,
              onMonth: (m) => setState(() => _month = m),
              onDay: _pick,
            ),
            Divider(height: z.space(5)),
            Row(
              children: [
                Icon(Icons.schedule, size: z.iconMd, color: colors.inkMuted),
                SizedBox(width: z.space(2.5)),
                Text(
                  'Giờ',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: colors.inkMuted),
                ),
                SizedBox(width: z.space(3)),
                // Common times are one tap; anything else opens the picker.
                Expanded(
                  child: Wrap(
                    spacing: z.space(1.5),
                    runSpacing: z.space(1.5),
                    alignment: WrapAlignment.end,
                    children: [
                      for (final t in const ['09:00', '12:00', '17:00'])
                        ChoiceChip(
                          label: Text(t),
                          selected: _time == t,
                          showCheckmark: false,
                          onSelected: (on) =>
                              setState(() => _time = on ? t : null),
                        ),
                      ActionChip(
                        avatar: Icon(Icons.edit_outlined, size: z.iconXs),
                        label: Text(
                          _time != null &&
                                  !const [
                                    '09:00',
                                    '12:00',
                                    '17:00',
                                  ].contains(_time)
                              ? _time!
                              : 'Khác',
                        ),
                        onPressed: _pickTime,
                      ),
                      if (_time != null)
                        IconButton(
                          tooltip: 'Bỏ giờ',
                          visualDensity: VisualDensity.compact,
                          iconSize: z.iconSm,
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _time = null),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (widget.date != null && _time != widget.time) ...[
              SizedBox(height: z.space(3)),
              FilledButton(
                onPressed: () => _pick(parseDateKey(widget.date!)),
                child: Text(
                  _time == null
                      ? 'Lưu: bỏ giờ'
                      : 'Lưu giờ $_time cho ${formatShortDay(current!)}',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuickButton extends StatelessWidget {
  const _QuickButton({
    required this.label,
    required this.detail,
    required this.onTap,
    this.current = false,
  });

  final String label;
  final String detail;
  final VoidCallback onTap;

  /// The Task's Deadline is already this choice.
  final bool current;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.symmetric(
          vertical: z.space(2),
          horizontal: z.space(1),
        ),
        backgroundColor: current ? colors.primarySoft : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(z.radiusMd),
        ),
        side: BorderSide(color: current ? accent : colors.line),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(
              color: current ? accent : colors.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            detail,
            style: text.labelSmall?.copyWith(color: colors.inkMuted),
          ),
        ],
      ),
    );
  }
}

/// Compact month with dots, to see which days are already busy.
class MiniMonth extends ConsumerWidget {
  const MiniMonth({
    super.key,
    required this.month,
    required this.today,
    required this.onMonth,
    required this.onDay,
    this.selected,
  });

  final DateTime month;
  final DateTime today;
  final DateTime? selected;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final mondayFirst = ref.watch(settingsProvider).mondayFirst;
    final byDay = <String, int>{};
    for (final t in ref.watch(tasksProvider).value ?? const <Task>[]) {
      if (t.deadlineDate != null && t.status == TaskStatus.open) {
        byDay[t.deadlineDate!] = (byDay[t.deadlineDate!] ?? 0) + 1;
      }
    }
    final days = monthGridDays(month, mondayFirst: mondayFirst);
    final headers = mondayFirst
        ? weekdayShort
        : [weekdayShort.last, ...weekdayShort.take(6)];
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Tháng trước',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => onMonth(DateTime(month.year, month.month - 1)),
            ),
            Expanded(
              child: Text(
                'Tháng ${month.month}, ${month.year}',
                textAlign: TextAlign.center,
                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              tooltip: 'Tháng sau',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => onMonth(DateTime(month.year, month.month + 1)),
            ),
          ],
        ),
        Row(
          children: [
            for (final h in headers)
              Expanded(
                child: Center(
                  child: Text(
                    h,
                    style: text.labelSmall?.copyWith(color: colors.inkMuted),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: z.space(1)),
        for (var w = 0; w < days.length ~/ 7; w++)
          Row(
            children: [
              for (final d in days.sublist(w * 7, w * 7 + 7))
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(z.radiusMd),
                    onTap: () => onDay(d),
                    child: SizedBox(
                      height: z.miniDayRow,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: z.dayBadge * 1.08,
                            height: z.dayBadge,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSameDay(d, today) ? colors.accent : null,
                              borderRadius: BorderRadius.circular(
                                z.radiusSm * 1.2,
                              ),
                              border:
                                  selected != null && isSameDay(d, selected!)
                                  ? Border.all(
                                      color: accent,
                                      width: z.hairline * 1.5,
                                    )
                                  : null,
                            ),
                            child: Text(
                              '${d.day}',
                              style: text.bodyMedium?.copyWith(
                                fontWeight: isSameDay(d, today)
                                    ? FontWeight.w700
                                    : null,
                                color: isSameDay(d, today)
                                    ? colors.onAccent
                                    : d.month == month.month
                                    ? colors.ink
                                    : colors.closed,
                              ),
                            ),
                          ),
                          _Dots(count: byDay[dateKey(d)] ?? 0),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.of(context).ink;
    final z = context.sizes;
    final dot = z.miniDot;
    return SizedBox(
      height: dot * 2,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count.clamp(0, z.calendarMaxLines); i++)
            Container(
              width: dot,
              height: dot,
              margin: EdgeInsets.symmetric(horizontal: dot / 4),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
        ],
      ),
    );
  }
}
