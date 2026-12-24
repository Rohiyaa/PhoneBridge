package com.rsos.phonebridge;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class TermuxManagerTest {

    @Test
    public void parsePackageUid_matchesExactPackageOnly() {
        String output = "package:com.termux.api uid:10300\n"
                + "package:com.termux uid:10256\n";
        assertEquals(10256, TermuxManager.parsePackageUid(output, "com.termux"));
        assertEquals(-1, TermuxManager.parsePackageUid("package:com.termux.api uid:10300\n", "com.termux"));
    }

    @Test
    public void parseUidFromOutput_handlesUserIdAndAppId() {
        assertEquals(10234, TermuxManager.parseUidFromOutput("    userId=10234\n    codePath=/data/app/com.termux", "userId="));
        assertEquals(10235, TermuxManager.parseUidFromOutput("    appId=10235", "appId="));
        assertEquals(-1, TermuxManager.parseUidFromOutput("nothing here", "userId="));
    }

    @Test
    public void parseFirstPackagePath_handlesSplitApks() {
        String output = "package:/data/app/~~abc/com.termux-1/base.apk\n"
                + "package:/data/app/~~abc/com.termux-1/split_config.arm64_v8a.apk\n";
        assertEquals("/data/app/~~abc/com.termux-1/base.apk", TermuxManager.parseFirstPackagePath(output));
        assertEquals("", TermuxManager.parseFirstPackagePath(""));
    }

    @Test
    public void parseValueFromOutput_extractsCodePath() {
        String dumpsys = "    userId=10234\n    codePath=/system/priv-app/Termux\n";
        assertEquals("/system/priv-app/Termux", TermuxManager.parseValueFromOutput(dumpsys, "codePath="));
    }

    @Test
    public void isSystemPartitionPath_detectsSystemPartitions() {
        assertTrue(TermuxManager.isSystemPartitionPath("/system/priv-app/Termux"));
        assertTrue(TermuxManager.isSystemPartitionPath("/product/app/Termux"));
        assertTrue(TermuxManager.isSystemPartitionPath("/vendor/app/Termux"));
        assertTrue(TermuxManager.isSystemPartitionPath("/system_ext/priv-app/Termux"));
        assertFalse(TermuxManager.isSystemPartitionPath("/data/app/com.termux/base.apk"));
    }

    @Test
    public void formatLinuxUsername_handlesPrimaryAndSecondaryUsers() {
        assertEquals("u0_a234", TermuxManager.formatLinuxUsername(10234));
        assertEquals("u10_a234", TermuxManager.formatLinuxUsername(1010234));
        assertEquals("uid_2000", TermuxManager.formatLinuxUsername(2000));
        assertEquals("", TermuxManager.formatLinuxUsername(-1));
    }

    @Test
    public void isMountMasterFlagUnsupported_detectsUnsupportedFlagErrors() {
        assertTrue(RootShell.isMountMasterFlagUnsupported(new RootShell.CommandResult(1, "", "su: unrecognized option '--mount-master'")));
        assertTrue(RootShell.isMountMasterFlagUnsupported(new RootShell.CommandResult(1, "", "usage: su [WHO [COMMAND...]]")));
        assertFalse(RootShell.isMountMasterFlagUnsupported(new RootShell.CommandResult(13, "", "Permission denied")));
    }
}
