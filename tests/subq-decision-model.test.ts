// The subq-decision-model skill's bash cURL wrappers (skills/subq-decision-model/scripts/)
// against a stub SubQ Decisions API on 127.0.0.1: the bodies the ask-* builders send,
// the key kept out of argv and URLs, images, exit codes 1/2/3, and the retry policy;
// plus the Claude Code plugin's SessionStart hook that hands the userConfig key to them.
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const SCRIPTS = join(ROOT, "skills", "subq-decision-model", "scripts");
const HOOK = join(ROOT, "hooks", "subq-key-env.sh");
const KEY = "sk-test-decision-0123456789";
const has = (cmd: string) => spawnSync("sh", ["-c", `command -v ${cmd}`]).status === 0;
const skip = has("curl") && has("jq") && has("base64") ? false : "needs curl, jq and base64";

// A 1x1 PNG.
const PNG = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
  "base64",
);

const ANSWER = { model: "subq-snap-1.2", answers: { answer: { noul: 0.91 } }, usage: { input_tokens: 12 } };

type Reply = { status: number; body?: unknown; headers?: Record<string, string> };
type Seen = { method: string; url: string; authorization?: string; contentType?: string; body: any };
type T = { after: (fn: () => unknown) => void };

/** Stub Decisions API: answers from a queue (the last reply repeats), records every request. */
async function subqStub(t: T, script: Reply[] = [{ status: 200, body: ANSWER }]) {
  const queue = [...script];
  const seen: Seen[] = [];
  const server = createServer((req, res) => {
    let raw = "";
    req.on("data", (d) => (raw += d));
    req.on("end", () => {
      seen.push({
        method: req.method ?? "",
        url: req.url ?? "",
        authorization: req.headers.authorization,
        contentType: req.headers["content-type"],
        body: raw ? JSON.parse(raw) : undefined,
      });
      const next = queue.length > 1 ? queue.shift()! : queue[0];
      res
        .writeHead(next.status, { "content-type": "application/json", ...(next.headers ?? {}) })
        .end(JSON.stringify(next.body ?? {}) + "\n");
    });
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve) => server.close(() => resolve())));
  return { base: `http://127.0.0.1:${(server.address() as AddressInfo).port}/v1`, seen };
}

/** A temp dir with a `curl` shim that logs its argv, then runs the real curl. */
function workdir(t: T) {
  const dir = mkdtempSync(join(tmpdir(), "subq-test-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const realCurl = spawnSync("sh", ["-c", "command -v curl"], { encoding: "utf8" }).stdout.trim();
  const bin = join(dir, "bin");
  spawnSync("mkdir", [bin]);
  writeFileSync(join(bin, "curl"), `#!/bin/sh\nprintf '%s\\n' "$*" >>"${join(dir, "curl-argv.log")}"\nexec "${realCurl}" "$@"\n`);
  chmodSync(join(bin, "curl"), 0o755);
  const png = join(dir, "dot.png");
  writeFileSync(png, PNG);
  return { dir, bin, png, argvLog: () => readFileSync(join(dir, "curl-argv.log"), "utf8") };
}

type Run = { status: number | null; stdout: string; stderr: string };

function run(script: string, args: string[], env: Record<string, string | undefined>, stdin?: string): Promise<Run> {
  return runBash([join(SCRIPTS, script), ...args], env, stdin);
}

function runBash(argv: string[], env: Record<string, string | undefined>, stdin?: string): Promise<Run> {
  const base: NodeJS.ProcessEnv = { ...process.env };
  for (const k of Object.keys(base)) if (k.startsWith("SUBQ_") || k.startsWith("CLAUDE_PLUGIN_OPTION_") || k === "CLAUDE_ENV_FILE") delete base[k];
  const merged: NodeJS.ProcessEnv = { ...base, ...env };
  for (const [k, v] of Object.entries(merged)) if (v === undefined) delete merged[k];
  return new Promise((resolve) => {
    const child = spawn("bash", argv, { env: merged });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (d) => (stdout += d));
    child.stderr.on("data", (d) => (stderr += d));
    child.on("close", (status) => resolve({ status, stdout, stderr }));
    child.stdin.end(stdin ?? "");
  });
}

async function setup(t: T, script?: Reply[]) {
  const stub = await subqStub(t, script);
  const w = workdir(t);
  const env = {
    SUBQ_BASE_URL: stub.base,
    SUBQ_DECISION_MODEL_API_KEY: KEY,
    PATH: `${w.bin}:${process.env.PATH}`,
    SUBQ_RETRY_BASE_SECONDS: "0",
    TMPDIR: w.dir,
  };
  return { ...stub, ...w, env };
}

test("ask-yesno posts a noul question with criteria, the default model and the text state; the key goes only in the header", { skip }, async (t) => {
  const s = await setup(t);
  const res = await run("ask-yesno.sh", ["--state", "Short of breath.", "--true", "Breathing trouble", "--false", "Routine", "Should a nurse see this today?"], s.env);
  assert.equal(res.status, 0, res.stderr);
  assert.equal(res.stdout, JSON.stringify(ANSWER) + "\n", "the response is printed once, with no extra blank line");
  assert.equal(s.seen.length, 1);
  const [req] = s.seen;
  assert.equal(req.method, "POST");
  assert.equal(req.url, "/v1/systemone");
  assert.equal(req.authorization, `Bearer ${KEY}`);
  assert.equal(req.contentType, "application/json");
  assert.deepEqual(req.body, {
    model: "subq-snap-1.2",
    state: "Short of breath.",
    questions: {
      answer: { type: "noul", instructions: "Should a nurse see this today?", criteria: { true: "Breathing trouble", false: "Routine" } },
    },
  });
  assert.ok(!req.url.includes(KEY), "the key is not in the URL");
  const argv = s.argvLog();
  assert.match(argv, /-H @\S+auth\.hdr/, "curl reads the Authorization header from a file");
  assert.ok(!argv.includes(KEY), "the key never appears in curl's argv");
  assert.ok(!`${res.stdout}${res.stderr}`.includes(KEY));
});

test("ask-yesno without --true/--false sends no criteria; --name renames the answer key", { skip }, async (t) => {
  const s = await setup(t);
  const res = await run("ask-yesno.sh", ["--state", "x", "--name", "gate", "Is it?"], s.env);
  assert.equal(res.status, 0, res.stderr);
  assert.deepEqual(s.seen[0].body.questions, { gate: { type: "noul", instructions: "Is it?" } });
});

test("ask-choice builds key=description criteria (null without '='), from --state-file, with --model and --name", { skip }, async (t) => {
  const s = await setup(t);
  const doc = join(s.dir, "doc.txt");
  writeFileSync(doc, "Need a refill.\nThanks\n");
  const res = await run(
    "ask-choice.sh",
    ["--state-file", doc, "--model", "subq-snap-latest", "--name", "team", "Who owns this?", "nurse=Needs a nurse", "pharmacy=Refill=meds", "front_desk"],
    s.env,
  );
  assert.equal(res.status, 0, res.stderr);
  assert.deepEqual(s.seen[0].body, {
    model: "subq-snap-latest",
    state: "Need a refill.\nThanks\n",
    questions: {
      team: { type: "choice", instructions: "Who owns this?", criteria: { nurse: "Needs a nurse", pharmacy: "Refill=meds", front_desk: null } },
    },
  });
});

test("ask-score sends ordered levels from --state-json; --answer prints only .answers; SUBQ_MODEL sets the default", { skip }, async (t) => {
  const s = await setup(t);
  const state = join(s.dir, "state.json");
  writeFileSync(state, JSON.stringify({ symptoms: ["fever", "wheezing"], age: 4 }));
  const res = await run("ask-score.sh", ["--state-json", state, "--answer", "How soon?", "Within a week", "Within a day", "Within an hour"], {
    ...s.env,
    SUBQ_MODEL: "subq-snap-1.1",
  });
  assert.equal(res.status, 0, res.stderr);
  assert.deepEqual(JSON.parse(res.stdout), ANSWER.answers);
  assert.deepEqual(s.seen[0].body, {
    model: "subq-snap-1.1",
    state: { symptoms: ["fever", "wheezing"], age: 4 },
    questions: { answer: { type: "score", instructions: "How soon?", criteria: ["Within a week", "Within a day", "Within an hour"] } },
  });
});

test("ask-many sends the questions object as given, with state JSON from stdin", { skip }, async (t) => {
  const s = await setup(t);
  const questions = {
    gate: { type: "noul", instructions: "Urgent?" },
    level: { type: "score", instructions: "How bad?", criteria: ["low", "high"] },
  };
  const qfile = join(s.dir, "q.json");
  writeFileSync(qfile, JSON.stringify(questions));
  const res = await run("ask-many.sh", ["--state-json", "-", qfile], s.env, '["a", "b"]');
  assert.equal(res.status, 0, res.stderr);
  assert.deepEqual(s.seen[0].body, { model: "subq-snap-1.2", state: ["a", "b"], questions });

  // --state-file - too; stdin here is a socket, which /dev/stdin cannot reopen.
  const text = await run("ask-many.sh", ["--state-file", "-", qfile], s.env, "plain text\n");
  assert.equal(text.status, 0, text.stderr);
  assert.equal(s.seen[1].body.state, "plain text\n");
});

test("decide posts a raw body from stdin, filling the default model and appending --image", { skip }, async (t) => {
  const s = await setup(t);
  const body = { state: "s", questions: { q: { type: "noul", instructions: "?" } } };
  const res = await run("decide.sh", ["--image", s.png], s.env, JSON.stringify(body));
  assert.equal(res.status, 0, res.stderr);
  assert.deepEqual(s.seen[0].body, { ...body, model: "subq-snap-1.2", images: [{ mediaType: "image/png", base64: PNG.toString("base64") }] });
});

test("--image base64-encodes a local PNG into images; a 5th image is refused before sending", { skip }, async (t) => {
  const s = await setup(t);
  const ok = await run("ask-yesno.sh", ["--state", "x", "--image", s.png, "Is there a dot?"], s.env);
  assert.equal(ok.status, 0, ok.stderr);
  assert.deepEqual(s.seen[0].body.images, [{ mediaType: "image/png", base64: PNG.toString("base64") }]);

  const five = Array.from({ length: 5 }, () => ["--image", s.png]).flat();
  const tooMany = await run("ask-yesno.sh", ["--state", "x", ...five, "Q?"], s.env);
  assert.equal(tooMany.status, 2);
  assert.match(tooMany.stderr, /at most 4/);
  const tooManyRaw = await run("decide.sh", five, s.env, '{"state":"x","questions":{}}');
  assert.equal(tooManyRaw.status, 2);
  assert.equal(s.seen.length, 1, "neither refused call reached the API");

  const notImage = join(s.dir, "x.txt");
  writeFileSync(notImage, "not an image at all");
  const bad = await run("ask-yesno.sh", ["--state", "x", "--image", notImage, "Q?"], s.env);
  assert.equal(bad.status, 2);
  assert.equal(s.seen.length, 1);
});

test("--dry-run prints the body with base64 elided and sends nothing, even without a key", { skip }, async (t) => {
  const s = await setup(t);
  const res = await run("ask-choice.sh", ["--state", "x", "--image", s.png, "--dry-run", "Pick", "a", "b"], {
    ...s.env,
    SUBQ_DECISION_MODEL_API_KEY: undefined,
  });
  assert.equal(res.status, 0, res.stderr);
  const out = JSON.parse(res.stdout);
  assert.deepEqual(out.questions.answer.criteria, { a: null, b: null });
  assert.equal(out.images[0].base64, `<${PNG.toString("base64").length} base64 chars>`);
  const raw = await run("decide.sh", ["--dry-run"], s.env, '{"state":"x","questions":{}}');
  assert.equal(raw.status, 0, raw.stderr);
  assert.equal(JSON.parse(raw.stdout).model, "subq-snap-1.2");
  assert.equal(s.seen.length, 0);
});

test("a 4xx exits 1 with HTTP <status> and the detail on stderr, and is not retried", { skip }, async (t) => {
  for (const status of [400, 422, 401]) {
    const detail = { code: "invalid_request", message: `bad thing ${status}` };
    const s = await setup(t, [{ status, body: { detail } }, { status: 200, body: ANSWER }]);
    const res = await run("ask-yesno.sh", ["--state", "x", "Q?"], { ...s.env, SUBQ_MAX_RETRIES: "3" });
    assert.equal(res.status, 1, `HTTP ${status}`);
    assert.equal(res.stdout, "");
    assert.match(res.stderr, new RegExp(`HTTP ${status}`));
    assert.ok(res.stderr.includes(JSON.stringify(detail)), res.stderr);
    assert.equal(s.seen.length, 1, `HTTP ${status} is not retried`);
  }
});

test("bad usage exits 2 without sending", { skip }, async (t) => {
  const s = await setup(t);
  const cases: [string, string[]][] = [
    ["ask-yesno.sh", ["--state", "x"]],
    ["ask-yesno.sh", ["Q?"]],
    ["ask-yesno.sh", ["--state", "x", "--bogus", "Q?"]],
    ["ask-yesno.sh", ["--state"]],
    ["ask-choice.sh", ["--state", "x", "Pick", "only-one"]],
    ["ask-score.sh", ["--state", "x", "How?", "low"]],
    ["ask-many.sh", ["--state", "x"]],
    ["list-models.sh", ["--bogus"]],
  ];
  for (const [script, args] of cases) {
    const res = await run(script, args, s.env);
    assert.equal(res.status, 2, `${script} ${args.join(" ")}: ${res.stderr}`);
  }
  const notJson = join(s.dir, "bad.json");
  writeFileSync(notJson, "{nope");
  assert.equal((await run("ask-yesno.sh", ["--state-json", notJson, "Q?"], s.env)).status, 2);
  assert.equal((await run("decide.sh", [notJson], s.env)).status, 2);
  assert.equal(s.seen.length, 0);
});

test("a missing key exits 3 without sending; SUBQ_API_KEY is the fallback", { skip }, async (t) => {
  const s = await setup(t);
  const noKey = { ...s.env, SUBQ_DECISION_MODEL_API_KEY: undefined };
  for (const [script, args] of [["ask-yesno.sh", ["--state", "x", "Q?"]], ["ask-yesno.sh", ["--state", "x", "--answer", "Q?"]], ["list-models.sh", ["--ids"]]] as const) {
    const res = await run(script, [...args], noKey);
    assert.equal(res.status, 3, `${script}: ${res.stderr}`);
    assert.match(res.stderr, /no API key/);
  }
  assert.equal(s.seen.length, 0);
  const fallback = await run("ask-yesno.sh", ["--state", "x", "Q?"], { ...noKey, SUBQ_API_KEY: "sk-test-fallback" });
  assert.equal(fallback.status, 0, fallback.stderr);
  assert.equal(s.seen[0].authorization, "Bearer sk-test-fallback");
});

test("the plugin's userConfig key (CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY) wins over both env vars and stays out of argv", { skip }, async (t) => {
  const s = await setup(t);
  const plugin = "sk-test-plugin-option-0123";
  const res = await run("ask-yesno.sh", ["--state", "x", "Q?"], {
    ...s.env,
    CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY: plugin,
    SUBQ_API_KEY: "sk-test-fallback",
  });
  assert.equal(res.status, 0, res.stderr);
  assert.equal(s.seen[0].authorization, `Bearer ${plugin}`);
  assert.ok(!s.argvLog().includes(plugin), "the key never appears in curl's argv");
  assert.ok(!`${res.stdout}${res.stderr}`.includes(plugin));

  // Empty counts as unset: the next variable is used.
  const empty = await run("ask-yesno.sh", ["--state", "x", "Q?"], { ...s.env, CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY: "" });
  assert.equal(empty.status, 0, empty.stderr);
  assert.equal(s.seen[1].authorization, `Bearer ${KEY}`);
});

test("the SessionStart hook writes the key to CLAUDE_ENV_FILE as a quoted export, prints nothing, and skips when unset", async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "subq-hook-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const envFile = join(dir, "session-env.sh");
  const tricky = "sk-test-'quote' $HOME `id` \\";
  const res = await runBash([HOOK], { CLAUDE_ENV_FILE: envFile, CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY: tricky }, "{}");
  assert.equal(res.status, 0, res.stderr);
  assert.equal(res.stdout, "", "a SessionStart hook's stdout reaches Claude's context");
  assert.equal(res.stderr, "");
  assert.equal(statSync(envFile).mode & 0o077, 0, "the env file is private to the user");
  const sourced = spawnSync("bash", ["-c", `source "${envFile}"; printf %s "$CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY"`], { encoding: "utf8", env: { PATH: process.env.PATH } });
  assert.equal(sourced.stdout, tricky, "sourcing the file restores the exact key and runs nothing");

  const none = join(dir, "none.sh");
  const unset = await runBash([HOOK], { CLAUDE_ENV_FILE: none }, "{}");
  assert.equal(unset.status, 0);
  assert.equal(unset.stdout, "");
  assert.ok(!existsSync(none), "no key, no file");
  const noEnvFile = await runBash([HOOK], { CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY: tricky }, "{}");
  assert.equal(noEnvFile.status, 0);
  assert.equal(noEnvFile.stdout + noEnvFile.stderr, "");
});

test("429 and 5xx are retried until a 2xx; the retry budget is SUBQ_MAX_RETRIES", { skip }, async (t) => {
  const s = await setup(t, [{ status: 429, body: { detail: "slow down" } }, { status: 503 }, { status: 200, body: ANSWER }]);
  const res = await run("ask-yesno.sh", ["--state", "x", "Q?"], { ...s.env, SUBQ_MAX_RETRIES: "3" });
  assert.equal(res.status, 0, res.stderr);
  assert.match(res.stderr, /HTTP 429, retry 1\/3 in 0s/);
  assert.match(res.stderr, /HTTP 503, retry 2\/3 in 0s/);
  assert.deepEqual(JSON.parse(res.stdout), ANSWER);
  assert.equal(s.seen.length, 3);

  const limited = await setup(t, [{ status: 429, body: { detail: "slow down" } }]);
  const out = await run("ask-yesno.sh", ["--state", "x", "Q?"], { ...limited.env, SUBQ_MAX_RETRIES: "1" });
  assert.equal(out.status, 1);
  assert.match(out.stderr, /HTTP 429\n"slow down"/);
  assert.equal(limited.seen.length, 2, "one try plus one retry");
});

test("a Retry-After header sets the wait (here 0 s, with the default backoff otherwise)", { skip }, async (t) => {
  const s = await setup(t, [{ status: 429, headers: { "Retry-After": "0" } }, { status: 200, body: ANSWER }]);
  const res = await run("ask-yesno.sh", ["--state", "x", "Q?"], { ...s.env, SUBQ_RETRY_BASE_SECONDS: undefined });
  assert.equal(res.status, 0, res.stderr);
  assert.match(res.stderr, /retry 1\/3 in 0s/);
  assert.equal(s.seen.length, 2);
});

test("list-models GETs /models with the key; --ids prints one id per line", { skip }, async (t) => {
  const models = {
    object: "list",
    data: [
      { id: "subq-snap-1.2", object: "model", created: 1, owned_by: "subq" },
      { id: "subq-savant-1", object: "model", created: 1, owned_by: "subq" },
    ],
  };
  const s = await setup(t, [{ status: 200, body: models }]);
  const ids = await run("list-models.sh", ["--ids"], s.env);
  assert.equal(ids.status, 0, ids.stderr);
  assert.equal(ids.stdout, "subq-snap-1.2\nsubq-savant-1\n");
  assert.deepEqual(
    { method: s.seen[0].method, url: s.seen[0].url, auth: s.seen[0].authorization, body: s.seen[0].body },
    { method: "GET", url: "/v1/models", auth: `Bearer ${KEY}`, body: undefined },
  );
  const full = await run("list-models.sh", [], s.env);
  assert.deepEqual(JSON.parse(full.stdout), models);
  assert.ok(!s.argvLog().includes(KEY));
});

test("every script answers --help with exit 0 and documents the retry env", { skip }, async () => {
  for (const script of ["decide.sh", "ask-yesno.sh", "ask-choice.sh", "ask-score.sh", "ask-many.sh", "list-models.sh"]) {
    const res = await run(script, ["--help"], {});
    assert.equal(res.status, 0, `${script}: ${res.stderr}`);
    assert.match(res.stdout, /^Usage: /);
    if (script !== "list-models.sh") assert.match(res.stdout, /SUBQ_RETRY_BASE_SECONDS/);
  }
});

// GitHub's ubuntu runners ship shellcheck; locally it is optional.
test("the scripts pass shellcheck", { skip: has("shellcheck") ? false : "shellcheck not on PATH" }, () => {
  const scripts = ["_lib.sh", "decide.sh", "ask-yesno.sh", "ask-choice.sh", "ask-score.sh", "ask-many.sh", "list-models.sh", HOOK];
  const res = spawnSync("shellcheck", ["-x", ...scripts], { cwd: SCRIPTS, encoding: "utf8" });
  assert.equal(res.status, 0, res.stdout + res.stderr);
});
