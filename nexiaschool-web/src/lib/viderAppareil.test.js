import { describe, expect, it, vi } from "vitest"
import { CACHES_DONNEES, viderDonneesAppareil } from "./viderAppareil.js"
import { readFileSync } from "node:fs"

describe("effacement des données de l'appareil à la déconnexion", () => {
  it("vide les caches de données et d'images, et prévient le service worker", () => {
    const supprimer = vi.fn(() => Promise.resolve(true)), poster = vi.fn()
    vi.stubGlobal("caches", { delete: supprimer })
    vi.stubGlobal("navigator", { serviceWorker: { controller: { postMessage: poster } } })
    viderDonneesAppareil()
    expect(supprimer.mock.calls.map((c) => c[0])).toEqual(CACHES_DONNEES)
    expect(poster).toHaveBeenCalledWith("vider-donnees")
    vi.unstubAllGlobals()
  })
  it("ne plante pas sans service worker ni Cache Storage", () => {
    vi.stubGlobal("navigator", {})
    expect(() => viderDonneesAppareil()).not.toThrow()
    vi.unstubAllGlobals()
  })
  it("utilise les mêmes noms de caches que le service worker", () => {
    const sw = readFileSync(new URL("../sw.js", import.meta.url), "utf8")
    for (const c of CACHES_DONNEES) expect(sw).toContain(`"${c}"`)
  })
  it("chaque déconnexion passe par l'effacement (écouteur SIGNED_OUT du client Supabase)", () => {
    const s = readFileSync(new URL("../supabase.js", import.meta.url), "utf8")
    expect(s).toMatch(/SIGNED_OUT[\s\S]{0,80}viderDonneesAppareil\(\)/)
  })
})
