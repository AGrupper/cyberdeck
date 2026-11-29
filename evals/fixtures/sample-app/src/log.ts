type Level = "info" | "warn" | "error";

// One JSON line per event on stderr, so stdout stays clean.
export function log(level: Level, msg: string, fields: Record<string, unknown> = {}) {
  process.stderr.write(
    `${JSON.stringify({ time: new Date().toISOString(), level, msg, ...fields })}\n`,
  );
}
