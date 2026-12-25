package com.tugduong57.tick_bubble;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

import org.json.JSONObject;

/** A scheduled message is due: post it as a bubble (and our own on Xiaomi). */
public class BubbleAlarmReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        int id = intent.getIntExtra(BubbleScheduler.EXTRA_ID, 0);
        JSONObject message = BubbleStore.find(context, id);
        if (message == null) return;
        BubbleNotifier.post(context, message);
        // Xiaomi / HyperOS never draw Android's bubble: draw our own.
        if (BubbleOverlay.active(context)) {
            BubbleOverlayService.add(
                    context,
                    message.optString("taskId"),
                    message.optString("taskTitle"),
                    message.optInt("height", 560),
                    message.optString("text"),
                    message.optInt("color", 0));
        }
    }
}
