#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

AUTHORITY="com.rsos.phonebridge"
LIMIT=20
OFFSET=0
TYPE="all"
RAW_JSON=0

usage() {
  cat <<'EOF'
Usage: ./showcalllogs.sh [options]

Display call logs via PhoneBridge in a user-friendly CLI format.

Options:
  -n, --limit <N>    Number of call logs to fetch (1-500, default: 20)
  -o, --offset <N>   Number of call logs to skip (default: 0)
  -t, --type <type>  Filter: all|incoming|outgoing|missed|voicemail|rejected|blocked (default: all)
  -j, --json         Print raw JSON response
  -h, --help         Show this help message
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
  all|incoming|outgoing|missed|voicemail|rejected|blocked) ;;
  *)
    echo "Error: Invalid --type '$TYPE'. Expected: all|incoming|outgoing|missed|voicemail|rejected|blocked" >&2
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
    print("No call logs found.")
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

print(f"=== Call Logs ({len(data)}) ===")
print("")
for entry in data:
    call_id = entry.get("id", "?")
    call_type = str(entry.get("type", "unknown")).upper()
    ts = entry.get("date", 0)
    date_str = datetime.datetime.fromtimestamp(ts / 1000).strftime("%Y-%m-%d %H:%M:%S") if ts else "Unknown time"
    number = entry.get("number") or "(unknown)"
    duration = fmt_duration(entry.get("duration", 0))
    print(f"[#{call_id}] {call_type:<9}  {date_str}")
    print(f"Number   : {number}")
    print(f"Duration : {duration}")
    print("----------------------------------------")
'
elif command -v jq >/dev/null 2>&1; then
  if printf '%s' "$json" | jq -e 'type == "object" and .success == false' >/dev/null 2>&1; then
    echo "Error: $(printf '%s' "$json" | jq -r '.error // "Unknown error"')" >&2
    exit 1
  fi
  count="$(printf '%s' "$json" | jq 'length')"
  if [[ "$count" -eq 0 ]]; then
    echo "No call logs found."
    exit 0
  fi
  echo "=== Call Logs (${count}) ==="
  echo ""
  printf '%s' "$json" | jq -r '.[] |
    "[#\(.id)] \(.type | ascii_upcase)  \(if (.date // 0) > 0 then ((.date / 1000) | floor | strflocaltime("%Y-%m-%d %H:%M:%S")) else "Unknown time" end)\n" +
    "Number   : \(.number // "(unknown)")\n" +
    "Duration : \(.duration // 0)s\n" +
    "----------------------------------------"'
else
  printf '%s\n' "$json"
fi
