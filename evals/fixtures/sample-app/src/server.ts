import { createApp } from "./app.ts";
import { log } from "./log.ts";

const port = Number(process.env.PORT ?? 3000);
const server = createApp();

server.listen(port, () => log("info", "listening", { port }));

for (const signal of ["SIGINT", "SIGTERM"] as const) {
  process.on(signal, () => server.close(() => process.exit(0)));
}
