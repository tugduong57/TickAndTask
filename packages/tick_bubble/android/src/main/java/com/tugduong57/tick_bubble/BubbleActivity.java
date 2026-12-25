package com.tugduong57.tick_bubble;

import android.net.Uri;

import androidx.annotation.NonNull;

import io.flutter.embedding.android.FlutterActivity;

/**
 * The expanded bubble: a small Flutter screen run from the Dart entry
 * point `bubbleMain`, told which Task through the initial route
 * `/bubble/<taskId>`.
 */
public class BubbleActivity extends FlutterActivity {
    @NonNull
    @Override
    public String getDartEntrypointFunctionName() {
        return "bubbleMain";
    }

    @Override
    public String getInitialRoute() {
        Uri data = getIntent() == null ? null : getIntent().getData();
        String taskId = data == null ? null : data.getLastPathSegment();
        return taskId == null ? "/bubble/" : "/bubble/" + taskId;
    }
}
