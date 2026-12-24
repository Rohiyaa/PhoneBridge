#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
LIMIT=20
OFFSET=0
TYPE="all"
SEARCH=""
RAW_JSON=0

usage() {
  cat <<'EOF'
Usage: ./readsms.sh [options]

Read SMS messages via PhoneBridge in a user-friendly CLI format.

Options:
  -n, --limit <N>      Number of messages to fetch (1-500, default: 20)
  -o, --offset <N>     Number of messages to skip (default: 0)
  -t, --type <type>    Filter: all|inbox|sent|draft|outbox|failed|queued (default: all)
  -s, --search <text>  Filter messages matching text in body or address
  -j, --json           Print raw JSON response
  -h, --help           Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--limit)
      [[ $# -ge 2 ]] || { echo "Error: Missing value for $1" >&2; exit 1; }
      LIMIT="$2"
      shift 2
      ;;
    -o|--offset)
      [[ $# -ge 2 ]] || { echo "Error: Missing value for $1" >&2; exit 1; }
      OFFSET="$2"
      shift 2
      ;;
    -t|--type)
      [[ $# -ge 2 ]] || { echo "Error: Missing value for $1" >&2; exit 1; }
      TYPE="$2"
      shift 2
      ;;
    -s|--search)
      [[ $# -ge 2 ]] || { echo "Error: Missing value for $1" >&2; exit 1; }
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
      echo "Error: Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if ! [[ "$LIMIT" =~ ^[0-9]+$ ]] || [[ "$LIMIT" -lt 1 ]] || [[ "$LIMIT" -gt 500 ]]; then
  echo "Error: --limit must be an integer between 1 and 500." >&2
  exit 1
fi

if ! [[ "$OFFSET" =~ ^[0-9]+$ ]]; then
  echo "Error: --offset must be a non-negative integer." >&2
  exit 1
fi

case "$TYPE" in
  all|inbox|sent|draft|outbox|failed|queued) ;;
  *)
    echo "Error: Invalid --type '$TYPE'. Expected: all|inbox|sent|draft|outbox|failed|queued" >&2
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

if not isinstance(data, list) or not data:
    print("No SMS messages found.")
    sys.exit(0)

print(f"=== SMS Messages ({len(data)}) ===")
print("")
for msg in data:
    msg_id = msg.get("id", "?")
    msg_type = str(msg.get("type", "unknown")).upper()
    is_read = bool(msg.get("read", True))
    read_tag = "" if is_read else " [UNREAD]"
    ts = msg.get("date", 0)
    date_str = datetime.datetime.fromtimestamp(ts / 1000).strftime("%Y-%m-%d %H:%M:%S") if ts else "Unknown time"
    addr = msg.get("address") or "(unknown)"
    label = "From   " if msg_type == "INBOX" else ("To     " if msg_type in ("SENT", "OUTBOX", "DRAFT", "QUEUED", "FAILED") else "Address")
    body = msg.get("body") or ""
    print(f"[#{msg_id}] {msg_type}{read_tag}  {date_str}")
    print(f"{label}: {addr}")
    print("Message:")
    for line in body.splitlines() or [""]:
        print(f"  {line}")
    print("----------------------------------------")
'
elif command -v jq >/dev/null 2>&1; then
  if printf '%s' "$json" | jq -e 'type == "object" and .success == false' >/dev/null 2>&1; then
    echo "Error: $(printf '%s' "$json" | jq -r '.error // "Unknown error"')" >&2
    exit 1
  fi
  count="$(printf '%s' "$json" | jq 'length')"
  if [[ "$count" -eq 0 ]]; then
    echo "No SMS messages found."
    exit 0
  fi
  echo "=== SMS Messages (${count}) ==="
  echo ""
  printf '%s' "$json" | jq -r '.[] |
    "[#\(.id)] \(.type | ascii_upcase)\(if .read then "" else " [UNREAD]" end)  \(if (.date // 0) > 0 then ((.date / 1000) | floor | strflocaltime("%Y-%m-%d %H:%M:%S")) else "Unknown time" end)\n" +
    "\(if .type == "inbox" then "From   " else "To     " end): \(.address // "(unknown)")\n" +
    "Message: \(.body // "")\n" +
    "----------------------------------------"'
else
  printf '%s\n' "$json"
fi
