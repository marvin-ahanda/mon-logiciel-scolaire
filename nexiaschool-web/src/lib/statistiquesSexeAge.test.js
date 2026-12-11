import { readFileSync } from "node:fs"
import { join } from "node:path"
import { describe, expect, it } from "vitest"
import { couleurTaux, evolutionGroupe, libelleTranche, lireBornes, seriesProgression, tableauxExport, texteEcart, tranchesDeBornes } from "./statistiquesSexeAge.js"

// Vue telle que renvoyée par le serveur (déjà masquée) : 12-13 ans × garçons masqué
const vue = {
  total: { inscrits: 12, valides: 11, admis: 7, non_admis: 4, incomplets: 0, sans_resultat: 1, taux: 63.64, taux_echec: 36.36, part: 100, masque: false },
  sexes: [{ cle: "F", inscrits: 6, valides: 6, admis: 4, non_admis: 2, incomplets: 0, sans_resultat: 0, taux: 66.67, taux_echec: 33.33, part: 54.55, masque: false },
          { cle: "M", inscrits: 6, valides: 5, admis: 3, non_admis: 2, incomplets: 0, sans_resultat: 1, taux: 60, taux_echec: 40, part: 45.45, masque: false }],
  tranches: [{ cle: 0, min: null, max: 11, inscrits: 0, valides: 0, admis: 0, masque: false }, { cle: 1, min: 12, max: 13, inscrits: 6, valides: 5, admis: 3, taux: 60, masque: false },
             { cle: 5, min: 20, max: null, inscrits: 0, masque: false }, { cle: -1, min: null, max: null, inscrits: 2, masque: true, valides: null, admis: null }],
  croise: [{ tranche: 1, sexe: "M", inscrits: 2, masque: true, valides: null, admis: null, taux: null }],
}

describe("statistiques par sexe et âge : présentation", () => {
  it("libelle les tranches reçues du serveur", () => {
    expect(libelleTranche({ cle: 0, min: null, max: 11 })).toBe("11 ans et moins")
    expect(libelleTranche({ cle: 1, min: 12, max: 13 })).toBe("12 à 13 ans")
    expect(libelleTranche({ cle: 2, min: 14, max: 14 })).toBe("14 ans")
    expect(libelleTranche({ cle: 5, min: 20, max: null })).toBe("20 ans et plus")
    expect(libelleTranche({ cle: -1 })).toBe("Âge non renseigné")
  })

  it("lit des bornes exhaustives, sans chevauchement (même règle que le serveur)", () => {
    expect(lireBornes("20, 12 14;16 18")).toEqual([12, 14, 16, 18, 20])
    expect(lireBornes("12, 12")).toBeNull()
    expect(lireBornes("3, 12")).toBeNull()
    expect(lireBornes("12, 31")).toBeNull()
    expect(lireBornes("douze")).toBeNull()
    expect(tranchesDeBornes([12, 14, 16, 18, 20]).map(libelleTranche))
      .toEqual(["11 ans et moins", "12 à 13 ans", "14 à 15 ans", "16 à 17 ans", "18 à 19 ans", "20 ans et plus"])
  })

  it("calcule l'évolution par rapport au trimestre précédent disponible, jamais par rapport à l'année", () => {
    const series = [{ periode: "t1", total: { taux: 60 } }, { periode: "t2", total: { taux: null } }, { periode: "t3", total: { taux: 70.5 } }, { periode: "a", total: { taux: 65 } }]
    expect(evolutionGroupe(series, "t3", (s) => s.total)).toBe(10.5)
    expect(evolutionGroupe(series, "t1", (s) => s.total)).toBeNull()
    expect(evolutionGroupe(series, "a", (s) => s.total)).toBeNull()
    expect(seriesProgression(series, [{ nom: "Ensemble", choisir: (s) => s.total }])).toEqual([{ nom: "Ensemble", valeurs: [60, null, 70.5, 65] }])
  })

  it("décrit l'écart sans conclusion causale", () => {
    expect(texteEcart(6.67)).toBe("Taux plus élevé de 6,67 point(s) chez les filles.")
    expect(texteEcart(-3)).toBe("Taux plus élevé de 3 point(s) chez les garçons.")
    expect(texteEcart(0)).toBe("Aucun écart entre filles et garçons.")
    expect(texteEcart(null)).toBeNull()
  })

  it("carte thermique : une seule teinte, plus foncée avec le taux ; case sans taux neutre", () => {
    const clair = couleurTaux(10), fonce = couleurTaux(95)
    expect(clair.background).toMatch(/^hsl\(212 70% \d+%\)$/)
    expect(Number(fonce.background.match(/(\d+)%\)$/)[1])).toBeLessThan(Number(clair.background.match(/(\d+)%\)$/)[1]))
    expect(fonce.color).toBe("#fff")
    expect(couleurTaux(null).background).toBe("var(--bs-tertiary-bg)")
  })

  it("exports : trois tableaux, aucune valeur d'un groupe masqué", () => {
    const tabs = tableauxExport(vue)
    expect(tabs.map((x) => x.titre)).toEqual(["Par sexe", "Par tranche d'âge", "Sexe × âge"])
    expect(tabs[0].lignes[0]).toEqual(["Filles", 6, 6, 4, 2, 0, 0, "66,67 %", "33,33 %", "54,55 %"])
    expect(tabs[0].lignes.at(-1)[0]).toBe("Ensemble")
    const nonRenseigne = tabs[1].lignes.find((l) => l[0] === "Âge non renseigné")
    expect(nonRenseigne.slice(2)).toEqual(["masqué", "", "", "", "", "", "", ""])
    expect(tabs[2].lignes[0][0]).toBe("12 à 13 ans · Garçons")
    expect(tabs[2].lignes[0].slice(2).filter(Boolean)).toEqual(["masqué"])
  })

  it("les écrans n'appellent que les fonctions serveur agrégées et réutilisent les résultats automatiques", () => {
    const ecran = readFileSync(join(__dirname, "../pages/StatistiquesSexeAge.jsx"), "utf8")
    expect(ecran).toContain('rpc("res_demo_etablissement"')
    expect(ecran).toContain('rpc("res_demo_delegation"')
    expect(ecran).not.toMatch(/from\("(eleves|notes|inscriptions)"\)/)
    expect(ecran).not.toMatch(/date_naissance|nomComplet/)
    const stats = readFileSync(join(__dirname, "../pages/Statistiques.jsx"), "utf8")
    for (const r of ['path="comparaison"', "<Route index", 'path="sexe"', 'path="age"', 'path="sexe-age"']) expect(stats).toContain(r)
  })
})
