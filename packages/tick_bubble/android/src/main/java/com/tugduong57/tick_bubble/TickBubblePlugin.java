package com.tugduong57.tick_bubble;

import android.app.Activity;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;

import androidx.annotation.NonNull;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;

import org.json.JSONArray;
import org.json.JSONObject;

/** Channel `tick_and_task/bubble`; see lib/tick_bubble.dart. */
public class TickBubblePlugin implements FlutterPlugin, MethodChannel.MethodCallHandler,
        ActivityAware, PluginRegistry.NewIntentListener {
    private MethodChannel channel;
    private Context context;
    private ActivityPluginBinding binding;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding b) {
        context = b.getApplicationContext();
        channel = new MethodChannel(b.getBinaryMessenger(), "tick_and_task/bubble");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding b) {
        channel.setMethodCallHandler(null);
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "schedule": {
                JSONArray messages = new JSONArray();
                List<?> list = call.arguments();
                if (list != null) {
                    for (Object o : list) messages.put(new JSONObject((Map<?, ?>) o));
                }
                BubbleScheduler.replace(context, messages);
                result.success(null);
                break;
            }
            case "preference":
                result.success(preference());
                break;
            case "openSettings": {
                if (BubbleOverlay.needed()) {
                    openOverlaySettings();
                    result.success(null);
                    break;
                }
                Intent intent = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
                        ? new Intent(Settings.ACTION_APP_NOTIFICATION_BUBBLE_SETTINGS)
                        : new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS);
                intent.putExtra(Settings.EXTRA_APP_PACKAGE, context.getPackageName())
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                context.startActivity(intent);
                result.success(null);
                break;
            }
            case "dismiss": {
                String taskId = call.argument("taskId");
                BubbleNotifier.dismiss(context, taskId);
                BubbleOverlayService.remove(context, taskId);
                finishPanel();
                result.success(null);
                break;
            }
            case "minimize": {
                minimizeBubble();
                BubbleOverlayService.show(context);
                result.success(null);
                break;
            }
            case "showBubble": {
                Map<?, ?> map = call.arguments();
                if (map != null) {
                    JSONObject m = new JSONObject(map);
                    BubbleNotifier.post(context, m);
                    if (BubbleOverlay.active(context)) {
                        BubbleOverlayService.add(
                                context,
                                m.optString("taskId"),
                                m.optString("taskTitle"),
                                m.optInt("height", 560),
                                m.optString("text"),
                                m.optInt("color", 0));
                    }
                }
                result.success(null);
                break;
            }
            case "openApp": {
                String taskId = call.argument("taskId");
                context.startActivity(BubbleNotifier.openAppIntent(context, taskId));
                finishPanel();
                result.success(null);
                break;
            }
            case "takeShared": {
                Activity activity = binding == null ? null : binding.getActivity();
                result.success(activity == null ? null : takeShared(activity.getIntent()));
                break;
            }
            case "takeLaunchTask": {
                Activity activity = binding == null ? null : binding.getActivity();
                String taskId = null;
                if (activity != null && activity.getIntent() != null) {
                    taskId = activity.getIntent().getStringExtra(BubbleNotifier.EXTRA_OPEN_TASK);
                    activity.getIntent().removeExtra(BubbleNotifier.EXTRA_OPEN_TASK);
                }
                result.success(taskId);
                break;
            }
            default:
                result.notImplemented();
        }
    }

    /** Closes the floating panel, when this engine runs in one. */
    private void finishPanel() {
        Activity activity = binding == null ? null : binding.getActivity();
        if (activity instanceof BubblePanelActivity) activity.finish();
    }

    /** Minimizes the open bubble window back to the floating bubble head. */
    private void minimizeBubble() {
        Activity activity = binding == null ? null : binding.getActivity();
        if (activity instanceof BubblePanelActivity) {
            activity.finish();
        } else if (activity instanceof BubbleActivity) {
            activity.moveTaskToBack(true);
        }
    }

    /**
     * Xiaomi: its own permission screen has both "display pop-up windows"
     * and "display pop-up windows while running in the background"; the
     * standard overlay screen elsewhere.
     */
    private void openOverlaySettings() {
        Intent miui = new Intent("miui.intent.action.APP_PERM_EDITOR")
                .setClassName("com.miui.securitycenter",
                        "com.miui.permcenter.permissions.PermissionsEditorActivity")
                .putExtra("extra_pkgname", context.getPackageName())
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            context.startActivity(miui);
            return;
        } catch (RuntimeException ignored) {
            // Not MIUI / HyperOS security center: standard screen below.
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Intent intent = new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:" + context.getPackageName()))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            try {
                context.startActivity(intent);
            } catch (RuntimeException ignored) {
            }
        }
    }

    private String preference() {
        // Xiaomi / HyperOS: our own floating bubble, if allowed to draw.
        if (BubbleOverlay.needed()) {
            return BubbleOverlay.allowed(context) ? "overlay" : "needsOverlay";
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return "unsupported";
        NotificationManager nm = context.getSystemService(NotificationManager.class);
        if (nm == null) return "unsupported";
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (!nm.areBubblesEnabled()) return "none";
            switch (nm.getBubblePreference()) {
                case NotificationManager.BUBBLE_PREFERENCE_ALL:
                    return "all";
                case NotificationManager.BUBBLE_PREFERENCE_SELECTED:
                    return "selected";
                default:
                    return "none";
            }
        }
        return nm.areBubblesAllowed() ? "all" : "selected";
    }

    /** Text shared from another app (ACTION_SEND), once. */
    private static Map<String, Object> takeShared(Intent intent) {
        if (intent == null || !Intent.ACTION_SEND.equals(intent.getAction())) return null;
        String text = intent.getStringExtra(Intent.EXTRA_TEXT);
        if (text == null) return null;
        Map<String, Object> shared = new HashMap<>();
        shared.put("text", text);
        String subject = intent.getStringExtra(Intent.EXTRA_SUBJECT);
        if (subject != null) shared.put("subject", subject);
        intent.setAction(Intent.ACTION_MAIN);
        intent.removeExtra(Intent.EXTRA_TEXT);
        return shared;
    }

    @Override
    public boolean onNewIntent(@NonNull Intent intent) {
        Map<String, Object> shared = takeShared(intent);
        if (shared != null) {
            channel.invokeMethod("shared", shared);
            return true;
        }
        String taskId = intent.getStringExtra(BubbleNotifier.EXTRA_OPEN_TASK);
        if (taskId == null) return false;
        intent.removeExtra(BubbleNotifier.EXTRA_OPEN_TASK);
        Map<String, Object> args = new HashMap<>();
        args.put("taskId", taskId);
        channel.invokeMethod("openTask", args);
        return true;
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding b) {
        binding = b;
        b.addOnNewIntentListener(this);
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        onDetachedFromActivity();
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding b) {
        onAttachedToActivity(b);
    }

    @Override
    public void onDetachedFromActivity() {
        if (binding != null) binding.removeOnNewIntentListener(this);
        binding = null;
    }
}
