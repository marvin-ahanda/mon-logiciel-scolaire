// Période de travail des délégations (DDES et DRES) : une seule règle, partagée par toutes les rubriques.
// Une période = { exercice: "2026-2027", periode: "t1" | "t2" | "t3" | "annuel" }.
// Calendrier scolaire camerounais : rentrée en septembre ; 1er trimestre septembre–décembre,
// 2e trimestre janvier–mars, 3e trimestre avril–août (fin d'année et vacances comprises).

const ORDRE = { t1: 1, t2: 2, t3: 3, annuel: 4 }

/** Date du jour au format AAAA-MM-JJ (heure de l'appareil). */
export function dateDuJour(d = new Date()) {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`
}

/** Année scolaire en cours : celle qui a commencé en septembre (avant septembre, celle de l'année précédente). */
export function anneeScolaire(d = new Date()) {
  const a = d.getFullYear() - (d.getMonth() < 8 ? 1 : 0)
  return `${a}-${a + 1}`
}

/** Année scolaire suivante, à partir d'un libellé « 2026-2027 ». */
export function anneeSuivante(annee) {
  const a = Number(String(annee).slice(0, 4))
  return `${a + 1}-${a + 2}`
}

/** Trimestre en cours d'après la date du jour. */
export function trimestreDuJour(d = new Date()) {
  const m = d.getMonth()
  return m >= 8 ? "t1" : m <= 2 ? "t2" : "t3"
}

/** Une campagne compte pour la période de travail si c'est une campagne de fiches ou de synthèses (pas les anciennes évaluations régionales). */
const utile = (c) => c && c.type !== "regionale"

/**
 * Période par défaut. listes : campagnes, par ordre de priorité (DDES : [fiches des établissements] ;
 * DRES : [synthèses départementales, sa synthèse régionale]).
 * 1. La campagne ouverte de la première liste qui en a une ; s'il y en a plusieurs, celle dont l'échéance arrive
 *    le plus tôt (sans être passée), sinon la plus récemment ouverte.
 * 2. Sinon, le trimestre en cours selon la date du jour et le calendrier scolaire.
 */
export function periodeParDefaut(listes = [], aujourdhui = new Date()) {
  const jour = dateDuJour(aujourdhui)
  for (const liste of listes) {
    const ouvertes = (liste || []).filter((c) => utile(c) && c.etat === "ouverte")
    if (!ouvertes.length) continue
    const aVenir = ouvertes.filter((c) => (c.echeance_effective || c.echeance || "") >= jour)
      .sort((a, b) => (a.echeance_effective || a.echeance).localeCompare(b.echeance_effective || b.echeance))
    const c = aVenir[0] || [...ouvertes].sort((a, b) => String(b.ouverture).localeCompare(String(a.ouverture)))[0]
    return { exercice: c.exercice, periode: c.periode }
  }
  return { exercice: anneeScolaire(aujourdhui), periode: trimestreDuJour(aujourdhui) }
}

/** La campagne d'une liste qui correspond à la période (fiches et synthèses avant les anciennes évaluations régionales). */
export function campagneDeLaPeriode(campagnes = [], p) {
  if (!p) return null
  const memes = campagnes.filter((c) => c.exercice === p.exercice && c.periode === p.periode)
  return memes.find(utile) || memes[0] || null
}

/**
 * Période proposée pour une nouvelle campagne : le trimestre qui suit la dernière campagne de ce niveau ; sans campagne,
 * le trimestre en cours. Ne propose que l'année scolaire en cours ou la suivante (sinon : trimestre en cours).
 */
export function periodeSuivante(campagnes = [], aujourdhui = new Date()) {
  const courante = anneeScolaire(aujourdhui), permises = [courante, anneeSuivante(courante)]
  const derniere = campagnes.filter(utile)
    .sort((a, b) => a.exercice.localeCompare(b.exercice) || (ORDRE[a.periode] || 0) - (ORDRE[b.periode] || 0)).at(-1)
  if (!derniere) return { exercice: courante, periode: trimestreDuJour(aujourdhui) }
  const p = derniere.periode === "t1" ? { exercice: derniere.exercice, periode: "t2" }
    : derniere.periode === "t2" ? { exercice: derniere.exercice, periode: "t3" }
    : { exercice: anneeSuivante(derniere.exercice), periode: "t1" }
  return permises.includes(p.exercice) ? p : { exercice: courante, periode: trimestreDuJour(aujourdhui) }
}

/** Niveaux de campagne suivis : DDES → fiches des établissements ; DRES → synthèses départementales, puis sa synthèse régionale. */
export const niveauxSuivis = (delegation) => (delegation.niveau === "region" ? ["departement", "region"] : ["etablissement"])
/** Clé de mémoire des campagnes suivies par une délégation (partagée par la session et l'espace). */
export const cleCampagnes = (delegation) => `campagnes:${delegation.id}`

/** Lecture et écriture de la période choisie (mémorisée pour la session du navigateur, par délégation). */
const cle = (delegation) => `nexiaschool.periode.${delegation}`
export function lirePeriode(delegation, stockage = globalThis.sessionStorage) {
  try {
    const p = JSON.parse(stockage?.getItem(cle(delegation)) || "null")
    return p && /^\d{4}-\d{4}$/.test(p.exercice) && ORDRE[p.periode] ? { exercice: p.exercice, periode: p.periode } : null
  } catch { return null }
}
export function ecrirePeriode(delegation, p, stockage = globalThis.sessionStorage) {
  try { stockage?.setItem(cle(delegation), JSON.stringify({ exercice: p.exercice, periode: p.periode })) } catch { /* stockage indisponible : la période reste valable jusqu'au rechargement */ }
}
