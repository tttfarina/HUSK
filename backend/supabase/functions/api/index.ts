// Point d'entree de l'Edge Function Supabase `api` (Deno). Publiee sur <projet>/functions/v1/api/...
// Toute la logique est dans backend/src (independante de Supabase) ; ce fichier ne fait que la brancher.
//
// Configuration : secrets de la fonction (`supabase secrets set ...`) + variables injectees par Supabase
// (SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY). Rien n'est lu dans un fichier, rien n'est ecrit dans le code.
// Demarrage refuse (exception ici, message limite a des NOMS de variables) si la configuration de production est
// incomplete : stockage Postgres absent, cle OpenRouter de production absente, etc.
import { createEdgeHandler } from "../../../src/http/edge.ts";

Deno.serve(createEdgeHandler(Deno.env.toObject()));
