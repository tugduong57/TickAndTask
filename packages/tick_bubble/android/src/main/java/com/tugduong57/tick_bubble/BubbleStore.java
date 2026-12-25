package com.tugduong57.tick_bubble;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** The scheduled messages, kept so alarms can be set again after a reboot. */
final class BubbleStore {
    private static final String PREFS = "tick_bubble";
    private static final String KEY = "messages";

    private BubbleStore() {}

    static JSONArray load(Context context) {
        String raw = prefs(context).getString(KEY, "[]");
        try {
            return new JSONArray(raw);
        } catch (JSONException e) {
            return new JSONArray();
        }
    }

    static void save(Context context, JSONArray messages) {
        prefs(context).edit().putString(KEY, messages.toString()).apply();
    }

    static JSONObject find(Context context, int id) {
        JSONArray all = load(context);
        for (int i = 0; i < all.length(); i++) {
            JSONObject m = all.optJSONObject(i);
            if (m != null && m.optInt("id") == id) return m;
        }
        return null;
    }

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }
}
