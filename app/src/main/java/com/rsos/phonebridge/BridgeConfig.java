package com.rsos.phonebridge;

import android.content.Context;
import android.content.SharedPreferences;

import java.util.UUID;

public class BridgeConfig {

    private static final String PREF_NAME = "phonebridge_settings";
    private static final String KEY_ENABLED = "key_enabled";
    private static final String KEY_ENV_READY = "key_environment_ready";
    private static final String KEY_BOOT_ENABLED = "key_boot_enabled";
    private static final String KEY_INTERACTIVE_SENDING = "key_interactive_sending";
    private static final String KEY_AUTH_TOKEN = "key_auth_token";
    private static final String KEY_STATUS_PREFIX = "sms_status_";

    private final SharedPreferences prefs;

    public BridgeConfig(Context context) {
        this.prefs = context.getApplicationContext().getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE);
        ensureAuthToken();
    }

    private void ensureAuthToken() {
        if (!prefs.contains(KEY_AUTH_TOKEN)) {
            String token = UUID.randomUUID().toString().replace("-", "").substring(0, 16);
            prefs.edit().putString(KEY_AUTH_TOKEN, token).apply();
        }
    }

    public boolean isEnabled() {
        return prefs.getBoolean(KEY_ENABLED, true);
    }

    public void setEnabled(boolean enabled) {
        prefs.edit().putBoolean(KEY_ENABLED, enabled).apply();
    }

    public boolean isEnvironmentReady() {
        return prefs.getBoolean(KEY_ENV_READY, false);
    }

    public void setEnvironmentReady(boolean ready) {
        prefs.edit().putBoolean(KEY_ENV_READY, ready).apply();
    }

    public boolean isBootEnabled() {
        return prefs.getBoolean(KEY_BOOT_ENABLED, true);
    }

    public void setBootEnabled(boolean bootEnabled) {
        prefs.edit().putBoolean(KEY_BOOT_ENABLED, bootEnabled).apply();
    }

    public boolean isInteractiveSending() {
        return prefs.getBoolean(KEY_INTERACTIVE_SENDING, false);
    }

    public void setInteractiveSending(boolean value) {
        prefs.edit().putBoolean(KEY_INTERACTIVE_SENDING, value).apply();
    }

    public String getAuthToken() {
        return prefs.getString(KEY_AUTH_TOKEN, "");
    }

    public void setAuthToken(String token) {
        prefs.edit().putString(KEY_AUTH_TOKEN, token).apply();
    }

    public String getSmsSendStatus(String requestId) {
        return prefs.getString(KEY_STATUS_PREFIX + requestId, null);
    }

    public void setSmsSendStatus(String requestId, String statusJson) {
        prefs.edit().putString(KEY_STATUS_PREFIX + requestId, statusJson).apply();
    }
}