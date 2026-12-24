package com.rsos.phonebridge;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

public class BootReceiver extends BroadcastReceiver {

    private static final String TAG = "PhoneBridgeBootReceiver";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent != null && Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            BridgeConfig config = new BridgeConfig(context);
            if (config.isBootEnabled() && config.isEnabled()) {
                Log.i(TAG, "PhoneBridge initialized on boot. ContentProvider available for Termux IPC.");
            }
        }
    }
}