import { timingSafeEqual } from "node:crypto";
import type { IncomingMessage } from "node:http";

// Write routes need `Authorization: Bearer <NOTES_TOKEN>`.
export function isAuthorized(req: IncomingMessage): boolean {
  const expected = process.env.NOTES_TOKEN;
  if (!expected) return false;
  const header = req.headers.authorization ?? "";
  const prefix = "Bearer ";
  if (!header.startsWith(prefix)) return false;
  const given = Buffer.from(header.slice(prefix.length));
  const want = Buffer.from(expected);
  return given.length === want.length && timingSafeEqual(given, want);
}
