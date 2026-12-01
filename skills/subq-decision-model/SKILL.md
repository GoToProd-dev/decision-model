---
name: subq-decision-model
description: Decision model (SubQ Snap) via SubQ's Decisions API - typed yes/no, choice and score answers with probabilities over text, JSON, a document's text or up to 4 images. Use when an agent needs a cheap typed judgment instead of free text (classify, gate, rank, check a claim, pre-screen a screenshot), when a task names SubQ or its API key, or when a SubQ call fails.
---

# Decision model

SubQ Snap reads a **state** (a string, a JSON object/array, or a document's extracted text, plus up to 4 images) and answers named **questions** with typed results and probabilities. It writes no text, and its API is not OpenAI-compatible: call it through the scripts here.

## The key

The scripts read the key from the environment, first set wins: `CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY` (the Claude Code plugin's "SubQ API key" option: Claude Code keeps it in the system credential store, and the plugin's session-start hook exports it to Bash commands), then `SUBQ_DECISION_MODEL_API_KEY`, then `SUBQ_API_KEY`. They never put it in a URL or argument.

Exit 3 with "no API key" means none is set. In Claude Code with this plugin, ask the user to set it in `/plugin` > Installed > this plugin > **Configure options**, then start a new session. Elsewhere, where the key lives is up to the user (a shell export, a `.env` file, a secrets manager); ask them how to load it, then pass it for that command only, for example:

```sh
SUBQ_API_KEY="$(<command that prints the key>)" scripts/ask-yesno.sh ...
```

Never ask the user to paste the key into the chat, and never print it, echo a variable that holds it, write it to a file in the repo, or put it in a command the user can't see.

## What it provides

| Type | Ask | You get under `answers.<name>` |
| --- | --- | --- |
| `noul` | a yes/no gate, optional `criteria.true`/`criteria.false` | `noul`: P(yes), 0–1. No confidence field. |
| `choice` | pick one of 2–255 named options | `choice`, a probability per option, `confidence`. Option order doesn't matter. |
| `score` | place on 2–10 ordered levels, lowest first | `score` (weighted index, may fall between levels), `legend`, `probabilities`, `confidence`. Label: `.legend[(.score\|round\|tostring)]` |

- Batch every question about one state into one request (up to 128, mixed types): the state is sent and billed once.
- `instructions` is required on every question.
- Files, PDFs and video are not accepted: send a document's extracted text as the state, and a video as up to 4 frames. Image formats, sizes and token cost are in [decisions-api.md](references/decisions-api.md#images); context size and price in [models-limits-and-data.md](references/models-limits-and-data.md).

## How to use it

Scripts are in `scripts/` and need only bash, curl, jq and base64. Each has `--help`.

```sh
S=scripts   # relative to this skill's directory
$S/ask-yesno.sh --state "Short of breath since breakfast." --answer \
  --true "Breathing trouble" "Should a nurse see this today?"
$S/ask-choice.sh --state-file brief.txt --name trade "Which trade is this business?" \
  plumber electrician "hvac=heating and cooling" other
$S/ask-score.sh --image shot-390.png --state "Home page at 390px" \
  "How readable is the hero text?" unreadable poor fine excellent
$S/ask-many.sh --state-json record.json questions.json   # 1–128 named questions, one request
$S/decide.sh body.json                                  # raw escape hatch: any field the API takes
$S/list-models.sh --ids                                 # model IDs (needs the key, like every script)
```

- `--answer` (ask-* only) prints just `.answers`. `--dry-run` (ask-* and `decide.sh`) prints the body with images elided and sends nothing, so it needs no key.
- `--image` takes a local PNG/JPEG/WebP path or an http(s) URL (downloaded and base64-encoded locally, since the API takes no URLs). The scripts check image count, type and size before sending.
- The model defaults to `subq-snap-1.2` (`--model` or `SUBQ_MODEL` to change). Keep it pinned rather than `subq-snap-latest`; why is in [models-limits-and-data.md](references/models-limits-and-data.md#rate-limits).
- Exit codes: 1 = API error (stderr shows `HTTP <status>` and the `detail` object), 2 = bad usage or a failed local check, 3 = missing key or tool.
- 429, 500, 502, 503, 504, 529 and dropped connections are retried with jittered exponential backoff (`SUBQ_MAX_RETRIES`, default 3; `SUBQ_TIMEOUT`, default 120 s per request).

## Reading answers

- Outputs vary a little between identical requests. Set thresholds from labelled examples; the docs' starting points are `noul >= 0.5` and choice `confidence >= 0.6`.
- Route a `noul` near 0.5, low `confidence`, or any high-cost case to a person or a stricter check. A score with `confidence` near 0 has split between distant levels, and its `score` means nothing.
- Keep rules code can measure (contrast, status codes, word counts) in code. Ask Snap one judgment per question.

## When a call fails

- **400/422:** a bad body (400 also means the request is over or near the context limit). Read `detail.message` for the specific clause, fix the request and don't retry.
- **401:** missing or bad key. A key without the `sk-` prefix reads as "Missing API key".
- **402:** out of credits; stop and tell the user.
- **429/5xx after the scripts' retries:** see the limits in [models-limits-and-data.md](references/models-limits-and-data.md#rate-limits).

Every status and message seen: [decisions-api.md](references/decisions-api.md#errors).

## What it's for

Classification and routing, triage gates, ranking candidates, scoring against a rubric, fact-checking a claim against a source, and pre-screening screenshots. Treat its answers as evidence for code or a reviewer to act on, not as the final verdict on a costly decision. Use a text model for anything that must write text (copy, summaries, rationale).

## References

- [references/question-writing.md](references/question-writing.md): read before writing a new question's instructions, criteria or levels, asking about a document or images, or choosing a threshold.
- [references/decisions-api.md](references/decisions-api.md): read when writing a raw body for `decide.sh` or `ask-many.sh`, sending images, or decoding an error message; also holds behaviour observed on the live API.
- [references/use-cases.md](references/use-cases.md): read when deciding whether Snap fits a task, or wiring it into a pipeline step.
- [references/models-limits-and-data.md](references/models-limits-and-data.md): read for model IDs and retirements, prices, rate limits, data retention before sending personal data, or contacting support.
