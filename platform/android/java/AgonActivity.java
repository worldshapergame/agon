// platform/android/java/AgonActivity.java (WS1): what only Java can do, on top of SDL's own activity.
// The other side is native/platform/android.c. Rules: docs/ARCHITECTURE.md §8.1 "Life on Android".
package com.brainiac.agon;

import android.app.Activity;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.view.HapticFeedbackConstants;
import android.view.KeyEvent;
import android.view.View;
import android.window.OnBackInvokedDispatcher;

import org.libsdl.app.SDLActivity;

import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.file.Files;

public class AgonActivity extends SDLActivity {
    private static native void nativeNetwork(int kind);          // 0 none, 1 Wi-Fi, 2 mobile, 3 cable
    private static native void nativeBack();
    private static native void nativeOpened(String address);     // content://…, agon://…

    private ConnectivityManager.NetworkCallback watch;

    @Override
    protected String[] getLibraries() {
        return new String[] { "SDL3", "agon" };
    }

    @Override
    protected void onCreate(Bundle saved) {
        Intent intent = getIntent();
        setIntent(new Intent(Intent.ACTION_MAIN));               // SDL would pass on a link without its beginning
        super.onCreate(saved);
        if (mBrokenLibraries) return;                            // SDL says so in a dialog
        opened(intent);
        if (Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, AgonActivity::nativeBack);
        }
        watchNetwork();
    }

    @Override
    protected void onNewIntent(Intent intent) {                  // a file or link while the game runs
        super.onNewIntent(intent);
        if (!mBrokenLibraries) opened(intent);
    }

    private void opened(Intent intent) {
        if (intent == null) return;
        Uri address = intent.getData();
        if (Intent.ACTION_SEND.equals(intent.getAction())) address = intent.getParcelableExtra(Intent.EXTRA_STREAM);
        if (address != null) nativeOpened(address.toString());
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {            // the back button before Android 13; also from a real keyboard
        if (event.getKeyCode() != KeyEvent.KEYCODE_BACK || mBrokenLibraries) return super.dispatchKeyEvent(event);
        if (event.getAction() == KeyEvent.ACTION_UP && !event.isCanceled()) nativeBack();
        return true;
    }

    private void watchNetwork() {
        ConnectivityManager networks = (ConnectivityManager) getSystemService(Context.CONNECTIVITY_SERVICE);
        watch = new ConnectivityManager.NetworkCallback() {
            @Override
            public void onCapabilitiesChanged(Network network, NetworkCapabilities can) {
                nativeNetwork(can.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ? 3
                        : can.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ? 1
                        : can.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ? 2 : 1);
            }

            @Override
            public void onLost(Network network) {
                nativeNetwork(0);
            }
        };
        networks.registerDefaultNetworkCallback(watch);
    }

    @Override
    protected void onDestroy() {
        if (watch != null) ((ConnectivityManager) getSystemService(Context.CONNECTIVITY_SERVICE)).unregisterNetworkCallback(watch);
        // The system ends the game: give it time to save. SDL itself waits only one second.
        if (!mBrokenLibraries && mSDLThread != null) {
            nativeSendQuit();
            try {
                mSDLThread.join(4000);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        }
        super.onDestroy();
        System.exit(0);                                          // the next start begins with fresh memory
    }

    // ── Called from C, on the thread of the game ────────────────────────────────────────

    static void haptic(float strength) {                         // the phone's maker tuned these clicks; no permission needed
        View view = mSurface;
        if (view == null) return;
        int kind = strength < 0.25f ? HapticFeedbackConstants.CLOCK_TICK
                : strength < 0.5f ? HapticFeedbackConstants.KEYBOARD_TAP
                : strength < 0.8f ? HapticFeedbackConstants.CONTEXT_CLICK : HapticFeedbackConstants.LONG_PRESS;
        view.post(() -> view.performHapticFeedback(kind));
    }

    static void share(String name, String mime) {                // the share sheet of Android, for one file of Agon's folder
        Activity activity = mSingleton;
        Uri address = AgonFiles.address(name);
        Intent send = new Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, address);
        send.setClipData(ClipData.newRawUri(null, address));     // so that the right to read it goes along
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        activity.runOnUiThread(() -> activity.startActivity(Intent.createChooser(send, null)));
    }

    // A copy of the file into the phone's Downloads folder. No permission is needed for that, because the new file belongs to Agon.
    // `as`: its name there; if that is taken, Android puts a number behind it.
    static boolean download(String path, String as, String mime) {
        ContentResolver files = mSingleton.getContentResolver();
        ContentValues about = new ContentValues();
        about.put(MediaStore.MediaColumns.DISPLAY_NAME, as);
        about.put(MediaStore.MediaColumns.MIME_TYPE, mime);
        about.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
        about.put(MediaStore.MediaColumns.IS_PENDING, 1);        // nobody sees it before it is whole
        Uri to = files.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, about);
        if (to == null) return false;
        try (OutputStream out = files.openOutputStream(to)) {
            Files.copy(new File(path).toPath(), out);
        } catch (IOException | RuntimeException e) {
            files.delete(to, null, null);
            return false;
        }
        about.clear();
        about.put(MediaStore.MediaColumns.IS_PENDING, 0);
        return files.update(to, about, null, null) == 1;
    }

    static void leave() {                                        // Back in the menu: the home screen, and the game stays where it is
        Activity activity = mSingleton;
        activity.runOnUiThread(() -> activity.moveTaskToBack(true));
    }

    static void finishGame() {
        Activity activity = mSingleton;
        activity.runOnUiThread(activity::finishAndRemoveTask);
    }

    static String libraryFolder() {
        return mSingleton.getApplicationInfo().nativeLibraryDir;
    }
}
