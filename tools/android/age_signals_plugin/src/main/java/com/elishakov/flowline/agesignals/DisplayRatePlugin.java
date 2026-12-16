package com.elishakov.flowline.agesignals;

import android.app.Activity;
import android.util.Log;
import android.view.Display;
import android.view.Window;
import android.view.WindowManager;

import androidx.annotation.NonNull;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

/**
 * Screen refresh rate while the game is open (phone heat / battery).
 *
 * On a 90/120 Hz phone V-Sync lets the game draw 90-120 frames a second,
 * nearly twice the GPU work of 60, which is what made phones hot. A software
 * frame cap on such a screen delivers frames unevenly (stutter), so instead
 * the game asks Android to run the panel itself at the chosen rate (60):
 * V-Sync then paces evenly, and the panel also draws less power. Android
 * only honours this while the game is on screen.
 */
public class DisplayRatePlugin extends GodotPlugin {
    private static final String TAG = "FlowlineDisplay";

    public DisplayRatePlugin(Godot godot) {
        super(godot);
    }

    @NonNull
    @Override
    public String getPluginName() {
        return "FlowlineDisplay";
    }

    /** Asks for the display mode at the current resolution whose refresh rate is closest to hz
     *  (preferring at least hz). hz <= 0 returns to the phone's default. Never throws. */
    @UsedByGodot
    public void setRefreshRate(final float hz) {
        final Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        runOnUiThread(() -> {
            try {
                Window window = activity.getWindow();
                WindowManager.LayoutParams lp = window.getAttributes();
                if (hz <= 0f) {
                    lp.preferredDisplayModeId = 0;
                    lp.preferredRefreshRate = 0f;
                    window.setAttributes(lp);
                    return;
                }
                Display display = activity.getWindowManager().getDefaultDisplay();
                Display.Mode current = display.getMode();
                Display.Mode best = null;
                for (Display.Mode m : display.getSupportedModes()) {
                    if (m.getPhysicalWidth() != current.getPhysicalWidth()
                            || m.getPhysicalHeight() != current.getPhysicalHeight()) {
                        continue;
                    }
                    if (best == null || score(m.getRefreshRate(), hz) < score(best.getRefreshRate(), hz)) {
                        best = m;
                    }
                }
                if (best != null) {
                    lp.preferredDisplayModeId = best.getModeId();
                }
                lp.preferredRefreshRate = hz;
                window.setAttributes(lp);
                Log.i(TAG, "refresh rate asked: " + hz + " Hz, mode " + (best == null ? "-" : best.getRefreshRate()));
            } catch (Throwable t) {
                Log.w(TAG, "refresh rate: " + t);
            }
        });
    }

    /** Lower is better: rates below the wish cost much more than rates above it. */
    private static float score(float rate, float hz) {
        return rate >= hz - 0.5f ? rate - hz : (hz - rate) * 10f;
    }
}
