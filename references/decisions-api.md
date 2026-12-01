# SubQ Decisions API (SubQ Snap): contract

Scope: the Decision model only (`POST /v1/systemone`, plus `GET /v1/models` to list IDs). This API is **not** OpenAI-compatible: it has its own body and its own `detail` error object.

Docs fetched 2026-11-30. All sources are Markdown pages under `https://docs.subq.ai/markdown/`.

## Endpoint and headers

Source: `endpoints/decisions-api.md`, `index.md`, `llms.txt`

| | |
|---|---|
| Method + URL | `POST https://api.subq.ai/v1/systemone` |
| Auth | `Authorization: Bearer <key>` (the 401 message also accepts an `X-API-Key: <key>` header) |
| Content type | `Content-Type: application/json` |
| Body limit | 13 MiB for the whole request body |
| Context | must fit the model's context window (size in [`models-limits-and-data.md`](models-limits-and-data.md#model-ids-and-release-stage)). A request over the limit, or close to it, returns `400` |
| Billing | input tokens only (prices in [`models-limits-and-data.md`](models-limits-and-data.md#pricing-and-billing)). `usage.output_tokens` is always `0` |

## Models

Source: `endpoints/models-api.md`

- `model` must be a Decision model ID. Which IDs exist, which are retired and why to pin the versioned one: [`models-limits-and-data.md`](models-limits-and-data.md#model-ids-and-release-stage). A key that cannot use a model gets `403`; a non-decision ID gets `422` (see Errors).
- `GET /v1/models` returns an OpenAI-style list: `{"object":"list","data":[{"id","name","object":"model","created":0,"owned_by":"subquadratic"}]}`. The docs say it lists only the models your key can call; what the live API did instead is under Observed behaviour.

## Request body

Source: `endpoints/decisions-api.md`

| Field | Type | Req | Limits / notes |
|---|---|---|---|
| `model` | string | yes | a Decision model ID. A missing `model` returns 422 `model: must have required property 'model'` |
| `state` | string \| object \| array | yes | the thing being judged. For a document, send its extracted text. Field names inside an object can be referenced in `instructions` |
| `questions` | object | yes | 1–128 named questions. Each key (up to 100 chars) becomes the key under `answers` |
| `questions.<name>.type` | `"noul"` \| `"choice"` \| `"score"` | yes | no other types exist |
| `questions.<name>.instructions` | string | yes | the question itself |
| `questions.<name>.criteria` | per type | noul: optional. choice, score: required | see below. The docs say criteria "can contain strings, objects, or arrays" |
| `images` | array | no | 0–4 `{mediaType, base64}` objects. See Images |

There are no sampling parameters (temperature, seed, and so on) and no streaming. Every question sees the whole `state` and every image. Ask related questions in one request so the state is sent (and billed) once.

## Question types

Source: `using-the-api/make-a-decision.md`, `endpoints/decisions-api.md`

### noul (yes/no gate)

- `criteria`: optional `{ "true": "...", "false": "..." }` describing each outcome. You may give either key, both, or neither.
- Answer: `{ "type": "noul", "noul": <0..1> }`. `noul` is P(yes). A noul answer has **no** `confidence` field. A value near 0.5 means the model is unsure.

```json
{"model":"subq-snap-1.2","state":"Asthma patient, short of breath since breakfast.",
 "questions":{"escalate":{"type":"noul","instructions":"Should a nurse see this today?"}}}
```
```json
{"model":"subq-snap-1.2","answers":{"escalate":{"type":"noul","noul":0.92}},"usage":{"input_tokens":477,"output_tokens":0}}
```

### choice (pick one named option)

- `criteria`: an object of 2–255 options `{ "<key>": "<description>" | null }`. A key with a `null` description is valid. Add an option such as `not_found` or `other` as an escape hatch.
- Answer: `{ "type":"choice", "choice":"<key>", "probabilities":{ "<key>": p, ... }, "confidence": c }`.
  - `probabilities` has one entry per option.
  - `confidence` runs from 0 to 1.
- Snap 1.2 is not sensitive to option order: the same options in a different order return the same decision.

```json
{"model":"subq-snap-1.2","state":"Need a refill of my inhaler.",
 "questions":{"queue":{"type":"choice","instructions":"Which team should own this chat?",
   "criteria":{"nurse_line":"Needs a nurse to assess symptoms today","pharmacy":"Refill or medication question only","front_desk":null}}}}
```
```json
{"answers":{"queue":{"type":"choice","choice":"nurse_line",
  "probabilities":{"nurse_line":1,"primary_care":0,"pharmacy":0,"front_desk":0},"confidence":1}}}
```
(The response is the doc's example for its 4-option request. It shows the shape only.)

### score (ordered levels)

- `criteria`: an **array** of 2–10 level labels, lowest first. An object returns 422 `criteria: must be array`.
- Answer: `{ "type":"score", "score": s, "legend": {"0": label0, ...}, "probabilities": {"0": p, ...}, "confidence": c }`.
  - `score` is the probability-weighted level index, so it can fall between levels.
  - To get the nearest label: `legend[(score|round|tostring)]`.

```json
{"model":"subq-snap-1.2","state":"Fever and wheezing.",
 "questions":{"acuity":{"type":"score","instructions":"How soon should someone respond?",
   "criteria":["Within a week","Within a day","Within an hour"]}}}
```
```json
{"answers":{"acuity":{"type":"score","score":1.86,
  "legend":{"0":"Within a week","1":"Within a day","2":"Within an hour"},
  "probabilities":{"0":0,"1":0.13,"2":0.87},"confidence":0.79}}}
```

### Multiple questions (batch)

Any mix of up to 128 questions can go in one `questions` object. Answers come back keyed by question name. The full doc example combines noul `escalate`, choice `queue` and score `acuity` in one request. To judge many *different* states, send one request per state. There is no multi-state batch endpoint.

## Response

Source: `endpoints/decisions-api.md`

```json
{"model":"subq-snap-1.2","answers":{"<name>":{"type":"noul|choice|score", ...}},"usage":{"input_tokens":477,"output_tokens":0}}
```

Reading probabilities, confidence and thresholds: `SKILL.md` › Reading answers, then `question-writing.md` › Thresholds. Retention of stored decisions and images: [`models-limits-and-data.md`](models-limits-and-data.md#data-retention).

## Documents

Source: `using-the-api/documents-and-images.md`

The API takes no files. Extract the document's text (run OCR on scanned PDFs first) and send it as `state`, or as a field of an object state, for example `{"claim": "...", "source": "..."}`. How to label passages and ask where: `question-writing.md` › Documents.

## Images

Source: `endpoints/decisions-api.md#images`, `using-the-api/documents-and-images.md`

- Send `"images": [{ "mediaType": "image/png" | "image/jpeg" | "image/webp", "base64": "<one-line base64>" }]`.
- Up to **4** images.
- Each image can be up to **4 MiB decoded**, with an **8 MiB decoded total**. The whole body can be up to 13 MiB.
- Send plain base64 only. A URL or a `data:` prefix is rejected, so download the file and encode it yourself.
- No GIF, no video. For video, sample up to 4 frames and send them as images.
- Cost: each image is about 66 to 1,600 input tokens, set by resolution rather than file size. Downscale anything above about 1.6 MP. Image tokens count toward the context window.
- Every image error is `422 validation_error`:
  - over 4 MiB: `images/0: image over 4 MiB`
  - wrong bytes for the type: `images/0: image bytes must match the PNG, JPEG, or WebP mediaType.`
  - also: a URL or `data:` prefix, a bad decode, more than 4 images, or more than 8 MiB in total
- cURL encoding: `openssl base64 -A -in f.jpg`, or `base64 < f | tr -d '\n'`.

## Errors

Source: `endpoints/decisions-api.md#errors`, `using-the-api/rate-limits.md`

Every error has the shape `{"detail":{"error_type":"<type>","message":"<text>"}}`. A validation `message` uses JSON paths, like `questions/<name>/criteria: ...`.

| Status | Meaning | error_type seen/documented |
|---|---|---|
| 400 | input over the token limit (or close to it), or a request the model rejects | (not given in the docs) |
| 401 | missing or invalid credentials | `authentication_error` |
| 402 | insufficient credits | (not given in the docs) |
| 403 | the key cannot use the requested model | (not given in the docs) |
| 422 | invalid request, invalid or oversized image, or a model that is not a decision model | `validation_error` |
| 429 | rate limit exceeded, or the model is busy | `rate_limit_error`, message "Rate limit exceeded. Retry after a short delay." |
| 503 | service temporarily unavailable | |
| 529 | overloaded | `overloaded_error`. Back off and retry |

Retry guidance:

- Retry `429` and `5xx` with exponential backoff and jitter. The API does **not** send `Retry-After` or `x-ratelimit-*` headers, so the client has to time its own retries. The scripts retry 429, 500, 502, 503, 504, 529 and network errors, and honour a `Retry-After` if one ever appears.
- Do not retry `400` or `422`. Fix the request first.
- A `429` means your org went over a limit or the model is busy; both return the same body. The limits, and why `subq-snap-latest` gets different ones: [`models-limits-and-data.md`](models-limits-and-data.md#rate-limits).

## Observed behaviour (verified 2026-11-30)

The error probes ran with no key or a fake key, so they had no billing effect. Paid calls are at the end of this list.

- **Validation runs before key verification** when the key looks like `sk-...`. A fake `sk-` key gets real `422` messages, and a valid body with that key gets `401 {"error_type":"authentication_error","message":"Missing or invalid API key."}`. A key without the `sk-` prefix, or no key at all, gets `401 "Missing API key. Provide it as `Authorization: Bearer sk-...` or the `X-API-Key` header."`, even when the key was sent.
- **`GET /v1/models` needs no auth.** It returned 200 with no key or a bad key. It listed `subq-snap-1.1`, `subq-snap-1.2`, `subq-snap-latest` and `subq-snap-preview`, and no Savant models. So it is not proof that a key is valid. `list-models.sh` still requires a key (exit 3 without one), like every script.
- **A Savant model on `/systemone`** returns 422 `Unknown model 'subq-savant-1.4'.` and not 403. An unknown ID returns the same message.
- **The body is not JSON:** 422 `Body is not valid JSON but content-type is set to 'application/json'`.
- **Missing `state`:** 422 `state: must have required property 'state'`.
- **`questions: {}`:** 422 `questions: must have at least 1 question`.
- **Question name of 101 chars:** 422 `questions: must NOT have more than 100 characters; ...`. A 100-char name is accepted.
- **`instructions` is required for every type.** Without it: `questions/q: must have required property 'instructions'; ... must match exactly one schema in oneOf`.
- **Messages for a bad type or a wrong choice/score shape are noisy**, because the schema is a `oneOf`. Look for the specific clause:
  - `criteria: must have at least 2 options`
  - `criteria: must have at most 10 score levels`
  - `criteria: must be array`
  - `must have required property 'criteria'`
  - An unknown `type` (for example `"bool"`) reads `type: must be equal to constant; ... must have required property 'criteria'`.
- **noul `criteria` with keys other than `true`/`false`** passed validation.
- **Unknown top-level fields** (for example `"foo": 1`) passed validation; they were not rejected.
- **Image errors seen:**
  - `data:` prefix: `images/0/base64: send plain base64, not a URL or data: URI`
  - bytes that don't match the type: `images/0: invalid image data.` This wording differs from the docs' "image bytes must match ...".
  - `image/gif`: `images/0/mediaType: must be equal to one of the allowed values`
  - Five images that were also invalid reported `images/0: invalid image data.` first, so the per-image check ran before the count check.
- **Response headers** include `server: subq`, `x-subq-relay-task-id` (useful for support), `x-subq-relay-region` and `x-subq-relay-upstream-time-ms`.
- Live paid calls verified 2026-11-30 for every script (noul, choice, score, a mixed 3-question `ask-many`, raw `decide.sh`, a 1440px PNG via `--image`); a 3-question request cost under 100 input tokens of state.
- A score whose probabilities split between distant levels returns `confidence: 0` (seen: `poor` 0.37 vs `excellent` 0.46, score 1.6). Read `score` as meaningless when confidence is that low; the weighted index lands between the two peaks.
- **TCP `Connection reset by peer`** (curl exit 35) hit one error probe and 2 of 7 back-to-back paid calls; each succeeded when re-sent, and the scripts retry it.
