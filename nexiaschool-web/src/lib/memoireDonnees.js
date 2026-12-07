// Mémoire des données déjà chargées pendant la session de la page (jamais sur le disque) : un écran déjà vu
// s'affiche aussitôt avec ses données précédentes, puis s'actualise. Vidée à chaque changement de compte.
const memoire = new Map(), enVol = new Map()
let compte = null

export const lireMemoire = (cle) => (memoire.has(cle) ? memoire.get(cle) : null)
export const ecrireMemoire = (cle, valeur) => { memoire.set(cle, valeur) }
/** À appeler quand le compte connecté change : les données d'un autre compte ne sont jamais réaffichées. */
export function changerCompteMemoire(id) { if (id !== compte) { memoire.clear(); enVol.clear(); compte = id } }

/** Lecture lancée d'avance (pendant le chargement de la session) ; l'écran qui en a besoin la reprend une seule fois. */
export const lancerAvance = (cle, promesse) => { enVol.set(cle, promesse); promesse.catch(() => {}) }
export function reprendreAvance(cle) { const p = enVol.get(cle) || null; enVol.delete(cle); return p }
