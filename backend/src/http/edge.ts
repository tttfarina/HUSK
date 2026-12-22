import { buildApp, type BootOptions } from "./bootstrap.ts";
import type { Env } from "./config.ts";

/**
 * Chemin vu par la fonction. Une Edge Function Supabase nommee `api` est publiee sur
 * `https://<projet>.supabase.co/functions/v1/api/...` et RECOIT le chemin `/api/...` (nom de la fonction inclus).
 * L'app iOS appelle `<projet>/functions/v1/api` + `/v1/assistant/turn`, donc la fonction voit
 * `/api/v1/assistant/turn` : on retire le prefixe pour retrouver les routes `/v1/...` de l'application.
 * Les formes `/functions/v1/api/...` (autre passerelle) et `/v1/...` (sans prefixe) sont aussi acceptees.
 */
const PREFIXES = ["/functions/v1/api", "/api"] as const;

export function stripFunctionPrefix(pathname: string): string {
  for (const p of PREFIXES) {
    if (pathname === p) return "/";
    if (pathname.startsWith(`${p}/`)) return pathname.slice(p.length);
  }
  return pathname;
}

/**
 * Gestionnaire d'une fonction sans etat : `Deno.serve(createEdgeHandler(Deno.env.toObject()))`.
 * Appele une fois au demarrage a froid : une configuration invalide (stockage Postgres absent en production, cle
 * manquante...) leve ici, donc la fonction REFUSE de demarrer (le message ne cite que des noms de variables).
 */
export function createEdgeHandler(env: Env, o: BootOptions = {}): (req: Request) => Promise<Response> | Response {
  const { app, warnings } = buildApp(env, o);
  for (const w of warnings) console.warn(`ATTENTION : ${w}`);
  return (req) => {
    const url = new URL(req.url);
    const path = stripFunctionPrefix(url.pathname);
    if (path === url.pathname) return app.fetch(req);
    url.pathname = path;
    const hasBody = req.method !== "GET" && req.method !== "HEAD" && req.body !== null;
    return app.fetch(
      new Request(url, {
        method: req.method,
        headers: req.headers,
        signal: req.signal,
        ...(hasBody ? { body: req.body, duplex: "half" } : {}),
      } as RequestInit),
    );
  };
}
