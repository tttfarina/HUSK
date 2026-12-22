import assert from "node:assert/strict";
import { createSign, generateKeyPairSync, sign as cryptoSign } from "node:crypto";
import { describe, it } from "node:test";
import { createJwtAuthenticator } from "../src/http/auth.ts";
import { NOW, SECRET, signHs256, token, USER } from "./assistant-helpers.ts";

const auth = createJwtAuthenticator({ hs256Secret: SECRET });
const verify = (a: string | undefined, authn = auth) => authn.verify(a, NOW);
const bearer = (t: string) => `Bearer ${t}`;
const exp = Math.floor(NOW / 1000) + 3600;
const claims = (over: Record<string, unknown> = {}) => ({ sub: USER, aud: "authenticated", role: "authenticated", is_anonymous: true, exp, ...over });
const b64 = (o: unknown) => Buffer.from(JSON.stringify(o)).toString("base64url");

describe("authentification : jetons Supabase (anonymes inclus)", () => {
  it("accepte un jeton HS256 valide et renvoie l'identifiant du jeton", async () => {
    const id = await verify(bearer(token()));
    assert.deepEqual(id, { userId: USER, anonymous: true });
  });
  it("refuse l'absence d'en-tete, un schema autre que Bearer, un jeton mal forme", async () => {
    for (const h of [undefined, "", "Basic abc", "Bearer", "Bearer a.b", `Bearer ${token()}x y`, "Bearer " + "a".repeat(5000) + ".b.c"]) assert.equal(await verify(h), null);
  });
  it("refuse une mauvaise signature ou un mauvais secret", async () => {
    assert.equal(await verify(bearer(signHs256(claims(), "autre-secret"))), null);
    const t = token();
    assert.equal(await verify(bearer(t.slice(0, -2) + (t.endsWith("AA") ? "BB" : "AA"))), null);
  });
  it("refuse un jeton expire (tolerance 30 s), pas encore valide, mauvaise audience, mauvais emetteur", async () => {
    assert.equal(await verify(bearer(signHs256(claims({ exp: Math.floor(NOW / 1000) - 60 })))), null);
    assert.notEqual(await verify(bearer(signHs256(claims({ exp: Math.floor(NOW / 1000) - 10 })))), null);
    assert.equal(await verify(bearer(signHs256(claims({ nbf: Math.floor(NOW / 1000) + 600 })))), null);
    assert.equal(await verify(bearer(signHs256(claims({ aud: "autre" })))), null);
    const strict = createJwtAuthenticator({ hs256Secret: SECRET, issuer: "https://p.supabase.co/auth/v1" });
    assert.equal(await verify(bearer(token()), strict), null);
    assert.notEqual(await verify(bearer(signHs256(claims({ iss: "https://p.supabase.co/auth/v1" }))), strict), null);
  });
  it("refuse la cle publique « anon » (role anon, sans sub) et un sub qui n'est pas un UUID", async () => {
    assert.equal(await verify(bearer(signHs256({ role: "anon", iss: "supabase", exp, aud: "authenticated" }))), null);
    assert.equal(await verify(bearer(signHs256(claims({ role: "anon" })))), null);
    assert.equal(await verify(bearer(signHs256(claims({ sub: "admin" })))), null);
    assert.equal(await verify(bearer(signHs256(claims({ exp: undefined })))), null);
  });
  it("refuse alg none et tout algorithme non configure", async () => {
    const none = `${b64({ alg: "none", typ: "JWT" })}.${b64(claims())}.`;
    assert.equal(await verify(`Bearer ${none}`), null);
    const hs512 = signHs256(claims(), SECRET, { alg: "HS512", typ: "JWT" });
    assert.equal(await verify(bearer(hs512)), null);
  });
  it("confusion d'algorithme : un jeton HS256 signe avec la cle publique n'est pas accepte quand seules des cles asymetriques sont configurees", async () => {
    const { publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
    const jwk = publicKey.export({ format: "jwk" });
    const asym = createJwtAuthenticator({ jwks: [jwk] });
    assert.equal(await verify(bearer(signHs256(claims(), JSON.stringify(jwk))), asym), null);
    assert.equal(await verify(bearer(token()), asym), null);
  });
  it("accepte ES256 (signature P1363) et RS256 via JWKS, avec kid", async () => {
    const ec = generateKeyPairSync("ec", { namedCurve: "P-256" });
    const rsa = generateKeyPairSync("rsa", { modulusLength: 2048 });
    const jwks = [{ ...ec.publicKey.export({ format: "jwk" }), kid: "ec1" }, { ...rsa.publicKey.export({ format: "jwk" }), kid: "rsa1" }];
    const a = createJwtAuthenticator({ jwks });
    const mint = (alg: "ES256" | "RS256", kid: string, key: any, c = claims()) => {
      const data = `${b64({ alg, typ: "JWT", kid })}.${b64(c)}`;
      const sig = alg === "ES256" ? cryptoSign("sha256", Buffer.from(data), { key, dsaEncoding: "ieee-p1363" }) : createSign("sha256").update(data).sign(key);
      return `${data}.${sig.toString("base64url")}`;
    };
    assert.deepEqual(await verify(bearer(mint("ES256", "ec1", ec.privateKey)), a), { userId: USER, anonymous: true });
    assert.deepEqual(await verify(bearer(mint("RS256", "rsa1", rsa.privateKey)), a), { userId: USER, anonymous: true });
    // Mauvais kid, autre cle, jeton expire.
    assert.equal(await verify(bearer(mint("ES256", "rsa1", ec.privateKey)), a), null);
    const other = generateKeyPairSync("ec", { namedCurve: "P-256" });
    assert.equal(await verify(bearer(mint("ES256", "ec1", other.privateKey)), a), null);
    assert.equal(await verify(bearer(mint("ES256", "ec1", ec.privateKey, claims({ exp: 1 }))), a), null);
  });
});
