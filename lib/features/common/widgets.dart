import 'package:flutter/material.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';

/// Blue square with a white tick.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: AppTheme.primary,
      borderRadius: BorderRadius.circular(size / 4),
    ),
    child: Icon(Icons.check, size: size * 0.75, color: Colors.white),
  );
}

/// Small rounded square in the Project's color. [factor] scales the token
/// size (1.5 in pickers and cards).
class ProjectDot extends StatelessWidget {
  const ProjectDot(this.color, {super.key, this.factor = 1});

  final Color color;
  final double factor;

  @override
  Widget build(BuildContext context) {
    final size = context.sizes.projectDot * factor;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size / 4),
      ),
    );
  }
}

/// Uppercase section title: QUÁ HẠN, HÔM NAY, HYPERLINK...
class SectionLabel extends StatelessWidget {
  const SectionLabel(
    this.text, {
    super.key,
    this.color,
    this.count,
    this.trailing,
    this.inset = true,
  });

  final String text;
  final Color? color;
  final int? count;
  final Widget? trailing;

  /// Lists inset the label; forms inside padded panes do not.
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final side = inset ? context.space(4) : 0.0;
    final t = Theme.of(context).textTheme;
    // "Hôm nay · 3": the name bold, the count quieter.
    final label = Text.rich(
      TextSpan(
        text: text,
        children: [
          if (count != null)
            TextSpan(
              text: '  ·  $count',
              style: TextStyle(
                color: colors.inkMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
      style: t.titleSmall?.copyWith(
        color: color ?? colors.ink,
        fontWeight: FontWeight.w700,
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        side,
        context.space(4),
        side,
        context.space(1.5),
      ),
      child: trailing == null
          ? label
          : Row(
              children: [
                Expanded(child: label),
                trailing!,
              ],
            ),
    );
  }
}

/// White rounded card with a thin border, on the pale page background.
/// Groups a block of content, like the cards in Cài đặt.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.margin});

  final Widget child;

  /// Defaults to the page gutter on the sides.
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) => Card(
    margin:
        margin ??
        EdgeInsets.fromLTRB(
          context.space(4),
          context.space(2),
          context.space(4),
          context.space(2),
        ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// Bordered chip used for Deadline, Project and dates.
class InfoChip extends StatelessWidget {
  const InfoChip({
    super.key,
    required this.label,
    this.leading,
    this.onTap,
    this.foreground,
    this.background,
    this.dense = false,
    this.tooltip,
  });

  final String label;
  final Widget? leading;
  final VoidCallback? onTap;
  final Color? foreground;
  final Color? background;
  final bool dense;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final fg = foreground ?? colors.ink;
    final chip = Material(
      color: background ?? colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(z.radiusMd),
        side: BorderSide(
          color: background == null ? colors.line : Colors.transparent,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(z.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: z.space(dense ? 2 : 2.5),
            vertical: z.space(dense ? 1 : 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, SizedBox(width: z.space(1.5))],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // A small chip that does something still gets a 48 dp tap area
    // around it (Android guideline), without growing visually.
    final target = onTap == null
        ? chip
        : Semantics(
            button: true,
            label: tooltip == null ? label : '$label, $tooltip',
            onTap: onTap,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: z.hit, minWidth: z.hit),
                child: Center(widthFactor: 1, heightFactor: 1, child: chip),
              ),
            ),
          );
    return tooltip == null ? target : Tooltip(message: tooltip, child: target);
  }
}

/// Bold title at the top of a sheet or dialog, with an optional subtitle.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: context.space(3)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (subtitle != null)
                  Padding(
                    padding: EdgeInsets.only(top: context.space(0.5)),
                    child: Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(color: colors.inkMuted),
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Bottom sheet on phones, dialog on wider windows. [maxWidthUnits] is in
/// grid units so the dialog grows with the UI size.
Future<T?> showAdaptiveSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  double maxWidthUnits = 110,
}) {
  if (context.isCompact) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: builder(context),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              context.sizes.params.unit * context.sizes.scale * maxWidthUnits,
        ),
        child: Padding(
          padding: EdgeInsets.only(top: context.space(5)),
          child: builder(context),
        ),
      ),
    ),
  );
}

/// Horizontal padding of sheet content.
EdgeInsets sheetPadding(BuildContext context) => EdgeInsets.fromLTRB(
  context.space(5),
  0,
  context.space(5),
  context.space(4),
);

/// Centered message for empty panes, with an optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(z.space(6)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: z.iconXl, color: colors.closed),
            SizedBox(height: z.space(3)),
            Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.inkMuted),
            ),
            if (actionLabel != null) ...[
              SizedBox(height: z.space(4)),
              FilledButton.tonal(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
