package com.rsos.phonebridge;

import android.Manifest;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.telephony.SmsManager;
import android.text.TextUtils;

import androidx.core.content.ContextCompat;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.concurrent.atomic.AtomicInteger;

public class SmsSender {

    public static final String ACTION_SMS_SENT = "com.rsos.phonebridge.SMS_SENT";
    public static final String ACTION_SMS_DELIVERED = "com.rsos.phonebridge.SMS_DELIVERED";
    public static final String EXTRA_REQUEST_ID = "request_id";

    private static final AtomicInteger REQUEST_CODE_SEQ = new AtomicInteger(1);
    private static final AtomicInteger REQUEST_ID_SEQ = new AtomicInteger(1);

    @SuppressWarnings("deprecation")
    public static String sendSms(Context context, String number, String message, int subId) {
        JSONObject response = new JSONObject();

        try {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.SEND_SMS)
                    != PackageManager.PERMISSION_GRANTED) {
                response.put("success", false);
                response.put("error", "Missing permission: " + Manifest.permission.SEND_SMS);
                return response.toString();
            }

            if (TextUtils.isEmpty(number) || TextUtils.isEmpty(message)) {
                response.put("success", false);
                response.put("error", "Phone number and message cannot be empty");
                return response.toString();
            }

            SmsManager smsManager;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                SmsManager baseManager = context.getSystemService(SmsManager.class);
                if (baseManager == null) {
                    response.put("success", false);
                    response.put("error", "SmsManager unavailable on this device");
                    return response.toString();
                }
                smsManager = subId >= 0 ? baseManager.createForSubscriptionId(subId) : baseManager;
            } else {
                smsManager = subId >= 0
                        ? SmsManager.getSmsManagerForSubscriptionId(subId)
                        : SmsManager.getDefault();
            }

            String requestId = "sms_" + System.currentTimeMillis() + "_" + REQUEST_ID_SEQ.getAndIncrement();

            BridgeConfig config = new BridgeConfig(context);

            JSONObject statusObj = new JSONObject();
            statusObj.put("request_id", requestId);
            statusObj.put("number", number);
            statusObj.put("status", "submitted");
            statusObj.put("timestamp", System.currentTimeMillis());
            config.setSmsSendStatus(requestId, statusObj.toString());

            ArrayList<String> parts = smsManager.divideMessage(message);
            int numParts = parts.size();

            ArrayList<PendingIntent> sentIntents = new ArrayList<>();
            ArrayList<PendingIntent> deliveryIntents = new ArrayList<>();

            int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;

            for (int i = 0; i < numParts; i++) {
                Intent sentIntent = new Intent(ACTION_SMS_SENT);
                sentIntent.putExtra(EXTRA_REQUEST_ID, requestId);
                sentIntent.setPackage(context.getPackageName());
                sentIntents.add(PendingIntent.getBroadcast(
                        context, REQUEST_CODE_SEQ.getAndIncrement(), sentIntent, flags));

                Intent deliveryIntent = new Intent(ACTION_SMS_DELIVERED);
                deliveryIntent.putExtra(EXTRA_REQUEST_ID, requestId);
                deliveryIntent.setPackage(context.getPackageName());
                deliveryIntents.add(PendingIntent.getBroadcast(
                        context, REQUEST_CODE_SEQ.getAndIncrement(), deliveryIntent, flags));
            }

            if (numParts > 1) {
                smsManager.sendMultipartTextMessage(number, null, parts, sentIntents, deliveryIntents);
            } else {
                smsManager.sendTextMessage(number, null, message, sentIntents.get(0), deliveryIntents.get(0));
            }

            response.put("success", true);
            response.put("request_id", requestId);
            response.put("status", "submitted");
            response.put("parts", numParts);

        } catch (Exception e) {
            try {
                response.put("success", false);
                response.put("error", e.getMessage() != null ? e.getMessage() : "Error sending SMS");
            } catch (Exception ignored) {
            }
        }

        return response.toString();
    }
}
