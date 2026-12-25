#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
REQUEST_ID=""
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
  echo -e "${BOLD}${CYAN}Usage:${RESET} ./smsstatus.sh [options] [request_id]"
  echo -e ""
  echo -e "Check the sent/delivered status of an SMS submitted via PhoneBridge."
  echo -e ""
  echo -e "${BOLD}Options:${RESET}"
  echo -e "  ${GREEN}-r, --id <request_id>${RESET}  Request ID returned by sendsms.sh"
  echo -e "  ${GREEN}-j, --json${RESET}             Print raw JSON response"
  echo -e "  ${GREEN}-h, --help${RESET}             Show this help message"
  echo -e ""
  echo -e "${BOLD}Examples:${RESET}"
  echo -e "  ${DIM}./smsstatus.sh sms_1735050000123_1${RESET}"
  echo -e "  ${DIM}./smsstatus.sh${RESET}"
}

POSITIONAL=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -r|--id)
      [[ $# -ge 2 ]] || { echo -e "${E_RED}Error:${E_RESET} Missing value for $1" >&2; exit 1; }
      REQUEST_ID="$2"
      shift 2
      ;;
    -j|--json)
      RAW_JSON=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      while [[ $# -gt 0 ]]; do
        POSITIONAL+=("$1")
        shift
      done
      ;;
    -*)
      echo -e "${E_RED}Error:${E_RESET} Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
    *)
      POSITIONAL+=("$1")
      shift
      ;;
  esac
done

if [[ -z "$REQUEST_ID" && "${#POSITIONAL[@]}" -ge 1 ]]; then
  REQUEST_ID="${POSITIONAL[0]}"
fi

if [[ "${#POSITIONAL[@]}" -gt 1 ]]; then
  echo -e "${E_RED}Error:${E_RESET} Too many positional arguments." >&2
  usage >&2
  exit 1
fi

if [[ -z "$REQUEST_ID" ]]; then
  if ! read -r -p "$(echo -e "${CYAN}Enter SMS request ID:${RESET} ")" REQUEST_ID; then
    echo -e "" >&2
    echo -e "${E_RED}Error:${E_RESET} No request ID provided." >&2
    exit 1
  fi
fi

if [[ -z "$REQUEST_ID" ]]; then
  echo -e "${E_RED}Error:${E_RESET} Request ID cannot be empty." >&2
  exit 1
fi

shell_quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

call_provider() {
  local method="$1"
  local arg="$2"
  local cmd="content call --uri content://${AUTHORITY} --method $(shell_quote "$method") --arg $(shell_quote "$arg")"
  if [[ "$(id -u)" -eq 0 ]]; then
    content call --uri "content://${AUTHORITY}" --method "$method" --arg "$arg" 2>&1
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

raw_output="$(call_provider "sms_send_status" "$REQUEST_ID")" || {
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

def fmt_ts(ts):
    return datetime.datetime.fromtimestamp(ts / 1000).strftime("%Y-%m-%d %H:%M:%S") if ts else "N/A"

status_colors = {
    "DELIVERED": f"{BOLD}{GREEN}",
    "SENT": GREEN,
    "SUBMITTED": YELLOW,
    "FAILED": f"{BOLD}{RED}",
    "DELIVERY_FAILED": f"{BOLD}{RED}",
}

req_id = data.get("request_id", "N/A")
number = data.get("number", "N/A")
status = str(data.get("status", "unknown")).upper()
s_color = status_colors.get(status, "")
ts = data.get("timestamp")
last_updated = data.get("last_updated")
err_msg = data.get("error")

print(f"{BOLD}{CYAN}=== SMS Send Status ==={RESET}")
print(f"{BOLD}Request ID   :{RESET} {CYAN}{req_id}{RESET}")
print(f"{BOLD}Recipient    :{RESET} {number}")
print(f"{BOLD}Status       :{RESET} {s_color}{status}{RESET}")
if ts:
    print(f"{BOLD}Submitted At :{RESET} {DIM}{fmt_ts(ts)}{RESET}")
if last_updated:
    print(f"{BOLD}Last Updated :{RESET} {DIM}{fmt_ts(last_updated)}{RESET}")
if err_msg:
    print(f"{BOLD}{RED}Error        :{RESET} {err_msg}")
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
    ((.status // "unknown") | ascii_upcase) as $st |
    (if $st == "DELIVERED" then "\($bold)\($green)"
     elif $st == "SENT" then $green
     elif $st == "SUBMITTED" then $yellow
     elif $st == "FAILED" or $st == "DELIVERY_FAILED" then "\($bold)\($red)"
     else "" end) as $sc |
    "\($bold)\($cyan)=== SMS Send Status ===\($reset)",
    "\($bold)Request ID   :\($reset) \($cyan)\(.request_id // "N/A")\($reset)",
    "\($bold)Recipient    :\($reset) \(.number // "N/A")",
    "\($bold)Status       :\($reset) \($sc)\($st)\($reset)",
    (if (.timestamp // 0) > 0 then "\($bold)Submitted At :\($reset) \($dim)\(((.timestamp / 1000) | floor | strflocaltime("%Y-%m-%d %H:%M:%S")))\($reset)" else empty end),
    (if (.last_updated // 0) > 0 then "\($bold)Last Updated :\($reset) \($dim)\(((.last_updated / 1000) | floor | strflocaltime("%Y-%m-%d %H:%M:%S")))\($reset)" else empty end),
    (if .error then "\($bold)\($red)Error        :\($reset) \(.error)" else empty end)
  ')"
  printf '%s\n' "$formatted"
else
  printf '%s\n' "$json"
fi
