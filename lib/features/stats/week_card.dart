import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/format.dart';
import '../../state/providers.dart';
import '../day/day_pane.dart';

/// "Tuần này": closed by outcome, moves, and Tasks that keep slipping.
class WeekCard extends ConsumerWidget {
  const WeekCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(weekStatsProvider);
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;

    Widget number(String value, String label, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: text.titleLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: text.labelMedium?.copyWith(color: colors.inkMuted),
          ),
        ],
      ),
    );

    final total = s.closed;
    return Container(
      padding: EdgeInsets.all(z.space(4)),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(z.radiusLg),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.insights_outlined,
                size: z.iconSm,
                color: colors.inkMuted,
              ),
              SizedBox(width: z.space(2)),
              Expanded(
                child: Text(
                  'Tuần này · ${formatShortDay(s.start)} – ${formatShortDay(s.end)}',
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '${s.created} Task mới',
                style: text.labelMedium?.copyWith(color: colors.inkMuted),
              ),
            ],
          ),
          SizedBox(height: z.space(3)),
          Row(
            children: [
              number('${s.success}', 'Success', colors.success),
              number('${s.failed}', 'Failed', colors.overdue),
              number('${s.pass}', 'Pass', colors.inkMuted),
              number('${s.moves}', 'Lần dời', AppColors.of(context).accentText),
            ],
          ),
          if (total > 0) ...[
            SizedBox(height: z.space(3)),
            // Share of each outcome among the Tasks closed this week.
            ClipRRect(
              borderRadius: BorderRadius.circular(z.progressBar),
              child: SizedBox(
                height: z.progressBar * 1.5,
                child: Row(
                  children: [
                    if (s.success > 0)
                      Expanded(
                        flex: s.success,
                        child: ColoredBox(color: colors.success),
                      ),
                    if (s.failed > 0)
                      Expanded(
                        flex: s.failed,
                        child: ColoredBox(color: colors.overdue),
                      ),
                    if (s.pass > 0)
                      Expanded(
                        flex: s.pass,
                        child: ColoredBox(color: colors.closed),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (s.mostMoved.isNotEmpty) ...[
            SizedBox(height: z.space(3)),
            Text(
              'Hay bị dời',
              style: text.labelMedium?.copyWith(
                color: colors.inkMuted,
                fontWeight: FontWeight.w700,
              ),
            ),
            for (final (task, n) in s.mostMoved)
              InkWell(
                onTap: () => openTask(context, ref, task.id),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: z.space(1)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          task.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium,
                        ),
                      ),
                      Text(
                        '$n lần',
                        style: text.labelMedium?.copyWith(
                          color: n >= 3 ? colors.overdue : colors.inkMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
