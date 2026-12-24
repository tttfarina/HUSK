import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { buildApp } from "../src/http/bootstrap.ts";
import { createSupabaseAccounts, type AccountStore } from "../src/storage/accounts.ts";
import { StorageError } from "../src/storage/rpc.ts";
import { BASE_ENV, NOW, USER, USER2, token } from "./assistant-helpers.ts";

const S = Math.floor(NOW / 1000);
const amr = (ago: number) => [{ method: "password", timestamp: S - ago }];

function make(accounts?: AccountStore) {
  return buildApp(BASE_ENV, { now: () => NOW, logger: { log: () => {} }, ...(accounts ? { accounts } : {}) }).app;
}
function spy(fails = false) {
  const removed: string[] = [];
  const store: AccountStore = {
    async remove(id) {
      if (fails) throw new StorageError("account_remove", 500);
      removed.push(id);
    },
  };
  return { removed, store };
}
const ask = (app: ReturnType<typeof make>, bearer: string | undefined, body: unknown = { confirm: true }) =>
  app.request("/v1/account/deletion", {
    method: "POST",
    headers: { "content-type": "application/json", ...(bearer ? { authorization: `Bearer ${bearer}` } : {}) },
    body: JSON.stringify(body),
  });
const code = async (r: Response) => ((await r.json()) as { error: { code: string } }).error.code;

describe("suppression du compte", () => {
  it("connexion recente : supprime la personne du jeton, et elle seule", async () => {
    const s = spy();
    const r = await ask(make(s.store), token(USER, { is_anonymous: false, amr: amr(60) }));
    assert.equal(r.status, 202);
    assert.deepEqual(await r.json(), { status: "completed" });
    assert.deepEqual(s.removed, [USER]);
  });
  it("connexion ancienne, ou sans date : reauth_required, rien n'est supprime", async () => {
    const s = spy();
    const app = make(s.store);
    for (const claims of [{ amr: amr(301) }, {}, { amr: ["password"] }, { amr: "x" }]) {
      const r = await ask(app, token(USER, { is_anonymous: false, ...claims }));
      assert.equal(r.status, 401);
      assert.equal(await code(r), "reauth_required");
    }
    assert.deepEqual(s.removed, []);
  });
  it("session anonyme : pas de reconnexion possible, donc pas exigee", async () => {
    const s = spy();
    assert.equal((await ask(make(s.store), token(USER2))).status, 202);
    assert.deepEqual(s.removed, [USER2]);
  });
  it("sans jeton, sans confirmation exacte, ou avec un identifiant dans le corps : refus", async () => {
    const s = spy();
    const app = make(s.store);
    assert.equal((await ask(app, undefined)).status, 401);
    for (const body of [{}, { confirm: false }, { confirm: "true" }, null, [true], { confirm: true, user_id: USER2 }]) {
      assert.equal((await ask(app, token(), body)).status, 400);
    }
    assert.deepEqual(s.removed, []);
  });
  it("suppression incertaine ou impossible : 503, jamais un faux succes", async () => {
    assert.equal((await ask(make(spy(true).store), token())).status, 503);
    assert.equal((await ask(make(), token())).status, 503);
  });
});

describe("suppression cote Supabase Auth", () => {
  const run = async (status: number, id = USER, key = "sb_secret_factice") => {
    const seen: { url: string; init: RequestInit }[] = [];
    const fetchImpl = (async (url: string, init: RequestInit) => {
      seen.push({ url, init });
      return new Response("{}", { status });
    }) as unknown as typeof fetch;
    let failed = false;
    await createSupabaseAccounts({ url: "https://p.supabase.co/", serviceKey: key, fetchImpl }).remove(id).catch(() => (failed = true));
    return { seen, failed };
  };
  it("DELETE sur l'administration, cle dans apikey", async () => {
    const { seen, failed } = await run(200);
    assert.equal(failed, false);
    assert.equal(seen[0]!.url, `https://p.supabase.co/auth/v1/admin/users/${USER}`);
    assert.equal(seen[0]!.init.method, "DELETE");
    const h = seen[0]!.init.headers as Record<string, string>;
    assert.equal(h.apikey, "sb_secret_factice");
    assert.equal(h.authorization, undefined);
  });
  it("deja supprime = fait ; toute autre erreur remonte ; identifiant mal forme jamais envoye", async () => {
    assert.equal((await run(404)).failed, false);
    for (const s of [401, 403, 500]) assert.equal((await run(s)).failed, true);
    const bad = await run(200, "../x");
    assert.equal(bad.failed, true);
    assert.equal(bad.seen.length, 0);
  });
});
