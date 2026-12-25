package com.tugduong57.tick_bubble;

import android.content.Context;
import android.os.Build;
import android.provider.Settings;

import java.util.Locale;

/**
 * Floating bubbles drawn by the app itself, for phones whose system does
 * not show Android's chat bubbles (Xiaomi, Redmi and POCO on MIUI and
 * HyperOS post the conversation notification but never draw the bubble).
 * They need the "display over other apps" permission.
 */
final class BubbleOverlay {
    private BubbleOverlay() {}

    /** Xiaomi, Redmi, POCO: no Android bubbles, so the app draws its own. */
    static boolean needed() {
        String m = (Build.MANUFACTURER + " " + Build.BRAND).toLowerCase(Locale.ROOT);
        return m.contains("xiaomi") || m.contains("redmi") || m.contains("poco");
    }

    static boolean allowed(Context context) {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M
                || Settings.canDrawOverlays(context);
    }

    /** Draw our own bubble for a message that is due now. */
    static boolean active(Context context) {
        return needed() && allowed(context);
    }
}
