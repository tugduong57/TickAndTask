import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../sync/sync_controller.dart';
import 'undo.dart';

/// Pull to refresh: sync now, or say why nothing happens.
Future<void> pullToSync(BuildContext context, WidgetRef ref) async {
  final status = ref.read(syncProvider);
  if (!status.signedIn) {
    showMessage(context, 'Chưa đăng nhập Google: dữ liệu chỉ ở trên máy này');
    return;
  }
  final controller = ref.read(syncProvider.notifier);
  if (status.phase == SyncPhase.needsSignIn) {
    showMessage(context, 'Google cần bạn đăng nhập lại trong Cài đặt');
    return;
  }
  await controller.syncNow();
  if (!context.mounted) return;
  final after = ref.read(syncProvider);
  if (after.phase == SyncPhase.error || after.phase == SyncPhase.needsSignIn) {
    showMessage(context, after.message ?? 'Lỗi đồng bộ');
    return;
  }
  final pulled = controller.lastReport?.pulled ?? 0;
  showMessage(
    context,
    pulled == 0
        ? 'Đã cập nhật, không có gì mới'
        : 'Đã cập nhật · $pulled thay đổi mới',
  );
}

/// On phones, pulling a list down syncs; elsewhere the list is unchanged.
class PullToSync extends ConsumerWidget {
  const PullToSync({super.key, required this.child});

  /// A scrollable; give it AlwaysScrollableScrollPhysics so short lists
  /// can still be pulled.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => context.isCompact
      ? RefreshIndicator(
          onRefresh: () => pullToSync(context, ref),
          child: child,
        )
      : child;
}
