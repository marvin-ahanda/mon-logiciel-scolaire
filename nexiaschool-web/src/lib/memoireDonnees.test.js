import { describe, expect, it } from "vitest"
import { changerCompteMemoire, ecrireMemoire, lancerAvance, lireMemoire, reprendreAvance } from "./memoireDonnees.js"

describe("mémoire des écrans déjà chargés", () => {
  it("rend les données gardées pour la même clé", () => {
    changerCompteMemoire("u1")
    ecrireMemoire("tableau:c1", { n: 3 })
    expect(lireMemoire("tableau:c1")).toEqual({ n: 3 })
    expect(lireMemoire("tableau:c2")).toBeNull()
  })
  it("ne montre jamais les données d'un autre compte", () => {
    changerCompteMemoire("u1")
    ecrireMemoire("syntheses", [1])
    changerCompteMemoire("u1")
    expect(lireMemoire("syntheses")).toEqual([1])
    changerCompteMemoire("u2")
    expect(lireMemoire("syntheses")).toBeNull()
    ecrireMemoire("syntheses", [2]); changerCompteMemoire(null)
    expect(lireMemoire("syntheses")).toBeNull()
  })
})

describe("lecture lancée d'avance pendant le chargement de la session", () => {
  it("est reprise une seule fois par l'écran", async () => {
    changerCompteMemoire("u1")
    lancerAvance("campagnes:d1", Promise.resolve([1]))
    expect(await reprendreAvance("campagnes:d1")).toEqual([1])
    expect(reprendreAvance("campagnes:d1")).toBeNull()
  })
  it("est oubliée si le compte change", () => {
    changerCompteMemoire("u1")
    lancerAvance("campagnes:d1", Promise.resolve([1]))
    changerCompteMemoire("u2")
    expect(reprendreAvance("campagnes:d1")).toBeNull()
  })
})
