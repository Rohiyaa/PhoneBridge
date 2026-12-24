#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
REQUEST_ID=""
RAW_JSON=0

usage() {
  cat <<'EOF'
Usage: ./smsstatus.sh [options] [request_id]

Check the sent/delivered status of an SMS submitted via PhoneBridge.

Options:
  -r, --id <request_id>  Request ID returned by sendsms.sh
  -j, --json             Print raw JSON response
  -h, --help             Show this help message

Examples:
  ./smsstatus.sh sms_1735050000123_1
  ./smsstatus.sh
EOF
}

POSITIONAL=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -r|--id)
      [[ $# -ge 2 ]] || { echo "Error: Missing value for $1" >&2; exit 1; }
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

if [[ -z "$REQUEST_ID" && "${#POSITIONAL[@]}" -ge 1 ]]; then
  REQUEST_ID="${POSITIONAL[0]}"
fi

if [[ "${#POSITIONAL[@]}" -gt 1 ]]; then
  echo "Error: Too many positional arguments." >&2
  usage >&2
  exit 1
fi

if [[ -z "$REQUEST_ID" ]]; then
  if ! read -r -p "Enter SMS request ID: " REQUEST_ID; then
    echo "" >&2
    echo "Error: No request ID provided." >&2
    exit 1
  fi
fi

if [[ -z "$REQUEST_ID" ]]; then
  echo "Error: Request ID cannot be empty." >&2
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

def fmt_ts(ts):
    return datetime.datetime.fromtimestamp(ts / 1000).strftime("%Y-%m-%d %H:%M:%S") if ts else "N/A"

req_id = data.get("request_id", "N/A")
number = data.get("number", "N/A")
status = str(data.get("status", "unknown")).upper()
ts = data.get("timestamp")
last_updated = data.get("last_updated")
err_msg = data.get("error")

print("=== SMS Send Status ===")
print(f"Request ID   : {req_id}")
print(f"Recipient    : {number}")
print(f"Status       : {status}")
if ts:
    print(f"Submitted At : {fmt_ts(ts)}")
if last_updated:
    print(f"Last Updated : {fmt_ts(last_updated)}")
if err_msg:
    print(f"Error        : {err_msg}")
'
elif command -v jq >/dev/null 2>&1; then
  if printf '%s' "$json" | jq -e 'type == "object" and .success == false' >/dev/null 2>&1; then
    echo "Error: $(printf '%s' "$json" | jq -r '.error // "Unknown error"')" >&2
    exit 1
  fi
  printf '%s' "$json" | jq -r '
    "=== SMS Send Status ===",
    "Request ID   : \(.request_id // "N/A")",
    "Recipient    : \(.number // "N/A")",
    "Status       : \((.status // "unknown") | ascii_upcase)",
    (if (.timestamp // 0) > 0 then "Submitted At : \(((.timestamp / 1000) | floor | strflocaltime("%Y-%m-%d %H:%M:%S")))" else empty end),
    (if (.last_updated // 0) > 0 then "Last Updated : \(((.last_updated / 1000) | floor | strflocaltime("%Y-%m-%d %H:%M:%S")))" else empty end),
    (if .error then "Error        : \(.error)" else empty end)
  '
else
  printf '%s\n' "$json"
fi
