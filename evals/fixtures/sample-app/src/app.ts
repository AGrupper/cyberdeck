import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import { isAuthorized } from "./auth.ts";
import { log } from "./log.ts";
import { type NoteInput, NotesStore } from "./store.ts";

type Handler = (
  req: IncomingMessage,
  res: ServerResponse,
  params: string[],
) => Promise<void> | void;
type Route = { method: string; path: RegExp; auth: boolean; handler: Handler };

function send(res: ServerResponse, status: number, body?: unknown) {
  res.writeHead(status, { "content-type": "application/json" });
  res.end(body === undefined ? "" : JSON.stringify(body));
}

async function readJson(req: IncomingMessage): Promise<unknown> {
  const chunks: Buffer[] = [];
  for await (const chunk of req) chunks.push(chunk as Buffer);
  const text = Buffer.concat(chunks).toString("utf8");
  return text ? JSON.parse(text) : {};
}

function parseInput(value: unknown, partial: boolean): Partial<NoteInput> | string {
  if (typeof value !== "object" || value === null) return "body must be a JSON object";
  const { title, body } = value as Record<string, unknown>;
  if (title !== undefined && (typeof title !== "string" || title.trim() === "")) {
    return "title must be a non-empty string";
  }
  if (body !== undefined && typeof body !== "string") return "body must be a string";
  if (!partial && (title === undefined || body === undefined)) return "title and body are required";
  const input: Partial<NoteInput> = {};
  if (title !== undefined) input.title = title as string;
  if (body !== undefined) input.body = body as string;
  return input;
}

export function createApp(store = new NotesStore()) {
  const routes: Route[] = [
    {
      method: "GET",
      path: /^\/health$/,
      auth: false,
      handler: (_req, res) => send(res, 200, { ok: true }),
    },
    {
      method: "GET",
      path: /^\/notes$/,
      auth: false,
      handler: (_req, res) => send(res, 200, store.list()),
    },
    {
      method: "GET",
      path: /^\/notes\/search$/,
      auth: false,
      handler: (req, res) => {
        const q = new URL(req.url ?? "/", "http://x").searchParams.get("q") ?? "";
        if (q.trim() === "") return send(res, 400, { error: "q is required" });
        send(res, 200, store.search(q));
      },
    },
    {
      method: "GET",
      path: /^\/notes\/([^/]+)$/,
      auth: false,
      handler: (_req, res, [id]) => {
        const note = store.get(id);
        if (!note) return send(res, 404, { error: "not found" });
        send(res, 200, note);
      },
    },
    {
      method: "POST",
      path: /^\/notes$/,
      auth: true,
      handler: async (req, res) => {
        const input = parseInput(await readJson(req), false);
        if (typeof input === "string") return send(res, 400, { error: input });
        const note = store.create(input as NoteInput);
        console.log("created note", note.id);
        send(res, 201, note);
      },
    },
    {
      method: "PUT",
      path: /^\/notes\/([^/]+)$/,
      auth: true,
      handler: async (req, res, [id]) => {
        const input = parseInput(await readJson(req), true);
        if (typeof input === "string") return send(res, 400, { error: input });
        const note = store.update(id, input);
        if (!note) return send(res, 404, { error: "not found" });
        send(res, 200, note);
      },
    },
    {
      method: "DELETE",
      path: /^\/notes\/([^/]+)$/,
      auth: true,
      handler: (_req, res, [id]) => {
        if (!store.delete(id)) return send(res, 404, { error: "not found" });
        log("info", "deleted note", { id });
        send(res, 204);
      },
    },
  ];

  return createServer(async (req, res) => {
    const path = new URL(req.url ?? "/", "http://x").pathname;
    const route = routes.find((r) => r.method === req.method && r.path.test(path));
    if (!route) return send(res, 404, { error: "no such route" });
    if (route.auth && !isAuthorized(req)) return send(res, 401, { error: "unauthorized" });
    try {
      await route.handler(req, res, (route.path.exec(path) ?? []).slice(1));
    } catch (err) {
      if (err instanceof SyntaxError) return send(res, 400, { error: "invalid JSON" });
      log("error", "request failed", { error: String(err) });
      send(res, 500, { error: "internal error" });
    }
  });
}
