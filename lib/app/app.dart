import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show FlutterQuillLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../background/device.dart';
import '../reminders/reminders.dart';
import '../state/providers.dart';
import '../sync/sync_controller.dart';
import '../widget/calendar_widget.dart';
import '../widget/today_widget.dart';
import '../features/bubble/bubble_page.dart';
import '../features/settings/settings_page.dart' show bubblePreferenceProvider;
import 'app_shell.dart';
import 'layout.dart';
import 'sizes.dart';
import 'theme.dart';

final navigatorKey = GlobalKey<NavigatorState>();

class TickAndTaskApp extends ConsumerStatefulWidget {
  const TickAndTaskApp({super.key});

  @override
  ConsumerState<TickAndTaskApp> createState() => _TickAndTaskAppState();
}

class _TickAndTaskAppState extends ConsumerState<TickAndTaskApp> {
  late final AppLifecycleListener _lifecycle;
  Timer? _reschedule;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        // A bubble, the widget or background sync may have written to the
        // database from another engine; refresh what is on screen.
        final db = ref.read(databaseProvider);
        db.notifyUpdates({
          for (final t in db.allTables) TableUpdate.onTable(t),
        });
        ref.read(syncProvider.notifier).syncNow();
        // The user may have changed bubble or notification settings.
        ref.invalidate(bubblePreferenceProvider);
        _refreshDevice();
      },
      onInactive: () {
        unawaited(ref.read(syncProvider.notifier).flushPendingSync());
      },
      onHide: () {
        unawaited(ref.read(syncProvider.notifier).flushPendingSync());
      },
      onPause: () {
        unawaited(ref.read(syncProvider.notifier).flushPendingSync());
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _reschedule?.cancel();
    super.dispose();
  }

  /// Keeps Android reminders and the home screen widget in step with the
  /// data. Debounced: a burst of edits reschedules once.
  void _refreshDevice() {
    if (!Reminders.supported &&
        !TodayWidget.supported &&
        !CalendarWidget.supported) {
      return;
    }
    _reschedule?.cancel();
    _reschedule = Timer(const Duration(seconds: 2), () async {
      final tasks = ref.read(tasksProvider).value;
      if (tasks == null) return;
      final now = DateTime.now();
      final projects = ref.read(projectMapProvider);
      final groups = ref.read(groupMapProvider);
      final settings = ref.read(settingsProvider);
      final plan = planReminders(
        tasks,
        settings,
        now,
        projects: projects,
        groups: groups,
        messages: ref.read(allMessagesProvider).value ?? const [],
      );
      await Reminders.schedule(
        plan,
        bubbles: await Reminders.bubblesAvailable(settings),
      );
      await TodayWidget.update(
        buildWidgetContent(tasks, now, projects: projects, groups: groups),
        jsonPayload: buildTodayWidgetJson(
          tasks,
          now,
          projects: projects,
          groups: groups,
        ),
      );
      await CalendarWidget.refresh(
        tasks: tasks,
        notes: ref.read(dayNoteMapProvider),
        now: now,
        mondayFirst: settings.mondayFirst,
        projects: projects,
        groups: groups,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // Keep sync alive and reminders in step with the data, without
    // rebuilding the whole app on every change.
    ref.listen(syncProvider, (_, _) {});
    ref.listen(tasksProvider, (_, _) => _refreshDevice());
    ref.listen(allMessagesProvider, (_, _) => _refreshDevice());
    ref.listen(projectsProvider, (_, _) => _refreshDevice());
    ref.listen(groupsProvider, (_, _) => _refreshDevice());
    ref.listen(dayNotesProvider, (_, _) => _refreshDevice());
    ref.listen(settingsProvider, (_, _) => _refreshDevice());
    ref.listen(settingsProvider.select((s) => s.backgroundSyncMinutes), (
      prev,
      next,
    ) {
      if (prev != next) {
        unawaited(Device.scheduleBackgroundSync(minutes: next));
      }
    });
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));

    return MaterialApp(
      title: 'Tick and Task',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      // Above the Navigator, so pages, dialogs and sheets all get the
      // same layout mode, sizes and scaled theme.
      builder: (context, child) => LayoutHost(child: child!),
      home: const AppShell(),
    );
  }
}

/// Works out layout mode and sizes for the window and the settings, and
/// provides them with a theme built from those sizes.
class LayoutHost extends ConsumerWidget {
  const LayoutHost({super.key, required this.child});

  final Widget child;

  /// Sizes move in small steps so dragging a window edge does not rebuild
  /// the theme on every pixel.
  static double _quantize(double v) => (v * 20).round() / 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spec = ref.watch(layoutSpecProvider);
    final params = ref.watch(sizeParamsProvider);
    final (uiSize, density, follow) = ref.watch(
      settingsProvider.select((s) => (s.uiSize, s.density, s.scaleWithWindow)),
    );
    final brightness = Theme.of(context).brightness;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final mode = spec.modeFor(width, textScale * uiSize.factor);
        final window = follow ? spec.scaleFor(mode, width) : 1.0;
        final sizes = AppSizes(
          params,
          scale: _quantize(window * uiSize.factor),
          density: density.factor,
        );
        return LayoutScope(
          spec: spec,
          mode: mode,
          child: SizesScope(
            sizes: sizes,
            child: Theme(
              data: AppTheme.build(
                brightness,
                sizes,
                wide: mode != LayoutMode.compact,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// The app inside a chat bubble: same theme and sizes, one screen.
class BubbleApp extends ConsumerWidget {
  const BubbleApp({super.key, required this.taskId});

  final String taskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    return MaterialApp(
      title: 'Tick and Task',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => LayoutHost(child: child!),
      home: BubblePage(taskId: taskId),
    );
  }
}
