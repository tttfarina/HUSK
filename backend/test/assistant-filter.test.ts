import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { containsLink, containsPhoneNumber, forbiddenContent, hasUnsafeChars, singleLine, tidyText } from "../src/contract/content-filter.ts";

describe("filtre de contenu : liens", () => {
  for (const s of ["https://evil.example/x", "http://a.b", "va sur www.exemple.fr", "voir exemple.com", "rdv.fr", "[clic](x)", "<a href=x>", "<script>", "mailto:a@b.co", "javascript:alert(1)", "login.xyz"]) {
    it(`refuse : ${s}`, () => assert.equal(containsLink(s), true));
  }
  for (const s of ["Appeler la banque demain", "Réviser le chapitre 3", "Il est 14h30, c'est ok.", "rapport.pdf", "a < b mais b > c", "Dr. Martin à 15h"]) {
    it(`accepte : ${s}`, () => assert.equal(containsLink(s), false));
  }
});

describe("filtre de contenu : numeros de telephone", () => {
  for (const s of ["06 12 34 56 78", "0612345678", "+33 6 12 34 56 78", "(555) 123-4567 ", "4111 1111 1111 1111", "06.12.34.56.78"]) {
    it(`refuse : ${s}`, () => assert.equal(containsPhoneNumber(s), true));
  }
  // Les dates ne sont pas des numeros.
  for (const s of ["le 15.12.2026", "2026-12-15", "15/12/2026 14:30", "rdv 12 janvier 2027 a 10h", "3 fois par semaine, 45 minutes", "il y a 12 3 pommes"]) {
    it(`accepte : ${s}`, () => assert.equal(containsPhoneNumber(s), false));
  }
});

describe("filtre de contenu : divers", () => {
  it("caracteres dangereux (controle, bidi, largeur nulle)", () => {
    for (const c of ["\u0000", "\u202E", "\u200B", "\u0007", "\uFEFF"]) assert.equal(hasUnsafeChars(`a${c}b`), true);
    assert.equal(hasUnsafeChars("ligne\nsuivante\tok"), false);
  });
  it("forbiddenContent indique le genre", () => {
    assert.equal(forbiddenContent("ok"), null);
    assert.equal(forbiddenContent("a@b.fr"), "email");
    assert.equal(forbiddenContent("https://x.io"), "link");
    assert.equal(forbiddenContent("0612345678"), "phone");
    assert.equal(forbiddenContent("a\u202Eb"), "unsafe_chars");
  });
  it("nettoyage des espaces", () => {
    assert.equal(singleLine("  a \n b\t c "), "a b c");
    assert.equal(tidyText("a  \r\n\r\n\r\n\r\nb "), "a\n\nb");
  });
  it("entrees hostiles : temps lineaire", () => {
    for (const s of ["a".repeat(100_000), "1 ".repeat(50_000), "a.".repeat(50_000), "<".repeat(50_000), "-".repeat(100_000) + "x"]) {
      const t = performance.now();
      forbiddenContent(s);
      assert.ok(performance.now() - t < 200, "trop lent");
    }
  });
});
