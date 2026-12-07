// Période de travail commune à toutes les rubriques de l'espace d'une délégation : calculée une seule fois
// (lib/periodeDelegation.js), mémorisée pour la session, et modifiée par n'importe quel sélecteur de période.
// Les campagnes des niveaux suivis par la délégation sont chargées une seule fois ici et partagées par les rubriques.
import { createContext, useCallback, useContext, useMemo, useState } from "react"
import { useDonnees } from "../../composants/Communs.jsx"
import { ecrirePeriode, lirePeriode, periodeParDefaut } from "../../lib/periodeDelegation.js"
import { rpc } from "../../supabase.js"

const Contexte = createContext(null)

/** Niveaux de campagne suivis : DDES → fiches des établissements ; DRES → synthèses départementales, puis sa synthèse régionale. */
export const niveauxSuivis = (delegation) => (delegation.niveau === "region" ? ["departement", "region"] : ["etablissement"])

export function PeriodeDelegation({ delegation, children }) {
  const niveaux = niveauxSuivis(delegation)
  const [listes, erreur, recharger] = useDonnees(() => Promise.all(niveaux.map((n) => rpc("inst_campagnes_lire", { p_niveau: n }))), [delegation.id])
  const [choix, setChoix] = useState(() => lirePeriode(delegation.id))
  const defaut = useMemo(() => (listes ? periodeParDefaut(listes) : null), [listes])
  const setPeriode = useCallback((p) => { if (!p) return; setChoix(p); ecrirePeriode(delegation.id, p) }, [delegation.id])
  const valeur = {
    periode: choix || defaut, setPeriode, erreur, recharger, niveaux,
    campagnesParNiveau: listes ? Object.fromEntries(niveaux.map((n, i) => [n, listes[i] || []])) : null,
  }
  return <Contexte.Provider value={valeur}>{children}</Contexte.Provider>
}

/** Période de travail et campagnes partagées (valeurs neutres hors de l'espace d'une délégation). */
export function usePeriode() {
  return useContext(Contexte) || { periode: null, setPeriode: () => {}, erreur: null, recharger: () => {}, niveaux: [], campagnesParNiveau: null }
}
