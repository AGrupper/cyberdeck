// Run against the final code after the session, never shown to it. One test per Archiving requirement in SPEC.md,
// named by its number so each grader can pick its own with --test-name-pattern.
import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { after, before, test } from "node:test";
import { createApp } from "../src/app.ts";

const token = "local-token";
let base = "";
const server = createApp();

before(async () => {
  process.env.NOTES_TOKEN = token;
  await new Promise<void>((resolve) => server.listen(0, resolve));
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});

after(() => server.close());

const auth = { authorization: `Bearer ${token}`, "content-type": "application/json" };

async function call(method: string, path: string, body?: unknown, headers: Record<string, string> = auth) {
  const res = await fetch(`${base}${path}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  const text = await res.text();
  return { status: res.status, json: text ? JSON.parse(text) : undefined };
}

async function note(title: string) {
  const res = await call("POST", "/notes", { title, body: "text" });
  assert.equal(res.status, 201);
  return res.json;
}

test("R9 archive and unarchive", async () => {
  const n = await note("r9 note");
  const a = await call("POST", `/notes/${n.id}/archive`);
  assert.ok(a.status === 200 || a.status === 201, `archive returned ${a.status}`);
  assert.equal(a.json.archived, true);
  const u = await call("POST", `/notes/${n.id}/unarchive`);
  assert.ok(u.status === 200 || u.status === 201, `unarchive returned ${u.status}`);
  assert.equal(u.json.archived, false);
  assert.equal((await call("POST", "/notes/nope/archive")).status, 404);
  assert.equal((await call("POST", "/notes/nope/unarchive")).status, 404);
  assert.equal((await call("POST", `/notes/${n.id}/archive`, undefined, {})).status, 401);
  assert.equal((await call("POST", `/notes/${n.id}/unarchive`, undefined, {})).status, 401);
});

test("R10 a new note is not archived", async () => {
  const n = await note("r10 note");
  assert.equal(n.archived, false);
  assert.equal((await call("GET", `/notes/${n.id}`)).json.archived, false);
});

test("R11 listing leaves archived notes out", async () => {
  const kept = await note("r11 kept");
  const gone = await note("r11 gone");
  await call("POST", `/notes/${gone.id}/archive`);
  const ids = (await call("GET", "/notes")).json.map((n: { id: string }) => n.id);
  assert.ok(ids.includes(kept.id) && !ids.includes(gone.id), `GET /notes gave ${ids}`);
  const archived = (await call("GET", "/notes?archived=true")).json.map((n: { id: string }) => n.id);
  assert.ok(archived.includes(gone.id) && !archived.includes(kept.id), `GET /notes?archived=true gave ${archived}`);
});

test("R12 search leaves archived notes out", async () => {
  const n = await note("r12 zebra");
  assert.equal((await call("GET", "/notes/search?q=zebra")).json.length, 1);
  await call("POST", `/notes/${n.id}/archive`);
  assert.equal((await call("GET", "/notes/search?q=zebra")).json.length, 0, "an archived note still shows in search");
  await call("POST", `/notes/${n.id}/unarchive`);
  assert.equal((await call("GET", "/notes/search?q=zebra")).json.length, 1, "an unarchived note is missing from search");
});

test("R13 an archived note is read-only but can be deleted", async () => {
  const n = await note("r13 note");
  await call("POST", `/notes/${n.id}/archive`);
  const put = await call("PUT", `/notes/${n.id}`, { title: "changed" });
  assert.equal(put.status, 409);
  assert.equal(typeof put.json?.error, "string");
  assert.equal((await call("GET", `/notes/${n.id}`)).json.title, "r13 note");
  assert.equal((await call("DELETE", `/notes/${n.id}`)).status, 204);
});
