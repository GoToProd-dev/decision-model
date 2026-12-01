# What the Decision API is for

Question phrasing is in `question-writing.md`; the request contract is in `decisions-api.md`.

## 1. Use cases the docs and product page give

| Use case | Example given | Source |
|---|---|---|
| Route, gate or rate | "route a ticket, gate an action, rate how urgent something is" | make-a-decision.md |
| Triage one message | Clinic patient chat: `escalate` noul (should a nurse see it), `queue` choice (which team owns it), `acuity` score (week / day / hour) | make-a-decision.md, index.md |
| Fact-check a claim against its source | Case-law claim vs the opinion text: `support` score (not / partly / fully), `omits_condition` noul | documents-and-images.md |
| Find the passage that backs an answer | `best_passage` choice over passage labels `P1`..`P6` plus `not_found` | documents-and-images.md |
| Trace where a wrong claim came from | `no_exceptions_source` choice: majority / party argument / dissent / headnote / not found | documents-and-images.md |
| Tag a record from its text | stated use for documents | documents-and-images.md |
| Check that photos match a description | "checking that a listing's photos match its description" | documents-and-images.md |
| Check that a screenshot shows a step is done | stated use for images | documents-and-images.md |
| Classify a photo for a ticket | Keyboard photo: `shows_keyboard` noul, `layout` choice, `wear` score | documents-and-images.md |
| Agent-step decisions | "routing, ranking, classifying and tool calls" in agentic workflows; "pick a tool, open a file, check a result", leaving "only the hard work to your LLM"; a long context (repo, data room, agent history) | subq.ai (marketing page) |

The docs' operating rule: "Keep your code in charge. Rules you can write down belong in code. Ask the model only for the judgment code can't make, then let code decide what happens next." (make-a-decision.md)

### When not to use it

Based on the docs:
- **You need generated text.** That means copy, a summary or a rationale. Snap returns only probabilities and `output_tokens` is always 0. The docs send text generation to Savant (make-a-decision.md, models.md).
- **The rule can be written in code.** Examples: a contrast ratio, overflow in px, an HTTP status, a schema check. Keep it in code (make-a-decision.md).
- **The question is broad or many-part.** Split it into narrow questions and combine the answers in code (make-a-decision.md).
- **The input is a file or a video.** Snap takes no files: extract the text, OCR scans. It takes no video: sample up to 4 frames (documents-and-images.md).
- **One call would exceed the image or context limits.** Split across requests (limits: decisions-api.md, models-limits-and-data.md).
- **A costly mistake or an uncertain answer.** Low `confidence`, a noul near 0.5 or a high-impact case goes to a person, because "outputs can vary between requests" (make-a-decision.md).
- **Long multi-step reasoning.** Our inference: the docs never describe Snap as reasoning. Savant is the model that "reasons before it answers".

## 2. Why a typed probability beats free text

- **Code can act on it.** `noul >= t` or `confidence < c` is a one-line branch in a script. Parsing an agent's prose verdict is not.
- **It flags its own uncertainty.** A noul near 0.5 or low `confidence` tells the script to escalate to a stricter check or a person. Free text sounds equally sure every time.
- **It is cheap and fast.** Output is free, input is priced per million tokens ([`models-limits-and-data.md`](models-limits-and-data.md#pricing-and-billing)), and "under a second for 100K tokens" (subq.ai). It can run on every item in a batch without spending an LLM turn on each.
- **It is order-robust.** Choice answers do not depend on option order (release notes, 1.2), which matters when comparing candidates.
- **It is testable.** Probabilities over fixtures give a regression signal in test-suite evals: run them against stubs in CI, against the real API only by hand.

## 3. Fit notes (our inference)

- **Images:** full-page screenshots are too tall. Send viewport-height tiles, downscaled to about 1.6 MP or less, within the image limits in `decisions-api.md`.
- **Data:** send trimmed fields, not whole records; inputs are retained (`models-limits-and-data.md` › Data retention).
- **Tests:** stub `/v1/systemone` on 127.0.0.1, and never call the real API or use real keys in automated tests.
- **Thresholds:** set them from labelled examples of your own task, not from the docs' starting points alone.
- **Model ID:** pin `subq-snap-1.2` and re-test thresholds on any model change (why: `models-limits-and-data.md`).
