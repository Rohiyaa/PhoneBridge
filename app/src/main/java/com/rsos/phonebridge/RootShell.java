package com.rsos.phonebridge;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

public class RootShell {

    private static final int COMMAND_TIMEOUT_SECONDS = 30;
    private static volatile Boolean supportsMountMaster = null;

    public static class CommandResult {
        public final int exitCode;
        public final String stdout;
        public final String stderr;

        public CommandResult(int exitCode, String stdout, String stderr) {
            this.exitCode = exitCode;
            this.stdout = stdout != null ? stdout : "";
            this.stderr = stderr != null ? stderr : "";
        }

        public boolean isSuccess() {
            return exitCode == 0;
        }
    }

    public static boolean checkRoot() {
        CommandResult res = executeCommand("id");
        return res.isSuccess() && (res.stdout.contains("uid=0") || res.stdout.contains("root"));
    }

    public static CommandResult executeCommand(String command) {
        if (supportsMountMaster != Boolean.FALSE) {
            // Run in global mount namespace so Android app-data isolation does not hide /data/data/com.termux.
            CommandResult res = runProcess(new String[]{"su", "--mount-master", "-c", command});
            if (res.isSuccess() || !isMountMasterFlagUnsupported(res)) {
                if (res.isSuccess()) {
                    supportsMountMaster = Boolean.TRUE;
                }
                return res;
            }
            supportsMountMaster = Boolean.FALSE;
        }
        return runProcess(new String[]{"su", "-c", command});
    }

    static boolean isMountMasterFlagUnsupported(CommandResult res) {
        String err = res.stderr.toLowerCase(Locale.US);
        return err.contains("mount-master")
                || err.contains("unknown option")
                || err.contains("unrecognized option")
                || err.contains("invalid option")
                || err.contains("usage: su");
    }

    private static CommandResult runProcess(String[] cmdArray) {
        Process process = null;
        ExecutorService streamPool = null;
        try {
            process = Runtime.getRuntime().exec(cmdArray);

            final StringBuilder stdoutBuilder = new StringBuilder();
            final StringBuilder stderrBuilder = new StringBuilder();
            final Process proc = process;

            streamPool = Executors.newFixedThreadPool(2);

            Future<?> stdoutFuture = streamPool.submit(() -> {
                try (BufferedReader reader = new BufferedReader(new InputStreamReader(proc.getInputStream()))) {
                    String line;
                    while ((line = reader.readLine()) != null) {
                        stdoutBuilder.append(line).append("\n");
                    }
                } catch (Exception ignored) {
                }
            });

            Future<?> stderrFuture = streamPool.submit(() -> {
                try (BufferedReader reader = new BufferedReader(new InputStreamReader(proc.getErrorStream()))) {
                    String line;
                    while ((line = reader.readLine()) != null) {
                        stderrBuilder.append(line).append("\n");
                    }
                } catch (Exception ignored) {
                }
            });

            boolean finished = process.waitFor(COMMAND_TIMEOUT_SECONDS, TimeUnit.SECONDS);
            if (!finished) {
                process.destroyForcibly();
                streamPool.shutdownNow();
                return new CommandResult(-1, stdoutBuilder.toString().trim(), "Timed out");
            }

            try {
                stdoutFuture.get(2, TimeUnit.SECONDS);
                stderrFuture.get(2, TimeUnit.SECONDS);
            } catch (Exception ignored) {
            }
            streamPool.shutdown();

            return new CommandResult(
                    process.exitValue(),
                    stdoutBuilder.toString().trim(),
                    stderrBuilder.toString().trim()
            );
        } catch (Exception e) {
            if (process != null) {
                process.destroyForcibly();
            }
            if (streamPool != null) {
                streamPool.shutdownNow();
            }
            return new CommandResult(-1, "", e.getMessage());
        }
    }
}
