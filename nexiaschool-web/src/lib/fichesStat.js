// Fiches statistiques internes : calcul des taux (écran, PDF, Excel). Les sommes viennent du serveur ; les taux sont
// toujours calculés à partir des sommes (jamais une moyenne de pourcentages) ; une valeur absente reste absente.

export const CHAMPS = ["prevues_t", "prevues_p", "faites_t", "faites_p", "digit_t", "digit_p",
  "heures_dues_t", "heures_dues_p", "heures_faites_t", "heures_faites_p", "abs_enseignant", "abs_eleves"]

const num = (v) => (v === null || v === undefined || v === "" || Number.isNaN(Number(v)) ? null : Number(v))
const somme = (...v) => (v.every((x) => num(x) === null) ? null : v.reduce((a, x) => a + (num(x) || 0), 0))
const arrondi = (x) => (x === null ? null : Math.round(x * 10) / 10)

/** Taux en % (une décimale) ; null si le dénominateur est absent ou nul, ou le numérateur absent. */
export function taux(n, d) {
  n = num(n); d = num(d)
  return n === null || d === null || d <= 0 ? null : arrondi((100 * n) / d)
}

/** Taux d'une ligne : couverture des leçons (présentiel + digitalisées) et des heures, assiduité enseignants et élèves. */
export function tauxLigne(l) {
  const dues = somme(l.heures_dues_t, l.heures_dues_p)
  const baseEleves = num(l.base_eleves) ?? (num(l.effectif) !== null && somme(l.heures_faites_t, l.heures_faites_p) !== null
    ? num(l.effectif) * somme(l.heures_faites_t, l.heures_faites_p) : null)
  return {
    lecons_t: taux(somme(l.faites_t, l.digit_t), l.prevues_t),
    lecons_p: taux(somme(l.faites_p, l.digit_p), l.prevues_p),
    heures_t: taux(l.heures_faites_t, l.heures_dues_t),
    heures_p: taux(l.heures_faites_p, l.heures_dues_p),
    assiduite_enseignant: num(l.abs_enseignant) === null || dues === null ? null : taux(dues - num(l.abs_enseignant), dues),
    assiduite_eleves: num(l.abs_eleves) === null || baseEleves === null ? null : taux(baseEleves - num(l.abs_eleves), baseEleves),
  }
}

/** Total d'un ensemble de lignes : sommes de chaque champ, effectif (une fois par classe) et base de l'assiduité des élèves. */
export function totaliser(lignes) {
  const t = {}
  for (const k of CHAMPS) t[k] = somme(...lignes.map((l) => l[k]))
  const classes = new Map()
  for (const l of lignes) if (l.classe_id) classes.set(l.classe_id, num(l.effectif) || 0)
  t.effectif = lignes.some((l) => l.classe_id) ? [...classes.values()].reduce((a, b) => a + b, 0)
    : somme(...lignes.map((l) => l.effectif))
  // base des élèves : effectif × heures faites, ligne par ligne (ou déjà agrégée par le serveur)
  const bases = lignes.map((l) => num(l.base_eleves) ?? (num(l.effectif) !== null && somme(l.heures_faites_t, l.heures_faites_p) !== null
    ? num(l.effectif) * somme(l.heures_faites_t, l.heures_faites_p) : null))
  t.base_eleves = bases.every((b) => b === null) ? null : bases.reduce((a, b) => a + (b || 0), 0)
  // assiduité des élèves : seules les lignes renseignées entrent dans le calcul
  const renseignees = lignes.filter((l, i) => num(l.abs_eleves) !== null && bases[i] !== null)
  if (renseignees.length < lignes.length && t.abs_eleves !== null) {
    t.base_eleves = lignes.reduce((a, l, i) => a + (num(l.abs_eleves) !== null && bases[i] !== null ? bases[i] : 0), 0)
  }
  // assiduité des enseignants : seules les lignes renseignées
  if (t.abs_enseignant !== null) {
    const partiel = lignes.filter((l) => num(l.abs_enseignant) !== null)
    t._dues_assiduite = somme(...partiel.flatMap((l) => [l.heures_dues_t, l.heures_dues_p]))
  }
  return t
}

/** Taux du total (assiduité calculée sur les seules lignes renseignées). */
export function tauxTotal(t) {
  const r = tauxLigne(t)
  if (t._dues_assiduite !== undefined) r.assiduite_enseignant = taux(t._dues_assiduite - (num(t.abs_enseignant) || 0), t._dues_assiduite)
  return r
}

/** Alertes de cohérence (n'empêchent pas l'envoi) : réalisé supérieur au prévu. */
export function alertesLigne(l) {
  const a = []
  if ((num(l.faites_t) || 0) + (num(l.digit_t) || 0) > (num(l.prevues_t) ?? Infinity)) a.push("lecons_t")
  if ((num(l.faites_p) || 0) + (num(l.digit_p) || 0) > (num(l.prevues_p) ?? Infinity)) a.push("lecons_p")
  if ((num(l.heures_faites_t) || 0) > (num(l.heures_dues_t) ?? Infinity)) a.push("heures_t")
  if ((num(l.heures_faites_p) || 0) > (num(l.heures_dues_p) ?? Infinity)) a.push("heures_p")
  return a
}

/** Regroupe des lignes par clé, dans l'ordre d'apparition. */
export function grouper(lignes, cle) {
  const m = new Map()
  for (const l of lignes) { const k = cle(l); if (!m.has(k)) m.set(k, []); m.get(k).push(l) }
  return [...m.entries()]
}
