import { describe, expect, it, vi } from "vitest"
vi.stubGlobal("navigator", { language: "fr-FR" })
vi.mock("../supabase.js", () => ({ supabase: {}, rpc: vi.fn(), toutCharger: vi.fn(), verifier: (x) => x }))
const { codeAffiche, creerFichesCodesParentsPdf, positionFiche } = await import("./codesParentsPdf.js")

describe("fiches des codes d'accès famille", () => {
  it("affiche le code en deux groupes de 4, en majuscules", () => {
    expect(codeAffiche("ab3d7fgh")).toBe("AB3D-7FGH")
    expect(codeAffiche("")).toBe("")
  })
  it("place 8 fiches par page A4, sans dépasser la page", () => {
    expect(positionFiche(0)).toMatchObject({ page: 0, x: 10, y: 10 })
    expect(positionFiche(7).page).toBe(0)
    expect(positionFiche(8)).toMatchObject({ page: 1, x: 10, y: 10 })
    const d = positionFiche(7)
    expect(d.x + d.L).toBeCloseTo(200); expect(d.y + d.H).toBeCloseTo(287)
  })
  it("produit une page par tranche de 8 élèves", async () => {
    const fiches = Array.from({ length: 17 }, (_, i) => ({ eleve: `ÉLÈVE ${i} Grâce`, classe: "6e A", matricule: `M${i}`, code: "ab3d7fgh" }))
    const doc = await creerFichesCodesParentsPdf({ etablissement: { nom: "Collège Exemple" }, fiches })
    expect(doc.getNumberOfPages()).toBe(3)
  })
})
