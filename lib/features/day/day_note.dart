import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../common/undo.dart';
import '../common/widgets.dart';

/// Ring color offered first for a new Note ngày: purple, so it does not
/// read as a status (green Success, red overdue, orange today).
final defaultDayNoteColor = projectPalette[2].toARGB32();

/// Note ngày of [day] under the day's title: the Note itself, tap to edit,
/// or a quiet "Note ngày" button when the day has none.
class DayNoteCard extends ConsumerWidget {
  const DayNoteCard({super.key, required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = ref.watch(dayNoteMapProvider)[dateKey(day)];
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    if (note == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.only(left: z.space(2)),
          child: TextButton.icon(
            onPressed: () => showDayNoteEditor(context, ref, day),
            icon: Icon(Icons.edit_note, size: z.iconSm),
            label: const Text('Note ngày'),
          ),
        ),
      );
    }
    final ring = Color(note.color);
    final body = note.body.trim();
    return Padding(
      padding: EdgeInsets.fromLTRB(z.space(4), z.space(2), z.space(4), 0),
      child: Material(
        color: ring.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(z.radiusMd),
          side: BorderSide(color: ring, width: z.hairline * 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(z.radiusMd),
          onTap: () => showDayNoteEditor(context, ref, day),
          child: Padding(
            padding: EdgeInsets.all(z.space(3)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.sticky_note_2_outlined, size: z.iconSm, color: ring),
                SizedBox(width: z.space(2)),
                Expanded(
                  child: Text(
                    body.isEmpty ? 'Ngày đã khoanh, chưa có nội dung' : body,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(
                      color: body.isEmpty ? colors.inkMuted : colors.ink,
                      fontStyle: body.isEmpty ? FontStyle.italic : null,
                    ),
                  ),
                ),
                Icon(Icons.edit_outlined, size: z.iconXs, color: colors.closed),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Writes or removes the Note ngày of [day]: a few words and the color the
/// day is circled in on the calendar.
Future<void> showDayNoteEditor(
  BuildContext context,
  WidgetRef ref,
  DateTime day,
) async {
  final existing = ref.read(dayNoteMapProvider)[dateKey(day)];
  final result = await showAdaptiveSheet<_DayNoteResult>(
    context,
    (context) => _DayNoteSheet(day: day, note: existing),
  );
  if (result == null || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  final key = dateKey(day);
  if (result.delete) {
    await withUndo(
      context,
      ref,
      'Đã xóa Note ngày ${formatDayMonth(day)}',
      () => repo.deleteDayNote(key),
    );
  } else {
    await repo.setDayNote(key, result.body, result.color);
  }
}

class _DayNoteResult {
  const _DayNoteResult(this.body, this.color, {this.delete = false});

  final String body;
  final int color;
  final bool delete;
}

class _DayNoteSheet extends StatefulWidget {
  const _DayNoteSheet({required this.day, this.note});

  final DateTime day;
  final DayNote? note;

  @override
  State<_DayNoteSheet> createState() => _DayNoteSheetState();
}

class _DayNoteSheetState extends State<_DayNoteSheet> {
  late final _text = TextEditingController(text: widget.note?.body ?? '');
  late int _color = widget.note?.color ?? defaultDayNoteColor;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _DayNoteResult(_text.text, _color));

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    // Scrolls when the keyboard leaves little room, so the field and the
    // buttons stay reachable above it.
    return SafeArea(
      child: SingleChildScrollView(
        padding: sheetPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Note ngày ${formatLongDay(widget.day)}',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: z.space(1)),
            Text(
              'Không phải Task: ngày được khoanh tròn trên Lịch bằng màu bạn chọn.',
              style: text.bodySmall?.copyWith(color: colors.inkMuted),
            ),
            SizedBox(height: z.space(3)),
            TextField(
              controller: _text,
              autofocus: widget.note == null,
              minLines: 3,
              maxLines: 8,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              scrollPadding: EdgeInsets.all(z.space(20)),
              decoration: const InputDecoration(
                hintText: 'Sinh nhật, nghỉ phép, đi công tác...',
                border: OutlineInputBorder(),
              ),
            ),
            SizedBox(height: z.space(2)),
            Text('Màu khoanh', style: text.labelLarge),
            SizedBox(height: z.space(2)),
            Wrap(
              spacing: z.space(2),
              runSpacing: z.space(2),
              children: [
                for (final c in projectPalette)
                  _ColorDot(
                    color: c,
                    selected: c.toARGB32() == _color,
                    onTap: () => setState(() => _color = c.toARGB32()),
                  ),
              ],
            ),
            SizedBox(height: z.space(4)),
            Row(
              children: [
                if (widget.note != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.overdue,
                    ),
                    onPressed: () => Navigator.pop(
                      context,
                      _DayNoteResult('', _color, delete: true),
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Xóa'),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Hủy'),
                ),
                SizedBox(width: z.space(2)),
                FilledButton(onPressed: _save, child: const Text('Lưu')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final size = z.hit * 0.8;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Màu',
      child: InkResponse(
        onTap: onTap,
        radius: size / 2,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? color : Colors.transparent,
              width: z.hairline * 2.5,
            ),
          ),
          padding: EdgeInsets.all(z.space(0.75)),
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: selected
                ? Icon(Icons.check, size: z.iconSm, color: Colors.white)
                : null,
          ),
        ),
      ),
    );
  }
}
