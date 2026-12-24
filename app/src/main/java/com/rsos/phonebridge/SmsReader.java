package com.rsos.phonebridge;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.provider.Telephony;
import android.text.TextUtils;

import androidx.core.content.ContextCompat;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

public class SmsReader {

    private static final Uri SMS_URI = Telephony.Sms.CONTENT_URI;

    public static String getSmsListJson(Context context, int limit, int offset, String filterType, String searchQuery) {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_SMS)
                != PackageManager.PERMISSION_GRANTED) {
            return createErrorJson("Missing permission: " + Manifest.permission.READ_SMS);
        }

        JSONArray jsonArray = new JSONArray();

        int safeLimit = limit <= 0 ? 20 : Math.min(limit, 500);
        int safeOffset = Math.max(offset, 0);

        List<String> selectionParts = new ArrayList<>();
        List<String> selectionArgs = new ArrayList<>();

        if (!TextUtils.isEmpty(filterType) && !"all".equalsIgnoreCase(filterType)) {
            int numericType = getNumericType(filterType);
            if (numericType != -1) {
                selectionParts.add(Telephony.Sms.TYPE + " = ?");
                selectionArgs.add(String.valueOf(numericType));
            }
        }

        if (!TextUtils.isEmpty(searchQuery)) {
            selectionParts.add("(" + Telephony.Sms.BODY + " LIKE ? OR " + Telephony.Sms.ADDRESS + " LIKE ?)");
            selectionArgs.add("%" + searchQuery + "%");
            selectionArgs.add("%" + searchQuery + "%");
        }

        String selection = selectionParts.isEmpty() ? null : TextUtils.join(" AND ", selectionParts);
        String[] args = selectionArgs.isEmpty() ? null : selectionArgs.toArray(new String[0]);
        // Paginate in cursor loop to avoid IllegalArgumentException for LIMIT/OFFSET on Android 10+.
        String sortOrder = Telephony.Sms.DATE + " DESC";

        String[] projection = new String[]{
                Telephony.Sms._ID,
                Telephony.Sms.ADDRESS,
                Telephony.Sms.BODY,
                Telephony.Sms.DATE,
                Telephony.Sms.TYPE,
                Telephony.Sms.READ
        };

        try (Cursor cursor = context.getContentResolver().query(SMS_URI, projection, selection, args, sortOrder)) {
            if (cursor != null && cursor.moveToPosition(safeOffset)) {
                int idIdx = cursor.getColumnIndex(Telephony.Sms._ID);
                int addressIdx = cursor.getColumnIndex(Telephony.Sms.ADDRESS);
                int bodyIdx = cursor.getColumnIndex(Telephony.Sms.BODY);
                int dateIdx = cursor.getColumnIndex(Telephony.Sms.DATE);
                int typeIdx = cursor.getColumnIndex(Telephony.Sms.TYPE);
                int readIdx = cursor.getColumnIndex(Telephony.Sms.READ);

                int count = 0;
                do {
                    JSONObject obj = new JSONObject();
                    obj.put("id", idIdx != -1 ? cursor.getLong(idIdx) : -1);
                    obj.put("address", (addressIdx != -1 && !cursor.isNull(addressIdx)) ? cursor.getString(addressIdx) : "");
                    obj.put("body", (bodyIdx != -1 && !cursor.isNull(bodyIdx)) ? cursor.getString(bodyIdx) : "");
                    obj.put("date", dateIdx != -1 ? cursor.getLong(dateIdx) : 0);
                    int typeVal = typeIdx != -1 ? cursor.getInt(typeIdx) : -1;
                    obj.put("type", getSmsTypeString(typeVal));
                    int readVal = readIdx != -1 ? cursor.getInt(readIdx) : 0;
                    obj.put("read", readVal == 1);
                    jsonArray.put(obj);
                    count++;
                } while (count < safeLimit && cursor.moveToNext());
            }
        } catch (Exception e) {
            return createErrorJson(e.getMessage() != null ? e.getMessage() : "Error reading SMS");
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

    private static String getSmsTypeString(int type) {
        switch (type) {
            case Telephony.Sms.MESSAGE_TYPE_INBOX:
                return "inbox";
            case Telephony.Sms.MESSAGE_TYPE_SENT:
                return "sent";
            case Telephony.Sms.MESSAGE_TYPE_DRAFT:
                return "draft";
            case Telephony.Sms.MESSAGE_TYPE_OUTBOX:
                return "outbox";
            case Telephony.Sms.MESSAGE_TYPE_FAILED:
                return "failed";
            case Telephony.Sms.MESSAGE_TYPE_QUEUED:
                return "queued";
            default:
                return "unknown";
        }
    }

    private static int getNumericType(String typeStr) {
        if ("inbox".equalsIgnoreCase(typeStr)) return Telephony.Sms.MESSAGE_TYPE_INBOX;
        if ("sent".equalsIgnoreCase(typeStr)) return Telephony.Sms.MESSAGE_TYPE_SENT;
        if ("draft".equalsIgnoreCase(typeStr)) return Telephony.Sms.MESSAGE_TYPE_DRAFT;
        if ("outbox".equalsIgnoreCase(typeStr)) return Telephony.Sms.MESSAGE_TYPE_OUTBOX;
        if ("failed".equalsIgnoreCase(typeStr)) return Telephony.Sms.MESSAGE_TYPE_FAILED;
        if ("queued".equalsIgnoreCase(typeStr)) return Telephony.Sms.MESSAGE_TYPE_QUEUED;
        return -1;
    }
}
