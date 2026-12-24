package com.rsos.phonebridge;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.telephony.SmsManager;
import android.text.TextUtils;

import org.json.JSONObject;

public class SmsResultReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || intent.getAction() == null) return;

        String action = intent.getAction();
        String requestId = intent.getStringExtra(SmsSender.EXTRA_REQUEST_ID);

        if (TextUtils.isEmpty(requestId)) return;

        BridgeConfig config = new BridgeConfig(context);
        String existingStatus = config.getSmsSendStatus(requestId);

        JSONObject statusObj;
        try {
            statusObj = !TextUtils.isEmpty(existingStatus) ? new JSONObject(existingStatus) : new JSONObject();
            statusObj.put("request_id", requestId);
            statusObj.put("last_updated", System.currentTimeMillis());

            int resultCode = getResultCode();

            if (SmsSender.ACTION_SMS_SENT.equals(action)) {
                if (resultCode == Activity.RESULT_OK) {
                    statusObj.put("status", "sent");
                } else {
                    statusObj.put("status", "failed");
                    statusObj.put("error", getSentErrorMessage(resultCode));
                }
            } else if (SmsSender.ACTION_SMS_DELIVERED.equals(action)) {
                if (resultCode == Activity.RESULT_OK) {
                    statusObj.put("status", "delivered");
                } else {
                    statusObj.put("status", "delivery_failed");
                }
            }

            config.setSmsSendStatus(requestId, statusObj.toString());

        } catch (Exception ignored) {}
    }

    private String getSentErrorMessage(int resultCode) {
        switch (resultCode) {
            case SmsManager.RESULT_ERROR_GENERIC_FAILURE:
                return "Generic failure";
            case SmsManager.RESULT_ERROR_NO_SERVICE:
                return "No service";
            case SmsManager.RESULT_ERROR_NULL_PDU:
                return "Null PDU";
            case SmsManager.RESULT_ERROR_RADIO_OFF:
                return "Radio off";
            default:
                return "Error code: " + resultCode;
        }
    }
}