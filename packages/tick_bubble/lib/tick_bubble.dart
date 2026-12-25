/// Android chat bubbles for scheduled messages, and text shared into the
/// app from other apps.
///
/// A message is posted at its time by an alarm in native code, as a
/// conversation notification with bubble metadata. Android shows it as a
/// floating chat bubble when bubbles are allowed for the app; otherwise as
/// a conversation notification. Opening the bubble runs the Dart entry
/// point `bubbleMain` in BubbleActivity.
///
/// Xiaomi / HyperOS show the notification but never the bubble, so there
/// the app also draws its own round bubble over other apps (permission
/// "display over other apps"); tapping it opens the same screen in a
/// floating panel (BubblePanelActivity).
library;

import 'package:flutter/services.dart';

/// One message to post at [at].
class BubbleMessage {
  const BubbleMessage({
    required this.id,
    required this.at,
    required this.taskId,
    required this.text,
    required this.taskTitle,
    required this.detail,
    this.height = 560,
    this.color,
  });

  /// Notification id; stable for the message.
  final int id;
  final DateTime at;
  final String taskId;

  /// The message body.
  final String text;
  final String taskTitle;

  /// Deadline and Project, one line.
  final String detail;

  /// Height of the opened bubble, in dp; from the app's size parameters.
  final int height;

  /// Optional ARGB color of the Task's Project/Group for the floating head.
  final int? color;

  Map<String, Object> toMap() => {
    'id': id,
    'at': at.millisecondsSinceEpoch,
    'taskId': taskId,
    'text': text,
    'taskTitle': taskTitle,
    'detail': detail,
    'height': height,
    'color': ?color,
  };
}

/// Whether Android lets the app bubble.
enum BubblePreference {
  /// Every conversation of the app bubbles.
  all,

  /// Only conversations the user picked (Android's default).
  selected,

  /// Bubbles off for the app, or turned off system-wide.
  none,

  /// Android before 11, or not Android.
  unsupported,

  /// Xiaomi / HyperOS, which never draw Android's bubbles: the app draws
  /// its own floating bubble over other apps.
  overlay,

  /// As [overlay], but "display over other apps" is not allowed yet.
  needsOverlay,
}

abstract final class TickBubble {
  static const _channel = MethodChannel('tick_and_task/bubble');

  static void Function(String taskId)? _onOpenTask;
  static void Function(String text, String? subject)? _onShared;

  /// Replaces every scheduled message with [messages].
  static Future<void> schedule(List<BubbleMessage> messages) =>
      _channel.invokeMethod('schedule', [for (final m in messages) m.toMap()]);

  static Future<BubblePreference> preference() async {
    final name = await _channel.invokeMethod<String>('preference');
    return BubblePreference.values.asNameMap()[name] ??
        BubblePreference.unsupported;
  }

  /// Android's bubble settings for the app; on Xiaomi, the app's
  /// permissions (display over other apps, pop-ups in the background).
  static Future<void> openSettings() => _channel.invokeMethod('openSettings');

  /// Removes the bubble and notification of [taskId].
  static Future<void> dismiss(String taskId) =>
      _channel.invokeMethod('dismiss', {'taskId': taskId});

  /// Collapses the open bubble panel back to the floating bubble head
  /// without removing the bubble.
  static Future<void> minimize(String taskId) =>
      _channel.invokeMethod('minimize', {'taskId': taskId});

  /// Immediately posts or pops out a chat bubble for [message].
  static Future<void> showBubble(BubbleMessage message) =>
      _channel.invokeMethod('showBubble', message.toMap());

  /// From a bubble: opens the app on [taskId].
  static Future<void> openApp(String taskId) =>
      _channel.invokeMethod('openApp', {'taskId': taskId});

  /// In the app: [onOpen] runs when a bubble asks to open a Task. Returns
  /// the Task the app was launched for, if any.
  static Future<String?> listen(void Function(String taskId) onOpen) async {
    _onOpenTask = onOpen;
    _channel.setMethodCallHandler((call) async {
      final args = call.arguments as Map;
      if (call.method == 'openTask') {
        _onOpenTask?.call(args['taskId'] as String);
      } else if (call.method == 'shared') {
        _onShared?.call(args['text'] as String, args['subject'] as String?);
      }
    });
    return _channel.invokeMethod<String>('takeLaunchTask');
  }

  /// Text shared into the app from another app ("Chia sẻ" → Tick and
  /// Task). [onShared] runs for shares while the app is open; the share
  /// that launched the app, if any, is returned.
  static Future<(String, String?)?> listenShares(
    void Function(String text, String? subject) onShared,
  ) async {
    _onShared = onShared;
    final m = await _channel.invokeMethod<Map<Object?, Object?>>('takeShared');
    if (m == null) return null;
    return (m['text']! as String, m['subject'] as String?);
  }
}
