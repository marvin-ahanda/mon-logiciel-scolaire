// Résultats calculés automatiquement par le serveur (migrations 0066-0067) : mise en forme pour l'affichage.
// Les agrégats (taux pondérés, moyennes) viennent du serveur ; seules les lignes de classe reçoivent ici leurs taux,
// avec la même règle : admis / élèves classés (présents pour les évaluations régionales), arrondi au centième.
import { arrondi } from "./calculs.js"

export const tauxDe = (n, d) => (d > 0 ? arrondi((100 * n) / d) : null)
const moyenneDe = (somme, n) => (n > 0 ? arrondi(Number(somme) / n) : null)

/** Lignes trimestrielles (une par classe) complétées de leurs taux et de la moyenne générale de la classe. */
export function lignesClasses(lignes = []) {
  return lignes.map((l) => ({ ...l, taux: tauxDe(l.admis, l.valides), taux_f: tauxDe(l.admis_f, l.valides_f), taux_g: tauxDe(l.admis_g, l.valides_g),
    moyenne: moyenneDe(l.somme_moyennes, l.valides) }))
}

/** Lignes d'évaluation régionale (une par classe et matière) complétées de leurs taux et de la moyenne. */
export function lignesRegionales(lignes = []) {
  return lignes.map((l) => ({ ...l, taux: tauxDe(l.moy, l.pres), taux_presence: tauxDe(l.pres, l.effectif), moyenne: moyenneDe(l.somme_notes, l.pres) }))
}

/** Séries de la courbe d'évolution : taux d'ensemble, des filles et des garçons pour chaque période. */
export function seriesCourbe(courbe = []) {
  return { periodes: courbe.map((c) => c.periode), ensemble: courbe.map((c) => c.taux ?? null),
           filles: courbe.map((c) => c.taux_f ?? null), garcons: courbe.map((c) => c.taux_g ?? null) }
}

/** Écart (en points) entre une période et la précédente ayant un taux ; null si l'une manque. */
export function evolution(courbe = [], periode) {
  const k = courbe.findIndex((c) => c.periode === periode)
  if (k < 0 || courbe[k].taux === null || courbe[k].taux === undefined) return null
  for (let j = k - 1; j >= 0; j--) if (courbe[j].taux !== null && courbe[j].taux !== undefined && courbe[j].periode !== "a") return arrondi(courbe[k].taux - courbe[j].taux)
  return null
}

/** Niveaux proposés au filtre : ceux déjà rencontrés (une sélection ne fait pas disparaître les autres choix). */
export function fusionnerNiveaux(connus = [], niveaux = []) {
  const vus = new Map(connus.map((n) => [n.toLowerCase(), n]))
  for (const g of niveaux) if (g?.niveau && !vus.has(g.niveau.toLowerCase())) vus.set(g.niveau.toLowerCase(), g.niveau)
  return [...vus.values()]
}
