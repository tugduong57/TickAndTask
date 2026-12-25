import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/backup.dart';
import '../../data/demo_data.dart';
import '../../services/app_signature.dart';
import '../../state/providers.dart';
import '../../sync/google_gateway.dart';
import '../../sync/sync_controller.dart';
import '../../sync/sync_errors.dart';
import '../../sync/sync_log.dart';
import 'package:tick_bubble/tick_bubble.dart';
import '../common/undo.dart';
import '../common/widgets.dart';
import '../help/shortcuts_help.dart';

/// Sync state in the top bar: Đã đồng bộ, Đang đồng bộ or Lỗi.
class SyncBadge extends ConsumerWidget {
  const SyncBadge({super.key, this.showLabel = true, this.onBar = false});

  final bool showLabel;

  /// On the blue top bar: one color, the bar's text color.
  final bool onBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncProvider);
    final now = ref.watch(nowProvider);
    final colors = AppColors.of(context);
    final (IconData icon, Color color, String label) = switch (status.phase) {
      SyncPhase.syncing => (Icons.sync, colors.inkMuted, 'Đang đồng bộ'),
      SyncPhase.error => (Icons.sync_problem, colors.overdue, 'Lỗi đồng bộ'),
      SyncPhase.connecting => (
        Icons.cloud_sync_outlined,
        colors.inkMuted,
        'Đang kết nối',
      ),
      SyncPhase.needsSignIn => (
        Icons.sync_problem,
        colors.overdue,
        'Cần đăng nhập lại',
      ),
      SyncPhase.idle => (
        Icons.cloud_done_outlined,
        colors.inkMuted,
        status.lastSyncAt == null
            ? 'Chưa đồng bộ'
            : 'Đã đồng bộ ${formatSyncTime(status.lastSyncAt!, now)}',
      ),
      SyncPhase.signedOut || SyncPhase.notConfigured => (
        Icons.cloud_off_outlined,
        colors.closed,
        'Chỉ trên máy này',
      ),
    };
    final tint = onBar ? colors.onBar : color;
    return Tooltip(
      message: status.message ?? label,
      child: InkWell(
        borderRadius: BorderRadius.circular(context.sizes.radiusMd),
        onTap: () => ref.read(tabProvider.notifier).set(AppTab.settings),
        // At least the 48 dp tap target, also on the top bar.
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: context.sizes.hit),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.space(2),
              vertical: context.space(1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: context.sizes.iconSm, color: tint),
                if (showLabel) ...[
                  SizedBox(width: context.space(1.5)),
                  Text(
                    label,
                    style: Theme.of(
                      context,
                    ).textTheme.labelMedium?.copyWith(color: tint),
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

/// The "Phát triển" card; on in debug builds, off for screenshots.
bool showDevSettings = kDebugMode;

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final colors = AppColors.of(context);
    final android = defaultTargetPlatform == TargetPlatform.android;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              LayoutScope.of(context).spec.contentMaxWidth *
              context.sizes.scale,
        ),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            context.space(4),
            context.space(3),
            context.space(4),
            context.space(10),
          ),
          children: [
            // Phones: the name is on the top bar.
            if (!context.isCompact)
              Text(
                'Cài đặt',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            const SectionLabel('Đồng bộ', inset: false),
            const _SyncSection(),
            const SectionLabel('Giao diện', inset: false),
            _Card(
              children: [
                _ChoiceRow(
                  title: 'Cỡ giao diện',
                  child: SegmentedButton<UiSize>(
                    showSelectedIcon: false,
                    segments: [
                      for (final u in UiSize.values)
                        ButtonSegment(
                          value: u,
                          label: FittedBox(child: Text(u.label)),
                        ),
                    ],
                    selected: {settings.uiSize},
                    onSelectionChanged: (v) =>
                        controller.update((s) => s.copyWith(uiSize: v.first)),
                  ),
                ),
                _ChoiceRow(
                  title: 'Mật độ',
                  child: SegmentedButton<Density>(
                    showSelectedIcon: false,
                    segments: [
                      for (final d in Density.values)
                        ButtonSegment(value: d, label: Text(d.label)),
                    ],
                    selected: {settings.density},
                    onSelectionChanged: (v) =>
                        controller.update((s) => s.copyWith(density: v.first)),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Co giãn theo cửa sổ'),
                  value: settings.scaleWithWindow,
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(scaleWithWindow: v)),
                ),
                const _SizePreview(),
                if (!context.isCompact)
                  ListTile(
                    leading: const Icon(Icons.keyboard_outlined),
                    title: const Text('Phím tắt'),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: context.sizes.iconSm,
                    ),
                    onTap: () => showShortcutsHelp(context),
                  ),
              ],
            ),
            const SectionLabel('Hiển thị', inset: false),
            _Card(
              children: [
                ListTile(
                  title: const Text('Tuần bắt đầu'),
                  trailing: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: true, label: Text('T2')),
                      ButtonSegment(value: false, label: Text('CN')),
                    ],
                    selected: {settings.mondayFirst},
                    onSelectionChanged: (v) => controller.update(
                      (s) => s.copyWith(mondayFirst: v.first),
                    ),
                  ),
                ),
                _ChoiceRow(
                  title: 'Theme',
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('Theo máy'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Sáng'),
                      ),
                      ButtonSegment(value: ThemeMode.dark, label: Text('Tối')),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (v) => controller.update(
                      (s) => s.copyWith(themeMode: v.first),
                    ),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Lịch âm'),
                  value: settings.lunar,
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(lunar: v)),
                ),
                SwitchListTile(
                  title: const Text('Hiện số tuần'),
                  value: settings.showWeekNumbers,
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(showWeekNumbers: v)),
                ),
                if (!context.isCompact)
                  ListTile(
                    title: const Text('Độ rộng cột'),
                    trailing: TextButton(
                      onPressed: settings.paneRatios.isEmpty
                          ? null
                          : controller.resetLayout,
                      child: const Text('Đặt lại'),
                    ),
                  ),
              ],
            ),
            const SectionLabel('Nhắc nhở', inset: false),
            _Card(
              children: [
                if (!android)
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(
                      'Chỉnh trên điện thoại',
                      style: TextStyle(color: colors.inkMuted),
                    ),
                  ),
                // Settings are per device: on Desktop these would do nothing.
                if (android) ...[
                  SwitchListTile(
                    title: const Text('Trước 1 ngày'),
                    value: settings.remindDayBefore,
                    onChanged: (v) => controller.update(
                      (s) => s.copyWith(remindDayBefore: v),
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('Đúng hạn'),
                    value: settings.remindOnTime,
                    onChanged: (v) =>
                        controller.update((s) => s.copyWith(remindOnTime: v)),
                  ),
                  ListTile(
                    title: const Text('Giờ nhắc mặc định'),
                    trailing: Text(
                      timeKey(
                        settings.reminderMinutes ~/ 60,
                        settings.reminderMinutes % 60,
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    onTap: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: settings.reminderMinutes ~/ 60,
                          minute: settings.reminderMinutes % 60,
                        ),
                      );
                      if (t != null) {
                        controller.update(
                          (s) => s.copyWith(
                            reminderMinutes: t.hour * 60 + t.minute,
                          ),
                        );
                      }
                    },
                  ),
                  const Divider(),
                  const _BubbleTile(),
                  const Divider(),
                  SwitchListTile(
                    title: const Text('Bản tin sáng'),
                    value: settings.digestEnabled,
                    onChanged: (v) =>
                        controller.update((s) => s.copyWith(digestEnabled: v)),
                  ),
                  if (settings.digestEnabled)
                    ListTile(
                      title: const Text('Giờ gửi bản tin'),
                      trailing: Text(
                        timeKey(
                          settings.digestMinutes ~/ 60,
                          settings.digestMinutes % 60,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      onTap: () async {
                        final t = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(
                            hour: settings.digestMinutes ~/ 60,
                            minute: settings.digestMinutes % 60,
                          ),
                        );
                        if (t != null) {
                          controller.update(
                            (s) => s.copyWith(
                              digestMinutes: t.hour * 60 + t.minute,
                            ),
                          );
                        }
                      },
                    ),
                  const _BackgroundSyncTile(),
                ],
              ],
            ),
            if (!android && !kIsWeb) ...[
              const SectionLabel('Dữ liệu', inset: false),
              const _BackupCard(),
            ],
            if (showDevSettings) ...[
              const SectionLabel('Phát triển', inset: false),
              _Card(
                children: [
                  ListTile(
                    leading: const Icon(Icons.science_outlined),
                    title: const Text('Tạo dữ liệu mẫu'),
                    onTap: () async {
                      await seedDemoData(
                        ref.read(repositoryProvider),
                        ref.read(clockProvider)(),
                      );
                      if (context.mounted) {
                        showMessage(context, 'Đã tạo dữ liệu mẫu');
                      }
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SyncSection extends ConsumerWidget {
  const _SyncSection();

  Future<void> _signIn(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(syncProvider.notifier);
    try {
      final pending = await controller.signIn();
      var importOffline = false;
      if (pending.offlineTasks > 0 && context.mounted) {
        importOffline =
            await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Dữ liệu trên máy này'),
                content: Text(
                  'Có ${pending.offlineTasks} Task tạo khi chưa đăng nhập. '
                  'Chuyển chúng vào tài khoản ${pending.account.email}?\n\n'
                  'Mỗi tài khoản có database riêng; nếu giữ riêng, các Task '
                  'này vẫn còn khi bạn đăng xuất.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Giữ riêng'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Chuyển vào'),
                  ),
                ],
              ),
            ) ??
            false;
      }
      await controller.finishSignIn(pending, importOffline: importOffline);
    } on Object catch (e) {
      final sha1 = await appSigningSha1();
      if (!context.mounted) return;
      final (:text, :detail) = describeSignInError(e);
      showError(
        context,
        text,
        detail: [
          ?detail,
          if (sha1 != null)
            'SHA-1 của bản đang cài:\n$sha1\n\n'
                'Trong Google Cloud → Credentials, client Android '
                '(package com.tugduong57.tick_and_task) phải có đúng SHA-1 này.',
        ].join('\n\n'),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncProvider);
    final colors = AppColors.of(context);
    final now = ref.watch(nowProvider);
    final controller = ref.read(syncProvider.notifier);
    final problem =
        status.phase == SyncPhase.error ||
        status.phase == SyncPhase.needsSignIn;

    if (status.phase == SyncPhase.notConfigured) {
      return _Card(
        children: [
          ListTile(
            leading: const Icon(Icons.key_off_outlined),
            title: const Text('Chưa cấu hình Google OAuth'),
          ),
        ],
      );
    }

    if (!status.signedIn) {
      return _Card(
        children: [
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: const Text('Tài khoản Google'),
            trailing: FilledButton(
              onPressed: () => _signIn(context, ref),
              child: const Text('Đăng nhập'),
            ),
          ),
        ],
      );
    }

    return _Card(
      children: [
        ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: Text(status.email!),
          subtitle: const Text('Tài khoản Google'),
          trailing: TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Đăng xuất?'),
                  content: const Text(
                    'Dữ liệu của tài khoản vẫn giữ trên máy và trong Sheet. '
                    'App chuyển sang database dùng khi chưa đăng nhập.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Hủy'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Đăng xuất'),
                    ),
                  ],
                ),
              );
              if (ok ?? false) await controller.signOut();
            },
            child: const Text('Đăng xuất'),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.table_chart_outlined),
          title: const Text('File Sheet: $spreadsheetTitle'),
          trailing: Icon(Icons.open_in_new, size: context.sizes.iconSm),
          enabled: status.spreadsheetId != null,
          onTap: () => launchUrl(
            Uri.parse(
              'https://docs.google.com/spreadsheets/d/${status.spreadsheetId}',
            ),
            mode: LaunchMode.externalApplication,
          ),
        ),
        ListTile(
          leading: Icon(
            problem ? Icons.sync_problem : Icons.cloud_done_outlined,
            color: problem ? colors.overdue : null,
          ),
          title: Text(switch (status.phase) {
            SyncPhase.syncing => 'Đang đồng bộ...',
            SyncPhase.connecting => 'Đang kết nối Google...',
            _ when status.lastSyncAt == null => 'Chưa đồng bộ',
            _ => 'Đã đồng bộ ${formatSyncTime(status.lastSyncAt!, now)}',
          }),
          subtitle: problem
              ? Text(
                  status.message ?? '',
                  style: TextStyle(color: colors.overdue),
                )
              : null,
          trailing: status.phase == SyncPhase.needsSignIn
              ? FilledButton(
                  onPressed: () => _signIn(context, ref),
                  child: const Text('Đăng nhập lại'),
                )
              : OutlinedButton(
                  onPressed:
                      status.phase == SyncPhase.syncing ||
                          status.phase == SyncPhase.connecting
                      ? null
                      : controller.syncNow,
                  child: const Text('Đồng bộ ngay'),
                ),
        ),
        const _SyncLogTile(),
      ],
    );
  }
}

/// Title and subtitle above a full-width control, so wide segmented
/// buttons never squeeze the text.
/// What Android currently allows for bubbles; read again on resume.
final bubblePreferenceProvider = FutureProvider<BubblePreference>((ref) async {
  try {
    return await TickBubble.preference();
  } on Object {
    return BubblePreference.unsupported;
  }
});

/// Android: scheduled messages as chat bubbles, and whether Android lets
/// them bubble.
class _BubbleTile extends ConsumerWidget {
  const _BubbleTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(settingsProvider.select((s) => s.bubbles));
    final pref = ref.watch(bubblePreferenceProvider).value;
    final colors = AppColors.of(context);
    final (String hint, bool warn) = switch (pref) {
      _ when !on => ('', false),
      BubblePreference.all => ('', false),
      BubblePreference.selected => (
        'Chỉ bật cho một số cuộc trò chuyện',
        false,
      ),
      BubblePreference.none => ('Android đang tắt bong bóng', true),
      BubblePreference.unsupported => ('Cần Android 11 trở lên', true),
      BubblePreference.overlay => ('', false),
      BubblePreference.needsOverlay => (
        'Cần quyền hiển thị trên ứng dụng khác',
        true,
      ),
      null => ('', false),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.chat_bubble_outline),
          title: const Text('Bong bóng chat'),
          value: on,
          onChanged: (v) => ref
              .read(settingsProvider.notifier)
              .update((s) => s.copyWith(bubbles: v)),
        ),
        if (hint.isNotEmpty)
          ListTile(
            dense: true,
            leading: Icon(
              warn ? Icons.info_outline : Icons.check_circle_outline,
              size: context.sizes.iconSm,
              color: warn ? colors.overdue : colors.inkMuted,
            ),
            title: Text(
              hint,
              style: TextStyle(color: warn ? colors.overdue : colors.inkMuted),
            ),
            trailing:
                on &&
                    pref != BubblePreference.all &&
                    pref != BubblePreference.unsupported
                ? TextButton(
                    onPressed: () async {
                      await TickBubble.openSettings();
                      ref.invalidate(bubblePreferenceProvider);
                    },
                    child: Text(
                      pref == BubblePreference.needsOverlay
                          ? 'Cấp quyền'
                          : 'Mở cài đặt',
                    ),
                  )
                : null,
          ),
      ],
    );
  }
}

/// Android: when the phone last synced on its own, plus configurable frequency.
class _BackgroundSyncTile extends ConsumerWidget {
  const _BackgroundSyncTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(_lastBackgroundSyncProvider).value;
    final now = ref.watch(nowProvider);
    final minutes = ref.watch(
      settingsProvider.select((s) => s.backgroundSyncMinutes),
    );
    final selected = const {15, 30, 60}.contains(minutes) ? minutes : 15;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.sync),
          title: const Text('Đồng bộ nền'),
          subtitle: Text(
            last == null
                ? 'Tự chạy định kỳ & khi thao tác từ widget, thông báo, bong bóng'
                : 'Lần cuối ${formatSyncTime(DateTime.parse(last).toLocal(), now)} · Tự đồng bộ từ widget & bong bóng',
          ),
        ),
        _ChoiceRow(
          title: 'Chu kỳ đồng bộ ngầm',
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 15, label: Text('15 phút')),
              ButtonSegment(value: 30, label: Text('30 phút')),
              ButtonSegment(value: 60, label: Text('60 phút')),
            ],
            selected: {selected},
            onSelectionChanged: (v) => ref
                .read(settingsProvider.notifier)
                .update((s) => s.copyWith(backgroundSyncMinutes: v.first)),
          ),
        ),
      ],
    );
  }
}

final _syncLogProvider = StreamProvider<List<SyncLogEntry>>(
  (ref) =>
      ref.watch(databaseProvider).watchValue(SyncLog.key).map(SyncLog.decode),
);

/// The last sync runs, in the app and in the background, newest first.
class _SyncLogTile extends ConsumerWidget {
  const _SyncLogTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(_syncLogProvider).value ?? const [];
    final colors = AppColors.of(context);
    final last = log.isEmpty ? null : log.first;
    return ListTile(
      leading: const Icon(Icons.receipt_long_outlined),
      title: const Text('Nhật ký đồng bộ'),
      subtitle: Text(
        last == null
            ? 'Chưa có lần đồng bộ nào'
            : '${last.ok ? 'Lần cuối' : 'Lỗi'} '
                  '${formatSyncTime(last.at, ref.watch(nowProvider))}'
                  ' (${last.source}): ${last.text}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: last?.ok == false ? colors.overdue : null),
      ),
      trailing: Icon(Icons.chevron_right, size: context.sizes.iconSm),
      enabled: log.isNotEmpty,
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => _SyncLogDialog(log: log),
      ),
    );
  }
}

class _SyncLogDialog extends StatelessWidget {
  const _SyncLogDialog({required this.log});

  final List<SyncLogEntry> log;

  String get _text => [
    for (final e in log)
      '${e.at.toIso8601String()} [${e.source}] '
          '${e.ok ? 'OK' : 'LỖI'} ${e.text}',
  ].join('\n');

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AlertDialog(
      title: const Text('Nhật ký đồng bộ'),
      content: SizedBox(
        width: context.sizes.dialogWidth,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in log)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  e.ok ? Icons.check_circle_outline : Icons.error_outline,
                  size: context.sizes.iconSm,
                  color: e.ok ? colors.inkMuted : colors.overdue,
                ),
                title: Text(e.text),
                subtitle: Text(
                  '${formatDayMonth(e.at)} ${formatTime(e.at)} · '
                  '${switch (e.source) {
                    'nền' => 'đồng bộ nền',
                    'app' => 'trong app',
                    _ => 'từ ${e.source}',
                  }}',
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _text));
            if (context.mounted) showMessage(context, 'Đã copy nhật ký');
          },
          child: const Text('Copy'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
      ],
    );
  }
}

final _lastBackgroundSyncProvider = StreamProvider<String?>(
  (ref) => ref.watch(databaseProvider).watchValue('lastBackgroundSyncAt'),
);

/// Desktop: export and import a JSON backup, outside the Sheet.
class _BackupCard extends ConsumerWidget {
  const _BackupCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Card(
      children: [
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('Xuất bản sao lưu (JSON)'),
          onTap: () async {
            final now = ref.read(clockProvider)();
            final name = 'tick_and_task_${dateKey(now)}.json';
            final where = await getSaveLocation(suggestedName: name);
            if (where == null) return;
            final json = await Backup.export(ref.read(databaseProvider), now);
            await File(where.path).writeAsString(json);
            if (context.mounted) showMessage(context, 'Đã lưu ${where.path}');
          },
        ),
        ListTile(
          leading: const Icon(Icons.upload_outlined),
          title: const Text('Nhập bản sao lưu'),
          onTap: () async {
            final file = await openFile(
              acceptedTypeGroups: const [
                XTypeGroup(label: 'JSON', extensions: ['json']),
              ],
            );
            if (file == null) return;
            try {
              final n = await Backup.import(
                ref.read(databaseProvider),
                await file.readAsString(),
              );
              if (context.mounted) showMessage(context, 'Đã nhập $n mục');
            } on FormatException catch (e) {
              if (context.mounted) showMessage(context, e.message);
            }
          },
        ),
      ],
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        z.space(4),
        z.space(3),
        z.space(4),
        z.space(2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: text.bodyLarge),
          SizedBox(height: z.space(2)),
          child,
        ],
      ),
    );
  }
}

/// A sample row in the current sizes, so size changes show right away.
class _SizePreview extends StatelessWidget {
  const _SizePreview();

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: EdgeInsets.fromLTRB(z.space(4), 0, z.space(4), z.space(3)),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: z.space(3),
          vertical: z.space(2.5),
        ),
        decoration: BoxDecoration(
          color: colors.surfaceMuted,
          borderRadius: BorderRadius.circular(z.radiusLg),
        ),
        child: Row(
          children: [
            Container(
              width: z.tickBox,
              height: z.tickBox,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(z.tickBox / 4),
                border: Border.all(color: colors.closed, width: z.tickBox / 12),
              ),
            ),
            SizedBox(width: z.space(3)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Xem trước: Nộp báo cáo tuần',
                    style: text.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    'Công ty · 17:00 · cỡ ×${z.scale.toStringAsFixed(2)}',
                    style: text.bodySmall?.copyWith(color: colors.inkMuted),
                  ),
                ],
              ),
            ),
            InfoChip(
              label: '12/11',
              foreground: accent,
              background: colors.primarySoft,
              dense: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
    margin: EdgeInsets.zero,
    child: Column(children: children),
  );
}
