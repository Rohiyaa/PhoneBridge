package com.rsos.phonebridge;

import android.content.Context;
import android.os.Binder;
import android.os.Process;
import android.text.TextUtils;

import java.util.Objects;

public class SecurityManager {

    public static final int ROOT_UID = 0;
    public static final int SHELL_UID = 2000;

    public static boolean isAuthorized(Context context, String providedToken) {
        return getAuthorizationError(context, providedToken) == null;
    }

    public static String getAuthorizationError(Context context, String providedToken) {
        BridgeConfig config = new BridgeConfig(context);

        if (!config.isEnabled()) {
            return "Unauthorized: PhoneBridge is disabled";
        }

        if (!config.isEnvironmentReady()) {
            return "PhoneBridge not ready: open PhoneBridge to verify root access and Termux";
        }

        int callingUid = Binder.getCallingUid();
        int myUid = Process.myUid();
        int termuxUid = TermuxManager.getTermuxUidQuick(context);

        boolean isLocalTrustedUid = (callingUid == myUid
                || callingUid == ROOT_UID
                || callingUid == SHELL_UID
                || (termuxUid > 0 && callingUid == termuxUid));

        if (isLocalTrustedUid) {
            return null;
        }

        String requiredToken = config.getAuthToken();
        if (!TextUtils.isEmpty(requiredToken) && !TextUtils.isEmpty(providedToken)
                && Objects.equals(requiredToken, providedToken)) {
            return null;
        }

        return "Unauthorized: caller UID is not trusted and auth token is missing or invalid";
    }
}
