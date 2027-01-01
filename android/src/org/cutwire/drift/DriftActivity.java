package org.cutwire.drift;

import android.os.Build;
import android.os.Bundle;
import android.system.ErrnoException;
import android.system.Os;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;

import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;

import java.lang.ref.WeakReference;

import org.qtproject.qt.android.bindings.QtActivity;

// Qt's Android accessibility bridge turns on whenever any accessibility service is running, not
// just a screen reader. Each tree query blocks the UI thread on the Qt thread, and walking our
// QML tree is quadratic, so it ANRs; while it holds the global deadlock protector, a window
// creating its EGL surface qFatals. Qt reads the switch from Java during activity setup, so it
// must be set here, before super.onCreate(); qputenv in main() would be too late.
public class DriftActivity extends QtActivity
{
    private static WeakReference<DriftActivity> sInstance;
    private static volatile boolean sImmersiveEnabled = true;

    @Override
    public void onCreate(Bundle savedInstanceState)
    {
        try {
            Os.setenv("QT_ANDROID_DISABLE_ACCESSIBILITY", "1", true);
        } catch (ErrnoException e) {
        }
        sInstance = new WeakReference<>(this);
        super.onCreate(savedInstanceState);
        configureWindowCutout();
        applyImmersiveMode(sImmersiveEnabled);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus)
    {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus && sImmersiveEnabled)
            applyImmersiveMode(true);
    }

    @Override
    protected void onResume()
    {
        super.onResume();
        if (sImmersiveEnabled)
            applyImmersiveMode(true);
    }

    public static void setImmersiveMode(final boolean enabled)
    {
        sImmersiveEnabled = enabled;
        final DriftActivity activity = sInstance != null ? sInstance.get() : null;
        if (activity == null)
            return;
        activity.runOnUiThread(() -> activity.applyImmersiveMode(enabled));
    }

    private void configureWindowCutout()
    {
        final Window window = getWindow();
        if (window == null)
            return;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            WindowManager.LayoutParams lp = window.getAttributes();
            lp.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            window.setAttributes(lp);
        }
    }

    private void applyImmersiveMode(boolean enabled)
    {
        final Window window = getWindow();
        if (window == null)
            return;
        final View decorView = window.getDecorView();
        if (decorView == null)
            return;

        WindowCompat.setDecorFitsSystemWindows(window, !enabled);
        final WindowInsetsControllerCompat controller =
            WindowCompat.getInsetsController(window, decorView);
        if (controller != null) {
            if (enabled) {
                controller.setSystemBarsBehavior(
                    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                controller.hide(WindowInsetsCompat.Type.systemBars());
            } else {
                controller.show(WindowInsetsCompat.Type.systemBars());
            }
            return;
        }

        // Legacy fallback if WindowInsetsControllerCompat is unavailable.
        if (enabled) {
            decorView.setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                | View.SYSTEM_UI_FLAG_FULLSCREEN);
        } else {
            decorView.setSystemUiVisibility(View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
        }
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event)
    {
        return GamepadInput.handleKey(event) || super.dispatchKeyEvent(event);
    }

    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent event)
    {
        return GamepadInput.handleMotion(event) || super.dispatchGenericMotionEvent(event);
    }

    @Override
    public void onPointerCaptureChanged(boolean hasCapture)
    {
        super.onPointerCaptureChanged(hasCapture);
        PointerCapture.changed(hasCapture);
    }
}
