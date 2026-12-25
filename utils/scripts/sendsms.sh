#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
NUMBER=""
MESSAGE=""
SUB_ID="-1"
ASSUME_YES=0
RAW_JSON=0
PROMPTED=0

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
  echo -e "${BOLD}${CYAN}Usage:${RESET} ./sendsms.sh [options] [number] [message]"
  echo -e ""
  echo -e "Send an SMS via PhoneBridge using arguments or interactive prompts."
  echo -e ""
  echo -e "${BOLD}Options:${RESET}"
  echo -e "  ${GREEN}-n, --number <phone>${RESET}    Recipient phone number (e.g. +919876543210)"
  echo -e "  ${GREEN}-m, --message <text>${RESET}    SMS message body"
  echo -e "      ${GREEN}--sub-id <id>${RESET}       Subscription ID for dual SIM (default: -1)"
  echo -e "  ${GREEN}-y, --yes${RESET}               Skip confirmation prompt"
  echo -e "  ${GREEN}-j, --json${RESET}              Print raw JSON response"
  echo -e "  ${GREEN}-h, --help${RESET}              Show this help message"
  echo -e ""
  echo -e "${BOLD}Examples:${RESET}"
  echo -e "  ${DIM}./sendsms.sh +919876543210 \"Hello from Termux\"${RESET}"
  echo -e "  ${DIM}./sendsms.sh -n +919876543210 -m \"Hello\" --sub-id 1${RESET}"
  echo -e "  ${DIM}./sendsms.sh${RESET}"
}

POSITIONAL=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--number)
      [[ $# -ge 2 ]] || { echo -e "${E_RED}Error:${E_RESET} Missing value for $1" >&2; exit 1; }
      NUMBER="$2"
      shift 2
      ;;
    -m|--message)
      [[ $# -ge 2 ]] || { echo -e "${E_RED}Error:${E_RESET} Missing value for $1" >&2; exit 1; }
      MESSAGE="$2"
      shift 2
      ;;
    --sub-id)
      [[ $# -ge 2 ]] || { echo -e "${E_RED}Error:${E_RESET} Missing value for $1" >&2; exit 1; }
      SUB_ID="$2"
      shift 2
      ;;
    -y|--yes)
      ASSUME_YES=1
      shift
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

if [[ -z "$NUMBER" && "${#POSITIONAL[@]}" -ge 1 ]]; then
  NUMBER="${POSITIONAL[0]}"
fi

if [[ -z "$MESSAGE" && "${#POSITIONAL[@]}" -ge 2 ]]; then
  MESSAGE="${POSITIONAL[1]}"
fi

if [[ "${#POSITIONAL[@]}" -gt 2 ]]; then
  echo -e "${E_RED}Error:${E_RESET} Too many positional arguments." >&2
  usage >&2
  exit 1
fi

if ! [[ "$SUB_ID" =~ ^-?[0-9]+$ ]]; then
  echo -e "${E_RED}Error:${E_RESET} --sub-id must be an integer." >&2
  exit 1
fi

if [[ -z "$NUMBER" ]]; then
  PROMPTED=1
  if ! read -r -p "$(echo -e "${CYAN}Enter recipient phone number:${RESET} ")" NUMBER; then
    echo -e "" >&2
    echo -e "${E_RED}Error:${E_RESET} No phone number provided." >&2
    exit 1
  fi
fi

if [[ -z "$MESSAGE" ]]; then
  PROMPTED=1
  if ! read -r -p "$(echo -e "${CYAN}Enter SMS message:${RESET} ")" MESSAGE; then
    echo -e "" >&2
    echo -e "${E_RED}Error:${E_RESET} No message provided." >&2
    exit 1
  fi
fi

if [[ -z "$NUMBER" || -z "$MESSAGE" ]]; then
  echo -e "${E_RED}Error:${E_RESET} Both phone number and message are required." >&2
  exit 1
fi

if [[ "$PROMPTED" -eq 1 && "$ASSUME_YES" -eq 0 ]]; then
  echo -e ""
  echo -en "${BOLD}Recipient :${RESET} "
  printf '%s\n' "$NUMBER"
  echo -en "${BOLD}Message   :${RESET} "
  printf '%s\n' "$MESSAGE"
  if [[ "$SUB_ID" -ge 0 ]]; then
    echo -e "${BOLD}SIM SubID :${RESET} ${SUB_ID}"
  fi
  read -r -p "$(echo -e "${YELLOW}Send this SMS? [y/N]:${RESET} ")" confirm
  case "$confirm" in
    y|Y|yes|YES) ;;
    *)
      echo -e "${YELLOW}Cancelled.${RESET}"
      exit 0
      ;;
  esac
fi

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
print(json.dumps({"number": sys.argv[1], "message": sys.argv[2], "sub_id": int(sys.argv[3])}), end="")
' "$NUMBER" "$MESSAGE" "$SUB_ID"
  elif command -v jq >/dev/null 2>&1; then
    jq -nc --arg number "$NUMBER" --arg message "$MESSAGE" --argjson sub_id "$SUB_ID" \
      '{number: $number, message: $message, sub_id: $sub_id}'
  else
    printf '{"number":"%s","message":"%s","sub_id":%d}' \
      "$(json_escape "$NUMBER")" "$(json_escape "$MESSAGE")" "$SUB_ID"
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
raw_output="$(call_provider "sms_send" "$payload")" || {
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

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$json" | python3 -c '
import json, sys

script_dir = sys.argv[1]
use_color = sys.argv[2] == "1"
err_color = sys.argv[3] == "1"

GREEN = "\033[0;32m" if use_color else ""
YELLOW = "\033[1;33m" if use_color else ""
CYAN = "\033[0;36m" if use_color else ""
BOLD = "\033[1m" if use_color else ""
RESET = "\033[0m" if use_color else ""
E_RED = "\033[0;31m" if err_color else ""
E_RESET = "\033[0m" if err_color else ""

try:
    data = json.load(sys.stdin)
except Exception as e:
    print(f"{E_RED}Error parsing JSON:{E_RESET} {e}", file=sys.stderr)
    sys.exit(1)

if not data.get("success"):
    err = data.get("error", "Failed to send SMS")
    print(f"{E_RED}Error:{E_RESET} {err}", file=sys.stderr)
    sys.exit(1)

req_id = data.get("request_id", "")
status = str(data.get("status", "submitted")).upper()
parts = data.get("parts", 1)
print(f"{BOLD}{GREEN}=== SMS Submitted ==={RESET}")
print(f"{BOLD}Status     :{RESET} {YELLOW}{status}{RESET}")
print(f"{BOLD}Request ID :{RESET} {CYAN}{req_id}{RESET}")
print(f"{BOLD}Parts      :{RESET} {parts}")
if req_id:
    print(f"{BOLD}Check with :{RESET} {CYAN}{script_dir}/smsstatus.sh {req_id}{RESET}")
' "$SCRIPT_DIR" "$COLOR" "$ERR_COLOR"
elif command -v jq >/dev/null 2>&1; then
  if printf '%s' "$json" | jq -e '.success != true' >/dev/null 2>&1; then
    err_msg="$(printf '%s' "$json" | jq -r '.error // "Failed to send SMS"')"
    echo -en "${E_RED}Error:${E_RESET} " >&2
    printf '%s\n' "$err_msg" >&2
    exit 1
  fi
  req_id="$(printf '%s' "$json" | jq -r '.request_id // ""')"
  status_val="$(printf '%s' "$json" | jq -r '(.status // "submitted") | ascii_upcase')"
  parts_val="$(printf '%s' "$json" | jq -r '.parts // 1')"
  echo -e "${BOLD}${GREEN}=== SMS Submitted ===${RESET}"
  echo -e "${BOLD}Status     :${RESET} ${YELLOW}${status_val}${RESET}"
  echo -e "${BOLD}Request ID :${RESET} ${CYAN}${req_id}${RESET}"
  echo -e "${BOLD}Parts      :${RESET} ${parts_val}"
  if [[ -n "$req_id" ]]; then
    echo -e "${BOLD}Check with :${RESET} ${CYAN}${SCRIPT_DIR}/smsstatus.sh ${req_id}${RESET}"
  fi
else
  printf '%s\n' "$json"
fi
