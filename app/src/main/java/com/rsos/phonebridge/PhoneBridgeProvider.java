package com.rsos.phonebridge;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.text.TextUtils;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

public class PhoneBridgeProvider extends ContentProvider {

    public static final String AUTHORITY = "com.rsos.phonebridge";
    public static final String KEY_RESULT = "result";

    @Override
    public boolean onCreate() {
        return true;
    }

    @Nullable
    @Override
    public Bundle call(@NonNull String method, @Nullable String arg, @Nullable Bundle extras) {
        Context context = getContext();
        if (context == null) {
            return createErrorBundle("Context unavailable");
        }

        String token = extractToken(arg, extras);

        String authError = SecurityManager.getAuthorizationError(context, token);
        if (authError != null) {
            return createErrorBundle(authError);
        }

        Bundle resultBundle = new Bundle();

        try {
            switch (method) {
                case "status":
                    resultBundle.putString(KEY_RESULT, handleStatus(context));
                    break;

                case "sms_list":
                    resultBundle.putString(KEY_RESULT, handleSmsList(context, arg, extras));
                    break;

                case "sms_send":
                    resultBundle.putString(KEY_RESULT, handleSmsSend(context, arg, extras));
                    break;

                case "sms_send_status":
                    resultBundle.putString(KEY_RESULT, handleSmsSendStatus(context, arg, extras));
                    break;

                case "calls_list":
                    resultBundle.putString(KEY_RESULT, handleCallsList(context, arg, extras));
                    break;

                case "permissions":
                    resultBundle.putString(KEY_RESULT, PermissionManager.getPermissionStatusJson(context).toString());
                    break;

                default:
                    resultBundle.putString(KEY_RESULT, createErrorJson("Unknown method: " + method));
                    break;
            }
        } catch (Exception e) {
            resultBundle.putString(KEY_RESULT, createErrorJson("Execution exception: " + e.getMessage()));
        }

        return resultBundle;
    }

    private String handleStatus(Context context) {
        JSONObject status = new JSONObject();
        try {
            BridgeConfig config = new BridgeConfig(context);
            int termuxUid = TermuxManager.getTermuxUidQuick(context);
            status.put("authority", AUTHORITY);
            status.put("bridge_enabled", config.isEnabled());
            status.put("environment_ready", config.isEnvironmentReady());
            status.put("boot_enabled", config.isBootEnabled());
            status.put("interactive_sending", config.isInteractiveSending());
            status.put("termux_installed", termuxUid > 0);
            status.put("termux_uid", termuxUid);
            status.put("package", context.getPackageName());
            status.put("device_model", Build.MODEL);
            status.put("android_release", Build.VERSION.RELEASE);
            status.put("permissions", PermissionManager.getPermissionStatusJson(context));
            status.put("timestamp", System.currentTimeMillis());
        } catch (Exception ignored) {}
        return status.toString();
    }

    private String handleSmsList(Context context, String arg, Bundle extras) {
        int parsedLimit = 20;
        int parsedOffset = 0;
        String parsedType = "all";
        String parsedSearch = null;

        if (!TextUtils.isEmpty(arg)) {
            try {
                if (arg.trim().startsWith("{")) {
                    JSONObject json = new JSONObject(arg);
                    parsedLimit = json.optInt("limit", 20);
                    parsedOffset = json.optInt("offset", 0);
                    parsedType = json.optString("type", "all");
                    if (json.has("search")) {
                        parsedSearch = json.optString("search");
                    }
                } else {
                    parsedLimit = Integer.parseInt(arg.trim());
                }
            } catch (Exception ignored) {}
        }

        if (extras != null) {
            parsedLimit = extras.getInt("limit", parsedLimit);
            parsedOffset = extras.getInt("offset", parsedOffset);
            parsedType = extras.getString("type", parsedType);
            parsedSearch = extras.getString("search", parsedSearch);
        }

        return SmsReader.getSmsListJson(context, parsedLimit, parsedOffset, parsedType, parsedSearch);
    }

    private String handleSmsSend(Context context, String arg, Bundle extras) {
        String number = null;
        String message = null;
        int subId = -1;

        if (!TextUtils.isEmpty(arg)) {
            try {
                if (arg.trim().startsWith("{")) {
                    JSONObject json = new JSONObject(arg);
                    number = json.optString("number", null);
                    message = json.optString("message", null);
                    subId = json.optInt("sub_id", -1);
                }
            } catch (Exception ignored) {}
        }

        if (extras != null) {
            if (TextUtils.isEmpty(number)) number = extras.getString("number");
            if (TextUtils.isEmpty(message)) message = extras.getString("message");
            if (subId < 0) subId = extras.getInt("sub_id", -1);
        }

        if (TextUtils.isEmpty(number) || TextUtils.isEmpty(message)) {
            return createErrorJson("Invalid SMS request: 'number' and 'message' parameters are required");
        }

        BridgeConfig config = new BridgeConfig(context);
        if (config.isInteractiveSending()) {
            return createErrorJson("Interactive sending is enabled in PhoneBridge settings. Remote sending disallowed without user prompt.");
        }

        return SmsSender.sendSms(context, number, message, subId);
    }

    private String handleSmsSendStatus(Context context, String arg, Bundle extras) {
        String requestId = !TextUtils.isEmpty(arg) ? arg.trim() : null;
        if (TextUtils.isEmpty(requestId) && extras != null) {
            requestId = extras.getString("request_id");
        }
        if (TextUtils.isEmpty(requestId)) {
            return createErrorJson("Request ID required for sms_send_status");
        }
        BridgeConfig config = new BridgeConfig(context);
        String statusJson = config.getSmsSendStatus(requestId.trim());
        if (TextUtils.isEmpty(statusJson)) {
            return createErrorJson("No status record found for request_id: " + requestId);
        }
        return statusJson;
    }

    private String handleCallsList(Context context, String arg, Bundle extras) {
        int parsedLimit = 20;
        int parsedOffset = 0;
        String parsedType = "all";

        if (!TextUtils.isEmpty(arg)) {
            try {
                if (arg.trim().startsWith("{")) {
                    JSONObject json = new JSONObject(arg);
                    parsedLimit = json.optInt("limit", 20);
                    parsedOffset = json.optInt("offset", 0);
                    parsedType = json.optString("type", "all");
                } else {
                    parsedLimit = Integer.parseInt(arg.trim());
                }
            } catch (Exception ignored) {}
        }

        if (extras != null) {
            parsedLimit = extras.getInt("limit", parsedLimit);
            parsedOffset = extras.getInt("offset", parsedOffset);
            parsedType = extras.getString("type", parsedType);
        }

        return CallLogReader.getCallLogsJson(context, parsedLimit, parsedOffset, parsedType);
    }

    private String extractToken(String arg, Bundle extras) {
        if (extras != null && extras.containsKey("token")) {
            return extras.getString("token");
        }
        if (!TextUtils.isEmpty(arg) && arg.trim().startsWith("{")) {
            try {
                JSONObject json = new JSONObject(arg);
                if (json.has("token")) {
                    return json.optString("token");
                }
            } catch (Exception ignored) {}
        }
        return null;
    }

    private Bundle createErrorBundle(String errorMessage) {
        Bundle b = new Bundle();
        b.putString(KEY_RESULT, createErrorJson(errorMessage));
        return b;
    }

    private String createErrorJson(String message) {
        JSONObject obj = new JSONObject();
        try {
            obj.put("success", false);
            obj.put("error", message);
        } catch (Exception ignored) {}
        return obj.toString();
    }

    @Nullable
    @Override
    public Cursor query(@NonNull Uri uri, @Nullable String[] projection, @Nullable String selection, @Nullable String[] selectionArgs, @Nullable String sortOrder) {
        return null;
    }

    @Nullable
    @Override
    public String getType(@NonNull Uri uri) {
        return "vnd.android.cursor.dir/vnd.com.rsos.phonebridge";
    }

    @Nullable
    @Override
    public Uri insert(@NonNull Uri uri, @Nullable ContentValues values) {
        return null;
    }

    @Override
    public int delete(@NonNull Uri uri, @Nullable String selection, @Nullable String[] selectionArgs) {
        return 0;
    }

    @Override
    public int update(@NonNull Uri uri, @Nullable ContentValues values, @Nullable String selection, @Nullable String[] selectionArgs) {
        return 0;
    }
}