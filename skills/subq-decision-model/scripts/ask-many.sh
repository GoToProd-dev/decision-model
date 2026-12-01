#!/usr/bin/env bash
# Ask several questions (1-128, any mix of noul/choice/score) about one state.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

usage() {
  cat <<EOF2
Usage: ask-many.sh (--state TEXT | --state-file FILE | --state-json FILE)
                   [options] QUESTIONS.json

Send one request with many named questions. QUESTIONS.json is the "questions"
object exactly as the API takes it (1-128 entries, names up to 100 chars):
  {"gate":  {"type":"noul","instructions":"...","criteria":{"true":"...","false":"..."}},
   "team":  {"type":"choice","instructions":"...","criteria":{"a":"desc","b":null}},
   "level": {"type":"score","instructions":"...","criteria":["low","mid","high"]}}
Use "-" to read QUESTIONS.json from stdin (then state cannot also be "-").
Answers come back under answers.<name>, one per question.
$SUBQ_COMMON_HELP
EOF2
}

qsrc=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    *) subq_common_opt "$@"
       if (( SUBQ_SHIFT_ )); then shift "$SUBQ_SHIFT_"
       elif [[ "$1" == -* && "$1" != - ]]; then subq_die "unknown option: $1 (see --help)"
       else [[ -z "$qsrc" ]] || subq_die "only one QUESTIONS.json allowed"; qsrc="$1"; shift; fi ;;
  esac
done
[[ -n "$qsrc" ]] || { usage >&2; exit 2; }

subq_tmpdir
if [[ "$qsrc" == - ]]; then
  [[ "$SUBQ_STATE_VAL_" != - ]] || subq_die "state and questions cannot both come from stdin"
  cat >"$SUBQ_TMP_/q.json"
else
  [[ -r "$qsrc" ]] || subq_die "cannot read $qsrc"
  cp "$qsrc" "$SUBQ_TMP_/q.json"
fi
n=$(jq -e 'if type == "object" then length else error("not an object") end' "$SUBQ_TMP_/q.json" 2>/dev/null) \
  || subq_die "QUESTIONS.json must be a JSON object of named questions"
(( n >= 1 && n <= 128 )) || subq_die "$n questions; the API takes 1-128"
subq_send_questions "$SUBQ_TMP_/q.json"
