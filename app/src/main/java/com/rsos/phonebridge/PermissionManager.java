package com.rsos.phonebridge;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;

import androidx.core.content.ContextCompat;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

public class PermissionManager {

    public static final String[] REQUIRED_PERMISSIONS = new String[]{
            Manifest.permission.READ_SMS,
            Manifest.permission.SEND_SMS,
            Manifest.permission.READ_CALL_LOG,
            Manifest.permission.READ_PHONE_STATE
    };

    public static boolean hasAllPermissions(Context context) {
        for (String perm : REQUIRED_PERMISSIONS) {
            if (ContextCompat.checkSelfPermission(context, perm) != PackageManager.PERMISSION_GRANTED) {
                return false;
            }
        }
        return true;
    }

    public static List<String> getMissingPermissions(Context context) {
        List<String> missing = new ArrayList<>();
        for (String perm : REQUIRED_PERMISSIONS) {
            if (ContextCompat.checkSelfPermission(context, perm) != PackageManager.PERMISSION_GRANTED) {
                missing.add(perm);
            }
        }
        return missing;
    }

    public static JSONObject getPermissionStatusJson(Context context) {
        JSONObject obj = new JSONObject();
        try {
            obj.put("all_granted", hasAllPermissions(context));
            JSONObject perms = new JSONObject();
            for (String perm : REQUIRED_PERMISSIONS) {
                boolean granted = ContextCompat.checkSelfPermission(context, perm) == PackageManager.PERMISSION_GRANTED;
                perms.put(perm, granted);
            }
            obj.put("permissions", perms);

            JSONArray missingArray = new JSONArray();
            for (String m : getMissingPermissions(context)) {
                missingArray.put(m);
            }
            obj.put("missing_permissions", missingArray);
        } catch (Exception e) {
            // Should not happen for JSONObject operations
        }
        return obj;
    }
}