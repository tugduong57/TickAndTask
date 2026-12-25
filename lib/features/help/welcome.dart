import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../state/providers.dart';
import '../common/widgets.dart';
import 'shortcuts_help.dart';

/// First run: what the app is for on this device, then out of the way.
/// Shown once, and only when there is no data yet.
class WelcomeGate extends ConsumerStatefulWidget {
  const WelcomeGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<WelcomeGate> createState() => _WelcomeGateState();
}

class _WelcomeGateState extends ConsumerState<WelcomeGate> {
  bool _checked = false;

  void _check(List<Object?> tasks) {
    if (_checked) return;
    _checked = true;
    if (ref.read(settingsProvider).onboarded) return;
    final settings = ref.read(settingsProvider.notifier);
    if (tasks.isNotEmpty) {
      settings.update((s) => s.copyWith(onboarded: true));
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showAdaptiveSheet<void>(context, (_) => const _Welcome());
      settings.update((s) => s.copyWith(onboarded: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(tasksProvider);
    if (tasks.hasValue) _check(tasks.value!);
    return widget.child;
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final phone = context.isCompact;
    final steps = phone
        ? const [
            (
              Icons.today,
              'Hôm nay',
              'Mở app là thấy việc quá hạn, hôm nay và 7 ngày tới.',
            ),
            (
              Icons.swipe_right_alt,
              'Tick nhanh',
              'Bấm ô vuông hoặc vuốt phải để Success. Dời ngày trong menu của Task.',
            ),
            (
              Icons.widgets_outlined,
              'Widget & thông báo',
              'Thêm widget "Hôm nay" để tick ngay trên màn hình chính; mỗi sáng có bản tin.',
            ),
            (
              Icons.cloud_sync_outlined,
              'Nhập trên máy tính',
              'Đăng nhập Google ở Cài đặt; Task nhập trên Windows tự về điện thoại.',
            ),
          ]
        : const [
            (
              Icons.add_task,
              'Nhập nhanh',
              'Bấm N, gõ "Nộp báo cáo t6 17h #công ty": Deadline và Project tự điền.',
            ),
            (
              Icons.content_paste,
              'Dán cả danh sách',
              'Dán nhiều dòng vào Thêm Task để tạo nhiều Task một lần.',
            ),
            (
              Icons.search,
              'Ctrl+K',
              'Tìm Task (không cần dấu) hoặc chạy lệnh mà không cần chuột.',
            ),
            (
              Icons.cloud_sync_outlined,
              'Đồng bộ',
              'Đăng nhập Google ở Cài đặt để điện thoại nhận Task và nhắc bạn.',
            ),
          ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: sheetPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AppLogo(size: z.logo),
                SizedBox(width: z.space(3)),
                Expanded(
                  child: Text(
                    'Chào mừng đến Tick and Task',
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: z.space(2)),
            Text(
              phone
                  ? 'Trên điện thoại: xem và tick. Nhập liệu thoải mái hơn trên máy tính.'
                  : 'Trên máy tính: nhập và sắp xếp. Điện thoại để xem và tick.',
              style: text.bodyMedium?.copyWith(color: colors.inkMuted),
            ),
            SizedBox(height: z.space(4)),
            for (final (icon, title, body) in steps)
              Padding(
                padding: EdgeInsets.only(bottom: z.space(3)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: z.touch * 0.9,
                      height: z.touch * 0.9,
                      decoration: BoxDecoration(
                        color: colors.primarySoft,
                        borderRadius: BorderRadius.circular(z.radiusMd),
                      ),
                      child: Icon(
                        icon,
                        color: AppColors.of(context).primaryText,
                      ),
                    ),
                    SizedBox(width: z.space(3)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: text.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            body,
                            style: text.bodySmall?.copyWith(
                              color: colors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(height: z.space(2)),
            Row(
              children: [
                if (!phone)
                  TextButton(
                    onPressed: () => showShortcutsHelp(context),
                    child: const Text('Xem phím tắt'),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Bắt đầu'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
