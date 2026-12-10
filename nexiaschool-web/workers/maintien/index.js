// Cloudflare Worker planifié (chaque heure) : maintien du projet Supabase, automatisations du personnel, courriers programmés,
// relances de paiement et rappels de fin d'abonnement.
// Un projet Supabase gratuit sans aucune requête pendant 7 jours est mis en pause : ce Worker appelle à chaque passage
// la fonction publique « ping » (aucune donnée lue ni écrite). Remplace la fonction planifiée Netlify (netlify/functions/maintien.mjs).
// Variables (publiques, voir wrangler.toml) : SUPABASE_URL, SUPABASE_CLE_PUBLIQUE.
// Secret du Worker : NEXIA_TACHES (en-tête « x-nexia-tache ») ; les tâches planifiées le refusent sans lui (migration 0081).
// Il est déposé par le workflow GitHub « Cloudflare » à partir du secret GitHub du même nom.

const entetes = (env) => ({ apikey: env.SUPABASE_CLE_PUBLIQUE, "Content-Type": "application/json", "x-nexia-tache": env.NEXIA_TACHES || "" })

async function ping(env) {
  if (!env.SUPABASE_URL || !env.SUPABASE_CLE_PUBLIQUE) throw new Error("maintien : variables Supabase absentes")
  const r = await fetch(`${env.SUPABASE_URL.replace(/\/$/, "")}/rest/v1/rpc/ping`, {
    method: "POST",
    headers: { apikey: env.SUPABASE_CLE_PUBLIQUE, "Content-Type": "application/json" },
    body: "{}",
  })
  console.log("maintien Supabase :", r.status)
  if (!r.ok) throw new Error(`maintien Supabase : statut ${r.status}`)
  return r.status
}

const base = (env) => env.SUPABASE_URL.replace(/\/$/, "")

/** Appelle une tâche et renvoie { ok, detail } ; le détail (statut + début de la réponse) n'est gardé qu'en cas d'échec. */
async function appeler(env, libelle, url) {
  try {
    const r = await fetch(url, { method: "POST", headers: entetes(env), body: "{}" })
    const texte = await r.text()
    console.log(libelle, ":", r.status, texte)
    return { ok: r.ok, detail: r.ok ? null : `statut ${r.status} : ${texte.slice(0, 300)}` }
  } catch (e) { return { ok: false, detail: String(e?.message || e).slice(0, 300) } }
}

// Tâches planifiées : nom noté dans le journal de surveillance (console → Surveillance) → appel
const TACHES = {
  /** Rappels quotidiens « fin d'abonnement dans N jours » (fonction Supabase « paiement », qui n'envoie que les rappels dus). */
  rappels: (env) => appeler(env, "rappels d'abonnement", `${base(env)}/functions/v1/paiement/rappels`),
  /** Relances de paiement (idempotent : une exécution par jour et par établissement ; ne renvoie que des compteurs). */
  relances: (env) => appeler(env, "relances de paiement", `${base(env)}/rest/v1/rpc/relances_quotidiennes`),
  /** Automatisations personnelles du personnel dont l'heure est venue. */
  automatisations: (env) => appeler(env, "automatisations", `${base(env)}/rest/v1/rpc/automatisations_executer`),
  /** Alertes du pilotage institutionnel (ouverture, échéances, retards) : notifications internes, idempotentes. */
  alertes_institution: (env) => appeler(env, "alertes institutionnelles", `${base(env)}/rest/v1/rpc/inst_alertes_quotidiennes`),
  /** SmartEval : compositions chronométrées dont le temps est écoulé : copie soumise par le serveur. */
  smarteval: (env) => appeler(env, "compositions expirées", `${base(env)}/rest/v1/rpc/smarteval_expirer`),
}

/** Le site public répond-il ? (page d'accueil, sans cookie ni donnée) */
async function site(env) {
  const url = env.SITE_URL || "https://nexiaschool.com/"
  try {
    const r = await fetch(url, { method: "GET", redirect: "follow", headers: { "User-Agent": "NexIA-surveillance" } })
    return { ok: r.ok, detail: r.ok ? null : `statut ${r.status}` }
  } catch (e) { return { ok: false, detail: String(e?.message || e).slice(0, 300) } }
}

/** Note le résultat dans le journal de surveillance (table taches_journal, accessible par la clé de tâches seulement). */
async function journaliser(env, nom, resultat) {
  try {
    await fetch(`${base(env)}/rest/v1/rpc/tache_journal`, {
      method: "POST", headers: entetes(env), body: JSON.stringify({ p_nom: nom, p_ok: resultat.ok, p_detail: resultat.detail }),
    })
  } catch { /* la surveillance ne doit jamais faire échouer une tâche */ }
}

async function executer(env, nom, tache) {
  const resultat = await tache(env)
  await journaliser(env, nom, resultat)
  return resultat
}

export default {
  // déclenchement planifié chaque heure (voir [triggers] dans wrangler.toml). relances_quotidiennes distribue chaque heure les
  // courriers programmés et n'envoie les relances qu'une fois par jour (pas avant 6 h à Douala) ; rappels d'abonnement à 06:17.
  async scheduled(evenement, env, contexte) {
    const heureUtc = new Date(evenement.scheduledTime || Date.now()).getUTCHours()
    const noms = ["automatisations", "relances", "smarteval"]
    if (heureUtc === 5) noms.push("rappels", "alertes_institution")
    const taches = [ping(env), executer(env, "site", site), ...noms.map((n) => executer(env, n, TACHES[n]))]
    contexte.waitUntil(Promise.allSettled(taches))
  },
  // appel manuel : renvoie seulement l'état du dernier ping (aucune donnée)
  async fetch(requete, env) {
    try { return new Response(`Supabase : ${await ping(env)}`, { headers: { "Content-Type": "text/plain; charset=utf-8" } }) }
    catch (e) { return new Response(String(e.message), { status: 502 }) }
  },
}
