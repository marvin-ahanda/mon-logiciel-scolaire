import { describe, expect, it } from "vitest"
import { peutRediger, redigerDifficultes, redigerObservations, redigerRecommandations, redigerRubrique } from "./redactionSynthese.js"

const ind = (taux) => ({ num: taux, den: 100, taux })
const conso = (autres = {}) => ({
  attendus: 8, recus: 6, manquants: 2, en_correction: 1, campagne: { echeance_effective: "2026-12-20" },
  synthese: { eleves: { total: 3265, fiches: 6 }, classes: { total: 71, fiches: 6 }, enseignants: { total: 184, fiches: 6 } },
  indicateurs: { couverture_theorie: ind(72.4), couverture_pratique: ind(81), heures_theorie: ind(93.2), heures_pratique: ind(88), assiduite_enseignants: ind(96.5), assiduite_eleves: ind(91) },
  par_discipline: { Mathématiques: { couverture_theorie: ind(55) }, Français: { couverture_theorie: ind(84) }, Anglais: { couverture_theorie: ind(79) }, SVT: { couverture_theorie: ind(48) } },
  detail: [{ nom: "Lycée A", indicateurs: { couverture_theorie: ind(58) } }, { nom: "Collège B", indicateurs: { couverture_theorie: ind(88) } }, { nom: "Lycée C", indicateurs: { couverture_theorie: ind(74) } }],
  ...autres,
})

describe("rédaction automatique d'une synthèse", () => {
  it("n'écrit rien sans document reçu", () => {
    expect(peutRediger(null)).toBe(false)
    expect(peutRediger({ recus: 0 })).toBe(false)
    expect(redigerRubrique("observations", { recus: 0 }, "departement")).toBe("")
  })

  it("observations : transmission, effectifs, indicateurs, extrêmes et disciplines, tirés des données", () => {
    const o = redigerObservations(conso(), "departement")
    expect(o).toContain("6 établissements sur 8 attendus")
    expect(o).toContain("75 %")
    expect(o).toContain("2 n'ont pas encore transmis")
    expect(o).toMatch(/3\s265 élèves/)
    expect(o).toContain("Couverture des programmes — théorie : 72,4 %")
    expect(o).toContain("la plus élevée pour Collège B (88 %), la plus faible pour Lycée A (58 %)")
    expect(o).toContain("Disciplines les mieux couvertes : Français (84 %), Anglais (79 %). Disciplines les moins couvertes : SVT (48 %), Mathématiques (55 %).")
  })

  it("au niveau régional, parle de départements", () => {
    expect(redigerObservations(conso(), "region")).toContain("6 départements sur 8 attendus")
  })

  it("difficultés : seulement les indicateurs sous leur repère, disciplines et sources en retard", () => {
    const d = redigerDifficultes(conso(), "departement")
    expect(d).toContain("Couverture des programmes — théorie : 72,4 %, en dessous du repère de 80 %")
    expect(d).toContain("Heures faites / dues — pratique : 88 %")
    expect(d).not.toContain("Assiduité des enseignants")        // 96,5 % ≥ 95 %
    expect(d).toContain("SVT (48 %), Mathématiques (55 %)")
    expect(d).toContain("Lycée A (58 %)")
    expect(d).toContain("2 établissements n'ont pas encore transmis")
  })

  it("recommandations : une action par constat, avec l'échéance", () => {
    const r = redigerRecommandations(conso(), "departement")
    expect(r).toMatch(/Relancer les établissements .*avant l'échéance du 20\/12\/2026/)
    expect(r).toContain("en priorité en SVT, Mathématiques")
    expect(r).toContain("chefs d'établissement sur les heures non faites")
    expect(r).toContain("Accompagner en priorité : Lycée A")
    expect(r).not.toContain("présence des enseignants")
  })

  it("tout va bien : aucune difficulté inventée, recommandation de maintien", () => {
    const bon = conso({ manquants: 0, en_correction: 0, recus: 8,
      indicateurs: { couverture_theorie: ind(92), assiduite_eleves: ind(97) }, par_discipline: {},
      detail: [{ nom: "Lycée A", indicateurs: { couverture_theorie: ind(90) } }, { nom: "Collège B", indicateurs: { couverture_theorie: ind(95) } }] })
    expect(redigerDifficultes(bon, "departement")).toMatch(/^Aucune difficulté majeure/)
    expect(redigerRecommandations(bon, "departement")).toContain("bonnes pratiques de Collège B")
  })

  it("indicateur absent : aucune phrase ni chiffre inventé", () => {
    const o = redigerObservations(conso({ indicateurs: { couverture_theorie: ind(70) }, synthese: {}, par_discipline: {}, detail: [] }), "departement")
    expect(o).not.toContain("Assiduité")
    expect(o).not.toContain("élèves")
  })
})
