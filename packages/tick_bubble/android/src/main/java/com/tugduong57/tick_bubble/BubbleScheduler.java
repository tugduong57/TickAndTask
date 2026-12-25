package com.tugduong57.tick_bubble;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

/** Sets one exact alarm per scheduled message. */
final class BubbleScheduler {
    static final String EXTRA_ID = "tick_bubble_id";

    private BubbleScheduler() {}

    /** Cancels the alarms of the previous list and sets [messages]. */
    static void replace(Context context, JSONArray messages) {
        JSONArray previous = BubbleStore.load(context);
        for (int i = 0; i < previous.length(); i++) {
            JSONObject m = previous.optJSONObject(i);
            if (m != null) cancel(context, m.optInt("id"));
        }
        BubbleStore.save(context, messages);
        setAll(context, messages);
    }

    /** After a reboot or an update: sets the alarms still in the future. */
    static void restore(Context context) {
        setAll(context, BubbleStore.load(context));
    }

    private static void setAll(Context context, JSONArray messages) {
        long now = System.currentTimeMillis();
        AlarmManager alarms = context.getSystemService(AlarmManager.class);
        if (alarms == null) return;
        boolean exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S
                || alarms.canScheduleExactAlarms();
        for (int i = 0; i < messages.length(); i++) {
            JSONObject m = messages.optJSONObject(i);
            if (m == null) continue;
            long at = m.optLong("at");
            if (at <= now) continue;
            PendingIntent pi = alarmIntent(context, m.optInt("id"), true);
            if (exact) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi);
            } else {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi);
            }
        }
    }

    private static void cancel(Context context, int id) {
        PendingIntent pi = alarmIntent(context, id, false);
        AlarmManager alarms = context.getSystemService(AlarmManager.class);
        if (pi != null && alarms != null) {
            alarms.cancel(pi);
            pi.cancel();
        }
    }

    private static PendingIntent alarmIntent(Context context, int id, boolean create) {
        Intent intent = new Intent(context, BubbleAlarmReceiver.class)
                .putExtra(EXTRA_ID, id);
        int flags = PendingIntent.FLAG_IMMUTABLE
                | (create ? PendingIntent.FLAG_UPDATE_CURRENT : PendingIntent.FLAG_NO_CREATE);
        return PendingIntent.getBroadcast(context, id, intent, flags);
    }
}
