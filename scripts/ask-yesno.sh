#!/usr/bin/env bash
# Ask one noul (yes/no) question. Answer: answers.<name>.noul = P(yes), 0..1.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

usage() {
  cat <<EOF2
Usage: ask-yesno.sh (--state TEXT | --state-file FILE | --state-json FILE)
                    [--true DESC] [--false DESC] [--name KEY] [options] INSTRUCTIONS

Ask one noul (yes/no gate). The answer is answers.<KEY>.noul, the probability
of yes from 0 to 1 (no "confidence" field on noul).

  INSTRUCTIONS   the question, e.g. "Should a nurse see this today?"
  --true DESC    optional criteria.true: what counts as yes
  --false DESC   optional criteria.false: what counts as no
  --name KEY     answer key (default: answer; up to 100 chars)
$SUBQ_COMMON_HELP

Example:
  ask-yesno.sh --state "Short of breath since breakfast." --answer \\
    --true "Breathing trouble" "Should a nurse see this today?"
EOF2
}

name=answer; t=""; f=""; has_t=0; has_f=0; instr=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --true)  [[ $# -ge 2 ]] || subq_die "--true needs a value"; t="$2"; has_t=1; shift 2 ;;
    --false) [[ $# -ge 2 ]] || subq_die "--false needs a value"; f="$2"; has_f=1; shift 2 ;;
    --name)  [[ $# -ge 2 ]] || subq_die "--name needs a value"; name="$2"; shift 2 ;;
    *) subq_common_opt "$@"
       if (( SUBQ_SHIFT_ )); then shift "$SUBQ_SHIFT_"
       elif [[ "$1" == -* && "$1" != - ]]; then subq_die "unknown option: $1 (see --help)"
       else [[ -z "$instr" ]] || subq_die "only one INSTRUCTIONS argument allowed"; instr="$1"; shift; fi ;;
  esac
done
[[ -n "$instr" ]] || { usage >&2; exit 2; }

subq_tmpdir
jq -n --arg n "$name" --arg i "$instr" --arg t "$t" --arg f "$f" \
  --argjson ht "$has_t" --argjson hf "$has_f" '
  {($n): ({type:"noul", instructions:$i}
    + (if $ht == 1 or $hf == 1 then
         {criteria: ((if $ht == 1 then {"true":$t} else {} end) + (if $hf == 1 then {"false":$f} else {} end))}
       else {} end))}' >"$SUBQ_TMP_/q.json"
subq_send_questions "$SUBQ_TMP_/q.json"
