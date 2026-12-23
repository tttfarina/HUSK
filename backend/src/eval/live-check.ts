import { createInterface } from "node:readline/promises";

/**
 * Essai du serveur EN LIGNE, comme le ferait l'app : session anonyme, consentement, vraie conversation, trace effacable.
 * La cle PUBLIQUE est saisie au clavier : ni ecrite, ni affichee, ni passee en argument.
 *
 *   npm run check:live
 */
const PROJECT = process.env.HUSK_SUPABASE_URL ?? "https://ckueytzhojbvjxmwnqjh.supabase.co";
const POLICY = "2026-12-01";
const API = `${PROJECT}/functions/v1/api/v1`;

/** Cle publique seulement : une cle secrete n'a rien a faire ici. */
function isPublicKey(key: string): boolean {
  if (key.startsWith("sb_publishable_")) return true;
  try {
    return JSON.parse(Buffer.from(key.split(".")[1] ?? "", "base64url").toString("utf8")).role === "anon";
  } catch {
    return false;
  }
}

async function send(method: string, url: string, headers: Record<string, string>, body: unknown): Promise<any> {
  const r = await fetch(url, { method, headers: { "content-type": "application/json", ...headers }, body: JSON.stringify(body), signal: AbortSignal.timeout(60_000) });
  const json: any = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${method} ${new URL(url).pathname} : ${r.status} ${json?.error?.code ?? json?.error_code ?? json?.msg ?? ""}`);
  return json;
}

const rl = createInterface({ input: process.stdin, output: process.stdout });
const key = (await rl.question("Cle publique Supabase (sb_publishable_...) : ")).trim();
rl.close();
if (!isPublicKey(key)) {
  console.error("Ce n'est pas la cle publique. Elle commence par sb_publishable_ (jamais la cle secrete).");
  process.exit(2);
}

try {
  const session = await send("POST", `${PROJECT}/auth/v1/signup`, { apikey: key }, {});
  const auth = { apikey: key, authorization: `Bearer ${session.access_token}` };
  console.log(`1. Session anonyme : ok (compte de test ${session.user?.id})`);
  await send("PUT", `${API}/consents`, auth, { policy_version: POLICY, ai_text_processing: true });
  console.log("2. Consentement : ok\n3. Conversation :");

  const history: { role: "user" | "assistant"; text: string }[] = [];
  const now = new Date();
  const today = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Paris" }).format(now);
  let message = "Je veux faire un vide-grenier";
  for (let i = 0; i < 7; i++) {
    const start = Date.now();
    const r = await send("POST", `${API}/assistant/turn`, auth, {
      schema_version: 1,
      message,
      context: { today, local_time: "09:00", timezone: "Europe/Paris", language: "fr" },
      ...(history.length > 0 ? { history } : {}),
    });
    console.log(`> ${message}\n  ${r.reply} ${r.clarification?.question ?? ""}   (${((Date.now() - start) / 1000).toFixed(1)} s)`);
    if (!r.clarification) {
      for (const a of r.actions) for (const m of a.milestones ?? [a]) console.log(`   ${m.date ?? "sans date "}  ${m.title ?? a.type}`);
      console.log(r.actions.length > 0 ? "\nLe serveur en ligne fonctionne." : "\nLe serveur repond, mais sans proposition : a regarder.");
      break;
    }
    history.push({ role: "user", text: message }, { role: "assistant", text: `${r.reply} ${r.clarification.question}` });
    message = /jour|date|quand/i.test(r.clarification.question) ? "Dans un mois, un dimanche" : r.clarification.choices[0].label;
  }
} catch (e) {
  console.error(`\nEchec : ${e instanceof Error ? e.message : "inconnu"}`);
  process.exitCode = 1;
}
