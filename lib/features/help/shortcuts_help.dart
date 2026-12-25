import 'package:flutter/material.dart';

import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../common/widgets.dart';

/// Keyboard shortcuts, as handled in app_shell.dart.
/// Arrow keys are drawn as icons: not every font has the arrow glyphs.
const shortcuts = <(List<String>, String)>[
  (['Ctrl+K'], 'Tìm Task hoặc lệnh'),
  (['N'], 'Thêm Task'),
  (['T'], 'Về Hôm nay'),
  (['left', 'right'], 'Ngày trước, ngày sau'),
  (['up', 'down'], 'Tuần trước, tuần sau'),
  (['Space'], 'Success / Mở lại Task đang chọn'),
  (['F2'], 'Đổi tên Task đang chọn'),
  (['Ctrl+click'], 'Chọn nhiều Task, rồi kéo vào Lịch'),
  (['Del'], 'Xóa Task đang chọn'),
  (['Ctrl+Z'], 'Hoàn tác'),
  (
    ['Ctrl+V'],
    'Dán link hoặc ảnh vào Task (bấm vào chỗ trống của Chi tiết trước)',
  ),
  (['?'], 'Bảng phím tắt'),
];

const _arrows = {
  'left': Icons.arrow_back,
  'right': Icons.arrow_forward,
  'up': Icons.arrow_upward,
  'down': Icons.arrow_downward,
};

/// Key cap, like on the "+ Thêm Task  N" button.
class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: z.space(1.5),
        vertical: z.space(0.25),
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(z.radiusSm),
      ),
      child: _arrows.containsKey(label)
          ? Icon(_arrows[label], size: z.textSm, color: colors.inkMuted)
          : Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.inkMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}

class _ShortcutList extends StatelessWidget {
  const _ShortcutList({this.items = shortcuts});

  final List<(List<String>, String)> items;

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (keys, label) in items)
          Padding(
            padding: EdgeInsets.symmetric(vertical: z.space(1)),
            child: Row(
              children: [
                SizedBox(
                  width: z.space(18),
                  child: Wrap(
                    spacing: z.space(1),
                    children: [for (final k in keys) KeyCap(k)],
                  ),
                ),
                Expanded(child: Text(label)),
              ],
            ),
          ),
      ],
    );
  }
}

Future<void> showShortcutsHelp(BuildContext context) => showAdaptiveSheet<void>(
  context,
  (context) => SafeArea(
    child: SingleChildScrollView(
      padding: sheetPadding(context),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [SheetTitle('Phím tắt'), _ShortcutList()],
      ),
    ),
  ),
);

/// Chi tiết column before a Task is picked: what to do next.
class DetailPlaceholder extends StatelessWidget {
  const DetailPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(z.space(6)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.task_alt, size: z.iconXl, color: colors.closed),
            SizedBox(height: z.space(3)),
            Text(
              'Chọn 1 Task để xem chi tiết',
              style: text.titleMedium?.copyWith(color: colors.inkMuted),
            ),
            SizedBox(height: z.space(5)),
            Container(
              padding: EdgeInsets.all(z.space(4)),
              decoration: BoxDecoration(
                color: colors.surfaceMuted,
                borderRadius: BorderRadius.circular(z.radiusLg),
              ),
              child: DefaultTextStyle.merge(
                style: text.bodySmall?.copyWith(color: colors.inkMuted),
                child: _ShortcutList(items: shortcuts.take(8).toList()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
