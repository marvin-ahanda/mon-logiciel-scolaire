import { readFileSync } from "node:fs"
import { join } from "node:path"
import { describe, expect, it } from "vitest"

// Rubrique « IA » de l'établissement et de l'enseignant SmartEval, sur le modèle de celle des délégations :
// une seule connexion, par l'adresse de connexion (OAuth), sans création ni affichage de clé personnelle.
const lire = (f) => readFileSync(join(__dirname, "..", f), "utf8")
const pages = { etablissement: lire("pages/Developpeur.jsx"), enseignant: lire("pages/enseignant/IaEnseignant.jsx") }
const textes = (src) => [...src.matchAll(/\bt\(\s*"((?:[^"\\\n]|\\.)*)"/g)].map((m) => m[1])

describe("rubrique IA de l'établissement et de l'enseignant", () => {
  it("s'appelle « IA » dans les menus", () => {
    expect(lire("composants/MiseEnPage.jsx")).toContain('rubrique("/developpeur", t("IA"))')
    expect(lire("pages/enseignant/EspaceEnseignant.jsx")).toContain('lien("/enseignant/ia", t("IA"))')
    for (const src of Object.values(pages)) expect(src).toContain('<h1 className="h4">{t("IA")}</h1>')
  })

  it("ne propose plus de créer ni d'afficher une clé personnelle", () => {
    for (const src of Object.values(pages)) {
      for (const appel of ["creer_cle_api", "enseignant_ia_creer_cle", "cles_api", "revoquer_cle_api"]) expect(src).not.toContain(appel)
      for (const mot of [/\bclé/i, /\bjeton/i, /Bearer/, /Authorization/, /\bMCP\b/, /\bAPI\b/]) expect(textes(src).filter((x) => mot.test(x))).toEqual([])
    }
  })

  it("garde l'adresse de connexion à copier et la déconnexion d'un assistant", () => {
    for (const src of Object.values(pages)) {
      expect(src).toContain("Connecter mon assistant (Claude, ChatGPT, Grok…)")
      expect(src).toContain("value={URL_MCP}")
      expect(src).toContain('libelleFait={t("Adresse copiée")}')
    }
    expect(pages.etablissement).toContain('rpc("revoquer_jeton_oauth"')
    expect(pages.etablissement).toContain('rpc("definir_ia_personnelle"')     // l'activation par compte reste exigée par le serveur
    expect(pages.enseignant).toContain('rpc("enseignant_ia_revoquer"')
  })

  it("ne renvoie plus vers « IA et API » ni vers l'Espace développeur", () => {
    for (const f of ["pages/SmartEval.jsx", "pages/OAuthAutoriser.jsx", "pages/finances/Assistant.jsx", "pages/Tarifs.jsx", "pages/Developpeurs.jsx"]) {
      const src = lire(f)
      expect(src).not.toMatch(/IA et API|IA & API|Espace développeur/)
    }
  })
})
