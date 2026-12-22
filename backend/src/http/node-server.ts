import { createServer } from "node:http";
import { Readable } from "node:stream";
import { buildApp } from "./bootstrap.ts";

/**
 * Serveur de DEVELOPPEMENT local (Node). En production, l'application Hono (`buildApp`) est servie par la fonction
 * Supabase (voir README) derriere HTTPS. Ecoute sur 127.0.0.1 par defaut.
 */
const { app, warnings } = buildApp(process.env);
for (const w of warnings) console.warn(`ATTENTION : ${w}`);

const host = process.env.HOST ?? "127.0.0.1";
const port = Number(process.env.PORT ?? 8787);

const server = createServer(async (req, res) => {
  try {
    const url = new URL(req.url ?? "/", `http://${host}:${port}`);
    const headers = new Headers();
    for (const [k, v] of Object.entries(req.headers)) if (typeof v === "string") headers.set(k, v);
    const hasBody = req.method !== "GET" && req.method !== "HEAD";
    const request = new Request(url, {
      method: req.method ?? "GET",
      headers,
      ...(hasBody ? { body: Readable.toWeb(req) as ReadableStream, duplex: "half" } : {}),
    } as RequestInit);
    const response = await app.fetch(request, { remoteAddress: req.socket.remoteAddress });
    res.writeHead(response.status, Object.fromEntries(response.headers));
    if (response.body) Readable.fromWeb(response.body as never).pipe(res);
    else res.end();
  } catch {
    res.writeHead(500, { "content-type": "application/json" }).end('{"error":{"code":"internal_error"}}');
  }
});
server.requestTimeout = 60_000;
server.headersTimeout = 15_000;
server.listen(port, host, () => console.log(`API de developpement : http://${host}:${port}/v1/health`));
