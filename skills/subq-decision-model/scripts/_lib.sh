# shellcheck shell=bash
# Sourced: the globals set here are read by the callers, and the help text keeps
# $SUBQ_MODEL literal on purpose.
# shellcheck disable=SC2034,SC2016
# Shared helpers for the SubQ Decisions scripts. Sourced, not executed.
# Depends only on bash, curl, jq, base64 (and coreutils: mktemp, wc, od, tr).
#
# Environment (the key is read from the first one set):
#   CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY  API key from the Claude Code plugin's
#                                      userConfig (set by hooks/subq-key-env.sh)
#   SUBQ_DECISION_MODEL_API_KEY        API key
#   SUBQ_API_KEY                       API key (fallback)
#   SUBQ_BASE_URL                default https://api.subq.ai/v1
#   SUBQ_MODEL                   default subq-snap-1.2
#   SUBQ_MAX_RETRIES             retries on 429/5xx, default 3
#   SUBQ_RETRY_BASE_SECONDS      backoff multiplier, default 1 (0 = no wait; tests)
#   SUBQ_TIMEOUT                 per-request seconds, default 120

SUBQ_BASE_URL="${SUBQ_BASE_URL:-https://api.subq.ai/v1}"
SUBQ_BASE_URL="${SUBQ_BASE_URL%/}"
SUBQ_MODEL="${SUBQ_MODEL:-subq-snap-1.2}"
SUBQ_MAX_RETRIES="${SUBQ_MAX_RETRIES:-3}"
SUBQ_RETRY_BASE_SECONDS="${SUBQ_RETRY_BASE_SECONDS:-1}"
SUBQ_TIMEOUT="${SUBQ_TIMEOUT:-120}"

# Documented limits (docs.subq.ai/markdown/endpoints/decisions-api.md).
SUBQ_MAX_IMAGES=4
SUBQ_MAX_IMAGE_BYTES=$((4 * 1024 * 1024))
SUBQ_MAX_IMAGES_TOTAL=$((8 * 1024 * 1024))
SUBQ_MAX_BODY_BYTES=$((13 * 1024 * 1024))

subq_die() { printf '%s: %s\n' "$(basename "$0")" "$*" >&2; exit "${SUBQ_EXIT:-2}"; }

subq_need_deps() {
  local d
  for d in curl jq base64; do
    command -v "$d" >/dev/null 2>&1 || SUBQ_EXIT=3 subq_die "missing dependency: $d"
  done
}

# Sets SUBQ_KEY_ (never printed).
subq_load_key() {
  SUBQ_KEY_="${CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY:-${SUBQ_DECISION_MODEL_API_KEY:-${SUBQ_API_KEY:-}}}"
  if [[ -z "$SUBQ_KEY_" ]]; then
    SUBQ_EXIT=3 subq_die "no API key: set SUBQ_DECISION_MODEL_API_KEY (or SUBQ_API_KEY), or the Claude Code plugin's SubQ API key option"
  fi
}

# One temp dir per process, removed on exit.
subq_tmpdir() {
  if [[ -z "${SUBQ_TMP_:-}" ]]; then
    SUBQ_TMP_="$(mktemp -d "${TMPDIR:-/tmp}/subq.XXXXXX")"
    chmod 700 "$SUBQ_TMP_"
    trap 'rm -rf "$SUBQ_TMP_"' EXIT
  fi
}

# subq_request METHOD PATH [BODY_FILE]
# Prints the response body on 2xx. On non-2xx prints "HTTP <status>" and the
# `detail` object (or raw body) to stderr and returns 1. Retries 429, 500, 502,
# 503, 504, 529 and network errors with exponential backoff + jitter. The docs
# say Decisions sends no Retry-After header; if one appears it is honoured.
subq_request() {
  local method="$1" path="$2" body="${3:-}"
  subq_need_deps
  subq_load_key
  subq_tmpdir
  if [[ -n "$body" ]]; then
    local size; size=$(wc -c <"$body" | tr -d ' ')
    (( size <= SUBQ_MAX_BODY_BYTES )) || subq_die "request body is ${size} bytes; the API limit is 13 MiB"
  fi
  local out="$SUBQ_TMP_/resp.json" hdr="$SUBQ_TMP_/resp.hdr" auth="$SUBQ_TMP_/auth.hdr"
  # Key goes in a 0600 header file inside the 0700 temp dir: never in argv or a URL.
  ( umask 077; printf 'Authorization: Bearer %s\n' "$SUBQ_KEY_" >"$auth" )
  local attempt=0 status rc wait ra
  while :; do
    local args=(-sS -X "$method" --max-time "$SUBQ_TIMEOUT" -o "$out" -D "$hdr" -w '%{http_code}'
      -H "@$auth"
      -H 'Accept: application/json')
    if [[ -n "$body" ]]; then
      args+=(-H 'Content-Type: application/json' --data-binary "@$body")
    fi
    rc=0
    status=$(curl "${args[@]}" "$SUBQ_BASE_URL$path") || rc=$?
    if (( rc != 0 )); then
      case "$rc" in
        5|6|7|28|35|52|55|56) status="000" ;;  # network: retryable
        *) printf '%s: curl failed (exit %d)\n' "$(basename "$0")" "$rc" >&2; return 1 ;;
      esac
    fi
    if [[ "$status" =~ ^2 ]]; then
      cat "$out"
      # $(...) strips a trailing newline, so a non-empty result means none.
      [[ -s "$out" && -n "$(tail -c1 "$out")" ]] && echo
      return 0
    fi
    case "$status" in
      000|429|500|502|503|504|529)
        if (( attempt < SUBQ_MAX_RETRIES )); then
          attempt=$((attempt + 1))
          ra=$(awk 'tolower($1)=="retry-after:"{gsub("\r","",$2); print $2}' "$hdr" 2>/dev/null | tail -1)
          if [[ "$ra" =~ ^[0-9]+$ ]]; then
            wait=$ra
          else
            wait=$(( SUBQ_RETRY_BASE_SECONDS * ((1 << attempt) + RANDOM % 3) ))
          fi
          printf '%s: HTTP %s, retry %d/%d in %ss\n' "$(basename "$0")" "$status" "$attempt" "$SUBQ_MAX_RETRIES" "$wait" >&2
          sleep "$wait"
          continue
        fi
        ;;
    esac
    if [[ "$status" == "000" ]]; then
      printf 'HTTP 000 (network error, curl exit %d)\n' "$rc" >&2
    else
      printf 'HTTP %s\n' "$status" >&2
      if [[ -s "$out" ]]; then
        jq -c '.detail // .' "$out" >&2 2>/dev/null || cat "$out" >&2
      fi
    fi
    return 1
  done
}

# subq_media_type FILE -> image/png|image/jpeg|image/webp from magic bytes.
subq_media_type() {
  local magic
  magic=$(od -An -tx1 -N12 "$1" | tr -d ' \n')
  case "$magic" in
    89504e470d0a1a0a*) echo image/png ;;
    ffd8ff*) echo image/jpeg ;;
    52494646????????57454250) echo image/webp ;;
    *) return 1 ;;
  esac
}

# subq_images_json OUT_FILE SRC... : writes a JSON array of
# {mediaType, base64} objects. SRC is a local path or an http(s) URL (the API
# takes no URLs, so URLs are downloaded locally first).
subq_images_json() {
  local outfile="$1"; shift
  subq_tmpdir
  (( $# <= SUBQ_MAX_IMAGES )) || subq_die "$# images given; the API accepts at most $SUBQ_MAX_IMAGES"
  local total=0 i=0 src f mt size parts=()
  for src in "$@"; do
    if [[ "$src" =~ ^https?:// ]]; then
      f="$SUBQ_TMP_/img$i"
      curl -sSfL --max-time 60 -o "$f" "$src" || subq_die "could not download image: $src"
    else
      f="$src"
      [[ -r "$f" ]] || subq_die "cannot read image: $f"
    fi
    mt=$(subq_media_type "$f") || subq_die "image $i ($src) is not PNG, JPEG or WebP"
    size=$(wc -c <"$f" | tr -d ' ')
    (( size <= SUBQ_MAX_IMAGE_BYTES )) || subq_die "image $i ($src) is $size bytes; limit is 4 MiB decoded"
    total=$((total + size))
    base64 <"$f" | tr -d '\n\r' >"$SUBQ_TMP_/b64_$i"
    jq -n --arg mt "$mt" --rawfile b "$SUBQ_TMP_/b64_$i" '{mediaType:$mt, base64:$b}' >"$SUBQ_TMP_/imgobj_$i"
    parts+=("$SUBQ_TMP_/imgobj_$i")
    i=$((i + 1))
  done
  (( total <= SUBQ_MAX_IMAGES_TOTAL )) || subq_die "images total $total bytes; limit is 8 MiB decoded"
  if (( ${#parts[@]} )); then
    jq -s '.' "${parts[@]}" >"$outfile"
  else
    echo '[]' >"$outfile"
  fi
}

# Common option parsing for the ask-* builders. Call subq_common_opt "$@";
# it sets SUBQ_SHIFT_ to how many args it consumed (0 if not a common option).
SUBQ_STATE_MODE_=""; SUBQ_STATE_VAL_=""; SUBQ_IMAGES_=(); SUBQ_DRY_RUN_=0; SUBQ_ANSWER_ONLY_=0
subq_common_opt() {
  SUBQ_SHIFT_=0
  case "$1" in
    --state)       [[ $# -ge 2 ]] || subq_die "$1 needs a value"; SUBQ_STATE_MODE_=text; SUBQ_STATE_VAL_="$2"; SUBQ_SHIFT_=2 ;;
    --state-file)  [[ $# -ge 2 ]] || subq_die "$1 needs a value"; SUBQ_STATE_MODE_="file"; SUBQ_STATE_VAL_="$2"; SUBQ_SHIFT_=2 ;;
    --state-json)  [[ $# -ge 2 ]] || subq_die "$1 needs a value"; SUBQ_STATE_MODE_=json; SUBQ_STATE_VAL_="$2"; SUBQ_SHIFT_=2 ;;
    --image)       [[ $# -ge 2 ]] || subq_die "$1 needs a value"; SUBQ_IMAGES_+=("$2"); SUBQ_SHIFT_=2 ;;
    --model)       [[ $# -ge 2 ]] || subq_die "$1 needs a value"; SUBQ_MODEL="$2"; SUBQ_SHIFT_=2 ;;
    --dry-run)     SUBQ_DRY_RUN_=1; SUBQ_SHIFT_=1 ;;
    --answer)      SUBQ_ANSWER_ONLY_=1; SUBQ_SHIFT_=1 ;;
  esac
}

SUBQ_COMMON_HELP='State (exactly one; "-" reads stdin for --state-file/--state-json):
  --state TEXT        state as a JSON string
  --state-file FILE   state = the file'"'"'s text (e.g. extracted document text)
  --state-json FILE   state = parsed JSON (object or array) from FILE
Other:
  --image SRC         attach an image (local PNG/JPEG/WebP path or http(s) URL,
                      downloaded and base64-encoded locally); repeat, max 4
  --model ID          default $SUBQ_MODEL or subq-snap-1.2
  --answer            print only .answers (not model/usage)
  --dry-run           print the request body (images elided) and do not send
Env: key from CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY, SUBQ_DECISION_MODEL_API_KEY
     or SUBQ_API_KEY (first set wins), SUBQ_BASE_URL,
     SUBQ_MAX_RETRIES (default 3), SUBQ_RETRY_BASE_SECONDS (default 1),
     SUBQ_TIMEOUT (default 120)'

# subq_send_questions QUESTIONS_JSON_FILE : builds {model,state,questions,images?}
# from the common options and POSTs it (or prints it on --dry-run).
subq_send_questions() {
  local qfile="$1"
  subq_need_deps
  subq_tmpdir
  local sfile="$SUBQ_TMP_/state.json" src
  case "$SUBQ_STATE_MODE_" in
    text) jq -n --arg s "$SUBQ_STATE_VAL_" '$s' >"$sfile" ;;
    # "-" reads the inherited fd 0: reopening /dev/stdin fails (ENXIO) on a socket.
    file) src="$SUBQ_STATE_VAL_"
          if [[ "$src" == - ]]; then jq -Rs '.' >"$sfile"
          else [[ -r "$src" ]] || subq_die "cannot read $src"; jq -Rs '.' <"$src" >"$sfile"; fi ;;
    json) src="$SUBQ_STATE_VAL_"
          if [[ "$src" == - ]]; then jq '.' >"$sfile" 2>/dev/null
          else jq '.' <"$src" >"$sfile" 2>/dev/null; fi \
            || subq_die "--state-json: $SUBQ_STATE_VAL_ is not valid JSON" ;;
    *) subq_die "give the state with --state, --state-file or --state-json" ;;
  esac
  local ifile="$SUBQ_TMP_/images.json"
  if (( ${#SUBQ_IMAGES_[@]} )); then
    subq_images_json "$ifile" "${SUBQ_IMAGES_[@]}"
  else
    echo '[]' >"$ifile"
  fi
  local body="$SUBQ_TMP_/body.json"
  jq -n --arg m "$SUBQ_MODEL" --slurpfile s "$sfile" --slurpfile q "$qfile" --slurpfile i "$ifile" \
    '{model:$m, state:$s[0], questions:$q[0]} + (if ($i[0]|length) > 0 then {images:$i[0]} else {} end)' >"$body"
  if (( SUBQ_DRY_RUN_ )); then
    jq 'if .images then .images |= map(.base64 = "<\(.base64|length) base64 chars>") else . end' "$body"
    return 0
  fi
  if (( SUBQ_ANSWER_ONLY_ )); then
    subq_request POST /systemone "$body" >"$SUBQ_TMP_/out.json" || return 1
    jq '.answers' "$SUBQ_TMP_/out.json"
  else
    subq_request POST /systemone "$body"
  fi
}
