#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
RAW_JSON=0

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  COLOR=1
  RED='\033[0;31m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  CYAN='\033[0;36m'
  BOLD='\033[1m'
  DIM='\033[2m'
  RESET='\033[0m'
else
  COLOR=0
  RED=''; GREEN=''; YELLOW=''; CYAN=''; BOLD=''; DIM=''; RESET=''
fi

if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
  ERR_COLOR=1
  E_RED='\033[0;31m'
  E_RESET='\033[0m'
else
  ERR_COLOR=0
  E_RED=''; E_RESET=''
fi

usage() {
  echo -e "${BOLD}${CYAN}Usage:${RESET} ./status.sh [options]"
  echo -e ""
  echo -e "Check PhoneBridge status, Termux integration, and runtime permissions."
  echo -e ""
  echo -e "${BOLD}Options:${RESET}"
  echo -e "  ${GREEN}-j, --json${RESET}    Print raw JSON response"
  echo -e "  ${GREEN}-h, --help${RESET}    Show this help message"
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
      echo -e "${E_RED}Error:${E_RESET} Unknown option '$1'" >&2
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
  echo -e "${E_RED}Error:${E_RESET} Failed to invoke PhoneBridge provider." >&2
  printf '%s\n' "$raw_output" >&2
  exit 1
}

json="$(extract_json "$raw_output")"
if [[ -z "$json" ]]; then
  echo -e "${E_RED}Error:${E_RESET} Unexpected response from PhoneBridge provider:" >&2
  printf '%s\n' "$raw_output" >&2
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

use_color = sys.argv[1] == "1"
err_color = sys.argv[2] == "1"

RED = "\033[0;31m" if use_color else ""
GREEN = "\033[0;32m" if use_color else ""
YELLOW = "\033[1;33m" if use_color else ""
CYAN = "\033[0;36m" if use_color else ""
BOLD = "\033[1m" if use_color else ""
DIM = "\033[2m" if use_color else ""
RESET = "\033[0m" if use_color else ""
E_RED = "\033[0;31m" if err_color else ""
E_RESET = "\033[0m" if err_color else ""

try:
    data = json.load(sys.stdin)
except Exception as e:
    print(f"{E_RED}Error parsing JSON:{E_RESET} {e}", file=sys.stderr)
    sys.exit(1)

if isinstance(data, dict) and data.get("success") is False:
    err = data.get("error", "Unknown error")
    print(f"{E_RED}Error:{E_RESET} {err}", file=sys.stderr)
    sys.exit(1)

def yn(val):
    return f"{GREEN}YES{RESET}" if val else f"{RED}NO{RESET}"

authority = data.get("authority", "N/A")
bridge_enabled = yn(data.get("bridge_enabled"))
env_ready = yn(data.get("environment_ready"))
boot_enabled = yn(data.get("boot_enabled"))
remote_sms = f"{YELLOW}BLOCKED{RESET}" if data.get("interactive_sending") else f"{GREEN}ALLOWED{RESET}"
device_model = data.get("device_model", "Unknown")
android_rel = data.get("android_release", "?")

print(f"{BOLD}{CYAN}=== PhoneBridge Status ==={RESET}")
print(f"{BOLD}Authority         :{RESET} {authority}")
print(f"{BOLD}Bridge Enabled    :{RESET} {bridge_enabled}")
print(f"{BOLD}Environment Ready :{RESET} {env_ready}")
print(f"{BOLD}Init on Boot      :{RESET} {boot_enabled}")
print(f"{BOLD}Remote SMS Sending:{RESET} {remote_sms}")

termux_uid = data.get("termux_uid", -1)
termux_status = f"{GREEN}INSTALLED{RESET} {DIM}(UID {termux_uid}){RESET}" if data.get("termux_installed") else f"{RED}NOT INSTALLED{RESET}"
print(f"{BOLD}Termux            :{RESET} {termux_status}")
print(f"{BOLD}Device            :{RESET} {device_model} {DIM}(Android {android_rel}){RESET}")

ts = data.get("timestamp", 0)
if ts:
    dt = datetime.datetime.fromtimestamp(ts / 1000).strftime("%Y-%m-%d %H:%M:%S")
    print(f"{BOLD}Checked At        :{RESET} {DIM}{dt}{RESET}")

perms = data.get("permissions", {})
all_granted = perms.get("all_granted", False)
perms_label = f"{GREEN}ALL GRANTED{RESET}" if all_granted else f"{RED}MISSING PERMISSIONS{RESET}"
print("")
print(f"{BOLD}Permissions       :{RESET} {perms_label}")
for name, granted in perms.get("permissions", {}).items():
    short = name.rsplit(".", 1)[-1]
    state = f"{GREEN}GRANTED{RESET}" if granted else f"{RED}MISSING{RESET}"
    print(f"  {DIM}-{RESET} {short:<18} : {state}")
' "$COLOR" "$ERR_COLOR"
elif command -v jq >/dev/null 2>&1; then
  if printf '%s' "$json" | jq -e 'type == "object" and .success == false' >/dev/null 2>&1; then
    err_msg="$(printf '%s' "$json" | jq -r '.error // "Unknown error"')"
    echo -en "${E_RED}Error:${E_RESET} " >&2
    printf '%s\n' "$err_msg" >&2
    exit 1
  fi
  formatted="$(printf '%s' "$json" | jq -r --arg color "$COLOR" '
    (if $color == "1" then "\u001b[0;31m" else "" end) as $red |
    (if $color == "1" then "\u001b[0;32m" else "" end) as $green |
    (if $color == "1" then "\u001b[1;33m" else "" end) as $yellow |
    (if $color == "1" then "\u001b[0;36m" else "" end) as $cyan |
    (if $color == "1" then "\u001b[1m" else "" end) as $bold |
    (if $color == "1" then "\u001b[2m" else "" end) as $dim |
    (if $color == "1" then "\u001b[0m" else "" end) as $reset |
    "\($bold)\($cyan)=== PhoneBridge Status ===\($reset)",
    "\($bold)Authority         :\($reset) \(.authority // "N/A")",
    "\($bold)Bridge Enabled    :\($reset) \(if .bridge_enabled then "\($green)YES\($reset)" else "\($red)NO\($reset)" end)",
    "\($bold)Environment Ready :\($reset) \(if .environment_ready then "\($green)YES\($reset)" else "\($red)NO\($reset)" end)",
    "\($bold)Init on Boot      :\($reset) \(if .boot_enabled then "\($green)YES\($reset)" else "\($red)NO\($reset)" end)",
    "\($bold)Remote SMS Sending:\($reset) \(if .interactive_sending then "\($yellow)BLOCKED\($reset)" else "\($green)ALLOWED\($reset)" end)",
    "\($bold)Termux            :\($reset) \(if .termux_installed then "\($green)INSTALLED\($reset) \($dim)(UID \(.termux_uid))\($reset)" else "\($red)NOT INSTALLED\($reset)" end)",
    "\($bold)Device            :\($reset) \(.device_model // "Unknown") \($dim)(Android \(.android_release // "?"))\($reset)",
    "",
    "\($bold)Permissions       :\($reset) \(if .permissions.all_granted then "\($green)ALL GRANTED\($reset)" else "\($red)MISSING PERMISSIONS\($reset)" end)",
    (.permissions.permissions // {} | to_entries[] | "  \($dim)-\($reset) \(.key | split(".") | last): \(if .value then "\($green)GRANTED\($reset)" else "\($red)MISSING\($reset)" end)")
  ')"
  printf '%s\n' "$formatted"
else
  printf '%s\n' "$json"
fi
