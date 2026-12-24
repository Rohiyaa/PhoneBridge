#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
NUMBER=""
MESSAGE=""
SUB_ID="-1"
ASSUME_YES=0
RAW_JSON=0
PROMPTED=0

usage() {
  cat <<'EOF'
Usage: ./sendsms.sh [options] [number] [message]

Send an SMS via PhoneBridge using arguments or interactive prompts.

Options:
  -n, --number <phone>    Recipient phone number (e.g. +919876543210)
  -m, --message <text>    SMS message body
      --sub-id <id>       Subscription ID for dual SIM (default: -1)
  -y, --yes               Skip confirmation prompt
  -j, --json              Print raw JSON response
  -h, --help              Show this help message

Examples:
  ./sendsms.sh +919876543210 "Hello from Termux"
  ./sendsms.sh -n +919876543210 -m "Hello" --sub-id 1
  ./sendsms.sh
EOF
}

POSITIONAL=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--number)
      [[ $# -ge 2 ]] || { echo "Error: Missing value for $1" >&2; exit 1; }
      NUMBER="$2"
      shift 2
      ;;
    -m|--message)
      [[ $# -ge 2 ]] || { echo "Error: Missing value for $1" >&2; exit 1; }
      MESSAGE="$2"
      shift 2
      ;;
    --sub-id)
      [[ $# -ge 2 ]] || { echo "Error: Missing value for $1" >&2; exit 1; }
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
      echo "Error: Unknown option '$1'" >&2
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
  echo "Error: Too many positional arguments." >&2
  usage >&2
  exit 1
fi

if ! [[ "$SUB_ID" =~ ^-?[0-9]+$ ]]; then
  echo "Error: --sub-id must be an integer." >&2
  exit 1
fi

if [[ -z "$NUMBER" ]]; then
  PROMPTED=1
  if ! read -r -p "Enter recipient phone number: " NUMBER; then
    echo "" >&2
    echo "Error: No phone number provided." >&2
    exit 1
  fi
fi

if [[ -z "$MESSAGE" ]]; then
  PROMPTED=1
  if ! read -r -p "Enter SMS message: " MESSAGE; then
    echo "" >&2
    echo "Error: No message provided." >&2
    exit 1
  fi
fi

if [[ -z "$NUMBER" || -z "$MESSAGE" ]]; then
  echo "Error: Both phone number and message are required." >&2
  exit 1
fi

if [[ "$PROMPTED" -eq 1 && "$ASSUME_YES" -eq 0 ]]; then
  echo ""
  echo "Recipient : $NUMBER"
  echo "Message   : $MESSAGE"
  if [[ "$SUB_ID" -ge 0 ]]; then
    echo "SIM SubID : $SUB_ID"
  fi
  read -r -p "Send this SMS? [y/N]: " confirm
  case "$confirm" in
    y|Y|yes|YES) ;;
    *)
      echo "Cancelled."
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

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$json" | python3 -c '
import json, sys

try:
    data = json.load(sys.stdin)
except Exception as e:
    print(f"Error parsing JSON: {e}", file=sys.stderr)
    sys.exit(1)

if not data.get("success"):
    err = data.get("error", "Failed to send SMS")
    print(f"Error: {err}", file=sys.stderr)
    sys.exit(1)

req_id = data.get("request_id", "")
status = str(data.get("status", "submitted")).upper()
parts = data.get("parts", 1)
print("=== SMS Submitted ===")
print(f"Status     : {status}")
print(f"Request ID : {req_id}")
print(f"Parts      : {parts}")
if req_id:
    print(f"Check with : {sys.argv[1]}/smsstatus.sh {req_id}")
' "$SCRIPT_DIR"
elif command -v jq >/dev/null 2>&1; then
  if printf '%s' "$json" | jq -e '.success != true' >/dev/null 2>&1; then
    echo "Error: $(printf '%s' "$json" | jq -r '.error // "Failed to send SMS"')" >&2
    exit 1
  fi
  req_id="$(printf '%s' "$json" | jq -r '.request_id // ""')"
  echo "=== SMS Submitted ==="
  echo "Status     : $(printf '%s' "$json" | jq -r '(.status // "submitted") | ascii_upcase')"
  echo "Request ID : $req_id"
  echo "Parts      : $(printf '%s' "$json" | jq -r '.parts // 1')"
  if [[ -n "$req_id" ]]; then
    echo "Check with : ${SCRIPT_DIR}/smsstatus.sh ${req_id}"
  fi
else
  printf '%s\n' "$json"
fi
