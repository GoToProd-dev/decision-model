#!/usr/bin/env bash
# Raw SubQ Decisions call: POST a full JSON body to /v1/systemone.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

usage() {
  cat <<'EOF'
Usage: decide.sh [--image SRC]... [--model ID] [--dry-run] [BODY.json | -]

POST a complete Decisions request body ({model, state, questions, images?})
to $SUBQ_BASE_URL/systemone. This is the escape hatch: every field the API
accepts can be sent. Reads the body from BODY.json, or stdin if "-" or omitted.

  --image SRC   append an image (local PNG/JPEG/WebP path or http(s) URL,
                base64-encoded locally) to the body's "images"; repeat, max 4
  --model ID    set/override "model" (if the body has none, defaults to
                $SUBQ_MODEL or subq-snap-1.2)
  --dry-run     print the final body (base64 elided) and do not send

Prints the response JSON on stdout. On non-2xx prints "HTTP <status>" and the
"detail" object on stderr and exits 1. Retries 429/5xx with backoff.
Env: key from CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY, SUBQ_DECISION_MODEL_API_KEY
     or SUBQ_API_KEY (first set wins), SUBQ_BASE_URL,
     SUBQ_MODEL, SUBQ_MAX_RETRIES (3), SUBQ_RETRY_BASE_SECONDS (1),
     SUBQ_TIMEOUT (120)

Example:
  echo '{"state":"Short of breath since breakfast.","questions":{"escalate":
    {"type":"noul","instructions":"Should a nurse see this today?"}}}' | decide.sh
EOF
}

src="-"; model_override=""; images=(); dry=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --image) [[ $# -ge 2 ]] || subq_die "--image needs a value"; images+=("$2"); shift 2 ;;
    --model) [[ $# -ge 2 ]] || subq_die "--model needs a value"; model_override="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    -) src="-"; shift ;;
    -*) subq_die "unknown option: $1 (see --help)" ;;
    *) src="$1"; shift ;;
  esac
done

subq_need_deps
subq_tmpdir
body="$SUBQ_TMP_/body.json"
if [[ "$src" == "-" ]]; then
  [[ -t 0 ]] && subq_die "no body: pass BODY.json or pipe JSON on stdin (see --help)"
  cat >"$SUBQ_TMP_/in.json"
else
  [[ -r "$src" ]] || subq_die "cannot read $src"
  cp "$src" "$SUBQ_TMP_/in.json"
fi
jq -e 'type == "object"' "$SUBQ_TMP_/in.json" >/dev/null 2>&1 || subq_die "body is not a JSON object"

ifile="$SUBQ_TMP_/images.json"
if (( ${#images[@]} )); then
  subq_images_json "$ifile" "${images[@]}"
else
  echo '[]' >"$ifile"
fi
jq --arg mo "$model_override" --arg md "$SUBQ_MODEL" --slurpfile i "$ifile" '
  (if $mo != "" then .model = $mo elif (.model // "") == "" then .model = $md else . end)
  | if ($i[0] | length) > 0 then .images = ((.images // []) + $i[0]) else . end
' "$SUBQ_TMP_/in.json" >"$body"

n=$(jq '(.images // []) | length' "$body")
(( n <= SUBQ_MAX_IMAGES )) || subq_die "body has $n images; the API accepts at most $SUBQ_MAX_IMAGES"

if (( dry )); then
  jq 'if .images then .images |= map(.base64 = "<\(.base64|length) base64 chars>") else . end' "$body"
  exit 0
fi
subq_request POST /systemone "$body"
