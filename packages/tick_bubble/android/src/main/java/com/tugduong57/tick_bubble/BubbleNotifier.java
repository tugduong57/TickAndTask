package com.tugduong57.tick_bubble;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.service.notification.StatusBarNotification;

import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import androidx.core.app.Person;
import androidx.core.content.LocusIdCompat;
import androidx.core.content.pm.ShortcutInfoCompat;
import androidx.core.content.pm.ShortcutManagerCompat;
import androidx.core.graphics.drawable.IconCompat;

import org.json.JSONObject;

/**
 * Posts a scheduled message as a conversation notification with bubble
 * metadata: one conversation per Task, so several messages of the same
 * Task stack in one bubble.
 */
final class BubbleNotifier {
    static final String CHANNEL = "message_bubbles";
    static final String TAG = "bubble";
    static final String EXTRA_OPEN_TASK = "tick_open_task";

    private BubbleNotifier() {}

    /** Notification id of a Task's conversation. */
    static int notificationId(String taskId) {
        return taskId.hashCode() & 0x7fffffff;
    }

    static String shortcutId(String taskId) {
        return "task_" + taskId;
    }

    static void post(Context context, JSONObject m) {
        String taskId = m.optString("taskId");
        String text = m.optString("text");
        String taskTitle = m.optString("taskTitle");
        String detail = m.optString("detail");
        long at = m.optLong("at", System.currentTimeMillis());
        int iconRes = context.getApplicationInfo().icon;
        IconCompat icon = IconCompat.createWithResource(context, iconRes);

        ensureChannel(context);

        Person app = new Person.Builder()
                .setName("Tick and Task")
                .setKey("tick_and_task")
                .setBot(true)
                .setImportant(true)
                .setIcon(icon)
                .build();
        Person me = new Person.Builder().setName("Bạn").setKey("me").build();

        String shortcut = shortcutId(taskId);
        ShortcutManagerCompat.pushDynamicShortcut(
                context,
                new ShortcutInfoCompat.Builder(context, shortcut)
                        .setShortLabel(taskTitle.isEmpty() ? "Tick and Task" : taskTitle)
                        .setLongLived(true)
                        .setPerson(app)
                        .setIcon(icon)
                        .setIntent(openAppIntent(context, taskId).setAction(Intent.ACTION_VIEW))
                        .setLocusId(new LocusIdCompat(shortcut))
                        .build());

        int id = notificationId(taskId);
        NotificationCompat.MessagingStyle style = existingStyle(context, id);
        if (style == null) style = new NotificationCompat.MessagingStyle(me);
        style.setConversationTitle(taskTitle);
        style.setGroupConversation(false);
        style.addMessage(new NotificationCompat.MessagingStyle.Message(text, at, app));

        Intent bubbleIntent = new Intent(context, BubbleActivity.class)
                .setAction(Intent.ACTION_VIEW)
                .setData(Uri.parse("tickandtask://bubble/" + Uri.encode(taskId)));
        int mutable = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
                ? PendingIntent.FLAG_MUTABLE : 0;
        PendingIntent bubblePi = PendingIntent.getActivity(
                context, id, bubbleIntent, PendingIntent.FLAG_UPDATE_CURRENT | mutable);
        NotificationCompat.BubbleMetadata bubble =
                new NotificationCompat.BubbleMetadata.Builder(bubblePi, icon)
                        .setDesiredHeight(m.optInt("height", 560))
                        .setAutoExpandBubble(false)
                        .setSuppressNotification(false)
                        .build();

        PendingIntent openPi = PendingIntent.getActivity(
                context,
                id,
                openAppIntent(context, taskId),
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);

        Notification n = new NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(iconRes)
                .setContentTitle(taskTitle)
                .setContentText(text)
                .setSubText(detail.isEmpty() ? null : detail)
                .setStyle(style)
                .setShortcutId(shortcut)
                .setLocusId(new LocusIdCompat(shortcut))
                .addPerson(app)
                .setBubbleMetadata(bubble)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setContentIntent(openPi)
                .setAutoCancel(true)
                .setWhen(at)
                .setShowWhen(true)
                .build();
        try {
            NotificationManagerCompat.from(context).notify(TAG, id, n);
        } catch (SecurityException e) {
            // Notifications not allowed; nothing to show.
        }
    }

    static void dismiss(Context context, String taskId) {
        NotificationManagerCompat.from(context).cancel(TAG, notificationId(taskId));
    }

    /** Opens the app's main screen on [taskId]. */
    static Intent openAppIntent(Context context, String taskId) {
        Intent intent = context.getPackageManager()
                .getLaunchIntentForPackage(context.getPackageName());
        if (intent == null) intent = new Intent();
        return intent
                .putExtra(EXTRA_OPEN_TASK, taskId)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
    }

    private static NotificationCompat.MessagingStyle existingStyle(Context context, int id) {
        NotificationManager nm = context.getSystemService(NotificationManager.class);
        if (nm == null) return null;
        for (StatusBarNotification sbn : nm.getActiveNotifications()) {
            if (sbn.getId() == id && TAG.equals(sbn.getTag())) {
                return NotificationCompat.MessagingStyle
                        .extractMessagingStyleFromNotification(sbn.getNotification());
            }
        }
        return null;
    }

    private static void ensureChannel(Context context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationManager nm = context.getSystemService(NotificationManager.class);
        if (nm == null || nm.getNotificationChannel(CHANNEL) != null) return;
        NotificationChannel channel = new NotificationChannel(
                CHANNEL, "Tin nhắn hẹn giờ (bong bóng)", NotificationManager.IMPORTANCE_HIGH);
        channel.setDescription("Tin nhắn bạn tự hẹn trong từng Task, hiện thành bong bóng chat");
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) channel.setAllowBubbles(true);
        nm.createNotificationChannel(channel);
    }
}
