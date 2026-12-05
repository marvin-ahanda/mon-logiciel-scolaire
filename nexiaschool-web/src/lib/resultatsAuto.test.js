import { describe, expect, it } from "vitest"
import { evolution, fusionnerNiveaux, lignesClasses, lignesRegionales, seriesCourbe, tauxDe } from "./resultatsAuto.js"

describe("résultats automatiques : mise en forme", () => {
  it("calcule le taux d'une classe comme le serveur (admis / classés, arrondi au centième, pas de taux sans élève classé)", () => {
    expect(tauxDe(5, 6)).toBe(83.33)
    expect(tauxDe(2, 3)).toBe(66.67)
    expect(tauxDe(0, 0)).toBeNull()
    const [l] = lignesClasses([{ valides: 3, admis: 2, valides_f: 2, admis_f: 1, valides_g: 1, admis_g: 1, somme_moyennes: "34.40" }])
    expect(l).toMatchObject({ taux: 66.67, taux_f: 50, taux_g: 100, moyenne: 11.47 })
    expect(lignesClasses([{ valides: 0, admis: 0, somme_moyennes: 0 }])[0]).toMatchObject({ taux: null, moyenne: null })
  })
  it("évaluations régionales : taux sur les présents, taux de présence sur l'effectif", () => {
    const [l] = lignesRegionales([{ effectif: 2, pres: 1, moy: 1, somme_notes: 12 }])
    expect(l).toMatchObject({ taux: 100, taux_presence: 50, moyenne: 12 })
  })
  it("prépare la courbe et l'évolution d'une période à la précédente (périodes sans taux ignorées)", () => {
    const courbe = [{ periode: "t1", taux: 70, taux_f: 80, taux_g: 60 }, { periode: "t2", taux: null }, { periode: "t3", taux: 75.5 }, { periode: "a", taux: 72 }]
    expect(seriesCourbe(courbe)).toEqual({ periodes: ["t1", "t2", "t3", "a"], ensemble: [70, null, 75.5, 72], filles: [80, null, null, null], garcons: [60, null, null, null] })
    expect(evolution(courbe, "t3")).toBe(5.5)
    expect(evolution(courbe, "t1")).toBeNull()
    expect(evolution(courbe, "t2")).toBeNull()
  })
  it("garde tous les niveaux rencontrés pour le filtre", () => {
    expect(fusionnerNiveaux(["6e"], [{ niveau: "6E" }, { niveau: "3e" }])).toEqual(["6e", "3e"])
  })
})
