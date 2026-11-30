import { describe, expect, it } from "vitest"
import { alertesLigne, taux, tauxLigne, tauxTotal, totaliser } from "./fichesStat.js"

// Ligne du modèle (Français, 5e A, Ort/Voc/Conj/Gra) : 108 prévues, 98 en présentiel, 10 digitalisées, 108 h dues et faites
const modele = { classe_id: "c1", effectif: 40, prevues_t: 108, faites_t: 98, digit_t: 10, heures_dues_t: 108, heures_faites_t: 108, abs_enseignant: 0, abs_eleves: 216 }

describe("fiches statistiques : taux", () => {
  it("couverture des leçons = (présentiel + digitalisées) / prévues ; heures = faites / dues", () => {
    const r = tauxLigne(modele)
    expect(r.lecons_t).toBe(100)
    expect(r.heures_t).toBe(100)
    expect(r.lecons_p).toBeNull()                     // pratique non renseignée : pas de taux inventé
  })
  it("assiduité : enseignant (dues − absences) / dues ; élèves (effectif × heures faites − absences) / (effectif × heures faites)", () => {
    const r = tauxLigne({ ...modele, abs_enseignant: 6 })
    expect(r.assiduite_enseignant).toBe(94.4)
    expect(r.assiduite_eleves).toBe(95)               // 40 × 108 = 4 320 ; 216 h d'absence → 95 %
    expect(tauxLigne({ ...modele, abs_enseignant: null }).assiduite_enseignant).toBeNull()
  })
  it("totaux : sommes puis taux (jamais une moyenne de pourcentages) ; effectif compté une fois par classe", () => {
    const l2 = { classe_id: "c1", effectif: 40, prevues_t: 100, faites_t: 50, digit_t: 0, heures_dues_t: 100, heures_faites_t: 50 }
    const tot = totaliser([modele, l2])
    expect(tot.prevues_t).toBe(208)
    expect(tot.effectif).toBe(40)
    expect(tauxTotal(tot).lecons_t).toBe(taux(158, 208))   // 76 %, et non la moyenne de 100 % et 50 % (75 %)
  })
  it("alerte quand le réalisé dépasse le prévu", () => {
    expect(alertesLigne({ prevues_t: 10, faites_t: 9, digit_t: 3 })).toContain("lecons_t")
    expect(alertesLigne(modele)).toEqual([])
  })
})
