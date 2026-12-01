# Writing Decision questions

What the SubQ docs say about phrasing questions for SubQ Snap (`subq-snap-1.2`), and how to act on the answers. Anything not stated in the docs is marked **(inference)**. Field shapes and limits (option and level counts, name length, image sizes) are in [`decisions-api.md`](decisions-api.md); what each type returns is in `SKILL.md`.

Sources: https://docs.subq.ai/markdown/using-the-api/make-a-decision.md (MD), https://docs.subq.ai/markdown/using-the-api/documents-and-images.md (DI), https://docs.subq.ai/markdown/endpoints/decisions-api.md (API), https://docs.subq.ai/markdown/using-the-api/release-notes.md (RN).

## Shape the request

- **One judgment per question.** Split a broad question into narrow ones. The docs' clinic example splits a triage into a gate (`escalate`), an owner (`queue`) and a deadline (`acuity`), then combines the answers in code. (MD)
- **Ask related questions together.** Questions about the same `state` go in one request, so the state is sent once. "Every question sees the note and every image." (MD, DI)
- **Send only what the decision needs.** Trim `state` to the relevant fields, and name the field an instruction is about. (MD) In the docs' document example, `state` is `{claim, source}` and the instructions name "the claim" and "the source". (DI)
- **Keep code in charge.** "Rules you can write down belong in code. Ask the model only for the judgment code can't make." (MD)
- **Question names are the answer keys.** Make them readable identifiers such as `omits_condition` or `best_passage`. (API)

## Phrase the instruction

The docs never give explicit style rules for `instructions`. These patterns come from their examples. **(inference from examples)**
- **Ask a direct question, not a command:** "Should a nurse see this chat before the patient books anything?", "Which team should own this chat?", "How soon should someone respond?". (MD)
- **Put the decision's context in the question.** "...before the patient books anything" says what the yes/no is for.
- **Make a noul's yes the thing you act on:** `escalate`, `omits_condition`, `shows_keyboard`. Then `noul >= threshold` triggers the action.
- **Score questions ask "how well / how soon / how worn"**, matching the ordered levels.

## Write criteria

### noul

- The docs' examples describe each side concretely: true = "Breathing trouble, chest pain, or a flare of a known condition", false = "Stable symptoms the patient can book for themselves". (MD) For images: true = "A keyboard is the main object", false = "No keyboard is visible". (DI)
- A noul can also go without criteria when the question is self-contained: `omits_condition`, "Does the claim leave out a condition or exception that the court's holding sets?" (DI)

### choice

- **Give descriptions where an option name alone is ambiguous.** The docs use `null` when the name says enough: `front_desk: null`, `P1`..`P6: null`, `not_a_keyboard: null`. (MD, DI)
- **Add an escape option** for "none of these". The docs use `not_found: "No passage states it"`, `not_found: "The source never says it"`, `not_a_keyboard`, and a catch-all queue `front_desk`. (DI, MD)
- **Name the traps as options.** `no_exceptions_source` lists `majority`, `party_argument` ("An argument the court describes and rejects"), `dissent`, and `headnote` ("The publisher's headnote, which is not law"). The model can then say where a misleading statement came from instead of being pushed to "majority". (DI) **(inference: the docs show this pattern but do not call it a rule)**
- **Option order does not matter** in Snap 1.2: "Choice questions now return identical decisions regardless of option ordering." (RN)

### score

- **List levels from lowest to highest.** The docs' examples all do: ["Within a week", "Within a day", "Within an hour"], ["Not supported", "Partly supported", "Fully supported"], ["Looks new", "Everyday wear", "Replace it"]. The `legend` maps index `"0"` to the first string. (MD, DI, API)
- **Use short, distinct level labels** that each describe an outcome. **(inference from examples)**

## Thresholds on probability and confidence

`SKILL.md` › Reading answers has the basics: outputs vary, the docs' starting cutoffs, and routing uncertain cases to a person. Beyond those:

- **Choose cutoffs from labelled cases.** Run the questions over cases you have already labelled and pick cutoffs from the results; the docs' cutoffs are illustrations, not recommendations. (MD)
- **Every gate needs a safe default** when confidence is low. In the docs' code, the uncertain branch always takes the conservative action. **(inference from examples)**
- **Re-test thresholds after any model change.** "Test any thresholds you rely on, as decisions and probabilities may differ." (RN) Pin `subq-snap-1.2` rather than `subq-snap-latest` so the model does not change under you. (models.md)
- **Combine answers in code.** For example, the gate overrides the router: `if (escalate.noul >= 0.5) owner = "nurse_line"`. (MD)

## Documents

(DI)
- Snap takes no files. Extract the document's text and send it as `state`, alone or as a field next to other data. Run OCR on scanned PDFs first.
- **Label the parts.** Mark pages, sections or passages in the text, like `[P2]` or `--- page 24 ---`, so options can name them.
- **Ask where.** A choice whose options are those labels returns a probability for each location. Add an option like `not_found` for when the document doesn't say.
- Good document questions, per the docs:
  - fact-check a claim against its source (`score` of support)
  - find the passage that backs an answer (`choice` over labels)
  - check a claim for missing conditions (`noul`)
  - tag a record from its text
- The whole request, image tokens included, must fit the context window ([`models-limits-and-data.md`](models-limits-and-data.md#model-ids-and-release-stage)); over or near it fails with `400`. (API)

## Images

(DI, API)
- Use images to judge what they show: photos matching a description, or a screenshot showing a step is done.
- **Keep the text in `state`.** In the keyboard example the note says what's wrong and "The photo carries the rest: which device, and what shape it is."
- Formats, size limits, token cost and the video workaround: [`decisions-api.md`](decisions-api.md#images). Downscale large screenshots first: resolution, not file size, sets the cost.
- Every question sees every image. If you need a per-image answer, either ask a choice whose options name the images, or send one image per request. **(inference)**
