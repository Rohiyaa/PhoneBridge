package com.rsos.phonebridge;

import android.content.Context;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.util.Log;

public class TermuxManager {

    private static final String TAG = "TermuxManager";
    public static final String TERMUX_PACKAGE = "com.termux";

    public static class TermuxInfo {
        public final boolean isInstalled;
        public final boolean isInitialized;
        public final boolean isSystemApp;
        public final int uid;
        public final String username;
        public final String packagePath;

        public TermuxInfo(boolean isInstalled, boolean isInitialized, boolean isSystemApp, int uid, String username, String packagePath) {
            this.isInstalled = isInstalled;
            this.isInitialized = isInitialized;
            this.isSystemApp = isSystemApp;
            this.uid = uid;
            this.username = username != null ? username : "";
            this.packagePath = packagePath != null ? packagePath : "";
        }

        public boolean isReady() {
            return isInstalled && isInitialized && uid > 0;
        }
    }

    public static int getTermuxUidQuick(Context context) {
        if (context == null) {
            return -1;
        }
        try {
            ApplicationInfo appInfo = context.getPackageManager().getApplicationInfo(TERMUX_PACKAGE, 0);
            return appInfo.uid > 0 ? appInfo.uid : -1;
        } catch (Exception ignored) {
            return -1;
        }
    }

    public static TermuxInfo getTermuxInfo(Context context) {
        boolean isInstalled = false;
        boolean isSystemApp = false;
        int uid = -1;
        String packagePath = "";

        // Method 1: PackageManager
        if (context != null) {
            try {
                ApplicationInfo appInfo = context.getPackageManager().getApplicationInfo(TERMUX_PACKAGE, 0);
                isInstalled = true;
                uid = appInfo.uid;
                packagePath = appInfo.sourceDir != null ? appInfo.sourceDir : "";
                isSystemApp = (appInfo.flags & ApplicationInfo.FLAG_SYSTEM) != 0
                        || (appInfo.flags & ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0;
            } catch (PackageManager.NameNotFoundException ignored) {
            }
        }

        // Method 2: pm path (detects system partition apps like /system/priv-app/Termux)
        if (!isInstalled || packagePath.isEmpty()) {
            RootShell.CommandResult pmPathRes = RootShell.executeCommand("pm path " + TERMUX_PACKAGE);
            if (pmPathRes.isSuccess() && pmPathRes.stdout.contains("package:")) {
                isInstalled = true;
                String path = parseFirstPackagePath(pmPathRes.stdout);
                if (!path.isEmpty()) {
                    packagePath = path;
                    if (isSystemPartitionPath(path)) {
                        isSystemApp = true;
                    }
                }
            }
        }

        // Method 3: pm list packages -U (exact package match for Termux UID)
        if (uid <= 0) {
            RootShell.CommandResult pmListRes = RootShell.executeCommand("pm list packages -U " + TERMUX_PACKAGE);
            if (pmListRes.isSuccess() && !pmListRes.stdout.isEmpty()) {
                int parsedUid = parsePackageUid(pmListRes.stdout, TERMUX_PACKAGE);
                if (parsedUid > 0) {
                    isInstalled = true;
                    uid = parsedUid;
                }
            }
        }

        // Method 4: dumpsys package (checks userId=, appId=, codePath=)
        if (uid <= 0 || packagePath.isEmpty()) {
            RootShell.CommandResult dumpsysRes = RootShell.executeCommand(
                    "dumpsys package " + TERMUX_PACKAGE + " | grep -E 'userId=|appId=|codePath='"
            );
            if (dumpsysRes.isSuccess() && !dumpsysRes.stdout.isEmpty()) {
                isInstalled = true;
                if (uid <= 0) {
                    uid = parseUidFromOutput(dumpsysRes.stdout, "userId=");
                    if (uid <= 0) {
                        uid = parseUidFromOutput(dumpsysRes.stdout, "appId=");
                    }
                }
                if (packagePath.isEmpty() && dumpsysRes.stdout.contains("codePath=")) {
                    String path = parseValueFromOutput(dumpsysRes.stdout, "codePath=");
                    if (!path.isEmpty()) {
                        packagePath = path;
                        if (isSystemPartitionPath(path)) {
                            isSystemApp = true;
                        }
                    }
                }
            }
        }

        // Method 5: Termux data directory fallback
        if (!isInstalled) {
            RootShell.CommandResult dirRes = RootShell.executeCommand(
                    "if [ -d /data/data/" + TERMUX_PACKAGE + " ] || [ -d /data/user/0/" + TERMUX_PACKAGE + " ]; then echo 1; fi"
            );
            if ("1".equals(dirRes.stdout.trim())) {
                isInstalled = true;
            }
        }

        if (isInstalled && uid <= 0) {
            RootShell.CommandResult statRes = RootShell.executeCommand(
                    "stat -c %u /data/data/" + TERMUX_PACKAGE + " 2>/dev/null || stat -c %u /data/user/0/" + TERMUX_PACKAGE
            );
            if (statRes.isSuccess() && !statRes.stdout.isEmpty()) {
                try {
                    uid = Integer.parseInt(statRes.stdout.trim());
                } catch (Exception ignored) {
                }
            }
        }

        // Verify Termux bootstrap environment (usr/bin) is initialized and non-empty
        boolean isInitialized = false;
        if (isInstalled) {
            RootShell.CommandResult initRes = RootShell.executeCommand(
                    "if [ -d /data/data/" + TERMUX_PACKAGE + "/files/usr/bin ] && [ -n \"$(ls -A /data/data/" + TERMUX_PACKAGE + "/files/usr/bin 2>/dev/null)\" ]; then echo 1; "
                            + "elif [ -d /data/user/0/" + TERMUX_PACKAGE + "/files/usr/bin ] && [ -n \"$(ls -A /data/user/0/" + TERMUX_PACKAGE + "/files/usr/bin 2>/dev/null)\" ]; then echo 1; fi"
            );
            isInitialized = "1".equals(initRes.stdout.trim());
        }

        String username = uid > 0 ? formatLinuxUsername(uid) : "";

        Log.d(TAG, "Installed=" + isInstalled + ", Initialized=" + isInitialized
                + ", SystemApp=" + isSystemApp + ", UID=" + uid + ", User=" + username
                + ", Path=" + packagePath);
        return new TermuxInfo(isInstalled, isInitialized, isSystemApp, uid, username, packagePath);
    }

    public static void launchTermux(Context context) {
        if (context != null) {
            try {
                Intent intent = context.getPackageManager().getLaunchIntentForPackage(TERMUX_PACKAGE);
                if (intent != null) {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    context.startActivity(intent);
                    return;
                }
            } catch (Exception ignored) {
            }
        }
        RootShell.executeCommand(
                "am start -n " + TERMUX_PACKAGE + "/.app.TermuxActivity 2>/dev/null "
                        + "|| am start -n " + TERMUX_PACKAGE + "/com.termux.app.TermuxActivity 2>/dev/null || true"
        );
    }

    static boolean isSystemPartitionPath(String path) {
        return path.startsWith("/system")
                || path.startsWith("/product")
                || path.startsWith("/vendor")
                || path.startsWith("/system_ext");
    }

    static String parseFirstPackagePath(String pmPathOutput) {
        if (pmPathOutput == null || pmPathOutput.isEmpty()) {
            return "";
        }
        String[] lines = pmPathOutput.split("\\r?\\n");
        for (String line : lines) {
            String trimmed = line.trim();
            if (trimmed.startsWith("package:")) {
                return trimmed.substring("package:".length()).trim();
            }
        }
        return "";
    }

    static int parsePackageUid(String pmListOutput, String targetPackage) {
        if (pmListOutput == null || pmListOutput.isEmpty() || targetPackage == null) {
            return -1;
        }
        String exactPrefix = "package:" + targetPackage + " ";
        String[] lines = pmListOutput.split("\\r?\\n");
        for (String line : lines) {
            String trimmed = line.trim();
            if (trimmed.startsWith(exactPrefix)) {
                return parseUidFromOutput(trimmed, "uid:");
            }
        }
        return -1;
    }

    static int parseUidFromOutput(String output, String prefix) {
        if (output == null || prefix == null) {
            return -1;
        }
        try {
            int idx = output.indexOf(prefix);
            if (idx != -1) {
                String sub = output.substring(idx + prefix.length()).trim();
                int end = 0;
                while (end < sub.length() && Character.isDigit(sub.charAt(end))) {
                    end++;
                }
                if (end > 0) {
                    return Integer.parseInt(sub.substring(0, end));
                }
            }
        } catch (Exception ignored) {
        }
        return -1;
    }

    static String parseValueFromOutput(String output, String prefix) {
        if (output == null || prefix == null) {
            return "";
        }
        int idx = output.indexOf(prefix);
        if (idx == -1) {
            return "";
        }
        String sub = output.substring(idx + prefix.length()).trim();
        int end = sub.indexOf('\n');
        return (end != -1 ? sub.substring(0, end) : sub).trim();
    }

    static String formatLinuxUsername(int uid) {
        if (uid <= 0) {
            return "";
        }
        int userId = uid / 100000;
        int appId = uid % 100000;
        if (appId >= 10000) {
            return "u" + userId + "_a" + (appId - 10000);
        }
        return "uid_" + uid;
    }
}
