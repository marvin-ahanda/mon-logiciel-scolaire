import { describe, expect, it } from "vitest"
import { anneeScolaire, campagneDeLaPeriode, ecrirePeriode, lirePeriode, periodeParDefaut, periodeSuivante, trimestreDuJour } from "./periodeDelegation.js"

const jour = (s) => new Date(`${s}T10:00:00`)
const camp = (exercice, periode, etat = "fermee", autres = {}) => ({ id: `${exercice}-${periode}-${autres.type || "p"}`, exercice, periode, etat, type: "pedagogique", ouverture: "2026-09-01", echeance_effective: "2026-12-20", ...autres })

describe("année scolaire et trimestre selon la date", () => {
  it("la rentrée est en septembre", () => {
    expect(anneeScolaire(jour("2026-08-31"))).toBe("2025-2026")
    expect(anneeScolaire(jour("2026-09-01"))).toBe("2026-2027")
    expect(anneeScolaire(jour("2027-01-15"))).toBe("2026-2027")
  })
  it("trimestres : sept.–déc., janv.–mars, avril–août", () => {
    expect(trimestreDuJour(jour("2026-12-07"))).toBe("t1")
    expect(trimestreDuJour(jour("2027-03-31"))).toBe("t2")
    expect(trimestreDuJour(jour("2027-04-01"))).toBe("t3")
    expect(trimestreDuJour(jour("2027-08-15"))).toBe("t3")
  })
})

describe("période par défaut (une seule règle pour toutes les rubriques)", () => {
  it("prend la campagne ouverte applicable", () => {
    expect(periodeParDefaut([[camp("2026-2027", "t3"), camp("2026-2027", "t1", "ouverte")]], jour("2026-12-07"))).toEqual({ exercice: "2026-2027", periode: "t1" })
  })
  it("ignore les anciennes évaluations régionales", () => {
    expect(periodeParDefaut([[camp("2026-2027", "t3", "ouverte", { type: "regionale" })]], jour("2026-12-07"))).toEqual({ exercice: "2026-2027", periode: "t1" })
  })
  it("plusieurs campagnes ouvertes : celle dont l'échéance arrive le plus tôt sans être passée", () => {
    const l = [camp("2026-2027", "t2", "ouverte", { echeance_effective: "2027-03-30" }), camp("2026-2027", "t1", "ouverte", { echeance_effective: "2026-12-20" }),
      camp("2025-2026", "t3", "ouverte", { echeance_effective: "2026-07-01" })]
    expect(periodeParDefaut([l], jour("2026-12-07"))).toEqual({ exercice: "2026-2027", periode: "t1" })
  })
  it("DRES : les synthèses départementales priment sur sa propre synthèse", () => {
    expect(periodeParDefaut([[camp("2026-2027", "t1", "ouverte")], [camp("2026-2027", "t2", "ouverte", { echeance_effective: "2026-12-10" })]], jour("2026-12-07")))
      .toEqual({ exercice: "2026-2027", periode: "t1" })
    expect(periodeParDefaut([[], [camp("2026-2027", "t2", "ouverte")]], jour("2026-12-07"))).toEqual({ exercice: "2026-2027", periode: "t2" })
  })
  it("sans campagne ouverte : le trimestre en cours", () => {
    expect(periodeParDefaut([[camp("2026-2027", "t3")], []], jour("2027-02-10"))).toEqual({ exercice: "2026-2027", periode: "t2" })
  })
})

describe("campagne correspondant à la période", () => {
  it("préfère la campagne de fiches à l'ancienne évaluation régionale de la même période", () => {
    const l = [camp("2026-2027", "t1", "ouverte", { type: "regionale" }), camp("2026-2027", "t1")]
    expect(campagneDeLaPeriode(l, { exercice: "2026-2027", periode: "t1" }).type).toBe("pedagogique")
    expect(campagneDeLaPeriode(l, { exercice: "2026-2027", periode: "t2" })).toBeNull()
  })
})

describe("période proposée pour une nouvelle campagne", () => {
  it("sans campagne : année et trimestre en cours", () => {
    expect(periodeSuivante([], jour("2026-12-07"))).toEqual({ exercice: "2026-2027", periode: "t1" })
  })
  it("le trimestre qui suit la dernière campagne", () => {
    expect(periodeSuivante([camp("2026-2027", "t1"), camp("2025-2026", "t3")], jour("2026-12-07"))).toEqual({ exercice: "2026-2027", periode: "t2" })
    expect(periodeSuivante([camp("2026-2027", "t3")], jour("2027-05-01"))).toEqual({ exercice: "2027-2028", periode: "t1" })
  })
  it("ne propose jamais au-delà de l'année suivante", () => {
    expect(periodeSuivante([camp("2027-2028", "t3")], jour("2026-12-07"))).toEqual({ exercice: "2026-2027", periode: "t1" })
  })
  it("ignore les anciennes évaluations régionales", () => {
    expect(periodeSuivante([camp("2026-2027", "t3", "fermee", { type: "regionale" })], jour("2026-12-07"))).toEqual({ exercice: "2026-2027", periode: "t1" })
  })
})

describe("mémorisation de la période choisie", () => {
  const memoire = () => { const m = new Map(); return { getItem: (k) => m.get(k) ?? null, setItem: (k, v) => m.set(k, v) } }
  it("relit la période choisie pour la même délégation", () => {
    const s = memoire()
    ecrirePeriode("d1", { exercice: "2026-2027", periode: "t2" }, s)
    expect(lirePeriode("d1", s)).toEqual({ exercice: "2026-2027", periode: "t2" })
    expect(lirePeriode("d2", s)).toBeNull()
  })
  it("ignore une valeur abîmée ou un stockage indisponible", () => {
    expect(lirePeriode("d1", { getItem: () => "{oups" })).toBeNull()
    expect(lirePeriode("d1", { getItem: () => { throw new Error("bloqué") } })).toBeNull()
    expect(() => ecrirePeriode("d1", { exercice: "2026-2027", periode: "t1" }, { setItem: () => { throw new Error("plein") } })).not.toThrow()
  })
})
