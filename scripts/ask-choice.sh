#!/usr/bin/env bash
# Ask one choice question over 2-255 named options.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

usage() {
  cat <<EOF2
Usage: ask-choice.sh (--state TEXT | --state-file FILE | --state-json FILE)
                     [--name KEY] [options] INSTRUCTIONS OPTION...

Ask one choice question. OPTION is "key" (description null) or
"key=description" (split on the first "="). 2-255 options. The answer is
answers.<KEY>.choice (the chosen key), .probabilities (one per option, 0..1)
and .confidence (0..1).

  --name KEY     answer key (default: answer; up to 100 chars)
$SUBQ_COMMON_HELP

Example:
  ask-choice.sh --state "Need a refill of my inhaler." --answer \\
    "Which team should own this chat?" \\
    "nurse_line=Needs a nurse today" "pharmacy=Refill or medication question" front_desk
EOF2
}

name=answer; pos=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --name) [[ $# -ge 2 ]] || subq_die "--name needs a value"; name="$2"; shift 2 ;;
    --) shift; pos+=("$@"); break ;;
    *) subq_common_opt "$@"
       if (( SUBQ_SHIFT_ )); then shift "$SUBQ_SHIFT_"
       elif [[ "$1" == -* && "$1" != - ]]; then subq_die "unknown option: $1 (see --help)"
       else pos+=("$1"); shift; fi ;;
  esac
done
(( ${#pos[@]} >= 3 )) || { usage >&2; exit 2; }
(( ${#pos[@]} - 1 <= 255 )) || subq_die "at most 255 options"

subq_tmpdir
printf '%s\0' "${pos[@]:1}" | jq -Rs --arg n "$name" --arg i "${pos[0]}" '
  split("\u0000") | map(select(length > 0))
  | map(if test("=") then {key: (split("=")[0]), value: (.[(index("=") + 1):])}
        else {key: ., value: null} end)
  | {($n): {type:"choice", instructions:$i, criteria: from_entries}}' >"$SUBQ_TMP_/q.json"
subq_send_questions "$SUBQ_TMP_/q.json"
