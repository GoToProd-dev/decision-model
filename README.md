# subq-decision-model

An agent skill for **SubQ Snap**, SubQ's Decision model (`subq-snap-1.2`), called through SubQ's Decisions API (`POST /v1/systemone`).

It covers SubQ Snap only. It does not cover SubQ's text models (Savant and others) or any OpenAI-compatible chat endpoint. Snap writes no text: it reads a state (text, JSON, a document's extracted text, plus up to 4 images) and returns typed answers with probabilities:

- **noul**: a yes/no probability
- **choice**: one of 2–255 named options, with a probability for each
- **score**: a place on 2–10 ordered levels

Agents use it for cheap typed judgments: classifying, gating, ranking, checking a claim against a source, and pre-screening screenshots.

## Install

The skill is in `skills/subq-decision-model/`. Its scripts need only `bash`, `curl`, `jq` and `base64`.

**Claude Code** (as a plugin, from this repo's marketplace):

```sh
/plugin marketplace add GoToProd-dev/subq-decision-model
/plugin install subq-decision-model@gotoprod-dev
```

Claude Code asks for your SubQ API key when you enable the plugin (see [API key](#api-key)).

**Codex** (from this repo's plugin marketplace, with the built-in skill installer, or by copying the folder):

```sh
codex plugin marketplace add GoToProd-dev/subq-decision-model
# or
$skill-installer install https://github.com/GoToProd-dev/subq-decision-model/tree/main/skills/subq-decision-model
# or
git clone https://github.com/GoToProd-dev/subq-decision-model.git /tmp/subq-decision-model
mkdir -p ~/.agents/skills && cp -r /tmp/subq-decision-model/skills/subq-decision-model ~/.agents/skills/
```

After adding the marketplace, install **SubQ Snap Decision Model** from the GoToProd source in the plugin directory.

**Any agent the [`skills` CLI](https://skills.sh) supports** (Claude Code, Codex, Cursor, and others):

```sh
npx skills add GoToProd-dev/subq-decision-model
```

**Manually:** copy `skills/subq-decision-model/` into your agent's skills directory, for example `~/.claude/skills/subq-decision-model` or `.claude/skills/subq-decision-model` in a project.

## API key

The scripts read the key from the environment, first set wins:

1. `CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY`: set for you by the Claude Code plugin
2. `SUBQ_DECISION_MODEL_API_KEY`
3. `SUBQ_API_KEY`

**Claude Code plugin:** Claude Code asks for the key when you enable the plugin, masks it, and keeps it in your system's secure credential store rather than `settings.json`. To set or change it later, open `/plugin`, select the plugin on the **Installed** tab and choose **Configure options**. Claude Code passes plugin options only to hooks, not to the Bash commands that run the skill's scripts, so the plugin's `SessionStart` hook (`hooks/subq-key-env.sh`) copies the key into the session's `CLAUDE_ENV_FILE`, which Claude Code loads before each Bash command. The hook prints nothing, so the key never enters Claude's context, and the skill's text never contains it. A key set mid-session takes effect in the next session. You can leave the option empty and use one of the variables below instead.

**Codex, the `skills` CLI and manual installs:** set `SUBQ_DECISION_MODEL_API_KEY` or `SUBQ_API_KEY` however you keep secrets: a shell export, a `.env` file, 1Password, Infisical, Vault, and so on.

The scripts send the key only in an `Authorization` header read from a private temp file, and never put it in a URL or a command-line argument.

```sh
export SUBQ_API_KEY=sk-...
skills/subq-decision-model/scripts/ask-yesno.sh --state "Short of breath since breakfast." --answer \
  --true "Breathing trouble" "Should a nurse see this today?"
```

`--dry-run` prints the request body without sending it, so it needs no key.

## Contents

| Path | What |
| --- | --- |
| `skills/subq-decision-model/SKILL.md` | The skill the agent reads |
| `skills/subq-decision-model/scripts/` | `ask-yesno.sh`, `ask-choice.sh`, `ask-score.sh`, `ask-many.sh`, `decide.sh`, `list-models.sh` (each has `--help`) |
| `skills/subq-decision-model/references/` | API contract, question writing, use cases, models, limits, pricing and data retention |
| `tests/` | Hermetic tests against a stub API on 127.0.0.1 (no real key or network) |
| `.claude-plugin/` | Claude Code plugin and marketplace manifests (with the key option) |
| `hooks/subq-key-env.sh` | Claude Code `SessionStart` hook that hands the plugin's key option to the scripts |
| `.codex-plugin/`, `.agents/plugins/`, `assets/` | Codex plugin manifest, Codex marketplace and the plugin icon |

Optional settings: `SUBQ_MODEL` (default `subq-snap-1.2`), `SUBQ_BASE_URL`, `SUBQ_MAX_RETRIES`, `SUBQ_TIMEOUT`.

## Tests

```sh
npm test   # Node >= 22.18; the shellcheck test is skipped if shellcheck isn't installed
```

## License

[MIT](LICENSE)
