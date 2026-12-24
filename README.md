# PhoneBridge

**On-demand Android `ContentProvider` IPC bridge that lets Termux read SMS, read call logs, and send SMS.**

PhoneBridge is a lightweight Android utility written in Java that verifies **root access** and a properly initialized **Termux** installation before exposing a local `ContentProvider` (`content://com.rsos.phonebridge`). It runs with no background polling or network server—Termux invokes methods directly on demand.

---

## Features

- **Root Access Gate** — Verifies `su` (`su --mount-master -c id` with fallback to `su -c id`) and shows a blocking warning card with **Retry Root Check** and **Exit App** on non-rooted or denied devices.
- **Termux Detection & Verification** — Multi-method check for `com.termux` (`PackageManager`, `pm path`, exact `pm list packages -U`, `dumpsys package`, and `/data/data` / `/data/user/0` fallbacks), including system-app installs and bootstrap initialization (`files/usr/bin`).
- **On-Demand IPC Provider** — Exposes `content://com.rsos.phonebridge` for reading SMS, reading call logs, sending SMS (including multipart and dual-SIM `sub_id`), tracking send/delivery status, and querying permissions/status.
- **Scoped Authorization** — Provider calls are blocked until both root and Termux checks pass (`environment_ready = true`). Once verified and enabled, root (`0`), shell (`2000`), self, and `com.termux`'s UID are trusted directly without needing a token; other callers require the app's Auth Secret Token.
- **Runtime Settings** — Toggle IPC on/off, toggle boot readiness logging, block remote SMS sending, and regenerate the Auth Secret Token directly from the app UI.
- **Material 3 UI** — Clean edge-to-edge layout with light/dark support, refresh menu action, selectable command examples, and permission status overview.

---

## Requirements

| Requirement | Details |
|---|---|
| Android | Android 10 (API 29) or later (`compileSdk 37`, `targetSdk 37`) |
| Root Access | Required (Magisk or compatible `su` implementation) |
| Terminal Environment | Termux (`com.termux`), opened at least once so `files/usr/bin` is initialized |
| Permissions | `READ_SMS`, `SEND_SMS`, `READ_CALL_LOG`, `READ_PHONE_STATE` |

---

## How It Works

```text
PhoneBridge App (MainActivity)
   │
   ├── RootShell        ──► su --mount-master -c id  (fallback: su -c id)
   ├── TermuxManager    ──► Detects com.termux, UID, system-app flag, usr/bin
   └── BridgeConfig     ──► Sets environment_ready = true once both checks pass
                                      │
Termux                                ▼
   └── su -c 'content call --uri content://com.rsos.phonebridge --method ...'
                                      │
                                      ▼
                            PhoneBridgeProvider
                                      │
                    SecurityManager (enabled + env ready + UID/token)
                                      │
          ┌───────────────────────────┼───────────────────────────┐
          ▼                           ▼                           ▼
      SmsReader                 CallLogReader                 SmsSender
   (READ_SMS, paged)         (READ_CALL_LOG, paged)       (SEND_SMS, async)
                                                                  │
                                                                  ▼
                                                          SmsResultReceiver
                                                       (sent / delivered state)
```

- **Why `su -c` is used in Termux shell:** Android protects the `content` CLI tool's `getContentProviderExternal()` call with `ACCESS_CONTENT_PROVIDERS_EXTERNALLY`, which root (`0`) and ADB shell (`2000`) hold, whereas a regular Termux shell UID does not.
- **Direct Termux UID callers:** Any client running directly under `com.termux`'s UID via Android's `ContentResolver.call()` is trusted automatically by `SecurityManager` without passing an auth token.

---

## Setup

1. **Install and initialize Termux** on your rooted device (open Termux at least once so bootstrap files exist under `/data/data/com.termux/files/usr/bin`).
2. **Build and install PhoneBridge** (see [Building From Source](#building-from-source)).
3. **Open PhoneBridge** and grant root permission when prompted by Magisk / your root manager.
4. Wait for the environment checks to pass. The toolbar subtitle updates to:
   ```text
   UID: <uid> (u0_a...) | IPC Ready
   ```
5. Tap **Request Missing Permissions** and allow `READ_SMS`, `SEND_SMS`, `READ_CALL_LOG`, and `READ_PHONE_STATE`.
6. Confirm **Bridge Settings**:
   - **Enable PhoneBridge IPC**: `ON`
   - **Block Remote SMS Sending**: `OFF` (required if you want Termux to send SMS)

> **Custom ROM note:** If restricted permissions cannot be granted normally, install the APK under `/system/priv-app/PhoneBridge/PhoneBridge.apk` using the command shown in the app's **Privileged System App Installation** card.

---

## Using PhoneBridge in Termux

PhoneBridge includes **5 standalone executable shell scripts** in `utils/scripts/` (using the Termux shebang `#!/data/data/com.termux/files/usr/bin/bash`) so you can run every operation directly from Termux without writing raw `content call` commands:

| Script | Purpose |
|---|---|
| `utils/scripts/status.sh` | Check bridge status, Termux UID, and runtime permissions |
| `utils/scripts/readsms.sh` | Read SMS messages in a readable CLI format (with filters & search) |
| `utils/scripts/sendsms.sh` | Send SMS via CLI arguments or interactive prompts |
| `utils/scripts/showcalllogs.sh` | View call logs with readable timestamps and durations |
| `utils/scripts/smsstatus.sh` | Check sent/delivered status of an SMS by request ID |

### One-Time Script Setup

The scripts are already marked executable in Git (`chmod +x` / mode `100755`). If you copied them manually instead of cloning with Git, mark them executable first:

```bash
cd utils/scripts
chmod +x status.sh readsms.sh sendsms.sh showcalllogs.sh smsstatus.sh
```

Then run any script directly (e.g. `./status.sh`). Each script works with `python3` or `jq` for formatted output and falls back to raw JSON if neither is installed (`pkg install python` or `pkg install jq` is optional). Pass `-j` / `--json` to any script for JSON output, or `-h` / `--help` for usage.

---

### 1. Check Status (`status.sh`)

```bash
./status.sh

# Raw JSON output
./status.sh --json
```

Example output:

```text
=== PhoneBridge Status ===
Authority          : com.rsos.phonebridge
Bridge Enabled     : YES
Environment Ready  : YES
Init on Boot       : YES
Remote SMS Sending : ALLOWED
Termux             : INSTALLED (UID 10256)
Device             : Android Device (Android 14)
Checked At         : 2024-12-24 19:50:00

Permissions        : ALL GRANTED
  - READ_SMS           : GRANTED
  - SEND_SMS           : GRANTED
  - READ_CALL_LOG      : GRANTED
  - READ_PHONE_STATE   : GRANTED
```

---

### 2. Read SMS (`readsms.sh`)

Supported `--type` values: `all`, `inbox`, `sent`, `draft`, `outbox`, `failed`, `queued`.

```bash
# Latest 20 SMS
./readsms.sh

# Latest 10 received SMS containing "OTP"
./readsms.sh -n 10 -t inbox -s OTP

# Pagination (skip the first 20, fetch the next 20)
./readsms.sh --limit 20 --offset 20

# Raw JSON output
./readsms.sh -n 5 --json
```

Each JSON item contains: `id`, `address`, `body`, `date` (epoch ms), `type`, and `read` (boolean).

---

### 3. Send SMS (`sendsms.sh`)

Make sure **Block Remote SMS Sending** is turned **OFF** in PhoneBridge settings.

```bash
# Interactive mode (prompts for recipient, message, and confirmation)
./sendsms.sh

# Positional arguments
./sendsms.sh +919876543210 "Hello from Termux"

# Named flags (with optional dual-SIM --sub-id)
./sendsms.sh -n +919876543210 -m "Hello" --sub-id 1

# Skip confirmation prompt when partially prompted
./sendsms.sh -n +919876543210 -y

# Raw JSON output
./sendsms.sh +919876543210 "Hello" --json
```

After submitting, the script prints the `request_id` and the exact `./smsstatus.sh <request_id>` command to track delivery.

---

### 4. View Call Logs (`showcalllogs.sh`)

Supported `--type` values: `all`, `incoming`, `outgoing`, `missed`, `voicemail`, `rejected`, `blocked`.

```bash
# Latest 20 call logs
./showcalllogs.sh

# Latest 10 missed calls
./showcalllogs.sh -n 10 -t missed

# Pagination (skip the first 20, fetch the next 20)
./showcalllogs.sh --limit 20 --offset 20

# Raw JSON output
./showcalllogs.sh -n 5 --json
```

Each JSON item contains: `id`, `number`, `date` (epoch ms), `duration` (seconds), and `type`.

---

### 5. Check SMS Send Status (`smsstatus.sh`)

```bash
# Interactive mode (prompts for request ID)
./smsstatus.sh

# Pass the request ID returned by sendsms.sh
./smsstatus.sh sms_1735050000123_1

# Named flag or raw JSON output
./smsstatus.sh --id sms_1735050000123_1 --json
```

The `status` field updates asynchronously via `SmsResultReceiver`:
`submitted` → `sent` / `failed` → `delivered` / `delivery_failed`.

---

### Error Format

All scripts return a non-zero exit code on failure and print the error message from PhoneBridge (or raw JSON with `--json`):

```json
{
  "success": false,
  "error": "Missing permission: android.permission.READ_SMS"
}
```

---

### Advanced: Low-Level `content call` Reference

The scripts wrap Android's `content call` IPC command internally (`su -c 'content call --uri content://com.rsos.phonebridge --method <METHOD> ...'`, or directly when already running as root). If you prefer calling the provider manually from another tool or app:

| Method | Purpose | Parameters |
|---|---|---|
| `status` | Bridge readiness, Termux status/UID, device info, permissions | None |
| `permissions` | Current runtime permission grant status | None |
| `sms_list` | Read SMS messages (newest first) | `limit` (1–500, default `20`), `offset` (default `0`), `type`, `search` |
| `calls_list` | Read call logs (newest first) | `limit` (1–500, default `20`), `offset` (default `0`), `type` |
| `sms_send` | Send an SMS (multipart & dual SIM) | `number` (required), `message` (required), `sub_id` (optional, default `-1`) |
| `sms_send_status` | Check sent/delivered state | `request_id` (via `--arg` or `--extra request_id:s:...`) |

Calls from root (`0`), ADB shell (`2000`), PhoneBridge itself, and `com.termux`'s UID are trusted automatically. Any other caller must pass `--extra token:s:<AUTH_TOKEN>` (or `"token"` in a JSON `--arg`) using the **Auth Secret Token** shown in the app.

---

## Security Considerations

- **Root & Termux Gating:** `PhoneBridgeProvider` rejects all calls until root and Termux verification succeed in `MainActivity` and **Enable PhoneBridge IPC** is enabled.
- **No Network Exposure:** PhoneBridge listens on no TCP/HTTP ports; communication happens strictly through Android Binder IPC on the device.
- **Disable Remote Sending:** Turn on **Block Remote SMS Sending** when you only want read access to SMS and call logs.
- **Token Hygiene:** Regenerate the Auth Secret Token if it is ever shared with another local app.

---

## Building From Source

### Prerequisites

- Android Studio or Android SDK (API 37)
- JDK 11+ (Gradle toolchain configured in `gradle/gradle-daemon-jvm.properties`)

### Build Debug APK & Run Unit Tests

On Windows:

```powershell
.\gradlew.bat testDebugUnitTest assembleDebug
```

On Linux/macOS:

```bash
./gradlew testDebugUnitTest assembleDebug
```

Output APK:

```text
app/build/outputs/apk/debug/app-debug.apk
```

---

## Project Structure

```text
PhoneBridge/
├── app/
│   └── src/
│       ├── main/
│       │   ├── java/com/rsos/phonebridge/
│       │   │   ├── BootReceiver.java
│       │   │   ├── BridgeConfig.java
│       │   │   ├── CallLogReader.java
│       │   │   ├── MainActivity.java
│       │   │   ├── PermissionManager.java
│       │   │   ├── PhoneBridgeProvider.java
│       │   │   ├── RootShell.java
│       │   │   ├── SecurityManager.java
│       │   │   ├── SmsReader.java
│       │   │   ├── SmsResultReceiver.java
│       │   │   ├── SmsSender.java
│       │   │   └── TermuxManager.java
│       │   ├── res/
│       │   └── AndroidManifest.xml
│       ├── test/java/com/rsos/phonebridge/
│       │   ├── ExampleUnitTest.java
│       │   └── TermuxManagerTest.java
│       └── androidTest/java/com/rsos/phonebridge/
│           └── ExampleInstrumentedTest.java
├── gradle/
├── utils/
│   └── scripts/
│       ├── readsms.sh
│       ├── sendsms.sh
│       ├── showcalllogs.sh
│       ├── smsstatus.sh
│       └── status.sh
├── .gitattributes
├── build.gradle.kts
├── settings.gradle.kts
├── gradle.properties
├── gradlew
└── gradlew.bat
```

---

## Troubleshooting

| Problem | Solution |
|---|---|
| **Root Access Required** card appears | Ensure the device is rooted and grant root access to PhoneBridge in Magisk / your root manager, then tap **Retry Root Check**. |
| **Termux Required** card appears | Install Termux (`com.termux`) and tap **Re-check Termux**. |
| **Termux Setup Required** card appears | Tap **Launch Termux**, let it finish initializing `files/usr/bin`, return to PhoneBridge, and tap **Re-check Termux**. |
| **Termux UID Not Found** card appears | Launch Termux once and tap **Re-check Termux** (or refresh from the toolbar). |
| `PhoneBridge not ready: open PhoneBridge to verify root access and Termux` | Open the app once so root and Termux checks complete and persist `environment_ready = true`. |
| `Unauthorized: PhoneBridge is disabled` | Toggle **Enable PhoneBridge IPC** ON inside PhoneBridge. |
| `Missing permission: ...` | Tap **Request Missing Permissions** in PhoneBridge (or install under `/system/priv-app` on restricted custom ROMs). |
| `Interactive sending is enabled...` | Toggle **Block Remote SMS Sending** OFF inside PhoneBridge. |
| `content call` fails with `SecurityException` in Termux | Run it with `su -c 'content call ...'` instead of unprivileged `content call ...`. |

---

**Developed by [Rohit Singh](https://github.com/Rohiyaa)**
