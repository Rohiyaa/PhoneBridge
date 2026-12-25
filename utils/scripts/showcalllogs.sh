#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
LIMIT=20
OFFSET=0
TYPE="all"
RAW_JSON=0

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  COLOR=1
  RED='\033[0;31m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  MAGENTA='\033[0;35m'
  CYAN='\033[0;36m'
  BOLD='\033[1m'
  DIM='\033[2m'
  RESET='\033[0m'
else
  COLOR=0
  RED=''; GREEN=''; YELLOW=''; MAGENTA=''; CYAN=''; BOLD=''; DIM=''; RESET=''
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
  echo -e "${BOLD}${CYAN}Usage:${RESET} ./showcalllogs.sh [options]"
  echo -e ""
  echo -e "Display call logs via PhoneBridge in a user-friendly CLI format."
  echo -e ""
  echo -e "${BOLD}Options:${RESET}"
  echo -e "  ${GREEN}-n, --limit <N>${RESET}    Number of call logs to fetch (1-500, default: 20)"
  echo -e "  ${GREEN}-o, --offset <N>${RESET}   Number of call logs to skip (default: 0)"
  echo -e "  ${GREEN}-t, --type <type>${RESET}  Filter: all|incoming|outgoing|missed|voicemail|rejected|blocked (default: all)"
  echo -e "  ${GREEN}-j, --json${RESET}         Print raw JSON response"
  echo -e "  ${GREEN}-h, --help${RESET}         Show this help message"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--limit)
      [[ $# -ge 2 ]] || { echo -e "${E_RED}Error:${E_RESET} Missing value for $1" >&2; exit 1; }
      LIMIT="$2"
      shift 2
      ;;
    -o|--offset)
      [[ $# -ge 2 ]] || { echo -e "${E_RED}Error:${E_RESET} Missing value for $1" >&2; exit 1; }
      OFFSET="$2"
      shift 2
      ;;
    -t|--type)
      [[ $# -ge 2 ]] || { echo -e "${E_RED}Error:${E_RESET} Missing value for $1" >&2; exit 1; }
      TYPE="$2"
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
    *)
      echo -e "${E_RED}Error:${E_RESET} Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if ! [[ "$LIMIT" =~ ^[0-9]+$ ]] || [[ "$LIMIT" -lt 1 ]] || [[ "$LIMIT" -gt 500 ]]; then
  echo -e "${E_RED}Error:${E_RESET} --limit must be an integer between 1 and 500." >&2
  exit 1
fi

if ! [[ "$OFFSET" =~ ^[0-9]+$ ]]; then
  echo -e "${E_RED}Error:${E_RESET} --offset must be a non-negative integer." >&2
  exit 1
fi

case "$TYPE" in
  all|incoming|outgoing|missed|voicemail|rejected|blocked) ;;
  *)
    echo -e "${E_RED}Error:${E_RESET} Invalid --type '$TYPE'. Expected: all|incoming|outgoing|missed|voicemail|rejected|blocked" >&2
    exit 1
    ;;
esac

build_payload() {
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
print(json.dumps({"limit": int(sys.argv[1]), "offset": int(sys.argv[2]), "type": sys.argv[3]}), end="")
' "$LIMIT" "$OFFSET" "$TYPE"
  elif command -v jq >/dev/null 2>&1; then
    jq -nc --argjson limit "$LIMIT" --argjson offset "$OFFSET" --arg type "$TYPE" \
      '{limit: $limit, offset: $offset, type: $type}'
  else
    printf '{"limit":%d,"offset":%d,"type":"%s"}' "$LIMIT" "$OFFSET" "$TYPE"
  fi
}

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

payload="$(build_payload)"
raw_output="$(call_provider "calls_list" "$payload")" || {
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
MAGENTA = "\033[0;35m" if use_color else ""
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

if not isinstance(data, list) or not data:
    print(f"{YELLOW}No call logs found.{RESET}")
    sys.exit(0)

def fmt_duration(sec):
    sec = int(sec or 0)
    h, rem = divmod(sec, 3600)
    m, s = divmod(rem, 60)
    if h > 0:
        return f"{h}h {m:02d}m {s:02d}s"
    if m > 0:
        return f"{m}m {s:02d}s"
    return f"{s}s"

type_colors = {
    "INCOMING": GREEN,
    "OUTGOING": CYAN,
    "MISSED": f"{BOLD}{RED}",
    "VOICEMAIL": MAGENTA,
    "REJECTED": RED,
    "BLOCKED": RED,
}

print(f"{BOLD}{CYAN}=== Call Logs ({len(data)}) ==={RESET}")
print("")
for entry in data:
    call_id = entry.get("id", "?")
    call_type = str(entry.get("type", "unknown")).upper()
    t_color = type_colors.get(call_type, "")
    ts = entry.get("date", 0)
    date_str = datetime.datetime.fromtimestamp(ts / 1000).strftime("%Y-%m-%d %H:%M:%S") if ts else "Unknown time"
    number = entry.get("number") or "(unknown)"
    duration = fmt_duration(entry.get("duration", 0))
    print(f"{DIM}[#{call_id}]{RESET} {t_color}{call_type:<9}{RESET}  {DIM}{date_str}{RESET}")
    print(f"{BOLD}Number   :{RESET} {CYAN}{number}{RESET}")
    print(f"{BOLD}Duration :{RESET} {duration}")
    print(f"{DIM}----------------------------------------{RESET}")
' "$COLOR" "$ERR_COLOR"
elif command -v jq >/dev/null 2>&1; then
  if printf '%s' "$json" | jq -e 'type == "object" and .success == false' >/dev/null 2>&1; then
    err_msg="$(printf '%s' "$json" | jq -r '.error // "Unknown error"')"
    echo -en "${E_RED}Error:${E_RESET} " >&2
    printf '%s\n' "$err_msg" >&2
    exit 1
  fi
  count="$(printf '%s' "$json" | jq 'length')"
  if [[ "$count" -eq 0 ]]; then
    echo -e "${YELLOW}No call logs found.${RESET}"
    exit 0
  fi
  echo -e "${BOLD}${CYAN}=== Call Logs (${count}) ===${RESET}"
  echo -e ""
  printf '%s' "$json" | jq -r --arg color "$COLOR" '
    (if $color == "1" then "\u001b[0;31m" else "" end) as $red |
    (if $color == "1" then "\u001b[0;32m" else "" end) as $green |
    (if $color == "1" then "\u001b[0;35m" else "" end) as $magenta |
    (if $color == "1" then "\u001b[0;36m" else "" end) as $cyan |
    (if $color == "1" then "\u001b[1m" else "" end) as $bold |
    (if $color == "1" then "\u001b[2m" else "" end) as $dim |
    (if $color == "1" then "\u001b[0m" else "" end) as $reset |
    .[] |
    (if .type == "incoming" then $green
     elif .type == "outgoing" then $cyan
     elif .type == "missed" then "\($bold)\($red)"
     elif .type == "voicemail" then $magenta
     elif .type == "rejected" or .type == "blocked" then $red
     else "" end) as $tc |
    "\($dim)[#\(.id)]\($reset) \($tc)\(.type | ascii_upcase)\($reset)  \($dim)\(if (.date // 0) > 0 then ((.date / 1000) | floor | strflocaltime("%Y-%m-%d %H:%M:%S")) else "Unknown time" end)\($reset)\n" +
    "\($bold)Number   :\($reset) \($cyan)\(.number // "(unknown)")\($reset)\n" +
    "\($bold)Duration :\($reset) \(.duration // 0)s\n" +
    "\($dim)----------------------------------------\($reset)"'
else
  printf '%s\n' "$json"
fi
