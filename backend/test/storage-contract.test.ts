import assert from "node:assert/strict";
import { after, before, beforeEach, describe, it } from "node:test";
import type { PGlite } from "@electric-sql/pglite";
import { MemoryConsentStore, type ConsentStore } from "../src/http/consent.ts";
import { DEFAULT_MAX_OUT_OF_SCOPE_PER_DAY, outOfScopeLimit, QuotaTracker, type QuotaConfig, type QuotaStore } from "../src/service/usage.ts";
import { PostgresConsentStore } from "../src/storage/postgres-consent.ts";
import { PostgresUsageStore } from "../src/storage/postgres-usage.ts";
import { addUser, createDb, pgRpc, resetTables } from "./pg-helpers.ts";

/**
 * Contrat commun : les MEMES tests sont executes sur l'implementation memoire et sur l'implementation Postgres (les
 * vraies fonctions SQL des migrations, executees par PGlite). Tout comportement decide ici doit etre identique.
 */

const DAY = Date.UTC(2026, 11, 22, 15, 30);
const NEXT_DAY = DAY + 86_400_000;
const uid = (n: number): string => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
const USERS = Array.from({ length: 40 }, (_, i) => uid(i + 1));
const [A, B] = USERS as [string, string];

const cfg = (over: Partial<QuotaConfig> = {}): QuotaConfig => ({
  maxAiCallsPerUserPerDay: 3,
  maxCostUsdPerUserPerDay: 1,
  maxCostUsdGlobalPerDay: 1,
  assumedCostUsdPerCall: 0.002,
  ...over,
});

interface Impl {
  name: string;
  consents(): ConsentStore;
  quota(config: QuotaConfig): QuotaStore;
}

const near = (a: number, b: number): void => assert.ok(Math.abs(a - b) < 1e-9, `${a} != ${b}`);

function suite(impl: () => Impl): void {
  describe("consentements", () => {
    const NOW1 = new Date(DAY).toISOString();
    const NOW2 = new Date(DAY + 60_000).toISOString();

    it("aucun consentement au depart", async () => {
      assert.deepEqual(await impl().consents().get(A), {});
    });
    it("octroi : etat renvoye = etat relu, date et version fournies par le serveur", async () => {
      const s = impl().consents();
      const out = await s.update(A, { ai_text_processing: true }, "2026-12-01", NOW1);
      assert.deepEqual(out, { ai_text_processing: { granted: true, updated_at: NOW1, policy_version: "2026-12-01" } });
      assert.deepEqual(await s.get(A), out);
    });
    it("retrait puis nouvel octroi : la derniere decision gagne, date et version mises a jour", async () => {
      const s = impl().consents();
      await s.update(A, { ai_text_processing: true }, "2026-12-01", NOW1);
      const revoked = await s.update(A, { ai_text_processing: false }, "2026-12-02", NOW2);
      assert.deepEqual(revoked.ai_text_processing, { granted: false, updated_at: NOW2, policy_version: "2026-12-02" });
      const again = await s.update(A, { ai_text_processing: true }, "2026-12-03", new Date(DAY + 120_000).toISOString());
      assert.equal(again.ai_text_processing?.granted, true);
      assert.equal(again.ai_text_processing?.policy_version, "2026-12-03");
    });
    it("retrait sans octroi prealable : enregistre comme refus", async () => {
      const out = await impl().consents().update(A, { server_sync: false }, "2026-12-01", NOW1);
      assert.deepEqual(out.server_sync, { granted: false, updated_at: NOW1, policy_version: "2026-12-01" });
    });
    it("mise a jour partielle : les autres types ne bougent pas", async () => {
      const s = impl().consents();
      await s.update(A, { ai_text_processing: true, server_sync: true }, "2026-12-01", NOW1);
      const out = await s.update(A, { server_sync: false }, "2026-12-02", NOW2);
      assert.equal(out.ai_text_processing?.granted, true);
      assert.equal(out.ai_text_processing?.updated_at, NOW1);
      assert.equal(out.ai_text_processing?.policy_version, "2026-12-01");
      assert.equal(out.server_sync?.granted, false);
    });
    it("patch vide : etat courant inchange", async () => {
      const s = impl().consents();
      await s.update(A, { ai_text_processing: true }, "2026-12-01", NOW1);
      assert.deepEqual(await s.update(A, {}, "2026-12-09", NOW2), await s.get(A));
    });
    it("personnes isolees", async () => {
      const s = impl().consents();
      await s.update(A, { ai_text_processing: true }, "2026-12-01", NOW1);
      assert.deepEqual(await s.get(B), {});
    });
  });

  describe("quotas : reservation, plafonds", () => {
    it("plafond d'appels par personne", async () => {
      const q = impl().quota(cfg());
      for (let i = 0; i < 3; i++) assert.equal((await q.reserve(A, DAY)).ok, true);
      assert.deepEqual(await q.reserve(A, DAY), { ok: false, reason: "user_calls" });
      assert.equal(await q.remainingCalls(A, DAY), 0);
      assert.equal(await q.remainingCalls(B, DAY), 3);
    });
    it("plafond de cout par personne", async () => {
      const q = impl().quota(cfg({ maxAiCallsPerUserPerDay: 100, maxCostUsdPerUserPerDay: 0.005 }));
      assert.equal((await q.reserve(A, DAY)).ok, true);
      assert.equal((await q.reserve(A, DAY)).ok, true);
      assert.deepEqual(await q.reserve(A, DAY), { ok: false, reason: "user_cost" });
      assert.equal((await q.reserve(B, DAY)).ok, true, "une autre personne n'est pas touchee");
    });
    it("plafond de cout global", async () => {
      const q = impl().quota(cfg({ maxAiCallsPerUserPerDay: 100, maxCostUsdGlobalPerDay: 0.005 }));
      assert.equal((await q.reserve(A, DAY)).ok, true);
      assert.equal((await q.reserve(B, DAY)).ok, true);
      assert.deepEqual(await q.reserve(USERS[2]!, DAY), { ok: false, reason: "global_cost" });
      near(await q.globalCost(DAY), 0.004);
    });
    it("ordre des refus : appels, puis cout personne, puis cout global", async () => {
      const q = impl().quota(cfg({ maxAiCallsPerUserPerDay: 1, maxCostUsdPerUserPerDay: 0.002, maxCostUsdGlobalPerDay: 0.002 }));
      assert.equal((await q.reserve(A, DAY)).ok, true);
      assert.deepEqual(await q.reserve(A, DAY), { ok: false, reason: "user_calls" });
      const q2 = impl().quota(cfg({ maxAiCallsPerUserPerDay: 5, maxCostUsdPerUserPerDay: 0.002, maxCostUsdGlobalPerDay: 0.002 }));
      // Autre jour : en base, les compteurs du premier cas (meme base) ne doivent pas intervenir.
      assert.equal((await q2.reserve(USERS[5]!, NEXT_DAY)).ok, true);
      assert.deepEqual(await q2.reserve(USERS[5]!, NEXT_DAY), { ok: false, reason: "user_cost" });
    });
    it("une reservation refusee ne consomme rien", async () => {
      const q = impl().quota(cfg({ maxAiCallsPerUserPerDay: 1 }));
      await q.reserve(A, DAY);
      await q.reserve(A, DAY);
      await q.reserve(A, DAY);
      near(await q.globalCost(DAY), 0.002);
    });
    it("plafond a zero : tout est refuse", async () => {
      const q = impl().quota(cfg({ maxAiCallsPerUserPerDay: 0 }));
      assert.deepEqual(await q.reserve(A, DAY), { ok: false, reason: "user_calls" });
    });
    it("compteurs par jour UTC : le lendemain repart de zero, la veille reste", async () => {
      const q = impl().quota(cfg());
      for (let i = 0; i < 3; i++) await q.reserve(A, DAY);
      assert.equal((await q.reserve(A, NEXT_DAY)).ok, true);
      assert.equal(await q.remainingCalls(A, NEXT_DAY), 2);
    });
  });

  describe("quotas : reglement, remboursement, idempotence", () => {
    it("reglement au cout reel (plus bas) : libere du budget", async () => {
      const q = impl().quota(cfg({ maxAiCallsPerUserPerDay: 100, maxCostUsdPerUserPerDay: 0.005 }));
      const a = await q.reserve(A, DAY);
      await q.reserve(A, DAY);
      assert.deepEqual(await q.reserve(A, DAY), { ok: false, reason: "user_cost" });
      assert.ok(a.ok);
      assert.equal(await q.settle(a.reservation, 0), 0);
      assert.equal((await q.reserve(A, DAY)).ok, true);
      near(await q.globalCost(DAY), 0.004);
    });
    it("reglement au cout reel (plus haut) : le surplus compte, jusqu'au plafond global", async () => {
      const q = impl().quota(cfg({ maxCostUsdGlobalPerDay: 0.01 }));
      const a = await q.reserve(A, DAY);
      assert.ok(a.ok);
      assert.equal(await q.settle(a.reservation, 0.009), 0.009);
      near(await q.globalCost(DAY), 0.009);
      assert.deepEqual(await q.reserve(B, DAY), { ok: false, reason: "global_cost" });
    });
    it("cout inconnu (null) : le cout suppose reste", async () => {
      const q = impl().quota(cfg());
      const a = await q.reserve(A, DAY);
      assert.ok(a.ok);
      assert.equal(await q.settle(a.reservation, null), 0.002);
      near(await q.globalCost(DAY), 0.002);
    });
    it("remboursement : rend l'appel et le cout", async () => {
      const q = impl().quota(cfg());
      const a = await q.reserve(A, DAY);
      assert.ok(a.ok);
      assert.equal(await q.remainingCalls(A, DAY), 2);
      await q.refund(a.reservation);
      assert.equal(await q.remainingCalls(A, DAY), 3);
      near(await q.globalCost(DAY), 0);
    });
    it("idempotence : regler deux fois, rendre deux fois, regler apres rendre, rendre apres regler", async () => {
      const q = impl().quota(cfg());
      const [a, b, c, d] = [await q.reserve(A, DAY), await q.reserve(A, DAY), await q.reserve(B, DAY), await q.reserve(B, DAY)];
      assert.ok(a.ok && b.ok && c.ok && d.ok);
      near(await q.globalCost(DAY), 0.008);
      await q.settle(a.reservation, 0.001);
      await q.settle(a.reservation, 0.5); // second reglement : sans effet
      near(await q.globalCost(DAY), 0.007);
      await q.refund(b.reservation);
      await q.refund(b.reservation); // second remboursement : sans effet
      near(await q.globalCost(DAY), 0.005);
      assert.equal(await q.remainingCalls(A, DAY), 2);
      await q.refund(c.reservation);
      await q.settle(c.reservation, 0.9); // apres remboursement : sans effet
      await q.settle(d.reservation, 0.002);
      await q.refund(d.reservation); // apres reglement : sans effet
      near(await q.globalCost(DAY), 0.003);
      assert.equal(await q.remainingCalls(B, DAY), 2);
    });
    it("les compteurs ne deviennent jamais negatifs", async () => {
      const q = impl().quota(cfg());
      const a = await q.reserve(A, DAY);
      assert.ok(a.ok);
      await q.refund(a.reservation);
      assert.equal(await q.remainingCalls(A, DAY), 3);
      near(await q.globalCost(DAY), 0);
    });
    it("reglement apres changement de jour : le jour courant n'est pas touche", async () => {
      const q = impl().quota(cfg());
      const old = await q.reserve(A, DAY);
      await q.reserve(A, NEXT_DAY);
      assert.ok(old.ok);
      await q.settle(old.reservation, 0.1);
      near(await q.globalCost(NEXT_DAY), 0.002);
      assert.equal(await q.remainingCalls(A, NEXT_DAY), 2);
    });
  });

  describe("quotas : demandes hors perimetre (pause de l'assistant en ligne)", () => {
    it("zero au depart ; +1 par enregistrement ; le total du jour est retourne", async () => {
      const q = impl().quota(cfg());
      assert.equal(await q.outOfScopeCount(A, DAY), 0);
      assert.equal(await q.recordOutOfScope(A, DAY), 1);
      assert.equal(await q.recordOutOfScope(A, DAY), 2);
      assert.equal(await q.recordOutOfScope(A, DAY), 3);
      assert.equal(await q.outOfScopeCount(A, DAY), 3);
    });
    it("par personne : une autre personne n'est pas touchee", async () => {
      const q = impl().quota(cfg());
      await q.recordOutOfScope(A, DAY);
      await q.recordOutOfScope(A, DAY);
      assert.equal(await q.outOfScopeCount(B, DAY), 0);
      assert.equal(await q.recordOutOfScope(B, DAY), 1);
      assert.equal(await q.outOfScopeCount(A, DAY), 2);
    });
    it("par jour UTC : le lendemain repart de zero, la veille reste", async () => {
      const q = impl().quota(cfg());
      await q.recordOutOfScope(A, DAY);
      await q.recordOutOfScope(A, DAY);
      assert.equal(await q.outOfScopeCount(A, NEXT_DAY), 0);
      assert.equal(await q.recordOutOfScope(A, NEXT_DAY), 1);
      assert.equal(await q.outOfScopeCount(A, NEXT_DAY), 1);
    });
    it("independant des appels et des couts : ni reservation, ni cout, ni compteur global ne bougent", async () => {
      const q = impl().quota(cfg());
      await q.recordOutOfScope(A, DAY);
      await q.recordOutOfScope(A, DAY);
      assert.equal(await q.remainingCalls(A, DAY), 3);
      near(await q.globalCost(DAY), 0);
      const r = await q.reserve(A, DAY);
      assert.ok(r.ok);
      assert.equal(await q.outOfScopeCount(A, DAY), 2);
      assert.equal(await q.remainingCalls(A, DAY), 2);
    });
    it("reglement et remboursement ne touchent pas au compteur hors perimetre", async () => {
      const q = impl().quota(cfg());
      const a = await q.reserve(A, DAY);
      const b = await q.reserve(A, DAY);
      assert.ok(a.ok && b.ok);
      await q.recordOutOfScope(A, DAY);
      await q.settle(a.reservation, 0.001);
      await q.refund(b.reservation);
      assert.equal(await q.outOfScopeCount(A, DAY), 1);
      assert.equal(await q.remainingCalls(A, DAY), 2);
    });
    it("un enregistrement sans reservation prealable est compte (la ligne est creee)", async () => {
      const q = impl().quota(cfg());
      assert.equal(await q.recordOutOfScope(USERS[9]!, DAY), 1);
      assert.equal(await q.remainingCalls(USERS[9]!, DAY), 3);
    });
    it("30 enregistrements simultanes : total exact", async () => {
      const q = impl().quota(cfg());
      await Promise.all(Array.from({ length: 30 }, () => q.recordOutOfScope(A, DAY)));
      assert.equal(await q.outOfScopeCount(A, DAY), 30);
    });
    it("plafond : 5 par defaut, configurable", () => {
      assert.equal(DEFAULT_MAX_OUT_OF_SCOPE_PER_DAY, 5);
      assert.equal(outOfScopeLimit(cfg()), 5);
      assert.equal(outOfScopeLimit(cfg({ maxOutOfScopePerDay: 2 })), 2);
    });
  });

  describe("quotas : concurrence (reservations simultanees)", () => {
    it("25 reservations simultanees d'une personne, plafond 5 : exactement 5 acceptees", async () => {
      const q = impl().quota(cfg({ maxAiCallsPerUserPerDay: 5 }));
      const r = await Promise.all(Array.from({ length: 25 }, () => q.reserve(A, DAY)));
      assert.equal(r.filter((x) => x.ok).length, 5);
      assert.ok(r.filter((x) => !x.ok).every((x) => !x.ok && x.reason === "user_calls"));
      assert.equal(await q.remainingCalls(A, DAY), 0);
    });
    it("30 personnes simultanees, plafond global de 7 appels : exactement 7 acceptees", async () => {
      const q = impl().quota(cfg({ maxCostUsdGlobalPerDay: 0.014 }));
      const r = await Promise.all(USERS.slice(0, 30).map((u) => q.reserve(u, DAY)));
      assert.equal(r.filter((x) => x.ok).length, 7);
      assert.ok(r.filter((x) => !x.ok).every((x) => !x.ok && x.reason === "global_cost"));
      near(await q.globalCost(DAY), 0.014);
    });
    it("reservations, reglements et remboursements melanges : les comptes restent exacts", async () => {
      const q = impl().quota(cfg({ maxAiCallsPerUserPerDay: 100, maxCostUsdGlobalPerDay: 100, maxCostUsdPerUserPerDay: 100 }));
      const res = await Promise.all(USERS.slice(0, 20).map((u) => q.reserve(u, DAY)));
      await Promise.all(
        res.map((r, i) => {
          assert.ok(r.ok);
          return i % 2 === 0 ? q.refund(r.reservation) : q.settle(r.reservation, 0.001);
        }),
      );
      near(await q.globalCost(DAY), 10 * 0.001);
    });
  });
}

describe("contrat de stockage : memoire", () => {
  suite(() => ({ name: "memory", consents: () => new MemoryConsentStore(), quota: (c) => new QuotaTracker(c) }));
});

describe("contrat de stockage : Postgres (fonctions SQL reelles, PGlite)", () => {
  let db: PGlite;
  before(async () => {
    db = await createDb();
    for (const u of USERS) await addUser(db, u);
  });
  beforeEach(async () => {
    await resetTables(db);
  });
  after(async () => {
    await db.close();
  });
  suite(() => ({
    name: "postgres",
    consents: () => new PostgresConsentStore(pgRpc(db)),
    quota: (c) => new PostgresUsageStore(pgRpc(db), c),
  }));
});
