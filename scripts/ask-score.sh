#!/usr/bin/env bash
# Ask one score question over 2-10 ordered levels (lowest first).
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

usage() {
  cat <<EOF2
Usage: ask-score.sh (--state TEXT | --state-file FILE | --state-json FILE)
                    [--name KEY] [options] INSTRUCTIONS LEVEL LEVEL [LEVEL...]

Ask one score question. LEVELs are ordered labels, lowest first, 2-10 of them;
level i is index i (0-based). The answer is answers.<KEY>.score (probability-
weighted index, can fall between levels), .legend ({"0": LEVEL0, ...}),
.probabilities ({"0": p, ...}) and .confidence (0..1).
Read the label with: .legend[(.score|round|tostring)]

  --name KEY     answer key (default: answer; up to 100 chars)
$SUBQ_COMMON_HELP

Example:
  ask-score.sh --state "Fever and wheezing." --answer \\
    "How soon should someone respond?" "Within a week" "Within a day" "Within an hour"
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
(( ${#pos[@]} - 1 <= 10 )) || subq_die "at most 10 levels"

subq_tmpdir
printf '%s\0' "${pos[@]:1}" | jq -Rs --arg n "$name" --arg i "${pos[0]}" '
  split("\u0000") | map(select(length > 0))
  | {($n): {type:"score", instructions:$i, criteria: .}}' >"$SUBQ_TMP_/q.json"
subq_send_questions "$SUBQ_TMP_/q.json"
