import { readFileSync } from "node:fs"
import { join } from "node:path"
import { describe, expect, it } from "vitest"

// Rubrique « IA » des délégations (DRES et DDES) : une seule connexion, par l'adresse de connexion (OAuth),
// sans clé personnelle ni jargon technique visible.
const espace = readFileSync(join(__dirname, "../pages/institution/Espace.jsx"), "utf8")
const textesVisibles = [...espace.matchAll(/\bt\(\s*"((?:[^"\\\n]|\\.)*)"/g)].map((m) => m[1])

describe("rubrique IA des délégations", () => {
  it("s'appelle « IA » dans les deux menus", () => {
    expect(espace).not.toContain('"IA & API"')
    expect(espace.match(/\["ia", "IA"\]/g)).toHaveLength(2)
  })

  it("ne propose plus de créer ni d'afficher une clé personnelle", () => {
    expect(espace).not.toContain("inst_ia_creer_cle")
    expect(espace).not.toMatch(/d\.cles\b/)
    for (const mot of [/\bclé/i, /\bjeton/i, /Bearer/, /Authorization/, /\bMCP\b/, /\bAPI\b/])
      expect(textesVisibles.filter((x) => mot.test(x))).toEqual([])
  })

  it("garde la connexion par adresse (OAuth) et la déconnexion d'un assistant", () => {
    expect(espace).toContain("Connecter mon assistant (Claude, ChatGPT, Grok…)")
    expect(espace).toContain("value={URL_MCP}")
    expect(espace).toContain('libelleFait={t("Adresse copiée")}')
    expect(espace).toContain('rpc("inst_ia_revoquer"')
  })

  it("donne des exemples propres à chaque niveau", () => {
    expect(espace).toContain("« Crée la campagne de ma synthèse régionale du 3e trimestre. »")
    expect(espace).toContain("« Envoie une note circulaire à tous les établissements sur la rentrée. »")
  })
})
