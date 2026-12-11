// Statistiques de réussite par sexe, par tranche d'âge et croisées (migration 0083) : mise en forme pour l'affichage et
// les exports. Tous les chiffres, taux et masquages viennent du serveur (res_demo_etablissement, res_demo_delegation) :
// aucun taux n'est recalculé ici, et un groupe masqué n'a plus ses détails dans les données reçues.
import { arrondi } from "./calculs.js"
import { note } from "./format.js"
import { locale, t } from "../i18n.jsx"

export const SEXES_DEMO = { F: "Filles", M: "Garçons", X: "Sexe non renseigné" }
export const libelleSexe = (cle) => t(SEXES_DEMO[cle] || cle)

/** Libellé d'une tranche d'âge reçue du serveur ({ cle, min, max }). */
export function libelleTranche(g) {
  if (!g || Number(g.cle) < 0) return t("Âge non renseigné")
  if (g.min === null || g.min === undefined) return t("{v0} ans et moins", { v0: g.max })
  if (g.max === null || g.max === undefined) return t("{v0} ans et plus", { v0: g.min })
  if (g.min === g.max) return t("{v0} ans", { v0: g.min })
  return t("{v0} à {v1} ans", { v0: g.min, v1: g.max })
}

/** Bornes saisies « 12, 14, 16 » → [12, 14, 16] triées ; null si la saisie n'est pas valide (même règle que le serveur). */
export function lireBornes(texte) {
  const v = String(texte ?? "").split(/[\s,;]+/).filter(Boolean).map(Number)
  if (!v.length || v.length > 12 || v.some((b) => !Number.isInteger(b) || b < 4 || b > 30)) return null
  const tri = [...v].sort((a, b) => a - b)
  return tri.every((b, k) => k === 0 || b > tri[k - 1]) ? tri : null
}

/** Aperçu des tranches produites par des bornes, dans l'ordre (sans la tranche « âge non renseigné »). */
export function tranchesDeBornes(bornes) {
  return [...bornes.map((b, k) => ({ cle: k, min: k === 0 ? null : bornes[k - 1], max: b - 1 })), { cle: bornes.length, min: bornes.at(-1), max: null }]
}

const valeur = (v) => (v === null || v === undefined ? null : Number(v))
/** Nombre de points ou taux, jusqu'à deux décimales (3 ; 6,67). */
export const nombre2 = (v) => new Intl.NumberFormat(locale(), { maximumFractionDigits: 2 }).format(v)
export const pourcent = (v) => (valeur(v) === null ? "—" : `${note(v)} %`)
export const nombreOuMasque = (g, champ) => (g?.masque ? t("masqué") : valeur(g?.[champ]) === null ? "—" : String(g[champ]))

/** Écart (en points) : texte neutre et descriptif. */
export function texteEcart(points) {
  if (points === null || points === undefined) return null
  const p = Number(points)
  if (p === 0) return t("Aucun écart entre filles et garçons.")
  return p > 0 ? t("Taux plus élevé de {v0} point(s) chez les filles.", { v0: nombre2(Math.abs(p)) }) : t("Taux plus élevé de {v0} point(s) chez les garçons.", { v0: nombre2(Math.abs(p)) })
}

/** Évolution (points) d'un groupe entre une période et la précédente (T1 → T2 → T3 ; l'année n'est jamais « la précédente »). */
export function evolutionGroupe(series = [], periode, choisir) {
  const k = series.findIndex((s) => s.periode === periode)
  if (k < 0 || periode === "a") return null
  const actuel = valeur(choisir(series[k])?.taux)
  if (actuel === null) return null
  for (let j = k - 1; j >= 0; j--) {
    const avant = valeur(choisir(series[j])?.taux)
    if (avant !== null) return arrondi(actuel - avant)
  }
  return null
}

/** Séries de courbe (taux par période) pour une liste de groupes : groupes = [{ nom, choisir(serie) }]. */
export function seriesProgression(series = [], groupes = []) {
  return groupes.map((g) => ({ nom: g.nom, valeurs: series.map((s) => valeur(g.choisir(s)?.taux)) }))
}

/** Couleur d'une case de la carte thermique : une seule teinte (bleu), de plus en plus foncée avec le taux ;
 *  le texte reste toujours écrit (la couleur n'est jamais la seule information). */
export function couleurTaux(taux) {
  const v = valeur(taux)
  if (v === null) return { background: "var(--bs-tertiary-bg)", color: "var(--bs-secondary-color)" }
  const p = Math.max(0, Math.min(100, v)) / 100
  const l = Math.round(96 - p * 58)                     // de 96 % (très clair) à 38 % (foncé)
  return { background: `hsl(212 70% ${l}%)`, color: l < 60 ? "#fff" : "#0b1f33" }
}

const ENTETES = ["Groupe", "Inscrits", "Évalués (résultat valide)", "Admis", "Non admis", "Incomplets", "Sans résultat valide", "Taux de réussite", "Taux de non-réussite", "Part des évalués"]
const ligneGroupe = (libelle, g) => [libelle, g.inscrits ?? "", ...(g.masque ? [t("masqué"), "", "", "", "", "", "", ""]
  : [g.valides, g.admis, g.non_admis, g.incomplets, g.sans_resultat, pourcent(g.taux), pourcent(g.taux_echec), pourcent(g.part)])]

/** Tableaux d'export (Excel et PDF) d'une vue : par sexe, par tranche d'âge, croisement. */
export function tableauxExport(vue) {
  if (!vue) return []
  const entetes = ENTETES.map((e) => t(e))
  const total = ligneGroupe(t("Ensemble"), vue.total || {})
  return [
    { titre: t("Par sexe"), entetes, lignes: [...(vue.sexes || []).map((g) => ligneGroupe(libelleSexe(g.cle), g)), total] },
    { titre: t("Par tranche d'âge"), entetes, lignes: [...(vue.tranches || []).map((g) => ligneGroupe(libelleTranche(g), g)), total] },
    { titre: t("Sexe × âge"), entetes,
      lignes: (vue.croise || []).filter((g) => g.inscrits > 0).map((g) => ligneGroupe(`${libelleTranche((vue.tranches || []).find((x) => String(x.cle) === String(g.tranche)) || { cle: g.tranche })} · ${libelleSexe(g.sexe)}`, g)) },
  ]
}

/** Lignes de la qualité des données (affichage et exports). */
export function lignesQualite(q) {
  if (!q) return []
  return [[t("Élèves pris en compte"), q.eleves], [t("Sexe renseigné"), q.sexe_renseigne], [t("Sexe non renseigné"), q.sexe_non_renseigne],
    [t("Âge calculable"), q.age_calculable], [t("Date de naissance manquante"), q.age_manquant], [t("Date de naissance incohérente"), q.age_incoherent],
    [t("Données démographiques incomplètes"), q.donnees_incompletes]]
}
