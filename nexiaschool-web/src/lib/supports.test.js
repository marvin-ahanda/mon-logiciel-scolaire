import { readFileSync } from "node:fs"
import { join } from "node:path"
import { beforeEach, describe, expect, it, vi } from "vitest"

// Deux clients simulés : sans session (élève) et avec la session gardée sur l'appareil.
const appels = []
const client = (nom, reponse) => ({ storage: { from: () => ({ createSignedUrl: async (chemin) => { appels.push(`${nom}:${chemin}`); return reponse() } }) } })
let anonyme, session
vi.mock("../supabase.js", () => ({
  get supabaseAnonyme() { return anonyme },
  get supabase() { return session },
}))

const { lienSupport } = await import("./supports.js")
const doc = { chemin: "etab/auteur/texte.pdf", nom: "Texte.pdf" }

describe("téléchargement d'un document support (SmartEval)", () => {
  beforeEach(() => { appels.length = 0 })

  it("demande le lien sans session d'abord : une autre session de l'appareil ne peut pas le bloquer", async () => {
    anonyme = client("anonyme", () => ({ data: { signedUrl: "https://x/lien-eleve" }, error: null }))
    session = client("session", () => ({ data: null, error: { message: "refusé" } }))
    expect(await lienSupport(doc)).toBe("https://x/lien-eleve")
    expect(appels).toEqual(["anonyme:etab/auteur/texte.pdf"])
  })

  it("se replie sur la session de l'utilisateur (aperçu du personnel avant ouverture)", async () => {
    anonyme = client("anonyme", () => ({ data: null, error: { message: "Object not found" } }))
    session = client("session", () => ({ data: { signedUrl: "https://x/lien-personnel" }, error: null }))
    expect(await lienSupport(doc)).toBe("https://x/lien-personnel")
    expect(appels).toEqual(["anonyme:etab/auteur/texte.pdf", "session:etab/auteur/texte.pdf"])
  })

  it("message clair si aucun des deux n'aboutit, même sur une coupure réseau", async () => {
    anonyme = client("anonyme", () => { throw new Error("réseau") })
    session = client("session", () => ({ data: null, error: { message: "refusé" } }))
    await expect(lienSupport(doc)).rejects.toThrow("Document indisponible")
  })

  it("la page de l'élève et la composition chronométrée n'utilisent pas la session de l'appareil", () => {
    const page = readFileSync(join(__dirname, "../pages/EvaluationEleve.jsx"), "utf8")
    const chrono = readFileSync(join(__dirname, "../composants/CompositionChronometree.jsx"), "utf8")
    expect(page).toContain('import { rpcAnonyme as rpc } from "../supabase.js"')
    expect(chrono).toContain("await supabaseAnonyme.rpc(nom, params)")
    expect(chrono).not.toMatch(/\bsupabase\.rpc\(/)
  })
})
