import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../data/repository.dart';

/// Keeps the last [depth] actions, so Ctrl+Z steps back one at a time.
class UndoController {
  static const depth = 20;

  final _stack = <Undo>[];

  /// How many actions can be undone; drives the "Hoàn tác" menu item.
  final count = ValueNotifier<int>(0);

  bool get canUndo => _stack.isNotEmpty;

  void push(Undo u) {
    _stack.add(u);
    if (_stack.length > depth) _stack.removeAt(0);
    count.value = _stack.length;
  }

  /// Undoes the most recent action.
  Future<void> undo() async {
    if (_stack.isEmpty) return;
    final u = _stack.removeLast();
    count.value = _stack.length;
    await u();
  }

  /// Undoes [u] specifically (its Snackbar's button), wherever it is.
  Future<void> undoThis(Undo u) async {
    if (!_stack.remove(u)) return;
    count.value = _stack.length;
    await u();
  }
}

final undoProvider = Provider<UndoController>((ref) => UndoController());

/// How long the Hoàn tác bar stays: shorter on a phone, where the thumb is
/// already near it; longer with a screen reader, so it can be reached.
Duration undoBarDuration(BuildContext context) {
  final media = MediaQuery.maybeOf(context);
  if (media?.accessibleNavigation ?? false) return const Duration(seconds: 10);
  final compact = (media?.size.width ?? 0) < const LayoutSpec().mediumMinWidth;
  return compact ? const Duration(seconds: 4) : const Duration(seconds: 6);
}

/// The Hoàn tác bar on screen, so the same kind of action right after
/// joins it ("Đã xong 3 Task") instead of replacing it.
class _UndoBar {
  _UndoBar(this.group, this.controller);

  final String group;
  final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> controller;
  final undos = <Undo>[];
  int items = 0;
  bool closed = false;
}

_UndoBar? _bar;

/// Runs [action] and shows [message] with a Hoàn tác button.
///
/// The bar hides by itself after [undoBarDuration] (a SnackBar with a
/// button would otherwise stay until tapped) and can be swiped away. The
/// action stays undoable afterwards: Ctrl+Z, or Hoàn tác in the menu.
///
/// With a [group], the same kind of action while the bar is still up is
/// counted into it: [grouped] gives the message for the total [items]
/// (e.g. Tasks), and the button undoes all of them.
Future<void> withUndo(
  BuildContext context,
  WidgetRef ref,
  String message,
  Future<Undo> Function() action, {
  String? group,
  String Function(int items)? grouped,
  int items = 1,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final controller = ref.read(undoProvider);
  final duration = undoBarDuration(context);
  final undo = await action();
  controller.push(undo);
  if (messenger == null) return;

  final previous = _bar;
  final joins =
      group != null &&
      grouped != null &&
      previous != null &&
      !previous.closed &&
      previous.group == group;
  final undos = [if (joins) ...previous.undos, undo];
  final total = (joins ? previous.items : 0) + items;
  final text = joins ? grouped(total) : message;

  // Joining replaces the bar in place; a new kind of action slides in.
  if (joins) {
    messenger.removeCurrentSnackBar();
  } else {
    messenger.hideCurrentSnackBar();
  }
  final bar =
      _UndoBar(
          group ?? '',
          messenger.showSnackBar(
            SnackBar(
              content: Text(text),
              duration: duration,
              persist: false,
              dismissDirection: DismissDirection.horizontal,
              action: SnackBarAction(
                label: 'Hoàn tác',
                onPressed: () async {
                  for (final u in undos.reversed) {
                    await controller.undoThis(u);
                  }
                },
              ),
            ),
          ),
        )
        ..undos.addAll(undos)
        ..items = total;
  _bar = bar;
  unawaited(bar.controller.closed.then((_) => bar.closed = true));
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// An error in plain words, with the technical [detail] one tap away.
void showError(BuildContext context, String message, {String? detail}) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        persist: false,
        action: detail == null
            ? null
            : SnackBarAction(
                label: 'Chi tiết',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Chi tiết lỗi'),
                    content: SelectableText(detail),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Đóng'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
}
