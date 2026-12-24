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

All examples invoke the provider URI:

```text
content://com.rsos.phonebridge
```

Android prints the response as:

```text
Result: Bundle[{result=<JSON>}]
```

### Method Reference

| Method | Purpose | Parameters |
|---|---|---|
| `status` | Bridge readiness, Termux status/UID, device info, permissions | None |
| `permissions` | Current runtime permission grant status | None |
| `sms_list` | Read SMS messages (newest first) | `limit` (1–500, default `20`), `offset` (default `0`), `type`, `search` |
| `calls_list` | Read call logs (newest first) | `limit` (1–500, default `20`), `offset` (default `0`), `type` |
| `sms_send` | Send an SMS (supports multipart & dual SIM) | `number` (required), `message` (required), `sub_id` (optional, default `-1`) |
| `sms_send_status` | Poll sent/delivered state for a send request | `request_id` (via `--arg` or `--extra request_id:s:...`) |

Parameters can be passed as:
- `--arg <integer>` (shorthand for `limit` on `sms_list` / `calls_list`)
- `--arg <string>` (for `request_id` on `sms_send_status`)
- `--arg '<JSON>'` (JSON object with any supported keys)
- `--extra <key>:<type>:<value>` (`s` = string, `i` = int, `b` = boolean)

---

### 1. Check Status & Permissions

```bash
# Full bridge status
su -c 'content call --uri content://com.rsos.phonebridge --method status'

# Runtime permissions only
su -c 'content call --uri content://com.rsos.phonebridge --method permissions'
```

Example `status` JSON:

```json
{
  "authority": "com.rsos.phonebridge",
  "bridge_enabled": true,
  "environment_ready": true,
  "boot_enabled": true,
  "interactive_sending": false,
  "termux_installed": true,
  "termux_uid": 10256,
  "package": "com.rsos.phonebridge",
  "device_model": "Android Device",
  "android_release": "13",
  "permissions": {
    "all_granted": true,
    "permissions": {
      "android.permission.READ_SMS": true,
      "android.permission.SEND_SMS": true,
      "android.permission.READ_CALL_LOG": true,
      "android.permission.READ_PHONE_STATE": true
    },
    "missing_permissions": []
  },
  "timestamp": 1735050000000
}
```

---

### 2. Read SMS (`sms_list`)

Supported `type` values: `all`, `inbox`, `sent`, `draft`, `outbox`, `failed`, `queued`.

```bash
# Latest 20 SMS
su -c 'content call --uri content://com.rsos.phonebridge --method sms_list --arg 20'

# Latest 10 received SMS containing "OTP"
su -c 'content call --uri content://com.rsos.phonebridge --method sms_list --extra limit:i:10 --extra offset:i:0 --extra type:s:inbox --extra search:s:OTP'

# Pagination (skip the first 20, fetch the next 20)
su -c 'content call --uri content://com.rsos.phonebridge --method sms_list --extra limit:i:20 --extra offset:i:20'

# JSON --arg alternative
su -c 'content call --uri content://com.rsos.phonebridge --method sms_list --arg "{\"limit\":10,\"offset\":0,\"type\":\"inbox\",\"search\":\"OTP\"}"'
```

Each item in the returned JSON array contains: `id`, `address`, `body`, `date` (epoch ms), `type`, and `read` (boolean).

---

### 3. Read Call Logs (`calls_list`)

Supported `type` values: `all`, `incoming`, `outgoing`, `missed`, `voicemail`, `rejected`, `blocked`.

```bash
# Latest 20 call logs
su -c 'content call --uri content://com.rsos.phonebridge --method calls_list --arg 20'

# Latest 10 missed calls
su -c 'content call --uri content://com.rsos.phonebridge --method calls_list --extra limit:i:10 --extra offset:i:0 --extra type:s:missed'

# JSON --arg alternative
su -c 'content call --uri content://com.rsos.phonebridge --method calls_list --arg "{\"limit\":10,\"offset\":0,\"type\":\"incoming\"}"'
```

Each item in the returned JSON array contains: `id`, `number`, `date` (epoch ms), `duration` (seconds), and `type`.

---

### 4. Send SMS (`sms_send`)

Make sure **Block Remote SMS Sending** is turned **OFF** in PhoneBridge settings.

```bash
# Basic send (default SIM)
su -c 'content call --uri content://com.rsos.phonebridge --method sms_send --extra number:s:+919876543210 --extra message:s:"Hello from Termux"'

# Dual SIM (specify subscription ID)
su -c 'content call --uri content://com.rsos.phonebridge --method sms_send --extra number:s:+919876543210 --extra message:s:"Hello" --extra sub_id:i:1'

# JSON --arg alternative (useful if message contains colons or special characters)
su -c 'content call --uri content://com.rsos.phonebridge --method sms_send --arg "{\"number\":\"+919876543210\",\"message\":\"Code: 1234\"}"'
```

Example response JSON:

```json
{
  "success": true,
  "request_id": "sms_1735050000123_1",
  "status": "submitted",
  "parts": 1
}
```

---

### 5. Check SMS Send Status (`sms_send_status`)

Pass the `request_id` returned by `sms_send`:

```bash
# Using --arg
su -c 'content call --uri content://com.rsos.phonebridge --method sms_send_status --arg sms_1735050000123_1'

# Using --extra
su -c 'content call --uri content://com.rsos.phonebridge --method sms_send_status --extra request_id:s:sms_1735050000123_1'
```

The `status` field updates asynchronously via `SmsResultReceiver`:
`submitted` → `sent` / `failed` → `delivered` / `delivery_failed`.

---

### 6. Extract Clean JSON Output in Termux

Strip the Android `Bundle[...]` wrapper with `sed` (and optionally pretty-print with `jq`, installed via `pkg install jq`):

```bash
su -c 'content call --uri content://com.rsos.phonebridge --method sms_list --arg 5' \
  | sed -n 's/.*result=\(.*\)}]$/\1/p' \
  | jq .
```

Example error JSON returned by all methods when something fails:

```json
{
  "success": false,
  "error": "Missing permission: android.permission.READ_SMS"
}
```

---

### 7. Optional Shell Helper Functions

If you want short commands in Termux without keeping extra scripts in the repo, you can drop these into `~/.bashrc`:

```bash
pb_call() {
  local method="$1"; shift
  su -c "content call --uri content://com.rsos.phonebridge --method $method $*" \
    | sed -n 's/.*result=\(.*\)}]$/\1/p'
}

pb_status() { pb_call status; }
pb_sms()    { pb_call sms_list "--arg ${1:-20}"; }
pb_calls()  { pb_call calls_list "--arg ${1:-20}"; }
```

---

### 8. Non-Termux Callers (Auth Token)

Calls from root (`0`), ADB shell (`2000`), PhoneBridge itself, and `com.termux`'s UID are trusted automatically. Any other caller must supply the **Auth Secret Token** shown in the app:

```text
--extra token:s:<AUTH_TOKEN>
```

or include `"token": "<AUTH_TOKEN>"` inside a JSON `--arg` payload.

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
