#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
RAW_JSON=0

usage() {
  cat <<'EOF'
Usage: ./status.sh [options]

Check PhoneBridge status, Termux integration, and runtime permissions.

Options:
  -j, --json    Print raw JSON response
  -h, --help    Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -j|--json)
      RAW_JSON=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

shell_quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

call_provider() {
  local method="$1"
  local cmd="content call --uri content://${AUTHORITY} --method $(shell_quote "$method")"
  if [[ "$(id -u)" -eq 0 ]]; then
    content call --uri "content://${AUTHORITY}" --method "$method" 2>&1
  else
    su -c "$cmd" 2>&1
  fi
}

extract_json() {
  local raw="$1"
  local extracted
  extracted=$(printf '%s\n' "$raw" | sed -n 's/.*result=\(.*\)}][[:space:]]*$/\1/p' | head -n 1)
  if [[ -z "$extracted" ]]; then
    extracted=$(printf '%s\n' "$raw" | sed -n 's/.*result=\(.*\)$/\1/p' | head -n 1)
  fi
  printf '%s' "$extracted"
}

raw_output="$(call_provider "status")" || {
  echo "Error: Failed to invoke PhoneBridge provider." >&2
  echo "$raw_output" >&2
  exit 1
}

json="$(extract_json "$raw_output")"
if [[ -z "$json" ]]; then
  echo "Error: Unexpected response from PhoneBridge provider:" >&2
  echo "$raw_output" >&2
  exit 1
fi

if [[ "$RAW_JSON" -eq 1 ]]; then
  if command -v jq >/dev/null 2>&1; then
    printf '%s\n' "$json" | jq .
  elif command -v python3 >/dev/null 2>&1; then
    printf '%s' "$json" | python3 -m json.tool
  else
    printf '%s\n' "$json"
  fi
  exit 0
fi

if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$json" | python3 -c '
import json, sys, datetime

try:
    data = json.load(sys.stdin)
except Exception as e:
    print(f"Error parsing JSON: {e}", file=sys.stderr)
    sys.exit(1)

if isinstance(data, dict) and data.get("success") is False:
    err = data.get("error", "Unknown error")
    print(f"Error: {err}", file=sys.stderr)
    sys.exit(1)

def yn(val):
    return "YES" if val else "NO"

authority = data.get("authority", "N/A")
bridge_enabled = yn(data.get("bridge_enabled"))
env_ready = yn(data.get("environment_ready"))
boot_enabled = yn(data.get("boot_enabled"))
remote_sms = "BLOCKED" if data.get("interactive_sending") else "ALLOWED"
device_model = data.get("device_model", "Unknown")
android_rel = data.get("android_release", "?")

print("=== PhoneBridge Status ===")
print(f"Authority          : {authority}")
print(f"Bridge Enabled     : {bridge_enabled}")
print(f"Environment Ready  : {env_ready}")
print(f"Init on Boot       : {boot_enabled}")
print(f"Remote SMS Sending : {remote_sms}")

termux_uid = data.get("termux_uid", -1)
termux_status = f"INSTALLED (UID {termux_uid})" if data.get("termux_installed") else "NOT INSTALLED"
print(f"Termux             : {termux_status}")
print(f"Device             : {device_model} (Android {android_rel})")

ts = data.get("timestamp", 0)
if ts:
    dt = datetime.datetime.fromtimestamp(ts / 1000).strftime("%Y-%m-%d %H:%M:%S")
    print(f"Checked At         : {dt}")

perms = data.get("permissions", {})
all_granted = perms.get("all_granted", False)
perms_label = "ALL GRANTED" if all_granted else "MISSING PERMISSIONS"
print("")
print(f"Permissions        : {perms_label}")
for name, granted in perms.get("permissions", {}).items():
    short = name.rsplit(".", 1)[-1]
    state = "GRANTED" if granted else "MISSING"
    print(f"  - {short:<18} : {state}")
'
elif command -v jq >/dev/null 2>&1; then
  if printf '%s' "$json" | jq -e 'type == "object" and .success == false' >/dev/null 2>&1; then
    echo "Error: $(printf '%s' "$json" | jq -r '.error // "Unknown error"')" >&2
    exit 1
  fi
  printf '%s' "$json" | jq -r '
    "=== PhoneBridge Status ===",
    "Authority          : \(.authority // "N/A")",
    "Bridge Enabled     : \(if .bridge_enabled then "YES" else "NO" end)",
    "Environment Ready  : \(if .environment_ready then "YES" else "NO" end)",
    "Init on Boot       : \(if .boot_enabled then "YES" else "NO" end)",
    "Remote SMS Sending : \(if .interactive_sending then "BLOCKED" else "ALLOWED" end)",
    "Termux             : \(if .termux_installed then "INSTALLED (UID \(.termux_uid))" else "NOT INSTALLED" end)",
    "Device             : \(.device_model // "Unknown") (Android \(.android_release // "?"))",
    "",
    "Permissions        : \(if .permissions.all_granted then "ALL GRANTED" else "MISSING PERMISSIONS" end)",
    (.permissions.permissions // {} | to_entries[] | "  - \(.key | split(".") | last): \(if .value then "GRANTED" else "MISSING" end)")
  '
else
  printf '%s\n' "$json"
fi
