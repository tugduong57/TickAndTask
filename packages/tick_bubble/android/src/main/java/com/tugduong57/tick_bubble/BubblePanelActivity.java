package com.tugduong57.tick_bubble;

import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.util.DisplayMetrics;
import android.view.Gravity;
import android.view.Window;
import android.view.WindowManager;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import io.flutter.embedding.android.RenderMode;

/**
 * The opened bubble on phones without Android bubbles: the same Flutter
 * screen as BubbleActivity, in a floating panel near the top of the
 * screen. Tapping outside closes it and brings the round bubble back.
 */
public class BubblePanelActivity extends BubbleActivity {
    private static final String EXTRA_HEIGHT = "heightDp";

    static Intent intent(Context context, String taskId, int heightDp) {
        return new Intent(context, BubblePanelActivity.class)
                .setAction(Intent.ACTION_VIEW)
                .setData(Uri.parse("tickandtask://bubble/" + Uri.encode(taskId)))
                .putExtra(EXTRA_HEIGHT, heightDp)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
    }

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setFinishOnTouchOutside(true);
        DisplayMetrics d = getResources().getDisplayMetrics();
        int margin = Math.round(12 * d.density);
        int wanted = Math.round(getIntent().getIntExtra(EXTRA_HEIGHT, 560) * d.density);
        Window w = getWindow();
        w.setLayout(
                d.widthPixels - 2 * margin,
                Math.min(wanted, d.heightPixels - 8 * margin));
        WindowManager.LayoutParams p = w.getAttributes();
        p.gravity = Gravity.TOP | Gravity.CENTER_HORIZONTAL;
        p.y = Math.round(48 * d.density);
        p.dimAmount = 0.35f;
        w.setAttributes(p);
        w.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
    }

    /** A floating window: a texture renders reliably where a surface may not. */
    @NonNull
    @Override
    public RenderMode getRenderMode() {
        return RenderMode.texture;
    }

    /** Home pressed: close, like a bubble collapses; the bubble comes back. */
    @Override
    public void onUserLeaveHint() {
        super.onUserLeaveHint();
        finish();
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        BubbleOverlayService.show(getApplicationContext());
    }
}
