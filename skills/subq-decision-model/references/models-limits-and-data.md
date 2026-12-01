# SubQ Snap: model, limits, data, billing, support

Scope: the Decision model only (`POST https://api.subq.ai/v1/systemone`). SubQ also serves SubQ Savant (`subq-savant-1.4`, early access, text generation on Chat Completions / Responses); nothing about it applies here. The request/response contract is in `decisions-api.md`.

Docs checked 2026-11-30. Re-check the source pages before relying on a number that matters.

## Model IDs and release stage

Source: https://docs.subq.ai/markdown/using-the-api/models.md, https://docs.subq.ai/llms.txt

| Field | Value |
|---|---|
| Model ID | `subq-snap-1.2` (case-sensitive) |
| Alias | `subq-snap-latest` (moves to the newest Snap when one is released) |
| Role | "The default Decision model for fast, structured decisions" |
| Release stage | No `Status:` line on the Models page (only Savant has one: Early access). `llms.txt`: "available to every account". subq.ai labels it "Decision Model – Available Now". Snap 1.1 was announced as "public preview" (2026-10-22); the docs do not name a stage for 1.2. |
| Endpoint | Decisions API only, `/v1/systemone`. Not OpenAI-compatible. |
| Modalities | Text in and out; image input only |
| Context window | 384K tokens (393,216). A request over the limit, or close to it, fails with `400`. Image tokens count toward it. (Decisions API reference, release notes) |
| Inputs | the request body and image limits are in [`decisions-api.md`](decisions-api.md) |

- Pin the versioned ID to stay on one version; the alias moves. The alias also matters for rate limits (see Limit pools below).
- `GET /v1/models` lists the IDs (response shape, and the observed fact that it answers without auth: [`decisions-api.md`](decisions-api.md#models)). Savant IDs are rejected by `/v1/systemone`.

### Deprecated / retired Snap IDs

| ID | Shutdown | Replacement |
|---|---|---|
| `subq-snap-1.1` | 2026-11-11 | `subq-snap-1.2` |
| `subq-snap-preview` | 2026-11-11 | `subq-snap-1.2` |

The release notes say both are retired and requests to them are routed to Snap 1.2. The Models page says a deprecated ID "works as before until its shutdown date". Do not use either.

## Pricing and billing

Source: https://docs.subq.ai/markdown/using-the-api/models.md, https://docs.subq.ai/markdown/endpoints/decisions-api.md, https://docs.subq.ai/markdown/using-the-api/savant-faq.md, https://docs.subq.ai/markdown/using-the-api/rate-limits.md

- Input: $0.04 per 1M tokens. Output: free. The response's `usage.output_tokens` is always `0`, so you pay only for `usage.input_tokens`.
- Images are billed as input tokens; the per-image range is in [`decisions-api.md`](decisions-api.md#images).
- A `429` is not charged. A `402` means the credits ran out.
- The FAQ is written for Savant, but these billing items describe the account, not the model: purchased credits don't expire (promotional/free credits can); receipts go to the org's billing email and can be downloaded from the Stripe portal via https://console.subq.ai/billing; balance and spend are on the console Overview page. "Pay-as-you-go, no subscription" is stated only for Savant. One API key works for both models.
- Worked cost, computed by us and not in the docs: 4 images at the top of the per-image range (about 1,600 tokens each) plus 2K tokens of text is about 8.4K tokens, or about $0.00034 per request.

## Rate limits

Source: https://docs.subq.ai/markdown/using-the-api/rate-limits.md

Default limits for `subq-snap-1.2`. Limits are counted per organization, across all its API keys. The console's Organization page (https://console.subq.ai) shows your org's actual limits.

| Limit | `subq-snap-1.2` |
|---|---|
| Requests / min | 1,200 |
| Tokens / min (input + output) | 6,000,000 |
| Input tokens / min | 6,000,000 |
| Output tokens / min | 6,000,000 |
| Concurrent requests | 100 |
| Concurrent input tokens | 6,000,000 |
| Limit pool | Separate |

How they combine:
- Every limit in the row is checked on each request. Going over any one of them refuses the request.
- Token limits are checked against an estimate when the request arrives and corrected to actual usage when it finishes. A large request can be refused before it runs.
- Concurrent requests = requests started and not finished. Concurrent input = the summed estimated input of those requests.

Limit pools:
- With a Separate pool the model has its own limits, matched on the exact model ID in the request.
- An alias such as `subq-snap-latest` does not use the separate limits of the model it points to. It counts in the shared pool unless the alias has limits of its own. (The docs give the rule with the Savant alias as the example; it applies to any alias.) Send `subq-snap-1.2` to get the limits above.

When you exceed a limit:
- HTTP `429` (body, headers and retry rules: [`decisions-api.md`](decisions-api.md#errors)). Per-minute limits reset at the start of each minute.
- For higher limits, contact support (or the "Increase rate limits or usage" option of the Contact Sales form on https://subq.ai) with your use case and expected volume. Requests are reviewed case by case.

## Data retention

Source: https://docs.subq.ai/markdown/using-the-api/data-retention.md, https://docs.subq.ai/markdown/endpoints/decisions-api.md, https://docs.subq.ai/markdown/using-the-api/savant-faq.md

- Decisions inputs and outputs, including images, are deleted within 60 days of processing.
- Longer holds: content flagged for a potential violation of the Terms or Usage Policy may be kept while SubQ investigates, and inputs/outputs may be kept longer when the law requires it.
- SubQ always keeps a record of the model, token counts, timing and any `metadata` tags, for billing and support. That record never includes prompts or completions.
- Zero data retention (ZDR): Decisions "works as usual. Nothing is stored." ZDR is per organization, on request and subject to approval, via the ZDR request form linked from the data-retention page. Turning it on does not remove data stored before it was enabled.
- To delete data before the 60 days are up, contact support.
- Training: SubQ does not use customer content to train or improve its models.
- DPA: https://subq.ai/data-processing-agreement is part of the Terms and applies automatically, including to self-serve accounts.
- Our inference: anything sent as `state` or as an image is kept up to 60 days unless the org has ZDR, so send only the fields the decision needs, and trim personal or contact data first.

## Release notes (Decision model only)

Source: https://docs.subq.ai/markdown/using-the-api/release-notes.md

- **2026-11-11 — SubQ Snap 1.2** (`subq-snap-1.2`, `subq-snap-latest`). It becomes the default Decision model.
  - Choice questions return identical decisions regardless of option ordering.
  - Higher accuracy on decision and long-context benchmarks.
  - Drop-in upgrade: context window (384K), image input, request format and pricing are identical to 1.1.
  - New `subq-snap-latest` alias.
  - `subq-snap-1.1` and `subq-snap-preview` are retired and routed to 1.2. **Test any thresholds you rely on, as decisions and probabilities may differ.**
- **2026-10-22 — SubQ Snap 1.1** (`subq-snap-1.1`). It became the default Decision model, in public preview, at $0.04 per 1M input tokens with free output. Snap Preview input dropped to the same price.
- **2026-10-02 — SubQ Snap Preview** (`subq-snap-preview`) launched on `/v1/systemone`: send a state and typed questions, get yes/no, choice and score decisions with probabilities.
- subq.ai news (not in the docs): SubQ Snap is also available on Baseten's model library.

## Support

Source: https://docs.subq.ai/markdown/using-the-api/support.md

- Email support@subq.ai, or use the chat button (bottom-right) in https://console.subq.ai.
- Covers: API/product errors and unexpected output, billing (credits, invoices, `402`), data deletion and privacy, ZDR, security reports.
- For an API error, include:
  - the `x-request-id` response header
  - the endpoint and model
  - the status code and error body
  - roughly when it happened
- Never send your API key.
- Browser playground for Snap decisions: https://playground.subq.ai.
- Enterprise pricing, contracts, private/VPC deployment: the Contact Sales form on https://subq.ai.
