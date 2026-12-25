// Faithful 1:1 Flutter redraw of android/app/src/main/res/layout/calendar_widget_{4r,5r,6r,7r}.xml
// and cal_item_{note,task,empty}.xml, fed by buildCalendarWidget().
// Enforces strict ClipRect on fixed-height containers so any real Android
// clipping, row slicing, or badge overlap is faithfully exposed during visual QA.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tick_and_task/domain/task_rules.dart';
import 'package:tick_and_task/state/providers.dart';
import 'package:tick_and_task/widget/calendar_widget.dart';

class WidgetPalette {
  const WidgetPalette({
    required this.surface,
    required this.ink,
    required this.muted,
    required this.closed,
    required this.overdue,
    required this.accent,
    required this.line,
    required this.success,
    required this.primary,
    required this.primaryText,
    required this.today,
    required this.onToday,
    required this.selected,
    required this.primarySoftBorder,
    required this.actionBg,
    required this.cardBg,
    required this.noteBg,
    required this.onBadge,
    required this.successSoft,
    required this.overdueSoft,
    required this.passSoft,
  });

  final Color surface, ink, muted, closed, overdue, accent, line, success;
  final Color primary, primaryText, today, onToday, selected, primarySoftBorder;
  final Color actionBg, cardBg, noteBg, onBadge, successSoft, overdueSoft;
  final Color passSoft;

  // From res/values/widget_colors.xml.
  static const light = WidgetPalette(
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF16233B),
    muted: Color(0xFF55627A),
    closed: Color(0xFF7F8BA0),
    overdue: Color(0xFFC62828),
    accent: Color(0xFFB04A00),
    line: Color(0xFFD4DDE6),
    success: Color(0xFF2E7D32),
    primary: Color(0xFF1565C0),
    primaryText: Color(0xFF1565C0),
    today: Color(0xFFE35000),
    onToday: Color(0xFFFFFFFF),
    selected: Color(0xFFD6E7FB),
    primarySoftBorder: Color(0xFF9EC5F4),
    actionBg: Color(0xFFF4F7FB),
    cardBg: Color(0xFFF7F9FC),
    noteBg: Color(0xFFF3F0FA),
    onBadge: Color(0xFFFFFFFF),
    successSoft: Color(0xFFE3F3E5),
    overdueSoft: Color(0xFFFBE9E7),
    passSoft: Color(0xFFEDF0F5),
  );

  // From res/values-night/widget_colors.xml.
  static const dark = WidgetPalette(
    surface: Color(0xFF162030),
    ink: Color(0xFFEDF2FA),
    muted: Color(0xFFA5B1C4),
    closed: Color(0xFF7C889E),
    overdue: Color(0xFFEF7A72),
    accent: Color(0xFFFFAA6B),
    line: Color(0xFF2E3A4E),
    success: Color(0xFF7CC47F),
    primary: Color(0xFF9CBEF8),
    primaryText: Color(0xFFE6F0FF),
    today: Color(0xFFFF8F3F),
    onToday: Color(0xFF0E1521),
    selected: Color(0xFF213C66),
    primarySoftBorder: Color(0xFF4A78B8),
    actionBg: Color(0xFF1E2B3E),
    cardBg: Color(0xFF1D293B),
    noteBg: Color(0xFF23203A),
    onBadge: Color(0xFF0E1521),
    successSoft: Color(0xFF1A3321),
    overdueSoft: Color(0xFF3B2023),
    passSoft: Color(0xFF263042),
  );
}

class WidgetTierSpec {
  const WidgetTierSpec({
    required this.name,
    required this.widgetHeight,
    required this.padH,
    required this.padV,
    required this.headerH,
    required this.titleSp,
    required this.iconDp,
    required this.todayW,
    required this.todayH,
    required this.todaySp,
    required this.todayMr,
    required this.wdH,
    required this.wdSp,
    required this.gridPadV,
    required this.cellDp,
    required this.wrapW,
    required this.wrapH,
    required this.noteDp,
    required this.ringStrokeDp,
    required this.numSp,
    required this.divMargin,
    required this.bottomH,
    required this.dayH,
    required this.daySp,
    required this.actH,
    required this.actSp,
    required this.actPadT,
    this.itemRowH = 36,
  });

  final String name;
  final double widgetHeight;
  final double padH, padV, headerH, titleSp, iconDp;
  final double todayW, todayH, todaySp, todayMr;
  final double wdH, wdSp, gridPadV, cellDp, wrapW, wrapH, noteDp, ringStrokeDp;
  final double numSp;
  final double divMargin, bottomH, dayH, daySp, actH, actSp, actPadT;
  final double itemRowH;

  // Must match tool/widget/gen_calendar_layout.py and CalendarWidgetProvider.WidgetTier exactly.
  static const r4 = WidgetTierSpec(
    name: '4 dòng (300dp)',
    widgetHeight: 300,
    padH: 8,
    padV: 5,
    headerH: 26,
    titleSp: 13.5,
    iconDp: 26,
    todayW: 52,
    todayH: 20,
    todaySp: 9.5,
    todayMr: 8,
    wdH: 12,
    wdSp: 9,
    gridPadV: 3,
    cellDp: 20,
    wrapW: 34,
    wrapH: 20,
    noteDp: 7,
    ringStrokeDp: 1.8,
    numSp: 9.0,
    divMargin: 2,
    bottomH: 106,
    dayH: 18,
    daySp: 11,
    actH: 26,
    actSp: 10.5,
    actPadT: 3,
  );

  static const r5 = WidgetTierSpec(
    name: '5 dòng (380dp)',
    widgetHeight: 380,
    padH: 10,
    padV: 7,
    headerH: 30,
    titleSp: 14.5,
    iconDp: 28,
    todayW: 56,
    todayH: 22,
    todaySp: 10,
    todayMr: 8,
    wdH: 13,
    wdSp: 9.5,
    gridPadV: 3,
    cellDp: 26,
    wrapW: 39,
    wrapH: 26,
    noteDp: 8,
    ringStrokeDp: 2.0,
    numSp: 10.5,
    divMargin: 2,
    bottomH: 152,
    dayH: 22,
    daySp: 12,
    actH: 32,
    actSp: 11,
    actPadT: 4,
  );

  static const r6 = WidgetTierSpec(
    name: '6 dòng (460dp)',
    widgetHeight: 460,
    padH: 10,
    padV: 8,
    headerH: 32,
    titleSp: 15.5,
    iconDp: 30,
    todayW: 58,
    todayH: 24,
    todaySp: 10,
    todayMr: 8,
    wdH: 14,
    wdSp: 10,
    gridPadV: 4,
    cellDp: 29,
    wrapW: 43,
    wrapH: 29,
    noteDp: 9,
    ringStrokeDp: 2.2,
    numSp: 11.5,
    divMargin: 3,
    bottomH: 190,
    dayH: 24,
    daySp: 12.5,
    actH: 34,
    actSp: 11.5,
    actPadT: 4,
  );

  static const r7 = WidgetTierSpec(
    name: '7 dòng (550dp)',
    widgetHeight: 550,
    padH: 10,
    padV: 9,
    headerH: 34,
    titleSp: 16,
    iconDp: 32,
    todayW: 60,
    todayH: 24,
    todaySp: 10.5,
    todayMr: 8,
    wdH: 15,
    wdSp: 10.5,
    gridPadV: 4,
    cellDp: 32,
    wrapW: 46,
    wrapH: 32,
    noteDp: 9,
    ringStrokeDp: 2.4,
    numSp: 12,
    divMargin: 3,
    bottomH: 276,
    dayH: 24,
    daySp: 13,
    actH: 36,
    actSp: 12,
    actPadT: 4,
  );
}

class CalendarWidgetPreview extends StatelessWidget {
  const CalendarWidgetPreview({
    super.key,
    required this.container,
    this.day,
    this.monthShift = 0,
    this.tier = WidgetTierSpec.r5,
    this.dark = false,
    this.widgetWidth,
    this.label,
  });

  final ProviderContainer container;
  final DateTime? day;
  final int monthShift;
  final WidgetTierSpec tier;
  final bool dark;
  final double? widgetWidth;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final palette = dark ? WidgetPalette.dark : WidgetPalette.light;
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto'),
        home: Material(
          child: Consumer(
            builder: (context, ref, _) {
              final now = ref.watch(nowProvider);
              var state = CalendarWidgetState.today(now);
              if (monthShift != 0) state = state.shift(monthShift, now);
              if (day != null) state = state.pick(day!, now);
              final data = buildCalendarWidget(
                tasks: ref.watch(tasksProvider).value ?? const [],
                notes: ref.watch(dayNoteMapProvider),
                now: now,
                state: state,
                projects: ref.watch(projectMapProvider),
                groups: ref.watch(groupMapProvider),
              );
              return _HomeScreen(
                data: data,
                tier: tier,
                palette: palette,
                dark: dark,
                widgetWidth: widgetWidth,
                label: label,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _HomeScreen extends StatelessWidget {
  const _HomeScreen({
    required this.data,
    required this.tier,
    required this.palette,
    required this.dark,
    this.widgetWidth,
    this.label,
  });

  final Map<String, Object?> data;
  final WidgetTierSpec tier;
  final WidgetPalette palette;
  final bool dark;
  final double? widgetWidth;
  final String? label;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? const [Color(0xFF1A2230), Color(0xFF0E131B)]
            : const [Color(0xFF4B6476), Color(0xFF2E3D48)],
      ),
    ),
    padding: const EdgeInsets.fromLTRB(16, 40, 16, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '09:41',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 44,
            fontWeight: FontWeight.w300,
          ),
        ),
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Text(
              label!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          )
        else
          const SizedBox(height: 14),
        Center(
          child: SizedBox(
            width: widgetWidth,
            height: tier.widgetHeight,
            child: _CalendarCard(data: data, tier: tier, p: palette),
          ),
        ),
        const Spacer(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            for (var i = 0; i < 4; i++)
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({
    required this.data,
    required this.tier,
    required this.p,
  });

  final Map<String, Object?> data;
  final WidgetTierSpec tier;
  final WidgetPalette p;

  @override
  Widget build(BuildContext context) {
    final t = tier;
    final cells = (data['cells']! as List).cast<Map<String, Object?>>();
    final day = data['day']! as Map<String, Object?>;
    final tasks = (day['tasks']! as List).cast<Map<String, Object?>>();
    final noteColor = day['noteColor'] as int?;
    final note = (day['note'] as String?) ?? '';
    final hasNote = noteColor != null;
    final more = (day['more'] as int?) ?? 0;

    final todayKey = data['today'] as String? ?? '';
    final shownMonth = data['month'] as String? ?? '';
    final isOtherMonth =
        shownMonth.isNotEmpty &&
        todayKey.length >= 7 &&
        shownMonth != todayKey.substring(0, 7);

    Widget headerIcon(IconData icon) => SizedBox(
      width: t.iconDp,
      height: t.iconDp,
      child: Icon(icon, size: t.iconDp * 0.68, color: p.muted),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        color: p.surface,
        padding: EdgeInsets.symmetric(horizontal: t.padH, vertical: t.padV),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: t.headerH,
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(
                        data['title']! as String,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.accent,
                          fontSize: t.titleSp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  Opacity(
                    opacity: isOtherMonth ? 1 : 0,
                    child: Container(
                      width: t.todayW,
                      height: t.todayH,
                      margin: EdgeInsets.only(right: t.todayMr),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.selected,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Hôm nay',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.primaryText,
                          fontSize: t.todaySp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  headerIcon(Icons.chevron_left),
                  headerIcon(Icons.chevron_right),
                  headerIcon(Icons.refresh),
                  headerIcon(Icons.add),
                ],
              ),
            ),
            SizedBox(
              height: t.wdH,
              child: Row(
                children: [
                  for (final w in (data['weekdays']! as List).cast<String>())
                    Expanded(
                      child: Text(
                        w,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: p.muted,
                          fontSize: t.wdSp,
                          fontWeight: FontWeight.bold,
                          height: 1,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: t.gridPadV),
                child: Column(
                  children: [
                    for (var w = 0; w < 6; w++)
                      Expanded(
                        child: ClipRect(
                          child: Row(
                            children: [
                              for (final c in cells.sublist(w * 7, w * 7 + 7))
                                Expanded(child: _Cell(cell: c, tier: t, p: p)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              height: 1,
              color: p.line,
              margin: EdgeInsets.symmetric(vertical: t.divMargin),
            ),
            SizedBox(
              height: t.bottomH,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: t.dayH,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              day['title']! as String,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.ink,
                                fontSize: t.daySp,
                                fontWeight: FontWeight.bold,
                                height: 1,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 6, right: 4),
                            child: Text(
                              'Chi tiết ›',
                              style: TextStyle(
                                color: p.primary,
                                fontSize: t.daySp,
                                fontWeight: FontWeight.bold,
                                height: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRect(
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (hasNote)
                              _NoteItem(
                                body: note.isEmpty ? 'Ngày đã khoanh' : note,
                                isBlank: note.isEmpty,
                                barColor: Color(noteColor),
                                p: p,
                              ),
                            for (final task in tasks)
                              SizedBox(
                                height: t.itemRowH,
                                child: _TaskRow(task: task, p: p),
                              ),
                            if (tasks.isEmpty)
                              SizedBox(
                                height: 64,
                                child: Center(
                                  child: Text(
                                    day['empty']! as String,
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                              )
                            else if (more > 0)
                              SizedBox(
                                height: 64,
                                child: Center(
                                  child: Text(
                                    '+$more việc khác · Mở app ›',
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: t.actH,
                    child: Padding(
                      padding: EdgeInsets.only(left: 2, right: 2, top: t.actPadT),
                      child: Row(
                        children: [
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.only(right: 4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.selected,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.primarySoftBorder),
                              ),
                              child: Text(
                                '+ Thêm Task',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.primaryText,
                                  fontSize: t.actSp,
                                  fontWeight: FontWeight.bold,
                                  height: 1,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.only(left: 4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.actionBg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.line),
                              ),
                              child: Text(
                                hasNote ? 'Sửa Note' : '+ Note ngày',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: t.actSp,
                                  fontWeight: FontWeight.bold,
                                  height: 1,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoteItem extends StatelessWidget {
  const _NoteItem({
    required this.body,
    required this.isBlank,
    required this.barColor,
    required this.p,
  });

  final String body;
  final bool isBlank;
  final Color barColor;
  final WidgetPalette p;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: p.actionBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.line),
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 14,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isBlank ? p.muted : p.ink,
                fontSize: 11,
                height: 1.15,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

List<int> _scaleSegments(List<int> counts, {int maxTotal = 16}) {
  final total = counts.fold<int>(0, (a, b) => a + b);
  if (total <= maxTotal) return [...counts];
  final out = List<int>.filled(4, 0);
  final remainders = List<double>.filled(4, 0);
  var assigned = 0;
  for (var i = 0; i < 4; i++) {
    if (counts[i] == 0) continue;
    final exact = counts[i] * maxTotal / total;
    final base = exact.floor().clamp(1, maxTotal);
    out[i] = base;
    remainders[i] = exact - base;
    assigned += base;
  }
  while (assigned < maxTotal) {
    var best = -1;
    for (var i = 0; i < 4; i++) {
      if (counts[i] > 0 && (best == -1 || remainders[i] > remainders[best])) {
        best = i;
      }
    }
    if (best == -1) break;
    out[best]++;
    remainders[best] = -1;
    assigned++;
  }
  while (assigned > maxTotal) {
    var best = -1;
    for (var i = 0; i < 4; i++) {
      if (out[i] > 1 && (best == -1 || out[i] > out[best])) {
        best = i;
      }
    }
    if (best == -1) break;
    out[best]--;
    assigned--;
  }
  return out;
}

class _SegmentedRingPainter extends CustomPainter {
  const _SegmentedRingPainter({
    required this.segs,
    required this.strokeWidth,
    required this.palette,
  });

  final List<int> segs;
  final double strokeWidth;
  final WidgetPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final scaled = _scaleSegments(segs);
    final total = scaled.fold<int>(0, (a, b) => a + b);
    if (total <= 0) return;
    final inset = strokeWidth / 2 + 0.5;
    final rect = Rect.fromLTRB(
      inset,
      inset,
      size.width - inset,
      size.height - inset,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt
      ..isAntiAlias = true;
    final colors = [
      palette.success,
      palette.overdue,
      palette.closed,
      palette.primary,
    ];
    if (total == 1) {
      final bucket = scaled.indexWhere((c) => c > 0);
      paint.color = colors[bucket < 0 ? 3 : bucket];
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2, false, paint);
      return;
    }
    final gapDeg = total <= 5
        ? 11.0
        : total <= 10
        ? 8.0
        : 5.5;
    final step = 360.0 / total;
    final sweep = math.max(4.0, step - gapDeg) * math.pi / 180.0;
    var idx = 0;
    for (var b = 0; b < 4; b++) {
      paint.color = colors[b];
      for (var k = 0; k < scaled[b]; k++) {
        final startDeg = -90.0 + idx * step + gapDeg / 2.0;
        canvas.drawArc(rect, startDeg * math.pi / 180.0, sweep, false, paint);
        idx++;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentedRingPainter oldDelegate) =>
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.palette != palette ||
      oldDelegate.segs.join(',') != segs.join(',');
}

class _Cell extends StatelessWidget {
  const _Cell({required this.cell, required this.tier, required this.p});

  final Map<String, Object?> cell;
  final WidgetTierSpec tier;
  final WidgetPalette p;

  @override
  Widget build(BuildContext context) {
    final today = cell['today']! as bool;
    final selected = cell['sel']! as bool;
    final noteColor = cell['ring'] as int?;
    final rawSegs = (cell['segs'] as List?)?.cast<int>() ?? const [0, 0, 0, 0];
    final segTotal = rawSegs.fold<int>(0, (a, b) => a + b);
    final size = tier.cellDp;

    return Center(
      child: SizedBox(
        width: tier.wrapW,
        height: tier.wrapH,
        child: Stack(
          children: [
            // Centered square: outer segmented Task ring + inset Today/Selected disc + day number.
            Center(
              child: SizedBox(
                width: size,
                height: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (segTotal > 0)
                      CustomPaint(
                        size: Size.square(size),
                        painter: _SegmentedRingPainter(
                          segs: rawSegs,
                          strokeWidth: tier.ringStrokeDp,
                          palette: p,
                        ),
                      ),
                    if (today && selected)
                      Container(
                        width: size - 5.2,
                        height: size - 5.2,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.today,
                          border: Border.all(color: p.primary, width: 2.0),
                        ),
                      )
                    else if (today)
                      Container(
                        width: size - 6.0,
                        height: size - 6.0,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.today,
                        ),
                      )
                    else if (selected)
                      Container(
                        width: size - 5.6,
                        height: size - 5.6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.selected,
                          border: Border.all(
                            color: p.primary,
                            width: 1.6,
                          ),
                        ),
                      ),
                    Text(
                      '${cell['n']}',
                      style: TextStyle(
                        fontSize: tier.numSp,
                        height: 1,
                        fontWeight: (today || selected)
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: today
                            ? p.onToday
                            : cell['in']! as bool
                            ? p.ink
                            : p.closed,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Small haloed color dot strictly at top-right outside the ring for Note ngày.
            if (noteColor != null)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  width: tier.noteDp,
                  height: tier.noteDp,
                  padding: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.surface,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(noteColor),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.task, required this.p});

  final Map<String, Object?> task;
  final WidgetPalette p;

  @override
  Widget build(BuildContext context) {
    final kind = DotKind.values[task['kind']! as int];
    final meta = (task['meta'] as String?) ?? '';
    final hasNote = ((task['note'] as String?) ?? '').isNotEmpty;
    final (Color color, bool filled, IconData? mark) = switch (kind) {
      DotKind.open => (p.closed, false, null),
      DotKind.overdue => (p.overdue, false, null),
      DotKind.success => (p.success, true, Icons.check),
      DotKind.failed => (p.overdue, true, Icons.close),
      DotKind.pass => (p.closed, true, Icons.remove),
    };
    final open = kind == DotKind.open || kind == DotKind.overdue;
    return Padding(
      padding: const EdgeInsets.only(left: 2, right: 4),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            height: 34,
            child: Center(
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: filled ? color : null,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: color, width: 2),
                ),
                child: mark == null
                    ? null
                    : Icon(mark, size: 13, color: Colors.white),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task['title']! as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: open ? p.ink : p.muted,
                      fontSize: 12,
                      height: 1.1,
                      decoration: open ? null : TextDecoration.lineThrough,
                    ),
                  ),
                  if (meta.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kind == DotKind.overdue ? p.overdue : p.muted,
                          fontSize: 9.5,
                          height: 1.1,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Opacity(
            opacity: hasNote ? 1 : 0,
            child: Icon(Icons.notes_outlined, size: 14, color: p.muted),
          ),
        ],
      ),
    );
  }
}
