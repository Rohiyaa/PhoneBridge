package com.rsos.phonebridge;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.provider.CallLog;
import android.text.TextUtils;

import androidx.core.content.ContextCompat;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

public class CallLogReader {

    private static final Uri CALL_LOG_URI = CallLog.Calls.CONTENT_URI;

    public static String getCallLogsJson(Context context, int limit, int offset, String filterType) {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALL_LOG)
                != PackageManager.PERMISSION_GRANTED) {
            return createErrorJson("Missing permission: " + Manifest.permission.READ_CALL_LOG);
        }

        JSONArray jsonArray = new JSONArray();

        int safeLimit = limit <= 0 ? 20 : Math.min(limit, 500);
        int safeOffset = Math.max(offset, 0);

        List<String> selectionParts = new ArrayList<>();
        List<String> selectionArgs = new ArrayList<>();

        if (!TextUtils.isEmpty(filterType) && !"all".equalsIgnoreCase(filterType)) {
            int numericType = getNumericType(filterType);
            if (numericType != -1) {
                selectionParts.add(CallLog.Calls.TYPE + " = ?");
                selectionArgs.add(String.valueOf(numericType));
            }
        }

        String selection = selectionParts.isEmpty() ? null : TextUtils.join(" AND ", selectionParts);
        String[] args = selectionArgs.isEmpty() ? null : selectionArgs.toArray(new String[0]);
        // Paginate in cursor loop to avoid IllegalArgumentException for LIMIT/OFFSET on Android 10+.
        String sortOrder = CallLog.Calls.DATE + " DESC";

        String[] projection = new String[]{
                CallLog.Calls._ID,
                CallLog.Calls.NUMBER,
                CallLog.Calls.DATE,
                CallLog.Calls.DURATION,
                CallLog.Calls.TYPE
        };

        try (Cursor cursor = context.getContentResolver().query(CALL_LOG_URI, projection, selection, args, sortOrder)) {
            if (cursor != null && cursor.moveToPosition(safeOffset)) {
                int idIdx = cursor.getColumnIndex(CallLog.Calls._ID);
                int numberIdx = cursor.getColumnIndex(CallLog.Calls.NUMBER);
                int dateIdx = cursor.getColumnIndex(CallLog.Calls.DATE);
                int durationIdx = cursor.getColumnIndex(CallLog.Calls.DURATION);
                int typeIdx = cursor.getColumnIndex(CallLog.Calls.TYPE);

                int count = 0;
                do {
                    JSONObject obj = new JSONObject();
                    obj.put("id", idIdx != -1 ? cursor.getLong(idIdx) : -1);
                    obj.put("number", (numberIdx != -1 && !cursor.isNull(numberIdx)) ? cursor.getString(numberIdx) : "");
                    obj.put("date", dateIdx != -1 ? cursor.getLong(dateIdx) : 0);
                    obj.put("duration", durationIdx != -1 ? cursor.getLong(durationIdx) : 0);
                    int typeVal = typeIdx != -1 ? cursor.getInt(typeIdx) : -1;
                    obj.put("type", getCallTypeString(typeVal));
                    jsonArray.put(obj);
                    count++;
                } while (count < safeLimit && cursor.moveToNext());
            }
        } catch (Exception e) {
            return createErrorJson(e.getMessage() != null ? e.getMessage() : "Error reading Call Logs");
        }

        return jsonArray.toString();
    }

    private static String createErrorJson(String message) {
        JSONObject err = new JSONObject();
        try {
            err.put("success", false);
            err.put("error", message);
        } catch (Exception ignored) {
        }
        return err.toString();
    }

    private static String getCallTypeString(int type) {
        switch (type) {
            case CallLog.Calls.INCOMING_TYPE:
                return "incoming";
            case CallLog.Calls.OUTGOING_TYPE:
                return "outgoing";
            case CallLog.Calls.MISSED_TYPE:
                return "missed";
            case CallLog.Calls.VOICEMAIL_TYPE:
                return "voicemail";
            case CallLog.Calls.REJECTED_TYPE:
                return "rejected";
            case CallLog.Calls.BLOCKED_TYPE:
                return "blocked";
            default:
                return "unknown";
        }
    }

    private static int getNumericType(String typeStr) {
        if ("incoming".equalsIgnoreCase(typeStr)) return CallLog.Calls.INCOMING_TYPE;
        if ("outgoing".equalsIgnoreCase(typeStr)) return CallLog.Calls.OUTGOING_TYPE;
        if ("missed".equalsIgnoreCase(typeStr)) return CallLog.Calls.MISSED_TYPE;
        if ("voicemail".equalsIgnoreCase(typeStr)) return CallLog.Calls.VOICEMAIL_TYPE;
        if ("rejected".equalsIgnoreCase(typeStr)) return CallLog.Calls.REJECTED_TYPE;
        if ("blocked".equalsIgnoreCase(typeStr)) return CallLog.Calls.BLOCKED_TYPE;
        return -1;
    }
}
