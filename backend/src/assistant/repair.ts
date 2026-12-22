import type { TurnInput } from "../contract/assistant.ts";

/**
 * Reparation DETERMINISTE avant validation : ne corrige que des references mal ecrites par le modele, en les
 * remplacant par une valeur deja connue du serveur (reference du contexte ou id d'une tache creee dans le meme
 * tour). Elle n'invente aucun contenu (ni titre, ni date, ni duree) et n'agit que si le resultat est sans
 * ambiguite. Les cas douteux sont laisses tels quels : la validation les rejette, puis la nouvelle tentative
 * recoit une consigne precise.
 *
 * Cas traites (parent_ref d'un create_subtasks, ref d'un schedule / reschedule) :
 *  1. meme reference a la casse et aux espaces pres ;
 *  2. titre exact (casse, espaces, accents ignores) d'un element du contexte ou d'une tache creee plus tot ;
 *  3. `schedule` dont la ref designe une tache creee dans le meme tour (par son id, ou ref inconnue alors qu'exactement
 *     UNE tache est creee plus tot, sans date ou avec la meme date) : l'heure du `schedule` est reportee sur cette
 *     tache et l'action `schedule` est retiree (valeurs du modele, rien d'invente) ;
 *  4. `create_task` qui recree sous le meme titre exact un element ouvert du contexte, dont les sous-taches visent cette
 *     tache : les sous-taches visent l'element existant et la tache en double est retiree ;
 *  5. parent inconnu alors qu'exactement UNE tache est creee plus tot dans le tour : c'est son parent
 *     (typiquement « 1 » ou un id jamais declare).
 * Ne touche jamais a un element termine.
 */

const norm = (s: string): string =>
  s
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/\s+/g, " ")
    .trim()
    .toLowerCase();

const isObj = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === "object" && !Array.isArray(v);

export function repairModelOutput(raw: unknown, input: TurnInput): { value: unknown; repairs: number } {
  if (!isObj(raw) || !Array.isArray(raw.actions)) return { value: raw, repairs: 0 };
  const out = structuredClone(raw) as Record<string, unknown> & { actions: unknown[] };
  let repairs = 0;

  const open = input.items.filter((i) => !i.done);
  const refs = new Set(input.items.map((i) => i.ref));
  const usedIds = new Set<string>(refs);
  for (const a of out.actions) if (isObj(a) && typeof a.id === "string") usedIds.add(a.id);

  /** Reference d'un element ouvert du contexte dont la reference ou le titre correspond, si unique. */
  const matchItem = (value: string): string | null => {
    const n = norm(value);
    if (n === "") return null;
    const byRef = open.filter((i) => norm(i.ref) === n);
    if (byRef.length === 1) return byRef[0]!.ref;
    const byTitle = open.filter((i) => norm(i.title) === n);
    return byTitle.length === 1 ? byTitle[0]!.ref : null;
  };

  const created: { id?: string; title: string; action: Record<string, unknown> }[] = [];
  const idOf = (c: { id?: string; action: Record<string, unknown> }, at: number): string => {
    if (c.id !== undefined) return c.id;
    let n = at + 1;
    while (usedIds.has(`a${n}`)) n += 1;
    const id = `a${n}`;
    usedIds.add(id);
    c.action.id = id;
    c.id = id;
    return id;
  };

  const drop = new Set<number>();
  out.actions.forEach((a, i) => {
    if (!isObj(a)) return;
    if (a.type === "create_task") {
      created.push({ ...(typeof a.id === "string" ? { id: a.id } : {}), title: typeof a.title === "string" ? a.title : "", action: a });
      return;
    }
    if (a.type === "create_subtasks" && typeof a.parent_ref === "string") {
      const p = a.parent_ref;
      if (created.some((c) => c.id === p) || (refs.has(p) && open.some((x) => x.ref === p))) return;
      const early = matchItem(p);
      if (early !== null) {
        a.parent_ref = early;
        repairs += 1;
        return;
      }
      const np = norm(p);
      const byTitle = np === "" ? [] : created.filter((c) => norm(c.title) === np);
      const target = byTitle.length === 1 ? byTitle[0]! : created.length === 1 ? created[0]! : null;
      if (target !== null) {
        a.parent_ref = idOf(target, i);
        repairs += 1;
      }
      return;
    }
    if (a.type === "schedule" && typeof a.ref === "string" && !open.some((x) => x.ref === a.ref) && matchItem(a.ref) === null) {
      const byId = created.find((c) => c.id === a.ref);
      const only = created.length === 1 ? created[0]! : null;
      const t = byId ?? only;
      const when = typeof a.date === "string" ? a.date : undefined;
      if (t !== null && when !== undefined && (t.action.date === undefined || t.action.date === null || t.action.date === when)) {
        t.action.date = when;
        if (typeof a.start_time === "string") t.action.start_time = a.start_time;
        drop.add(i);
        repairs += 1;
      }
      return;
    }
    if ((a.type === "schedule" || a.type === "reschedule") && typeof a.ref === "string") {
      if (open.some((x) => x.ref === a.ref)) return;
      const m = matchItem(a.ref);
      if (m !== null) {
        a.ref = m;
        repairs += 1;
      }
    }
  });
  // Doublon d'un element existant decoupe en sous-taches : on decoupe l'element lui-meme.
  out.actions.forEach((a, i) => {
    if (!isObj(a) || a.type !== "create_task" || typeof a.id !== "string" || typeof a.title !== "string" || drop.has(i)) return;
    const id = a.id;
    const nt = norm(a.title);
    const twin = open.filter((x) => norm(x.title) === nt);
    if (twin.length !== 1) return;
    const subs = out.actions.filter((b): b is Record<string, unknown> => isObj(b) && b.type === "create_subtasks" && b.parent_ref === id);
    const otherUse = out.actions.some((b, j) => j !== i && !drop.has(j) && isObj(b) && b.ref === id);
    if (subs.length === 0 || otherUse) return;
    for (const b of subs) b.parent_ref = twin[0]!.ref;
    drop.add(i);
    repairs += 1;
  });
  if (drop.size > 0) out.actions = out.actions.filter((_, i) => !drop.has(i));
  return { value: out, repairs };
}
