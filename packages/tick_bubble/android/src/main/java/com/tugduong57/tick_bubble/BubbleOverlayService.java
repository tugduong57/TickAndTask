package com.tugduong57.tick_bubble;

import android.animation.ValueAnimator;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ServiceInfo;
import android.graphics.Color;
import android.graphics.Outline;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.IBinder;
import android.util.DisplayMetrics;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewOutlineProvider;
import android.view.WindowManager;
import android.view.animation.OvershootInterpolator;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.TextView;

import androidx.annotation.Nullable;
import androidx.core.app.NotificationCompat;
import androidx.core.app.ServiceCompat;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;

/**
 * Draws one round bubble per Task with a due message, over every app.
 * - Head uses the Task's Project/Group color and title initial (falling back
 *   to the app icon when title is empty), with a crisp white border ring.
 * - Drag to move with smooth spring-snapping to the nearest side edge.
 * - Drag near the ✕ target for magnetic scale-up, red tint, and haptic buzz;
 *   drop on ✕ to remove.
 * - Remembers the last dropped side and vertical ratio in SharedPreferences.
 */
public class BubbleOverlayService extends Service {
    private static final String ACTION_ADD = "tick_bubble.add";
    private static final String ACTION_REMOVE = "tick_bubble.remove";
    private static final String ACTION_SHOW = "tick_bubble.show";
    private static final String EXTRA_TASK = "taskId";
    private static final String EXTRA_TITLE = "taskTitle";
    private static final String EXTRA_HEIGHT = "height";
    private static final String EXTRA_TEXT = "text";
    private static final String EXTRA_COLOR = "color";
    private static final String CHANNEL = "bubble_overlay";
    private static final String PREFS = "tick_bubble_prefs";
    private static final String PREF_LEFT = "last_left";
    private static final String PREF_Y_RATIO = "last_y_ratio";
    private static final int NOTIFICATION_ID = 0x7B0B;
    private static final int DEFAULT_COLOR = 0xFF1565C0;

    /** True while the service runs: removing a bubble needs no start then. */
    static volatile boolean running = false;

    private WindowManager wm;
    private final Map<String, Head> heads = new LinkedHashMap<>();
    private FrameLayout target;
    private TextView targetText;
    private GradientDrawable targetBg;
    private boolean targetHot = false;

    /** A message is due: show (or keep) the bubble of its Task. */
    static void add(
            Context context,
            String taskId,
            String taskTitle,
            int heightDp,
            String text,
            int color) {
        Intent i = new Intent(context, BubbleOverlayService.class)
                .setAction(ACTION_ADD)
                .putExtra(EXTRA_TASK, taskId)
                .putExtra(EXTRA_TITLE, taskTitle)
                .putExtra(EXTRA_HEIGHT, heightDp)
                .putExtra(EXTRA_TEXT, text)
                .putExtra(EXTRA_COLOR, color);
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(i);
            } else {
                context.startService(i);
            }
        } catch (RuntimeException e) {
            // Not allowed to start now; the notification is still there.
        }
    }

    /** The Task was closed, or its bubble dismissed from the panel. */
    static void remove(Context context, String taskId) {
        send(context, new Intent(context, BubbleOverlayService.class)
                .setAction(ACTION_REMOVE)
                .putExtra(EXTRA_TASK, taskId));
    }

    /** The panel closed: bring the bubbles back. */
    static void show(Context context) {
        send(context, new Intent(context, BubbleOverlayService.class).setAction(ACTION_SHOW));
    }

    private static void send(Context context, Intent i) {
        if (!running) return;
        try {
            context.startService(i);
        } catch (RuntimeException e) {
            // App in the background and service gone: nothing to update.
        }
    }

    @Nullable
    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public void onCreate() {
        super.onCreate();
        running = true;
        wm = (WindowManager) getSystemService(WINDOW_SERVICE);
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        goForeground();
        String action = intent == null ? null : intent.getAction();
        String taskId = intent == null ? null : intent.getStringExtra(EXTRA_TASK);
        if (ACTION_ADD.equals(action) && taskId != null && BubbleOverlay.allowed(this)) {
            Head h = heads.get(taskId);
            if (h == null) {
                h = new Head(taskId);
                heads.put(taskId, h);
                h.attach(heads.size() - 1);
            }
            String title = intent.getStringExtra(EXTRA_TITLE);
            int color = intent.getIntExtra(EXTRA_COLOR, 0);
            h.updateIdentity(title, color);
            h.heightDp = intent.getIntExtra(EXTRA_HEIGHT, 560);
            String text = intent.getStringExtra(EXTRA_TEXT);
            if (text != null && !text.isEmpty()) {
                h.setUnread(h.unread + 1);
            }
            setAllVisible(true);
        } else if (ACTION_REMOVE.equals(action) && taskId != null) {
            Head h = heads.remove(taskId);
            if (h != null) h.detach();
        } else if (ACTION_SHOW.equals(action)) {
            setAllVisible(true);
        }
        if (heads.isEmpty()) stopAll();
        return START_NOT_STICKY;
    }

    @Override
    public void onDestroy() {
        for (Head h : new ArrayList<>(heads.values())) h.detach();
        heads.clear();
        hideTarget();
        running = false;
        super.onDestroy();
    }

    private void stopAll() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    private SharedPreferences prefs() {
        return getSharedPreferences(PREFS, MODE_PRIVATE);
    }

    private void saveLastPosition(boolean left, int y, int screenHeight) {
        if (screenHeight <= 0) return;
        float ratio = Math.max(0.05f, Math.min(0.85f, (float) y / screenHeight));
        prefs().edit()
                .putBoolean(PREF_LEFT, left)
                .putFloat(PREF_Y_RATIO, ratio)
                .apply();
    }

    private void goForeground() {
        NotificationManager nm = getSystemService(NotificationManager.class);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null
                && nm.getNotificationChannel(CHANNEL) == null) {
            NotificationChannel c = new NotificationChannel(
                    CHANNEL, "Bong bóng đang hiện", NotificationManager.IMPORTANCE_MIN);
            c.setShowBadge(false);
            nm.createNotificationChannel(c);
        }
        Notification n = new NotificationCompat.Builder(this, CHANNEL)
                .setSmallIcon(getApplicationInfo().icon)
                .setContentTitle("Bong bóng tin nhắn đang hiện")
                .setPriority(NotificationCompat.PRIORITY_MIN)
                .setOngoing(true)
                .setSilent(true)
                .build();
        int type = Build.VERSION.SDK_INT >= 34
                ? ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE : 0;
        try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, n, type);
        } catch (RuntimeException e) {
            stopSelf();
        }
    }

    private void setAllVisible(boolean visible) {
        for (Head h : heads.values()) h.view.setVisibility(visible ? View.VISIBLE : View.GONE);
    }

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private static int overlayType() {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                : WindowManager.LayoutParams.TYPE_PHONE;
    }

    // ------------------------------------------------------------ ✕ target

    private void showTarget() {
        if (target != null) return;
        targetHot = false;
        FrameLayout box = new FrameLayout(this);
        targetBg = new GradientDrawable();
        targetBg.setShape(GradientDrawable.OVAL);
        targetBg.setColor(Color.WHITE);
        targetBg.setStroke(dp(1.5f), 0x33000000);
        box.setBackground(targetBg);
        box.setElevation(dp(8));
        targetText = new TextView(this);
        targetText.setText("✕");
        targetText.setTextSize(22);
        targetText.setTextColor(0xFF171E26);
        targetText.setGravity(Gravity.CENTER);
        box.addView(targetText, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        box.setScaleX(0.7f);
        box.setScaleY(0.7f);
        box.setAlpha(0f);
        WindowManager.LayoutParams p = new WindowManager.LayoutParams(
                dp(64), dp(64), overlayType(),
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                        | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
                PixelFormat.TRANSLUCENT);
        p.gravity = Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL;
        p.y = dp(72);
        try {
            wm.addView(box, p);
            target = box;
            box.animate().alpha(1f).scaleX(1f).scaleY(1f).setDuration(180).start();
        } catch (RuntimeException e) {
            target = null;
        }
    }

    private void setTargetHot(boolean hot, View hapticSource) {
        if (target == null || targetHot == hot) return;
        targetHot = hot;
        if (hot) {
            targetBg.setColor(0xFFFBE4E2);
            targetBg.setStroke(dp(2f), 0xFFC62828);
            targetText.setTextColor(0xFFC62828);
            target.animate().scaleX(1.18f).scaleY(1.18f).setDuration(140).start();
            hapticSource.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
        } else {
            targetBg.setColor(Color.WHITE);
            targetBg.setStroke(dp(1.5f), 0x33000000);
            targetText.setTextColor(0xFF171E26);
            target.animate().scaleX(1f).scaleY(1f).setDuration(140).start();
        }
    }

    private void hideTarget() {
        if (target == null) return;
        try {
            wm.removeView(target);
        } catch (RuntimeException ignored) {
        }
        target = null;
        targetBg = null;
        targetText = null;
        targetHot = false;
    }

    /** Centre of the ✕ on screen, in pixels. */
    private float[] targetCenter() {
        DisplayMetrics d = getResources().getDisplayMetrics();
        return new float[] {d.widthPixels / 2f, d.heightPixels - dp(72) - dp(32)};
    }

    // ------------------------------------------------------------ bubble

    private final class Head {
        final String taskId;
        String title = "";
        int color = DEFAULT_COLOR;
        int heightDp = 560;
        int unread = 0;
        final FrameLayout view;
        final FrameLayout circle;
        final GradientDrawable circleBg;
        final TextView initialView;
        final ImageView iconView;
        final TextView badge;
        final WindowManager.LayoutParams params;
        final int size = dp(56);
        ValueAnimator snapAnim;

        Head(String taskId) {
            this.taskId = taskId;
            view = new FrameLayout(BubbleOverlayService.this);
            circle = new FrameLayout(BubbleOverlayService.this);
            circleBg = new GradientDrawable();
            circleBg.setShape(GradientDrawable.OVAL);
            circleBg.setColor(DEFAULT_COLOR);
            circleBg.setStroke(dp(2), Color.WHITE);
            circle.setBackground(circleBg);
            circle.setElevation(dp(6));
            circle.setOutlineProvider(new ViewOutlineProvider() {
                @Override
                public void getOutline(View v, Outline o) {
                    o.setOval(0, 0, v.getWidth(), v.getHeight());
                }
            });
            circle.setClipToOutline(true);

            iconView = new ImageView(BubbleOverlayService.this);
            iconView.setImageResource(getApplicationInfo().icon);
            iconView.setScaleType(ImageView.ScaleType.CENTER_CROP);
            circle.addView(iconView, new FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT));

            initialView = new TextView(BubbleOverlayService.this);
            initialView.setTextColor(Color.WHITE);
            initialView.setTextSize(22);
            initialView.setTypeface(Typeface.DEFAULT_BOLD);
            initialView.setGravity(Gravity.CENTER);
            initialView.setVisibility(View.GONE);
            circle.addView(initialView, new FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT));

            view.addView(circle, new FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT));

            badge = new TextView(BubbleOverlayService.this);
            GradientDrawable badgeBg = new GradientDrawable();
            badgeBg.setShape(GradientDrawable.OVAL);
            badgeBg.setColor(0xFFC62828);
            badgeBg.setStroke(dp(1.5f), Color.WHITE);
            badge.setBackground(badgeBg);
            badge.setTextColor(Color.WHITE);
            badge.setTextSize(11);
            badge.setTypeface(Typeface.DEFAULT_BOLD);
            badge.setGravity(Gravity.CENTER);
            badge.setElevation(dp(8));
            badge.setVisibility(View.GONE);
            FrameLayout.LayoutParams bp = new FrameLayout.LayoutParams(dp(20), dp(20));
            bp.gravity = Gravity.TOP | Gravity.END;
            view.addView(badge, bp);

            view.setContentDescription("Bong bóng chat Task");
            params = new WindowManager.LayoutParams(
                    size, size, overlayType(),
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                            | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                    PixelFormat.TRANSLUCENT);
            params.gravity = Gravity.TOP | Gravity.START;
            view.setOnTouchListener(new Drag());
        }

        void updateIdentity(@Nullable String newTitle, int newColor) {
            if (newTitle != null) title = newTitle.trim();
            color = newColor != 0 ? newColor : DEFAULT_COLOR;
            circleBg.setColor(color);
            if (!title.isEmpty()) {
                int firstCp = title.codePointAt(0);
                String letter = new String(Character.toChars(firstCp)).toUpperCase(Locale.ROOT);
                initialView.setText(letter);
                initialView.setVisibility(View.VISIBLE);
                iconView.setVisibility(View.GONE);
                view.setContentDescription("Bong bóng chat: " + title);
            } else {
                initialView.setVisibility(View.GONE);
                iconView.setVisibility(View.VISIBLE);
                view.setContentDescription("Bong bóng chat Task");
            }
        }

        void setUnread(int count) {
            unread = count;
            if (unread > 0) {
                badge.setText(unread > 9 ? "9+" : String.valueOf(unread));
                badge.setVisibility(View.VISIBLE);
            } else {
                badge.setVisibility(View.GONE);
            }
        }

        void attach(int index) {
            DisplayMetrics d = getResources().getDisplayMetrics();
            boolean left = prefs().getBoolean(PREF_LEFT, false);
            float yRatio = prefs().getFloat(PREF_Y_RATIO, -1f);
            params.x = left ? dp(8) : d.widthPixels - size - dp(8);
            int baseY = yRatio >= 0f
                    ? Math.round(yRatio * d.heightPixels)
                    : dp(160);
            params.y = Math.max(
                    dp(24),
                    Math.min(baseY + index * dp(64), d.heightPixels - size - dp(96)));
            try {
                wm.addView(view, params);
            } catch (RuntimeException e) {
                heads.remove(taskId);
            }
        }

        void detach() {
            if (snapAnim != null) {
                snapAnim.cancel();
                snapAnim = null;
            }
            try {
                wm.removeView(view);
            } catch (RuntimeException ignored) {
            }
        }

        void open() {
            setUnread(0);
            // Out of the way while the panel is up; back when it closes.
            setAllVisible(false);
            Intent i = BubblePanelActivity.intent(BubbleOverlayService.this, taskId, heightDp);
            try {
                startActivity(i);
            } catch (RuntimeException e) {
                setAllVisible(true);
            }
        }

        /** Tap opens; drag moves; drop on ✕ removes; release springs to edge. */
        private final class Drag implements View.OnTouchListener {
            private final int slop =
                    ViewConfiguration.get(BubbleOverlayService.this).getScaledTouchSlop();
            private float downX, downY;
            private int startX, startY;
            private boolean dragging;

            @Override
            public boolean onTouch(View v, MotionEvent e) {
                switch (e.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        if (snapAnim != null) {
                            snapAnim.cancel();
                            snapAnim = null;
                        }
                        downX = e.getRawX();
                        downY = e.getRawY();
                        startX = params.x;
                        startY = params.y;
                        dragging = false;
                        return true;
                    case MotionEvent.ACTION_MOVE: {
                        float dx = e.getRawX() - downX, dy = e.getRawY() - downY;
                        if (!dragging && Math.hypot(dx, dy) > slop) {
                            dragging = true;
                            showTarget();
                        }
                        if (dragging) {
                            params.x = startX + Math.round(dx);
                            params.y = startY + Math.round(dy);
                            update();
                            float[] c = targetCenter();
                            boolean hot = Math.hypot(e.getRawX() - c[0], e.getRawY() - c[1]) < dp(76);
                            setTargetHot(hot, v);
                        }
                        return true;
                    }
                    case MotionEvent.ACTION_UP:
                        if (!dragging) {
                            open();
                            return true;
                        }
                        float[] c = targetCenter();
                        boolean dropClose = Math.hypot(e.getRawX() - c[0], e.getRawY() - c[1]) < dp(76);
                        hideTarget();
                        if (dropClose) {
                            v.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
                            heads.remove(taskId);
                            detach();
                            if (heads.isEmpty()) stopAll();
                        } else {
                            snap();
                        }
                        return true;
                    case MotionEvent.ACTION_CANCEL:
                        hideTarget();
                        if (dragging) snap();
                        return true;
                    default:
                        return false;
                }
            }

            private void snap() {
                DisplayMetrics d = getResources().getDisplayMetrics();
                boolean toLeft = params.x + size / 2 < d.widthPixels / 2;
                int targetX = toLeft ? dp(8) : d.widthPixels - size - dp(8);
                int targetY = Math.max(dp(24), Math.min(params.y, d.heightPixels - size - dp(96)));
                saveLastPosition(toLeft, targetY, d.heightPixels);
                final int fromX = params.x;
                final int fromY = params.y;
                snapAnim = ValueAnimator.ofFloat(0f, 1f);
                snapAnim.setDuration(220);
                snapAnim.setInterpolator(new OvershootInterpolator(0.9f));
                snapAnim.addUpdateListener(anim -> {
                    float t = (float) anim.getAnimatedValue();
                    params.x = Math.round(fromX + (targetX - fromX) * t);
                    params.y = Math.round(fromY + (targetY - fromY) * t);
                    update();
                });
                snapAnim.start();
            }

            private void update() {
                try {
                    wm.updateViewLayout(view, params);
                } catch (RuntimeException ignored) {
                }
            }
        }
    }
}
