import { containsEmail } from "./request.ts";

/**
 * Filtres de contenu deterministes, utilises sur les textes de l'assistant (entrees minimisees ET sorties du
 * modele). Les appelants limitent d'abord la longueur ; aucune regex a retour arriere catastrophique.
 */

// Caracteres de controle (hors \n et \t), formats invisibles et inversion bidirectionnelle.
const UNSAFE_CHARS = /[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u200B-\u200F\u2028\u2029\u202A-\u202E\u2060-\u2069\uFEFF]/;

export function hasUnsafeChars(s: string): boolean {
  return UNSAFE_CHARS.test(s);
}

const TLDS =
  "com|net|org|fr|io|app|dev|co|me|ly|xyz|ru|cn|tk|info|biz|eu|de|uk|us|ch|be|it|es|ai|gg|to|cc|tv|link|click|site|online|shop|top|pro|live|store|tech|page|ws|su";
const SCHEME = /\b(?:https?|ftp|file|mailto|javascript|tel|sms):/i;
const DOMAIN = new RegExp(`\\b[a-z0-9][a-z0-9-]{0,62}\\.(?:${TLDS})\\b`, "i");
const WWW = /\bwww\./i;
const MARKDOWN_LINK = /\]\(/;
const HTML_TAG = /<\/?[a-z!]/i;

/** Lien : schema d'URL, « www. », nom de domaine courant, lien markdown ou balise HTML. */
export function containsLink(s: string): boolean {
  return SCHEME.test(s) || WWW.test(s) || DOMAIN.test(s) || MARKDOWN_LINK.test(s) || HTML_TAG.test(s);
}

/**
 * Numero de telephone ou de carte : suite de chiffres separes par un espace, un point, un tiret, des
 * parentheses ou « + », d'au moins 9 chiffres. Une date (« 15.12.2026 », « 2026-12-15 », 8 chiffres) n'est pas
 * refusee, contrairement a `containsLongDigits`. Parcours lineaire.
 */
export function containsPhoneNumber(s: string): boolean {
  let digits = 0;
  let lastSimple = false;
  for (let i = 0; i < s.length; i++) {
    const c = s[i]!;
    if (c >= "0" && c <= "9") {
      digits += 1;
      lastSimple = false;
    } else if (c === " " || c === "." || c === "-") {
      // Deux separateurs simples de suite rompent la suite.
      if (lastSimple) {
        if (digits >= 9) return true;
        digits = 0;
      }
      lastSimple = true;
    } else if (c === "(" || c === ")" || c === "+") {
      lastSimple = false;
    } else {
      if (digits >= 9) return true;
      digits = 0;
      lastSimple = false;
    }
  }
  return digits >= 9;
}

export type ForbiddenKind = "unsafe_chars" | "link" | "email" | "phone";

/** Premier contenu interdit trouve (caractere dangereux, e-mail, lien, numero), sinon null. */
export function forbiddenContent(s: string): ForbiddenKind | null {
  if (hasUnsafeChars(s)) return "unsafe_chars";
  if (containsEmail(s)) return "email";
  if (containsLink(s)) return "link";
  if (containsPhoneNumber(s)) return "phone";
  return null;
}

/** Espaces normalises (une seule espace, pas de retour a la ligne) : titres et libelles. */
export function singleLine(s: string): string {
  return s.replace(/\s+/g, " ").trim();
}

/** Texte court multiligne : lignes nettoyees, au plus une ligne vide consecutive. */
export function tidyText(s: string): string {
  return s
    .replace(/\r\n?/g, "\n")
    .split("\n")
    .map((l) => l.replace(/[ \t]+/g, " ").trim())
    .join("\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}
