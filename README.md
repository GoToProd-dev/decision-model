# decision-model

An agent skill for **SubQ Snap**, SubQ's Decision model (`subq-snap-1.2`), called through SubQ's Decisions API (`POST /v1/systemone`).

It covers SubQ Snap only. It does not cover SubQ's text models (Savant and others) or any OpenAI-compatible chat endpoint. Snap writes no text: it reads a state (text, JSON, a document's extracted text, plus up to 4 images) and returns typed answers with probabilities:

- **noul**: a yes/no probability
- **choice**: one of 2–255 named options, with a probability for each
- **score**: a place on 2–10 ordered levels

Agents use it for cheap typed judgments: classifying, gating, ranking, checking a claim against a source, and pre-screening screenshots.

## Install

The skill is in `skills/decision-model/`. Its scripts need only `bash`, `curl`, `jq` and `base64`.

**Claude Code** (as a plugin, from this repo's marketplace):

```sh
/plugin marketplace add gotoprod-dev/decision-model
/plugin install decision-model@gotoprod-dev
```

**Codex** (with the built-in skill installer, or by copying the folder):

```sh
$skill-installer install https://github.com/gotoprod-dev/decision-model/tree/main/skills/decision-model
# or
git clone https://github.com/gotoprod-dev/decision-model.git /tmp/decision-model
cp -r /tmp/decision-model/skills/decision-model ~/.codex/skills/
```

**Any agent the [`skills` CLI](https://skills.sh) supports** (Claude Code, Codex, Cursor, and others):

```sh
npx skills add gotoprod-dev/decision-model
```

**Manually:** copy `skills/decision-model/` into your agent's skills directory, for example `~/.claude/skills/decision-model` or `.claude/skills/decision-model` in a project.

## API key

The skill doesn't say where your key is stored. The scripts read it from the environment:

- `SUBQ_DECISION_MODEL_API_KEY` (preferred), or
- `SUBQ_API_KEY`

Load it however you keep secrets: a shell export, a `.env` file, 1Password, Infisical, Vault, and so on. The scripts send the key only in an `Authorization` header read from a private temp file, and never put it in a URL or a command-line argument.

```sh
export SUBQ_API_KEY=sk-...
skills/decision-model/scripts/ask-yesno.sh --state "Short of breath since breakfast." --answer \
  --true "Breathing trouble" "Should a nurse see this today?"
```

`--dry-run` prints the request body without sending it, so it needs no key.

## Contents

| Path | What |
| --- | --- |
| `skills/decision-model/SKILL.md` | The skill the agent reads |
| `skills/decision-model/scripts/` | `ask-yesno.sh`, `ask-choice.sh`, `ask-score.sh`, `ask-many.sh`, `decide.sh`, `list-models.sh` (each has `--help`) |
| `skills/decision-model/references/` | API contract, question writing, use cases, models, limits, pricing and data retention |
| `tests/` | Hermetic tests against a stub API on 127.0.0.1 (no real key or network) |
| `.claude-plugin/` | Claude Code plugin and marketplace manifests |

Optional settings: `SUBQ_MODEL` (default `subq-snap-1.2`), `SUBQ_BASE_URL`, `SUBQ_MAX_RETRIES`, `SUBQ_TIMEOUT`.

## Tests

```sh
npm test   # Node >= 22.18; the shellcheck test is skipped if shellcheck isn't installed
```

## License

[MIT](LICENSE)
