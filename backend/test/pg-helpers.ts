import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { PGlite } from "@electric-sql/pglite";
import { StorageError, type Rpc, type RpcArgs } from "../src/storage/rpc.ts";

export const MIGRATIONS_DIR = fileURLToPath(new URL("../supabase/migrations/", import.meta.url));

/**
 * Environnement Postgres LOCAL (PGlite : vrai moteur Postgres compile en WASM, en memoire, aucun reseau) qui
 * reproduit ce que Supabase fournit avant nos migrations : roles anon / authenticated / service_role (ce dernier
 * contourne RLS), table auth.users, et les privileges par defaut accordes aux nouvelles tables et fonctions
 * (c'est ce que nos migrations doivent retirer).
 */
const SUPABASE_PRELUDE = `
  create role anon nologin;
  create role authenticated nologin;
  create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (id uuid primary key);
  grant usage on schema public to anon, authenticated, service_role;
  grant usage on schema auth to service_role;
  alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
  alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
`;

export async function createDb(): Promise<PGlite> {
  const db = new PGlite();
  await db.exec(SUPABASE_PRELUDE);
  const files = readdirSync(MIGRATIONS_DIR)
    .filter((f) => f.endsWith(".sql"))
    .sort();
  for (const f of files) await db.exec(readFileSync(join(MIGRATIONS_DIR, f), "utf8"));
  return db;
}

export async function addUser(db: PGlite, id: string): Promise<void> {
  await db.query("insert into auth.users (id) values ($1) on conflict do nothing", [id]);
}

/** Vide les tables de l'application (les utilisateurs de test restent). */
export async function resetTables(db: PGlite): Promise<void> {
  await db.exec("truncate public.consents, public.usage_days, public.usage_global_days");
}

/**
 * Faux `Rpc` : execute la VRAIE fonction SQL, avec les droits du role `service_role` (comme la fonction serveur),
 * en notation nommee et parametres lies. Conserve la liste des appels pour les assertions.
 */
export function pgRpc(db: PGlite): Rpc & { calls: { fn: string; args: RpcArgs }[] } {
  const calls: { fn: string; args: RpcArgs }[] = [];
  return {
    calls,
    async call(fn, args) {
      calls.push({ fn, args });
      const keys = Object.keys(args);
      const sql = `select public.${fn}(${keys.map((k, i) => `${k} => $${i + 1}`).join(", ")}) as r`;
      try {
        return await db.transaction(async (tx) => {
          await tx.exec("set local role service_role");
          const res = await tx.query<{ r: unknown }>(sql, keys.map((k) => args[k]));
          const v = res.rows[0]?.r;
          return typeof v === "bigint" ? Number(v) : v === undefined || v === "" ? null : v;
        });
      } catch {
        throw new StorageError(fn, 500);
      }
    },
  };
}
