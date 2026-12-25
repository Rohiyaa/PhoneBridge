#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
LIMIT=20
OFFSET=0
TYPE="all"
SEARCH=""
RAW_JSON=0

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  COLOR=1
  RED='\033[0;31m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  BLUE='\033[0;34m'
  CYAN='\033[0;36m'
  BOLD='\033[1m'
  DIM='\033[2m'
  RESET='\033[0m'
else
  COLOR=0
  RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; BOLD=''; DIM=''; RESET=''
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
  echo -e "${BOLD}${CYAN}Usage:${RESET} ./readsms.sh [options]"
  echo -e ""
  echo -e "Read SMS messages via PhoneBridge in a user-friendly CLI format."
  echo -e ""
  echo -e "${BOLD}Options:${RESET}"
  echo -e "  ${GREEN}-n, --limit <N>${RESET}      Number of messages to fetch (1-500, default: 20)"
  echo -e "  ${GREEN}-o, --offset <N>${RESET}     Number of messages to skip (default: 0)"
  echo -e "  ${GREEN}-t, --type <type>${RESET}    Filter: all|inbox|sent|draft|outbox|failed|queued (default: all)"
  echo -e "  ${GREEN}-s, --search <text>${RESET}  Filter messages matching text in body or address"
  echo -e "  ${GREEN}-j, --json${RESET}           Print raw JSON response"
  echo -e "  ${GREEN}-h, --help${RESET}           Show this help message"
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
    -s|--search)
      [[ $# -ge 2 ]] || { echo -e "${E_RED}Error:${E_RESET} Missing value for $1" >&2; exit 1; }
      SEARCH="$2"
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
  all|inbox|sent|draft|outbox|failed|queued) ;;
  *)
    echo -e "${E_RED}Error:${E_RESET} Invalid --type '$TYPE'. Expected: all|inbox|sent|draft|outbox|failed|queued" >&2
    exit 1
    ;;
esac

json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}

build_payload() {
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
payload = {"limit": int(sys.argv[1]), "offset": int(sys.argv[2]), "type": sys.argv[3]}
if sys.argv[4]:
    payload["search"] = sys.argv[4]
print(json.dumps(payload), end="")
' "$LIMIT" "$OFFSET" "$TYPE" "$SEARCH"
  elif command -v jq >/dev/null 2>&1; then
    if [[ -n "$SEARCH" ]]; then
      jq -nc --argjson limit "$LIMIT" --argjson offset "$OFFSET" --arg type "$TYPE" --arg search "$SEARCH" \
        '{limit: $limit, offset: $offset, type: $type, search: $search}'
    else
      jq -nc --argjson limit "$LIMIT" --argjson offset "$OFFSET" --arg type "$TYPE" \
        '{limit: $limit, offset: $offset, type: $type}'
    fi
  else
    if [[ -n "$SEARCH" ]]; then
      printf '{"limit":%d,"offset":%d,"type":"%s","search":"%s"}' \
        "$LIMIT" "$OFFSET" "$(json_escape "$TYPE")" "$(json_escape "$SEARCH")"
    else
      printf '{"limit":%d,"offset":%d,"type":"%s"}' \
        "$LIMIT" "$OFFSET" "$(json_escape "$TYPE")"
    fi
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
raw_output="$(call_provider "sms_list" "$payload")" || {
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
BLUE = "\033[0;34m" if use_color else ""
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
    print(f"{YELLOW}No SMS messages found.{RESET}")
    sys.exit(0)

type_colors = {
    "INBOX": GREEN,
    "SENT": CYAN,
    "DRAFT": YELLOW,
    "OUTBOX": BLUE,
    "QUEUED": BLUE,
    "FAILED": RED,
}

print(f"{BOLD}{CYAN}=== SMS Messages ({len(data)}) ==={RESET}")
print("")
for msg in data:
    msg_id = msg.get("id", "?")
    msg_type = str(msg.get("type", "unknown")).upper()
    t_color = type_colors.get(msg_type, "")
    is_read = bool(msg.get("read", True))
    read_tag = "" if is_read else f" {BOLD}{YELLOW}[UNREAD]{RESET}"
    ts = msg.get("date", 0)
    date_str = datetime.datetime.fromtimestamp(ts / 1000).strftime("%Y-%m-%d %H:%M:%S") if ts else "Unknown time"
    addr = msg.get("address") or "(unknown)"
    label = "From   " if msg_type == "INBOX" else ("To     " if msg_type in ("SENT", "OUTBOX", "DRAFT", "QUEUED", "FAILED") else "Address")
    body = msg.get("body") or ""
    print(f"{DIM}[#{msg_id}]{RESET} {t_color}{msg_type}{RESET}{read_tag}  {DIM}{date_str}{RESET}")
    print(f"{BOLD}{label}:{RESET} {CYAN}{addr}{RESET}")
    print(f"{BOLD}Message:{RESET}")
    for line in body.splitlines() or [""]:
        print(f"  {line}")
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
    echo -e "${YELLOW}No SMS messages found.${RESET}"
    exit 0
  fi
  echo -e "${BOLD}${CYAN}=== SMS Messages (${count}) ===${RESET}"
  echo -e ""
  printf '%s' "$json" | jq -r --arg color "$COLOR" '
    (if $color == "1" then "\u001b[0;31m" else "" end) as $red |
    (if $color == "1" then "\u001b[0;32m" else "" end) as $green |
    (if $color == "1" then "\u001b[1;33m" else "" end) as $yellow |
    (if $color == "1" then "\u001b[0;34m" else "" end) as $blue |
    (if $color == "1" then "\u001b[0;36m" else "" end) as $cyan |
    (if $color == "1" then "\u001b[1m" else "" end) as $bold |
    (if $color == "1" then "\u001b[2m" else "" end) as $dim |
    (if $color == "1" then "\u001b[0m" else "" end) as $reset |
    .[] |
    (if .type == "inbox" then $green
     elif .type == "sent" then $cyan
     elif .type == "draft" then $yellow
     elif .type == "outbox" or .type == "queued" then $blue
     elif .type == "failed" then $red
     else "" end) as $tc |
    "\($dim)[#\(.id)]\($reset) \($tc)\(.type | ascii_upcase)\($reset)\(if .read then "" else " \($bold)\($yellow)[UNREAD]\($reset)" end)  \($dim)\(if (.date // 0) > 0 then ((.date / 1000) | floor | strflocaltime("%Y-%m-%d %H:%M:%S")) else "Unknown time" end)\($reset)\n" +
    "\($bold)\(if .type == "inbox" then "From   " else "To     " end):\($reset) \($cyan)\(.address // "(unknown)")\($reset)\n" +
    "\($bold)Message:\($reset) \(.body // "")\n" +
    "\($dim)----------------------------------------\($reset)"'
else
  printf '%s\n' "$json"
fi
