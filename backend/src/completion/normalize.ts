/**
 * Normalisation de reference (specification executable pour l'implementation Swift).
 * Documentation : backend/README.md, section « Moteur de completion ».
 */

/** Longueur maximale (caracteres) du texte analyse : on garde la fin (ce que la personne vient de taper). */
export const MAX_INPUT_CHARS = 200;
/** Nombre maximal de mots significatifs conserves : les derniers. */
export const MAX_QUERY_TOKENS = 6;

const STOPWORDS_LIST = `
je tu il elle on nous vous ils elles me te se ne ce ca cela ces cet cette
mon ma mes ton ta tes son sa ses notre nos votre vos leur leurs
le la les un une des du de au aux en et ou pour avec sur dans par que qui quoi
est suis es sommes sont ai as avons ont etre avoir
aimerais aimerai aimer voudrais voudrai veux veut vouloir souhaite souhaiterais souhaiter envie besoin sens faut dois doit peux peut pourrais pourrait
faire aller
the an of to and in on for with is am are be would like want wish need that this it its can could should
my mine we you your
do make get go have
`;
export const STOPWORDS: ReadonlySet<string> = new Set(STOPWORDS_LIST.split(/\s+/).filter(Boolean));

/**
 * Pliage : minuscules, ligatures, accents retires (NFD), tout caractere hors [a-z0-9] devient un separateur.
 * Les emoji et les caracteres non latins disparaissent donc.
 */
export function fold(input: string): string {
  return input
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/œ/g, "oe")
    .replace(/æ/g, "ae")
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

/** Pluriel simple, identique des deux cotes (requete et index). */
export function stem(t: string): string {
  if (t.length >= 4 && t.endsWith("s") && !t.endsWith("ss") && !t.endsWith("us")) return t.slice(0, -1);
  if (t.length >= 5 && t.endsWith("x")) return t.slice(0, -1);
  return t;
}

/** Mots significatifs : pliage, mots d'un seul caractere et mots vides retires, pluriel simplifie. */
export function tokenize(input: string): string[] {
  const folded = fold(input);
  if (folded === "") return [];
  const out: string[] = [];
  for (const w of folded.split(" ")) {
    if (w.length < 2 || STOPWORDS.has(w)) continue;
    out.push(stem(w));
  }
  return out;
}

/** Texte d'entree borne : les MAX_INPUT_CHARS derniers caracteres (unites UTF-16), puis les MAX_QUERY_TOKENS derniers mots. */
export function queryTokens(input: string): string[] {
  const tail = input.length > MAX_INPUT_CHARS ? input.slice(input.length - MAX_INPUT_CHARS) : input;
  const t = tokenize(tail);
  return t.length > MAX_QUERY_TOKENS ? t.slice(t.length - MAX_QUERY_TOKENS) : t;
}

/** Distance d'edition avec transposition adjacente (OSA). Retourne max+1 des que la borne est depassee. */
export function editDistance(a: string, b: string, max: number): number {
  if (a === b) return 0;
  if (Math.abs(a.length - b.length) > max) return max + 1;
  const n = a.length;
  const m = b.length;
  let prev2: number[] = new Array(m + 1).fill(0);
  let prev: number[] = Array.from({ length: m + 1 }, (_, j) => j);
  for (let i = 1; i <= n; i++) {
    const cur: number[] = new Array(m + 1).fill(0);
    cur[0] = i;
    for (let j = 1; j <= m; j++) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      let v = Math.min(prev[j]! + 1, cur[j - 1]! + 1, prev[j - 1]! + cost);
      if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) v = Math.min(v, prev2[j - 2]! + 1);
      cur[j] = v;
    }
    prev2 = prev;
    prev = cur;
  }
  return Math.min(prev[m]!, max + 1);
}

/** Distance maximale tolérée selon la longueur du mot tape : 0 (< 4), 1 (4 a 7), 2 (8 et plus). */
export function maxTypos(len: number): number {
  return len < 4 ? 0 : len < 8 ? 1 : 2;
}
