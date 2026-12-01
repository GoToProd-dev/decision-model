#!/usr/bin/env bash
# List the model IDs this API key can use (GET /v1/models).
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

usage() {
  cat <<'EOF2'
Usage: list-models.sh [--ids]

GET $SUBQ_BASE_URL/models: the models this key can call (OpenAI-style list:
{"object":"list","data":[{"id","name","object","created","owned_by"}]}).
Decision models are the subq-snap-* IDs (default subq-snap-1.2, alias
subq-snap-latest); subq-savant-* are text models and are rejected by
/systemone.

  --ids   print one model id per line instead of the JSON
Env: key from CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY, SUBQ_DECISION_MODEL_API_KEY
     or SUBQ_API_KEY (first set wins), SUBQ_BASE_URL
EOF2
}

ids=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --ids) ids=1; shift ;;
    *) subq_die "unknown argument: $1 (see --help)" ;;
  esac
done
subq_tmpdir
if (( ids )); then
  subq_request GET /models >"$SUBQ_TMP_/m.json"
  jq -r '.data[].id' "$SUBQ_TMP_/m.json"
else
  subq_request GET /models
fi
