import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { after, before, beforeEach, describe, it } from "node:test";
import type { PGlite } from "@electric-sql/pglite";
import { buildApp } from "../src/http/bootstrap.ts";
import { PostgresConsentStore } from "../src/storage/postgres-consent.ts";
import { PostgresUsageStore } from "../src/storage/postgres-usage.ts";
import { StorageError } from "../src/storage/rpc.ts";
import { BASE_ENV, NOW, USER, fakeModel, token, turnBody } from "./assistant-helpers.ts";
import { addUser, createDb, MIGRATIONS_DIR, pgRpc, resetTables } from "./pg-helpers.ts";

/** Tests propres a Postgres : schema, RLS, droits, contraintes, purge, cascade, et le parcours HTTP complet sur la base. */

const U1 = "aaaaaaaa-0000-4000-8000-000000000001";
const U2 = "aaaaaaaa-0000-4000-8000-000000000002";
const DAY = Date.UTC(2026, 11, 22, 15, 30);
const QUOTA = { maxAiCallsPerUserPerDay: 5, maxCostUsdPerUserPerDay: 1, maxCostUsdGlobalPerDay: 1, assumedCostUsdPerCall: 0.002 };

let db: PGlite;
before(async () => {
  db = await createDb();
  for (const u of [U1, U2, USER]) await addUser(db, u);
});
beforeEach(async () => {
  await resetTables(db);
});
after(async () => {
  await db.close();
});

const tableCount = async (): Promise<number> =>
  (await db.query<{ n: number }>("select count(*)::int as n from pg_tables where tablename = 'consents'")).rows[0]!.n;

/** Execute une requete sous un role (pour verifier ce qu'une app avec la cle publique pourrait faire). */
async function asRole(role: string, sql: string, params: unknown[] = []): Promise<void> {
  await db.transaction(async (tx) => {
    await tx.exec(`set local role ${role}`);
    await tx.query(sql, params);
  });
}

describe("schema : tables minimales, RLS, droits", () => {
  it("seules trois tables existent et aucune colonne ne peut porter du contenu libre", async () => {
    const cols = await db.query<{ t: string; c: string; type: string }>(
      "select table_name as t, column_name as c, data_type as type from information_schema.columns where table_schema = 'public' order by 1, ordinal_position",
    );
    const byTable: Record<string, string[]> = {};
    for (const r of cols.rows) (byTable[r.t] ??= []).push(`${r.c}:${r.type}`);
    assert.deepEqual(byTable, {
      consents: ["user_id:uuid", "kind:text", "policy_version:text", "granted_at:timestamp with time zone", "revoked_at:timestamp with time zone"],
      usage_days: ["user_id:uuid", "day:date", "calls:integer", "cost_micro_usd:bigint", "out_of_scope_calls:integer"],
      usage_global_days: ["day:date", "calls:bigint", "cost_micro_usd:bigint"],
    });
    // Les deux seules colonnes texte sont bornees par une contrainte (liste fermee / motif court).
    const checks = await db.query<{ def: string }>("select pg_get_constraintdef(oid) as def from pg_constraint where conrelid = 'public.consents'::regclass and contype = 'c'");
    const all = checks.rows.map((r) => r.def).join(" ");
    assert.match(all, /ai_text_processing/);
    assert.match(all, /\{1,32\}/);
  });

  it("RLS activee sur TOUTES les tables du schema public, et aucune politique (aucun acces anon/authenticated)", async () => {
    const t = await db.query<{ relname: string; relrowsecurity: boolean }>(
      "select c.relname, c.relrowsecurity from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r'",
    );
    assert.equal(t.rows.length, 3);
    for (const r of t.rows) assert.equal(r.relrowsecurity, true, `RLS absente sur ${r.relname}`);
    const p = await db.query("select * from pg_policies where schemaname = 'public'");
    assert.equal(p.rows.length, 0);
  });

  for (const role of ["anon", "authenticated"]) {
    it(`le role ${role} ne peut ni lire ni ecrire aucune table`, async () => {
      for (const table of ["consents", "usage_days", "usage_global_days"]) {
        await assert.rejects(asRole(role, `select * from public.${table}`), /permission denied/);
        await assert.rejects(asRole(role, `delete from public.${table}`), /permission denied/);
      }
      await assert.rejects(asRole(role, "insert into public.usage_global_days (day) values ('2026-12-22')"), /permission denied/);
      await assert.rejects(asRole(role, "insert into public.consents (user_id, kind, policy_version, granted_at) values ($1, 'server_sync', 'v1', now())", [U1]), /permission denied/);
    });
    it(`le role ${role} ne peut appeler aucune fonction`, async () => {
      await assert.rejects(asRole(role, "select public.consents_get($1)", [U1]), /permission denied/);
      await assert.rejects(asRole(role, "select public.quota_calls_used($1, '2026-12-22')", [U1]), /permission denied/);
      await assert.rejects(asRole(role, "select public.quota_reserve($1, '2026-12-22', 1, 1, 1, 1)", [U1]), /permission denied/);
      await assert.rejects(asRole(role, "select public.purge_usage(35)"), /permission denied/);
      await assert.rejects(asRole(role, "select public.quota_oos_count($1, '2026-12-22')", [U1]), /permission denied/);
      await assert.rejects(asRole(role, "select public.quota_oos_record($1, '2026-12-22')", [U1]), /permission denied/);
    });
  }

  it("le role service_role (fonction serveur) peut appeler les fonctions", async () => {
    await asRole("service_role", "select public.consents_get($1)", [U1]);
    await asRole("service_role", "select public.quota_oos_record($1, '2026-12-22')", [U1]);
    await asRole("service_role", "select public.quota_oos_count($1, '2026-12-22')", [U1]);
  });

  it("migration hors perimetre : nouvelle migration versionnee, additive (les anciennes ne la mentionnent pas)", () => {
    const files = readdirSync(MIGRATIONS_DIR).filter((f) => f.endsWith(".sql")).sort();
    assert.deepEqual(files, ["20261222120000_tables.sql", "20261222120100_functions.sql", "20261222120200_purge.sql", "20261222130000_out_of_scope.sql"]);
    for (const f of files.slice(0, 3)) assert.ok(!/out_of_scope|quota_oos/.test(readFileSync(join(MIGRATIONS_DIR, f), "utf8")), f);
    const added = readFileSync(join(MIGRATIONS_DIR, files[3]!), "utf8");
    assert.match(added, /alter table public\.usage_days add column out_of_scope_calls/);
    assert.ok(!/drop |truncate |delete from|update public/i.test(added.replace(/--.*$/gm, "")), "aucune suppression ni reecriture de donnees");
  });

  it("contraintes : type de consentement inconnu, version malformee, ligne sans decision, valeurs negatives", async () => {
    const ins = (kind: string, version: string, granted: string | null) =>
      db.query("insert into public.consents (user_id, kind, policy_version, granted_at) values ($1, $2, $3, $4)", [U1, kind, version, granted]);
    await assert.rejects(ins("autre_type", "v1", "2026-12-22T00:00:00Z"), /check/);
    await assert.rejects(ins("server_sync", "v 1; drop table x", "2026-12-22T00:00:00Z"), /check/);
    await assert.rejects(ins("server_sync", "v1", null), /check/);
    await assert.rejects(db.query("insert into public.usage_days (user_id, day, calls, cost_micro_usd) values ($1, '2026-12-22', -1, 0)", [U1]), /check/);
    await assert.rejects(db.query("insert into public.usage_days (user_id, day, out_of_scope_calls) values ($1, '2026-12-22', -1)", [U1]), /check/);
    await assert.rejects(db.query("insert into public.usage_global_days (day, cost_micro_usd) values ('2026-12-22', -5)"), /check/);
  });

  it("arguments invalides refuses par les fonctions", async () => {
    const rpc = pgRpc(db);
    await assert.rejects(rpc.call("quota_reserve", { p_user: U1, p_day: "2026-12-22", p_cost: -1, p_max_calls: 1, p_max_user_cost: 1, p_max_global_cost: 1 }), StorageError);
    await assert.rejects(rpc.call("quota_oos_record", { p_user: null, p_day: "2026-12-22" }), StorageError);
    await assert.rejects(rpc.call("consents_set", { p_user: U1, p_kinds: [], p_granted: [], p_policy: "v1", p_now: "2026-12-22T00:00:00Z" }), StorageError);
    await assert.rejects(rpc.call("consents_set", { p_user: U1, p_kinds: ["server_sync"], p_granted: [true, false], p_policy: "v1", p_now: "2026-12-22T00:00:00Z" }), StorageError);
  });
});

describe("compte supprime : cascade", () => {
  it("la suppression de l'utilisateur efface ses consentements et son usage, pas ceux des autres", async () => {
    const rpc = pgRpc(db);
    const consents = new PostgresConsentStore(rpc);
    const quota = new PostgresUsageStore(rpc, QUOTA);
    for (const u of [U1, U2]) {
      await consents.update(u, { ai_text_processing: true }, "v1", new Date(DAY).toISOString());
      await quota.reserve(u, DAY);
    }
    await db.query("delete from auth.users where id = $1", [U1]);
    assert.deepEqual(await consents.get(U1), {});
    assert.equal(await quota.remainingCalls(U1, DAY), QUOTA.maxAiCallsPerUserPerDay);
    assert.equal((await consents.get(U2)).ai_text_processing?.granted, true);
    await addUser(db, U1);
  });
  it("un jeton valide d'un compte supprime : la reservation echoue (StorageError), jamais de depense non comptee", async () => {
    const quota = new PostgresUsageStore(pgRpc(db), QUOTA);
    await assert.rejects(quota.reserve("bbbbbbbb-0000-4000-8000-00000000dead", DAY), StorageError);
  });
});

describe("purge", () => {
  const seed = async (): Promise<void> => {
    await db.exec(`
      insert into public.usage_days (user_id, day, calls, cost_micro_usd) values
        ('${U1}', current_date - 40, 3, 600), ('${U1}', current_date - 36, 1, 200),
        ('${U1}', current_date - 34, 2, 400), ('${U1}', current_date, 1, 200), ('${U2}', current_date - 100, 9, 9);
      insert into public.usage_global_days (day, calls, cost_micro_usd) values
        (current_date - 40, 3, 600), (current_date - 34, 2, 400), (current_date, 1, 200);
      insert into public.consents (user_id, kind, policy_version, granted_at) values ('${U1}', 'ai_text_processing', 'v1', now() - interval '400 days');
    `);
  };
  const counts = async () =>
    (await db.query<{ u: number; g: number; c: number }>(
      "select (select count(*)::int from public.usage_days) as u, (select count(*)::int from public.usage_global_days) as g, (select count(*)::int from public.consents) as c",
    )).rows[0]!;

  it("supprime les lignes de plus de 35 jours, garde les recentes et TOUS les consentements ; idempotente", async () => {
    await seed();
    const rpc = pgRpc(db);
    assert.equal(await rpc.call("purge_usage", { p_retention_days: 35 }), 4); // 3 par personne (40, 36 et 100 j) + 1 global (40 j)
    assert.deepEqual(await counts(), { u: 2, g: 2, c: 1 });
    assert.equal(await rpc.call("purge_usage", { p_retention_days: 35 }), 0);
    assert.deepEqual(await counts(), { u: 2, g: 2, c: 1 });
  });
  it("retention par defaut 35 jours ; une retention de moins de 2 jours est refusee (jour courant et veille intacts)", async () => {
    await seed();
    const rpc = pgRpc(db);
    await assert.rejects(rpc.call("purge_usage", { p_retention_days: 1 }), StorageError);
    await assert.rejects(rpc.call("purge_usage", { p_retention_days: 0 }), StorageError);
    assert.deepEqual(await counts(), { u: 5, g: 3, c: 1 });
    await db.exec("select public.purge_usage()");
    assert.deepEqual(await counts(), { u: 2, g: 2, c: 1 });
  });
});

describe("adaptateurs : aucune injection, validation des reponses", () => {
  it("identifiants non UUID refuses AVANT tout appel a la base", async () => {
    const rpc = pgRpc(db);
    const consents = new PostgresConsentStore(rpc);
    const quota = new PostgresUsageStore(rpc, QUOTA);
    for (const bad of ["'; drop table public.consents; --", "", "11111111-1111-4111-8111-11111111111", "x".repeat(5000)]) {
      await assert.rejects(consents.get(bad), StorageError);
      await assert.rejects(consents.update(bad, { server_sync: true }, "v1", new Date(DAY).toISOString()), StorageError);
      await assert.rejects(quota.reserve(bad, DAY), StorageError);
      await assert.rejects(quota.remainingCalls(bad, DAY), StorageError);
      await assert.rejects(quota.outOfScopeCount(bad, DAY), StorageError);
      await assert.rejects(quota.recordOutOfScope(bad, DAY), StorageError);
    }
    assert.equal(rpc.calls.length, 0);
    assert.equal(await tableCount(), 1);
  });
  it("une version de politique hostile n'atteint pas le SQL (parametre lie, contrainte CHECK en dernier rempart)", async () => {
    const consents = new PostgresConsentStore(pgRpc(db));
    await assert.rejects(consents.update(U1, { server_sync: true }, "v1'); drop table public.consents;--", new Date(DAY).toISOString()), StorageError);
    assert.equal(await tableCount(), 1);
  });
  it("toutes les valeurs passent en arguments nommes, jamais dans une requete construite", async () => {
    const rpc = pgRpc(db);
    const quota = new PostgresUsageStore(rpc, QUOTA);
    await quota.reserve(U1, DAY);
    assert.deepEqual(Object.keys(rpc.calls[0]!.args).sort(), ["p_cost", "p_day", "p_max_calls", "p_max_global_cost", "p_max_user_cost", "p_user"]);
    assert.equal(rpc.calls[0]!.args.p_cost, 2000);
    assert.equal(rpc.calls[0]!.args.p_max_user_cost, 1_000_000);
  });
  it("compteur hors perimetre : arguments nommes, reponses inattendues refusees", async () => {
    const rpc = pgRpc(db);
    const quota = new PostgresUsageStore(rpc, QUOTA);
    await quota.recordOutOfScope(U1, DAY);
    await quota.outOfScopeCount(U1, DAY);
    assert.deepEqual(rpc.calls.map((c) => [c.fn, Object.keys(c.args).sort()]), [["quota_oos_record", ["p_day", "p_user"]], ["quota_oos_count", ["p_day", "p_user"]]]);
    const weird = (value: unknown) => ({ calls: [], call: async () => value }) as never;
    for (const v of ["3", -1, 1.5, null, { n: 1 }]) {
      await assert.rejects(new PostgresUsageStore(weird(v), QUOTA).outOfScopeCount(U1, DAY), StorageError);
      await assert.rejects(new PostgresUsageStore(weird(v), QUOTA).recordOutOfScope(U1, DAY), StorageError);
    }
    await assert.rejects(new PostgresUsageStore(weird(0), QUOTA).recordOutOfScope(U1, DAY), StorageError, "un enregistrement retourne au moins 1");
  });
  it("une ecriture du compteur n'est jamais rejouee ; une lecture peut l'etre une fois", async () => {
    const seen: { fn: string; idempotent?: boolean | undefined }[] = [];
    const rpc = { call: async (fn: string, _a: unknown, o?: { idempotent?: boolean }) => (seen.push({ fn, idempotent: o?.idempotent }), 1) } as never;
    const q = new PostgresUsageStore(rpc, QUOTA);
    await q.recordOutOfScope(U1, DAY);
    await q.outOfScopeCount(U1, DAY);
    assert.deepEqual(seen, [{ fn: "quota_oos_record", idempotent: undefined }, { fn: "quota_oos_count", idempotent: true }]);
  });
  it("reponse inattendue de la base : StorageError (jamais crue sur parole)", async () => {
    const weird = (value: unknown) => ({ calls: [], call: async () => value }) as never;
    await assert.rejects(new PostgresUsageStore(weird({ ok: "oui" }), QUOTA).reserve(U1, DAY), StorageError);
    await assert.rejects(new PostgresUsageStore(weird({ ok: false, reason: "inconnue" }), QUOTA).reserve(U1, DAY), StorageError);
    await assert.rejects(new PostgresUsageStore(weird("x"), QUOTA).remainingCalls(U1, DAY), StorageError);
    await assert.rejects(new PostgresConsentStore(weird({})).get(U1), StorageError);
    await assert.rejects(new PostgresConsentStore(weird([{ kind: "server_sync", granted: "oui" }])).get(U1), StorageError);
  });
});

describe("parcours HTTP complet sur la base (stockage Postgres, faux modele)", () => {
  const env = { ...BASE_ENV, STORAGE_BACKEND: "postgres", SUPABASE_URL: "https://projet-test.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-key-de-test-0000", QUOTA_USER_CALLS_PER_DAY: "2" };
  const boot = (model = fakeModel()) => {
    const rpc = pgRpc(db);
    const built = buildApp(env, { rpc, modelCaller: model, now: () => NOW, logger: { log: () => {} } });
    return { ...built, rpc, model };
  };
  const auth = { "content-type": "application/json", authorization: `Bearer ${token()}` };
  const turn = (app: ReturnType<typeof boot>["app"], message: string) =>
    app.request("/v1/assistant/turn", { method: "POST", headers: auth, body: JSON.stringify(turnBody(message)) });

  it("consentement requis, persiste en base, puis tour accepte ; quota decompte en base ; le message n'est stocke nulle part", async () => {
    const { app, model } = boot();
    const secret = "Ajoute appeler le plombier demain (phrase-secrete-xyz)";
    assert.equal((await turn(app, secret)).status, 403);
    const put = await app.request("/v1/consents", { method: "PUT", headers: auth, body: JSON.stringify({ ai_text_processing: true, policy_version: "2026-12-01" }) });
    assert.equal(put.status, 200);
    const row = (await db.query<{ kind: string; policy_version: string }>("select kind, policy_version from public.consents")).rows;
    assert.deepEqual(row, [{ kind: "ai_text_processing", policy_version: "2026-12-01" }]);

    // Nouvelle instance (= redemarrage a froid) : l'etat vient de la base.
    const second = boot(model);
    const r1 = await turn(second.app, secret);
    assert.equal(r1.status, 200);
    assert.equal(r1.headers.get("x-quota-remaining"), "1");
    assert.equal(model.calls, 1);
    const r2 = await turn(boot(model).app, `${secret} bis`);
    assert.equal(r2.status, 200);
    const r3 = await turn(boot(model).app, `${secret} ter`);
    assert.equal(r3.status, 429);
    assert.equal(model.calls, 2, "le troisieme tour est refuse AVANT l'appel au modele");

    const usage = (await db.query<{ calls: number; cost_micro_usd: string }>("select calls, cost_micro_usd::text from public.usage_days")).rows;
    assert.equal(usage.length, 1);
    assert.equal(usage[0]!.calls, 2);
    // Aucune table ne contient le texte de la personne (ni la reponse du modele).
    const dump = JSON.stringify([
      (await db.query("select * from public.consents")).rows,
      (await db.query("select * from public.usage_days")).rows,
      (await db.query("select * from public.usage_global_days")).rows,
    ]);
    assert.ok(!dump.includes("phrase-secrete") && !dump.includes("plombier"));
  });

  it("hors perimetre : phrase fixe, compteur en base, pause qui survit au redemarrage, aucun texte stocke", async () => {
    const out = (kind: string) => ({ schema_version: 1, scope: "out_of_scope", out_of_scope_kind: kind, reply: "", actions: [], clarification: null });
    const model = fakeModel(() => ({ ok: true, content: JSON.stringify(out("knowledge")), usage: { inputTokens: 900, outputTokens: 30, costUsd: 0.0001 }, latencyMs: 5, mode: "json_schema" }));
    const e = { ...env, QUOTA_USER_CALLS_PER_DAY: "10", QUOTA_OUT_OF_SCOPE_PER_DAY: "2", RATE_LIMIT_TURN_PER_MINUTE: "100" };
    const rpc = pgRpc(db);
    const boot2 = () => buildApp(e, { rpc, modelCaller: model, now: () => NOW, logger: { log: () => {} } });
    await new PostgresConsentStore(rpc).update(USER, { ai_text_processing: true }, "2026-12-01", new Date(NOW).toISOString());
    const secret = "capitale-secrete-xyz";
    const r1 = await turn(boot2().app, `Quelle est la ${secret} de l'Australie ?`);
    assert.equal(r1.status, 200);
    const b1 = await r1.json();
    assert.equal(b1.meta.scope, "out_of_scope");
    assert.ok(!JSON.stringify(b1).includes(secret));
    assert.equal((await turn(boot2().app, `Et la ${secret} de la France ?`)).status, 200);
    // Nouvelle instance : la pause vient de la base.
    const r3 = await turn(boot2().app, "Ajoute appeler le plombier demain");
    assert.equal(r3.status, 429);
    assert.equal((await r3.json()).error.code, "assistant_paused");
    assert.equal(model.calls, 2);
    const row = (await db.query<{ calls: number; out_of_scope_calls: number }>("select calls, out_of_scope_calls from public.usage_days")).rows;
    assert.deepEqual(row, [{ calls: 2, out_of_scope_calls: 2 }]);
    const dump = JSON.stringify([(await db.query("select * from public.consents")).rows, (await db.query("select * from public.usage_days")).rows, (await db.query("select * from public.usage_global_days")).rows]);
    assert.ok(!dump.includes(secret) && !dump.includes("Australie"));
  });

  it("stockage des quotas en panne : 503 ai_unavailable, aucun appel au modele ; consentements en panne : 500 sans detail", async () => {
    const model = fakeModel();
    const rpc = pgRpc(db);
    const consents = new PostgresConsentStore(rpc);
    await consents.update(USER, { ai_text_processing: true }, "2026-12-01", new Date(NOW).toISOString());
    const { app } = buildApp(env, {
      rpc: { call: (fn, args, o) => (fn.startsWith("quota_") ? Promise.reject(new StorageError(fn, 500)) : rpc.call(fn, args, o)) },
      modelCaller: model,
      now: () => NOW,
      logger: { log: () => {} },
    });
    const r = await turn(app, "Ajoute appeler le plombier demain");
    assert.equal(r.status, 503);
    const body = await r.json();
    assert.equal(body.error.code, "ai_unavailable");
    assert.equal(body.error.retryable, true);
    assert.equal(model.calls, 0);

    const down = buildApp(env, { rpc: { call: async (fn) => { throw new StorageError(fn, 500); } }, modelCaller: model, now: () => NOW, logger: { log: () => {} } });
    const r2 = await down.app.request("/v1/consents", { headers: auth });
    assert.equal(r2.status, 500);
    const text = await r2.text();
    assert.equal(JSON.parse(text).error.code, "internal_error");
    assert.ok(!/storage|rpc|supabase|service-key/i.test(text));
  });
});
