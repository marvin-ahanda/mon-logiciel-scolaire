// Rédaction automatique des rubriques d'une synthèse départementale (DDES) ou régionale (DRES) :
// Observations, Difficultés, Recommandations, à partir de la consolidation reçue (inst_consolidation).
// Aucun chiffre n'est inventé : chaque phrase s'appuie sur une donnée reçue ; une donnée absente ne produit pas de phrase.
import { locale, t } from "../i18n.jsx"
import { INDICATEURS } from "./institution.js"

/** Repères internes (et non réglementaires) sous lesquels un indicateur est signalé comme difficulté, en %. */
export const REPERES = {
  couverture_theorie: 80, couverture_pratique: 80, heures_theorie: 90, heures_pratique: 90, assiduite_enseignants: 95, assiduite_eleves: 90,
}
const SEUIL_RETARD = 60          // couverture (théorie) sous laquelle une discipline ou une source est « en retard »
const MAX_LISTE = 5

const LIBELLES = Object.fromEntries(INDICATEURS)
const fmt = (v) => new Intl.NumberFormat(locale(), { maximumFractionDigits: 1 }).format(v)
const pc = (v) => `${fmt(v)} %`
const tauxDe = (x) => (x && x.taux !== null && x.taux !== undefined && Number.isFinite(Number(x.taux)) ? Number(x.taux) : null)
const puce = (s) => `– ${s}`

/** Vocabulaire selon le niveau : la DDES reçoit des fiches d'établissements, la DRES des synthèses départementales. */
function unite(niveau) {
  return niveau === "region"
    ? { sources: t("départements"), source: t("département") }
    : { sources: t("établissements"), source: t("établissement") }
}

/** Indicateurs disponibles (taux calculé), dans l'ordre officiel. */
function indicateursDisponibles(c) {
  return INDICATEURS.map(([k]) => [k, tauxDe(c?.indicateurs?.[k])]).filter(([, v]) => v !== null)
}

/** Sources (établissements ou départements) classées selon un indicateur. */
function classement(c, cle) {
  return (c?.detail || []).map((d) => ({ nom: d.nom, v: tauxDe(d.indicateurs?.[cle]) })).filter((x) => x.v !== null && x.nom).sort((a, b) => a.v - b.v)
}

/** Disciplines classées selon la couverture des programmes en théorie. */
function disciplines(c) {
  return Object.entries(c?.par_discipline || {}).map(([nom, x]) => ({ nom, v: tauxDe(x?.couverture_theorie) })).filter((x) => x.v !== null).sort((a, b) => a.v - b.v)
}

const liste = (xs) => xs.slice(0, MAX_LISTE).map((x) => `${x.nom} (${pc(x.v)})`).join(", ")

/** Vrai si la consolidation contient de quoi rédiger. */
export const peutRediger = (c) => !!c && Number(c.recus) > 0

export function redigerObservations(c, niveau) {
  if (!peutRediger(c)) return ""
  const u = unite(niveau), parag = []
  const att = Number(c.attendus) || 0, rec = Number(c.recus) || 0
  let p1 = att > 0
    ? t("{v0} {v1} sur {v2} attendus ont transmis leurs données, soit un taux de transmission de {v3}.", { v0: rec, v1: u.sources, v2: att, v3: pc(Math.min(100, (100 * rec) / att)) })
    : t("{v0} {v1} ont transmis leurs données.", { v0: rec, v1: u.sources })
  if (Number(c.manquants) > 0) p1 += " " + t("{v0} n'ont pas encore transmis : ils ne sont pas comptés dans les chiffres ci-dessous (jamais comptés comme des zéros).", { v0: c.manquants })
  if (Number(c.en_correction) > 0) p1 += " " + t("{v0} document(s) font l'objet d'une demande de correction.", { v0: c.en_correction })
  parag.push(p1)

  const s = c.synthese || {}, tot = (k) => (s[k] && Number(s[k].total) > 0 ? fmt(Number(s[k].total)) : null)
  const eff = [[tot("eleves"), "{v0} élèves"], [tot("classes"), "{v0} classes"], [tot("enseignants"), "{v0} enseignants"], [tot("disciplines"), "{v0} disciplines"]]
    .filter(([v]) => v).map(([v, k]) => t(k, { v0: v }))
  if (eff.length) parag.push(t("Les données reçues portent sur : {v0}.", { v0: eff.join(", ") }))

  const ind = indicateursDisponibles(c)
  if (ind.length) parag.push([t("Indicateurs consolidés (pondérés par les effectifs) :"), ...ind.map(([k, v]) => puce(`${t(LIBELLES[k])} : ${pc(v)}`))].join("\n"))

  const cl = classement(c, "couverture_theorie")
  if (cl.length >= 2) parag.push(t("Couverture des programmes en théorie : la plus élevée pour {v0} ({v1}), la plus faible pour {v2} ({v3}).",
    { v0: cl[cl.length - 1].nom, v1: pc(cl[cl.length - 1].v), v2: cl[0].nom, v3: pc(cl[0].v) }))

  const ds = disciplines(c)
  if (ds.length >= 4) {   // jamais la même discipline dans les deux listes
    const n = Math.min(3, Math.floor(ds.length / 2)), hautes = [...ds].reverse().slice(0, n), basses = ds.slice(0, n)
    parag.push(t("Disciplines les mieux couvertes : {v0}. Disciplines les moins couvertes : {v1}.", { v0: liste(hautes), v1: liste(basses) }))
  }
  return parag.join("\n\n")
}

/** Constats chiffrés sous les repères, réutilisés par les recommandations. */
function constats(c) {
  const ind = Object.fromEntries(indicateursDisponibles(c))
  const faibles = Object.entries(REPERES).filter(([k, r]) => ind[k] !== undefined && ind[k] < r).map(([k, r]) => ({ k, v: ind[k], r }))
  const disc = disciplines(c).filter((x) => x.v < SEUIL_RETARD)
  const sources = classement(c, "couverture_theorie").filter((x) => x.v < SEUIL_RETARD)
  return { faibles, disc, sources, manquants: Number(c.manquants) || 0, correction: Number(c.en_correction) || 0 }
}

export function redigerDifficultes(c, niveau) {
  if (!peutRediger(c)) return ""
  const u = unite(niveau), k = constats(c), l = []
  if (k.manquants) l.push(t("{v0} {v1} n'ont pas encore transmis leurs données : la consolidation reste partielle.", { v0: k.manquants, v1: u.sources }))
  for (const f of k.faibles) l.push(t("{v0} : {v1}, en dessous du repère de {v2}.", { v0: t(LIBELLES[f.k]), v1: pc(f.v), v2: pc(f.r) }))
  if (k.disc.length) l.push(t("Disciplines en retard dans la couverture des programmes (théorie, moins de {v0}) : {v1}.", { v0: pc(SEUIL_RETARD), v1: liste(k.disc) }))
  if (k.sources.length) l.push(t("{v0} les plus en retard (couverture des programmes en théorie) : {v1}.", { v0: niveau === "region" ? t("Départements") : t("Établissements"), v1: liste(k.sources) }))
  if (k.correction) l.push(t("{v0} document(s) renvoyé(s) pour correction ne sont pas encore republiés.", { v0: k.correction }))
  if (!l.length) return t("Aucune difficulté majeure ne ressort des données reçues : tous les indicateurs consolidés atteignent les repères retenus.")
  return l.map(puce).join("\n")
}

export function redigerRecommandations(c, niveau) {
  if (!peutRediger(c)) return ""
  const u = unite(niveau), k = constats(c), l = [], f = new Set(k.faibles.map((x) => x.k))
  const echeance = c.campagne?.echeance_effective ? new Date(`${c.campagne.echeance_effective}T00:00:00`).toLocaleDateString(locale()) : null
  if (k.manquants) l.push(echeance ? t("Relancer les {v0} qui n'ont pas encore transmis, avant l'échéance du {v1}.", { v0: u.sources, v1: echeance })
    : t("Relancer les {v0} qui n'ont pas encore transmis.", { v0: u.sources }))
  if (f.has("couverture_theorie") || f.has("couverture_pratique") || k.disc.length)
    l.push(k.disc.length ? t("Mettre en place un plan de rattrapage des programmes, en priorité en {v0}, suivi par les animateurs pédagogiques.", { v0: k.disc.slice(0, MAX_LISTE).map((x) => x.nom).join(", ") })
      : t("Mettre en place un plan de rattrapage des programmes, suivi par les animateurs pédagogiques."))
  if (f.has("heures_theorie") || f.has("heures_pratique"))
    l.push(niveau === "region" ? t("Faire le point avec les délégations départementales sur les heures non faites et prévoir leur récupération.")
      : t("Faire le point avec les chefs d'établissement sur les heures non faites et prévoir leur récupération."))
  if (f.has("assiduite_enseignants")) l.push(t("Renforcer le suivi de la présence des enseignants et l'organisation des remplacements."))
  if (f.has("assiduite_eleves")) l.push(t("Associer les familles à la lutte contre l'absentéisme : information des parents et suivi des élèves les plus absents."))
  if (k.sources.length) l.push(t("Accompagner en priorité : {v0}.", { v0: k.sources.slice(0, MAX_LISTE).map((x) => x.nom).join(", ") }))
  if (k.correction) l.push(t("Suivre la republication des documents renvoyés pour correction."))
  if (!l.length) {
    const cl = classement(c, "couverture_theorie"), meilleur = cl[cl.length - 1]
    return meilleur && cl.length >= 2
      ? t("Maintenir le rythme actuel et faire partager les bonnes pratiques de {v0}, {v1} le plus avancé dans la couverture des programmes.", { v0: meilleur.nom, v1: u.source })
      : t("Maintenir le rythme actuel et poursuivre le suivi régulier des indicateurs.")
  }
  return l.map(puce).join("\n")
}

/** Rédaction d'une rubrique : observations, difficultes ou recommandations (au plus 4 000 caractères, la limite du champ). */
export function redigerRubrique(rubrique, c, niveau) {
  const f = { observations: redigerObservations, difficultes: redigerDifficultes, recommandations: redigerRecommandations }[rubrique]
  return f ? f(c, niveau).slice(0, 4000) : ""
}
