// Purge des fichiers d'un établissement supprimé : tous les compartiments, sous-dossiers compris, après accord de la base.
import { beforeEach, describe, expect, it, vi } from "vitest"
vi.stubEnv("SUPABASE_URL", "https://exemple.supabase.co")
vi.stubEnv("SUPABASE_ANON_KEY", "publique")
vi.stubEnv("SUPABASE_SERVICE_ROLE_KEY", "serveur")
const { dossiers, remplacerFetch, traiter } = await import("../../supabase/functions/console-fichiers/index.ts")

const ID = "11111111-2222-3333-4444-555555555555"
// arborescence simulée : compartiment → { dossier: [entrées] } (une entrée sans id est un sous-dossier)
const fichier = (name) => ({ name, id: name, metadata: {} }), dossier = (name) => ({ name, id: null, metadata: null })
const ARBRE = {
  photos: { [ID]: [fichier("a.webp"), fichier("b.webp")] },
  logos: { [ID]: [fichier("logo.webp")] },
  signatures: { [ID]: [fichier("chef.png")] },
  justificatifs: { [ID]: [dossier("depenses")], [`${ID}/depenses`]: [fichier("f1.pdf"), dossier("2026")], [`${ID}/depenses/2026`]: [fichier("f2.pdf")] },
  smarteval: { [ID]: [dossier("prof1")], [`${ID}/prof1`]: [fichier("support.pdf")] },
  institution: { [`courriers/${ID}`]: [fichier("lettre.pdf")], [`reponses/${ID}`]: [] },
}
let supprimes, autorise
beforeEach(() => {
  supprimes = []; autorise = true
  remplacerFetch(async (url, init) => {
    if (url.endsWith("/rpc/console_fichiers_purgeables")) return new Response(JSON.stringify(autorise))
    const liste = url.match(/object\/list\/(\w+)$/)
    if (liste) return new Response(JSON.stringify(ARBRE[liste[1]]?.[JSON.parse(init.body).prefix] || []))
    const sup = url.match(/object\/(\w+)$/)
    if (sup && init.method === "DELETE") { supprimes.push(...JSON.parse(init.body).prefixes.map((n) => `${sup[1]}:${n}`)); return new Response("[]") }
    return new Response("inconnu", { status: 404 })
  })
})
const requete = () => new Request("https://exemple.test/console-fichiers", { method: "POST", headers: { Authorization: "Bearer jeton" }, body: JSON.stringify({ etablissement_id: ID }) })

describe("purge des fichiers d'un établissement supprimé", () => {
  it("couvre tous les compartiments de l'établissement", () => {
    expect(new Set(dossiers(ID).map(([b]) => b))).toEqual(new Set(["photos", "logos", "signatures", "justificatifs", "smarteval", "institution"]))
  })
  it("efface tous les fichiers, sous-dossiers compris", async () => {
    const r = await (await traiter(requete())).json()
    expect(r.fichiers_supprimes).toEqual({ photos: 2, logos: 1, signatures: 1, justificatifs: 2, smarteval: 1, institution: 1 })
    expect(supprimes).toContain(`justificatifs:${ID}/depenses/2026/f2.pdf`)
    expect(supprimes).toContain(`institution:courriers/${ID}/lettre.pdf`)
  })
  it("n'efface rien sans l'accord de la base (pas propriétaire, ou établissement encore présent)", async () => {
    autorise = false
    expect((await traiter(requete())).status).toBe(403)
    expect(supprimes).toEqual([])
  })
})
