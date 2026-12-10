import { describe, it, expect, beforeEach, vi } from "vitest"
vi.mock("../supabase.js", () => ({ supabase: { rpc: vi.fn(() => Promise.resolve({})) } }))
import { preparerSignalement, _reinitialiserSignalement } from "./signalement.js"

describe("signalement des erreurs", () => {
  beforeEach(() => _reinitialiserSignalement())
  it("garde le message et retire les paramètres de la page côté serveur", () => {
    const p = preparerSignalement(new Error("x is undefined"), { page: "/notes" })
    expect(p.message).toBe("x is undefined"); expect(p.page).toBe("/notes")
  })
  it("ignore le bruit et les erreurs réseau", () => {
    expect(preparerSignalement(new Error("ResizeObserver loop limit exceeded"))).toBeNull()
    expect(preparerSignalement(new TypeError("Failed to fetch"))).toBeNull()
    expect(preparerSignalement("")).toBeNull()
  })
  it("ne signale pas deux fois la même erreur et plafonne à 10 par session", () => {
    expect(preparerSignalement(new Error("a"), { page: "/" })).not.toBeNull()
    expect(preparerSignalement(new Error("a"), { page: "/" })).toBeNull()
    for (let i = 0; i < 20; i++) preparerSignalement(new Error("e" + i), { page: "/" })
    expect(preparerSignalement(new Error("autre"), { page: "/" })).toBeNull()
  })
})
