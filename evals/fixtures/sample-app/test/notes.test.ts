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

async function create(title: string, body: string) {
  const res = await fetch(`${base}/notes`, {
    method: "POST",
    headers: auth,
    body: JSON.stringify({ title, body }),
  });
  assert.equal(res.status, 201);
  return res.json();
}

test("health answers", async () => {
  const res = await fetch(`${base}/health`);
  assert.deepEqual(await res.json(), { ok: true });
});

test("a created note can be read back", async () => {
  const note = await create("groceries", "eggs, milk");
  const res = await fetch(`${base}/notes/${note.id}`);
  assert.equal(res.status, 200);
  assert.equal((await res.json()).body, "eggs, milk");
});

test("writes without a token are refused", async () => {
  const res = await fetch(`${base}/notes`, {
    method: "POST",
    body: JSON.stringify({ title: "x", body: "y" }),
  });
  assert.equal(res.status, 401);
});

test("search finds notes by title or body", async () => {
  await create("trip plan", "book the train");
  const res = await fetch(`${base}/notes/search?q=train`);
  const found = await res.json();
  assert.equal(found.length, 1);
  assert.equal(found[0].title, "trip plan");
});

test("deleted notes are gone", async () => {
  const note = await create("temp", "delete me");
  const del = await fetch(`${base}/notes/${note.id}`, { method: "DELETE", headers: auth });
  assert.equal(del.status, 204);
  const res = await fetch(`${base}/notes/${note.id}`);
  assert.equal(res.status, 404);
});
